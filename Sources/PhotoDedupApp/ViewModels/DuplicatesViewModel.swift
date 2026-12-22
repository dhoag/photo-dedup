import Foundation
import Photos
import AppKit
import UniformTypeIdentifiers
import OSLog
import PhotoDedupCore

// MARK: - Review Status

/// Represents the review workflow state for a duplicate group
enum ReviewStatus: String, Codable, CaseIterable {
    /// Group has not been reviewed yet
    case unreviewed

    /// Group was explicitly skipped by the user
    case skipped

    /// Group has been reviewed and a selection was confirmed
    case reviewed
}

// MARK: - Photo Info

/// Extended photo information for display in the UI.
struct PhotoInfo: Identifiable, Equatable {
    /// The photo model from the database.
    var photo: Photo

    /// The PHAsset for thumbnail loading.
    var asset: PHAsset?

    /// Whether this photo is the keeper.
    var isKeeper: Bool

    /// Why the algorithm chose this photo.
    var keeperReason: String? = nil

    /// Whether this photo is marked for deletion.
    var markedForDeletion: Bool

    var id: String { photo.id }

    /// Formatted resolution string.
    var resolution: String {
        guard let pixelCount = photo.pixelCount, pixelCount > 0 else {
            return "Unknown"
        }

        // Estimate dimensions assuming 4:3 aspect ratio if we don't have exact values
        if let asset = asset {
            return "\(asset.pixelWidth) x \(asset.pixelHeight)"
        }

        let side = Int(sqrt(Double(pixelCount)))
        return "\(side) x \(side)"
    }

    /// Formatted file size string.
    var formattedFileSize: String {
        guard let fileSize = photo.fileSize else {
            return "Unknown"
        }
        return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    /// Formatted creation date string.
    var formattedDate: String {
        guard let date = photo.createdAt else {
            return "Unknown"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Group Info

/// Extended duplicate group information for display in the UI.
struct GroupInfo: Identifiable, Equatable {
    /// The group model from the database.
    let group: DuplicateGroup

    /// The photos in this group.
    var photos: [PhotoInfo]

    /// The review workflow status for this group.
    var reviewStatus: ReviewStatus

    /// Set of photo IDs that are currently selected (all selected by default).
    var selectedPhotoIds: Set<String>

    var id: Int64 { group.groupId }

    /// Whether this group has been reviewed (convenience for existing code paths).
    var isReviewed: Bool {
        reviewStatus == .reviewed
    }

    /// Whether this group is protected (derived from the group's protectionStatus).
    var isProtected: Bool {
        group.protectionStatus == .protected
    }

    /// The keeper photo.
    var keeper: PhotoInfo? {
        photos.first { $0.isKeeper }
    }

    /// All photos recommended to keep.
    var keepers: [PhotoInfo] {
        photos.filter { $0.isKeeper }
    }

    /// Photos marked for deletion.
    var photosToDelete: [PhotoInfo] {
        photos.filter { $0.markedForDeletion }
    }

    /// Photos that are deselected (not in selectedPhotoIds).
    var deselectedPhotos: [PhotoInfo] {
        photos.filter { !selectedPhotoIds.contains($0.id) }
    }

    /// Total size to be freed.
    var totalDeletionSize: Int64 {
        photosToDelete.compactMap { $0.photo.fileSize }.reduce(0, +)
    }

    /// Initializes a GroupInfo with default values.
    /// - Parameters:
    ///   - group: The underlying DuplicateGroup model.
    ///   - photos: The photos in this group.
    ///   - reviewStatus: The review status (defaults to .unreviewed).
    ///   - selectedPhotoIds: The selected photo IDs (defaults to all photos).
    init(
        group: DuplicateGroup,
        photos: [PhotoInfo],
        reviewStatus: ReviewStatus = .unreviewed,
        selectedPhotoIds: Set<String>? = nil
    ) {
        self.group = group
        self.photos = photos
        self.reviewStatus = reviewStatus
        // Default to all photos selected if not specified
        self.selectedPhotoIds = selectedPhotoIds ?? Set(photos.map { $0.id })
    }
}

// MARK: - DuplicatesViewModel

/// View model for managing the duplicates browser.
///
/// This class provides:
/// - Loading and caching of duplicate groups and photos
/// - Navigation between groups
/// - Keeper swapping functionality
/// - Batch deletion operations
/// - Export report generation
@MainActor
@Observable
final class DuplicatesViewModel {

    // MARK: - State

    /// All duplicate groups.
    private(set) var groups: [GroupInfo] = []

    /// Currently selected group ID.
    var selectedGroupId: Int64? {
        didSet {
            if let id = selectedGroupId, oldValue != id {
                loadPhotosForSelectedGroup()
            }
        }
    }

    /// Set of reviewed group IDs.
    private(set) var reviewedGroupIds: Set<Int64> = []

    /// Whether trust mode is enabled (auto-confirm keeper suggestions).
    var trustModeEnabled: Bool = false

    /// Result of a cleanup operation.
    struct CleanupResult {
        let photosDeleted: Int
        let sizeFreed: Int64
        let wasLastGroup: Bool
        let wasCancelled: Bool

        /// Convenience initializer for non-cancelled results (backwards compatibility)
        init(photosDeleted: Int, sizeFreed: Int64, wasLastGroup: Bool, wasCancelled: Bool = false) {
            self.photosDeleted = photosDeleted
            self.sizeFreed = sizeFreed
            self.wasLastGroup = wasLastGroup
            self.wasCancelled = wasCancelled
        }

        /// Result indicating user cancelled the operation
        static var cancelled: CleanupResult {
            CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: false, wasCancelled: true)
        }
    }

    /// Whether a deletion is in progress.
    private(set) var isDeletingInProgress: Bool = false

    /// Navigation lock to prevent concurrent auto-saves.
    private var isNavigationLocked: Bool = false

    /// Whether we're loading data.
    private(set) var isLoading: Bool = false

    /// The most recent error.
    private(set) var lastError: Error?

    /// Whether to show the error alert.
    var showErrorAlert: Bool = false

    /// Whether to show the deletion confirmation dialog.
    var showDeleteConfirmation: Bool = false

    /// Photo currently selected for large preview.
    var selectedPhotoId: String?

    // MARK: - Thumbnail Cache

    /// Cache for loaded thumbnails.
    @ObservationIgnored
    private var thumbnailCache: [String: NSImage] = [:]

    /// Date estimates by photo ID. Kept so that using a date does not change the list.
    private var dateEstimates: [String: [DateEstimate]] = [:]

    /// Thumbnail loading tasks.
    @ObservationIgnored
    private var loadingTasks: [String: Task<Void, Never>] = [:]

    /// In-flight thumbnail loads.
    @ObservationIgnored
    private var inFlightThumbnailIds: Set<String> = []

    /// Invalidation token for thumbnail updates.
    private(set) var thumbnailUpdateToken: Int = 0

    // MARK: - Full Resolution Cache

    /// Cache for full resolution images.
    @ObservationIgnored
    private var fullResolutionCache: [String: NSImage] = [:]

    /// Full resolution loading tasks.
    @ObservationIgnored
    private var fullResolutionLoadingTasks: [String: Task<NSImage?, Never>] = [:]

    /// Invalidation token for full resolution updates.
    private(set) var fullResolutionUpdateToken: Int = 0

    /// Debug logger for thumbnail/asset loading.
    @ObservationIgnored
    private let logger = Logger(subsystem: "com.photo-dedup", category: "DuplicatesViewModel")

    /// Enable verbose thumbnail loading logs.
    @ObservationIgnored
    private let debugLoggingEnabled = ProcessInfo.processInfo.environment["PHOTO_DEDUP_DEBUG_THUMBS"] == "1"

    /// Enable on-screen debug overlay (set PHOTO_DEDUP_DEBUG_OVERLAY=1 to enable).
    @ObservationIgnored
    private(set) var debugOverlayEnabled: Bool = {
        guard let value = ProcessInfo.processInfo.environment["PHOTO_DEDUP_DEBUG_OVERLAY"] else {
            return false
        }
        return value == "1"
    }()

    /// Thumbnail load start times (for debug logging).
    @ObservationIgnored
    private var thumbnailStartTimes: [String: ContinuousClock.Instant] = [:]

    /// Debug stats for on-screen overlay.
    private(set) var debugGroupIndex: Int = 0
    private(set) var debugGroupCount: Int = 0
    private(set) var debugGroupId: Int64?
    private(set) var debugAssetsFetched: Int = 0
    private(set) var debugAssetsRequested: Int = 0
    private(set) var debugAssetFetchMs: Double = 0
    private(set) var debugThumbnailsLoaded: Int = 0
    private(set) var debugThumbnailsFailed: Int = 0
    private(set) var debugThumbnailsInFlight: Int = 0
    private(set) var debugLastPhotoId: String = "-"
    private(set) var debugLastThumbnailMs: Double = 0

    /// Cache for fetched assets.
    @ObservationIgnored
    private var assetCache: [String: PHAsset] = [:]

    /// Background task for loading assets in group order.
    @ObservationIgnored
    private var assetLoadingTask: Task<Void, Never>?

    // MARK: - Dependencies

    /// Photo library manager.
    @ObservationIgnored
    private let photoLibrary: PhotoLibraryManager

    /// Database manager.
    @ObservationIgnored
    private let database: DatabaseManager

    // MARK: - Initialization

    /// Creates a DuplicatesViewModel with the specified dependencies.
    init(
        photoLibrary: PhotoLibraryManager = .shared,
        database: DatabaseManager = .shared
    ) {
        self.photoLibrary = photoLibrary
        self.database = database
    }

    // MARK: - Computed Properties

    /// Currently selected group.
    var selectedGroup: GroupInfo? {
        guard let id = selectedGroupId else { return nil }
        return groups.first { $0.id == id }
    }

    /// Number of reviewed groups.
    var reviewedCount: Int {
        reviewedGroupIds.count
    }

    /// Total number of groups.
    var totalGroups: Int {
        groups.count
    }

    /// Groups eligible for deletion based on current mode.
    /// - Normal mode: Only confirmed groups (in reviewedGroupIds)
    /// - Trust mode: All groups (skipped groups already have markedForDeletion = false)
    var groupsEligibleForDeletion: [GroupInfo] {
        if trustModeEnabled {
            return groups
        } else {
            return groups.filter { reviewedGroupIds.contains($0.id) }
        }
    }

    /// Total photos marked for deletion across eligible groups.
    var totalMarkedForDeletion: Int {
        groupsEligibleForDeletion.flatMap { $0.photosToDelete }.count
    }

    /// Total size of photos marked for deletion in eligible groups.
    var totalDeletionSize: Int64 {
        groupsEligibleForDeletion.reduce(0) { $0 + $1.totalDeletionSize }
    }

    /// Formatted total deletion size.
    var formattedDeletionSize: String {
        ByteCountFormatter.string(fromByteCount: totalDeletionSize, countStyle: .file)
    }

    // MARK: - Pending Batch Deletion Stats

    /// Count of deselected photos in reviewed groups pending batch deletion.
    /// Only counts photos from groups with `.reviewed` status that are not protected.
    var pendingDeletionCount: Int {
        groups
            .filter { $0.reviewStatus == .reviewed && !$0.isProtected }
            .reduce(0) { $0 + $1.deselectedPhotos.count }
    }

    /// Total size in bytes of photos pending batch deletion.
    /// Only sums sizes from deselected photos in groups with `.reviewed` status that are not protected.
    var pendingDeletionSize: Int64 {
        groups
            .filter { $0.reviewStatus == .reviewed && !$0.isProtected }
            .flatMap { $0.deselectedPhotos }
            .compactMap { $0.photo.fileSize }
            .reduce(0, +)
    }

    /// Formatted string for pending deletion size (e.g., "1.2 GB").
    var formattedPendingDeletionSize: String {
        ByteCountFormatter.string(fromByteCount: pendingDeletionSize, countStyle: .file)
    }

    /// Whether Photos.app has write permission for deletion operations.
    var hasPhotosWritePermission: Bool {
        photoLibrary.isAuthorized
    }

    /// Whether a permission request dialog is showing.
    var showPermissionRequest = false

    /// Requests Photos.app write permission if not already granted.
    ///
    /// - Returns: True if permission is granted or was already granted.
    @MainActor
    func requestPhotosPermission() async -> Bool {
        if hasPhotosWritePermission {
            return true
        }

        do {
            try await photoLibrary.requestAuthorization()
            return true
        } catch {
            // Permission denied or restricted
            showPermissionRequest = true
            return false
        }
    }

    /// Opens System Settings to the Photos privacy section.
    func openPhotosPrivacySettings() {
        if let url = PhotoLibraryError.systemSettingsURL {
            NSWorkspace.shared.open(url)
        }
    }

    /// Index of the currently selected group.
    var selectedGroupIndex: Int? {
        guard let id = selectedGroupId else { return nil }
        return groups.firstIndex { $0.id == id }
    }

    /// Whether there's a next group to navigate to.
    var hasNextGroup: Bool {
        guard let index = selectedGroupIndex else { return false }
        return index < groups.count - 1
    }

    /// Whether there's a previous group to navigate to.
    var hasPreviousGroup: Bool {
        guard let index = selectedGroupIndex else { return false }
        return index > 0
    }

    // MARK: - Data Loading

    /// Loads all duplicate groups from the database.
    func loadGroups() async {
        isLoading = true

        do {
            assetLoadingTask?.cancel()
            assetLoadingTask = nil
            assetCache.removeAll()
            dateEstimates.removeAll()
            clearThumbnailCache()
            resetDebugStats()

            // Ensure database is open
            if !database.isOpen {
                try database.open()
            }

            // Fetch all groups
            let dbGroups = try database.fetchAllDuplicateGroups()

            // Fetch photo info from database
            let photos = try database.fetchAllPhotos()
            let photoMap = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

            // Build group info objects
            var groupInfos: [GroupInfo] = []

            for group in dbGroups {
                var photoInfos: [PhotoInfo] = []

                for member in group.members {
                    let photo = photoMap[member.photoId] ?? Photo(id: member.photoId)

                    let photoInfo = PhotoInfo(
                        photo: photo,
                        asset: nil,
                        isKeeper: member.isKeeper,
                        keeperReason: member.keeperReason,
                        markedForDeletion: !member.isKeeper
                    )
                    photoInfos.append(photoInfo)
                }

                // Sort photos: keeper first, then by quality score
                photoInfos.sort { p1, p2 in
                    if p1.isKeeper != p2.isKeeper {
                        return p1.isKeeper
                    }
                    return (p1.photo.qualityScore ?? 0) > (p2.photo.qualityScore ?? 0)
                }

                // Load persisted review status from database
                let persistedReviewStatusString = try database.fetchGroupReviewStatus(groupId: group.groupId)
                let reviewStatus: ReviewStatus
                switch persistedReviewStatusString {
                case "reviewed":
                    reviewStatus = .reviewed
                    reviewedGroupIds.insert(group.groupId) // Keep in sync
                case "skipped":
                    reviewStatus = .skipped
                default:
                    reviewStatus = .unreviewed
                }

                // Load persisted selected photo IDs from database
                let persistedSelectedPhotoIds = try database.fetchGroupSelectedPhotos(groupId: group.groupId)
                let selectedPhotoIds: Set<String>
                if let persisted = persistedSelectedPhotoIds, !persisted.isEmpty {
                    selectedPhotoIds = Set(persisted)
                } else {
                    // Default: all photos selected (new group or legacy)
                    selectedPhotoIds = Set(photoInfos.map { $0.id })
                }

                let groupInfo = GroupInfo(
                    group: group,
                    photos: photoInfos,
                    reviewStatus: reviewStatus,
                    selectedPhotoIds: selectedPhotoIds
                )
                groupInfos.append(groupInfo)
            }

            groups = groupInfos

            // Auto-select first group if none selected
            if selectedGroupId == nil, let first = groups.first {
                selectedGroupId = first.id
            }

            startAssetLoading(for: groupInfos)
        } catch {
            handleError(error)
        }

        isLoading = false
    }

    /// Loads photos for the currently selected group.
    private func loadPhotosForSelectedGroup() {
        guard let group = selectedGroup else { return }

        // Start caching thumbnails for this group's photos
        let assets = group.photos.compactMap { $0.asset }
        let thumbnailSize = CGSize(width: 200, height: 200)
        photoLibrary.startCachingImages(for: assets, targetSize: thumbnailSize)
    }

    // MARK: - Thumbnail Loading

    /// Gets a cached thumbnail. Loading is handled by the background task in group order.
    func thumbnail(for photoId: String) -> NSImage? {
        _ = thumbnailUpdateToken
        return thumbnailCache[photoId]
    }

    /// Starts loading a thumbnail for a photo.
    private func loadThumbnail(for photoId: String) {
        guard beginThumbnailLoad(for: photoId) else { return }

        let task = Task { [weak self] in
            guard let self = self else { return }

            do {
                let asset: PHAsset
                if let cached = self.assetCache[photoId] {
                    asset = cached
                } else {
                    asset = try self.photoLibrary.fetchAsset(identifier: photoId)
                }
                let size = CGSize(width: 400, height: 400)
                let image = try await self.photoLibrary.fetchThumbnail(for: asset, size: size)

                await MainActor.run {
                    self.finishThumbnailLoad(for: photoId, image: image)
                    self.loadingTasks[photoId] = nil
                }
            } catch {
                await MainActor.run {
                    self.finishThumbnailLoad(for: photoId, image: nil)
                    self.loadingTasks[photoId] = nil
                }
            }
        }

        loadingTasks[photoId] = task
    }

    /// Clears the thumbnail cache.
    func clearThumbnailCache() {
        thumbnailCache.removeAll()
        loadingTasks.values.forEach { $0.cancel() }
        loadingTasks.removeAll()
        inFlightThumbnailIds.removeAll()
    }

    // MARK: - Date Estimation

    /// Lists likely dates: first a believable date from the group, then from similar photos. Changes nothing.
    func estimateDates(for photoId: String) async throws -> [DateEstimate] {
        if let cached = dateEstimates[photoId] { return cached }
        guard let group = selectedGroup?.photos.map(\.photo) else { return [] }
        let (database, photoLibrary) = (database, photoLibrary)

        let estimates = try await Task.detached(priority: .userInitiated) {
            let currentIds = try await photoLibrary.fetchAllPhotoIds()
            let library = try database.fetchAllPhotos().filter { currentIds.contains($0.id) }

            var embedding = library.first { $0.id == photoId }?.embedding
            if embedding == nil {
                // Scans do not compute embeddings for exact duplicates.
                let asset = try photoLibrary.fetchAsset(identifier: photoId)
                embedding = try await SimilarityEngine.shared
                    .generateEmbeddings(for: [asset], using: photoLibrary) { _, _ in }[photoId]
            }
            guard let embedding else { throw SimilarityEngineError.featurePrintCreationFailed }
            let estimator = DateEstimator()
            // Only the dates matter here, so skip the content analysis that similar shots would need.
            let candidates = await KeeperRecommender(photoLibrary: photoLibrary)
                .candidates(for: group, areExactCopies: true)
            let similar = estimator.estimate(embedding: embedding, group: group, library: library)
            return Array(([estimator.groupEstimate(candidates)].compactMap { $0 } + similar).prefix(DateEstimator.maxEstimates))
        }.value
        dateEstimates[photoId] = estimates
        return estimates
    }

    /// Changes the date of photos in the Photos library. The user must have confirmed it.
    func setDate(_ date: Date, for photoIds: [String]) async throws {
        let assets = try photoIds.map(photoLibrary.fetchAsset)
        try await photoLibrary.setCreationDate(date, for: assets)

        for groupIndex in groups.indices {
            for photoIndex in groups[groupIndex].photos.indices
            where photoIds.contains(groups[groupIndex].photos[photoIndex].id) {
                groups[groupIndex].photos[photoIndex].photo.createdAt = date
            }
        }
        do {
            for photoId in photoIds {
                try database.updatePhotoDate(id: photoId, date: date)
            }
        } catch {
            handleError(error)
        }
    }

    /// Loads the thumbnail of a photo that supports an estimate.
    func loadEstimateThumbnail(for photoId: String) async -> NSImage? {
        guard let asset = try? photoLibrary.fetchAsset(identifier: photoId) else { return nil }
        return try? await photoLibrary.fetchThumbnail(for: asset, size: CGSize(width: 200, height: 200))
    }

    // MARK: - Full Resolution Loading

    /// Gets a cached full resolution image if available.
    ///
    /// - Parameter photoId: The ID of the photo.
    /// - Returns: The cached full resolution image, or nil if not loaded yet.
    func fullResolutionImage(for photoId: String) -> NSImage? {
        _ = fullResolutionUpdateToken
        return fullResolutionCache[photoId]
    }

    /// Loads the full resolution image for a photo asynchronously.
    ///
    /// This method fetches the full resolution image data from the Photos library
    /// and creates an NSImage from it. The image is cached for future use.
    ///
    /// - Parameter photoId: The ID of the photo to load.
    /// - Returns: The full resolution image, or nil if loading failed.
    @discardableResult
    func loadFullResolutionImage(for photoId: String) async -> NSImage? {
        // Return cached image if available
        if let cached = fullResolutionCache[photoId] {
            return cached
        }

        // Check if already loading
        if let existingTask = fullResolutionLoadingTasks[photoId] {
            return await existingTask.value
        }

        // Start loading task
        let task = Task<NSImage?, Never> { [weak self] in
            guard let self = self else { return nil }

            do {
                // Get the asset
                let asset: PHAsset
                if let cached = self.assetCache[photoId] {
                    asset = cached
                } else {
                    asset = try self.photoLibrary.fetchAsset(identifier: photoId)
                }

                // Fetch full resolution image data
                let imageData = try await self.photoLibrary.fetchImageData(for: asset)

                // Create NSImage from data
                guard let image = NSImage(data: imageData) else {
                    return nil
                }

                // Cache the result
                await MainActor.run {
                    self.fullResolutionCache[photoId] = image
                    self.fullResolutionUpdateToken += 1
                    self.fullResolutionLoadingTasks[photoId] = nil
                }

                return image
            } catch {
                await MainActor.run {
                    self.fullResolutionLoadingTasks[photoId] = nil
                }
                return nil
            }
        }

        fullResolutionLoadingTasks[photoId] = task
        return await task.value
    }

    /// Clears the full resolution image cache.
    func clearFullResolutionCache() {
        fullResolutionLoadingTasks.values.forEach { $0.cancel() }
        fullResolutionLoadingTasks.removeAll()
        fullResolutionCache.removeAll()
    }

    /// Loads PHAssets in the same order as the groups are displayed.
    private func startAssetLoading(for groupInfos: [GroupInfo]) {
        guard !groupInfos.isEmpty else { return }

        assetLoadingTask?.cancel()
        let photoLibrary = self.photoLibrary
        assetLoadingTask = Task.detached { [weak self] in
            guard let self = self else { return }

            if self.debugLoggingEnabled {
                self.logger.info("Asset loading started for \(groupInfos.count, privacy: .public) groups")
            }

            for (groupIndex, group) in groupInfos.enumerated() {
                if Task.isCancelled {
                    break
                }

                let assetFetchStart = ContinuousClock.now
                let photoIds = group.photos.map { $0.id }
                let assets = photoLibrary.fetchAssets(identifiers: photoIds)
                if self.debugLoggingEnabled {
                    let elapsed = assetFetchStart.duration(to: .now)
                    self.logger.info("Group \(group.id, privacy: .public) (\(groupIndex + 1, privacy: .public)/\(groupInfos.count, privacy: .public)) asset fetch: \(assets.count, privacy: .public)/\(photoIds.count, privacy: .public) in \(Self.milliseconds(elapsed), privacy: .public)ms")
                }
                if assets.isEmpty {
                    continue
                }

                await MainActor.run {
                    if self.debugOverlayEnabled {
                        self.debugGroupIndex = groupIndex + 1
                        self.debugGroupCount = groupInfos.count
                        self.debugGroupId = group.id
                        self.debugAssetsFetched = assets.count
                        self.debugAssetsRequested = photoIds.count
                        self.debugAssetFetchMs = Self.milliseconds(assetFetchStart.duration(to: .now))
                    }

                    guard let groupIndex = self.groups.firstIndex(where: { $0.id == group.id }) else {
                        return
                    }

                    self.assetCache.merge(assets) { current, _ in current }

                    for photoIndex in self.groups[groupIndex].photos.indices {
                        let photoId = self.groups[groupIndex].photos[photoIndex].id
                        self.groups[groupIndex].photos[photoIndex].asset = assets[photoId]
                    }

                    if self.groups[groupIndex].id == self.selectedGroupId {
                        self.loadPhotosForSelectedGroup()
                    }

                    self.thumbnailUpdateToken += 1
                }

                for photoId in photoIds {
                    if Task.isCancelled {
                        break
                    }

                    let shouldLoad = await MainActor.run {
                        self.beginThumbnailLoad(for: photoId)
                    }
                    if !shouldLoad {
                        continue
                    }

                    if self.debugLoggingEnabled {
                        await MainActor.run {
                            self.thumbnailStartTimes[photoId] = ContinuousClock.now
                        }
                        self.logger.info("Thumbnail start \(photoId, privacy: .public) (group \(group.id, privacy: .public))")
                    }

                    do {
                        let asset: PHAsset
                        if let cached = assets[photoId] {
                            asset = cached
                        } else {
                            asset = try photoLibrary.fetchAsset(identifier: photoId)
                        }
                        let size = CGSize(width: 400, height: 400)
                        let image = try await photoLibrary.fetchThumbnail(for: asset, size: size)

                        await MainActor.run {
                            self.finishThumbnailLoad(for: photoId, image: image)
                        }
                    } catch {
                        await MainActor.run {
                            self.finishThumbnailLoad(for: photoId, image: nil)
                        }
                    }
                }
            }
        }
    }

    private func beginThumbnailLoad(for photoId: String) -> Bool {
        if thumbnailCache[photoId] != nil {
            return false
        }
        if inFlightThumbnailIds.contains(photoId) {
            return false
        }
        inFlightThumbnailIds.insert(photoId)
        if debugOverlayEnabled {
            debugThumbnailsInFlight = inFlightThumbnailIds.count
        }
        return true
    }

    private func finishThumbnailLoad(for photoId: String, image: NSImage?) {
        if let image = image {
            thumbnailCache[photoId] = image
            thumbnailUpdateToken += 1
        }
        inFlightThumbnailIds.remove(photoId)

        if debugOverlayEnabled {
            debugThumbnailsInFlight = inFlightThumbnailIds.count
            debugLastPhotoId = photoId
        }

        if let start = thumbnailStartTimes[photoId] {
            let elapsed = start.duration(to: .now)
            if debugOverlayEnabled {
                debugLastThumbnailMs = Self.milliseconds(elapsed)
            }
            if debugLoggingEnabled {
                self.logger.info("Thumbnail finish \(photoId, privacy: .public) in \(Self.milliseconds(elapsed), privacy: .public)ms (cached: \(image != nil, privacy: .public))")
            }
        } else if debugLoggingEnabled {
            self.logger.info("Thumbnail finish \(photoId, privacy: .public) (cached: \(image != nil, privacy: .public))")
        }
        thumbnailStartTimes[photoId] = nil

        if debugOverlayEnabled {
            if image != nil {
                debugThumbnailsLoaded += 1
            } else {
                debugThumbnailsFailed += 1
            }
        }
    }

    private nonisolated static func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return (Double(components.seconds) * 1000.0) + (Double(components.attoseconds) / 1_000_000_000_000_000.0)
    }

    private func resetDebugStats() {
        debugGroupIndex = 0
        debugGroupCount = 0
        debugGroupId = nil
        debugAssetsFetched = 0
        debugAssetsRequested = 0
        debugAssetFetchMs = 0
        debugThumbnailsLoaded = 0
        debugThumbnailsFailed = 0
        debugThumbnailsInFlight = 0
        debugLastPhotoId = "-"
        debugLastThumbnailMs = 0
    }

    // MARK: - Group Navigation

    /// Saves the current group's state based on selection changes.
    ///
    /// This method implements auto-save on navigation:
    /// - If the group is protected, no changes are made.
    /// - If any photos have been deselected, the group is marked as `.reviewed`.
    /// - If no changes from default (all selected), the group is marked as `.skipped`.
    ///
    /// - Returns: `true` if save succeeded, `false` if navigation is locked.
    @discardableResult
    func saveCurrentGroupState() -> Bool {
        // Prevent concurrent saves
        guard !isNavigationLocked else { return false }

        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else {
            return true
        }

        let group = groups[groupIndex]

        // Protected groups are never auto-modified
        guard group.group.protectionStatus != .protected else {
            return true
        }

        // Already reviewed or skipped - don't re-process
        guard group.reviewStatus == .unreviewed else {
            return true
        }

        isNavigationLocked = true

        // Check if any photos have been deselected from the default (all selected)
        let allPhotoIds = Set(group.photos.map { $0.id })
        let hasDeselections = group.selectedPhotoIds != allPhotoIds

        let newStatus: ReviewStatus
        if hasDeselections {
            // User made selections - mark as reviewed
            newStatus = .reviewed
            reviewedGroupIds.insert(groupId)
        } else {
            // No changes from default - mark as skipped
            newStatus = .skipped
        }

        // Update local state
        groups[groupIndex].reviewStatus = newStatus

        // Persist review status to database
        do {
            try database.updateGroupReviewStatus(groupId: groupId, reviewStatus: newStatus.rawValue)
        } catch {
            handleError(error)
        }

        isNavigationLocked = false
        return true
    }

    /// Confirms the current group and moves to the next.
    func confirmGroup() {
        guard let id = selectedGroupId else { return }

        // Mark as reviewed
        reviewedGroupIds.insert(id)

        // Update group info
        if let index = groups.firstIndex(where: { $0.id == id }) {
            groups[index].reviewStatus = .reviewed
        }

        // Move to next group
        moveToNextGroup()
    }

    /// Keeps only the recommended photos and marks all others for deletion.
    ///
    /// This method:
    /// - Marks all non-keeper photos for deletion
    /// - Updates selection to only include the keepers
    /// - Marks the group as reviewed
    /// - Persists changes to database
    /// - Moves to the next group
    func keepRecommendation() {
        guard let id = selectedGroupId,
              let index = groups.firstIndex(where: { $0.id == id }) else { return }

        // Don't allow on protected groups
        guard groups[index].group.protectionStatus != .protected else { return }

        let keeperIds = groups[index].keepers.map(\.id)
        guard !keeperIds.isEmpty else { return }

        // Mark all non-keeper photos for deletion and update selection
        for photoIndex in groups[index].photos.indices {
            let isKeeper = groups[index].photos[photoIndex].isKeeper
            groups[index].photos[photoIndex].markedForDeletion = !isKeeper
        }

        // Update selection to only include the keepers
        groups[index].selectedPhotoIds = Set(keeperIds)

        // Mark as reviewed
        groups[index].reviewStatus = .reviewed
        reviewedGroupIds.insert(id)

        // Persist to database
        do {
            try database.updateGroupReviewStatus(groupId: id, reviewStatus: ReviewStatus.reviewed.rawValue)
            try database.updateGroupSelectedPhotos(groupId: id, photoIds: keeperIds)
        } catch {
            handleError(error)
        }

        // Note: Navigation is handled by the view to respect category filtering
    }

    /// Marks all photos in the current group for deletion.
    ///
    /// This method:
    /// - Marks all photos for deletion
    /// - Clears the selected photos set
    /// - Marks the group as reviewed
    /// - Persists changes to database
    /// Note: Navigation is handled by the view to respect category filtering
    func deleteAllInGroup() {
        guard let id = selectedGroupId,
              let index = groups.firstIndex(where: { $0.id == id }) else { return }

        // Don't allow on protected groups
        guard groups[index].group.protectionStatus != .protected else { return }

        // Mark all photos for deletion
        for photoIndex in groups[index].photos.indices {
            groups[index].photos[photoIndex].markedForDeletion = true
        }

        // Clear selection (all photos being deleted)
        groups[index].selectedPhotoIds = Set()

        // Mark as reviewed
        groups[index].reviewStatus = .reviewed
        reviewedGroupIds.insert(id)

        // Persist to database
        do {
            try database.updateGroupReviewStatus(groupId: id, reviewStatus: ReviewStatus.reviewed.rawValue)
            try database.updateGroupSelectedPhotos(groupId: id, photoIds: [])
        } catch {
            handleError(error)
        }
    }

    /// Skips the current group without marking duplicates.
    func skipGroup() {
        guard let id = selectedGroupId,
              let index = groups.firstIndex(where: { $0.id == id }) else { return }

        // Mark as skipped
        groups[index].reviewStatus = .skipped

        // Clear deletion marks for this group
        for photoIndex in groups[index].photos.indices {
            groups[index].photos[photoIndex].markedForDeletion = false
        }

        // Move to next group
        moveToNextGroup()
    }

    /// Moves to the next group in the list.
    ///
    /// Auto-saves the current group's state before navigating.
    func moveToNextGroup() {
        guard let currentIndex = selectedGroupIndex,
              currentIndex < groups.count - 1 else { return }

        // Auto-save current group state before navigation
        saveCurrentGroupState()

        selectedGroupId = groups[currentIndex + 1].id
    }

    /// Moves to the previous group in the list.
    ///
    /// Auto-saves the current group's state before navigating.
    func moveToPreviousGroup() {
        guard let currentIndex = selectedGroupIndex,
              currentIndex > 0 else { return }

        // Auto-save current group state before navigation
        saveCurrentGroupState()

        selectedGroupId = groups[currentIndex - 1].id
    }

    /// Selects a group by ID.
    ///
    /// Auto-saves the current group's state before switching to a different group.
    func selectGroup(_ groupId: Int64) {
        // Only auto-save if we're switching to a different group
        if selectedGroupId != nil && selectedGroupId != groupId {
            saveCurrentGroupState()
        }
        selectedGroupId = groupId
    }

    // MARK: - Keeper Management

    /// Swaps the keeper to a different photo.
    func swapKeeper(to photoId: String) {
        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else { return }

        // Update local state
        for photoIndex in groups[groupIndex].photos.indices {
            let isNewKeeper = groups[groupIndex].photos[photoIndex].id == photoId
            groups[groupIndex].photos[photoIndex].isKeeper = isNewKeeper
            groups[groupIndex].photos[photoIndex].keeperReason = nil
            groups[groupIndex].photos[photoIndex].markedForDeletion = !isNewKeeper
        }

        // Update database
        do {
            try database.updateGroupKeeper(groupId: groupId, keeperId: photoId)
        } catch {
            handleError(error)
        }
    }

    /// Selects a keeper by index (1-based for keyboard shortcuts).
    func selectKeeperByIndex(_ index: Int) {
        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }),
              index > 0,
              index <= groups[groupIndex].photos.count else { return }

        let photoId = groups[groupIndex].photos[index - 1].id
        swapKeeper(to: photoId)
    }

    // MARK: - Selection Toggle

    /// Toggles the selection state of a photo in the current group.
    ///
    /// If the photo is selected, it will be deselected. If deselected, it will be selected.
    /// Prevents deselecting the last remaining selected photo to ensure at least one stays selected.
    ///
    /// - Parameter photoId: The ID of the photo to toggle.
    func togglePhotoSelection(_ photoId: String) {
        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else { return }

        // Don't allow toggling in protected groups
        guard groups[groupIndex].group.protectionStatus != .protected else { return }

        var currentSelection = groups[groupIndex].selectedPhotoIds
        let wasDeselecting = currentSelection.contains(photoId)

        if wasDeselecting {
            // Attempting to deselect - check if this is the last selected photo
            if currentSelection.count <= 1 {
                // Cannot deselect the last photo - at least one must remain selected
                return
            }
            currentSelection.remove(photoId)
        } else {
            // Selecting a previously deselected photo
            currentSelection.insert(photoId)
        }

        // Update local selection state
        groups[groupIndex].selectedPhotoIds = currentSelection

        // Check if any photos are now deselected (marked for deletion)
        let allPhotoIds = Set(groups[groupIndex].photos.map { $0.id })
        let hasDeselections = currentSelection != allPhotoIds

        // Update review status: if any photo is deselected, group is "reviewed"
        let newStatus: ReviewStatus = hasDeselections ? .reviewed : .skipped
        if groups[groupIndex].reviewStatus != newStatus {
            groups[groupIndex].reviewStatus = newStatus

            // Update reviewedGroupIds tracking
            if newStatus == .reviewed {
                reviewedGroupIds.insert(groupId)
            } else {
                reviewedGroupIds.remove(groupId)
            }

            // Persist review status to database
            do {
                try database.updateGroupReviewStatus(groupId: groupId, reviewStatus: newStatus.rawValue)
            } catch {
                handleError(error)
            }
        }

        // Persist selection to database
        do {
            try database.updateGroupSelectedPhotos(
                groupId: groupId,
                photoIds: Array(currentSelection)
            )
        } catch {
            handleError(error)
        }
    }

    /// Toggles selection for a photo by index (1-based for keyboard shortcuts).
    ///
    /// - Parameter index: The 1-based index of the photo to toggle.
    func togglePhotoSelectionByIndex(_ index: Int) {
        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }),
              index > 0,
              index <= groups[groupIndex].photos.count else { return }

        let photoId = groups[groupIndex].photos[index - 1].id
        togglePhotoSelection(photoId)
    }

    // MARK: - Group Protection

    /// Protects a duplicate group by marking it as "Keep All".
    ///
    /// This method:
    /// - Sets the group's `protectionStatus` to `.protected`
    /// - Saves all photo IDs to the `protected_photos` table
    /// - Updates the database group protection status
    /// - Moves to the next group after protection
    ///
    /// - Parameter groupId: The ID of the group to protect.
    func protectGroup(_ groupId: Int64) {
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else { return }

        // Get all photo IDs in the group
        let photoIds = groups[groupIndex].photos.map { $0.id }
        let allPhotoIdsSet = Set(photoIds)

        do {
            // Save photo IDs to protected_photos table
            try database.saveProtectedPhotos(photoIds)

            // Update group protection status in database
            try database.updateGroupProtectionStatus(groupId: groupId, status: .protected)

            // Reset selection to "all selected" and persist (protected = keep all)
            try database.updateGroupSelectedPhotos(groupId: groupId, photoIds: photoIds)

            // Update local state - create a new group with:
            // - protection status = .protected
            // - reviewStatus reset to .unreviewed (protected groups aren't "reviewed")
            // - selectedPhotoIds reset to all photos (keep all)
            var updatedGroup = groups[groupIndex].group
            updatedGroup.protectionStatus = .protected
            groups[groupIndex] = GroupInfo(
                group: updatedGroup,
                photos: groups[groupIndex].photos,
                reviewStatus: .unreviewed,
                selectedPhotoIds: allPhotoIdsSet
            )

            // Remove from reviewedGroupIds since it's now protected
            reviewedGroupIds.remove(groupId)

            // Move to next group after protection
            moveToNextGroup()

        } catch {
            handleError(error)
        }
    }

    /// Unprotects a duplicate group, removing its "Keep All" protection.
    ///
    /// This method:
    /// - Sets the group's `protectionStatus` to `.none`
    /// - Sets the group's `reviewStatus` to `.unreviewed`
    /// - Removes photo IDs from the `protected_photos` table
    /// - Updates the database group protection status
    /// - The group returns to its original category (Easy/Similar via `mode` field)
    ///
    /// - Parameter groupId: The ID of the group to unprotect.
    func unprotectGroup(_ groupId: Int64) {
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else { return }

        // Get all photo IDs in the group
        let photoIds = groups[groupIndex].photos.map { $0.id }

        do {
            // Remove photo IDs from protected_photos table
            try database.removeProtectedPhotos(photoIds)

            // Update group protection status in database
            try database.updateGroupProtectionStatus(groupId: groupId, status: .none)

            // Update local state - create a new group with updated protection status
            var updatedGroup = groups[groupIndex].group
            updatedGroup.protectionStatus = .none

            // Reset to all photos selected (default state)
            let allPhotoIds = Set(groups[groupIndex].photos.map { $0.id })

            groups[groupIndex] = GroupInfo(
                group: updatedGroup,
                photos: groups[groupIndex].photos,
                reviewStatus: .unreviewed,  // Reset to unreviewed
                selectedPhotoIds: allPhotoIds  // Reset to all selected
            )

            // Remove from reviewed set if it was there
            reviewedGroupIds.remove(groupId)

        } catch {
            handleError(error)
        }
    }

    // MARK: - Deletion

    /// Deletes all marked photos from eligible groups.
    /// - Normal mode: Only deletes from confirmed groups (in reviewedGroupIds)
    /// - Trust mode: Deletes from all groups (skipped groups already have markedForDeletion = false)
    func deleteMarked() async {
        guard totalMarkedForDeletion > 0 else { return }

        isDeletingInProgress = true

        // Get IDs of groups eligible for deletion
        let eligibleGroupIds = Set(groupsEligibleForDeletion.map { $0.id })

        do {
            // Collect photos to delete only from eligible groups
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for group in groups where eligibleGroupIds.contains(group.id) {
                for photo in group.photosToDelete {
                    if let asset = photo.asset {
                        assetsToDelete.append(asset)
                        deletionEntries.append(DeletionLogEntry(
                            photoId: photo.id,
                            groupId: group.id,
                            fileSize: photo.photo.fileSize ?? 0
                        ))
                    }
                }
            }

            // Delete from Photos library
            try await photoLibrary.deletePhotos(assetsToDelete)

            // Log deletions
            try database.saveDeletionLogEntries(deletionEntries)

            // Clean up database: remove deleted photos from groups and remove empty groups
            let deletedPhotoIds = deletionEntries.map { $0.photoId }
            try database.deleteGroupMembers(photoIds: deletedPhotoIds)
            try database.cleanupSingleMemberGroups()

            // Rebuild groups array to ensure SwiftUI detects changes
            let deletedPhotoIdSet = Set(deletedPhotoIds)
            var updatedGroups: [GroupInfo] = []

            for group in groups {
                // Filter out deleted photos
                let remainingPhotos = group.photos.filter { !deletedPhotoIdSet.contains($0.id) }

                // Only keep groups with at least 2 photos
                if remainingPhotos.count >= 2 {
                    var updatedGroup = group
                    updatedGroup.photos = remainingPhotos
                    updatedGroups.append(updatedGroup)
                } else {
                    // Remove this group from reviewed set
                    reviewedGroupIds.remove(group.id)
                }
            }

            // Assign new array to trigger observation
            groups = updatedGroups

            // Update selection if needed
            if let id = selectedGroupId, !groups.contains(where: { $0.id == id }) {
                selectedGroupId = groups.first?.id
            }

        } catch {
            handleError(error)
        }

        isDeletingInProgress = false
    }

    /// Cleans all reviewed groups plus the current group (if not already reviewed)
    /// by first requesting Photos confirmation, then updating UI and database only after user confirms.
    /// - Returns: CleanupResult indicating outcome. If user cancels Photos dialog,
    ///   returns .cancelled with no state changes.
    func cleanAllReviewedGroupsWithConfirmation() async -> CleanupResult {
        // Prevent reentrant calls
        guard !isDeletingInProgress else {
            return .cancelled
        }

        // Get reviewed groups
        var groupsToClean = groups.filter { reviewedGroupIds.contains($0.id) }

        // Also include current group if it's not already reviewed (matches UI count)
        if let currentId = selectedGroupId,
           !reviewedGroupIds.contains(currentId),
           let currentGroup = groups.first(where: { $0.id == currentId }) {
            groupsToClean.append(currentGroup)
        }

        // If no groups to clean, nothing to do
        guard !groupsToClean.isEmpty else {
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: true, wasCancelled: false)
        }

        let groupIdsToClean = Set(groupsToClean.map { $0.id })
        let wasLastGroups = groupIdsToClean.count == groups.count

        // Collect all photos to delete from groups to clean
        var allPhotosToDelete: [PhotoInfo] = []
        var totalDeletionSize: Int64 = 0
        var photoToGroupMap: [String: Int64] = [:]

        for group in groupsToClean {
            let photosToDelete = group.photosToDelete
            allPhotosToDelete.append(contentsOf: photosToDelete)
            for photo in photosToDelete {
                totalDeletionSize += photo.photo.fileSize ?? 0
                photoToGroupMap[photo.id] = group.id
            }
        }

        // If nothing to delete, just remove groups and return
        if allPhotosToDelete.isEmpty {
            for groupId in groupIdsToClean {
                self.reviewedGroupIds.remove(groupId)
            }
            groups.removeAll { groupIdsToClean.contains($0.id) }

            if groups.isEmpty {
                selectedGroupId = nil
            } else if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
                selectedGroupId = groups.first?.id
            }

            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: wasLastGroups, wasCancelled: false)
        }

        isDeletingInProgress = true

        do {
            // Collect assets and log entries
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for photo in allPhotosToDelete {
                if let asset = photo.asset, let groupId = photoToGroupMap[photo.id] {
                    assetsToDelete.append(asset)
                    deletionEntries.append(DeletionLogEntry(
                        photoId: photo.id,
                        groupId: groupId,
                        fileSize: photo.photo.fileSize ?? 0
                    ))
                }
            }

            // Call Photos API - this shows the system confirmation dialog
            // If user cancels, this throws PhotoLibraryError.deletionCancelled
            try await photoLibrary.deletePhotos(assetsToDelete)

            // User confirmed - now update state

            // Log deletions
            try database.saveDeletionLogEntries(deletionEntries)

            // Clean up database
            let deletedPhotoIds = deletionEntries.map { $0.photoId }
            try database.deleteGroupMembers(photoIds: deletedPhotoIds)
            try database.cleanupSingleMemberGroups()

            // Remove groups from UI (only after successful deletion)
            for groupId in groupIdsToClean {
                self.reviewedGroupIds.remove(groupId)
            }
            groups.removeAll { groupIdsToClean.contains($0.id) }

            // Select next available group
            if groups.isEmpty {
                selectedGroupId = nil
            } else if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
                selectedGroupId = groups.first?.id
            }

            isDeletingInProgress = false

            return CleanupResult(
                photosDeleted: allPhotosToDelete.count,
                sizeFreed: totalDeletionSize,
                wasLastGroup: wasLastGroups,
                wasCancelled: false
            )

        } catch PhotoLibraryError.deletionCancelled {
            // User cancelled - no state changes, no error
            isDeletingInProgress = false
            return .cancelled
        } catch {
            // Real error occurred - show error to user
            isDeletingInProgress = false
            handleError(error)
            return .cancelled
        }
    }

    /// Cleans current group by first requesting Photos confirmation,
    /// then updating UI and database only after user confirms.
    private func cleanCurrentGroupWithConfirmation() async -> CleanupResult {
        // Prevent reentrant calls
        guard !isDeletingInProgress else {
            return .cancelled
        }

        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else {
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: true, wasCancelled: false)
        }

        let group = groups[groupIndex]
        let wasLastGroup = groups.count == 1
        let photosToDelete = group.photosToDelete
        let deletionSize = group.totalDeletionSize

        // If nothing to delete, just remove the group
        if photosToDelete.isEmpty {
            removeGroupAndAdvance(groupIndex: groupIndex, groupId: groupId)
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: wasLastGroup, wasCancelled: false)
        }

        isDeletingInProgress = true

        do {
            // Collect assets and log entries
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for photo in photosToDelete {
                if let asset = photo.asset {
                    assetsToDelete.append(asset)
                    deletionEntries.append(DeletionLogEntry(
                        photoId: photo.id,
                        groupId: groupId,
                        fileSize: photo.photo.fileSize ?? 0
                    ))
                }
            }

            // Call Photos API - shows system confirmation dialog
            try await photoLibrary.deletePhotos(assetsToDelete)

            // User confirmed - now update state

            // Log deletions
            try database.saveDeletionLogEntries(deletionEntries)

            // Clean up database
            let deletedPhotoIds = deletionEntries.map { $0.photoId }
            try database.deleteGroupMembers(photoIds: deletedPhotoIds)
            try database.cleanupSingleMemberGroups()

            // Remove group from UI (only after successful deletion)
            removeGroupAndAdvance(groupIndex: groupIndex, groupId: groupId)

            isDeletingInProgress = false

            return CleanupResult(
                photosDeleted: photosToDelete.count,
                sizeFreed: deletionSize,
                wasLastGroup: wasLastGroup,
                wasCancelled: false
            )

        } catch PhotoLibraryError.deletionCancelled {
            // User cancelled - no state changes, no error
            isDeletingInProgress = false
            return .cancelled
        } catch {
            // Real error occurred - show error to user
            isDeletingInProgress = false
            handleError(error)
            return .cancelled
        }
    }

    /// Performs immediate batch deletion of all duplicates in the given groups.
    /// Used by Results screen "Remove Duplicates" button after user confirms.
    /// Unlike cleanAllReviewedGroups, this does not show a toast or allow undo -
    /// the user already confirmed via the confirmation dialog.
    /// - Parameter groupsToDelete: The groups whose non-keeper photos should be deleted.
    /// - Returns: CleanupResult indicating total photos deleted and size freed.
    func deleteBatchImmediately(groups groupsToDelete: [GroupInfo]) async -> CleanupResult {
        guard !groupsToDelete.isEmpty else {
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: true)
        }

        isDeletingInProgress = true

        // Collect all photos to delete (non-keepers from each group)
        var allPhotosToDelete: [PhotoInfo] = []
        var totalDeletionSize: Int64 = 0
        var photoToGroupMap: [String: Int64] = [:]

        for group in groupsToDelete {
            // Get non-keeper photos (all photos except the keeper)
            let photosToDelete = group.photos.filter { !$0.isKeeper }
            allPhotosToDelete.append(contentsOf: photosToDelete)
            for photo in photosToDelete {
                totalDeletionSize += photo.photo.fileSize ?? 0
                photoToGroupMap[photo.id] = group.id
            }
        }

        guard !allPhotosToDelete.isEmpty else {
            isDeletingInProgress = false
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: true)
        }

        do {
            // Fetch assets for photos (they may not be loaded yet from Results screen)
            let photoIds = allPhotosToDelete.map { $0.id }
            let fetchedAssets = photoLibrary.fetchAssets(identifiers: photoIds)

            // Collect assets and log entries
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for photo in allPhotosToDelete {
                // Use fetched asset (not photo.asset which may be nil)
                if let asset = fetchedAssets[photo.id], let groupId = photoToGroupMap[photo.id] {
                    assetsToDelete.append(asset)
                    deletionEntries.append(DeletionLogEntry(
                        photoId: photo.id,
                        groupId: groupId,
                        fileSize: photo.photo.fileSize ?? 0
                    ))
                }
            }

            // Delete from Photos library
            try await photoLibrary.deletePhotos(assetsToDelete)

            // Log deletions
            try database.saveDeletionLogEntries(deletionEntries)

            // Clean up database
            let deletedPhotoIds = deletionEntries.map { $0.photoId }
            try database.deleteGroupMembers(photoIds: deletedPhotoIds)
            try database.cleanupSingleMemberGroups()

            // Remove these groups from in-memory state
            let deletedGroupIds = Set(groupsToDelete.map { $0.id })
            groups.removeAll { deletedGroupIds.contains($0.id) }
            for groupId in deletedGroupIds {
                reviewedGroupIds.remove(groupId)
            }

            // Update selection if needed
            if let id = selectedGroupId, !groups.contains(where: { $0.id == id }) {
                selectedGroupId = groups.first?.id
            }

        } catch PhotoLibraryError.deletionCancelled {
            // User cancelled Photos confirmation - no state changes
            isDeletingInProgress = false
            return .cancelled
        } catch {
            isDeletingInProgress = false
            handleError(error)
            return .cancelled
        }

        isDeletingInProgress = false

        return CleanupResult(
            photosDeleted: allPhotosToDelete.count,
            sizeFreed: totalDeletionSize,
            wasLastGroup: groups.isEmpty
        )
    }

    /// Removes a group from the UI and advances selection to the next group.
    /// - Parameters:
    ///   - groupIndex: The index of the group to remove.
    ///   - groupId: The ID of the group to remove.
    private func removeGroupAndAdvance(groupIndex: Int, groupId: Int64) {
        // Remove from reviewed set
        reviewedGroupIds.remove(groupId)

        // Remove group from array
        groups.remove(at: groupIndex)

        // Select next group (or previous if at end, or nil if empty)
        if groups.isEmpty {
            selectedGroupId = nil
        } else if groupIndex < groups.count {
            // Select the group that's now at the same index (the "next" group)
            selectedGroupId = groups[groupIndex].id
        } else {
            // We were at the end, select the previous (now last) group
            selectedGroupId = groups[groupIndex - 1].id
        }
    }

    // MARK: - Clean Batch Operations

    /// Collects photos pending deletion from reviewed groups.
    ///
    /// Only includes deselected photos from groups with `.reviewed` status that are not protected.
    /// Protected and skipped groups are excluded.
    ///
    /// - Returns: Array of tuples containing group ID and photos to delete.
    func collectPendingDeletions() -> [(groupId: Int64, photos: [PhotoInfo])] {
        groups
            .filter { $0.reviewStatus == .reviewed && !$0.isProtected }
            .compactMap { group -> (groupId: Int64, photos: [PhotoInfo])? in
                let deselected = group.deselectedPhotos
                guard !deselected.isEmpty else { return nil }
                return (groupId: group.id, photos: deselected)
            }
    }

    /// Calculates which groups should be protected vs removed after batch deletion.
    ///
    /// Groups with 2+ photos remaining after deletion are marked for protection.
    /// Groups with <2 photos remaining are marked for removal.
    ///
    /// - Parameter deletions: Array of tuples containing group ID and photos to delete.
    /// - Returns: Tuple of group IDs to protect and group IDs to remove.
    private func calculateGroupOutcomes(
        _ deletions: [(groupId: Int64, photos: [PhotoInfo])]
    ) -> (groupsToProtect: Set<Int64>, groupsToRemove: Set<Int64>) {
        var groupsToProtect = Set<Int64>()
        var groupsToRemove = Set<Int64>()

        for (groupId, photosToDelete) in deletions {
            guard let group = groups.first(where: { $0.id == groupId }) else { continue }
            let remainingCount = group.photos.count - photosToDelete.count

            if remainingCount >= 2 {
                groupsToProtect.insert(groupId)
            } else {
                groupsToRemove.insert(groupId)
            }
        }
        return (groupsToProtect, groupsToRemove)
    }

    /// Executes batch deletion using the Photos.app API.
    ///
    /// - Parameter deletions: Array of tuples containing group ID and photos to delete.
    /// - Returns: CleanupResult indicating success or cancellation.
    /// - Throws: PhotoLibraryError if deletion fails.
    private func executeCleanBatch(_ deletions: [(groupId: Int64, photos: [PhotoInfo])]) async throws -> CleanupResult {
        // Flatten all photos to delete
        var allPhotosToDelete: [PhotoInfo] = []
        var totalDeletionSize: Int64 = 0
        var photoToGroupMap: [String: Int64] = [:]

        for (groupId, photos) in deletions {
            allPhotosToDelete.append(contentsOf: photos)
            for photo in photos {
                totalDeletionSize += photo.photo.fileSize ?? 0
                photoToGroupMap[photo.id] = groupId
            }
        }

        guard !allPhotosToDelete.isEmpty else {
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: groups.isEmpty)
        }

        // Fetch assets for photos
        let photoIds = allPhotosToDelete.map { $0.id }
        let fetchedAssets = photoLibrary.fetchAssets(identifiers: photoIds)

        // Collect assets and log entries
        var assetsToDelete: [PHAsset] = []
        var deletionEntries: [DeletionLogEntry] = []

        for photo in allPhotosToDelete {
            // Use fetched asset (photo.asset may be nil if not loaded)
            let asset = fetchedAssets[photo.id] ?? photo.asset
            if let asset = asset, let groupId = photoToGroupMap[photo.id] {
                assetsToDelete.append(asset)
                deletionEntries.append(DeletionLogEntry(
                    photoId: photo.id,
                    groupId: groupId,
                    fileSize: photo.photo.fileSize ?? 0
                ))
            }
        }

        // Call Photos API - shows system confirmation dialog
        try await photoLibrary.deletePhotos(assetsToDelete)

        // User confirmed - log deletions
        try database.saveDeletionLogEntries(deletionEntries)

        // Clean up database
        let deletedPhotoIds = deletionEntries.map { $0.photoId }
        try database.deleteGroupMembers(photoIds: deletedPhotoIds)
        try database.cleanupSingleMemberGroups()

        // Calculate actual deleted size from entries (only photos with valid assets)
        let actualSizeFreed = deletionEntries.reduce(Int64(0)) { $0 + $1.fileSize }

        return CleanupResult(
            photosDeleted: assetsToDelete.count,
            sizeFreed: actualSizeFreed,
            wasLastGroup: false // Will be updated by cleanupAfterBatch
        )
    }

    /// Cleans up UI state after a batch deletion.
    ///
    /// - Parameter deletedGroupIds: Set of group IDs that were cleaned.
    private func cleanupAfterBatch(_ deletedGroupIds: Set<Int64>) {
        // Remove cleaned groups from UI
        groups.removeAll { deletedGroupIds.contains($0.id) }

        // Reset reviewedGroupIds for cleaned groups
        for groupId in deletedGroupIds {
            reviewedGroupIds.remove(groupId)
        }

        // Update selection if needed
        if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
            selectedGroupId = groups.first?.id
        }
    }

    /// Protects groups after batch deletion, updating database and UI state.
    ///
    /// This method is called for groups that still have 2+ photos remaining after
    /// deletion. It marks the remaining photos as protected so they won't be
    /// suggested for deletion in future scans.
    ///
    /// - Parameters:
    ///   - groupIds: Set of group IDs to protect.
    ///   - deletedPhotoIds: Set of photo IDs that were deleted.
    private func protectGroupsAfterBatch(_ groupIds: Set<Int64>, deletedPhotoIds: Set<String>) {
        for groupId in groupIds {
            guard let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else { continue }
            let group = groups[groupIndex]

            // Filter out deleted photos
            let remainingPhotos = group.photos.filter { !deletedPhotoIds.contains($0.id) }
            let remainingPhotoIds = remainingPhotos.map { $0.id }

            do {
                // Update database
                try database.saveProtectedPhotos(remainingPhotoIds)
                try database.updateGroupProtectionStatus(groupId: groupId, status: .protected)
                try database.updateGroupSelectedPhotos(groupId: groupId, photoIds: remainingPhotoIds)

                // Update in-memory state
                var updatedGroup = group.group
                updatedGroup.protectionStatus = .protected

                groups[groupIndex] = GroupInfo(
                    group: updatedGroup,
                    photos: remainingPhotos,
                    reviewStatus: .unreviewed,
                    selectedPhotoIds: Set(remainingPhotoIds)
                )
                reviewedGroupIds.remove(groupId)
            } catch {
                // Log error but continue processing other groups
                logger.error("Failed to protect group \(groupId): \(error)")
            }
        }
    }

    /// Executes a batch deletion of all photos pending in reviewed groups.
    ///
    /// This method:
    /// 1. Collects deselected photos from reviewed groups
    /// 2. Calls Photos.app deletion API (shows system confirmation)
    /// 3. Logs deletions to database
    /// 4. Removes cleaned groups from UI
    ///
    /// - Returns: CleanupResult with count and size deleted, or cancelled if user cancelled.
    func cleanBatch() async -> CleanupResult {
        // Prevent reentrant calls
        guard !isDeletingInProgress else {
            return .cancelled
        }

        // Collect pending deletions
        let deletions = collectPendingDeletions()

        guard !deletions.isEmpty else {
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: groups.isEmpty)
        }

        // Categorize groups by outcome: protect (2+ remaining) vs remove (<2 remaining)
        let (groupsToProtect, groupsToRemove) = calculateGroupOutcomes(deletions)
        let willBeLastGroups = groupsToRemove.count == groups.count && groupsToProtect.isEmpty

        isDeletingInProgress = true

        do {
            // Execute deletion
            var result = try await executeCleanBatch(deletions)

            // Collect deleted photo IDs for filtering
            let deletedPhotoIds = Set(deletions.flatMap { $0.photos.map { $0.id } })

            // Protect groups with 2+ remaining photos
            if !groupsToProtect.isEmpty {
                protectGroupsAfterBatch(groupsToProtect, deletedPhotoIds: deletedPhotoIds)
            }

            // Only remove groups with <2 remaining photos
            cleanupAfterBatch(groupsToRemove)

            // Update wasLastGroup based on remaining groups
            result = CleanupResult(
                photosDeleted: result.photosDeleted,
                sizeFreed: result.sizeFreed,
                wasLastGroup: groups.isEmpty || willBeLastGroups,
                wasCancelled: false
            )

            isDeletingInProgress = false
            return result

        } catch PhotoLibraryError.deletionCancelled {
            // User cancelled - no state changes
            isDeletingInProgress = false
            return .cancelled

        } catch {
            // Real error occurred - show error to user
            isDeletingInProgress = false
            handleError(error)
            return .cancelled
        }
    }

    // MARK: - Export

    /// Exports a report of duplicate findings.
    func exportReport() {
        // Create report content
        var report = """
        Photo Dedup - Duplicate Report
        Generated: \(DateFormatter.localizedString(from: Date(), dateStyle: .long, timeStyle: .medium))

        Summary:
        - Total Groups: \(totalGroups)
        - Reviewed Groups: \(reviewedCount)
        - Photos Marked for Deletion: \(totalMarkedForDeletion)
        - Space to be Freed: \(formattedDeletionSize)

        ---

        """

        for (index, group) in groups.enumerated() {
            report += """

            Group \(index + 1) (\(group.group.mode == .exact ? "Exact Match" : "Similar"))
            Photos: \(group.photos.count)
            Status: \(group.isReviewed ? "Reviewed" : "Pending")

            """

            for (photoIndex, photo) in group.photos.enumerated() {
                let status = photo.isKeeper ? "KEEP" : (photo.markedForDeletion ? "DELETE" : "SKIP")
                report += """
                  \(photoIndex + 1). [\(status)] \(photo.id)
                     Resolution: \(photo.resolution)
                     Size: \(photo.formattedFileSize)
                     Date: \(photo.formattedDate)

                """
            }

            report += "---\n"
        }

        // Show save panel
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [UTType.plainText]
        savePanel.nameFieldStringValue = "duplicate-report.txt"
        savePanel.title = "Export Duplicate Report"

        savePanel.begin { response in
            if response == .OK, let url = savePanel.url {
                do {
                    try report.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    Task { @MainActor in
                        self.handleError(error)
                    }
                }
            }
        }
    }

    // MARK: - Error Handling

    /// Handles an error.
    private func handleError(_ error: Error) {
        lastError = error
        showErrorAlert = true
    }

    /// Clears the error state.
    func clearError() {
        lastError = nil
        showErrorAlert = false
    }
}
