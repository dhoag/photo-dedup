import Foundation
import Photos
import AppKit
import UniformTypeIdentifiers
import OSLog
import PhotoDedupCore

// MARK: - Photo Info

/// Extended photo information for display in the UI.
struct PhotoInfo: Identifiable, Equatable {
    /// The photo model from the database.
    let photo: Photo

    /// The PHAsset for thumbnail loading.
    var asset: PHAsset?

    /// Whether this photo is the keeper.
    var isKeeper: Bool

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

    /// Whether this group has been reviewed.
    var isReviewed: Bool

    var id: Int64 { group.groupId }

    /// The keeper photo.
    var keeper: PhotoInfo? {
        photos.first { $0.isKeeper }
    }

    /// Photos marked for deletion.
    var photosToDelete: [PhotoInfo] {
        photos.filter { $0.markedForDeletion }
    }

    /// Total size to be freed.
    var totalDeletionSize: Int64 {
        photosToDelete.compactMap { $0.photo.fileSize }.reduce(0, +)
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

    // MARK: - Undo Support

    /// Information about a pending cleanup operation (deletion is delayed for undo).
    struct PendingCleanupInfo {
        let groupId: Int64
        let photosToDelete: [PhotoInfo]
        let deletionSize: Int64
        let groupInfo: GroupInfo  // Snapshot of the group before removal from UI
    }

    /// Information about a pending batch cleanup operation (multiple groups).
    struct PendingBatchCleanupInfo {
        let groupIds: [Int64]
        let photosToDelete: [PhotoInfo]
        let deletionSize: Int64
        let groupInfos: [GroupInfo]  // Snapshots of groups before removal from UI
    }

    /// Pending cleanup that hasn't been committed yet (allows undo).
    private var pendingCleanup: PendingCleanupInfo?

    /// Pending batch cleanup for multiple groups (allows undo).
    private var pendingBatchCleanup: PendingBatchCleanupInfo?

    /// Task for the delayed deletion commit.
    @ObservationIgnored
    private var pendingDeletionTask: Task<Void, Never>?

    /// Toast manager for showing cleanup notifications.
    let toastManager = ToastManager()

    /// Result of a cleanup operation.
    struct CleanupResult {
        let photosDeleted: Int
        let sizeFreed: Int64
        let wasLastGroup: Bool
    }

    /// Whether a deletion is in progress.
    private(set) var isDeletingInProgress: Bool = false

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

    /// Thumbnail loading tasks.
    @ObservationIgnored
    private var loadingTasks: [String: Task<Void, Never>] = [:]

    /// In-flight thumbnail loads.
    @ObservationIgnored
    private var inFlightThumbnailIds: Set<String> = []

    /// Invalidation token for thumbnail updates.
    private(set) var thumbnailUpdateToken: Int = 0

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

                let groupInfo = GroupInfo(
                    group: group,
                    photos: photoInfos,
                    isReviewed: reviewedGroupIds.contains(group.groupId)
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

    /// Confirms the current group and moves to the next.
    func confirmGroup() {
        guard let id = selectedGroupId else { return }

        // Mark as reviewed
        reviewedGroupIds.insert(id)

        // Update group info
        if let index = groups.firstIndex(where: { $0.id == id }) {
            groups[index].isReviewed = true
        }

        // Move to next group
        moveToNextGroup()
    }

    /// Skips the current group without marking duplicates.
    func skipGroup() {
        guard let id = selectedGroupId,
              let index = groups.firstIndex(where: { $0.id == id }) else { return }

        // Clear deletion marks for this group
        for photoIndex in groups[index].photos.indices {
            groups[index].photos[photoIndex].markedForDeletion = false
        }

        // Move to next group
        moveToNextGroup()
    }

    /// Moves to the next group in the list.
    func moveToNextGroup() {
        guard let currentIndex = selectedGroupIndex,
              currentIndex < groups.count - 1 else { return }

        selectedGroupId = groups[currentIndex + 1].id
    }

    /// Moves to the previous group in the list.
    func moveToPreviousGroup() {
        guard let currentIndex = selectedGroupIndex,
              currentIndex > 0 else { return }

        selectedGroupId = groups[currentIndex - 1].id
    }

    /// Selects a group by ID.
    func selectGroup(_ groupId: Int64) {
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

    /// Cleans the current group by storing pending cleanup info, removing from UI,
    /// and scheduling delayed deletion with undo support.
    /// - Returns: CleanupResult indicating what was cleaned and if it was the last group.
    func cleanCurrentGroup() -> CleanupResult {
        guard let groupId = selectedGroupId,
              let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else {
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: true)
        }

        let group = groups[groupIndex]
        let wasLastGroup = groups.count == 1
        let photosToDelete = group.photosToDelete
        let deletionSize = group.totalDeletionSize

        // If nothing to delete, just remove the group and advance
        if photosToDelete.isEmpty {
            removeGroupAndAdvance(groupIndex: groupIndex, groupId: groupId)
            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: wasLastGroup)
        }

        // Cancel any existing pending deletion
        pendingDeletionTask?.cancel()

        // Store pending cleanup info (don't delete yet)
        pendingCleanup = PendingCleanupInfo(
            groupId: groupId,
            photosToDelete: photosToDelete,
            deletionSize: deletionSize,
            groupInfo: group
        )

        // Remove group from UI and advance to next
        removeGroupAndAdvance(groupIndex: groupIndex, groupId: groupId)

        // Show toast with undo action
        let photoCount = photosToDelete.count
        let sizeString = ByteCountFormatter.string(fromByteCount: deletionSize, countStyle: .file)
        toastManager.show(
            message: "Deleting \(photoCount) photo\(photoCount == 1 ? "" : "s") (\(sizeString))",
            undoAction: { [weak self] in
                self?.undoPendingCleanup()
            }
        )

        // Schedule delayed commit
        pendingDeletionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))

            // Check if task was cancelled (user pressed undo)
            guard !Task.isCancelled else { return }

            await self?.commitPendingCleanup()
        }

        return CleanupResult(
            photosDeleted: photoCount,
            sizeFreed: deletionSize,
            wasLastGroup: wasLastGroup
        )
    }

    /// Cleans all reviewed groups by storing pending batch cleanup info, removing from UI,
    /// and scheduling delayed deletion with undo support. Remains on review screen.
    /// - Returns: CleanupResult indicating total photos cleaned and if all groups were cleaned.
    func cleanAllReviewedGroups() -> CleanupResult {
        // Get reviewed groups
        let reviewedGroups = groups.filter { reviewedGroupIds.contains($0.id) }

        guard !reviewedGroups.isEmpty else {
            // No reviewed groups, just clean current group
            return cleanCurrentGroup()
        }

        let wasLastGroups = reviewedGroups.count == groups.count

        // Collect all photos to delete from reviewed groups
        var allPhotosToDelete: [PhotoInfo] = []
        var totalDeletionSize: Int64 = 0

        for group in reviewedGroups {
            allPhotosToDelete.append(contentsOf: group.photosToDelete)
            totalDeletionSize += group.totalDeletionSize
        }

        // If nothing to delete, just remove the groups and advance
        if allPhotosToDelete.isEmpty {
            let reviewedGroupIds = Set(reviewedGroups.map { $0.id })
            for groupId in reviewedGroupIds {
                self.reviewedGroupIds.remove(groupId)
            }
            groups.removeAll { reviewedGroupIds.contains($0.id) }

            // Select next available group
            if groups.isEmpty {
                selectedGroupId = nil
            } else if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
                selectedGroupId = groups.first?.id
            }

            return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: wasLastGroups)
        }

        // Cancel any existing pending deletion
        pendingDeletionTask?.cancel()
        pendingCleanup = nil

        // Store pending batch cleanup info (don't delete yet)
        pendingBatchCleanup = PendingBatchCleanupInfo(
            groupIds: reviewedGroups.map { $0.id },
            photosToDelete: allPhotosToDelete,
            deletionSize: totalDeletionSize,
            groupInfos: reviewedGroups
        )

        // Remove reviewed groups from UI
        let reviewedGroupIdSet = Set(reviewedGroups.map { $0.id })
        for groupId in reviewedGroupIdSet {
            self.reviewedGroupIds.remove(groupId)
        }
        groups.removeAll { reviewedGroupIdSet.contains($0.id) }

        // Select next available group
        if groups.isEmpty {
            selectedGroupId = nil
        } else if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
            selectedGroupId = groups.first?.id
        }

        // Show toast with undo action
        let photoCount = allPhotosToDelete.count
        let sizeString = ByteCountFormatter.string(fromByteCount: totalDeletionSize, countStyle: .file)
        toastManager.show(
            message: "Deleting \(photoCount) photo\(photoCount == 1 ? "" : "s") (\(sizeString))",
            undoAction: { [weak self] in
                self?.undoPendingBatchCleanup()
            }
        )

        // Schedule delayed commit
        pendingDeletionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))

            // Check if task was cancelled (user pressed undo)
            guard !Task.isCancelled else { return }

            await self?.commitPendingBatchCleanup()
        }

        return CleanupResult(
            photosDeleted: photoCount,
            sizeFreed: totalDeletionSize,
            wasLastGroup: wasLastGroups
        )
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

        } catch {
            handleError(error)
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

    // MARK: - Undo Operations

    /// Undoes the pending cleanup operation by canceling the delayed deletion
    /// and restoring the group to the UI.
    func undoPendingCleanup() {
        guard let cleanup = pendingCleanup else { return }

        // Cancel the pending deletion task
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil

        // Restore group to UI at the beginning
        groups.insert(cleanup.groupInfo, at: 0)
        selectedGroupId = cleanup.groupId

        // Clear pending cleanup
        pendingCleanup = nil

        toastManager.dismiss()
        toastManager.show(message: "Restored \(cleanup.photosToDelete.count) photos")
    }

    /// Commits the pending cleanup by actually deleting the photos.
    /// Called automatically after toast timeout if not undone.
    private func commitPendingCleanup() async {
        guard let cleanup = pendingCleanup else { return }

        isDeletingInProgress = true

        do {
            // Collect assets and log entries
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for photo in cleanup.photosToDelete {
                if let asset = photo.asset {
                    assetsToDelete.append(asset)
                    deletionEntries.append(DeletionLogEntry(
                        photoId: photo.id,
                        groupId: cleanup.groupId,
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

        } catch {
            handleError(error)
        }

        pendingCleanup = nil
        isDeletingInProgress = false
    }

    /// Undoes the pending batch cleanup operation by canceling the delayed deletion
    /// and restoring the groups to the UI.
    func undoPendingBatchCleanup() {
        guard let cleanup = pendingBatchCleanup else { return }

        // Cancel the pending deletion task
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil

        // Restore groups to UI at the beginning
        for groupInfo in cleanup.groupInfos.reversed() {
            groups.insert(groupInfo, at: 0)
        }

        // Re-add to reviewed set
        for groupId in cleanup.groupIds {
            reviewedGroupIds.insert(groupId)
        }

        // Select first restored group
        if let firstGroupId = cleanup.groupIds.first {
            selectedGroupId = firstGroupId
        }

        // Clear pending batch cleanup
        pendingBatchCleanup = nil

        toastManager.dismiss()
        toastManager.show(message: "Restored \(cleanup.photosToDelete.count) photos")
    }

    /// Commits the pending batch cleanup by actually deleting the photos.
    /// Called automatically after toast timeout if not undone.
    private func commitPendingBatchCleanup() async {
        guard let cleanup = pendingBatchCleanup else { return }

        isDeletingInProgress = true

        do {
            // Collect assets and log entries
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            // Create a map of photo IDs to group IDs for logging
            var photoToGroupMap: [String: Int64] = [:]
            for groupInfo in cleanup.groupInfos {
                for photo in groupInfo.photosToDelete {
                    photoToGroupMap[photo.id] = groupInfo.id
                }
            }

            for photo in cleanup.photosToDelete {
                if let asset = photo.asset, let groupId = photoToGroupMap[photo.id] {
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

        } catch {
            handleError(error)
        }

        pendingBatchCleanup = nil
        isDeletingInProgress = false
    }
}
