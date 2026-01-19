import SwiftUI

// MARK: - TrustDashboardView

/// Trust dashboard - Configure automation rules.
/// Stage 5 (F5_TrustDashboard): Explicit rules for Trust Mode.
///
/// Displays Trust Mode configuration with three rule blocks:
/// - Automatic actions (what gets processed)
/// - Always keep (photo preferences)
/// - Safety (undo and review options)
///
/// Includes a similarity threshold slider and action buttons.
struct TrustDashboardView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - Computed Properties

    /// Dynamic text for similar photos item based on threshold.
    private var similarPhotosText: String {
        let percentage = Int((appState?.journey.similarityThreshold ?? 0.95) * 100)
        return "Similar photos above \(percentage)% similarity"
    }

    /// Items for the Automatic actions rule block.
    private var automaticActionsItems: [String] {
        [
            "Exact duplicates",
            similarPhotosText
        ]
    }

    /// Items for the Always keep rule block.
    private var alwaysKeepItems: [String] {
        [
            "Highest resolution",
            "Oldest original",
            "Favorites & edited photos"
        ]
    }

    /// Items for the Safety rule block.
    private var safetyItems: [String] {
        [
            "Undo supported",
            "Review anytime"
        ]
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: PDTokens.Spacing.xl) {
                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Title section
                titleSection

                // Rule blocks
                ruleBlocksSection

                // Similarity threshold slider
                thresholdSliderSection

                // Action buttons
                actionButtonsSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)
            }
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 700, minHeight: 500)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PDTokens.Colors.background)
    }

    // MARK: - Title Section

    @ViewBuilder
    private var titleSection: some View {
        VStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: "gearshape.2")
                .font(.system(size: 48))
                .foregroundColor(PDTokens.Colors.accent)

            Text("Trust Mode")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)

            Text("Configure how duplicates are handled automatically")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
        .padding(.bottom, PDTokens.Spacing.md)
    }

    // MARK: - Rule Blocks Section

    @ViewBuilder
    private var ruleBlocksSection: some View {
        VStack(spacing: PDTokens.Spacing.md) {
            // Automatic actions
            RuleBlock(
                title: "Automatic actions",
                items: automaticActionsItems
            )

            // Always keep
            RuleBlock(
                title: "Always keep",
                items: alwaysKeepItems
            )

            // Safety
            RuleBlock(
                title: "Safety",
                items: safetyItems
            )
        }
        .padding(.horizontal, PDTokens.Spacing.lg)
    }

    // MARK: - Threshold Slider Section

    @ViewBuilder
    private var thresholdSliderSection: some View {
        if let appState = appState {
            @Bindable var journey = appState.journey

            VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
                HStack {
                    Text("Similarity Threshold")
                        .font(PDTokens.Typography.bodyMedium)
                        .foregroundColor(PDTokens.Colors.textPrimary)

                    Spacer()

                    Text("\(Int(journey.similarityThreshold * 100))%")
                        .font(PDTokens.Typography.bodyMedium)
                        .foregroundColor(PDTokens.Colors.accent)
                        .monospacedDigit()
                }

                Slider(
                    value: $journey.similarityThreshold,
                    in: 0.80...0.99,
                    step: 0.01
                )
                .tint(PDTokens.Colors.accent)

                HStack {
                    Text("80%")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textTertiary)

                    Spacer()

                    Text("99%")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textTertiary)
                }

                Text("Photos with similarity above this threshold will be automatically processed.")
                    .font(PDTokens.Typography.meta)
                    .foregroundColor(PDTokens.Colors.textTertiary)
                    .padding(.top, PDTokens.Spacing.xs)
            }
            .padding(PDTokens.Spacing.lg)
            .background(PDTokens.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
            .padding(.horizontal, PDTokens.Spacing.lg)
        }
    }

    // MARK: - Action Buttons Section

    @ViewBuilder
    private var actionButtonsSection: some View {
        HStack(spacing: PDTokens.Spacing.md) {
            // Review First - Secondary action
            Button {
                appState?.journey.transition(to: .reviewing)
            } label: {
                Text("Review First")
                    .frame(minWidth: 120)
            }
            .pdSecondary()

            // Run Cleanup - Primary action
            Button {
                executeCleanup()
            } label: {
                Text("Run Cleanup")
                    .frame(minWidth: 120)
            }
            .pdPrimary()
        }
        .padding(.top, PDTokens.Spacing.md)
    }

    // MARK: - Actions

    /// Executes the cleanup operation and transitions to post-run summary.
    private func executeCleanup() {
        // Execute cleanup (implementation would connect to PhotoDedupCore)
        // For now, transition to post-run summary
        appState?.journey.transition(to: .postRunSummary)
    }
}

// MARK: - Preview

#Preview("Trust Dashboard") {
    TrustDashboardView()
        .environment(AppState())
}

#Preview("Trust Dashboard - With Custom Threshold") {
    let appState = AppState()
    appState.journey.similarityThreshold = 0.90
    return TrustDashboardView()
        .environment(appState)
}
