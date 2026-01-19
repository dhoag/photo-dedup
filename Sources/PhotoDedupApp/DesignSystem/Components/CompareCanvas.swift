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

// MARK: - CompareCanvas

/// A side-by-side photo comparison component.
///
/// Displays two photos with metadata, recommendation badges,
/// and keyboard shortcut hints for quick selection.
///
/// Example:
/// ```swift
/// CompareCanvas(
///     leftImage: image1,
///     rightImage: image2,
///     recommendation: .left,
///     metaLeft: metadata1,
///     metaRight: metadata2,
///     onSelectLeft: { keepLeft() },
///     onSelectRight: { keepRight() }
/// )
/// ```
struct CompareCanvas: View {

    // MARK: - Properties

    /// The left image to display.
    let leftImage: NSImage?

    /// The right image to display.
    let rightImage: NSImage?

    /// Which side is recommended (if any).
    let recommendation: RecommendationSide?

    /// Metadata for the left photo.
    let metaLeft: PhotoMetadata?

    /// Metadata for the right photo.
    let metaRight: PhotoMetadata?

    /// Action when left photo is selected.
    let onSelectLeft: (() -> Void)?

    /// Action when right photo is selected.
    let onSelectRight: (() -> Void)?

    // MARK: - State

    @State private var hoveredSide: RecommendationSide?

    // MARK: - Initialization

    init(
        leftImage: NSImage? = nil,
        rightImage: NSImage? = nil,
        recommendation: RecommendationSide? = nil,
        metaLeft: PhotoMetadata? = nil,
        metaRight: PhotoMetadata? = nil,
        onSelectLeft: (() -> Void)? = nil,
        onSelectRight: (() -> Void)? = nil
    ) {
        self.leftImage = leftImage
        self.rightImage = rightImage
        self.recommendation = recommendation
        self.metaLeft = metaLeft
        self.metaRight = metaRight
        self.onSelectLeft = onSelectLeft
        self.onSelectRight = onSelectRight
    }

    // MARK: - Body

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            // Left photo
            photoPanel(
                image: leftImage,
                metadata: metaLeft,
                isRecommended: recommendation == .left,
                shortcutKey: "1",
                side: .left,
                onSelect: onSelectLeft
            )

            // Divider
            Rectangle()
                .fill(DesignTokens.Colors.divider)
                .frame(width: 1)

            // Right photo
            photoPanel(
                image: rightImage,
                metadata: metaRight,
                isRecommended: recommendation == .right,
                shortcutKey: "2",
                side: .right,
                onSelect: onSelectRight
            )
        }
        .padding(DesignTokens.Spacing.md)
        .background(DesignTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.lg))
    }

    // MARK: - Photo Panel

    @ViewBuilder
    private func photoPanel(
        image: NSImage?,
        metadata: PhotoMetadata?,
        isRecommended: Bool,
        shortcutKey: String,
        side: RecommendationSide,
        onSelect: (() -> Void)?
    ) -> some View {
        let isHovered = hoveredSide == side

        VStack(spacing: DesignTokens.Spacing.sm) {
            // Image container
            ZStack(alignment: .topTrailing) {
                // Image
                imageView(image: image)

                // Recommendation badge
                if isRecommended {
                    recommendationBadge
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .stroke(
                        isRecommended
                            ? DesignTokens.Colors.successMuted
                            : (isHovered ? DesignTokens.Colors.accent : Color.clear),
                        lineWidth: 2
                    )
            )

            // Metadata section
            if let metadata = metadata {
                metadataView(metadata: metadata)
            }

            // Selection button with keyboard hint
            if let action = onSelect {
                selectionButton(
                    shortcutKey: shortcutKey,
                    isRecommended: isRecommended,
                    action: action
                )
            }
        }
        .frame(maxWidth: .infinity)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredSide = hovering ? side : nil
            }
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
                    Image(systemName: "photo")
                        .font(.system(size: 48))
                        .foregroundStyle(DesignTokens.Colors.textTertiary)
                )
        }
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
        .padding(DesignTokens.Spacing.sm)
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

    // MARK: - Selection Button

    @ViewBuilder
    private func selectionButton(
        shortcutKey: String,
        isRecommended: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text("Keep This")
                    .font(DesignTokens.Typography.bodyMedium)

                // Keyboard shortcut hint
                Text(shortcutKey)
                    .font(DesignTokens.Typography.meta)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.15))
                    )
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.Spacing.sm)
        }
        .buttonStyle(CompareButtonStyle(isRecommended: isRecommended))
    }
}

// MARK: - Compare Button Style

/// Button style for selection buttons in CompareCanvas.
private struct CompareButtonStyle: ButtonStyle {
    let isRecommended: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                isRecommended
                    ? DesignTokens.Colors.successMuted
                    : DesignTokens.Colors.accent
            )
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Preview

#Preview("CompareCanvas") {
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
        ),
        onSelectLeft: { print("Selected left") },
        onSelectRight: { print("Selected right") }
    )
    .frame(width: 800, height: 500)
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("CompareCanvas - No Recommendation") {
    CompareCanvas(
        leftImage: nil,
        rightImage: nil,
        recommendation: nil,
        metaLeft: PhotoMetadata(
            resolution: "4032 x 3024",
            fileSize: 4_500_000,
            date: Date()
        ),
        metaRight: PhotoMetadata(
            resolution: "4032 x 3024",
            fileSize: 4_600_000,
            date: Date()
        ),
        onSelectLeft: { print("Selected left") },
        onSelectRight: { print("Selected right") }
    )
    .frame(width: 800, height: 500)
    .padding()
    .background(DesignTokens.Colors.background)
}
