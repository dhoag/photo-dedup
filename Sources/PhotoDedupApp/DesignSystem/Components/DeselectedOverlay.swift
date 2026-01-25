import SwiftUI

// MARK: - DeselectedOverlay

/// An overlay view that indicates a photo has been deselected for deletion.
///
/// Displays a semi-transparent dark overlay with a red border and "REMOVE" ribbon at the bottom.
/// Apply this overlay to photos that the user has deselected (marked for deletion).
///
/// The design is color-blind friendly, using shape (border), text ("REMOVE"), and
/// brightness (dimming) in addition to color.
///
/// The overlay features smooth animations:
/// - 0.15s fade animation for the dimming overlay
/// - Scale animation for the ribbon appearance
///
/// Example:
/// ```swift
/// Image(nsImage: photo)
///     .overlay {
///         if !isSelected {
///             DeselectedOverlay()
///         }
///     }
/// ```
struct DeselectedOverlay: View {

    // MARK: - State

    /// Whether the overlay has appeared (used for animation)
    @State private var hasAppeared = false

    /// Animation duration for fade and scale effects (0.15s for responsiveness)
    private let animationDuration: Double = 0.15

    // MARK: - Body

    var body: some View {
        ZStack {
            // 50% opacity dimming overlay with fade animation
            Color.black
                .opacity(hasAppeared ? 0.5 : 0.0)
                .animation(.easeInOut(duration: animationDuration), value: hasAppeared)

            // Bottom "REMOVE" ribbon with scale animation
            VStack {
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "trash.fill")
                    Text("REMOVE")
                }
                .font(DesignTokens.Typography.metaMedium)
                .foregroundColor(.white)
                .padding(.horizontal, DesignTokens.Spacing.sm)
                .padding(.vertical, DesignTokens.Spacing.xs)
                .background(DesignTokens.Colors.dangerMuted)
                .scaleEffect(hasAppeared ? 1.0 : 0.5)
                .opacity(hasAppeared ? 1.0 : 0.0)
                .animation(.easeOut(duration: animationDuration), value: hasAppeared)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                .stroke(DesignTokens.Colors.dangerMuted, lineWidth: 3)
                .opacity(hasAppeared ? 1.0 : 0.0)
                .animation(.easeInOut(duration: animationDuration), value: hasAppeared)
        )
        .onAppear {
            // Trigger animation on appear
            hasAppeared = true
        }
    }
}

// MARK: - Preview

#Preview("DeselectedOverlay") {
    ZStack {
        // Sample image background
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.blue, .purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

        // Overlay
        DeselectedOverlay()
    }
    .frame(width: 300, height: 200)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("DeselectedOverlay - Various Sizes") {
    HStack(spacing: DesignTokens.Spacing.md) {
        ForEach([100, 200, 300], id: \.self) { size in
            ZStack {
                Rectangle()
                    .fill(Color.gray.opacity(0.5))
                DeselectedOverlay()
            }
            .frame(width: CGFloat(size), height: CGFloat(size) * 0.75)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
        }
    }
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("Selected vs Deselected Comparison") {
    HStack(spacing: DesignTokens.Spacing.lg) {
        // Selected (no overlay)
        VStack {
            ZStack {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.green, .blue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .frame(width: 200, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .stroke(DesignTokens.Colors.successMuted, lineWidth: 2)
            )

            Text("Selected (Keep)")
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }

        // Deselected (with overlay)
        VStack {
            ZStack {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.green, .blue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                DeselectedOverlay()
            }
            .frame(width: 200, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))

            Text("Deselected (Delete)")
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }
    }
    .padding()
    .background(DesignTokens.Colors.background)
}
