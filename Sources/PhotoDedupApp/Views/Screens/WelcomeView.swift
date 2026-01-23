import SwiftUI

// MARK: - WelcomeView

/// Welcome screen - First launch safety and scope selection.
/// Stage 0: Establish safety and user control.
struct WelcomeView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - Body

    var body: some View {
        if let appState {
            @Bindable var journey = appState.journey

            VStack(spacing: 0) {
                Spacer()

                // Header section
                headerSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Safety bullets
                safetyBulletsSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Scan type selection and similarity slider
                VStack(spacing: PDTokens.Spacing.md) {
                    scanTypeSection(journey: journey)

                    // Similarity threshold slider (only when similar photos selected)
                    if journey.scanTypes.contains(.similar) {
                        similaritySliderSection(journey: journey)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                Spacer()

                // Continue button
                footerSection(appState: appState)
            }
            .padding(PDTokens.Spacing.xl)
            .frame(minWidth: 900, minHeight: 600)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
        } else {
            emptyStateView
        }
    }

    // MARK: - Header Section

    @ViewBuilder
    private var headerSection: some View {
        VStack(spacing: PDTokens.Spacing.md) {
            Text("Photo Dedup")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)

            Text("Clean up duplicate photos — safely")
                .font(PDTokens.Typography.section)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
    }

    // MARK: - Safety Bullets Section

    @ViewBuilder
    private var safetyBulletsSection: some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
            safetyBulletRow("You stay in control")
            safetyBulletRow("Removed duplicates are moved to 'Recently Deleted' and recoverable")
            safetyBulletRow("Prioritizes original content over duplicates")
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }

    @ViewBuilder
    private func safetyBulletRow(_ text: String) -> some View {
        HStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: PDTokens.Typography.sizeSection))
                .foregroundColor(PDTokens.Colors.successMuted)

            Text(text)
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Scan Type Section

    @ViewBuilder
    private func scanTypeSection(journey: JourneyStateManager) -> some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.md) {
            Text("What to scan for:")
                .font(PDTokens.Typography.bodyMedium)
                .foregroundColor(PDTokens.Colors.textSecondary)

            VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
                scanTypeToggle(
                    label: "Easy duplicates (exact matches)",
                    scanType: .easy,
                    journey: journey
                )

                scanTypeToggle(
                    label: "Similar photos (visual match)",
                    scanType: .similar,
                    journey: journey
                )
            }
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }

    @ViewBuilder
    private func scanTypeToggle(
        label: String,
        scanType: ScanType,
        journey: JourneyStateManager
    ) -> some View {
        Toggle(isOn: Binding(
            get: { journey.scanTypes.contains(scanType) },
            set: { isSelected in
                if isSelected {
                    journey.scanTypes.insert(scanType)
                } else {
                    // Ensure at least one type is selected
                    if journey.scanTypes.count > 1 {
                        journey.scanTypes.remove(scanType)
                    }
                }
            }
        )) {
            Text(label)
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
        .toggleStyle(.checkbox)
    }

    // MARK: - Similarity Slider Section

    @ViewBuilder
    private func similaritySliderSection(journey: JourneyStateManager) -> some View {
        @Bindable var journeyBinding = journey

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
                value: $journeyBinding.similarityThreshold,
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

            Text("Photos with similarity above this threshold will be grouped together.")
                .font(PDTokens.Typography.meta)
                .foregroundColor(PDTokens.Colors.textTertiary)
                .padding(.top, PDTokens.Spacing.xs)
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }

    // MARK: - Footer Section

    @ViewBuilder
    private func footerSection(appState: AppState) -> some View {
        HStack {
            Spacer()

            Button("Start Scan") {
                // Set auto-start flag and transition to scanning stage
                appState.scanState.shouldAutoStartScan = true
                appState.journey.transition(to: .scanning)
            }
            .pdPrimary()
        }
    }

    // MARK: - Empty State

    @ViewBuilder
    private var emptyStateView: some View {
        VStack {
            Text("Loading...")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PDTokens.Colors.background)
    }
}

// MARK: - Previews

#Preview("Welcome") {
    WelcomeView()
        .environment(AppState())
}
