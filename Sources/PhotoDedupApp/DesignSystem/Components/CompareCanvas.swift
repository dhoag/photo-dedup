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

    /// Whether this photo is the algorithm's recommended keeper.
    let isRecommended: Bool

    /// Whether this photo is currently selected (will be kept).
    /// Photos that are not selected will be deleted.
    let isSelected: Bool

    /// Keyboard shortcut number (1-4)
    let shortcutNumber: Int

    /// Legacy property for backward compatibility.
    /// Deprecated: Use `isRecommended` instead.
    var isKeeper: Bool { isRecommended }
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

    /// Called when a photo's selection is toggled (passes photo ID)
    var onToggleSelection: ((String) -> Void)?

    /// Whether the group is protected (read-only mode).
    /// When true, all photos are shown at full brightness and selection changes are ignored.
    var isProtectedGroup: Bool = false

    /// Builds the button shown in the metadata panel of a recommended photo.
    var estimateDateButton: ((String) -> EstimateDateButton)?

    // MARK: - State

    @State private var hoveredPhotoId: String?

    /// Task for delayed single-click toggle (keyed by photo ID)
    @State private var pendingToggleTask: Task<Void, Never>?

    /// Photo ID for pending toggle (to cancel if double-click occurs)
    @State private var pendingTogglePhotoId: String?

    /// Click delay duration for single vs double click disambiguation (250ms)
    private let clickDelayMs: UInt64 = 250_000_000 // nanoseconds

    // MARK: - Initialization

    /// Creates a CompareCanvas with an array of photos.
    init(
        photos: [ComparePhotoItem],
        onDoubleTap: ((String) -> Void)? = nil,
        onToggleSelection: ((String) -> Void)? = nil,
        isProtectedGroup: Bool = false,
        estimateDateButton: ((String) -> EstimateDateButton)? = nil
    ) {
        self.photos = photos
        self.onDoubleTap = onDoubleTap
        self.onToggleSelection = onToggleSelection
        self.isProtectedGroup = isProtectedGroup
        self.estimateDateButton = estimateDateButton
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
                isRecommended: recommendation == .left,
                isSelected: true,
                shortcutNumber: 1
            ),
            ComparePhotoItem(
                id: "right",
                image: rightImage,
                metadata: metaRight,
                isRecommended: recommendation == .right,
                isSelected: true,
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            GridItem(.flexible(), spacing: DesignTokens.Spacing.md, alignment: .topLeading),
            GridItem(.flexible(), spacing: DesignTokens.Spacing.md, alignment: .topLeading)
        ]

        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.md) {
                ForEach(photos) { photo in
                    photoPanel(photo: photo)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

                // Deselected overlay (when photo is not selected) - skip for protected groups
                if !photo.isSelected && !isProtectedGroup {
                    DeselectedOverlay()
                }

                // Badges overlay (always on top)
                VStack {
                    HStack {
                        // Shortcut badge (top-left) - hide for protected groups
                        if !isProtectedGroup {
                            shortcutBadge(number: photo.shortcutNumber)
                        }

                        Spacer()

                        // Recommendation badge (top-right) - visible regardless of selection and protection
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

            // Metadata section
            if let metadata = photo.metadata {
                metadataView(metadata: metadata, photo: photo)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: photo))
        .accessibilityValue(photo.isSelected ? "Selected, will be kept" : "Deselected, will be deleted")
        .accessibilityHint(isProtectedGroup ? "Group is protected. Unprotect to change selection." : "Double-tap to zoom, tap or press \(photo.shortcutNumber) to toggle selection")
        .accessibilityAddTraits(.isButton)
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

    // MARK: - Accessibility

    /// Generates an accessibility label for a photo panel.
    private func accessibilityLabel(for photo: ComparePhotoItem) -> String {
        var label = "Photo \(photo.shortcutNumber)"

        if photo.isRecommended {
            label += ", recommended"
        }

        if let metadata = photo.metadata {
            label += ", \(metadata.resolution), \(metadata.formattedFileSize)"
        }

        return label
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
            isRecommended: true,
            isSelected: true,
            shortcutNumber: 1
        ),
        ComparePhotoItem(
            id: "2",
            image: nil,
            metadata: PhotoMetadata(resolution: "3024 x 3024", fileSize: 2_100_000, date: Date()),
            isRecommended: false,
            isSelected: true,
            shortcutNumber: 2
        ),
        ComparePhotoItem(
            id: "3",
            image: nil,
            metadata: PhotoMetadata(resolution: "2048 x 1536", fileSize: 1_800_000, date: Date()),
            isRecommended: false,
            isSelected: false,
            shortcutNumber: 3
        ),
        ComparePhotoItem(
            id: "4",
            image: nil,
            metadata: PhotoMetadata(resolution: "1920 x 1080", fileSize: 1_200_000, date: Date()),
            isRecommended: false,
            isSelected: false,
            shortcutNumber: 4
        )
    ])
    .frame(width: 800, height: 600)
    .padding()
    .background(DesignTokens.Colors.background)
}
