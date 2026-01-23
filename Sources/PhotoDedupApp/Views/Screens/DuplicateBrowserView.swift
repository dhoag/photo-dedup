import SwiftUI
import Photos
import AppKit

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
                groups = groups.filter { $0.group.mode == .exact }
            case .similar:
                groups = groups.filter { $0.group.mode == .full }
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

    /// Count of easy (exact) duplicate groups
    private var easyCount: Int {
        viewModel.groups.filter { $0.group.mode == .exact }.count
    }

    /// Count of similar groups
    private var similarCount: Int {
        viewModel.groups.filter { $0.group.mode == .full }.count
    }

    /// Currently selected group
    private var selectedGroup: GroupInfo? {
        guard let id = viewModel.selectedGroupId else { return nil }
        return viewModel.groups.first { $0.id == id }
    }

    /// Photos to display in the compare canvas
    private var displayPhotos: [PhotoInfo] {
        guard let photos = selectedGroup?.photos else { return [] }
        if photos.count < 5 {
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

    /// Compare photo items for the canvas
    private var comparePhotoItems: [ComparePhotoItem] {
        displayPhotos.enumerated().map { index, photo in
            ComparePhotoItem(
                id: photo.id,
                image: viewModel.thumbnail(for: photo.id),
                metadata: PhotoMetadata(
                    resolution: photo.resolution,
                    fileSize: photo.photo.fileSize ?? 0,
                    date: photo.photo.createdAt ?? Date()
                ),
                isKeeper: photo.isKeeper,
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

    /// All photo items for scrollable canvas (used for groups with 5+ photos)
    private var allComparePhotoItems: [ComparePhotoItem] {
        guard let photos = selectedGroup?.photos else { return [] }
        return photos.enumerated().map { index, photo in
            ComparePhotoItem(
                id: photo.id,
                image: viewModel.thumbnail(for: photo.id),
                metadata: PhotoMetadata(
                    resolution: photo.resolution,
                    fileSize: photo.photo.fileSize ?? 0,
                    date: photo.photo.createdAt ?? Date()
                ),
                isKeeper: photo.isKeeper,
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

        // Comparison data
        var comparisonPairs: [(key: String, value: String)] = []
        if let keeper = group.keeper {
            comparisonPairs.append(("Resolution", keeper.resolution))
            comparisonPairs.append(("File Size", keeper.formattedFileSize))
            comparisonPairs.append(("Date", keeper.formattedDate))
        }

        if !comparisonPairs.isEmpty {
            sections.append(.keyValues(id: "comparison", title: "Recommended Photo", pairs: comparisonPairs))
        }

        return sections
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
        .toast(
            isPresented: .init(
                get: { viewModel.toastManager.isShowing },
                set: { viewModel.toastManager.isShowing = $0 }
            ),
            message: viewModel.toastManager.message,
            undoAction: viewModel.toastManager.undoAction
        )
        .searchable(text: $searchText, placement: .sidebar, prompt: "Search groups...")
        .background(PDTokens.Colors.background)
        .toolbar {
            browserToolbarContent
        }
        // Keyboard shortcuts
        .onKeyPress(.upArrow) {
            navigateToPreviousGroup()
            return .handled
        }
        .onKeyPress(.downArrow) {
            navigateToNextGroup()
            return .handled
        }
        .onKeyPress("1") {
            keepPhoto(at: 0)
            return .handled
        }
        .onKeyPress("2") {
            keepPhoto(at: 1)
            return .handled
        }
        .onKeyPress("3") {
            keepPhoto(at: 2)
            return .handled
        }
        .onKeyPress("4") {
            keepPhoto(at: 3)
            return .handled
        }
        .onKeyPress("s") {
            skipGroup()
            return .handled
        }
        .onKeyPress(.return) {
            keepPhoto(at: 0)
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
        .task {
            await viewModel.loadGroups()
            // Select first group from filtered list based on category
            if let category = appState?.journey.currentCategory {
                let filtered = viewModel.groups.filter { group in
                    switch category {
                    case .easy: return group.group.mode == .exact
                    case .similar: return group.group.mode == .full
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
        .onChange(of: viewModel.selectedGroupId) { _, _ in
            // Reset zoom, pan, and photo scroll when switching groups
            resetPhotoScroll()
        }
        .alert("Error", isPresented: $viewModel.showErrorAlert) {
            Button("OK") { viewModel.clearError() }
        } message: {
            if let error = viewModel.lastError {
                Text(error.localizedDescription)
            }
        }
    }

    // MARK: - Sidebar View

    @ViewBuilder
    private var browserSidebarView: some View {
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
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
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

                        ZStack(alignment: .bottomTrailing) {
                            // Canvas container with clipping
                            browserCompareCanvasSection
                                .frame(width: max(1, baseWidth), height: max(1, baseHeight))
                                .scaleEffect(zoomScale, anchor: .center)
                                .offset(totalOffset)
                                .frame(width: geometry.size.width, height: geometry.size.height)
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
                   let photoIndex = displayPhotos.firstIndex(where: { $0.id == photoId }) {
                    let photo = displayPhotos[photoIndex]
                    PhotoOverlayView(
                        photo: photo,
                        photoNumber: photoIndex + 1,
                        thumbnail: viewModel.thumbnail(for: photoId),
                        onDismiss: { overlayPhotoId = nil }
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
            if group.photos.count >= 5 {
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
        if let group = selectedGroup, group.photos.count >= 5 {
            // Scrollable canvas for large groups
            ScrollableCompareCanvas(
                photos: allComparePhotoItems,
                scrollOffset: $photoScrollOffset,
                onDoubleTap: { photoId in
                    overlayPhotoId = photoId
                }
            )
        } else {
            // Standard canvas for small groups
            CompareCanvas(
                photos: comparePhotoItems,
                onDoubleTap: { photoId in
                    overlayPhotoId = photoId
                }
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
                Spacer()

                // Dynamic Keep buttons based on number of photos
                ForEach(Array(displayPhotos.enumerated()), id: \.offset) { index, _ in
                    Button {
                        keepPhoto(at: index)
                    } label: {
                        HStack(spacing: PDTokens.Spacing.sm) {
                            if !isCompact {
                                Text("Keep")
                                    .font(PDTokens.Typography.bodyMedium)
                            }

                            Text("\(index + 1)")
                                .font(PDTokens.Typography.meta)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(index == 0 ? Color.white.opacity(0.2) : PDTokens.Colors.divider)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                        .padding(.vertical, PDTokens.Spacing.sm)
                    }
                    .modifier(KeepButtonStyle(isPrimary: index == 0))
                }

                // Skip button
                Button {
                    skipGroup()
                } label: {
                    HStack(spacing: PDTokens.Spacing.sm) {
                        if !isCompact {
                            Text("Skip")
                                .font(PDTokens.Typography.bodyMedium)
                        }

                        Text("S")
                            .font(PDTokens.Typography.meta)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PDTokens.Colors.divider)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .padding(.horizontal, isCompact ? PDTokens.Spacing.md : PDTokens.Spacing.lg)
                    .padding(.vertical, PDTokens.Spacing.sm)
                }
                .pdTertiary()

                Spacer()

                // Clean button - always cleans all reviewed groups
                // Shows photo count (not group count) and is secondary style (Keep 1 is primary)
                Button {
                    let result = viewModel.cleanAllReviewedGroups()
                    // If all groups are cleaned, navigate to post-run summary
                    if result.wasLastGroup {
                        appState?.journey.transition(to: .postRunSummary)
                    }
                } label: {
                    // Calculate photos to delete from reviewed groups + current group
                    let currentGroupDeletionCount = selectedGroup?.photosToDelete.count ?? 0
                    let reviewedDeletionCount = viewModel.totalMarkedForDeletion
                    let isCurrentGroupReviewed = selectedGroup.map { viewModel.reviewedGroupIds.contains($0.id) } ?? true
                    let totalToDelete = reviewedDeletionCount + (isCurrentGroupReviewed ? 0 : currentGroupDeletionCount)
                    let displayCount = max(1, totalToDelete)

                    let currentGroupSize = selectedGroup?.totalDeletionSize ?? 0
                    let totalSize = viewModel.totalDeletionSize + (isCurrentGroupReviewed ? 0 : currentGroupSize)
                    let formattedSize = ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)

                    if isCompact {
                        Text("Clean \(displayCount)")
                            .font(PDTokens.Typography.bodyMedium)
                            .padding(.horizontal, PDTokens.Spacing.md)
                            .padding(.vertical, PDTokens.Spacing.sm)
                    } else {
                        Text("Clean \(displayCount) (\(formattedSize))")
                            .font(PDTokens.Typography.bodyMedium)
                            .padding(.horizontal, PDTokens.Spacing.lg)
                            .padding(.vertical, PDTokens.Spacing.sm)
                    }
                }
                .pdSecondary()
                // Never disabled - always able to clean current selection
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

    /// Keeps the photo at the given index (0-based)
    private func keepPhoto(at index: Int) {
        guard index < displayPhotos.count else { return }
        let photo = displayPhotos[index]
        viewModel.swapKeeper(to: photo.id)
        viewModel.confirmGroup()
    }

    private func skipGroup() {
        viewModel.skipGroup()
    }

    private func navigateToPreviousGroup() {
        viewModel.moveToPreviousGroup()
    }

    private func navigateToNextGroup() {
        viewModel.moveToNextGroup()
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

                    if group.isReviewed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(PDTokens.Colors.successMuted)
                    }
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
