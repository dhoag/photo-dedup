import SwiftUI
import Photos
import PhotoDedupCore

// MARK: - DuplicatesBrowserView

/// Main duplicates browser interface with sidebar and detail views.
///
/// Layout:
/// - Left sidebar: List of duplicate groups with thumbnails
/// - Main area: Selected group expanded view with all photos
/// - Bottom bar: Batch actions and progress
struct DuplicatesBrowserView: View {

    // MARK: - Properties

    /// The duplicates view model.
    @Bindable var viewModel: DuplicatesViewModel

    /// Width of the sidebar.
    @State private var sidebarWidth: CGFloat = 250

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            // Main content area
            HSplitView {
                // Left sidebar - groups list
                groupsSidebar
                    .frame(minWidth: 200, maxWidth: 350)

                // Main detail area
                groupDetailView
                    .frame(minWidth: 400)
            }

            // Bottom batch actions bar
            BatchActionsBar(viewModel: viewModel)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .topTrailing) {
            if viewModel.debugOverlayEnabled {
                DebugOverlayView(viewModel: viewModel)
                    .padding(12)
            }
        }
        .task {
            await viewModel.loadGroups()
        }
        .alert(
            "Error",
            isPresented: $viewModel.showErrorAlert
        ) {
            Button("OK") {
                viewModel.clearError()
            }
        } message: {
            if let error = viewModel.lastError {
                Text(error.localizedDescription)
            }
        }
        .confirmationDialog(
            "Delete \(viewModel.totalMarkedForDeletion) Photos?",
            isPresented: $viewModel.showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.deleteMarked()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will move \(viewModel.totalMarkedForDeletion) photos (\(viewModel.formattedDeletionSize)) to Recently Deleted. This action can be undone within 30 days.")
        }
        // Keyboard shortcuts
        .onKeyPress(.rightArrow) {
            viewModel.confirmGroup()
            return .handled
        }
        .onKeyPress(.return) {
            viewModel.confirmGroup()
            return .handled
        }
        .onKeyPress("s") {
            viewModel.skipGroup()
            return .handled
        }
        .onKeyPress("t") {
            viewModel.trustModeEnabled.toggle()
            return .handled
        }
        .onKeyPress("1") { selectKeeperByKey(1) }
        .onKeyPress("2") { selectKeeperByKey(2) }
        .onKeyPress("3") { selectKeeperByKey(3) }
        .onKeyPress("4") { selectKeeperByKey(4) }
        .onKeyPress("5") { selectKeeperByKey(5) }
        .onKeyPress("6") { selectKeeperByKey(6) }
        .onKeyPress("7") { selectKeeperByKey(7) }
        .onKeyPress("8") { selectKeeperByKey(8) }
        .onKeyPress("9") { selectKeeperByKey(9) }
        .keyboardShortcut(.delete, modifiers: .command) {
            if viewModel.totalMarkedForDeletion > 0 {
                viewModel.showDeleteConfirmation = true
            }
        }
    }

    // MARK: - Sidebar

    @ViewBuilder
    private var groupsSidebar: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Duplicate Groups")
                    .font(.headline)
                Spacer()
                Text("\(viewModel.totalGroups)")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
            }
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Groups list
            if viewModel.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.groups.isEmpty {
                emptyGroupsView
            } else {
                ScrollViewReader { proxy in
                    let vm = viewModel
                    List(selection: Binding(
                        get: { vm.selectedGroupId },
                        set: { newValue in
                            if let id = newValue {
                                vm.selectGroup(id)
                            }
                        }
                    )) {
                        ForEach(vm.groups) { group in
                            GroupRowView(
                                group: group,
                                thumbnailUpdateToken: vm.thumbnailUpdateToken,
                                thumbnailProvider: { vm.thumbnail(for: $0) }
                            )
                            .tag(group.id)
                            .id(group.id)
                        }
                    }
                    .listStyle(.sidebar)
                    .onChange(of: vm.selectedGroupId) { _, newId in
                        if let id = newId {
                            withAnimation {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyGroupsView: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)

            Text("No Duplicates")
                .font(.headline)

            Text("Run a scan to find duplicate photos.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Detail View

    @ViewBuilder
    private var groupDetailView: some View {
        let vm = viewModel
        if let group = vm.selectedGroup {
            GroupDetailView(
                group: group,
                thumbnailUpdateToken: vm.thumbnailUpdateToken,
                selectedPhotoId: $viewModel.selectedPhotoId,
                thumbnailProvider: { vm.thumbnail(for: $0) },
                onSwapKeeper: { vm.swapKeeper(to: $0) },
                onConfirm: { vm.confirmGroup() },
                onSkip: { vm.skipGroup() }
            )
        } else {
            ContentUnavailableView(
                "Select a Group",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Select a duplicate group from the sidebar to review it.")
            )
        }
    }

    // MARK: - Helpers

    private func selectKeeperByKey(_ index: Int) -> KeyPress.Result {
        viewModel.selectKeeperByIndex(index)
        return .handled
    }
}

// MARK: - GroupRowView

/// A row in the groups sidebar showing a group summary.
struct GroupRowView: View {

    /// The group to display.
    let group: GroupInfo

    /// Invalidation token for thumbnail updates.
    let thumbnailUpdateToken: Int

    /// Provides thumbnails for photo IDs.
    let thumbnailProvider: (String) -> NSImage?

    var body: some View {
        let _ = thumbnailUpdateToken

        return HStack(spacing: 12) {
            // Thumbnail preview
            thumbnailView
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                // Group number and count
                HStack {
                    Text("Group \(group.id)")
                        .font(.subheadline)
                        .fontWeight(.medium)

                    Text("(\(group.photos.count))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Mode badge
                HStack(spacing: 6) {
                    modeBadge

                    if group.isReviewed {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var thumbnailView: some View {
        if let firstPhoto = group.photos.first,
           let thumbnail = thumbnailProvider(firstPhoto.id) {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.2))
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
        }
    }

    @ViewBuilder
    private var modeBadge: some View {
        Text(group.group.mode == .exact ? "Exact" : "Similar")
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                group.group.mode == .exact
                    ? Color.blue.opacity(0.2)
                    : Color.orange.opacity(0.2)
            )
            .clipShape(Capsule())
    }
}

// MARK: - GroupDetailView

/// Detail view showing all photos in a group.
struct GroupDetailView: View {

    /// The group to display.
    let group: GroupInfo

    /// Invalidation token for thumbnail updates.
    let thumbnailUpdateToken: Int

    /// Currently selected photo for preview.
    @Binding var selectedPhotoId: String?

    /// Provides thumbnails for photo IDs.
    let thumbnailProvider: (String) -> NSImage?

    /// Called when user wants to swap keeper.
    let onSwapKeeper: (String) -> Void

    /// Called when user confirms the group.
    let onConfirm: () -> Void

    /// Called when user skips the group.
    let onSkip: () -> Void

    var body: some View {
        let _ = thumbnailUpdateToken

        return VStack(spacing: 0) {
            // Header
            groupHeader

            Divider()

            // Photos grid
            ScrollView {
                photosGrid
                    .padding(20)
            }

            Divider()

            // Action buttons
            actionBar
        }
    }

    @ViewBuilder
    private var groupHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Group \(group.id)")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text("\(group.photos.count) photos - \(group.group.mode == .exact ? "Exact Match" : "Similar")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if group.isReviewed {
                Label("Reviewed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var photosGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 20)
            ],
            spacing: 20
        ) {
            ForEach(Array(group.photos.enumerated()), id: \.element.id) { index, photo in
                PhotoCardView(
                    photo: photo,
                    index: index + 1,
                    thumbnail: thumbnailProvider(photo.id),
                    isSelected: selectedPhotoId == photo.id,
                    onSelect: { selectedPhotoId = photo.id },
                    onSetAsKeeper: { onSwapKeeper(photo.id) }
                )
            }
        }
    }

    @ViewBuilder
    private var actionBar: some View {
        HStack(spacing: 16) {
            // Confirm button
            Button {
                onConfirm()
            } label: {
                HStack {
                    Image(systemName: "checkmark")
                    Text("Confirm")
                }
                .frame(minWidth: 100)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: [])

            // Skip button
            Button {
                onSkip()
            } label: {
                HStack {
                    Image(systemName: "arrow.right")
                    Text("Skip")
                }
                .frame(minWidth: 100)
            }
            .buttonStyle(.bordered)

            Spacer()

            // Instructions
            Text("Press 1-\(min(9, group.photos.count)) to change keeper")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

// MARK: - PhotoCardView

/// A card displaying a single photo with metadata.
struct PhotoCardView: View {

    /// The photo to display.
    let photo: PhotoInfo

    /// 1-based index in the group.
    let index: Int

    /// The thumbnail image.
    let thumbnail: NSImage?

    /// Whether this photo is selected for preview.
    let isSelected: Bool

    /// Called when photo is selected.
    let onSelect: () -> Void

    /// Called when user wants this as keeper.
    let onSetAsKeeper: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Image area
            ZStack(alignment: .topLeading) {
                thumbnailImage
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                // Badges
                HStack {
                    // Index badge
                    Text("\(index)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())

                    Spacer()

                    // Status badge
                    statusBadge
                }
                .padding(8)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(borderColor, lineWidth: borderWidth)
            )
            .onTapGesture {
                onSelect()
            }

            // Metadata
            VStack(alignment: .leading, spacing: 4) {
                // Resolution
                HStack {
                    Image(systemName: "aspectratio")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(photo.resolution)
                        .font(.caption)
                }

                // File size
                HStack {
                    Image(systemName: "doc")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(photo.formattedFileSize)
                        .font(.caption)
                }

                // Date
                HStack {
                    Image(systemName: "calendar")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(photo.formattedDate)
                        .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)

            // Set as keeper button (only for non-keepers)
            if !photo.isKeeper {
                Button {
                    onSetAsKeeper()
                } label: {
                    Text("Set as Keeper")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 8)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var thumbnailImage: some View {
        if let image = thumbnail {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.2))
                .overlay {
                    ProgressView()
                }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if photo.isKeeper {
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                Text("Keep")
            }
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.green)
            .foregroundStyle(.white)
            .clipShape(Capsule())
        } else if photo.markedForDeletion {
            HStack(spacing: 4) {
                Image(systemName: "trash.fill")
                Text("Delete")
            }
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.red.opacity(0.8))
            .foregroundStyle(.white)
            .clipShape(Capsule())
        }
    }

    private var borderColor: Color {
        if photo.isKeeper {
            return .green
        } else if isSelected {
            return .accentColor
        } else {
            return .clear
        }
    }

    private var borderWidth: CGFloat {
        if photo.isKeeper {
            return 3
        } else if isSelected {
            return 2
        } else {
            return 0
        }
    }
}

// MARK: - DebugOverlayView

struct DebugOverlayView: View {
    let viewModel: DuplicatesViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Debug Overlay")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))

            Text("Group: \(viewModel.debugGroupIndex)/\(viewModel.debugGroupCount) id \(viewModel.debugGroupId ?? 0)")
            Text("Assets: \(viewModel.debugAssetsFetched)/\(viewModel.debugAssetsRequested) in \(formatMs(viewModel.debugAssetFetchMs))")
            Text("Thumbs: \(viewModel.debugThumbnailsLoaded) ok / \(viewModel.debugThumbnailsFailed) fail / \(viewModel.debugThumbnailsInFlight) in-flight")
            Text("Last: \(viewModel.debugLastPhotoId) \(formatMs(viewModel.debugLastThumbnailMs))")
        }
        .font(.system(size: 11, weight: .regular, design: .monospaced))
        .padding(10)
        .background(Color.black.opacity(0.7))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func formatMs(_ value: Double) -> String {
        String(format: "%.1fms", value)
    }
}

// MARK: - View Extensions

extension View {
    /// Adds a keyboard shortcut that executes an action.
    func keyboardShortcut(_ key: KeyEquivalent, modifiers: EventModifiers, action: @escaping () -> Void) -> some View {
        self.background {
            Button("") {
                action()
            }
            .keyboardShortcut(key, modifiers: modifiers)
            .opacity(0)
        }
    }
}

// MARK: - Preview

#Preview {
    DuplicatesBrowserView(viewModel: DuplicatesViewModel())
        .frame(width: 1000, height: 700)
}
