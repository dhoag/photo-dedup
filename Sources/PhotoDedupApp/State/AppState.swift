import Foundation
import SwiftUI
import Observation
import PhotoDedupCore

// MARK: - Scan State

/// Observable state for scan operations.
@MainActor
@Observable
final class ScanState {

    // MARK: - Scanning State

    /// Whether a scan is currently in progress
    var isScanning: Bool = false

    /// Whether to auto-start the scan when ScanProgressView appears
    var shouldAutoStartScan: Bool = false

    /// Current scan progress
    var progress: ScanProgress?

    /// Result from the last completed scan
    var lastResult: ScanResult?

    /// Error from the last scan attempt
    var error: Error?

    // MARK: - Scan Configuration

    /// Detection mode for the scan
    var mode: DetectionMode = .full

    /// Similarity threshold for similar photo detection
    var threshold: Double = 0.95

    /// Whether to perform a fresh scan (ignore cached data)
    var freshScan: Bool = false

    // MARK: - Computed Properties

    /// Number of exact duplicate groups found
    var easyCount: Int {
        // TODO: Implement when we have separate group type tracking
        // For now, use the total count when mode is exact
        guard let result = lastResult else { return 0 }
        return result.mode == .exact ? result.duplicateGroupCount : 0
    }

    /// Number of similar photo groups found
    var similarCount: Int {
        // TODO: Implement when we have separate group type tracking
        // For now, use the total count when mode is full
        guard let result = lastResult else { return 0 }
        return result.mode == .full ? result.duplicateGroupCount : 0
    }

    /// Whether the scan completed successfully
    var isComplete: Bool {
        lastResult != nil && error == nil
    }

    /// Human-readable progress description
    var progressDescription: String {
        guard let progress = progress else { return "" }

        switch progress.phase {
        case .preparing:
            return "Preparing photos..."
        case .loading:
            return "Loading photos..."
        case .hashing:
            return "Analyzing photos (\(progress.processedPhotos)/\(progress.totalPhotos))..."
        case .embedding:
            return "Computing visual similarity..."
        case .grouping:
            return "Grouping duplicates..."
        case .complete:
            return "Scan complete"
        }
    }

    // MARK: - Methods

    /// Resets scan state for a new scan
    func reset() {
        isScanning = false
        shouldAutoStartScan = false
        progress = nil
        error = nil
        // Note: lastResult is preserved intentionally
    }

    /// Clears all scan state including results
    func clearAll() {
        isScanning = false
        shouldAutoStartScan = false
        progress = nil
        lastResult = nil
        error = nil
    }
}

// MARK: - Duplicates State

/// Observable state for duplicate group management.
@MainActor
@Observable
final class DuplicatesState {

    // MARK: - Groups

    /// All duplicate groups loaded from the database
    var groups: [GroupInfo] = []

    /// Currently selected group ID
    var selectedGroupId: Int64?

    /// Currently selected photo ID within a group
    var selectedPhotoId: String?

    // MARK: - Loading State

    /// Whether groups are being loaded
    var isLoading: Bool = false

    /// Error from the last operation
    var error: Error?

    // MARK: - Computed Properties

    /// The currently selected group
    var selectedGroup: GroupInfo? {
        guard let id = selectedGroupId else { return nil }
        return groups.first { $0.id == id }
    }

    /// Index of the currently selected group
    var selectedGroupIndex: Int? {
        guard let id = selectedGroupId else { return nil }
        return groups.firstIndex { $0.id == id }
    }

    /// Groups that are exact duplicates
    var easyGroups: [GroupInfo] {
        groups.filter { $0.group.mode == .exact }
    }

    /// Groups that are visually similar
    var similarGroups: [GroupInfo] {
        groups.filter { $0.group.mode == .full }
    }

    /// Total number of groups
    var totalGroupCount: Int {
        groups.count
    }

    /// Number of groups that have been reviewed
    var reviewedGroupCount: Int {
        groups.filter { $0.isReviewed }.count
    }

    /// Whether there are any groups to review
    var hasGroups: Bool {
        !groups.isEmpty
    }

    /// Whether there's a next group available
    var hasNextGroup: Bool {
        guard let index = selectedGroupIndex else { return false }
        return index < groups.count - 1
    }

    /// Whether there's a previous group available
    var hasPreviousGroup: Bool {
        guard let index = selectedGroupIndex else { return false }
        return index > 0
    }

    // MARK: - Navigation Methods

    /// Selects a group by ID
    func selectGroup(_ id: Int64) {
        selectedGroupId = id
        selectedPhotoId = nil
    }

    /// Moves to the next group
    func moveToNextGroup() {
        guard let currentIndex = selectedGroupIndex,
              currentIndex < groups.count - 1 else { return }
        selectedGroupId = groups[currentIndex + 1].id
        selectedPhotoId = nil
    }

    /// Moves to the previous group
    func moveToPreviousGroup() {
        guard let currentIndex = selectedGroupIndex,
              currentIndex > 0 else { return }
        selectedGroupId = groups[currentIndex - 1].id
        selectedPhotoId = nil
    }

    /// Selects the first group
    func selectFirstGroup() {
        guard let first = groups.first else { return }
        selectedGroupId = first.id
        selectedPhotoId = nil
    }

    // MARK: - State Management

    /// Clears all duplicates state
    func clear() {
        groups = []
        selectedGroupId = nil
        selectedPhotoId = nil
        isLoading = false
        error = nil
    }

    /// Updates groups (typically after loading from database)
    func setGroups(_ newGroups: [GroupInfo]) {
        groups = newGroups

        // Auto-select first group if nothing selected
        if selectedGroupId == nil, let first = groups.first {
            selectedGroupId = first.id
        }

        // Clear selection if selected group no longer exists
        if let id = selectedGroupId, !groups.contains(where: { $0.id == id }) {
            selectedGroupId = groups.first?.id
        }
    }
}

// MARK: - App State

/// Unified application state that combines journey, scan, and duplicates state.
/// Use this as the single source of truth for the entire app.
@MainActor
@Observable
final class AppState {

    // MARK: - Child State Managers

    /// Journey state machine
    let journey: JourneyStateManager

    /// Scan operation state
    let scanState: ScanState

    /// Duplicates browsing state
    let duplicatesState: DuplicatesState

    // MARK: - Session Statistics

    /// Number of photos deleted in the current session
    private(set) var sessionDeletionCount: Int = 0

    // MARK: - Initialization

    init(
        journey: JourneyStateManager? = nil,
        scanState: ScanState? = nil,
        duplicatesState: DuplicatesState? = nil
    ) {
        self.journey = journey ?? JourneyStateManager()
        self.scanState = scanState ?? ScanState()
        self.duplicatesState = duplicatesState ?? DuplicatesState()
    }

    // MARK: - Convenience Accessors

    /// Current journey stage
    var currentStage: JourneyStage {
        journey.currentStage
    }

    /// Whether Trust Mode is enabled
    var trustModeEnabled: Bool {
        journey.trustModeEnabled
    }

    /// Whether a scan is in progress
    var isScanning: Bool {
        scanState.isScanning
    }

    /// Currently selected duplicate group
    var selectedGroup: GroupInfo? {
        duplicatesState.selectedGroup
    }

    /// All duplicate groups
    var groups: [GroupInfo] {
        duplicatesState.groups
    }

    // MARK: - Coordinated Actions

    /// Starts a new scan with the current configuration.
    /// Updates journey state appropriately.
    func startScan() {
        scanState.reset()
        scanState.isScanning = true
        journey.transition(to: .scanning)
    }

    /// Called when a scan completes successfully.
    /// Updates both scan and journey state.
    func completeScan(result: ScanResult) {
        scanState.isScanning = false
        scanState.lastResult = result
        journey.recordScanSession(completed: true)
        journey.transition(to: .resultsSummary)
    }

    /// Called when a scan fails or is cancelled.
    func cancelScan(error: Error? = nil) {
        scanState.isScanning = false
        scanState.error = error
        journey.recordScanSession(completed: false)
        journey.transition(to: .welcome)
    }

    /// Enters review mode for a specific category.
    func enterReview(category: DuplicateCategory) {
        journey.currentCategory = category
        journey.transition(to: .reviewing)
    }

    /// Records a review decision and checks for Trust Mode eligibility.
    func recordReview(acceptedRecommendation: Bool) {
        journey.recordReview(acceptedRecommendation: acceptedRecommendation)
    }

    /// Enables Trust Mode after user accepts the offer.
    func acceptTrustMode() {
        journey.enableTrustMode()
        journey.transition(to: .trustDashboard)
    }

    /// Dismisses the Trust Mode offer.
    func dismissTrustOffer() {
        journey.dismissTrustOffer()
    }

    /// Completes a cleanup run and shows summary.
    func completeCleanup() {
        journey.transition(to: .postRunSummary)
    }

    /// Records that photos were deleted in the current session.
    /// - Parameter count: Number of photos deleted
    func recordDeletions(count: Int) {
        sessionDeletionCount += count
    }

    /// Resets the session deletion count (call when starting a new session).
    func resetSessionDeletions() {
        sessionDeletionCount = 0
    }

    /// Returns to the welcome screen to start fresh.
    func returnToWelcome() {
        duplicatesState.clear()
        scanState.clearAll()
        journey.transition(to: .welcome)
    }

    // MARK: - Startup

    /// Checks the database for existing scan results and updates the journey state.
    /// Call this on app launch to enable navigation for users with prior data.
    func checkForExistingData() async {
        // Skip if we already know there are prior results
        guard !journey.hasPriorScanResults else { return }

        do {
            let database = DatabaseManager.shared
            if !database.isOpen {
                try database.open()
            }

            let groups = try database.fetchAllDuplicateGroups()
            if !groups.isEmpty {
                journey.markPriorScanResultsExist()
            }
        } catch {
            // Silently ignore - user can still use the app, just without prior data navigation
        }
    }

    // MARK: - Navigation Actions

    /// Navigates to a new stage with appropriate state management.
    /// - Parameter stage: The target journey stage
    func navigateTo(_ stage: JourneyStage) {
        guard journey.canTransition(to: stage) else { return }

        switch stage {
        case .welcome:
            returnToWelcome()

        case .scanning:
            // Clear previous results but preserve settings
            duplicatesState.clear()
            scanState.reset()
            startScan()

        case .resultsSummary:
            journey.transition(to: .resultsSummary)

        case .reviewing:
            if journey.currentCategory == nil {
                journey.currentCategory = .easy
            }
            journey.transition(to: .reviewing)

        case .trustOffer:
            // trustOffer is shown as a modal, not navigable directly
            break

        case .trustDashboard:
            if journey.trustModeEnabled {
                journey.transition(to: .trustDashboard)
            }

        case .postRunSummary:
            // Skip ahead to apply all pending decisions
            journey.transition(to: .postRunSummary)
        }
    }
}

// MARK: - Environment Key

/// Environment key for passing AppState through the view hierarchy.
private struct AppStateKey: EnvironmentKey {
    static let defaultValue: AppState? = nil
}

extension EnvironmentValues {
    /// The shared app state.
    var appState: AppState? {
        get { self[AppStateKey.self] }
        set { self[AppStateKey.self] = newValue }
    }
}
