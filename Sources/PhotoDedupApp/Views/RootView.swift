import SwiftUI
import PhotoDedupCore

// MARK: - Root View

/// The root view of the Photo Dedup application.
/// Routes to different screens based on the current journey stage.
///
/// This view serves as the main coordinator for the application's navigation,
/// responding to state changes in the JourneyStateManager to display the
/// appropriate screen for each stage of the user's journey.
struct RootView: View {
    /// The unified application state
    @State private var appState = AppState()

    var body: some View {
        Group {
            switch appState.currentStage {
            case .welcome:
                WelcomeView()

            case .scanning:
                ScanProgressView()

            case .resultsSummary:
                ResultsSummaryView()

            case .reviewing:
                DuplicateBrowserView()

            case .postRunSummary:
                PostRunSummaryView()
            }
        }
        .environment(appState)
        .focusedSceneValue(\.appState, appState)
        .preferredColorScheme(.dark)
        .toolbar {
            ToolbarItem(placement: .principal) {
                JourneyNavigator()
                    .environment(appState)
            }
        }
        .task {
            // Check for existing database data on launch to enable navigation
            await appState.checkForExistingData()
        }
    }
}

// MARK: - Preview

#Preview {
    RootView()
}
