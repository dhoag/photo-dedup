import SwiftUI

// MARK: - ScanProgressView

/// Scan progress screen - Shows scan status with meaningful progress.
/// Stage 1: Transparency during scanning.
///
/// User must explicitly click "Start Scan" to begin - the scan does NOT auto-start.
struct ScanProgressView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - State

    @State private var scanViewModel = ScanViewModel()
    @State private var hasStarted = false

    // MARK: - Constants

    private let steps = [
        "Preparing photos",
        "Analyzing visual similarity",
        "Grouping duplicates"
    ]

    // MARK: - Body

    var body: some View {
        if let appState {
            VStack(spacing: 0) {
                Spacer()

                // Title
                titleSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                if hasStarted {
                    // Progress stepper (only after scan starts)
                    progressStepperSection

                    Spacer()
                        .frame(height: PDTokens.Spacing.lg)

                    // Progress details
                    progressDetailsSection

                    Spacer()
                        .frame(height: PDTokens.Spacing.lg)

                    // Helper text
                    helperTextSection
                } else {
                    // Pre-scan info
                    preScanInfoSection(appState: appState)
                }

                Spacer()

                // Footer buttons
                footerSection(appState: appState)
            }
            .padding(PDTokens.Spacing.xl)
            .frame(minWidth: 1000, minHeight: 600)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
            .task {
                // Auto-start scan if flag is set (from WelcomeView's Start Scan button)
                if appState.scanState.shouldAutoStartScan && !hasStarted {
                    appState.scanState.shouldAutoStartScan = false
                    await startScan(appState: appState)
                }
            }
        } else {
            emptyStateView
        }
    }

    // MARK: - Title Section

    @ViewBuilder
    private var titleSection: some View {
        VStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: hasStarted ? "magnifyingglass" : "photo.stack")
                .font(.system(size: 48))
                .foregroundColor(PDTokens.Colors.accent)

            Text(hasStarted ? "Scanning your library" : "Ready to scan")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Pre-Scan Info Section

    @ViewBuilder
    private func preScanInfoSection(appState: AppState) -> some View {
        VStack(spacing: PDTokens.Spacing.lg) {
            // Scan type summary
            VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
                Text("Scan configuration:")
                    .font(PDTokens.Typography.bodyMedium)
                    .foregroundColor(PDTokens.Colors.textSecondary)

                if appState.journey.scanTypes.contains(.easy) {
                    HStack(spacing: PDTokens.Spacing.sm) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(PDTokens.Colors.successMuted)
                        Text("Easy duplicates (exact matches)")
                            .font(PDTokens.Typography.body)
                            .foregroundColor(PDTokens.Colors.textPrimary)
                    }
                }

                if appState.journey.scanTypes.contains(.similar) {
                    HStack(spacing: PDTokens.Spacing.sm) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(PDTokens.Colors.successMuted)
                        Text("Similar photos (visual match)")
                            .font(PDTokens.Typography.body)
                            .foregroundColor(PDTokens.Colors.textPrimary)
                    }
                }
            }
            .padding(PDTokens.Spacing.lg)
            .frame(maxWidth: 400, alignment: .leading)
            .background(PDTokens.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))

            Text("Click Start Scan when you're ready.")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textTertiary)
        }
    }

    // MARK: - Progress Stepper Section

    @ViewBuilder
    private var progressStepperSection: some View {
        VStack(spacing: PDTokens.Spacing.lg) {
            ProgressStepper(
                steps: steps,
                activeStepIndex: activeStepIndex,
                percentByStep: percentByStep
            )
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
        .frame(maxWidth: 400)
    }

    // MARK: - Progress Details Section

    @ViewBuilder
    private var progressDetailsSection: some View {
        if let progress = scanViewModel.progress {
            VStack(spacing: PDTokens.Spacing.sm) {
                // Overall progress bar
                ProgressView(value: progress.progress)
                    .progressViewStyle(.linear)
                    .tint(PDTokens.Colors.accent)
                    .frame(maxWidth: 400)

                // Progress stats
                HStack {
                    Text("\(progress.processedPhotos) of \(progress.totalPhotos) photos")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textSecondary)

                    Spacer()

                    Text("\(Int(progress.progress * 100))%")
                        .font(PDTokens.Typography.metaMedium)
                        .foregroundColor(PDTokens.Colors.accent)
                        .monospacedDigit()
                }
                .frame(maxWidth: 400)

                // Estimated time remaining
                if let eta = scanViewModel.estimatedTimeRemaining {
                    Text("Estimated time remaining: \(eta)")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textTertiary)
                }
            }
        }
    }

    // MARK: - Helper Text Section

    @ViewBuilder
    private var helperTextSection: some View {
        Text("You can cancel at any time without losing your photos.")
            .font(PDTokens.Typography.body)
            .foregroundColor(PDTokens.Colors.textTertiary)
    }

    // MARK: - Footer Section

    @ViewBuilder
    private func footerSection(appState: AppState) -> some View {
        HStack(spacing: PDTokens.Spacing.md) {
            // Back/Cancel button
            Button(hasStarted ? "Cancel" : "Back") {
                if hasStarted {
                    cancelScan(appState: appState)
                } else {
                    appState.journey.transition(to: .welcome)
                }
            }
            .pdSecondary()

            if !hasStarted {
                // Start Scan button
                Button("Start Scan") {
                    Task {
                        await startScan(appState: appState)
                    }
                }
                .pdPrimary()
            }
        }
    }

    // MARK: - Empty State

    @ViewBuilder
    private var emptyStateView: some View {
        VStack {
            ProgressView()
                .progressViewStyle(.circular)
            Text("Loading...")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PDTokens.Colors.background)
    }

    // MARK: - Computed Properties

    /// Maps scan phase to step index for the ProgressStepper.
    private var activeStepIndex: Int {
        guard let progress = scanViewModel.progress else { return 0 }

        switch progress.phase {
        case .preparing, .loading:
            return 0
        case .hashing, .embedding:
            return 1
        case .grouping:
            return 2
        case .complete:
            return 3 // All steps completed
        }
    }

    /// Provides progress percentages for each step.
    private var percentByStep: [Double]? {
        guard let progress = scanViewModel.progress else { return nil }

        switch progress.phase {
        case .preparing, .loading:
            return [progress.progress, 0.0, 0.0]
        case .hashing, .embedding:
            return [1.0, progress.progress, 0.0]
        case .grouping:
            return [1.0, 1.0, progress.progress]
        case .complete:
            return [1.0, 1.0, 1.0]
        }
    }

    // MARK: - Actions

    /// Starts the scan explicitly when user clicks Start Scan.
    private func startScan(appState: AppState) async {
        hasStarted = true

        // Configure scan mode based on journey selections
        let journey = appState.journey
        if journey.scanTypes.contains(.similar) {
            scanViewModel.mode = .full
            scanViewModel.threshold = Float(journey.similarityThreshold)
        } else {
            scanViewModel.mode = .exact
        }

        // Set up completion handler
        scanViewModel.onScanComplete = { result in
            appState.completeScan(result: result)
        }

        // Start the scan
        await scanViewModel.startScan()
    }

    /// Cancels the scan and returns to welcome.
    private func cancelScan(appState: AppState) {
        scanViewModel.cancelScan()
        appState.cancelScan()
    }
}

// MARK: - Previews

#Preview("Scan Progress") {
    ScanProgressView()
        .environment(AppState())
}
