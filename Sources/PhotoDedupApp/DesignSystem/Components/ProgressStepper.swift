import SwiftUI

// MARK: - Step Info

/// Information about a step's progress for display.
struct StepProgressInfo {
    /// Number of items processed so far.
    let processed: Int
    /// Total number of new items to process.
    let newCount: Int
    /// Number of items retrieved from cache.
    let cachedCount: Int
    /// Whether this step is skipped (e.g., embedding in exact-only mode).
    let isSkipped: Bool

    /// Total items (new + cached).
    var total: Int { newCount + cachedCount }

    /// Progress as fraction (0.0 to 1.0) based on new work.
    var progress: Double {
        guard newCount > 0 else { return cachedCount > 0 ? 1.0 : 0.0 }
        return Double(processed) / Double(newCount)
    }

    /// Creates step info with default values.
    static var empty: StepProgressInfo {
        StepProgressInfo(processed: 0, newCount: 0, cachedCount: 0, isSkipped: false)
    }

    /// Creates step info for a skipped step.
    static var skipped: StepProgressInfo {
        StepProgressInfo(processed: 0, newCount: 0, cachedCount: 0, isSkipped: true)
    }
}

// MARK: - ProgressStepper

/// A vertical progress indicator showing scan steps with completion states.
///
/// Displays a list of steps with visual indicators for completed,
/// active, pending, and skipped states. Shows inline progress bars
/// and count information for active steps.
///
/// Example:
/// ```swift
/// ProgressStepper(
///     steps: ["Preparing", "Hashing", "Analyzing", "Grouping"],
///     activeStepIndex: 1,
///     stepInfo: [
///         StepProgressInfo(processed: 1247, newCount: 1247, cachedCount: 0, isSkipped: false),
///         StepProgressInfo(processed: 247, newCount: 589, cachedCount: 658, isSkipped: false),
///         StepProgressInfo.empty,
///         StepProgressInfo.empty
///     ]
/// )
/// ```
struct ProgressStepper: View {

    // MARK: - Properties

    /// Array of step labels.
    let steps: [String]

    /// Index of the currently active step (0-based).
    let activeStepIndex: Int

    /// Optional progress percentage for each step (0.0 to 1.0).
    /// Deprecated: Use stepInfo instead for richer progress display.
    let percentByStep: [Double]?

    /// Progress information for each step.
    let stepInfo: [StepProgressInfo]?

    // MARK: - Initialization

    init(
        steps: [String],
        activeStepIndex: Int,
        percentByStep: [Double]? = nil,
        stepInfo: [StepProgressInfo]? = nil
    ) {
        self.steps = steps
        self.activeStepIndex = activeStepIndex
        self.percentByStep = percentByStep
        self.stepInfo = stepInfo
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                stepRow(
                    label: step,
                    index: index,
                    isLast: index == steps.count - 1
                )
            }
        }
    }

    // MARK: - Step Row

    @ViewBuilder
    private func stepRow(label: String, index: Int, isLast: Bool) -> some View {
        let info = stepInfo?[safe: index]
        let state = stepState(for: index, info: info)
        let progress = info?.progress ?? percentByStep?[safe: index]

        HStack(alignment: .top, spacing: DesignTokens.Spacing.md) {
            // Indicator column with connector line
            VStack(spacing: 0) {
                stepIndicator(state: state, progress: progress)

                // Connector line to next step
                if !isLast {
                    connectorLine(state: state)
                }
            }
            .frame(width: 24)

            // Step label and progress
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    Text(label)
                        .font(DesignTokens.Typography.bodyMedium)
                        .foregroundStyle(textColor(for: state))
                        .strikethrough(state == .skipped, color: DesignTokens.Colors.textTertiary)

                    if state == .skipped {
                        Text("Skipped")
                            .font(DesignTokens.Typography.meta)
                            .foregroundStyle(DesignTokens.Colors.textTertiary)
                    }
                }

                // Show details based on state
                switch state {
                case .active:
                    activeStepDetails(info: info, progress: progress)

                case .completed:
                    completedStepDetails(info: info)

                case .skipped, .pending:
                    EmptyView()
                }
            }
            .padding(.bottom, isLast ? 0 : DesignTokens.Spacing.md)

            Spacer()
        }
    }

    // MARK: - Active Step Details

    @ViewBuilder
    private func activeStepDetails(info: StepProgressInfo?, progress: Double?) -> some View {
        if let info = info {
            // Progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // Background track
                    RoundedRectangle(cornerRadius: 3)
                        .fill(DesignTokens.Colors.divider)
                        .frame(height: 6)

                    // Filled progress
                    RoundedRectangle(cornerRadius: 3)
                        .fill(DesignTokens.Colors.accent)
                        .frame(width: geometry.size.width * info.progress, height: 6)
                        .animation(.easeInOut(duration: 0.3), value: info.progress)
                }
            }
            .frame(height: 6)
            .frame(maxWidth: 200)

            // Percentage and count line
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text("\(Int(info.progress * 100))%")
                    .font(DesignTokens.Typography.metaMedium)
                    .foregroundStyle(DesignTokens.Colors.accent)
                    .monospacedDigit()

                Text(progressCountText(info: info))
                    .font(DesignTokens.Typography.meta)
                    .foregroundStyle(DesignTokens.Colors.textTertiary)
            }
        } else if let progress = progress {
            // Fallback to legacy progress display
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(DesignTokens.Colors.divider)
                        .frame(height: 6)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(DesignTokens.Colors.accent)
                        .frame(width: geometry.size.width * progress, height: 6)
                        .animation(.easeInOut(duration: 0.3), value: progress)
                }
            }
            .frame(height: 6)
            .frame(maxWidth: 200)

            Text("\(Int(progress * 100))% complete")
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textTertiary)
                .monospacedDigit()
        }
    }

    // MARK: - Completed Step Details

    @ViewBuilder
    private func completedStepDetails(info: StepProgressInfo?) -> some View {
        if let info = info, info.total > 0 {
            Text(completedCountText(info: info))
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textTertiary)
        }
    }

    // MARK: - Progress Text Helpers

    /// Formats count text for active step: "X of Y new (Z cached)" or "X of Y photos"
    private func progressCountText(info: StepProgressInfo) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal

        let processedStr = formatter.string(from: NSNumber(value: info.processed)) ?? "\(info.processed)"
        let newStr = formatter.string(from: NSNumber(value: info.newCount)) ?? "\(info.newCount)"
        let cachedStr = formatter.string(from: NSNumber(value: info.cachedCount)) ?? "\(info.cachedCount)"

        if info.cachedCount > 0 {
            return "\(processedStr) of \(newStr) new (\(cachedStr) cached)"
        } else {
            return "\(processedStr) of \(newStr) photos"
        }
    }

    /// Formats count text for completed step: "X photos" or "Y new (Z cached)"
    private func completedCountText(info: StepProgressInfo) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal

        let totalStr = formatter.string(from: NSNumber(value: info.total)) ?? "\(info.total)"
        let newStr = formatter.string(from: NSNumber(value: info.newCount)) ?? "\(info.newCount)"
        let cachedStr = formatter.string(from: NSNumber(value: info.cachedCount)) ?? "\(info.cachedCount)"

        if info.cachedCount > 0 {
            return "\(newStr) new (\(cachedStr) cached)"
        } else {
            return "\(totalStr) photos"
        }
    }

    // MARK: - Step Indicator

    @ViewBuilder
    private func stepIndicator(state: StepState, progress: Double?) -> some View {
        ZStack {
            switch state {
            case .completed:
                // Filled circle with checkmark
                Circle()
                    .fill(DesignTokens.Colors.successMuted)
                    .frame(width: 24, height: 24)

                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)

            case .active:
                // Animated ring with dot
                Circle()
                    .stroke(DesignTokens.Colors.accent, lineWidth: 2)
                    .frame(width: 24, height: 24)

                Circle()
                    .fill(DesignTokens.Colors.accent)
                    .frame(width: 10, height: 10)

            case .skipped:
                // Muted circle with dash
                Circle()
                    .stroke(DesignTokens.Colors.divider, lineWidth: 2)
                    .frame(width: 24, height: 24)

                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.Colors.textTertiary)

            case .pending:
                // Empty circle
                Circle()
                    .stroke(DesignTokens.Colors.divider, lineWidth: 2)
                    .frame(width: 24, height: 24)
            }
        }
    }

    // MARK: - Connector Line

    @ViewBuilder
    private func connectorLine(state: StepState) -> some View {
        Rectangle()
            .fill(
                state == .completed
                    ? DesignTokens.Colors.successMuted
                    : DesignTokens.Colors.divider
            )
            .frame(width: 2)
            .frame(maxHeight: .infinity)
            .frame(minHeight: DesignTokens.Spacing.lg)
    }

    // MARK: - Helpers

    /// Determines the visual state of a step.
    private func stepState(for index: Int, info: StepProgressInfo?) -> StepState {
        // Check for skipped state first
        if let info = info, info.isSkipped {
            return .skipped
        }

        if index < activeStepIndex {
            return .completed
        } else if index == activeStepIndex {
            return .active
        } else {
            return .pending
        }
    }

    /// Returns the appropriate text color for a step state.
    private func textColor(for state: StepState) -> Color {
        switch state {
        case .completed:
            return DesignTokens.Colors.textSecondary
        case .active:
            return DesignTokens.Colors.textPrimary
        case .skipped, .pending:
            return DesignTokens.Colors.textTertiary
        }
    }
}

// MARK: - Step State

/// Visual state of a step in the stepper.
private enum StepState {
    case completed
    case active
    case skipped
    case pending
}

// MARK: - Array Extension

private extension Array {
    /// Safe subscript that returns nil for out-of-bounds indices.
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Preview

#Preview("ProgressStepper - Basic") {
    ProgressStepper(
        steps: ["Preparing photos", "Computing hashes", "Analyzing similarity", "Grouping duplicates"],
        activeStepIndex: 1
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("ProgressStepper - With Cached Counts") {
    ProgressStepper(
        steps: ["Preparing photos", "Computing hashes", "Analyzing similarity", "Grouping duplicates"],
        activeStepIndex: 1,
        stepInfo: [
            StepProgressInfo(processed: 1247, newCount: 1247, cachedCount: 0, isSkipped: false),
            StepProgressInfo(processed: 247, newCount: 589, cachedCount: 658, isSkipped: false),
            StepProgressInfo.empty,
            StepProgressInfo.empty
        ]
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("ProgressStepper - With Skipped Step") {
    ProgressStepper(
        steps: ["Preparing photos", "Computing hashes", "Analyzing similarity", "Grouping duplicates"],
        activeStepIndex: 3,
        stepInfo: [
            StepProgressInfo(processed: 1247, newCount: 1247, cachedCount: 0, isSkipped: false),
            StepProgressInfo(processed: 589, newCount: 589, cachedCount: 658, isSkipped: false),
            StepProgressInfo.skipped,
            StepProgressInfo(processed: 50, newCount: 120, cachedCount: 0, isSkipped: false)
        ]
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("ProgressStepper - All Complete") {
    ProgressStepper(
        steps: ["Preparing photos", "Computing hashes", "Analyzing similarity", "Grouping duplicates"],
        activeStepIndex: 4,
        stepInfo: [
            StepProgressInfo(processed: 1247, newCount: 1247, cachedCount: 0, isSkipped: false),
            StepProgressInfo(processed: 589, newCount: 589, cachedCount: 658, isSkipped: false),
            StepProgressInfo(processed: 200, newCount: 200, cachedCount: 400, isSkipped: false),
            StepProgressInfo(processed: 15, newCount: 15, cachedCount: 0, isSkipped: false)
        ]
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}
