import SwiftUI
import AppKit

// MARK: - RecommendationSide

/// Indicates which side is recommended for keeping.
enum RecommendationSide: Equatable {
    case left
    case right
}

// MARK: - PhotoMetadata

/// Metadata for a photo in the comparison view.
struct PhotoMetadata: Equatable {
    /// Image resolution as a string (e.g., "4032 x 3024").
    let resolution: String

    /// File size in bytes.
    let fileSize: Int64

    /// Creation or modification date.
    let date: Date

    /// Formatted file size string.
    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    /// Formatted date string.
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - ComparePhotoItem

/// A single photo item for the comparison canvas.
struct ComparePhotoItem: Identifiable, Equatable {
    let id: String
    let image: NSImage?
    let metadata: PhotoMetadata?
    let isKeeper: Bool
    /// Keyboard shortcut number (1-4)
    let shortcutNumber: Int
}

// MARK: - CompareCanvas

/// A photo comparison component that displays 2-4 photos.
///
/// Displays photos with metadata and recommendation badges.
/// - 2 photos: side-by-side layout
/// - 3-4 photos: 2x2 grid layout
///
/// Example:
/// ```swift
/// CompareCanvas(photos: [
///     ComparePhotoItem(id: "1", image: img1, metadata: meta1, isKeeper: true, shortcutNumber: 1),
///     ComparePhotoItem(id: "2", image: img2, metadata: meta2, isKeeper: false, shortcutNumber: 2)
/// ])
/// ```
struct CompareCanvas: View {

    // MARK: - Properties

    /// Photos to display (2-4 items)
    let photos: [ComparePhotoItem]

    /// Called when a photo is double-tapped (passes photo ID)
    var onDoubleTap: ((String) -> Void)?

    // MARK: - State

    @State private var hoveredPhotoId: String?

    // MARK: - Initialization

    /// Creates a CompareCanvas with an array of photos.
    init(photos: [ComparePhotoItem], onDoubleTap: ((String) -> Void)? = nil) {
        self.photos = photos
        self.onDoubleTap = onDoubleTap
    }

    /// Legacy initializer for backward compatibility (2 photos only).
    init(
        leftImage: NSImage? = nil,
        rightImage: NSImage? = nil,
        recommendation: RecommendationSide? = nil,
        metaLeft: PhotoMetadata? = nil,
        metaRight: PhotoMetadata? = nil
    ) {
        self.photos = [
            ComparePhotoItem(
                id: "left",
                image: leftImage,
                metadata: metaLeft,
                isKeeper: recommendation == .left,
                shortcutNumber: 1
            ),
            ComparePhotoItem(
                id: "right",
                image: rightImage,
                metadata: metaRight,
                isKeeper: recommendation == .right,
                shortcutNumber: 2
            )
        ]
    }

    // MARK: - Body

    var body: some View {
        Group {
            if photos.count <= 2 {
                // Side-by-side layout for 2 photos
                twoPhotoLayout
            } else {
                // 2x2 grid for 3-4 photos
                gridLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DesignTokens.Spacing.md)
        .background(DesignTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.lg))
    }

    // MARK: - Two Photo Layout

    @ViewBuilder
    private var twoPhotoLayout: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            if let first = photos.first {
                photoPanel(photo: first)
            }

            Rectangle()
                .fill(DesignTokens.Colors.divider)
                .frame(width: 1)

            if photos.count > 1 {
                photoPanel(photo: photos[1])
            }
        }
    }

    // MARK: - Grid Layout

    @ViewBuilder
    private var gridLayout: some View {
        let columns = [
            GridItem(.flexible(), spacing: DesignTokens.Spacing.md),
            GridItem(.flexible(), spacing: DesignTokens.Spacing.md)
        ]

        LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.md) {
            ForEach(photos) { photo in
                photoPanel(photo: photo)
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
                // Image
                imageView(image: photo.image)

                // Overlays
                VStack {
                    HStack {
                        // Shortcut badge (top-left)
                        shortcutBadge(number: photo.shortcutNumber)

                        Spacer()

                        // Recommendation badge (top-right)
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

            // Metadata section
            if let metadata = photo.metadata {
                metadataView(metadata: metadata)
            }
        }
        .frame(maxWidth: .infinity)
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

    // MARK: - Shortcut Badge

    @ViewBuilder
    private func shortcutBadge(number: Int) -> some View {
        Text("\(number)")
            .font(DesignTokens.Typography.metaMedium)
            .frame(width: 24, height: 24)
            .background(Color.black.opacity(0.6))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Recommendation Badge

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

#Preview("CompareCanvas - 2 Photos") {
    CompareCanvas(
        leftImage: nil,
        rightImage: nil,
        recommendation: .left,
        metaLeft: PhotoMetadata(
            resolution: "4032 x 3024",
            fileSize: 4_500_000,
            date: Date()
        ),
        metaRight: PhotoMetadata(
            resolution: "3024 x 3024",
            fileSize: 2_100_000,
            date: Date().addingTimeInterval(-86400)
        )
    )
    .frame(width: 800, height: 500)
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("CompareCanvas - 4 Photos Grid") {
    CompareCanvas(photos: [
        ComparePhotoItem(
            id: "1",
            image: nil,
            metadata: PhotoMetadata(resolution: "4032 x 3024", fileSize: 4_500_000, date: Date()),
            isKeeper: true,
            shortcutNumber: 1
        ),
        ComparePhotoItem(
            id: "2",
            image: nil,
            metadata: PhotoMetadata(resolution: "3024 x 3024", fileSize: 2_100_000, date: Date()),
            isKeeper: false,
            shortcutNumber: 2
        ),
        ComparePhotoItem(
            id: "3",
            image: nil,
            metadata: PhotoMetadata(resolution: "2048 x 1536", fileSize: 1_800_000, date: Date()),
            isKeeper: false,
            shortcutNumber: 3
        ),
        ComparePhotoItem(
            id: "4",
            image: nil,
            metadata: PhotoMetadata(resolution: "1920 x 1080", fileSize: 1_200_000, date: Date()),
            isKeeper: false,
            shortcutNumber: 4
        )
    ])
    .frame(width: 800, height: 600)
    .padding()
    .background(DesignTokens.Colors.background)
}
