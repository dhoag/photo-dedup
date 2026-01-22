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

    // MARK: - State

    @State private var containerWidth: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartOffset: CGFloat = 0
    @State private var hoveredPhotoId: String?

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

                // Overlays
                VStack {
                    HStack {
                        shortcutBadge(number: photo.shortcutNumber)
                        Spacer()
                        if photo.isKeeper {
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
                        photo.isKeeper
                            ? DesignTokens.Colors.successMuted
                            : (isHovered ? DesignTokens.Colors.accent : Color.clear),
                        lineWidth: 2
                    )
            )

            // Metadata
            if let metadata = photo.metadata {
                metadataView(metadata: metadata)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredPhotoId = hovering ? photo.id : nil
            }
        }
        .onTapGesture(count: 2) {
            onDoubleTap?(photo.id)
        }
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
    private func metadataView(metadata: PhotoMetadata) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs / 2) {
            metadataRow(icon: "aspectratio", value: metadata.resolution)
            metadataRow(icon: "doc", value: metadata.formattedFileSize)
            metadataRow(icon: "calendar", value: metadata.formattedDate)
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

// MARK: - Preview

#Preview("Scrollable Compare Canvas") {
    struct PreviewContainer: View {
        @State private var offset: CGFloat = 0

        var body: some View {
            VStack {
                ScrollableCompareCanvas(
                    photos: (1...6).map { index in
                        ComparePhotoItem(
                            id: "photo-\(index)",
                            image: nil,
                            metadata: PhotoMetadata(
                                resolution: "4032 x 3024",
                                fileSize: Int64(index * 1_000_000),
                                date: Date()
                            ),
                            isKeeper: index == 1,
                            shortcutNumber: index
                        )
                    },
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
