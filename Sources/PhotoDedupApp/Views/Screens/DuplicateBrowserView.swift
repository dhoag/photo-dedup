import SwiftUI
import Photos
import AppKit
import PhotoDedupCore

// MARK: - Photo Detail Types

/// Represents a single photo's details for the comparison table.
struct PhotoDetailInfo: Identifiable {
    let id: String
    let photoNumber: Int           // 1-based index in group
    let isKeeper: Bool
    let hash: String?
    let dimensions: String         // "4032 x 3024"
    let megapixels: String         // "12.2 MP"
    let fileSize: String           // "4.5 MB"
    let format: String             // "RAW", "Live Photo", "HEIC/JPEG"
    let creationDate: String       // "Jan 15, 2024"
    let dataQualityIssues: [String] // ["iCloud incomplete", "Thumbnail used"]
}

/// Tracks which fields differ across photos in a group.
struct PhotoComparisonResult {
    let photos: [PhotoDetailInfo]
    let hashesMatch: Bool          // All hashes identical?
    let dimensionsDiffer: Bool     // Any dimension differences?
    let fileSizesDiffer: Bool      // Any file size differences?
    let formatsDiffer: Bool        // Any format differences?
    let datesDiffer: Bool          // Any date differences?
    let hasQualityIssues: Bool     // Any isIncomplete or usedThumbnail?
}

// MARK: - DuplicateBrowserView

/// Duplicate browser - Main review interface with NavigationSplitView.
/// Stage 3: Agreement building through review.
struct DuplicateBrowserView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - State

    /// The duplicates view model
    @State private var viewModel = DuplicatesViewModel()

    /// Search text for filtering groups
    @State private var searchText = ""

    /// Selected category filter
    @State private var selectedCategory: DuplicateCategory? = nil

    /// Sidebar visibility
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// Zoom level for the compare canvas (0 = fit to view, positive = zoom in, negative = zoom out)
    @State private var zoomLevel: Double = 0

    /// Drag offset for panning the canvas
    @State private var dragOffset: CGSize = .zero

    /// Accumulated drag offset (persists between drag gestures)
    @State private var accumulatedOffset: CGSize = .zero

    /// Photo ID to show in full-screen overlay (nil = no overlay)
    @State private var overlayPhotoId: String?

    /// Scroll offset for photo navigation in groups with 5+ photos (normalized 0.0 to 1.0)
    @State private var photoScrollOffset: CGFloat = 0

    /// Whether the clean batch toast is showing
    @State private var showCleanBatchToast = false

    /// Message for the clean batch toast
    @State private var cleanBatchToastMessage = ""

    /// Focus state for keyboard shortcuts
    @FocusState private var isViewFocused: Bool

    /// Whether full resolution images should be loaded (triggered by zoom > 1.25x)
    @State private var shouldLoadFullResolution: Bool = false

    /// Set of photo IDs that have had full resolution loading triggered
    @State private var fullResolutionRequestedIds: Set<String> = []

    /// Whether the Delete All confirmation dialog is showing
    @State private var showDeleteAllConfirmation = false

    // MARK: - Computed Properties

    /// Whether sidebar is visible (bound to journey state)
    private var sidebarVisible: Bool {
        appState?.journey.sidebarVisible ?? true
    }

    /// Whether inspector is visible (bound to journey state)
    private var inspectorVisible: Bool {
        appState?.journey.inspectorVisible ?? false
    }

    /// Zoom scale factor: at level 0 = 100%, each level changes by ~25%
    private var zoomScale: CGFloat {
        pow(1.25, zoomLevel)
    }

    /// Reset scroll offset when group changes
    private func resetPhotoScroll() {
        photoScrollOffset = 0
        accumulatedOffset = .zero
        dragOffset = .zero
        zoomLevel = 0
    }

    /// Filtered groups based on category and search
    private var filteredGroups: [GroupInfo] {
        var groups = viewModel.groups

        // Filter by category
        if let category = selectedCategory ?? appState?.journey.currentCategory {
            switch category {
            case .easy:
                // Easy groups exclude protected (protected only shows in Protected category)
                groups = groups.filter { $0.group.mode == .exact && !$0.isProtected }
            case .similar:
                // Similar groups exclude protected (protected only shows in Protected category)
                groups = groups.filter { $0.group.mode == .full && !$0.isProtected }
            case .protected:
                groups = groups.filter { $0.isProtected }
            }
        }

        // Filter by search text
        if !searchText.isEmpty {
            groups = groups.filter { group in
                "Group \(group.id)".localizedCaseInsensitiveContains(searchText)
            }
        }

        return groups
    }

    /// Count of easy (exact) duplicate groups (excludes protected)
    private var easyCount: Int {
        viewModel.groups.filter { $0.group.mode == .exact && !$0.isProtected }.count
    }

    /// Count of similar groups (excludes protected)
    private var similarCount: Int {
        viewModel.groups.filter { $0.group.mode == .full && !$0.isProtected }.count
    }

    /// Count of protected groups
    private var protectedCount: Int {
        viewModel.groups.filter { $0.isProtected }.count
    }

    /// Whether the current group is protected
    private var isCurrentGroupProtected: Bool {
        selectedGroup?.isProtected ?? false
    }

    /// Number of photos in the current group (for Delete All confirmation)
    private var currentGroupPhotoCount: Int {
        viewModel.selectedGroup?.photos.count ?? 0
    }

    /// Currently selected group
    private var selectedGroup: GroupInfo? {
        guard let id = viewModel.selectedGroupId else { return nil }
        return viewModel.groups.first { $0.id == id }
    }

    /// Photos to display in the compare canvas
    private var displayPhotos: [PhotoInfo] {
        guard let photos = selectedGroup?.photos else { return [] }
        if photos.count <= 2 {
            return Array(photos.prefix(4))
        } else {
            // For 5+ photos, use scroll offset to determine visible window
            let maxStartIndex = photos.count - 2
            let startIndex = Int(round(photoScrollOffset * CGFloat(maxStartIndex)))
            let clampedStart = max(0, min(maxStartIndex, startIndex))
            return Array(photos[clampedStart..<(clampedStart + 2)])
        }
    }

    /// Start index of currently visible photos (for 5+ photo groups)
    private var visiblePhotoStartIndex: Int {
        guard let photos = selectedGroup?.photos, photos.count >= 5 else { return 0 }
        let maxStartIndex = photos.count - 2
        return Int(round(photoScrollOffset * CGFloat(maxStartIndex)))
    }

    /// Compare photo items for the canvas.
    /// Uses full resolution images when available (triggered by zoom), otherwise thumbnails.
    private var comparePhotoItems: [ComparePhotoItem] {
        // Access update tokens to trigger recomputation when images load
        _ = viewModel.fullResolutionUpdateToken
        let selectedIds = selectedGroup?.selectedPhotoIds ?? Set()
        return displayPhotos.enumerated().map { index, photo in
            // Use full resolution if available, otherwise thumbnail
            let image = viewModel.fullResolutionImage(for: photo.id) ?? viewModel.thumbnail(for: photo.id)
            return ComparePhotoItem(
                id: photo.id,
                image: image,
                metadata: PhotoMetadata(
                    resolution: photo.resolution,
                    fileSize: photo.photo.fileSize ?? 0,
                    date: photo.photo.createdAt ?? Date()
                ),
                isRecommended: photo.isKeeper,
                isSelected: selectedIds.contains(photo.id),
                shortcutNumber: index + 1
            )
        }
    }

    /// All thumbnails for the photo strip (for groups with 5+ photos)
    private var stripThumbnails: [(id: String, image: NSImage?)] {
        guard let photos = selectedGroup?.photos else { return [] }
        return photos.map { photo in
            (id: photo.id, image: viewModel.thumbnail(for: photo.id))
        }
    }

    /// All photo items for scrollable canvas (used for groups with 5+ photos).
    /// Uses full resolution images when available (triggered by zoom), otherwise thumbnails.
    private var allComparePhotoItems: [ComparePhotoItem] {
        guard let photos = selectedGroup?.photos else { return [] }
        // Access update tokens to trigger recomputation when images load
        _ = viewModel.fullResolutionUpdateToken
        let selectedIds = selectedGroup?.selectedPhotoIds ?? Set()
        return photos.enumerated().map { index, photo in
            // Use full resolution if available, otherwise thumbnail
            let image = viewModel.fullResolutionImage(for: photo.id) ?? viewModel.thumbnail(for: photo.id)
            return ComparePhotoItem(
                id: photo.id,
                image: image,
                metadata: PhotoMetadata(
                    resolution: photo.resolution,
                    fileSize: photo.photo.fileSize ?? 0,
                    date: photo.photo.createdAt ?? Date()
                ),
                isRecommended: photo.isKeeper,
                isSelected: selectedIds.contains(photo.id),
                shortcutNumber: index + 1
            )
        }
    }

    /// Left photo for comparison (first in group) - kept for inspector compatibility
    private var leftPhoto: PhotoInfo? {
        selectedGroup?.photos.first
    }

    /// Right photo for comparison (second in group) - kept for inspector compatibility
    private var rightPhoto: PhotoInfo? {
        guard let photos = selectedGroup?.photos, photos.count > 1 else { return nil }
        return photos[1]
    }

    /// Inspector sections for "Why this recommendation?"
    private var inspectorSections: [InspectorSection] {
        guard let group = selectedGroup else { return [] }

        var sections: [InspectorSection] = []

        // Match type info (show similarity score for visual matches)
        if group.group.mode == .full, let similarity = group.group.similarity {
            let percentage = Int(similarity * 100)
            sections.append(.keyValues(
                id: "match",
                title: "Match Type",
                pairs: [
                    ("Type", "Visual Similarity"),
                    ("Similarity Score", "\(percentage)%")
                ]
            ))
        } else if group.group.mode == .exact {
            sections.append(.keyValues(
                id: "match",
                title: "Match Type",
                pairs: [("Type", "Exact Duplicate")]
            ))
        }

        // Current selection state
        let selectedCount = group.selectedPhotoIds.count
        let deselectedCount = group.photos.count - selectedCount
        let deselectedSize = group.deselectedPhotos.compactMap { $0.photo.fileSize }.reduce(0, +)
        let formattedDeselectedSize = ByteCountFormatter.string(fromByteCount: deselectedSize, countStyle: .file)

        sections.append(.keyValues(
            id: "selection",
            title: "Current Selection",
            pairs: [
                ("Photos to keep", "\(selectedCount)"),
                ("Photos to delete", "\(deselectedCount)"),
                ("Space to free", formattedDeselectedSize)
            ]
        ))

        // Algorithm recommendation (which photo is the keeper)
        if let keeper = group.keeper {
            var recommendationPairs: [(key: String, value: String)] = []
            recommendationPairs.append(("Resolution", keeper.resolution))
            recommendationPairs.append(("File Size", keeper.formattedFileSize))
            recommendationPairs.append(("Date", keeper.formattedDate))
            sections.append(.keyValues(id: "recommendation", title: "Algorithm's Pick", pairs: recommendationPairs))
        }

        // Quality factors
        var qualityFactors: [String] = []
        if let left = leftPhoto, let right = rightPhoto {
            // Compare resolution
            let leftPixels = left.photo.pixelCount ?? 0
            let rightPixels = right.photo.pixelCount ?? 0
            if leftPixels > rightPixels {
                qualityFactors.append("Higher resolution (\(left.resolution) vs \(right.resolution))")
            } else if rightPixels > leftPixels {
                qualityFactors.append("Higher resolution (\(right.resolution) vs \(left.resolution))")
            }

            // Compare file size
            let leftSize = left.photo.fileSize ?? 0
            let rightSize = right.photo.fileSize ?? 0
            if leftSize > rightSize * 2 {
                qualityFactors.append("Larger file size indicates more detail")
            } else if rightSize > leftSize * 2 {
                qualityFactors.append("Larger file size indicates more detail")
            }

            // Compare dates
            if let leftDate = left.photo.createdAt, let rightDate = right.photo.createdAt {
                if leftDate < rightDate {
                    qualityFactors.append("Original photo (older creation date)")
                } else if rightDate < leftDate {
                    qualityFactors.append("Original photo (older creation date)")
                }
            }
        }

        if !qualityFactors.isEmpty {
            sections.append(.bullets(id: "quality", title: "Quality Factors", items: qualityFactors))
        }

        // Photo Details comparison section
        let comparisonData = buildPhotoComparison(from: group.photos)
        sections.append(.photoComparison(
            id: "photoDetails",
            title: "Photo Details",
            comparison: comparisonData,
            matchMode: group.group.mode
        ))

        return sections
    }

    // MARK: - Photo Comparison Helpers

    /// Truncates a hash for display (e.g., "a1b2c3...x7y8z9").
    private func formatHash(_ hash: String?) -> String {
        guard let hash = hash, hash.count >= 12 else {
            return hash ?? "Not computed"
        }
        let prefix = String(hash.prefix(6))
        let suffix = String(hash.suffix(6))
        return "\(prefix)...\(suffix)"
    }

    /// Derives a human-readable format string from photo properties.
    private func deriveFormat(photo: Photo) -> String {
        if photo.isRAW && photo.isLivePhoto {
            return "RAW + Live"
        } else if photo.isRAW {
            return "RAW"
        } else if photo.isLivePhoto {
            return "Live Photo"
        } else {
            return "HEIC/JPEG"
        }
    }

    /// Returns an array of quality issue strings for a photo.
    private func dataQualityIssues(photo: Photo) -> [String] {
        var issues: [String] = []
        if photo.isIncomplete {
            issues.append("iCloud incomplete")
        }
        if photo.usedThumbnail {
            issues.append("Thumbnail used")
        }
        return issues
    }

    /// Builds comparison data for all photos in a group.
    private func buildPhotoComparison(from photos: [PhotoInfo]) -> PhotoComparisonResult {
        let detailInfos = photos.enumerated().map { index, photoInfo -> PhotoDetailInfo in
            let photo = photoInfo.photo
            let megapixels: String
            if let pixelCount = photo.pixelCount, pixelCount > 0 {
                let mp = Double(pixelCount) / 1_000_000.0
                megapixels = String(format: "%.1f MP", mp)
            } else {
                megapixels = "Unknown"
            }

            return PhotoDetailInfo(
                id: photo.id,
                photoNumber: index + 1,
                isKeeper: photoInfo.isKeeper,
                hash: photo.hash,
                dimensions: photoInfo.resolution,
                megapixels: megapixels,
                fileSize: photoInfo.formattedFileSize,
                format: deriveFormat(photo: photo),
                creationDate: photoInfo.formattedDate,
                dataQualityIssues: dataQualityIssues(photo: photo)
            )
        }

        // Determine which fields differ
        let hashes = Set(photos.compactMap { $0.photo.hash })
        let hashesMatch = hashes.count <= 1 && !hashes.isEmpty

        let dimensions = Set(photos.map { $0.resolution })
        let dimensionsDiffer = dimensions.count > 1

        let fileSizes = Set(photos.map { $0.formattedFileSize })
        let fileSizesDiffer = fileSizes.count > 1

        let formats = Set(photos.map { deriveFormat(photo: $0.photo) })
        let formatsDiffer = formats.count > 1

        let dates = Set(photos.map { $0.formattedDate })
        let datesDiffer = dates.count > 1

        let hasQualityIssues = photos.contains { $0.photo.isIncomplete || $0.photo.usedThumbnail }

        return PhotoComparisonResult(
            photos: detailInfos,
            hashesMatch: hashesMatch,
            dimensionsDiffer: dimensionsDiffer,
            fileSizesDiffer: fileSizesDiffer,
            formatsDiffer: formatsDiffer,
            datesDiffer: datesDiffer,
            hasQualityIssues: hasQualityIssues
        )
    }

    // MARK: - Body

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Sidebar
            browserSidebarView
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 350)
        } detail: {
            // Detail area with optional inspector
            HStack(spacing: 0) {
                // Main detail content
                browserDetailView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Inspector panel (conditionally shown)
                if inspectorVisible {
                    Divider()
                        .background(PDTokens.Colors.divider)

                    InspectorPanel(
                        sections: inspectorSections,
                        isOpen: Binding(
                            get: { appState?.journey.inspectorVisible ?? false },
                            set: { appState?.journey.inspectorVisible = $0 }
                        )
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .searchable(text: $searchText, placement: .sidebar, prompt: "Search groups...")
        .background(PDTokens.Colors.background)
        .toolbar {
            browserToolbarContent
        }
        // MARK: - Keyboard Shortcuts
        //
        // Navigation:
        //   ↑ / ↓ / ← / →  - Navigate between groups
        //   Enter          - Next group (navigation = confirmation)
        //
        // Selection:
        //   1-9            - Toggle selection on photo at index (no delay)
        //   A              - Keep All / Protect group
        //   U              - Unprotect group (only in protected view)
        //
        // View Controls:
        //   Space          - Quick Look preview
        //   =              - Zoom in
        //   -              - Zoom out
        //   0              - Reset zoom/pan
        //   Cmd+I          - Toggle inspector (via menu command)
        //
        // Batch Operations:
        //   Cmd+Shift+C    - Clean Batch (via menu command)
        //
        .focusable()
        .focused($isViewFocused)
        .onAppear {
            // Auto-focus the view to enable keyboard shortcuts
            isViewFocused = true
        }
        .onKeyPress(.upArrow) {
            navigateToPreviousGroup()
            return .handled
        }
        .onKeyPress(.downArrow) {
            navigateToNextGroup()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            navigateToPreviousGroup()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            navigateToNextGroup()
            return .handled
        }
        .onKeyPress("1") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 0)
            }
            return .handled
        }
        .onKeyPress("2") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 1)
            }
            return .handled
        }
        .onKeyPress("3") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 2)
            }
            return .handled
        }
        .onKeyPress("4") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 3)
            }
            return .handled
        }
        .onKeyPress("5") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 4)
            }
            return .handled
        }
        .onKeyPress("6") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 5)
            }
            return .handled
        }
        .onKeyPress("7") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 6)
            }
            return .handled
        }
        .onKeyPress("8") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 7)
            }
            return .handled
        }
        .onKeyPress("9") {
            // Number keys don't toggle selection for protected groups
            if !isCurrentGroupProtected {
                togglePhotoSelection(at: 8)
            }
            return .handled
        }
        .onKeyPress(.return) {
            // Enter key now triggers "Next group" (navigation = confirmation)
            navigateToNextGroup()
            return .handled
        }
        .onKeyPress(.space) {
            launchQuickLook()
            return .handled
        }
        .onKeyPress("=") {
            withAnimation(.easeInOut(duration: 0.2)) {
                zoomLevel = min(3, zoomLevel + 0.5)
            }
            return .handled
        }
        .onKeyPress("-") {
            withAnimation(.easeInOut(duration: 0.2)) {
                zoomLevel = max(-2, zoomLevel - 0.5)
            }
            return .handled
        }
        .onKeyPress("0") {
            withAnimation(.easeInOut(duration: 0.2)) {
                zoomLevel = 0
                accumulatedOffset = .zero
            }
            return .handled
        }
        .onKeyPress("a") {
            // A key triggers Keep All (protect group) - only when not already protected
            if !isCurrentGroupProtected, let groupId = viewModel.selectedGroupId {
                viewModel.protectGroup(groupId)
            }
            return .handled
        }
        .onKeyPress("u") {
            // U key triggers Unprotect - only when currently protected
            if isCurrentGroupProtected, let groupId = viewModel.selectedGroupId {
                viewModel.unprotectGroup(groupId)
            }
            return .handled
        }
        .onKeyPress("r") {
            // R key triggers Keep Recommendation - only when not protected
            if !isCurrentGroupProtected {
                viewModel.keepRecommendation()
                navigateToNextGroup()
            }
            return .handled
        }
        .onKeyPress("d") {
            // D key triggers Delete All - only when not protected
            if !isCurrentGroupProtected {
                showDeleteAllConfirmation = true
            }
            return .handled
        }
        .task {
            await viewModel.loadGroups()
            // Select first group from filtered list based on category
            if let category = appState?.journey.currentCategory {
                let filtered = viewModel.groups.filter { group in
                    switch category {
                    case .easy: return group.group.mode == .exact
                    case .similar: return group.group.mode == .full
                    case .protected: return group.isProtected
                    }
                }
                if let first = filtered.first {
                    viewModel.selectGroup(first.id)
                }
            }
        }
        .onChange(of: sidebarVisible) { _, newValue in
            columnVisibility = newValue ? .all : .detailOnly
        }
        .onChange(of: viewModel.selectedGroupId) { _, newId in
            // Reset zoom, pan, and photo scroll when switching groups
            resetPhotoScroll()
            // Reset full resolution tracking for new group
            fullResolutionRequestedIds.removeAll()
            shouldLoadFullResolution = false

            // Update selected category to match the new group's category
            if let newId = newId,
               let group = viewModel.groups.first(where: { $0.id == newId }) {
                let newCategory: DuplicateCategory
                if group.isProtected {
                    newCategory = .protected
                } else if group.group.mode == .exact {
                    newCategory = .easy
                } else {
                    newCategory = .similar
                }

                // Only update if category changed
                if selectedCategory != newCategory {
                    selectedCategory = newCategory
                }
            }
        }
        .onChange(of: zoomLevel) { _, newLevel in
            // Reset offset when returning to 100% zoom (acts like clicking reset)
            if newLevel == 0 {
                accumulatedOffset = .zero
            }

            // Trigger full resolution loading when zoom exceeds 1.25x (zoomLevel > 0.5)
            let zoomThreshold: Double = 0.5
            if newLevel > zoomThreshold && !shouldLoadFullResolution {
                shouldLoadFullResolution = true
                loadFullResolutionForVisiblePhotos()
            }
        }
        .alert("Error", isPresented: $viewModel.showErrorAlert) {
            Button("OK") { viewModel.clearError() }
        } message: {
            if let error = viewModel.lastError {
                Text(error.localizedDescription)
            }
        }
        .alert("Photos Permission Required", isPresented: $viewModel.showPermissionRequest) {
            Button("Open Settings") {
                viewModel.openPhotosPrivacySettings()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Photo Dedup needs permission to delete photos. Please enable \"Full Access\" in System Settings > Privacy & Security > Photos.")
        }
        .alert(
            "Don't keep any of the \(currentGroupPhotoCount) photos in this duplicate group?",
            isPresented: $showDeleteAllConfirmation
        ) {
            Button("Cancel", role: .cancel) { }
            Button("Delete All", role: .destructive) {
                viewModel.deleteAllInGroup()
                navigateToNextGroup()
            }
        }
        .toast(
            isPresented: $showCleanBatchToast,
            message: cleanBatchToastMessage,
            duration: 5.0
        )
        .focusedValue(\.cleanBatchAction) {
            Task {
                await performCleanBatch()
            }
        }
        .focusedValue(\.hasPendingDeletions, viewModel.pendingDeletionCount > 0)
    }

    // MARK: - Sidebar View

    @ViewBuilder
    private var browserSidebarView: some View {
        VStack(spacing: 0) {
            // Clean Batch Widget at top of sidebar
            CleanBatchWidget(
                pendingCount: viewModel.pendingDeletionCount,
                pendingSize: viewModel.pendingDeletionSize,
                hasWritePermission: viewModel.hasPhotosWritePermission,
                onCleanBatch: {
                    Task {
                        await performCleanBatch()
                    }
                }
            )
            .padding(PDTokens.Spacing.sm)

            Divider()
                .background(PDTokens.Colors.divider)

            // Group list
            ScrollViewReader { scrollProxy in
                List(selection: Binding(
                    get: { viewModel.selectedGroupId },
                    set: { newValue in
                        if let id = newValue {
                            viewModel.selectGroup(id)
                        }
                    }
                )) {
                    // Categories section
                    Section("Categories") {
                    Button {
                        selectedCategory = .easy
                    } label: {
                        HStack {
                            Image(systemName: "doc.on.doc.fill")
                                .foregroundColor(PDTokens.Colors.accent)
                            Text("Easy")
                            Spacer()
                            Text("\(easyCount)")
                                .foregroundColor(PDTokens.Colors.textSecondary)
                                .font(PDTokens.Typography.meta)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(selectedCategory == .easy ? PDTokens.Colors.surface : Color.clear)

                    Button {
                        selectedCategory = .similar
                    } label: {
                        HStack {
                            Image(systemName: "photo.on.rectangle.angled")
                                .foregroundColor(PDTokens.Colors.warningMuted)
                            Text("Similar")
                            Spacer()
                            Text("\(similarCount)")
                                .foregroundColor(PDTokens.Colors.textSecondary)
                                .font(PDTokens.Typography.meta)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(selectedCategory == .similar ? PDTokens.Colors.surface : Color.clear)

                    Button {
                        selectedCategory = .protected
                    } label: {
                        HStack {
                            Image(systemName: "shield.fill")
                                .foregroundColor(PDTokens.Colors.textSecondary)
                            Text("Protected")
                            Spacer()
                            Text("\(protectedCount)")
                                .foregroundColor(PDTokens.Colors.textSecondary)
                                .font(PDTokens.Typography.meta)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(selectedCategory == .protected ? PDTokens.Colors.surface : Color.clear)
                }

                // Groups section
                Section("Groups") {
                    if viewModel.isLoading {
                        HStack {
                            Spacer()
                            ProgressView()
                                .scaleEffect(0.8)
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                    } else if filteredGroups.isEmpty {
                        Text("No groups found")
                            .foregroundColor(PDTokens.Colors.textTertiary)
                            .font(PDTokens.Typography.body)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(filteredGroups) { group in
                            BrowserGroupRow(
                                group: group,
                                thumbnailProvider: { viewModel.thumbnail(for: $0) },
                                thumbnailUpdateToken: viewModel.thumbnailUpdateToken
                            )
                            .tag(group.id)
                            .id(group.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .onChange(of: viewModel.selectedGroupId) { _, newId in
                if let newId = newId {
                    withAnimation {
                        scrollProxy.scrollTo(newId, anchor: .center)
                    }
                }
            }
        }
        }
        .background(PDTokens.Colors.surfaceAlt)
    }

    // MARK: - Detail View

    @ViewBuilder
    private var browserDetailView: some View {
        if let group = selectedGroup {
            ZStack {
                VStack(spacing: 0) {
                    // Header
                    browserGroupHeader(group)

                    Divider()
                        .background(PDTokens.Colors.divider)

                    // Zoomable and pannable compare canvas
                    GeometryReader { geometry in
                        let baseWidth = geometry.size.width - 2 * PDTokens.Spacing.lg
                        let baseHeight = geometry.size.height - 2 * PDTokens.Spacing.lg
                        let totalOffset = CGSize(
                            width: accumulatedOffset.width + dragOffset.width,
                            height: accumulatedOffset.height + dragOffset.height
                        )

                        // Use top-leading anchor when at initial position (no scroll, no pan)
                        // This keeps the left edge of the first photo in frame when zooming
                        let isAtInitialPosition = accumulatedOffset == .zero && photoScrollOffset == 0
                        let zoomAnchor: UnitPoint = isAtInitialPosition ? .topLeading : .center

                        ZStack(alignment: .bottomTrailing) {
                            // Canvas container with clipping
                            browserCompareCanvasSection
                                .frame(width: max(1, baseWidth), height: max(1, baseHeight), alignment: .topLeading)
                                .scaleEffect(zoomScale, anchor: zoomAnchor)
                                .offset(totalOffset)
                                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                                .clipped()
                                .contentShape(Rectangle()) // Make entire area draggable
                                .gesture(
                                    DragGesture()
                                        .onChanged { value in
                                            dragOffset = value.translation
                                        }
                                        .onEnded { value in
                                            // Accumulate the offset
                                            accumulatedOffset = CGSize(
                                                width: accumulatedOffset.width + value.translation.width,
                                                height: accumulatedOffset.height + value.translation.height
                                            )
                                            dragOffset = .zero
                                        }
                                )
                                .gesture(
                                    MagnifyGesture()
                                        .onChanged { value in
                                            let delta = log(value.magnification) / log(1.25)
                                            zoomLevel = max(-2, min(3, delta))
                                        }
                                )

                            // Zoom level overlay
                            zoomOverlay
                                .padding(PDTokens.Spacing.md)
                        }
                    }

                    // Decision bar
                    browserDecisionBar

                    // Why link
                    browserWhyRecommendationLink
                        .padding(.bottom, PDTokens.Spacing.md)
                }
                .background(PDTokens.Colors.background)

                // Photo overlay (shown on double-click)
                if let photoId = overlayPhotoId,
                   let allPhotos = selectedGroup?.photos,
                   let photoIndex = allPhotos.firstIndex(where: { $0.id == photoId }) {
                    let photo = allPhotos[photoIndex]
                    PhotoOverlayView(
                        photo: photo,
                        photoNumber: photoIndex + 1,
                        totalPhotos: allPhotos.count,
                        thumbnail: viewModel.thumbnail(for: photoId),
                        onDismiss: { overlayPhotoId = nil },
                        onNext: {
                            // Navigate to next photo (with wrap-around)
                            let nextIndex = (photoIndex + 1) % allPhotos.count
                            overlayPhotoId = allPhotos[nextIndex].id
                        },
                        onPrevious: {
                            // Navigate to previous photo (with wrap-around)
                            let prevIndex = (photoIndex - 1 + allPhotos.count) % allPhotos.count
                            overlayPhotoId = allPhotos[prevIndex].id
                        },
                        loadFullResolution: { [viewModel] in
                            await viewModel.loadFullResolutionImage(for: photoId)
                        }
                    )
                }
            }
        } else {
            // Empty state
            VStack(spacing: PDTokens.Spacing.md) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 64))
                    .foregroundColor(PDTokens.Colors.textTertiary)

                Text("Select a Group")
                    .font(PDTokens.Typography.title)
                    .foregroundColor(PDTokens.Colors.textPrimary)

                Text("Select a duplicate group from the sidebar to review it.")
                    .font(PDTokens.Typography.body)
                    .foregroundColor(PDTokens.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
        }
    }

    // MARK: - Group Header

    @ViewBuilder
    private func browserGroupHeader(_ group: GroupInfo) -> some View {
        HStack(spacing: PDTokens.Spacing.md) {
            // Left: Group info
            VStack(alignment: .leading, spacing: PDTokens.Spacing.xs / 2) {
                Text("Group \(group.id)")
                    .font(PDTokens.Typography.section)
                    .foregroundColor(PDTokens.Colors.textPrimary)

                HStack(spacing: PDTokens.Spacing.sm) {
                    // Mode badge
                    Text(group.group.mode == .exact ? "Easy" : "Similar")
                        .font(PDTokens.Typography.meta)
                        .padding(.horizontal, PDTokens.Spacing.xs)
                        .padding(.vertical, 2)
                        .background(
                            group.group.mode == .exact
                                ? PDTokens.Colors.accent.opacity(0.2)
                                : PDTokens.Colors.warningMuted.opacity(0.2)
                        )
                        .clipShape(Capsule())

                    Text("\(group.photos.count) items")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textSecondary)

                    if group.isReviewed {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(PDTokens.Colors.successMuted)
                            Text("Reviewed")
                        }
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.successMuted)
                    }
                }
            }

            // Center: Photo strip (only for groups with 5+ photos)
            if group.photos.count > 2 {
                Spacer()

                PhotoStripWidget(
                    thumbnails: stripThumbnails,
                    scrollOffset: $photoScrollOffset,
                    visibleCount: 2,
                    thumbnailSize: 36,
                    spacing: 4
                )
                .frame(maxWidth: 300) // Constrain max width

                Spacer()
            } else {
                Spacer()
            }

            // Right: Progress indicator
            Text("\(viewModel.reviewedCount)/\(viewModel.totalGroups) reviewed")
                .font(PDTokens.Typography.meta)
                .foregroundColor(PDTokens.Colors.textTertiary)
        }
        .padding(PDTokens.Spacing.md)
        .background(PDTokens.Colors.surface)
    }

    // MARK: - Compare Canvas Section

    @ViewBuilder
    private var browserCompareCanvasSection: some View {
        if let group = selectedGroup, group.photos.count > 2 {
            // Scrollable canvas for large groups
            ScrollableCompareCanvas(
                photos: allComparePhotoItems,
                scrollOffset: $photoScrollOffset,
                onDoubleTap: { photoId in
                    overlayPhotoId = photoId
                },
                onToggleSelection: { photoId in
                    viewModel.togglePhotoSelection(photoId)
                },
                isProtectedGroup: isCurrentGroupProtected,
                isScrollEnabled: overlayPhotoId == nil
            )
        } else {
            // Standard canvas for small groups
            CompareCanvas(
                photos: comparePhotoItems,
                onDoubleTap: { photoId in
                    overlayPhotoId = photoId
                },
                onToggleSelection: { photoId in
                    viewModel.togglePhotoSelection(photoId)
                },
                isProtectedGroup: isCurrentGroupProtected
            )
        }
    }

    // MARK: - Zoom Overlay

    @ViewBuilder
    private var zoomOverlay: some View {
        HStack(spacing: PDTokens.Spacing.sm) {
            // Zoom out button
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    zoomLevel = max(-2, zoomLevel - 0.5)
                }
            } label: {
                Image(systemName: "minus.magnifyingglass")
                    .font(.system(size: 14))
            }
            .buttonStyle(.plain)
            .disabled(zoomLevel <= -2)

            // Zoom level display
            Text(zoomLevelText)
                .font(PDTokens.Typography.metaMedium)
                .monospacedDigit()
                .frame(minWidth: 50)

            // Zoom in button
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    zoomLevel = min(3, zoomLevel + 0.5)
                }
            } label: {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 14))
            }
            .buttonStyle(.plain)
            .disabled(zoomLevel >= 3)

            // Reset button (always visible, disabled when at default state)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    zoomLevel = 0
                    accumulatedOffset = .zero
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .disabled(zoomLevel == 0 && accumulatedOffset == .zero)
            .opacity(zoomLevel == 0 && accumulatedOffset == .zero ? 0.4 : 1.0)
        }
        .padding(.horizontal, PDTokens.Spacing.sm)
        .padding(.vertical, PDTokens.Spacing.xs)
        .background(Color.black.opacity(0.6))
        .foregroundStyle(.white)
        .clipShape(Capsule())
    }

    /// Formatted zoom level text (relative to fit-to-view)
    private var zoomLevelText: String {
        // Show percentage relative to fit-to-view (zoom level 0 = 100%)
        let relativeScale = pow(1.25, zoomLevel)
        let percentage = Int(relativeScale * 100)
        return "\(percentage)%"
    }

    // MARK: - Decision Bar

    @ViewBuilder
    private var browserDecisionBar: some View {
        GeometryReader { geometry in
            let isCompact = geometry.size.width < 600

            HStack(spacing: PDTokens.Spacing.md) {
                // Left side: Keep All or Unprotect button depending on protection status
                if isCurrentGroupProtected {
                    // Show Unprotect button for protected groups
                    Button {
                        if let groupId = viewModel.selectedGroupId {
                            viewModel.unprotectGroup(groupId)
                        }
                    } label: {
                        HStack(spacing: PDTokens.Spacing.sm) {
                            Image(systemName: "shield.slash")
                                .font(.system(size: 14))

                            if !isCompact {
                                Text("Unprotect")
                                    .font(PDTokens.Typography.bodyMedium)
                            }

                            Text("U")
                                .font(PDTokens.Typography.meta)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(PDTokens.Colors.divider)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                        .padding(.vertical, PDTokens.Spacing.xs)
                    }
                    .pdTertiary()
                } else {
                    // Show Keep All button for unprotected groups
                    Button {
                        if let groupId = viewModel.selectedGroupId {
                            viewModel.protectGroup(groupId)
                        }
                    } label: {
                        HStack(spacing: PDTokens.Spacing.sm) {
                            Image(systemName: "shield")
                                .font(.system(size: 14))

                            if !isCompact {
                                Text("Keep All")
                                    .font(PDTokens.Typography.bodyMedium)
                            }

                            Text("A")
                                .font(PDTokens.Typography.meta)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(PDTokens.Colors.divider)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                        .padding(.vertical, PDTokens.Spacing.xs)
                    }
                    .pdTertiary()

                    // Keep Recommendation button - marks non-keepers for deletion and advances
                    Button {
                        viewModel.keepRecommendation()
                        navigateToNextGroup()
                    } label: {
                        HStack(spacing: PDTokens.Spacing.sm) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 14))

                            if !isCompact {
                                Text("Keep Recommendation")
                                    .font(PDTokens.Typography.bodyMedium)
                            }

                            Text("R")
                                .font(PDTokens.Typography.meta)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(PDTokens.Colors.divider)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                        .padding(.vertical, PDTokens.Spacing.xs)
                    }
                    .pdTertiary()
                }

                Spacer()

                // Center: Navigation buttons
                HStack(spacing: PDTokens.Spacing.md) {
                    // Previous button
                    Button {
                        navigateToPreviousGroup()
                    } label: {
                        HStack(spacing: PDTokens.Spacing.xs) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .semibold))

                            if !isCompact {
                                Text("Previous")
                                    .font(PDTokens.Typography.bodyMedium)
                            }
                        }
                        .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                        .padding(.vertical, PDTokens.Spacing.xs)
                    }
                    .pdSecondary()
                    .disabled(!viewModel.hasPreviousGroup)

                    // Next button (primary action - navigation = confirmation)
                    Button {
                        navigateToNextGroup()
                    } label: {
                        HStack(spacing: PDTokens.Spacing.xs) {
                            if !isCompact {
                                Text("Next")
                                    .font(PDTokens.Typography.bodyMedium)
                            }

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                        .padding(.vertical, PDTokens.Spacing.xs)
                    }
                    .pdPrimary()
                    .disabled(!viewModel.hasNextGroup)
                }

                Spacer()
            }
            .padding(PDTokens.Spacing.md)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 60)
        .background(PDTokens.Colors.surface)
    }

    // MARK: - Why Recommendation Link

    @ViewBuilder
    private var browserWhyRecommendationLink: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                appState?.journey.inspectorVisible.toggle()
            }
        } label: {
            HStack(spacing: PDTokens.Spacing.xs) {
                Image(systemName: "questionmark.circle")
                Text("Why this recommendation?")
            }
            .font(PDTokens.Typography.body)
            .foregroundColor(PDTokens.Colors.accent)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var browserToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    appState?.journey.inspectorVisible.toggle()
                }
            } label: {
                Image(systemName: inspectorVisible ? "info.circle.fill" : "info.circle")
            }
            .keyboardShortcut("i", modifiers: .command)
            .help("Toggle Inspector (Cmd+I)")
        }
    }

    // MARK: - Actions

    /// Loads full resolution images for all photos in the current group.
    /// Called when zoom level exceeds threshold.
    private func loadFullResolutionForVisiblePhotos() {
        // Load all photos in the group, not just the visible subset
        guard let allPhotos = selectedGroup?.photos else { return }
        let photosToLoad = allPhotos.filter { !fullResolutionRequestedIds.contains($0.id) }
        guard !photosToLoad.isEmpty else { return }

        // Mark all as requested
        for photo in photosToLoad {
            fullResolutionRequestedIds.insert(photo.id)
        }

        // Load full resolution for each photo in parallel
        Task {
            await withTaskGroup(of: Void.self) { group in
                for photo in photosToLoad {
                    group.addTask {
                        await self.viewModel.loadFullResolutionImage(for: photo.id)
                    }
                }
            }
        }
    }

    /// Toggles selection of the photo at the given index (0-based)
    private func togglePhotoSelection(at index: Int) {
        guard index < displayPhotos.count else { return }
        let photo = displayPhotos[index]
        viewModel.togglePhotoSelection(photo.id)
    }

    /// Navigate to the previous group within the current category.
    /// If at the first group, cycles to the previous category's last group.
    private func navigateToPreviousGroup() {
        // Save current group state before navigation
        viewModel.saveCurrentGroupState()

        let currentCategory = selectedCategory ?? .easy
        let currentFiltered = filteredGroups

        // Find current index within filtered groups
        if let currentId = viewModel.selectedGroupId,
           let currentIndex = currentFiltered.firstIndex(where: { $0.id == currentId }) {
            if currentIndex > 0 {
                // Move to previous within same category
                viewModel.selectedGroupId = currentFiltered[currentIndex - 1].id
            } else {
                // At first group - cycle to previous category
                switchToPreviousCategory(from: currentCategory)
            }
        } else if let firstGroup = currentFiltered.first {
            // No current selection, select first in category
            viewModel.selectedGroupId = firstGroup.id
        }
    }

    /// Navigate to the next group within the current category.
    /// If at the last group, cycles to the next category's first group.
    private func navigateToNextGroup() {
        // Save current group state before navigation
        viewModel.saveCurrentGroupState()

        let currentCategory = selectedCategory ?? .easy
        let currentFiltered = filteredGroups

        // Find current index within filtered groups
        if let currentId = viewModel.selectedGroupId,
           let currentIndex = currentFiltered.firstIndex(where: { $0.id == currentId }) {
            if currentIndex < currentFiltered.count - 1 {
                // Move to next within same category
                viewModel.selectedGroupId = currentFiltered[currentIndex + 1].id
            } else {
                // At last group - cycle to next category
                switchToNextCategory(from: currentCategory)
            }
        } else if let firstGroup = currentFiltered.first {
            // No current selection, select first in category
            viewModel.selectedGroupId = firstGroup.id
        }
    }

    /// Switches to the next category in order: Easy → Similar → Protected → Easy
    /// Skips empty categories.
    private func switchToNextCategory(from current: DuplicateCategory) {
        let categoryOrder: [DuplicateCategory] = [.easy, .similar, .protected]
        guard let currentIndex = categoryOrder.firstIndex(of: current) else { return }

        // Try each subsequent category, wrapping around
        for offset in 1...categoryOrder.count {
            let nextIndex = (currentIndex + offset) % categoryOrder.count
            let nextCategory = categoryOrder[nextIndex]

            // Get groups for this category
            let groups = groupsForCategory(nextCategory)
            if let firstGroup = groups.first {
                selectedCategory = nextCategory
                viewModel.selectedGroupId = firstGroup.id
                return
            }
        }
    }

    /// Switches to the previous category in order: Protected → Similar → Easy → Protected
    /// Skips empty categories.
    private func switchToPreviousCategory(from current: DuplicateCategory) {
        let categoryOrder: [DuplicateCategory] = [.easy, .similar, .protected]
        guard let currentIndex = categoryOrder.firstIndex(of: current) else { return }

        // Try each previous category, wrapping around
        for offset in 1...categoryOrder.count {
            let prevIndex = (currentIndex - offset + categoryOrder.count) % categoryOrder.count
            let prevCategory = categoryOrder[prevIndex]

            // Get groups for this category
            let groups = groupsForCategory(prevCategory)
            if let lastGroup = groups.last {
                selectedCategory = prevCategory
                viewModel.selectedGroupId = lastGroup.id
                return
            }
        }
    }

    /// Returns groups for a specific category (used for category switching).
    private func groupsForCategory(_ category: DuplicateCategory) -> [GroupInfo] {
        switch category {
        case .easy:
            return viewModel.groups.filter { $0.group.mode == .exact && !$0.isProtected }
        case .similar:
            return viewModel.groups.filter { $0.group.mode == .full && !$0.isProtected }
        case .protected:
            return viewModel.groups.filter { $0.isProtected }
        }
    }

    /// Performs the clean batch operation and shows a toast on success.
    private func performCleanBatch() async {
        // Save current group state first to capture any unsaved selections
        viewModel.saveCurrentGroupState()

        // Check permission first
        let hasPermission = await viewModel.requestPhotosPermission()
        guard hasPermission else {
            return
        }

        let result = await viewModel.cleanBatch()

        if !result.wasCancelled && result.photosDeleted > 0 {
            let formattedSize = ByteCountFormatter.string(fromByteCount: result.sizeFreed, countStyle: .file)
            cleanBatchToastMessage = "Deleted \(result.photosDeleted) photos · \(formattedSize) freed"
            showCleanBatchToast = true
        }
    }

    private func launchQuickLook() {
        guard let photo = leftPhoto, let asset = photo.asset else { return }

        // Get the photo path and launch Quick Look using qlmanage
        let resources = PHAssetResource.assetResources(for: asset)
        if let resource = resources.first {
            let filename = resource.originalFilename

            // Create a temp directory to export the photo for Quick Look
            let tempDir = FileManager.default.temporaryDirectory
            let tempURL = tempDir.appendingPathComponent(filename)

            // Request the resource data
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true

            PHAssetResourceManager.default().writeData(for: resource, toFile: tempURL, options: options) { error in
                if error == nil {
                    DispatchQueue.main.async {
                        let task = Process()
                        task.launchPath = "/usr/bin/qlmanage"
                        task.arguments = ["-p", tempURL.path]
                        try? task.run()
                    }
                }
            }
        }
    }
}

// MARK: - Browser Group Row

/// A row in the sidebar showing a group summary
private struct BrowserGroupRow: View {
    let group: GroupInfo
    let thumbnailProvider: (String) -> NSImage?
    let thumbnailUpdateToken: Int

    var body: some View {
        let _ = thumbnailUpdateToken

        HStack(spacing: PDTokens.Spacing.sm) {
            // Status indicator (left of thumbnail)
            GroupStatusIndicator(
                reviewStatus: group.reviewStatus,
                isProtected: group.isProtected
            )

            // Thumbnail
            groupThumbnailView
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.sm / 2))

            VStack(alignment: .leading, spacing: 2) {
                Text("Group \(group.id)")
                    .font(PDTokens.Typography.body)
                    .foregroundColor(PDTokens.Colors.textPrimary)

                HStack(spacing: 4) {
                    Text(group.group.mode == .exact ? "Easy" : "Similar")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(
                            group.group.mode == .exact
                                ? PDTokens.Colors.accent
                                : PDTokens.Colors.warningMuted
                        )

                    Text("\(group.photos.count)")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textTertiary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var groupThumbnailView: some View {
        if let firstPhoto = group.photos.first,
           let thumbnail = thumbnailProvider(firstPhoto.id) {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle()
                .fill(PDTokens.Colors.surfaceAlt)
                .overlay {
                    Image(systemName: "photo")
                        .font(.system(size: 14))
                        .foregroundColor(PDTokens.Colors.textTertiary)
                }
        }
    }
}

// MARK: - Keep Button Style

/// View modifier to apply primary or secondary button style for Keep buttons
private struct KeepButtonStyle: ViewModifier {
    let isPrimary: Bool

    func body(content: Content) -> some View {
        if isPrimary {
            content.pdPrimary()
        } else {
            content.pdSecondary()
        }
    }
}

// MARK: - Previews

#Preview("Duplicate Browser") {
    DuplicateBrowserView()
        .environment(AppState())
}
