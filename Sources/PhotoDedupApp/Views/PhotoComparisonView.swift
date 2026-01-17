import SwiftUI
import Photos
import PhotoDedupCore

// MARK: - PhotoComparisonView

/// A view for comparing photos side-by-side with zoom and pan support.
///
/// Features:
/// - Large preview of selected photo
/// - Magnification gesture for zoom
/// - Drag gesture for pan
/// - Photo metadata overlay
/// - "Set as Keeper" button
struct PhotoComparisonView: View {

    // MARK: - Properties

    /// The photo to display.
    let photo: PhotoInfo

    /// Whether this photo is the keeper.
    let isKeeper: Bool

    /// Called when user wants this as keeper.
    let onSetAsKeeper: () -> Void

    /// Called when user wants to close the preview.
    let onClose: () -> Void

    /// The photo library manager for loading full-size images.
    let photoLibrary: PhotoLibraryManager

    // MARK: - State

    /// Current zoom level.
    @State private var scale: CGFloat = 1.0

    /// Current pan offset.
    @State private var offset: CGSize = .zero

    /// Last recorded offset for dragging.
    @State private var lastOffset: CGSize = .zero

    /// The loaded high-resolution image.
    @State private var loadedImage: NSImage?

    /// Whether the image is loading.
    @State private var isLoading: Bool = true

    /// Whether to show metadata overlay.
    @State private var showMetadata: Bool = true

    // MARK: - Body

    var body: some View {
        ZStack {
            // Dark background
            Color.black.opacity(0.9)
                .ignoresSafeArea()

            // Main content
            VStack(spacing: 0) {
                // Toolbar
                toolbar

                // Image area
                ZStack {
                    imageView
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(magnificationGesture)
                        .gesture(dragGesture)

                    // Loading indicator
                    if isLoading {
                        ProgressView()
                            .scaleEffect(1.5)
                            .progressViewStyle(.circular)
                    }

                    // Metadata overlay
                    if showMetadata {
                        metadataOverlay
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
        }
        .task {
            await loadFullImage()
        }
    }

    // MARK: - Toolbar

    @ViewBuilder
    private var toolbar: some View {
        HStack {
            // Close button
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.8))
            .keyboardShortcut(.escape, modifiers: [])

            Spacer()

            // Keeper badge or button
            if isKeeper {
                Label("Keeper", systemImage: "star.fill")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.green)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            } else {
                Button {
                    onSetAsKeeper()
                } label: {
                    Label("Set as Keeper", systemImage: "star")
                        .font(.subheadline)
                        .fontWeight(.medium)
                }
                .buttonStyle(.borderedProminent)
            }

            Spacer()

            // View controls
            HStack(spacing: 16) {
                // Toggle metadata
                Button {
                    withAnimation {
                        showMetadata.toggle()
                    }
                } label: {
                    Image(systemName: showMetadata ? "info.circle.fill" : "info.circle")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.8))

                // Reset zoom
                Button {
                    withAnimation(.spring()) {
                        scale = 1.0
                        offset = .zero
                        lastOffset = .zero
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.8))
                .disabled(scale == 1.0 && offset == .zero)

                // Zoom level
                Text("\(Int(scale * 100))%")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(minWidth: 50)
            }
        }
        .padding()
        .background(Color.black.opacity(0.5))
    }

    // MARK: - Image View

    @ViewBuilder
    private var imageView: some View {
        if let image = loadedImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Color.clear
        }
    }

    // MARK: - Metadata Overlay

    @ViewBuilder
    private var metadataOverlay: some View {
        VStack {
            // Top badges (Live Photo, RAW, iCloud)
            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    // Live Photo badge
                    if photo.photo.isLivePhoto {
                        Label("Live", systemImage: "livephoto")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.yellow.opacity(0.8))
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                    }

                    // RAW badge
                    if photo.photo.isRAW {
                        Label("RAW", systemImage: "camera.filters")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.orange.opacity(0.8))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }

                    // iCloud / Incomplete badge
                    if photo.photo.isIncomplete || photo.photo.usedThumbnail {
                        HStack(spacing: 4) {
                            Image(systemName: "icloud")
                            Text("Incomplete")
                        }
                        .font(.caption)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.blue.opacity(0.8))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                    }
                }
                .padding()
            }

            Spacer()

            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    // Status
                    HStack(spacing: 8) {
                        if isKeeper {
                            Label("Keeper", systemImage: "star.fill")
                                .foregroundStyle(.green)
                        } else if photo.markedForDeletion {
                            Label("Marked for Deletion", systemImage: "trash.fill")
                                .foregroundStyle(.red)
                        }
                    }
                    .font(.subheadline)
                    .fontWeight(.semibold)

                    Divider()
                        .background(.white.opacity(0.3))

                    // Resolution
                    metadataRow(icon: "aspectratio", label: "Resolution", value: photo.resolution)

                    // File size
                    metadataRow(icon: "doc", label: "Size", value: photo.formattedFileSize)

                    // Date
                    metadataRow(icon: "calendar", label: "Date", value: photo.formattedDate)

                    // Quality score (if available)
                    if let score = photo.photo.qualityScore {
                        metadataRow(
                            icon: "star",
                            label: "Quality",
                            value: String(format: "%.2f", score)
                        )
                    }

                    // iCloud warning
                    if photo.photo.isIncomplete || photo.photo.usedThumbnail {
                        Divider()
                            .background(.white.opacity(0.3))
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                            Text("Hash based on thumbnail")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption2)
                    }
                }
                .padding()
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                Spacer()
            }
            .padding()
        }
    }

    @ViewBuilder
    private func metadataRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .frame(width: 20)
                .foregroundStyle(.secondary)

            Text(label)
                .foregroundStyle(.secondary)

            Spacer()

            Text(value)
                .fontWeight(.medium)
        }
        .font(.caption)
    }

    // MARK: - Gestures

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                // Clamp scale between 0.5 and 5.0
                let newScale = max(0.5, min(5.0, scale * value))
                scale = newScale
            }
            .onEnded { _ in
                // If zoomed out too much, reset
                if scale < 1.0 {
                    withAnimation(.spring()) {
                        scale = 1.0
                    }
                }
            }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }

    // MARK: - Image Loading

    private func loadFullImage() async {
        guard let asset = photo.asset else {
            isLoading = false
            return
        }

        do {
            // Load a larger image for comparison
            let size = CGSize(width: 2000, height: 2000)
            let image = try await photoLibrary.fetchThumbnail(for: asset, size: size)
            loadedImage = image
        } catch {
            // Failed to load image
        }

        isLoading = false
    }
}

// MARK: - PhotoComparisonSheet

/// A sheet presentation wrapper for PhotoComparisonView.
struct PhotoComparisonSheet: View {

    /// The photos to compare.
    let photos: [PhotoInfo]

    /// Index of currently displayed photo.
    @State private var currentIndex: Int

    /// Called when user wants to set a photo as keeper.
    let onSetAsKeeper: (String) -> Void

    /// Called when sheet should be dismissed.
    let onDismiss: () -> Void

    /// The photo library manager.
    let photoLibrary: PhotoLibraryManager

    init(
        photos: [PhotoInfo],
        initialIndex: Int = 0,
        onSetAsKeeper: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void,
        photoLibrary: PhotoLibraryManager = .shared
    ) {
        self.photos = photos
        self._currentIndex = State(initialValue: max(0, min(initialIndex, photos.count - 1)))
        self.onSetAsKeeper = onSetAsKeeper
        self.onDismiss = onDismiss
        self.photoLibrary = photoLibrary
    }

    var body: some View {
        ZStack {
            if !photos.isEmpty {
                let photo = photos[currentIndex]
                PhotoComparisonView(
                    photo: photo,
                    isKeeper: photo.isKeeper,
                    onSetAsKeeper: { onSetAsKeeper(photo.id) },
                    onClose: onDismiss,
                    photoLibrary: photoLibrary
                )

                // Navigation arrows
                navigationOverlay
            }
        }
        .onKeyPress(.leftArrow) {
            navigatePrevious()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            navigateNext()
            return .handled
        }
    }

    @ViewBuilder
    private var navigationOverlay: some View {
        HStack {
            // Previous button
            if currentIndex > 0 {
                Button {
                    navigatePrevious()
                } label: {
                    Image(systemName: "chevron.left.circle.fill")
                        .font(.largeTitle)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.7))
            }

            Spacer()

            // Next button
            if currentIndex < photos.count - 1 {
                Button {
                    navigateNext()
                } label: {
                    Image(systemName: "chevron.right.circle.fill")
                        .font(.largeTitle)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 20)

        // Page indicator
        VStack {
            Spacer()

            HStack(spacing: 8) {
                ForEach(0..<photos.count, id: \.self) { index in
                    Circle()
                        .fill(index == currentIndex ? Color.white : Color.white.opacity(0.4))
                        .frame(width: 8, height: 8)
                        .onTapGesture {
                            withAnimation {
                                currentIndex = index
                            }
                        }
                }
            }
            .padding(.bottom, 20)
        }
    }

    private func navigatePrevious() {
        if currentIndex > 0 {
            withAnimation {
                currentIndex -= 1
            }
        }
    }

    private func navigateNext() {
        if currentIndex < photos.count - 1 {
            withAnimation {
                currentIndex += 1
            }
        }
    }
}

// MARK: - Preview

#Preview("PhotoComparisonView") {
    let mockPhoto = PhotoInfo(
        photo: Photo(
            id: "test-photo-1",
            qualityScore: 0.95,
            pixelCount: 4032 * 3024,
            fileSize: 4_500_000,
            createdAt: Date()
        ),
        asset: nil,
        isKeeper: true,
        markedForDeletion: false
    )

    PhotoComparisonView(
        photo: mockPhoto,
        isKeeper: true,
        onSetAsKeeper: {},
        onClose: {},
        photoLibrary: .shared
    )
    .frame(width: 800, height: 600)
}
