import SwiftUI
import AppKit

/// A horizontally scrollable photo comparison canvas.
///
/// For groups with 5+ photos, displays all photos in a horizontal row
/// where 2 photos are visible at a time. Supports drag-to-scroll and
/// synchronizes with external scroll offset binding.
struct ScrollableCompareCanvas: View {

    // MARK: - Properties

    /// All photos in the group
    let photos: [ComparePhotoItem]

    /// Scroll offset binding (normalized 0.0 to 1.0)
    @Binding var scrollOffset: CGFloat

    /// Called when a photo is double-tapped
    var onDoubleTap: ((String) -> Void)?

    /// Called when a photo's selection is toggled (passes photo ID)
    var onToggleSelection: ((String) -> Void)?

    /// Whether the group is protected (read-only mode).
    /// When true, all photos are shown at full brightness and selection changes are ignored.
    var isProtectedGroup: Bool = false

    /// Builds the button shown in the metadata panel of a recommended photo.
    var estimateDateButton: ((String) -> EstimateDateButton)?

    /// Whether scroll wheel handling is enabled (set to false when overlay is showing)
    var isScrollEnabled: Bool = true

    // MARK: - State

    @State private var containerWidth: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartOffset: CGFloat = 0
    @State private var hoveredPhotoId: String?

    /// Task for pending single-click toggle (cancelled by double-click)
    @State private var pendingToggleTask: Task<Void, Never>?

    /// Photo ID for pending toggle (to cancel if double-click occurs)
    @State private var pendingTogglePhotoId: String?

    /// Click delay duration for single vs double click disambiguation (250ms)
    private let clickDelayMs: UInt64 = 250_000_000 // nanoseconds

    // MARK: - Computed Properties

    /// Width of a single photo panel (including spacing)
    private var photoPanelWidth: CGFloat {
        // Each visible photo takes half the container width
        (containerWidth - DesignTokens.Spacing.md) / 2
    }

    /// Total scrollable width
    private var totalContentWidth: CGFloat {
        CGFloat(photos.count) * photoPanelWidth + CGFloat(photos.count - 1) * DesignTokens.Spacing.md
    }

    /// Maximum scroll offset in points
    private var maxScrollPoints: CGFloat {
        max(0, totalContentWidth - containerWidth)
    }

    /// Current scroll position in points
    private var scrollPositionPoints: CGFloat {
        scrollOffset * maxScrollPoints
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { geometry in
            let _ = updateContainerWidth(geometry.size.width)

            HStack(spacing: DesignTokens.Spacing.md) {
                ForEach(photos) { photo in
                    photoPanel(photo: photo)
                        .frame(width: photoPanelWidth)
                }
            }
            .padding(DesignTokens.Spacing.md)
            .offset(x: -scrollPositionPoints)
            .gesture(canvasDragGesture)
            .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.8), value: scrollOffset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.lg))
        .clipped()
        #if os(macOS)
        .photoScrollWheel(scrollOffset: $scrollOffset, photoCount: photos.count, enableWrapAround: true, isEnabled: isScrollEnabled)
        #endif
    }

    // MARK: - Update Container Width

    private func updateContainerWidth(_ width: CGFloat) {
        DispatchQueue.main.async {
            if containerWidth != width {
                containerWidth = width
            }
        }
    }

    // MARK: - Canvas Drag Gesture

    private var canvasDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = scrollOffset
                }

                guard maxScrollPoints > 0 else { return }

                // Convert drag translation to scroll offset change
                let dragDelta = -value.translation.width / maxScrollPoints
                let newOffset = dragStartOffset + dragDelta
                scrollOffset = max(0, min(1, newOffset))
            }
            .onEnded { _ in
                isDragging = false

                // Snap to nearest photo boundary
                guard photos.count > 2 else { return }
                let maxIndex = photos.count - 2
                let currentIndex = scrollOffset * CGFloat(maxIndex)
                let snappedIndex = round(currentIndex)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    scrollOffset = snappedIndex / CGFloat(maxIndex)
                }
            }
    }

    // MARK: - Photo Panel

    @ViewBuilder
    private func photoPanel(photo: ComparePhotoItem) -> some View {
        let isHovered = hoveredPhotoId == photo.id

        VStack(spacing: DesignTokens.Spacing.sm) {
            // Image container
            ZStack {
                imageView(image: photo.image)

                // Deselected overlay (when photo is not selected) - skip for protected groups
                if !photo.isSelected && !isProtectedGroup {
                    DeselectedOverlay()
                }

                // Badges overlay (always on top)
                VStack {
                    HStack {
                        // Shortcut badge - hide for protected groups
                        if !isProtectedGroup {
                            shortcutBadge(number: photo.shortcutNumber)
                        }
                        Spacer()
                        // Recommendation badge - visible regardless of protection
                        if photo.isRecommended {
                            recommendationBadge
                        }
                    }
                    Spacer()
                }
                .padding(DesignTokens.Spacing.sm)
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .stroke(
                        photo.isRecommended
                            ? DesignTokens.Colors.successMuted
                            : (isHovered && !isProtectedGroup ? DesignTokens.Colors.accent : Color.clear),
                        lineWidth: 2
                    )
            )

            // Metadata
            if let metadata = photo.metadata {
                metadataView(metadata: metadata, photo: photo)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredPhotoId = hovering ? photo.id : nil
            }
        }
        .onTapGesture(count: 2) {
            // Double-click: Cancel any pending toggle and zoom
            cancelPendingToggle()
            onDoubleTap?(photo.id)
        }
        .onTapGesture(count: 1) {
            // Single click: Start delayed toggle (allows double-click to cancel)
            // Ignore selection changes for protected groups
            if !isProtectedGroup {
                startDelayedToggle(for: photo.id)
            }
        }
    }

    // MARK: - Click Delay Handling

    /// Starts a delayed toggle for the given photo ID.
    /// The toggle fires after 250ms unless cancelled by a double-click.
    private func startDelayedToggle(for photoId: String) {
        // Cancel any existing pending toggle
        cancelPendingToggle()

        // Store the photo ID for tracking
        pendingTogglePhotoId = photoId

        // Start a new delayed task
        pendingToggleTask = Task {
            do {
                // Wait for the click delay duration
                try await Task.sleep(nanoseconds: clickDelayMs)

                // If not cancelled, execute the toggle on main thread
                await MainActor.run {
                    // Verify we're still targeting the same photo
                    if pendingTogglePhotoId == photoId {
                        onToggleSelection?(photoId)
                        pendingTogglePhotoId = nil
                    }
                }
            } catch {
                // Task was cancelled (likely due to double-click)
            }
        }
    }

    /// Cancels any pending toggle operation.
    /// Called when double-click is detected before the delay expires.
    private func cancelPendingToggle() {
        pendingToggleTask?.cancel()
        pendingToggleTask = nil
        pendingTogglePhotoId = nil
    }

    // MARK: - Image View

    @ViewBuilder
    private func imageView(image: NSImage?) -> some View {
        if let image = image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Rectangle()
                .fill(DesignTokens.Colors.surfaceAlt)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    VStack(spacing: DesignTokens.Spacing.sm) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .progressViewStyle(.circular)
                        Text("Loading...")
                            .font(DesignTokens.Typography.meta)
                            .foregroundStyle(DesignTokens.Colors.textTertiary)
                    }
                )
        }
    }

    // MARK: - Badges

    @ViewBuilder
    private func shortcutBadge(number: Int) -> some View {
        Text("\(number)")
            .font(DesignTokens.Typography.metaMedium)
            .frame(width: 24, height: 24)
            .background(Color.black.opacity(0.6))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var recommendationBadge: some View {
        HStack(spacing: DesignTokens.Spacing.xs / 2) {
            Image(systemName: "star.fill")
                .font(.system(size: 10))
            Text("Recommended")
                .font(DesignTokens.Typography.metaMedium)
        }
        .padding(.horizontal, DesignTokens.Spacing.sm)
        .padding(.vertical, DesignTokens.Spacing.xs / 2)
        .background(DesignTokens.Colors.successMuted)
        .foregroundStyle(.white)
        .clipShape(Capsule())
    }

    // MARK: - Metadata View

    @ViewBuilder
    private func metadataView(metadata: PhotoMetadata, photo: ComparePhotoItem) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs / 2) {
                metadataRow(icon: "aspectratio", value: metadata.resolution)
                metadataRow(icon: "doc", value: metadata.formattedFileSize)
                metadataRow(icon: "calendar", value: metadata.formattedDate)
            }
            if photo.isRecommended, let estimateDateButton {
                Spacer()
                estimateDateButton(photo.id)
                    .id(photo.id) // Panels are reused, so close the popup when the photo changes
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Spacing.sm)
        .background(DesignTokens.Colors.surfaceAlt)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
    }

    @ViewBuilder
    private func metadataRow(icon: String, value: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(DesignTokens.Colors.textTertiary)
                .frame(width: 14)
            Text(value)
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }
    }
}

// MARK: - Preview Helper

private func makePreviewPhotos() -> [ComparePhotoItem] {
    [
        ComparePhotoItem(
            id: "photo-1", image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 1_000_000, date: Date()),
            isRecommended: true, isSelected: true, shortcutNumber: 1
        ),
        ComparePhotoItem(
            id: "photo-2", image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 2_000_000, date: Date()),
            isRecommended: false, isSelected: true, shortcutNumber: 2
        ),
        ComparePhotoItem(
            id: "photo-3", image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 3_000_000, date: Date()),
            isRecommended: false, isSelected: true, shortcutNumber: 3
        ),
        ComparePhotoItem(
            id: "photo-4", image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 4_000_000, date: Date()),
            isRecommended: false, isSelected: true, shortcutNumber: 4
        ),
        ComparePhotoItem(
            id: "photo-5", image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 5_000_000, date: Date()),
            isRecommended: false, isSelected: false, shortcutNumber: 5
        ),
        ComparePhotoItem(
            id: "photo-6", image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 6_000_000, date: Date()),
            isRecommended: false, isSelected: false, shortcutNumber: 6
        )
    ]
}

// MARK: - Preview

#Preview("Scrollable Compare Canvas") {
    struct PreviewContainer: View {
        @State private var offset: CGFloat = 0

        var body: some View {
            VStack {
                ScrollableCompareCanvas(
                    photos: makePreviewPhotos(),
                    scrollOffset: $offset
                )
                .frame(height: 400)

                Slider(value: $offset, in: 0...1)
                    .padding()
            }
            .padding()
        }
    }

    return PreviewContainer()
}
