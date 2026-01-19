import SwiftUI

// MARK: - ProgressStepper

/// A vertical progress indicator showing scan steps with completion states.
///
/// Displays a list of steps with visual indicators for completed,
/// active, and pending states. Optionally shows progress percentages
/// for each step.
///
/// Example:
/// ```swift
/// ProgressStepper(
///     steps: ["Indexing", "Hashing", "Comparing", "Grouping"],
///     activeStepIndex: 1,
///     percentByStep: [1.0, 0.45, 0.0, 0.0]
/// )
/// ```
struct ProgressStepper: View {

    // MARK: - Properties

    /// Array of step labels.
    let steps: [String]

    /// Index of the currently active step (0-based).
    let activeStepIndex: Int

    /// Optional progress percentage for each step (0.0 to 1.0).
    let percentByStep: [Double]?

    // MARK: - Initialization

    init(
        steps: [String],
        activeStepIndex: Int,
        percentByStep: [Double]? = nil
    ) {
        self.steps = steps
        self.activeStepIndex = activeStepIndex
        self.percentByStep = percentByStep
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
        let state = stepState(for: index)
        let progress = percentByStep?[safe: index]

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
                Text(label)
                    .font(DesignTokens.Typography.bodyMedium)
                    .foregroundStyle(textColor(for: state))

                // Show progress bar and percentage if active
                if state == .active, let progress = progress {
                    // Visual progress bar
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            // Background track
                            RoundedRectangle(cornerRadius: 3)
                                .fill(DesignTokens.Colors.divider)
                                .frame(height: 6)

                            // Filled progress
                            RoundedRectangle(cornerRadius: 3)
                                .fill(DesignTokens.Colors.accent)
                                .frame(width: geometry.size.width * progress, height: 6)
                                .animation(.easeInOut(duration: 0.3), value: progress)
                        }
                    }
                    .frame(height: 6)
                    .frame(maxWidth: 200)

                    // Percentage text
                    Text("\(Int(progress * 100))% complete")
                        .font(DesignTokens.Typography.meta)
                        .foregroundStyle(DesignTokens.Colors.textTertiary)
                        .monospacedDigit()
                }
            }
            .padding(.bottom, isLast ? 0 : DesignTokens.Spacing.md)

            Spacer()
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
    private func stepState(for index: Int) -> StepState {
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
        case .pending:
            return DesignTokens.Colors.textTertiary
        }
    }
}

// MARK: - Step State

/// Visual state of a step in the stepper.
private enum StepState {
    case completed
    case active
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
        steps: ["Indexing", "Hashing", "Comparing", "Grouping"],
        activeStepIndex: 1
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("ProgressStepper - With Progress") {
    ProgressStepper(
        steps: ["Indexing Photos", "Computing Hashes", "Finding Matches", "Creating Groups"],
        activeStepIndex: 2,
        percentByStep: [1.0, 1.0, 0.65, 0.0]
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}

#Preview("ProgressStepper - All Complete") {
    ProgressStepper(
        steps: ["Indexing", "Hashing", "Comparing", "Grouping"],
        activeStepIndex: 4,
        percentByStep: [1.0, 1.0, 1.0, 1.0]
    )
    .padding(DesignTokens.Spacing.lg)
    .background(DesignTokens.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    .padding()
    .background(DesignTokens.Colors.background)
}
