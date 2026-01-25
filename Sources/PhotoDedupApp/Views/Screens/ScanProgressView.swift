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
        "Loading models",
        "Computing hashes",
        "Analyzing similarity",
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
                    // Progress stepper with inline progress (only after scan starts)
                    progressStepperSection(appState: appState)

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
    private func progressStepperSection(appState: AppState) -> some View {
        VStack(spacing: PDTokens.Spacing.lg) {
            ProgressStepper(
                steps: steps,
                activeStepIndex: activeStepIndex,
                percentByStep: percentByStep,
                stepInfo: stepProgressInfo(appState: appState)
            )
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
        .frame(maxWidth: 400)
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
        case .loadingModels:
            return 1
        case .hashing:
            return 2
        case .embedding:
            return 3
        case .grouping:
            return 4
        case .complete:
            return 5 // All steps completed
        }
    }

    /// Provides progress percentages for each step.
    private var percentByStep: [Double]? {
        guard let progress = scanViewModel.progress else { return nil }

        switch progress.phase {
        case .preparing, .loading:
            return [progress.progress, 0.0, 0.0, 0.0, 0.0]
        case .loadingModels:
            return [1.0, progress.progress, 0.0, 0.0, 0.0]
        case .hashing:
            return [1.0, 1.0, progress.progress, 0.0, 0.0]
        case .embedding:
            return [1.0, 1.0, 1.0, progress.progress, 0.0]
        case .grouping:
            return [1.0, 1.0, 1.0, 1.0, progress.progress]
        case .complete:
            return [1.0, 1.0, 1.0, 1.0, 1.0]
        }
    }

    /// Builds step progress info for the ProgressStepper with cached/new counts.
    private func stepProgressInfo(appState: AppState) -> [StepProgressInfo] {
        guard let progress = scanViewModel.progress else {
            return [.empty, .empty, .empty, .empty, .empty]
        }

        let isEmbeddingSkipped = !appState.journey.scanTypes.contains(.similar)

        // Step 0: Preparing photos
        let preparingInfo: StepProgressInfo
        if activeStepIndex == 0 {
            // Active - show loading progress
            preparingInfo = StepProgressInfo(
                processed: progress.processedPhotos,
                newCount: max(progress.totalPhotos, 1),
                cachedCount: 0,
                isSkipped: false
            )
        } else {
            // Completed
            preparingInfo = StepProgressInfo(
                processed: progress.totalPhotos,
                newCount: progress.totalPhotos,
                cachedCount: 0,
                isSkipped: false
            )
        }

        // Step 1: Loading models (photo metadata)
        let loadingModelsInfo: StepProgressInfo
        if activeStepIndex < 1 {
            loadingModelsInfo = .empty
        } else if activeStepIndex == 1 {
            // Active - show simple processed/total
            loadingModelsInfo = StepProgressInfo(
                processed: progress.processedPhotos,
                newCount: max(progress.totalPhotos, 1),
                cachedCount: 0,
                isSkipped: false
            )
        } else {
            // Completed
            loadingModelsInfo = StepProgressInfo(
                processed: progress.totalPhotos,
                newCount: progress.totalPhotos,
                cachedCount: 0,
                isSkipped: false
            )
        }

        // Step 2: Computing hashes
        let hashingInfo: StepProgressInfo
        if activeStepIndex < 2 {
            hashingInfo = .empty
        } else if activeStepIndex == 2 {
            // Active hashing step
            let newCount = scanViewModel.hashingNewCount
            let cachedCount = scanViewModel.hashingCachedCount
            // Extract hashing-specific completed count from processedPhotos
            // processedPhotos = cachedHashCount + completed
            let completed = max(0, progress.processedPhotos - cachedCount)
            let processed = min(completed, max(newCount, 1))
            hashingInfo = StepProgressInfo(
                processed: processed,
                newCount: newCount > 0 ? newCount : progress.totalPhotos,
                cachedCount: cachedCount,
                isSkipped: false
            )
        } else {
            // Completed
            hashingInfo = StepProgressInfo(
                processed: scanViewModel.hashingNewCount,
                newCount: scanViewModel.hashingNewCount,
                cachedCount: scanViewModel.hashingCachedCount,
                isSkipped: false
            )
        }

        // Step 3: Analyzing similarity (embeddings)
        let embeddingInfo: StepProgressInfo
        if isEmbeddingSkipped {
            embeddingInfo = .skipped
        } else if activeStepIndex < 3 {
            embeddingInfo = .empty
        } else if activeStepIndex == 3 {
            // Active embedding step
            let newCount = scanViewModel.embeddingNewCount
            let cachedCount = scanViewModel.embeddingCachedCount
            // Extract embedding-specific completed count from processedPhotos
            // processedPhotos = (totalPhotos - newEmbeddingCount) + completed
            let baseCount = progress.totalPhotos - newCount
            let completed = max(0, progress.processedPhotos - baseCount)
            let processed = min(completed, max(newCount, 1))
            embeddingInfo = StepProgressInfo(
                processed: processed,
                newCount: newCount > 0 ? newCount : progress.totalPhotos,
                cachedCount: cachedCount,
                isSkipped: false
            )
        } else {
            // Completed
            embeddingInfo = StepProgressInfo(
                processed: scanViewModel.embeddingNewCount,
                newCount: scanViewModel.embeddingNewCount,
                cachedCount: scanViewModel.embeddingCachedCount,
                isSkipped: false
            )
        }

        // Step 4: Grouping duplicates
        let groupingInfo: StepProgressInfo
        if activeStepIndex < 4 {
            groupingInfo = .empty
        } else if activeStepIndex == 4 {
            // Active grouping step - show progress based on phase progress
            let processed = progress.processedPhotos
            let total = max(progress.totalPhotos, 1)
            groupingInfo = StepProgressInfo(
                processed: processed,
                newCount: total,
                cachedCount: 0,
                isSkipped: false
            )
        } else {
            // Completed
            groupingInfo = StepProgressInfo(
                processed: progress.totalPhotos,
                newCount: progress.totalPhotos,
                cachedCount: 0,
                isSkipped: false
            )
        }

        return [preparingInfo, loadingModelsInfo, hashingInfo, embeddingInfo, groupingInfo]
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
