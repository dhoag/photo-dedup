import SwiftUI
import AppKit

/// A horizontal strip of photo thumbnails with a draggable selection window.
///
/// Used in the duplicate browser header to show all photos in a group
/// and allow users to navigate by dragging a selection box.
struct PhotoStripWidget: View {

    // MARK: - Properties

    /// All photo thumbnails to display
    let thumbnails: [(id: String, image: NSImage?)]

    /// Current scroll position (0.0 to max offset)
    @Binding var scrollOffset: CGFloat

    /// Number of photos visible at once (default: 2)
    let visibleCount: Int

    /// Size of each thumbnail
    let thumbnailSize: CGFloat

    /// Spacing between thumbnails
    let spacing: CGFloat

    // MARK: - State

    @State private var isDragging = false
    @State private var dragStartOffset: CGFloat = 0

    // MARK: - Computed Properties

    /// Total width of all thumbnails plus spacing
    private var totalContentWidth: CGFloat {
        CGFloat(thumbnails.count) * thumbnailSize + CGFloat(thumbnails.count - 1) * spacing
    }

    /// Width of the selection box
    private var selectionBoxWidth: CGFloat {
        CGFloat(visibleCount) * thumbnailSize + CGFloat(visibleCount - 1) * spacing
    }

    /// Maximum scroll offset
    private var maxOffset: CGFloat {
        max(0, totalContentWidth - selectionBoxWidth)
    }

    /// Selection box X position based on scroll offset (scrollOffset is 0.0 to 1.0)
    private var selectionBoxX: CGFloat {
        guard maxOffset > 0 else { return 0 }
        return scrollOffset * (totalContentWidth - selectionBoxWidth)
    }

    // MARK: - Initialization

    init(
        thumbnails: [(id: String, image: NSImage?)],
        scrollOffset: Binding<CGFloat>,
        visibleCount: Int = 2,
        thumbnailSize: CGFloat = 36,
        spacing: CGFloat = 4
    ) {
        self.thumbnails = thumbnails
        self._scrollOffset = scrollOffset
        self.visibleCount = visibleCount
        self.thumbnailSize = thumbnailSize
        self.spacing = spacing
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .leading) {
            // Thumbnail strip
            HStack(spacing: spacing) {
                ForEach(Array(thumbnails.enumerated()), id: \.element.id) { index, item in
                    thumbnailView(image: item.image, index: index)
                }
            }

            // Selection box overlay
            selectionBox
                .offset(x: selectionBoxX)
                .gesture(dragGesture)
        }
        .frame(height: thumbnailSize)
    }

    // MARK: - Thumbnail View

    @ViewBuilder
    private func thumbnailView(image: NSImage?, index: Int) -> some View {
        Group {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(PDTokens.Colors.surfaceAlt)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 12))
                            .foregroundColor(PDTokens.Colors.textTertiary)
                    )
            }
        }
        .frame(width: thumbnailSize, height: thumbnailSize)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - Selection Box

    @ViewBuilder
    private var selectionBox: some View {
        RoundedRectangle(cornerRadius: 6)
            .stroke(Color.blue, lineWidth: 2)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.clear)
            )
            .frame(width: selectionBoxWidth + 4, height: thumbnailSize + 4)
            .offset(x: -2, y: 0) // Center the border around thumbnails
            .contentShape(Rectangle())
            .shadow(color: Color.blue.opacity(isDragging ? 0.3 : 0), radius: 4)
    }

    // MARK: - Drag Gesture

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = scrollOffset
                }

                guard maxOffset > 0 else { return }

                // Calculate new offset based on drag (normalized 0.0 to 1.0)
                let dragProgress = value.translation.width / maxOffset
                let newOffset = dragStartOffset + dragProgress
                scrollOffset = max(0, min(1, newOffset))
            }
            .onEnded { _ in
                isDragging = false
                // Snap to nearest photo boundary
                guard thumbnails.count > visibleCount else { return }
                let maxIndex = CGFloat(thumbnails.count - visibleCount)
                let currentIndex = scrollOffset * maxIndex
                let snappedIndex = round(currentIndex)
                scrollOffset = snappedIndex / maxIndex
            }
    }
}

// MARK: - Preview

#Preview("Photo Strip Widget") {
    struct PreviewContainer: View {
        @State private var offset: CGFloat = 0

        var body: some View {
            VStack(spacing: 20) {
                PhotoStripWidget(
                    thumbnails: (0..<8).map { ("photo-\($0)", nil) },
                    scrollOffset: $offset
                )

                Text("Offset: \(offset, specifier: "%.1f")")
                    .font(.caption)
            }
            .padding()
            .background(PDTokens.Colors.surface)
        }
    }

    return PreviewContainer()
}
