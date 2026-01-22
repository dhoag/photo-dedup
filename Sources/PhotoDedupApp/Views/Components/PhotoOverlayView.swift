import SwiftUI
import AppKit

/// Full-screen photo overlay shown on double-click
struct PhotoOverlayView: View {
    let photo: PhotoInfo
    let photoNumber: Int  // 1-based index (which photo in the group)
    let thumbnail: NSImage?
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            // Semi-transparent background
            Color.black.opacity(0.85)
                .ignoresSafeArea()

            VStack {
                // Close button with photo number in upper left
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
                }
                .padding()

                Spacer()

                // Centered photo
                if let image = thumbnail {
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
    }
}
