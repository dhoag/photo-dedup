import Foundation
import Photos
import AppKit
import UniformTypeIdentifiers
import PhotoDedupCore

// MARK: - Photo Info

/// Extended photo information for display in the UI.
struct PhotoInfo: Identifiable, Equatable {
    /// The photo model from the database.
    let photo: Photo

    /// The PHAsset for thumbnail loading.
    let asset: PHAsset?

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

    /// Total photos marked for deletion across all groups.
    var totalMarkedForDeletion: Int {
        groups.flatMap { $0.photosToDelete }.count
    }

    /// Total size of photos marked for deletion.
    var totalDeletionSize: Int64 {
        groups.reduce(0) { $0 + $1.totalDeletionSize }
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
            // Ensure database is open
            if !database.isOpen {
                try database.open()
            }

            // Fetch all groups
            let dbGroups = try database.fetchAllDuplicateGroups()

            // Fetch photo info from database
            let photos = try database.fetchAllPhotos()
            let photoMap = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

            // Fetch PHAssets for all photos
            let allPhotoIds = dbGroups.flatMap { $0.members.map { $0.photoId } }
            let assets = photoLibrary.fetchAssets(identifiers: allPhotoIds)

            // Build group info objects
            var groupInfos: [GroupInfo] = []

            for group in dbGroups {
                var photoInfos: [PhotoInfo] = []

                for member in group.members {
                    let photo = photoMap[member.photoId] ?? Photo(id: member.photoId)
                    let asset = assets[member.photoId]

                    let photoInfo = PhotoInfo(
                        photo: photo,
                        asset: asset,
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

    /// Gets a cached thumbnail or loads it.
    func thumbnail(for photoId: String) -> NSImage? {
        // Return cached thumbnail if available
        if let cached = thumbnailCache[photoId] {
            return cached
        }

        // Start loading if not already loading
        if loadingTasks[photoId] == nil {
            loadThumbnail(for: photoId)
        }

        return nil
    }

    /// Starts loading a thumbnail for a photo.
    private func loadThumbnail(for photoId: String) {
        let task = Task { [weak self] in
            guard let self = self else { return }

            do {
                let asset = try self.photoLibrary.fetchAsset(identifier: photoId)
                let size = CGSize(width: 400, height: 400)
                let image = try await self.photoLibrary.fetchThumbnail(for: asset, size: size)

                await MainActor.run {
                    self.thumbnailCache[photoId] = image
                    self.loadingTasks[photoId] = nil
                }
            } catch {
                await MainActor.run {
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

    /// Deletes all marked photos.
    func deleteMarked() async {
        guard totalMarkedForDeletion > 0 else { return }

        isDeletingInProgress = true

        do {
            // Collect all photos to delete
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for group in groups {
                for photo in group.photosToDelete {
                    if let asset = photo.asset {
                        assetsToDelete.append(asset)
                        deletionEntries.append(DeletionLogEntry(
                            photoId: photo.id,
                            groupId: group.id
                        ))
                    }
                }
            }

            // Delete from Photos library
            try await photoLibrary.deletePhotos(assetsToDelete)

            // Log deletions
            try database.saveDeletionLogEntries(deletionEntries)

            // Remove deleted photos from groups
            for groupIndex in groups.indices {
                groups[groupIndex].photos.removeAll { $0.markedForDeletion }
            }

            // Remove empty groups
            groups.removeAll { $0.photos.count <= 1 }

            // Update selection if needed
            if let id = selectedGroupId, !groups.contains(where: { $0.id == id }) {
                selectedGroupId = groups.first?.id
            }

        } catch {
            handleError(error)
        }

        isDeletingInProgress = false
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
