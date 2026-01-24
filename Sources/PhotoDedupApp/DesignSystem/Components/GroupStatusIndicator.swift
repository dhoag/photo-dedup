import SwiftUI

// MARK: - GroupStatusIndicator

/// A small indicator component that displays the review status of a duplicate group.
///
/// Visual states:
/// - `.unreviewed`: No indicator (empty view)
/// - `.skipped`: Small grey dot (circle.fill at 6pt)
/// - `.reviewed`: Green checkmark (checkmark)
/// - Protected: Blue shield (shield.fill)
struct GroupStatusIndicator: View {

    // MARK: - Properties

    /// The review status of the group.
    let reviewStatus: ReviewStatus

    /// Whether the group is protected.
    let isProtected: Bool

    /// Size of the indicator icon.
    private let iconSize: CGFloat = 10

    // MARK: - Initialization

    /// Creates a group status indicator.
    /// - Parameters:
    ///   - reviewStatus: The review status of the group.
    ///   - isProtected: Whether the group is protected.
    init(reviewStatus: ReviewStatus, isProtected: Bool = false) {
        self.reviewStatus = reviewStatus
        self.isProtected = isProtected
    }

    // MARK: - Body

    var body: some View {
        Group {
            if isProtected {
                // Protected groups show a blue shield
                Image(systemName: "shield.fill")
                    .font(.system(size: iconSize))
                    .foregroundColor(PDTokens.Colors.accent)
                    .accessibilityLabel("Protected")
                    .accessibilityHint("All photos in this group will be kept. Press U to unprotect.")
            } else {
                switch reviewStatus {
                case .unreviewed:
                    // No indicator for unreviewed groups
                    Color.clear
                        .frame(width: iconSize, height: iconSize)
                        .accessibilityLabel("Unreviewed")
                        .accessibilityHint("This group has not been reviewed yet")

                case .skipped:
                    // Small grey dot for skipped groups
                    Image(systemName: "circle.fill")
                        .font(.system(size: 6))
                        .foregroundColor(PDTokens.Colors.textTertiary)
                        .accessibilityLabel("Skipped")
                        .accessibilityHint("This group was navigated past without changes")

                case .reviewed:
                    // Green checkmark for reviewed groups
                    Image(systemName: "checkmark")
                        .font(.system(size: iconSize, weight: .semibold))
                        .foregroundColor(PDTokens.Colors.successMuted)
                        .accessibilityLabel("Reviewed")
                        .accessibilityHint("This group has been reviewed with selections made")
                }
            }
        }
        .frame(width: iconSize, height: iconSize)
    }
}

// MARK: - Previews

#Preview("Group Status Indicator - All States") {
    VStack(alignment: .leading, spacing: PDTokens.Spacing.md) {
        HStack(spacing: PDTokens.Spacing.sm) {
            GroupStatusIndicator(reviewStatus: .unreviewed)
            Text("Unreviewed (empty)")
                .font(PDTokens.Typography.body)
        }

        HStack(spacing: PDTokens.Spacing.sm) {
            GroupStatusIndicator(reviewStatus: .skipped)
            Text("Skipped (grey dot)")
                .font(PDTokens.Typography.body)
        }

        HStack(spacing: PDTokens.Spacing.sm) {
            GroupStatusIndicator(reviewStatus: .reviewed)
            Text("Reviewed (green checkmark)")
                .font(PDTokens.Typography.body)
        }

        HStack(spacing: PDTokens.Spacing.sm) {
            GroupStatusIndicator(reviewStatus: .unreviewed, isProtected: true)
            Text("Protected (blue shield)")
                .font(PDTokens.Typography.body)
        }
    }
    .padding()
    .frame(width: 300)
}

#Preview("Group Status Indicator - In Context") {
    List {
        ForEach(0..<4) { index in
            HStack(spacing: PDTokens.Spacing.sm) {
                GroupStatusIndicator(
                    reviewStatus: index == 0 ? .unreviewed :
                        index == 1 ? .skipped :
                        index == 2 ? .reviewed : .unreviewed,
                    isProtected: index == 3
                )

                Rectangle()
                    .fill(PDTokens.Colors.surfaceAlt)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.sm / 2))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Group \(index + 1)")
                        .font(PDTokens.Typography.body)
                    Text(index == 3 ? "Protected" : index == 0 ? "Easy" : "Similar")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textSecondary)
                }

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }
    .listStyle(.sidebar)
    .frame(width: 280, height: 300)
}
