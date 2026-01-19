import SwiftUI

// MARK: - Photo Dedup Commands

/// Menu commands with keyboard shortcuts for the Photo Dedup application.
///
/// These commands provide global keyboard shortcuts for common actions:
/// - Cmd+L: Toggle sidebar visibility
/// - Cmd+I: Toggle inspector panel
/// - Cmd+F: Focus search field (handled by .searchable)
struct PhotoDedupCommands: Commands {

    // MARK: - Focused Values

    @FocusedValue(\.appState) var appState

    // MARK: - Commands Body

    var body: some Commands {
        // Navigation menu
        navigationMenuCommands

        // View menu additions
        viewMenuCommands

        // Edit menu - Find
        editMenuCommands
    }

    // MARK: - View Menu

    @CommandsBuilder
    private var viewMenuCommands: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Toggle Sidebar") {
                appState?.journey.sidebarVisible.toggle()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(appState == nil)

            Button("Toggle Inspector") {
                appState?.journey.inspectorVisible.toggle()
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(appState == nil)

            Divider()
        }
    }

    // MARK: - Edit Menu

    @CommandsBuilder
    private var editMenuCommands: some Commands {
        CommandGroup(replacing: .textEditing) {
            Button("Find...") {
                // Search is handled by .searchable in DuplicateBrowserView
                // This menu item provides discoverability for the Cmd+F shortcut
            }
            .keyboardShortcut("f", modifiers: .command)
        }
    }

    // MARK: - Navigation Menu

    /// Whether navigation to results/review/complete is enabled.
    /// True if there are current scan results OR prior scan results in the database.
    private var hasResults: Bool {
        guard let appState = appState else { return false }
        return appState.scanState.lastResult != nil || appState.journey.hasPriorScanResults
    }

    @CommandsBuilder
    private var navigationMenuCommands: some Commands {
        CommandMenu("Navigate") {
            Button("Home") {
                appState?.navigateTo(.welcome)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(appState == nil)

            Button("Rescan") {
                appState?.navigateTo(.scanning)
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(appState == nil)

            Divider()

            Button("Results") {
                appState?.navigateTo(.resultsSummary)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(appState == nil || !hasResults)

            Button("Review") {
                appState?.navigateTo(.reviewing)
            }
            .keyboardShortcut("3", modifiers: .command)
            .disabled(appState == nil || !hasResults)

            Button("Apply Changes") {
                appState?.navigateTo(.postRunSummary)
            }
            .keyboardShortcut("4", modifiers: .command)
            .disabled(appState == nil || !hasResults)
        }
    }
}

// MARK: - Focus Key

/// FocusedValueKey for passing AppState to menu commands.
///
/// This allows menu commands to access the app state when the window is focused,
/// enabling keyboard shortcuts to modify sidebar and inspector visibility.
private struct AppStateFocusKey: FocusedValueKey {
    typealias Value = AppState
}

extension FocusedValues {
    /// The app state for the focused window.
    var appState: AppState? {
        get { self[AppStateFocusKey.self] }
        set { self[AppStateFocusKey.self] = newValue }
    }
}
