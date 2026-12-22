import Foundation
import Photos
import os.log

// MARK: - Duplicate Finder Errors

/// Errors that can occur during duplicate finding operations.
public enum DuplicateFinderError: Error, LocalizedError {
    /// The requested detection mode is not yet implemented.
    case modeNotImplemented(DetectionMode)

    /// Photo library authorization was denied.
    case authorizationDenied

    /// The scan was cancelled.
    case cancelled

    /// Database operation failed.
    case databaseError(String)

    /// An unexpected error occurred.
    case unexpected(String)

    public var errorDescription: String? {
        switch self {
        case .modeNotImplemented(let mode):
            return "Detection mode '\(mode.rawValue)' is not yet implemented"
        case .authorizationDenied:
            return "Photo library authorization was denied"
        case .cancelled:
            return "Scan was cancelled"
        case .databaseError(let message):
            return "Database error: \(message)"
        case .unexpected(let message):
            return "Unexpected error: \(message)"
        }
    }
}

// MARK: - Checkpoint Data

/// Data stored at checkpoint for resume capability.
public struct ScanCheckpoint: Codable, Equatable {
    /// Photo IDs that have been processed (hashed).
    public let processedPhotoIds: Set<String>

    /// Hashes computed so far, keyed by photo ID.
    public let computedHashes: [String: String]

    /// Photo IDs that have been embedded (for full mode).
    public let embeddedPhotoIds: Set<String>

    /// The detection mode being used.
    public let mode: DetectionMode

    /// The current phase when checkpoint was created.
    public let phase: ScanProgress.Phase

    /// When the checkpoint was created.
    public let timestamp: Date

    public init(
        processedPhotoIds: Set<String>,
        computedHashes: [String: String],
        embeddedPhotoIds: Set<String> = [],
        mode: DetectionMode,
        phase: ScanProgress.Phase = .hashing,
        timestamp: Date = Date()
    ) {
        self.processedPhotoIds = processedPhotoIds
        self.computedHashes = computedHashes
        self.embeddedPhotoIds = embeddedPhotoIds
        self.mode = mode
        self.phase = phase
        self.timestamp = timestamp
    }

    /// Serializes the checkpoint to a JSON string.
    public func toJSON() -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Deserializes a checkpoint from a JSON string.
    public static func fromJSON(_ json: String) -> ScanCheckpoint? {
        guard let data = json.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ScanCheckpoint.self, from: data)
    }
}

// MARK: - Duplicate Finder

/// Orchestrates the duplicate finding workflow for photo libraries.
///
/// The DuplicateFinder coordinates all the components needed to scan a photo library
/// for duplicates:
/// - PhotoLibraryManager: Fetches photos from the library
/// - HashEngine: Computes SHA-256 hashes for exact duplicate detection
/// - KeeperRecommender: Chooses which photos of a group to keep
/// - DatabaseManager: Persists scan results
///
/// ## Workflow
/// 1. Request PhotoKit authorization if needed
/// 2. Fetch all photos from the library
/// 3. Compute hashes (with progress updates)
/// 4. Group photos with identical hashes
/// 5. Score each photo in each group
/// 6. Select keeper for each group (highest quality)
/// 7. Save results to database
/// 8. Return summary
///
/// ## Usage
/// ```swift
/// let finder = DuplicateFinder()
///
/// let result = try await finder.scan(mode: .exact) { progress in
///     print("Phase: \(progress.phase)")
///     print("Progress: \(progress.progress * 100)%")
/// }
///
/// print("Found \(result.duplicateGroupCount) duplicate groups")
/// ```
public final class DuplicateFinder: @unchecked Sendable {

    // MARK: - Properties

    /// The photo library manager for accessing photos.
    private let photoLibrary: PhotoLibraryManager

    /// The hash engine for computing SHA-256 hashes.
    private let hashEngine: HashEngine

    /// The similarity engine for computing visual similarity.
    private let similarityEngine: SimilarityEngine

    /// Chooses which photos of a group to keep.
    private let keeperRecommender: KeeperRecommender

    /// The database manager for persisting results.
    private let database: DatabaseManager

    /// Logger for debugging and error reporting.
    private let logger = Logger(subsystem: "com.photo-dedup", category: "DuplicateFinder")

    /// Number of photos to process before saving a checkpoint.
    /// Reduced to 50 for more frequent checkpointing.
    public static let checkpointInterval = 50

    /// Estimated photo loading rate (photos per second) for progress estimation.
    /// Based on observed performance on typical hardware.
    public static let estimatedLoadingRate: Double = 725.0

    /// Current checkpoint data for resume capability.
    private var currentCheckpoint: ScanCheckpoint?

    /// Flag indicating if the scan has been cancelled.
    private var isCancelled = false

    /// Error report for tracking issues during processing.
    private var errorReport = ThreadSafeErrorReport()

    // MARK: - Initialization

    /// Creates a DuplicateFinder with the specified dependencies.
    ///
    /// - Parameters:
    ///   - photoLibrary: The photo library manager (defaults to shared instance).
    ///   - hashEngine: The hash engine (defaults to shared instance).
    ///   - similarityEngine: The similarity engine (defaults to shared instance).
    ///   - keeperRecommender: Chooses keepers (defaults to one built from the other dependencies).
    ///   - database: The database manager (defaults to shared instance).
    public init(
        photoLibrary: PhotoLibraryManager = .shared,
        hashEngine: HashEngine = .shared,
        similarityEngine: SimilarityEngine = .shared,
        keeperRecommender: KeeperRecommender? = nil,
        database: DatabaseManager = .shared
    ) {
        self.photoLibrary = photoLibrary
        self.hashEngine = hashEngine
        self.similarityEngine = similarityEngine
        self.keeperRecommender = keeperRecommender
            ?? KeeperRecommender(photoLibrary: photoLibrary, similarityEngine: similarityEngine)
        self.database = database
    }

    // MARK: - Public API

    /// Scans the photo library for duplicates.
    ///
    /// This method performs a complete scan of the photo library using the specified
    /// detection mode. Progress is reported via the callback.
    ///
    /// - Parameters:
    ///   - mode: The detection mode to use (exact or full).
    ///   - similarityThreshold: The threshold for visual similarity (0.0-1.0, default 0.95).
    ///     Only used in full mode. Higher values mean stricter matching.
    ///   - freshScan: If true, clears all cached hashes and performs a full re-scan.
    ///   - progressHandler: A callback for receiving progress updates.
    /// - Returns: A summary of the scan results.
    /// - Throws: `DuplicateFinderError` if the scan fails.
    @MainActor
    public func scan(
        mode: DetectionMode,
        similarityThreshold: Float = 0.95,
        freshScan: Bool = false,
        progressHandler: @escaping (ScanProgress) -> Void
    ) async throws -> ScanResult {
        // Clear data if fresh scan requested
        if freshScan {
            logger.info("Fresh scan requested - clearing cached data")
            // Ensure database is open before clearing
            if !database.isOpen {
                try database.open()
            }
            try database.deleteAllPhotos()
            try database.deleteCheckpoint()
            try database.deleteScanMetadata()
        }

        return try await performScan(
            mode: mode,
            similarityThreshold: similarityThreshold,
            checkpoint: nil,
            progressHandler: progressHandler
        )
    }

    /// Resumes a previously interrupted scan.
    ///
    /// This method continues a scan from where it left off using the checkpoint data.
    /// Photos that were already processed will be skipped.
    ///
    /// - Parameters:
    ///   - checkpointJSON: The checkpoint data as a JSON string (from ScanProgress.lastCheckpoint).
    ///   - similarityThreshold: The threshold for visual similarity (0.0-1.0, default 0.95).
    ///   - progressHandler: A callback for receiving progress updates.
    /// - Returns: A summary of the scan results.
    /// - Throws: `DuplicateFinderError` if the scan fails.
    @MainActor
    public func resumeScan(
        from checkpointJSON: String?,
        similarityThreshold: Float = 0.95,
        progressHandler: @escaping (ScanProgress) -> Void
    ) async throws -> ScanResult {
        // Parse checkpoint if provided
        let checkpoint: ScanCheckpoint?
        if let json = checkpointJSON {
            checkpoint = ScanCheckpoint.fromJSON(json)
            if checkpoint == nil {
                logger.warning("Failed to parse checkpoint JSON, starting fresh scan")
            }
        } else {
            checkpoint = nil
        }

        return try await performScan(
            mode: checkpoint?.mode ?? .exact,
            similarityThreshold: similarityThreshold,
            checkpoint: checkpoint,
            progressHandler: progressHandler
        )
    }

    /// Cancels any ongoing scan operation.
    public func cancelScan() {
        isCancelled = true
    }

    /// Checks if there is an incomplete scan that can be resumed.
    ///
    /// - Returns: True if a checkpoint exists from a previous interrupted scan.
    public func hasIncompleteScan() -> Bool {
        do {
            if !database.isOpen {
                try database.open()
            }
            return try database.hasCheckpoint()
        } catch {
            return false
        }
    }

    /// Returns information about an incomplete scan.
    ///
    /// - Returns: A tuple with (checkpoint, description) or nil if no incomplete scan.
    public func getIncompleteScanInfo() -> (checkpoint: ScanCheckpoint, description: String)? {
        do {
            if !database.isOpen {
                try database.open()
            }
            guard let checkpoint = try database.fetchCheckpoint() else {
                return nil
            }

            let processedCount = checkpoint.processedPhotoIds.count
            let embeddedCount = checkpoint.embeddedPhotoIds.count
            let phase = checkpoint.phase.rawValue
            let mode = checkpoint.mode.rawValue

            let description = "Found incomplete \(mode) scan: \(processedCount) photos hashed"
                + (embeddedCount > 0 ? ", \(embeddedCount) embedded" : "")
                + " (phase: \(phase))"

            return (checkpoint, description)
        } catch {
            return nil
        }
    }

    /// Clears any saved checkpoint.
    public func clearCheckpoint() {
        do {
            if !database.isOpen {
                try database.open()
            }
            try database.deleteCheckpoint()
        } catch {
            // Ignore errors
        }
    }

    /// Returns the current error report.
    public var currentErrorReport: ErrorReport {
        errorReport.currentReport
    }

    // MARK: - Private Implementation

    /// Performs the actual scan workflow.
    @MainActor
    private func performScan(
        mode: DetectionMode,
        similarityThreshold: Float,
        checkpoint: ScanCheckpoint?,
        progressHandler: @escaping (ScanProgress) -> Void
    ) async throws -> ScanResult {
        // Reset cancellation flag and error report
        isCancelled = false
        errorReport = ThreadSafeErrorReport()

        let startTime = Date()

        // Log scan start
        SessionLogger.shared.logScanStart(mode: mode)
        logger.info("Starting scan with mode: \(mode.rawValue)")

        // Step 1: Request authorization
        logger.info("Requesting photo library authorization")
        try await photoLibrary.requestAuthorization()

        // Step 2: Ensure database is open
        if !database.isOpen {
            do {
                try database.open()
            } catch {
                throw DuplicateFinderError.databaseError(error.localizedDescription)
            }
        }

        // Step 3: Fetch photos - OPTIMIZED incremental loading
        let loadingStartTime = Date()
        logger.info("Fetching photos from library")

        // Get photo count first for accurate progress display
        let expectedCount = photoLibrary.fetchPhotoCount()
        logger.info("Photo library reports \(expectedCount) photos")

        var progress = ScanProgress(
            totalPhotos: expectedCount,
            processedPhotos: 0,
            phase: .preparing,
            startedAt: startTime
        )
        progressHandler(progress)

        guard expectedCount > 0 else {
            return ScanResult(
                totalPhotos: 0,
                duplicateGroupCount: 0,
                duplicatePhotoCount: 0,
                estimatedSavings: 0,
                mode: mode,
                similarityThreshold: mode == .full ? Double(similarityThreshold) : nil,
                duration: Date().timeIntervalSince(startTime)
            )
        }

        // OPTIMIZED: Only load PHAssets that need processing
        let assetsToProcess: [PHAsset]
        let totalPhotos = expectedCount

        // Get lightweight photo IDs for stale cleanup and new photo detection
        let idFetchStart = Date()
        let currentPhotoIds = try await photoLibrary.fetchAllPhotoIds()
        let idFetchDuration = Date().timeIntervalSince(idFetchStart)
        logger.info("Fetched \(currentPhotoIds.count) photo IDs in \(String(format: "%.2f", idFetchDuration))s")

        // Clean up stale entries from database (photos deleted from Photos.app)
        let staleCount = try database.deleteStalePhotos(keepingIds: currentPhotoIds)
        if staleCount > 0 {
            logger.info("Cleaned up \(staleCount) stale photo entries from database")
        }

        // Get existing photo IDs from database
        let existingPhotos = try database.fetchAllPhotos()
        let existingPhotoIds = Set(existingPhotos.map { $0.id })
        logger.info("Database has \(existingPhotoIds.count) existing photos")

        // Find NEW photos (in PhotoKit but not in database)
        let newPhotoIds = currentPhotoIds.subtracting(existingPhotoIds)
        logger.info("Found \(newPhotoIds.count) new photos")

        // Find MODIFIED photos since last scan
        var modifiedAssets: [PHAsset] = []
        if checkpoint == nil, let savedMetadata = try? database.fetchScanMetadata() {
            logger.info("Last scan: \(savedMetadata.lastScanPhotoCount) photos at \(savedMetadata.lastScanTimestamp)")
            let modFetchStart = Date()
            modifiedAssets = try await photoLibrary.fetchPhotosModifiedSince(savedMetadata.lastScanTimestamp)
            let modFetchDuration = Date().timeIntervalSince(modFetchStart)
            logger.info("Found \(modifiedAssets.count) modified photos in \(String(format: "%.2f", modFetchDuration))s")
        }

        // Only load PHAssets for photos that need processing
        let modifiedIds = Set(modifiedAssets.map { $0.localIdentifier })
        var idsToFetch = newPhotoIds.union(modifiedIds)

        // RESUME FIX: Handle checkpoint resume carefully
        // Only skip photos that are BOTH in the checkpoint AND already in the database.
        // If checkpoint photos aren't in the database (e.g., fresh scan interrupted before save),
        // we need to fetch them to create Photo objects.
        if let checkpoint = checkpoint {
            let checkpointProcessed = checkpoint.processedPhotoIds

            // Find checkpoint photos that ARE in the database (can be skipped for hashing)
            let checkpointPhotosInDb = checkpointProcessed.intersection(existingPhotoIds)

            // Find checkpoint photos NOT in the database (need to be fetched)
            let checkpointPhotosMissingFromDb = checkpointProcessed.subtracting(existingPhotoIds)

            if !checkpointPhotosMissingFromDb.isEmpty {
                // These photos were processed but not saved - need to fetch them
                logger.info("Resume: \(checkpointPhotosMissingFromDb.count) checkpoint photos not in database, will fetch")
                idsToFetch = idsToFetch.union(checkpointPhotosMissingFromDb)
            }

            // Only skip photos that are in both checkpoint AND database
            if !checkpointPhotosInDb.isEmpty {
                let beforeCount = idsToFetch.count
                idsToFetch = idsToFetch.subtracting(checkpointPhotosInDb)
                let skipped = beforeCount - idsToFetch.count
                if skipped > 0 {
                    logger.info("Resume: skipping \(skipped) already-processed photos (in checkpoint and database)")
                }
            }
        }

        if idsToFetch.isEmpty {
            logger.info("No new or modified photos - using fully cached data")
            assetsToProcess = []
        } else {
            let assetFetchStart = Date()
            assetsToProcess = try await photoLibrary.fetchPhotos(byIds: Array(idsToFetch))
            let assetFetchDuration = Date().timeIntervalSince(assetFetchStart)
            logger.info("Loaded \(assetsToProcess.count) PHAssets to process in \(String(format: "%.2f", assetFetchDuration))s")
        }

        let loadingDuration = Date().timeIntervalSince(loadingStartTime)
        logger.info("Total loading time: \(String(format: "%.2f", loadingDuration))s")

        // Update progress with actual photo count, transition to hashing
        let startPhase: ScanProgress.Phase = checkpoint?.phase ?? .hashing
        progress = ScanProgress(
            totalPhotos: totalPhotos,
            processedPhotos: 0,
            phase: startPhase,
            startedAt: startTime
        )
        progressHandler(progress)

        // Create asset lookup for efficient access (only contains photos to process)
        var assetDict: [String: PHAsset] = [:]
        for asset in assetsToProcess {
            assetDict[asset.localIdentifier] = asset
        }

        // Step 4: Compute hashes (with resume support)
        // Pass only the assets that need processing, plus existing photos for cached data
        logger.info("Computing hashes: \(assetsToProcess.count) to process, \(existingPhotos.count) cached")
        var (hashes, photosDict, updatedProgress, failedPhotos) = try await computeHashesWithCheckpoint(
            assetsToProcess: assetsToProcess,
            existingPhotos: existingPhotos,
            totalPhotoCount: totalPhotos,
            checkpoint: checkpoint,
            mode: mode,
            initialProgress: progress,
            progressHandler: progressHandler
        )
        progress = updatedProgress

        // Check for cancellation
        if isCancelled {
            throw DuplicateFinderError.cancelled
        }

        // Step 5: Fetch protected photo IDs and find exact duplicate groups
        progress.phase = .grouping
        progressHandler(progress)

        // Fetch protected photo IDs to exclude from grouping
        let protectedPhotoIds = try database.fetchProtectedPhotoIds()
        if !protectedPhotoIds.isEmpty {
            logger.info("Found \(protectedPhotoIds.count) protected photos - will exclude from duplicate groups")
        }

        logger.info("Finding exact duplicate groups")
        let rawExactDuplicateGroups = hashEngine.findDuplicatesByHash(hashes)

        // Filter out protected photos from exact duplicate groups
        let exactDuplicateGroups = filterProtectedPhotos(
            from: rawExactDuplicateGroups,
            protectedIds: protectedPhotoIds
        )
        logger.info("Found \(exactDuplicateGroups.count) exact duplicate groups (after filtering protected photos)")

        // Track which photos are in exact duplicate groups
        var photosInExactGroups = Set<String>()
        for group in exactDuplicateGroups {
            for photoId in group {
                photosInExactGroups.insert(photoId)
            }
        }

        // Variables for visual similarity (full mode only)
        var visualGroups: [[String]] = []
        var visualSimilarities: [String: Float] = [:] // groupKey -> average similarity

        // Step 6: Full mode - generate embeddings and find visual similarities
        if mode == .full {
            // Check for cancellation
            if isCancelled {
                throw DuplicateFinderError.cancelled
            }

            // Generate embeddings for photos not in exact duplicate groups
            progress.phase = .embedding
            progressHandler(progress)

            logger.info("Generating embeddings for visual similarity detection")

            // EMBEDDING GAP FIX: Find ALL photos needing embeddings, not just assetsToProcess
            var photosNeedingEmbeddingAssets: [PHAsset] = []
            var expandedAssetDict = assetDict  // Copy to expand

            // First, add new/modified photos that need embedding (excluding exact duplicates)
            for asset in assetsToProcess {
                let id = asset.localIdentifier
                if !photosInExactGroups.contains(id) {
                    photosNeedingEmbeddingAssets.append(asset)
                }
            }

            // Second, find existing photos (from database) without embeddings
            let existingPhotosNeedingEmbedding = existingPhotos.filter { photo in
                !photosInExactGroups.contains(photo.id) &&
                photo.embedding == nil
            }

            if !existingPhotosNeedingEmbedding.isEmpty {
                logger.info("Found \(existingPhotosNeedingEmbedding.count) existing photos without embeddings (from prior exact-mode scans)")

                // Fetch PHAssets for these photos
                let existingIds = existingPhotosNeedingEmbedding.map { $0.id }
                let existingAssets = try await photoLibrary.fetchPhotos(byIds: existingIds)

                // Add to asset dict and list
                for asset in existingAssets {
                    expandedAssetDict[asset.localIdentifier] = asset
                    photosNeedingEmbeddingAssets.append(asset)
                }

                logger.info("Total photos needing embedding: \(photosNeedingEmbeddingAssets.count)")
            }

            // Save photos to database before embedding generation
            // This enables incremental embedding persistence during checkpoints
            let photosToSave = Array(photosDict.values)
            try database.savePhotos(photosToSave)
            logger.debug("Saved \(photosToSave.count) photos to database before embedding generation")

            let (embeddings, embeddedPhotosDict) = try await generateEmbeddingsWithCheckpoint(
                assetsToProcess: photosNeedingEmbeddingAssets,
                assetDict: expandedAssetDict,
                photosDict: photosDict,
                excludePhotoIds: photosInExactGroups,
                checkpoint: checkpoint,
                mode: mode,
                initialProgress: progress,
                progressHandler: progressHandler
            )

            // Update photosDict with embeddings
            photosDict = embeddedPhotosDict

            // Check for cancellation
            if isCancelled {
                throw DuplicateFinderError.cancelled
            }

            // Find visually similar photos
            // Create new progress for grouping phase (processed starts at 0, total is embedding count)
            let groupingProgress = ScanProgress(
                totalPhotos: embeddings.count,
                processedPhotos: 0,
                phase: .grouping,
                startedAt: progress.startedAt
            )
            progressHandler(groupingProgress)

            logger.info("Finding visually similar photos with threshold \(similarityThreshold)")

            let similarPairs = similarityEngine.findSimilarPairs(
                embeddings: embeddings,
                threshold: similarityThreshold
            ) { processed, total in
                // Update UI progress during visual similarity comparison
                let lshProgress = ScanProgress(
                    totalPhotos: total,
                    processedPhotos: processed,
                    phase: .grouping,
                    startedAt: progress.startedAt
                )
                progressHandler(lshProgress)
            }

            logger.info("Found \(similarPairs.count) similar pairs")

            // Cluster similar photos into groups
            let rawVisualGroups = similarityEngine.clusterSimilarPhotos(
                pairs: similarPairs,
                threshold: similarityThreshold
            )

            // Filter out protected photos from visual similarity groups
            visualGroups = filterProtectedPhotos(
                from: rawVisualGroups,
                protectedIds: protectedPhotoIds
            )

            logger.info("Clustered into \(visualGroups.count) visual similarity groups (after filtering protected photos)")

            // Calculate average similarity for each visual group
            for (index, group) in visualGroups.enumerated() {
                let groupKey = "visual_\(index)"
                var totalSimilarity: Float = 0
                var pairCount = 0

                // Calculate average similarity between all pairs in the group
                for pair in similarPairs {
                    if group.contains(pair.0) && group.contains(pair.1) {
                        totalSimilarity += pair.2
                        pairCount += 1
                    }
                }

                if pairCount > 0 {
                    visualSimilarities[groupKey] = totalSimilarity / Float(pairCount)
                } else {
                    visualSimilarities[groupKey] = similarityThreshold
                }
            }
        }

        // Check for cancellation
        if isCancelled {
            throw DuplicateFinderError.cancelled
        }

        // Step 7: Process and merge groups
        logger.info("Processing duplicate groups")

        // Get max existing groupId from database (includes protected groups that weren't deleted)
        // This prevents ID collisions when rescanning with different thresholds
        let maxGroupId = try database.getMaxGroupId() ?? 0
        logger.info("Max existing groupId in database: \(maxGroupId)")

        // Process exact duplicate groups - start after max existing ID
        var allGroups: [DuplicateGroup] = try await processDuplicateGroups(
            duplicateGroups: exactDuplicateGroups,
            photosDict: photosDict,
            mode: .exact,
            startingGroupId: maxGroupId + 1,
            similarities: nil
        )

        // Process visual similarity groups (full mode only)
        if mode == .full && !visualGroups.isEmpty {
            // Filter out visual groups that overlap with exact groups
            let filteredVisualGroups = filterVisualGroups(
                visualGroups: visualGroups,
                exactGroupPhotoIds: photosInExactGroups
            )

            // Continue from where exact groups left off (after max DB ID + exact groups count)
            let startingId = maxGroupId + Int64(allGroups.count) + 1
            let similarities = filteredVisualGroups.indices.map { index in
                Double(visualSimilarities["visual_\(index)"] ?? similarityThreshold)
            }
            allGroups += try await processDuplicateGroups(
                duplicateGroups: filteredVisualGroups,
                photosDict: photosDict,
                mode: .full,
                startingGroupId: startingId,
                similarities: similarities
            ) { completed, total in
                progressHandler(ScanProgress(
                    totalPhotos: total,
                    processedPhotos: completed,
                    phase: .grouping,
                    startedAt: startTime
                ))
            }
        }

        // Step 8: Clear old groups and save new results
        // For full mode, clear both exact and visual groups since we recreate exact groups too
        // For exact mode, only clear exact groups (preserve visual groups from prior full scans)
        logger.info("Saving results to database")
        if mode == .full {
            try database.clearDuplicateGroups(mode: .exact)
            try database.clearDuplicateGroups(mode: .full)
        } else {
            try database.clearDuplicateGroups(mode: mode)
        }

        if !allGroups.isEmpty {
            try database.saveDuplicateGroups(allGroups)
            // Reset selection state for all newly created groups to ensure fresh state
            let newGroupIds = allGroups.map { $0.groupId }
            try database.resetGroupSelectionState(groupIds: newGroupIds)
        }

        // Save photos with hashes and embeddings
        let photosToSave = Array(photosDict.values)
        try database.savePhotos(photosToSave)

        // Step 9: Calculate summary statistics
        let duplicatePhotoCount = allGroups.reduce(0) { $0 + $1.duplicatesToDelete.count }
        let estimatedSavings = calculateEstimatedSavings(groups: allGroups, photosDict: photosDict)

        // Mark complete
        progress.phase = .complete
        progress.processedPhotos = totalPhotos
        progress.lastCheckpoint = nil // Clear checkpoint on completion
        progressHandler(progress)

        let duration = Date().timeIntervalSince(startTime)
        logger.info("Scan completed in \(duration) seconds")

        // Clear any saved checkpoint since scan completed successfully
        try? database.deleteCheckpoint()

        // Save scan metadata for fast-path optimization on next scan
        let scanMetadata = ScanMetadata(lastScanPhotoCount: totalPhotos, lastScanTimestamp: Date())
        try? database.saveScanMetadata(scanMetadata)

        let result = ScanResult(
            totalPhotos: totalPhotos,
            duplicateGroupCount: allGroups.count,
            duplicatePhotoCount: duplicatePhotoCount,
            estimatedSavings: estimatedSavings,
            mode: mode,
            similarityThreshold: mode == .full ? Double(similarityThreshold) : nil,
            duration: duration,
            failedPhotos: failedPhotos
        )

        // Log completion
        SessionLogger.shared.logScanComplete(result: result)

        // Log any errors that occurred
        let report = errorReport.currentReport
        if report.hasErrors {
            SessionLogger.shared.warning("Scan completed with errors: \(report.summary)")
        }

        return result
    }

    /// Filters visual groups to exclude photos that are already in exact duplicate groups.
    private func filterVisualGroups(
        visualGroups: [[String]],
        exactGroupPhotoIds: Set<String>
    ) -> [[String]] {
        return visualGroups.compactMap { group in
            // Filter out photos that are in exact groups
            let filteredGroup = group.filter { !exactGroupPhotoIds.contains($0) }

            // Only return groups with 2+ members
            return filteredGroup.count >= 2 ? filteredGroup : nil
        }
    }

    /// Computes hashes for photos, using cached data where available.
    ///
    /// - Parameters:
    ///   - assetsToProcess: PHAssets that need hashing (new or modified photos)
    ///   - existingPhotos: Photos already in database (used for cached hashes)
    ///   - totalPhotoCount: Total number of photos in library (for progress display)
    ///   - checkpoint: Optional checkpoint for resume support
    ///   - mode: Detection mode
    ///   - initialProgress: Initial progress state
    ///   - progressHandler: Progress callback
    /// - Returns: Tuple of (hashes, photosDict, progress, failedPhotos)
    private func computeHashesWithCheckpoint(
        assetsToProcess: [PHAsset],
        existingPhotos: [Photo],
        totalPhotoCount: Int,
        checkpoint: ScanCheckpoint?,
        mode: DetectionMode,
        initialProgress: ScanProgress,
        progressHandler: @escaping (ScanProgress) -> Void
    ) async throws -> ([String: String], [String: Photo], ScanProgress, [String: String]) {
        // Initialize state
        var hashes: [String: String] = [:]
        var photosDict: [String: Photo] = [:]
        var progress = initialProgress
        var failedPhotos: [String: String] = [:]

        // Load cached data from existing photos
        let cachedHashCount = existingPhotos.count
        for photo in existingPhotos {
            if let hash = photo.hash {
                hashes[photo.id] = hash
            }
            photosDict[photo.id] = photo
        }

        // Merge checkpoint hashes (may have hashes for photos not yet in DB)
        if let checkpointHashes = checkpoint?.computedHashes {
            for (photoId, hash) in checkpointHashes {
                if hashes[photoId] == nil {
                    hashes[photoId] = hash
                }
            }
            logger.info("Merged \(checkpointHashes.count) hashes from checkpoint")
        }

        logger.info("Loaded \(cachedHashCount) cached photos from database, total hashes: \(hashes.count)")

        // Process new/modified assets
        if !assetsToProcess.isEmpty {
            // Create Photo models for ALL assets to process (needed for photosDict)
            // Report progress during metadata loading (loadingModels phase)
            let loadingModelsProgress = ScanProgress(
                totalPhotos: assetsToProcess.count,
                processedPhotos: 0,
                phase: .loadingModels,
                startedAt: initialProgress.startedAt
            )
            progressHandler(loadingModelsProgress)

            let metadataStartTime = Date()
            for (index, asset) in assetsToProcess.enumerated() {
                let photo = photoLibrary.createPhotoModel(from: asset)
                photosDict[asset.localIdentifier] = photo

                // Report progress every 10 assets or at completion
                if (index + 1) % 10 == 0 || index == assetsToProcess.count - 1 {
                    let loadingUpdate = ScanProgress(
                        totalPhotos: assetsToProcess.count,
                        processedPhotos: index + 1,
                        phase: .loadingModels,
                        startedAt: initialProgress.startedAt
                    )
                    progressHandler(loadingUpdate)
                }
            }
            let metadataDuration = Date().timeIntervalSince(metadataStartTime)
            logger.info("Created metadata for \(assetsToProcess.count) photos in \(String(format: "%.2f", metadataDuration))s")

            // Filter out assets that already have hashes (from checkpoint or database)
            // Only compute hashes for assets that don't have them yet
            let assetsNeedingHashes = assetsToProcess.filter { asset in
                hashes[asset.localIdentifier] == nil
            }

            let skippedFromCheckpoint = assetsToProcess.count - assetsNeedingHashes.count
            if skippedFromCheckpoint > 0 {
                logger.info("Resume: \(skippedFromCheckpoint) photos already have hashes from checkpoint, skipping re-hash")
            }

            let newHashCount = assetsNeedingHashes.count

            // Track progress state for checkpoint creation
            let progressState = HashProgressState(
                startTime: initialProgress.startedAt,
                totalPhotos: totalPhotoCount,
                previouslyProcessedCount: cachedHashCount + skippedFromCheckpoint,
                previousHashes: hashes,
                assetsToProcess: assetsNeedingHashes,
                mode: mode
            )

            // Only compute hashes if there are assets that need them
            if !assetsNeedingHashes.isEmpty {
                // Compute hashes with progress tracking
                let hashResult = try await hashEngine.computeHashes(
                    for: assetsNeedingHashes,
                    using: photoLibrary
                ) { [weak self] completed, total in
                    guard let self = self else { return }

                    // Update progress (include cached and checkpoint-skipped photos in count)
                    let totalProcessed = cachedHashCount + skippedFromCheckpoint + completed
                    var currentProgress = ScanProgress(
                        totalPhotos: totalPhotoCount,
                        processedPhotos: totalProcessed,
                        phase: .hashing,
                        startedAt: progressState.startTime,
                        estimatedCompletion: self.estimateCompletion(
                            startTime: progressState.startTime,
                            processed: completed,
                            total: total
                        ),
                        cachedHashCount: cachedHashCount + skippedFromCheckpoint,
                        newHashCount: newHashCount
                    )

                    // Create and PERSIST checkpoint periodically
                    if completed > 0 && completed % Self.checkpointInterval == 0 {
                        let checkpointData = progressState.createCheckpoint(completedCount: completed)
                        currentProgress.lastCheckpoint = checkpointData.toJSON()

                        // Persist to database
                        try? self.database.saveCheckpoint(checkpointData)
                    }

                    progressHandler(currentProgress)
                }

                // Track failed photos
                failedPhotos.merge(hashResult.failures) { _, new in new }

                // Merge new hashes
                hashes.merge(hashResult.hashes) { _, new in new }
            } else {
                logger.info("All fetched photos have hashes from checkpoint - no hashing needed")
            }

            // Update final progress
            progress.processedPhotos = totalPhotoCount
            progress.cachedHashCount = cachedHashCount + skippedFromCheckpoint
            progress.newHashCount = newHashCount
        } else {
            logger.info("All photos have cached hashes - no hashing needed")
            progress.processedPhotos = totalPhotoCount
            progress.cachedHashCount = cachedHashCount
            progress.newHashCount = 0
            progressHandler(progress)
        }

        // Update photos with their hashes
        for (photoId, hash) in hashes {
            photosDict[photoId]?.hash = hash
        }

        return (hashes, photosDict, progress, failedPhotos)
    }

    /// Generates embeddings for photos, supporting checkpoint/resume and incremental processing.
    ///
    /// - Parameters:
    ///   - assetsToProcess: PHAssets that need processing (new/modified photos only)
    ///   - assetDict: Lookup dictionary for PHAssets
    ///   - photosDict: Photo models (includes both cached and new photos)
    ///   - excludePhotoIds: Photos to skip (e.g., already in exact duplicate groups)
    ///   - checkpoint: Optional checkpoint for resume support
    ///   - mode: Detection mode
    ///   - initialProgress: Initial progress state
    ///   - progressHandler: Progress callback
    /// - Returns: Tuple of (embeddings dictionary, updated photos dictionary)
    private func generateEmbeddingsWithCheckpoint(
        assetsToProcess: [PHAsset],
        assetDict: [String: PHAsset],
        photosDict: [String: Photo],
        excludePhotoIds: Set<String>,
        checkpoint: ScanCheckpoint?,
        mode: DetectionMode,
        initialProgress: ScanProgress,
        progressHandler: @escaping (ScanProgress) -> Void
    ) async throws -> ([String: Data], [String: Photo]) {
        var embeddingsDict: [String: Data] = [:]
        var updatedPhotosDict = photosDict
        _ = initialProgress  // Progress is tracked via progressHandler callbacks

        // Get existing embeddings from photosDict (already loaded from database)
        var existingEmbeddings: [String: Data] = [:]
        for (id, photo) in photosDict {
            if let embedding = photo.embedding {
                existingEmbeddings[id] = embedding
            }
        }

        // Get embedded IDs from checkpoint for progress tracking.
        // With incremental persistence, checkpoint-embedded photos should now have
        // embeddings in the database. We still track IDs for accurate progress reporting.
        let checkpointEmbeddedIds = checkpoint?.embeddedPhotoIds ?? Set<String>()
        if !checkpointEmbeddedIds.isEmpty {
            // Verify how many checkpoint embeddings are actually in database
            let embeddingsInDb = existingEmbeddings.keys.filter { checkpointEmbeddedIds.contains($0) }.count
            logger.info("Resume: checkpoint had \(checkpointEmbeddedIds.count) embedded photos, \(embeddingsInDb) found in database")
        }

        // Determine which of the assets to process need embedding
        // Exclude: photos in exact groups, photos with existing embeddings in DB
        // Note: With incremental persistence, checkpoint-embedded photos should already
        // have embeddings in existingEmbeddings, so they'll be skipped automatically.
        let photosNeedingEmbedding = assetsToProcess.filter { asset in
            let id = asset.localIdentifier
            return !excludePhotoIds.contains(id) &&
                   existingEmbeddings[id] == nil
        }

        // Add existing embeddings to result (for all photos, not just assetsToProcess)
        for (id, embedding) in existingEmbeddings {
            if !excludePhotoIds.contains(id) {
                embeddingsDict[id] = embedding
                updatedPhotosDict[id]?.embedding = embedding
            }
        }

        // Count embeddings that will be used (cached embeddings not in excluded groups)
        let cachedEmbeddingCount = existingEmbeddings.keys.filter { !excludePhotoIds.contains($0) }.count

        // If there are photos to embed
        if !photosNeedingEmbedding.isEmpty {
            let totalToEmbed = photosNeedingEmbedding.count
            logger.info("Generating embeddings for \(totalToEmbed) photos (\(cachedEmbeddingCount) already have embeddings)")

            // Base count: photos that don't need new embedding work
            // (photos in exact groups or with cached embeddings)
            let baseProcessedCount = initialProgress.totalPhotos - totalToEmbed

            // Track progress state for checkpoint creation
            let embeddingState = EmbeddingProgressState(
                startTime: initialProgress.startedAt,
                totalPhotos: initialProgress.totalPhotos,
                totalToEmbed: totalToEmbed,
                previouslyEmbeddedIds: checkpointEmbeddedIds,
                assetsToEmbed: photosNeedingEmbedding,
                mode: mode,
                computedHashes: photosDict.compactMapValues { $0.hash }
            )

            // Create accumulator for incremental saves
            let embeddingAccumulator = EmbeddingAccumulator()

            // Generate embeddings with incremental persistence
            let newEmbeddings = try await similarityEngine.generateEmbeddings(
                for: photosNeedingEmbedding,
                using: photoLibrary,
                embeddingHandler: { [embeddingAccumulator] photoId, embedding in
                    embeddingAccumulator.add(photoId, embedding)
                }
            ) { [weak self] completed, total in
                guard let self = self else { return }

                // Update progress incrementally (similar to hashing)
                let totalProcessed = baseProcessedCount + completed
                var currentProgress = ScanProgress(
                    totalPhotos: embeddingState.totalPhotos,
                    processedPhotos: totalProcessed,
                    phase: .embedding,
                    startedAt: embeddingState.startTime,
                    estimatedCompletion: self.estimateCompletion(
                        startTime: embeddingState.startTime,
                        processed: completed,
                        total: total
                    ),
                    cachedEmbeddingCount: cachedEmbeddingCount,
                    newEmbeddingCount: totalToEmbed
                )

                // Save embeddings and checkpoint periodically
                if completed > 0 && completed % Self.checkpointInterval == 0 {
                    // Persist accumulated embeddings to database
                    let pendingEmbeddings = embeddingAccumulator.drain()
                    if !pendingEmbeddings.isEmpty {
                        do {
                            try self.database.updatePhotoEmbeddings(pendingEmbeddings)
                            self.logger.debug("Persisted \(pendingEmbeddings.count) embeddings to database")
                        } catch {
                            self.logger.error("Failed to persist embeddings to database: \(error.localizedDescription)")
                            embeddingAccumulator.setError(error)
                        }
                    }

                    // Create and persist checkpoint
                    let checkpointData = embeddingState.createCheckpoint(completedCount: completed)
                    currentProgress.lastCheckpoint = checkpointData.toJSON()
                    do {
                        try self.database.saveCheckpoint(checkpointData)
                    } catch {
                        self.logger.error("Failed to save checkpoint: \(error.localizedDescription)")
                        embeddingAccumulator.setError(error)
                    }
                }

                progressHandler(currentProgress)
            }

            // Check for any errors that occurred during embedding persistence
            if let persistenceError = embeddingAccumulator.getError() {
                throw DuplicateFinderError.databaseError("Failed to persist embeddings: \(persistenceError.localizedDescription)")
            }

            // Save any remaining embeddings after generation completes
            let remainingEmbeddings = embeddingAccumulator.drain()
            if !remainingEmbeddings.isEmpty {
                try database.updatePhotoEmbeddings(remainingEmbeddings)
                logger.debug("Persisted final \(remainingEmbeddings.count) embeddings to database")
            }

            // Add new embeddings to result
            for (id, embedding) in newEmbeddings {
                embeddingsDict[id] = embedding
                updatedPhotosDict[id]?.embedding = embedding
            }

            logger.info("Generated \(newEmbeddings.count) new embeddings")
        } else {
            logger.info("All photos already have embeddings or are in exact duplicate groups")
        }

        return (embeddingsDict, updatedPhotosDict)
    }

    /// Helper class to track hash progress state for checkpoint creation.
    private final class HashProgressState: @unchecked Sendable {
        let startTime: Date
        let totalPhotos: Int
        let previouslyProcessedCount: Int
        let previousHashes: [String: String]
        let assetsToProcess: [PHAsset]
        let mode: DetectionMode

        init(
            startTime: Date,
            totalPhotos: Int,
            previouslyProcessedCount: Int,
            previousHashes: [String: String],
            assetsToProcess: [PHAsset],
            mode: DetectionMode
        ) {
            self.startTime = startTime
            self.totalPhotos = totalPhotos
            self.previouslyProcessedCount = previouslyProcessedCount
            self.previousHashes = previousHashes
            self.assetsToProcess = assetsToProcess
            self.mode = mode
        }

        func createCheckpoint(completedCount: Int) -> ScanCheckpoint {
            // Build processed IDs from completed assets
            var processedIds = Set(previousHashes.keys)
            for i in 0..<min(completedCount, assetsToProcess.count) {
                processedIds.insert(assetsToProcess[i].localIdentifier)
            }

            return ScanCheckpoint(
                processedPhotoIds: processedIds,
                computedHashes: previousHashes,  // Note: new hashes not available until completion
                embeddedPhotoIds: [],
                mode: mode,
                phase: .hashing
            )
        }
    }

    /// Helper class to track embedding progress state for checkpoint creation.
    private final class EmbeddingProgressState: @unchecked Sendable {
        let startTime: Date
        let totalPhotos: Int
        let totalToEmbed: Int
        let previouslyEmbeddedIds: Set<String>
        let assetsToEmbed: [PHAsset]
        let mode: DetectionMode
        let computedHashes: [String: String]

        init(
            startTime: Date,
            totalPhotos: Int,
            totalToEmbed: Int,
            previouslyEmbeddedIds: Set<String>,
            assetsToEmbed: [PHAsset],
            mode: DetectionMode,
            computedHashes: [String: String]
        ) {
            self.startTime = startTime
            self.totalPhotos = totalPhotos
            self.totalToEmbed = totalToEmbed
            self.previouslyEmbeddedIds = previouslyEmbeddedIds
            self.assetsToEmbed = assetsToEmbed
            self.mode = mode
            self.computedHashes = computedHashes
        }

        func createCheckpoint(completedCount: Int) -> ScanCheckpoint {
            // Build embedded IDs from completed assets
            var embeddedIds = previouslyEmbeddedIds
            for i in 0..<min(completedCount, assetsToEmbed.count) {
                embeddedIds.insert(assetsToEmbed[i].localIdentifier)
            }

            // All photos should be processed (hashed) at this point
            let allProcessedIds = Set(computedHashes.keys)

            return ScanCheckpoint(
                processedPhotoIds: allProcessedIds,
                computedHashes: computedHashes,
                embeddedPhotoIds: embeddedIds,
                mode: mode,
                phase: .embedding
            )
        }
    }

    /// Thread-safe accumulator for embeddings pending database save.
    private final class EmbeddingAccumulator: @unchecked Sendable {
        private let lock = NSLock()
        private var pending: [String: Data] = [:]
        private var savedCount = 0
        private var capturedError: Error?

        func add(_ id: String, _ embedding: Data) {
            lock.lock()
            defer { lock.unlock() }
            pending[id] = embedding
        }

        func count() -> Int {
            lock.lock()
            defer { lock.unlock() }
            return pending.count
        }

        func totalSaved() -> Int {
            lock.lock()
            defer { lock.unlock() }
            return savedCount
        }

        /// Captures an error that occurred during persistence.
        func setError(_ error: Error) {
            lock.lock()
            defer { lock.unlock() }
            // Only capture the first error
            if capturedError == nil {
                capturedError = error
            }
        }

        /// Returns the captured error, if any.
        func getError() -> Error? {
            lock.lock()
            defer { lock.unlock() }
            return capturedError
        }

        /// Drains pending embeddings for saving. Returns the embeddings and clears the pending buffer.
        func drain() -> [String: Data] {
            lock.lock()
            defer { lock.unlock() }
            let result = pending
            savedCount += pending.count
            pending = [:]
            return result
        }
    }

    /// Processes duplicate groups: selects keepers and builds the group records.
    ///
    /// - Parameters:
    ///   - duplicateGroups: Array of arrays of photo IDs, each inner array is a group.
    ///   - photosDict: Dictionary mapping photo IDs to Photo objects.
    ///   - mode: The detection mode (exact or full).
    ///   - startingGroupId: The starting group ID for assignment.
    ///   - similarities: The similarity score of each group (nil for exact matches).
    ///   - progressHandler: Called with (completed, total) groups.
    /// - Returns: Array of processed DuplicateGroup objects.
    private func processDuplicateGroups(
        duplicateGroups: [[String]],
        photosDict: [String: Photo],
        mode: DetectionMode,
        startingGroupId: Int64,
        similarities: [Double]?,
        progressHandler: ((Int, Int) -> Void)? = nil
    ) async throws -> [DuplicateGroup] {
        var groups: [DuplicateGroup] = []
        groups.reserveCapacity(duplicateGroups.count)

        let photosByGroup = duplicateGroups.map { ids in ids.compactMap { photosDict[$0] } }
        let recommendations = await keeperRecommender.recommend(
            groups: photosByGroup,
            areExactCopies: mode == .exact,
            isCancelled: { [weak self] in self?.isCancelled ?? true },
            progressHandler: progressHandler
        )
        if isCancelled {
            throw DuplicateFinderError.cancelled
        }

        for (index, photoIds) in duplicateGroups.enumerated() {
            let groupId = startingGroupId + Int64(index)
            let recommendation = recommendations[index]

            let members = photoIds.map { photoId in
                let reason = recommendation.reason(for: photoId)
                return GroupMember(groupId: groupId, photoId: photoId, isKeeper: reason != nil, keeperReason: reason)
            }

            // Create the duplicate group
            let group = DuplicateGroup(
                groupId: groupId,
                mode: mode,
                similarity: similarities?[index],
                keeperId: recommendation.keepers.first?.id,
                createdAt: Date(),
                members: members
            )

            groups.append(group)
        }

        return groups
    }

    /// Calculates the estimated storage savings from deleting duplicates.
    private func calculateEstimatedSavings(
        groups: [DuplicateGroup],
        photosDict: [String: Photo]
    ) -> Int64 {
        var totalSavings: Int64 = 0

        for group in groups {
            for member in group.duplicatesToDelete {
                if let photo = photosDict[member.photoId],
                   let fileSize = photo.fileSize {
                    totalSavings += fileSize
                }
            }
        }

        return totalSavings
    }

    /// Estimates completion time based on current progress.
    private func estimateCompletion(
        startTime: Date,
        processed: Int,
        total: Int
    ) -> Date? {
        guard processed > 0 && processed < total else { return nil }

        let elapsed = Date().timeIntervalSince(startTime)
        let rate = Double(processed) / elapsed
        let remaining = Double(total - processed) / rate

        return Date().addingTimeInterval(remaining)
    }

    /// Filters protected photos from duplicate groups.
    ///
    /// This method removes protected photo IDs from each group and filters out
    /// groups that would have fewer than 2 members after removal.
    ///
    /// - Parameters:
    ///   - groups: Array of photo ID arrays (duplicate groups).
    ///   - protectedIds: Set of protected photo IDs to exclude.
    /// - Returns: Filtered groups with protected photos removed.
    private func filterProtectedPhotos(
        from groups: [[String]],
        protectedIds: Set<String>
    ) -> [[String]] {
        guard !protectedIds.isEmpty else { return groups }

        return groups.compactMap { group in
            // Remove protected photos from the group
            let filteredGroup = group.filter { !protectedIds.contains($0) }

            // Only return groups with 2+ members (still valid duplicate groups)
            return filteredGroup.count >= 2 ? filteredGroup : nil
        }
    }
}
