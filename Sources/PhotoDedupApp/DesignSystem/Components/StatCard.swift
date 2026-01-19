import SwiftUI

// MARK: - StatCard

/// A card component displaying a statistic with optional CTA buttons.
///
/// Use this component to show metrics, counts, or other quantitative
/// information in a visually prominent card format.
///
/// Example:
/// ```swift
/// StatCard(
///     title: "Duplicates Found",
///     value: "1,234",
///     subtext: "Across 156 groups",
///     icon: "doc.on.doc",
///     ctaPrimary: { print("Review") },
///     ctaPrimaryLabel: "Review All"
/// )
/// ```
struct StatCard: View {

    // MARK: - Properties

    /// The title label for the stat.
    let title: String

    /// The main value to display prominently.
    let value: String

    /// Optional subtext below the value.
    let subtext: String?

    /// Optional SF Symbol icon name.
    let icon: String?

    /// Optional primary CTA action.
    let ctaPrimary: (() -> Void)?

    /// Label for the primary CTA button.
    let ctaPrimaryLabel: String?

    /// Optional secondary CTA action.
    let ctaSecondary: (() -> Void)?

    /// Label for the secondary CTA button.
    let ctaSecondaryLabel: String?

    // MARK: - Initialization

    init(
        title: String,
        value: String,
        subtext: String? = nil,
        icon: String? = nil,
        ctaPrimary: (() -> Void)? = nil,
        ctaPrimaryLabel: String? = nil,
        ctaSecondary: (() -> Void)? = nil,
        ctaSecondaryLabel: String? = nil
    ) {
        self.title = title
        self.value = value
        self.subtext = subtext
        self.icon = icon
        self.ctaPrimary = ctaPrimary
        self.ctaPrimaryLabel = ctaPrimaryLabel
        self.ctaSecondary = ctaSecondary
        self.ctaSecondaryLabel = ctaSecondaryLabel
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // Header with icon and title
            headerSection

            // Value display
            valueSection

            // CTA buttons (if any)
            if ctaPrimary != nil || ctaSecondary != nil {
                ctaSection
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .background(DesignTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
    }

    // MARK: - Header Section

    @ViewBuilder
    private var headerSection: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            if let iconName = icon {
                Image(systemName: iconName)
                    .font(.system(size: DesignTokens.Typography.sizeSection))
                    .foregroundStyle(DesignTokens.Colors.accent)
            }

            Text(title)
                .font(DesignTokens.Typography.section)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }
    }

    // MARK: - Value Section

    @ViewBuilder
    private var valueSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            Text(value)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(DesignTokens.Colors.textPrimary)
                .monospacedDigit()

            if let subtext = subtext {
                Text(subtext)
                    .font(DesignTokens.Typography.meta)
                    .foregroundStyle(DesignTokens.Colors.textTertiary)
            }
        }
    }

    // MARK: - CTA Section

    @ViewBuilder
    private var ctaSection: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            // Primary CTA
            if let action = ctaPrimary, let label = ctaPrimaryLabel {
                Button(action: action) {
                    Text(label)
                        .font(DesignTokens.Typography.bodyMedium)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            }

            // Secondary CTA
            if let action = ctaSecondary, let label = ctaSecondaryLabel {
                Button(action: action) {
                    Text(label)
                        .font(DesignTokens.Typography.bodyMedium)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.top, DesignTokens.Spacing.xs)
    }
}

// MARK: - Button Styles

/// Primary button style for StatCard CTAs.
private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .background(
                configuration.isPressed
                    ? DesignTokens.Colors.accentHover
                    : DesignTokens.Colors.accent
            )
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Secondary button style for StatCard CTAs.
private struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .background(DesignTokens.Colors.surfaceAlt)
            .foregroundStyle(DesignTokens.Colors.textPrimary)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .stroke(DesignTokens.Colors.divider, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Preview

#Preview("StatCard - Basic") {
    StatCard(
        title: "Photos Scanned",
        value: "12,456",
        subtext: "Last scan: 2 hours ago",
        icon: "photo.stack"
    )
    .frame(width: 280)
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("StatCard - With CTAs") {
    StatCard(
        title: "Duplicates Found",
        value: "1,234",
        subtext: "Across 156 groups",
        icon: "doc.on.doc",
        ctaPrimary: { print("Review") },
        ctaPrimaryLabel: "Review All",
        ctaSecondary: { print("Export") },
        ctaSecondaryLabel: "Export"
    )
    .frame(width: 320)
    .padding()
    .background(DesignTokens.Colors.background)
}
