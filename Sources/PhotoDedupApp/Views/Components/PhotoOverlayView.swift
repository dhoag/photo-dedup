import SwiftUI
import AppKit

/// Full-screen photo overlay shown on double-click.
/// Displays a thumbnail initially, then loads and displays the full resolution image.
/// Supports swipe gestures to navigate between photos.
struct PhotoOverlayView: View {
    let photo: PhotoInfo
    let photoNumber: Int  // 1-based index (which photo in the group)
    let totalPhotos: Int  // Total photos in the group (for navigation bounds)
    let thumbnail: NSImage?
    let onDismiss: () -> Void
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?

    /// Async closure to load the full resolution image.
    var loadFullResolution: (() async -> NSImage?)?

    /// The full resolution image once loaded.
    @State private var fullResolutionImage: NSImage?

    /// Whether full resolution is currently loading.
    @State private var isLoadingFullResolution: Bool = false

    /// The image to display (full resolution if available, otherwise thumbnail).
    private var displayImage: NSImage? {
        fullResolutionImage ?? thumbnail
    }

    /// Whether we're showing the thumbnail (not full resolution yet).
    private var isShowingThumbnail: Bool {
        fullResolutionImage == nil && thumbnail != nil
    }

    var body: some View {
        ZStack {
            // Semi-transparent background
            Color.black.opacity(0.85)
                .ignoresSafeArea()

            VStack {
                // Header with close button and resolution indicator
                HStack {
                    Button(action: onDismiss) {
                        HStack(spacing: 4) {
                            Text("\(photoNumber)")
                                .font(PDTokens.Typography.meta)
                            Image(systemName: "xmark")
                                .font(.system(size: 12))
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.5))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    // Loading indicator for full resolution
                    if isLoadingFullResolution {
                        HStack(spacing: 6) {
                            ProgressView()
                                .scaleEffect(0.7)
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            Text("Loading full resolution...")
                                .font(PDTokens.Typography.meta)
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.5))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding()

                Spacer()

                // Centered photo
                if let image = displayImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(40)
                } else {
                    VStack(spacing: PDTokens.Spacing.md) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("Loading...")
                            .foregroundColor(.white)
                    }
                }

                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
        .gesture(MagnificationGesture().onChanged { _ in onDismiss() })
        #if os(macOS)
        .discreteSwipe(
            onNext: { onNext?() },
            onPrevious: { onPrevious?() }
        )
        #endif
        .task {
            // Load full resolution when overlay appears
            guard let loadFullResolution = loadFullResolution else { return }
            isLoadingFullResolution = true
            fullResolutionImage = await loadFullResolution()
            isLoadingFullResolution = false
        }
    }
}
