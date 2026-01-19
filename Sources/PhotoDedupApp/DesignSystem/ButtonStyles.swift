import SwiftUI

// MARK: - Primary Button Style

/// Primary button style with accent background and white text.
/// Used for main call-to-action buttons.
struct PDPrimaryButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PDTokens.Typography.bodyMedium)
            .foregroundColor(.white)
            .padding(.horizontal, PDTokens.Spacing.md)
            .padding(.vertical, PDTokens.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: PDTokens.Radius.sm)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .contentShape(RoundedRectangle(cornerRadius: PDTokens.Radius.sm))
            .onHover { hovering in
                isHovered = hovering
            }
            .animation(.easeInOut(duration: 0.15), value: isHovered)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPressed {
            return PDTokens.Colors.accentHover
        } else if isHovered {
            return PDTokens.Colors.accentHover
        } else {
            return PDTokens.Colors.accent
        }
    }
}

// MARK: - Secondary Button Style

/// Secondary button style with surface background and divider border.
/// Used for secondary actions that need visual presence.
struct PDSecondaryButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PDTokens.Typography.bodyMedium)
            .foregroundColor(PDTokens.Colors.textPrimary)
            .padding(.horizontal, PDTokens.Spacing.md)
            .padding(.vertical, PDTokens.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: PDTokens.Radius.sm)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PDTokens.Radius.sm)
                    .stroke(PDTokens.Colors.divider, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: PDTokens.Radius.sm))
            .onHover { hovering in
                isHovered = hovering
            }
            .animation(.easeInOut(duration: 0.15), value: isHovered)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPressed {
            return PDTokens.Colors.surfaceAlt
        } else if isHovered {
            return PDTokens.Colors.surfaceAlt
        } else {
            return PDTokens.Colors.surface
        }
    }
}

// MARK: - Tertiary Button Style

/// Tertiary button style with transparent background.
/// Used for low-emphasis actions and text links.
struct PDTertiaryButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PDTokens.Typography.bodyMedium)
            .foregroundColor(textColor(isPressed: configuration.isPressed))
            .padding(.horizontal, PDTokens.Spacing.sm)
            .padding(.vertical, PDTokens.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: PDTokens.Radius.sm)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .contentShape(RoundedRectangle(cornerRadius: PDTokens.Radius.sm))
            .onHover { hovering in
                isHovered = hovering
            }
            .animation(.easeInOut(duration: 0.15), value: isHovered)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }

    private func textColor(isPressed: Bool) -> Color {
        if isPressed || isHovered {
            return PDTokens.Colors.textPrimary
        } else {
            return PDTokens.Colors.textSecondary
        }
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPressed {
            return PDTokens.Colors.divider.opacity(0.5)
        } else if isHovered {
            return PDTokens.Colors.divider.opacity(0.3)
        } else {
            return Color.clear
        }
    }
}

// MARK: - Button Style Extensions

extension View {
    /// Apply primary button style with accent background.
    func pdPrimary() -> some View {
        self.buttonStyle(PDPrimaryButtonStyle())
    }

    /// Apply secondary button style with surface background and border.
    func pdSecondary() -> some View {
        self.buttonStyle(PDSecondaryButtonStyle())
    }

    /// Apply tertiary button style with transparent background.
    func pdTertiary() -> some View {
        self.buttonStyle(PDTertiaryButtonStyle())
    }
}

// MARK: - Preview

#if DEBUG
struct ButtonStyles_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: PDTokens.Spacing.lg) {
            Button("Primary Action") {
                print("Primary tapped")
            }
            .pdPrimary()

            Button("Secondary Action") {
                print("Secondary tapped")
            }
            .pdSecondary()

            Button("Tertiary Action") {
                print("Tertiary tapped")
            }
            .pdTertiary()
        }
        .padding(PDTokens.Spacing.xl)
        .background(PDTokens.Colors.background)
        .previewDisplayName("Button Styles")
    }
}
#endif
