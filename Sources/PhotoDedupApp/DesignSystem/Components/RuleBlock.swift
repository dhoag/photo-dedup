import SwiftUI

// MARK: - RuleBlock

/// A component for displaying rules in the Trust Dashboard.
///
/// Shows a titled block with a list of rule items, each with a
/// checkmark icon. Optionally supports edit mode for rule management.
///
/// Example:
/// ```swift
/// RuleBlock(
///     title: "Keep Photos That Are",
///     items: [
///         "Higher resolution",
///         "Larger file size",
///         "Original (not edited)"
///     ],
///     isEditable: true
/// )
/// ```
struct RuleBlock: View {

    // MARK: - Properties

    /// Title for the rule block.
    let title: String

    /// Array of rule items to display.
    let items: [String]

    /// Whether the block shows edit controls.
    let isEditable: Bool

    // MARK: - State

    @State private var isHovered: Bool = false

    // MARK: - Initialization

    init(
        title: String,
        items: [String],
        isEditable: Bool = false
    ) {
        self.title = title
        self.items = items
        self.isEditable = isEditable
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // Header
            headerView

            // Rule items
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                ForEach(items, id: \.self) { item in
                    ruleItemView(item)
                }
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .background(DesignTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(
                    isHovered && isEditable
                        ? DesignTokens.Colors.accent.opacity(0.5)
                        : Color.clear,
                    lineWidth: 1
                )
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }

    // MARK: - Header View

    @ViewBuilder
    private var headerView: some View {
        HStack {
            Text(title)
                .font(DesignTokens.Typography.section)
                .foregroundStyle(DesignTokens.Colors.textPrimary)

            Spacer()

            if isEditable && isHovered {
                Button {
                    // Edit action - would be connected to parent view
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 14))
                        .foregroundStyle(DesignTokens.Colors.accent)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
    }

    // MARK: - Rule Item View

    @ViewBuilder
    private func ruleItemView(_ item: String) -> some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
            // Checkmark icon
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(DesignTokens.Colors.successMuted)

            // Rule text
            Text(item)
                .font(DesignTokens.Typography.body)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - RuleBlockGroup

/// A group of related rule blocks displayed together.
struct RuleBlockGroup: View {

    // MARK: - Properties

    /// Title for the group.
    let groupTitle: String?

    /// Array of rule blocks to display.
    let blocks: [RuleBlockData]

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            if let title = groupTitle {
                Text(title)
                    .font(DesignTokens.Typography.title)
                    .foregroundStyle(DesignTokens.Colors.textPrimary)
            }

            ForEach(blocks) { block in
                RuleBlock(
                    title: block.title,
                    items: block.items,
                    isEditable: block.isEditable
                )
            }
        }
    }
}

// MARK: - RuleBlockData

/// Data model for a rule block.
struct RuleBlockData: Identifiable {
    let id: String
    let title: String
    let items: [String]
    let isEditable: Bool

    init(
        id: String = UUID().uuidString,
        title: String,
        items: [String],
        isEditable: Bool = false
    ) {
        self.id = id
        self.title = title
        self.items = items
        self.isEditable = isEditable
    }
}

// MARK: - Preview

#Preview("RuleBlock - Basic") {
    RuleBlock(
        title: "Keep Photos That Are",
        items: [
            "Higher resolution",
            "Larger file size",
            "Original (not edited)",
            "Have more metadata"
        ]
    )
    .frame(width: 320)
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("RuleBlock - Editable") {
    RuleBlock(
        title: "Delete Photos That Are",
        items: [
            "Screenshots of other photos",
            "Duplicates with lower quality",
            "Incomplete iCloud downloads"
        ],
        isEditable: true
    )
    .frame(width: 320)
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("RuleBlockGroup") {
    RuleBlockGroup(
        groupTitle: "Trust Dashboard",
        blocks: [
            RuleBlockData(
                title: "Keep Photos That Are",
                items: [
                    "Higher resolution",
                    "Larger file size",
                    "Original creation date"
                ],
                isEditable: true
            ),
            RuleBlockData(
                title: "Delete Photos That Are",
                items: [
                    "Screenshots",
                    "Lower quality duplicates",
                    "Cropped versions"
                ],
                isEditable: true
            )
        ]
    )
    .frame(width: 360)
    .padding()
    .background(DesignTokens.Colors.background)
}
