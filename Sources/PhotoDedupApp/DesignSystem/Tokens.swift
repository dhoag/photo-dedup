import SwiftUI

// MARK: - Color Extension for Hex Support

extension Color {
    /// Initialize a Color from a hex string.
    /// Supports formats: "#RRGGBB", "RRGGBB", "#RRGGBBAA", "RRGGBBAA"
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let a, r, g, b: UInt64
        switch hex.count {
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // RGBA (32-bit)
            (r, g, b, a) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Design Tokens

/// Photo Dedup design system tokens
enum PDTokens {

    // MARK: - Colors

    enum Colors {
        /// Main background color - #0F1115
        static let background = Color(hex: "#0F1115")

        /// Surface color for cards and containers - #161A22
        static let surface = Color(hex: "#161A22")

        /// Alternative surface color - #121620
        static let surfaceAlt = Color(hex: "#121620")

        /// Divider and border color - #242B36
        static let divider = Color(hex: "#242B36")

        /// Primary text color - #E8EBF0
        static let textPrimary = Color(hex: "#E8EBF0")

        /// Secondary text color - #9AA4B2
        static let textSecondary = Color(hex: "#9AA4B2")

        /// Tertiary text color - #6B7586
        static let textTertiary = Color(hex: "#6B7586")

        /// Accent color for interactive elements - #4C8DFF
        static let accent = Color(hex: "#4C8DFF")

        /// Accent hover state - #377BFF
        static let accentHover = Color(hex: "#377BFF")

        /// Focus ring color - #79A7FF
        static let focusRing = Color(hex: "#79A7FF")

        /// Success indicator (muted) - #3FA67A
        static let successMuted = Color(hex: "#3FA67A")

        /// Warning indicator (muted) - #C9A227
        static let warningMuted = Color(hex: "#C9A227")

        /// Danger indicator (muted) - #C15858
        static let dangerMuted = Color(hex: "#C15858")
    }

    // MARK: - Typography

    enum Typography {

        // MARK: Font Sizes

        /// Title font size - 20pt
        static let sizeTitle: CGFloat = 20

        /// Section header font size - 16pt
        static let sizeSection: CGFloat = 16

        /// Body text font size - 13pt
        static let sizeBody: CGFloat = 13

        /// Meta/caption font size - 11pt
        static let sizeMeta: CGFloat = 11

        // MARK: Font Weights

        /// Regular weight
        static let weightRegular: Font.Weight = .regular

        /// Medium weight
        static let weightMedium: Font.Weight = .medium

        /// Semibold weight
        static let weightSemibold: Font.Weight = .semibold

        // MARK: Line Heights

        /// Title line height - 26pt
        static let lineHeightTitle: CGFloat = 26

        /// Section line height - 22pt
        static let lineHeightSection: CGFloat = 22

        /// Body line height - 18pt
        static let lineHeightBody: CGFloat = 18

        /// Meta line height - 14pt
        static let lineHeightMeta: CGFloat = 14

        // MARK: Font Constructors

        /// Title font: SF Pro 20pt semibold
        static var title: Font {
            .system(size: sizeTitle, weight: weightSemibold)
        }

        /// Section header font: SF Pro 16pt semibold
        static var section: Font {
            .system(size: sizeSection, weight: weightSemibold)
        }

        /// Body font: SF Pro 13pt regular
        static var body: Font {
            .system(size: sizeBody, weight: weightRegular)
        }

        /// Body font medium: SF Pro 13pt medium
        static var bodyMedium: Font {
            .system(size: sizeBody, weight: weightMedium)
        }

        /// Meta font: SF Pro 11pt regular
        static var meta: Font {
            .system(size: sizeMeta, weight: weightRegular)
        }

        /// Meta font medium: SF Pro 11pt medium
        static var metaMedium: Font {
            .system(size: sizeMeta, weight: weightMedium)
        }
    }

    // MARK: - Spacing

    enum Spacing {
        /// Base grid unit - 8pt
        static let grid: CGFloat = 8

        /// Extra small spacing - 8pt
        static let xs: CGFloat = 8

        /// Small spacing - 12pt
        static let sm: CGFloat = 12

        /// Medium spacing - 16pt
        static let md: CGFloat = 16

        /// Large spacing - 24pt
        static let lg: CGFloat = 24

        /// Extra large spacing - 32pt
        static let xl: CGFloat = 32
    }

    // MARK: - Corner Radius

    enum Radius {
        /// Small corner radius - 8pt
        static let sm: CGFloat = 8

        /// Medium corner radius - 12pt
        static let md: CGFloat = 12

        /// Large corner radius - 16pt
        static let lg: CGFloat = 16
    }
}

// MARK: - Alias for DesignTokens

/// Alias for backward compatibility and alternative naming
typealias DesignTokens = PDTokens
