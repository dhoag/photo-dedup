import SwiftUI
import PhotoDedupCore

// MARK: - Journey Navigator

/// A horizontal navigation bar showing the user's position in the Photo Dedup workflow.
/// Allows navigation between stages via clickable step buttons.
struct JourneyNavigator: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - Constants

    /// User-visible stages (excludes trustOffer which is modal)
    private let navigableStages: [JourneyStage] = [
        .welcome, .resultsSummary, .reviewing, .postRunSummary
    ]

    // MARK: - Body

    var body: some View {
        HStack(spacing: PDTokens.Spacing.xs) {
            ForEach(Array(navigableStages.enumerated()), id: \.element) { index, stage in
                JourneyStepButton(
                    stage: stage,
                    isActive: isActive(stage),
                    isEnabled: canNavigate(to: stage)
                ) {
                    navigate(to: stage)
                }

                if index < navigableStages.count - 1 {
                    StepConnector(isCompleted: isCompleted(stage))
                }
            }
        }
        .padding(.horizontal, PDTokens.Spacing.sm)
        .padding(.vertical, PDTokens.Spacing.xs)
    }

    // MARK: - State Helpers

    /// Checks if the given stage is the current active stage.
    private func isActive(_ stage: JourneyStage) -> Bool {
        guard let currentStage = appState?.currentStage else { return false }

        // Scanning shows as between home and results
        if currentStage == .scanning {
            return stage == .welcome
        }

        // Trust offer and dashboard map to reviewing
        if currentStage == .trustOffer || currentStage == .trustDashboard {
            return stage == .reviewing
        }

        return currentStage == stage
    }

    /// Checks if the given stage has been completed (is before current).
    private func isCompleted(_ stage: JourneyStage) -> Bool {
        guard let currentStage = appState?.currentStage,
              let currentIndex = stageOrder(currentStage),
              let stageIndex = stageOrder(stage) else {
            return false
        }
        return stageIndex < currentIndex
    }

    /// Returns the order index for a stage.
    private func stageOrder(_ stage: JourneyStage) -> Int? {
        switch stage {
        case .welcome: return 0
        case .scanning: return 1
        case .resultsSummary: return 2
        case .reviewing, .trustOffer, .trustDashboard: return 3
        case .postRunSummary: return 4
        }
    }

    /// Checks if navigation to the given stage is allowed.
    private func canNavigate(to stage: JourneyStage) -> Bool {
        guard let appState = appState else { return false }

        // During scanning, only allow going back home
        if appState.currentStage == .scanning {
            return stage == .welcome
        }

        // Can always go home
        if stage == .welcome {
            return true
        }

        // Need scan results (current session or prior) to access results/review/complete
        let hasResults = appState.scanState.lastResult != nil || appState.journey.hasPriorScanResults
        guard hasResults else {
            return false
        }

        return appState.journey.canTransition(to: stage)
    }

    /// Navigates to the given stage.
    private func navigate(to stage: JourneyStage) {
        appState?.navigateTo(stage)
    }
}

// MARK: - Journey Step Button

/// A single step button in the journey navigator.
struct JourneyStepButton: View {

    let stage: JourneyStage
    let isActive: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: PDTokens.Spacing.xs / 2) {
                Image(systemName: iconName)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))

                Text(displayName)
                    .font(PDTokens.Typography.meta)
                    .fontWeight(isActive ? .semibold : .regular)
            }
            .foregroundColor(foregroundColor)
            .padding(.horizontal, PDTokens.Spacing.sm)
            .padding(.vertical, PDTokens.Spacing.xs / 2)
            .background(backgroundStyle)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private var iconName: String {
        switch stage {
        case .welcome: return "house"
        case .scanning: return "magnifyingglass"
        case .resultsSummary: return "chart.bar"
        case .reviewing, .trustOffer, .trustDashboard: return "photo.stack"
        case .postRunSummary: return "checkmark.circle"
        }
    }

    private var displayName: String {
        switch stage {
        case .welcome: return "Home"
        case .scanning: return "Scan"
        case .resultsSummary: return "Results"
        case .reviewing, .trustOffer, .trustDashboard: return "Review"
        case .postRunSummary: return "Complete"
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return PDTokens.Colors.accent
        } else if isEnabled {
            return PDTokens.Colors.textSecondary
        } else {
            return PDTokens.Colors.textTertiary.opacity(0.5)
        }
    }

    @ViewBuilder
    private var backgroundStyle: some View {
        if isActive {
            PDTokens.Colors.accent.opacity(0.15)
        } else {
            Color.clear
        }
    }
}

// MARK: - Step Connector

/// A connecting line between journey steps.
struct StepConnector: View {

    let isCompleted: Bool

    var body: some View {
        Rectangle()
            .fill(isCompleted ? PDTokens.Colors.accent.opacity(0.5) : PDTokens.Colors.divider)
            .frame(width: 16, height: 1)
    }
}

// MARK: - Preview

#Preview("Journey Navigator - Welcome") {
    let appState = AppState()
    return JourneyNavigator()
        .environment(appState)
        .padding()
        .background(PDTokens.Colors.surface)
}

