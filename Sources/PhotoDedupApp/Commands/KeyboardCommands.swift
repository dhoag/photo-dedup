import SwiftUI

// MARK: - Photo Dedup Commands

/// Menu commands with keyboard shortcuts for the Photo Dedup application.
///
/// ## Global Menu Shortcuts
/// These commands provide global keyboard shortcuts for common actions:
/// - `Cmd+L`: Toggle sidebar visibility
/// - `Cmd+I`: Toggle inspector panel
/// - `Cmd+F`: Focus search field (handled by .searchable)
/// - `Cmd+Shift+C`: Clean Batch (delete pending photos)
/// - `Cmd+1-4`: Navigation between app screens
/// - `Cmd+Shift+R`: Rescan
///
/// ## Review Mode Shortcuts (handled in DuplicateBrowserView)
/// Selection:
/// - `1-4`: Toggle selection on photo at index (no delay)
/// - `A`: Keep All / Protect group
/// - `U`: Unprotect group (only in protected view)
///
/// Navigation:
/// - `Enter`: Next group (navigation = confirmation)
/// - `→` or `↓`: Next group
/// - `←` or `↑`: Previous group
///
/// View Controls:
/// - `Space`: Quick Look preview
/// - `=`: Zoom in
/// - `-`: Zoom out
/// - `0`: Reset zoom/pan
///
/// Note: The `S` (Skip) shortcut was removed - navigation now acts as skip.
/// The `Return` (Keep photo 1) shortcut was replaced by the toggle model.
struct PhotoDedupCommands: Commands {

    // MARK: - Focused Values

    @FocusedValue(\.appState) var appState
    @FocusedValue(\.cleanBatchAction) var cleanBatchAction
    @FocusedValue(\.hasPendingDeletions) var hasPendingDeletions

    // MARK: - Commands Body

    var body: some Commands {
        // Navigation menu
        navigationMenuCommands

        // View menu additions
        viewMenuCommands

        // Edit menu - Find
        editMenuCommands

        // Photo menu for batch operations
        photoMenuCommands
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

    // MARK: - Photo Menu

    @CommandsBuilder
    private var photoMenuCommands: some Commands {
        CommandMenu("Photo") {
            Button("Clean Batch") {
                cleanBatchAction?()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(cleanBatchAction == nil || !(hasPendingDeletions ?? false))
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

    /// Action to trigger clean batch operation.
    var cleanBatchAction: (() -> Void)? {
        get { self[CleanBatchActionKey.self] }
        set { self[CleanBatchActionKey.self] = newValue }
    }

    /// Whether there are pending deletions for clean batch.
    var hasPendingDeletions: Bool? {
        get { self[HasPendingDeletionsKey.self] }
        set { self[HasPendingDeletionsKey.self] = newValue }
    }
}

// MARK: - Clean Batch Focus Keys

/// FocusedValueKey for the clean batch action.
private struct CleanBatchActionKey: FocusedValueKey {
    typealias Value = () -> Void
}

/// FocusedValueKey for pending deletions status.
private struct HasPendingDeletionsKey: FocusedValueKey {
    typealias Value = Bool
}
