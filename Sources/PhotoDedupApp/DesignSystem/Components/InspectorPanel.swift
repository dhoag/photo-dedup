import SwiftUI
import PhotoDedupCore

// MARK: - InspectorSection

/// A section within the InspectorPanel.
struct InspectorSection: Identifiable {
    /// Unique identifier for the section.
    let id: String

    /// Title displayed in the section header.
    let title: String

    /// Content view for the section.
    let content: AnyView

    /// Initialize an inspector section.
    ///
    /// - Parameters:
    ///   - id: Unique identifier.
    ///   - title: Section header title.
    ///   - content: View builder for section content.
    init<Content: View>(
        id: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) {
        self.id = id
        self.title = title
        self.content = AnyView(content())
    }
}

// MARK: - InspectorPanel

/// A side panel component for displaying contextual information.
///
/// Used for "Why this recommendation?" explanations and other
/// detailed information that supplements the main content.
///
/// Example:
/// ```swift
/// InspectorPanel(
///     sections: [
///         InspectorSection(id: "quality", title: "Quality Analysis") {
///             Text("Higher resolution detected")
///         },
///         InspectorSection(id: "metadata", title: "Metadata") {
///             Text("Original creation date")
///         }
///     ],
///     isOpen: $showInspector
/// )
/// ```
struct InspectorPanel: View {

    // MARK: - Properties

    /// Array of sections to display.
    let sections: [InspectorSection]

    /// Binding to control panel visibility.
    @Binding var isOpen: Bool

    /// Panel width.
    private let panelWidth: CGFloat = 320

    // MARK: - Body

    var body: some View {
        if isOpen {
            VStack(spacing: 0) {
                // Header with close button
                headerView

                Divider()
                    .background(DesignTokens.Colors.divider)

                // Scrollable sections
                ScrollView {
                    VStack(spacing: DesignTokens.Spacing.md) {
                        ForEach(sections) { section in
                            sectionView(section)
                        }
                    }
                    .padding(DesignTokens.Spacing.md)
                }
            }
            .frame(width: panelWidth)
            .background(DesignTokens.Colors.surface)
            .clipShape(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
            )
            .shadow(color: .black.opacity(0.45), radius: 32, y: 12)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    // MARK: - Header View

    @ViewBuilder
    private var headerView: some View {
        HStack {
            Text("Why This Recommendation?")
                .font(DesignTokens.Typography.section)
                .foregroundStyle(DesignTokens.Colors.textPrimary)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isOpen = false
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(DesignTokens.Colors.textTertiary)
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
        }
        .padding(DesignTokens.Spacing.md)
    }

    // MARK: - Section View

    @ViewBuilder
    private func sectionView(_ section: InspectorSection) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            // Section header
            Text(section.title)
                .font(DesignTokens.Typography.bodyMedium)
                .foregroundStyle(DesignTokens.Colors.textSecondary)

            // Section content
            section.content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DesignTokens.Spacing.md)
        .background(DesignTokens.Colors.surfaceAlt)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
    }
}

// MARK: - Inspector Content Helpers

/// Common content types for inspector sections.
extension InspectorSection {

    /// Create a section with bullet point items.
    static func bullets(
        id: String,
        title: String,
        items: [String]
    ) -> InspectorSection {
        InspectorSection(id: id, title: title) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: DesignTokens.Spacing.xs) {
                        Circle()
                            .fill(DesignTokens.Colors.accent)
                            .frame(width: 6, height: 6)
                            .padding(.top, 6)

                        Text(item)
                            .font(DesignTokens.Typography.body)
                            .foregroundStyle(DesignTokens.Colors.textPrimary)
                    }
                }
            }
        }
    }

    /// Create a section with key-value pairs.
    static func keyValues(
        id: String,
        title: String,
        pairs: [(key: String, value: String)]
    ) -> InspectorSection {
        InspectorSection(id: id, title: title) {
            VStack(spacing: DesignTokens.Spacing.xs) {
                ForEach(pairs, id: \.key) { pair in
                    HStack {
                        Text(pair.key)
                            .font(DesignTokens.Typography.body)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)

                        Spacer()

                        Text(pair.value)
                            .font(DesignTokens.Typography.bodyMedium)
                            .foregroundStyle(DesignTokens.Colors.textPrimary)
                    }
                }
            }
        }
    }

    /// Create a section with a photo comparison table.
    static func photoComparison(
        id: String,
        title: String,
        comparison: PhotoComparisonResult,
        matchMode: DetectionMode
    ) -> InspectorSection {
        InspectorSection(id: id, title: title) {
            PhotoComparisonTableView(
                comparison: comparison,
                matchMode: matchMode
            )
        }
    }
}

// MARK: - Preview

#Preview("InspectorPanel") {
    struct PreviewWrapper: View {
        @State private var isOpen = true

        var body: some View {
            HStack {
                Spacer()

                InspectorPanel(
                    sections: [
                        .bullets(
                            id: "quality",
                            title: "Quality Factors",
                            items: [
                                "Higher resolution (4032x3024 vs 3024x3024)",
                                "Larger file size indicates more detail",
                                "Original photo (not a crop)"
                            ]
                        ),
                        .keyValues(
                            id: "comparison",
                            title: "Comparison",
                            pairs: [
                                ("Resolution", "4032x3024"),
                                ("File Size", "4.5 MB"),
                                ("Date", "Jan 15, 2024")
                            ]
                        ),
                        InspectorSection(id: "custom", title: "Additional Notes") {
                            Text("This photo appears to be the original, while the other is a screenshot or edited version.")
                                .font(DesignTokens.Typography.body)
                                .foregroundStyle(DesignTokens.Colors.textPrimary)
                        }
                    ],
                    isOpen: $isOpen
                )
            }
            .frame(width: 600, height: 500)
            .padding()
            .background(DesignTokens.Colors.background)
        }
    }

    return PreviewWrapper()
}

#Preview("InspectorPanel - Closed") {
    struct PreviewWrapper: View {
        @State private var isOpen = false

        var body: some View {
            HStack {
                Text("Inspector is closed")
                    .foregroundStyle(DesignTokens.Colors.textSecondary)

                Spacer()

                Button("Open Inspector") {
                    withAnimation {
                        isOpen = true
                    }
                }

                InspectorPanel(
                    sections: [
                        .bullets(
                            id: "test",
                            title: "Test Section",
                            items: ["Item 1", "Item 2"]
                        )
                    ],
                    isOpen: $isOpen
                )
            }
            .frame(width: 600, height: 400)
            .padding()
            .background(DesignTokens.Colors.background)
        }
    }

    return PreviewWrapper()
}
