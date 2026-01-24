import SwiftUI

// MARK: - CleanBatchWidget

/// Sidebar widget displaying pending batch deletion statistics and action button.
///
/// Shows the count of photos pending deletion, estimated storage savings,
/// and a button to execute the batch clean operation.
///
/// Example:
/// ```swift
/// CleanBatchWidget(
///     pendingCount: 34,
///     pendingSize: 1_200_000_000, // 1.2 GB
///     hasWritePermission: true,
///     onCleanBatch: { print("Clean batch triggered") }
/// )
/// ```
struct CleanBatchWidget: View {

    // MARK: - Properties

    /// Number of photos pending deletion.
    let pendingCount: Int

    /// Total size in bytes of photos pending deletion.
    let pendingSize: Int64

    /// Whether the app has write permission to Photos.app.
    let hasWritePermission: Bool

    /// Action to execute when Clean Batch button is tapped.
    let onCleanBatch: () -> Void

    // MARK: - Computed Properties

    /// Formatted string for the pending size (e.g., "1.2 GB").
    private var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: pendingSize, countStyle: .file)
    }

    /// Whether the Clean Batch button should be enabled.
    private var isButtonEnabled: Bool {
        pendingCount > 0 && hasWritePermission
    }

    /// Tooltip text for the button when disabled.
    private var buttonTooltip: String {
        if !hasWritePermission {
            return "Photos.app write permission required"
        } else if pendingCount == 0 {
            return "No photos pending deletion"
        }
        return ""
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
            // Title
            Text("Clean Batch")
                .font(PDTokens.Typography.section)
                .foregroundStyle(PDTokens.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)

            // Statistics
            HStack(spacing: PDTokens.Spacing.xs) {
                Text("\(pendingCount) photos")
                    .font(PDTokens.Typography.body)
                    .foregroundStyle(PDTokens.Colors.textSecondary)

                Text("·")
                    .font(PDTokens.Typography.body)
                    .foregroundStyle(PDTokens.Colors.textTertiary)
                    .accessibilityHidden(true)

                Text(formattedSize)
                    .font(PDTokens.Typography.body)
                    .foregroundStyle(PDTokens.Colors.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Pending deletion: \(pendingCount) photos, \(formattedSize)")

            // Clean Batch button
            Button(action: onCleanBatch) {
                HStack(spacing: PDTokens.Spacing.xs) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                    Text("Clean Batch")
                        .font(PDTokens.Typography.bodyMedium)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, PDTokens.Spacing.xs)
            }
            .pdPrimary()
            .disabled(!isButtonEnabled)
            .help(isButtonEnabled ? "Delete all pending photos (Cmd+Shift+C)" : buttonTooltip)
            .accessibilityLabel("Clean Batch")
            .accessibilityValue("\(pendingCount) photos pending deletion, \(formattedSize) to free")
            .accessibilityHint(isButtonEnabled ? "Activate to delete pending photos. Keyboard shortcut: Command Shift C" : buttonTooltip)
        }
        .padding(PDTokens.Spacing.md)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }
}

// MARK: - Previews

#Preview("CleanBatchWidget - With Photos") {
    VStack(spacing: PDTokens.Spacing.lg) {
        CleanBatchWidget(
            pendingCount: 34,
            pendingSize: 1_200_000_000,
            hasWritePermission: true,
            onCleanBatch: { print("Clean batch") }
        )
        .frame(width: 240)

        CleanBatchWidget(
            pendingCount: 156,
            pendingSize: 5_500_000_000,
            hasWritePermission: true,
            onCleanBatch: { print("Clean batch") }
        )
        .frame(width: 240)
    }
    .padding()
    .background(PDTokens.Colors.surfaceAlt)
}

#Preview("CleanBatchWidget - Disabled States") {
    VStack(spacing: PDTokens.Spacing.lg) {
        // No pending photos
        CleanBatchWidget(
            pendingCount: 0,
            pendingSize: 0,
            hasWritePermission: true,
            onCleanBatch: { print("Clean batch") }
        )
        .frame(width: 240)

        // No permission
        CleanBatchWidget(
            pendingCount: 34,
            pendingSize: 1_200_000_000,
            hasWritePermission: false,
            onCleanBatch: { print("Clean batch") }
        )
        .frame(width: 240)
    }
    .padding()
    .background(PDTokens.Colors.surfaceAlt)
}
