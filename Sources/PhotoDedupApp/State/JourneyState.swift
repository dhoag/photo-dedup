import Foundation
import SwiftUI
import Observation
import PhotoDedupCore

// MARK: - Journey Stage

/// Represents the user's current stage in the Photo Dedup journey.
enum JourneyStage: String, Codable, CaseIterable {
    /// First launch - establish safety and user control
    case welcome

    /// Scan in progress - provide meaningful progress
    case scanning

    /// Results summary - show what was found before any actions
    case resultsSummary

    /// Review mode - user is making decisions on duplicates
    case reviewing

    /// Post-run summary - show what was cleaned up
    case postRunSummary
}

// MARK: - Scan Type

/// Types of duplicate scans available
enum ScanType: String, Codable, CaseIterable {
    /// Exact duplicates - fast hash matching
    case easy

    /// Visually similar photos - ML-based comparison
    case similar
}

// MARK: - Duplicate Category

/// Categories for organizing duplicate groups in the UI
enum DuplicateCategory: String, Codable, CaseIterable {
    /// Exact duplicates (hash match)
    case easy

    /// Visually similar photos
    case similar

    /// Protected groups (user has marked as protected)
    case protected

    var displayName: String {
        switch self {
        case .easy: return "Easy Duplicates"
        case .similar: return "Similar Photos"
        case .protected: return "Protected"
        }
    }
}

// MARK: - Journey State Manager

/// Manages the user's journey through the Photo Dedup experience.
/// Tracks state, metrics, and transitions between stages.
@MainActor
@Observable
final class JourneyStateManager {

    // MARK: - Core State

    /// Current stage in the journey
    private(set) var currentStage: JourneyStage = .welcome

    /// Selected scan types for the current/next scan
    var scanTypes: Set<ScanType> = [.easy]

    /// Currently viewing category (easy or similar)
    var currentCategory: DuplicateCategory?

    // MARK: - Scan History

    /// Whether there are prior scan results available (persisted across sessions)
    private(set) var hasPriorScanResults: Bool = false

    // MARK: - Protection State

    /// Number of protected duplicate groups (persisted across sessions)
    private(set) var protectedGroupCount: Int = 0

    // MARK: - UI State

    /// Whether the sidebar is visible
    var sidebarVisible: Bool = true

    /// Whether the inspector panel is visible
    var inspectorVisible: Bool = false

    /// Whether to show toast when entering postRunSummary (set by Results screen Remove Duplicates)
    var showToastOnSummary: Bool = false

    // MARK: - Configuration

    /// Similarity threshold for similar photo detection (0.80 - 0.99)
    /// Uses backing storage to avoid infinite recursion with @Observable
    private var _similarityThresholdStorage: Double = 0.95
    var similarityThreshold: Double {
        get { _similarityThresholdStorage }
        set {
            _similarityThresholdStorage = max(0.80, min(0.99, newValue))
            saveState()
        }
    }

    // MARK: - Persistence Keys

    private enum UserDefaultsKeys {
        static let currentStage = "journeyState.currentStage"
        static let scanTypes = "journeyState.scanTypes"
        static let similarityThreshold = "journeyState.similarityThreshold"
        static let sidebarVisible = "journeyState.sidebarVisible"
        static let inspectorVisible = "journeyState.inspectorVisible"
        static let hasPriorScanResults = "journeyState.hasPriorScanResults"
        static let protectedGroupCount = "journeyState.protectedGroupCount"
    }

    // MARK: - Initialization

    init() {
        loadState()
    }

    // MARK: - State Transitions

    /// Transitions to a new journey stage if allowed.
    /// - Parameter stage: The target stage
    /// - Returns: Whether the transition was successful
    @discardableResult
    func transition(to stage: JourneyStage) -> Bool {
        guard canTransition(to: stage) else { return false }
        currentStage = stage
        saveState()
        return true
    }

    /// Checks if a transition to the given stage is valid.
    /// - Parameter stage: The target stage
    /// - Returns: Whether the transition is allowed
    func canTransition(to stage: JourneyStage) -> Bool {
        switch (currentStage, stage) {
        // From any stage, can return to welcome (reset)
        case (_, .welcome):
            return true

        // From welcome
        case (.welcome, .scanning):
            return true
        case (.welcome, .resultsSummary):
            return hasPriorScanResults
        case (.welcome, .reviewing):
            return hasPriorScanResults
        case (.welcome, .postRunSummary):
            return hasPriorScanResults

        // From scanning
        case (.scanning, .resultsSummary):
            return true

        // From results summary
        case (.resultsSummary, .reviewing):
            return true
        case (.resultsSummary, .scanning):
            return true // Re-scan
        case (.resultsSummary, .postRunSummary):
            return true // Skip ahead

        // From reviewing
        case (.reviewing, .postRunSummary):
            return true
        case (.reviewing, .resultsSummary):
            return true // Go back
        case (.reviewing, .scanning):
            return true // Re-scan

        // From post-run summary
        case (.postRunSummary, .scanning):
            return true
        case (.postRunSummary, .reviewing):
            return true // Continue reviewing
        case (.postRunSummary, .resultsSummary):
            return true // Go back to results

        // Same stage (no-op)
        case let (from, to) where from == to:
            return true

        default:
            return false
        }
    }

    // MARK: - Scan Session Tracking

    /// Records that a scan session occurred.
    /// - Parameter completed: Whether the scan completed successfully
    func recordScanSession(completed: Bool) {
        // Mark that prior scan results exist if completed successfully
        if completed {
            hasPriorScanResults = true
        }
        saveState()
    }

    // MARK: - Protection State Updates

    /// Updates the protected group count when a group is protected.
    func incrementProtectedGroupCount() {
        protectedGroupCount += 1
        saveState()
    }

    /// Updates the protected group count when a group is unprotected.
    func decrementProtectedGroupCount() {
        protectedGroupCount = max(0, protectedGroupCount - 1)
        saveState()
    }

    /// Sets the protected group count directly.
    /// - Parameter count: The new protected group count.
    func setProtectedGroupCount(_ count: Int) {
        protectedGroupCount = max(0, count)
        saveState()
    }

    /// Refreshes the protected group count from the database.
    func refreshProtectedGroupCount() {
        protectedGroupCount = JourneyStateManager.loadProtectedGroupCountFromDatabase()
        saveState()
    }

    /// Marks that prior scan results exist in the database.
    /// Call this when groups are loaded from the database.
    func markPriorScanResultsExist() {
        guard !hasPriorScanResults else { return }
        hasPriorScanResults = true
        saveState()
    }

    /// Checks the database synchronously for existing duplicate groups.
    /// Used during init to determine if prior scan results exist.
    private nonisolated static func checkDatabaseForGroups() -> Bool {
        do {
            let database = DatabaseManager.shared
            if !database.isOpen {
                try database.open()
            }
            let groups = try database.fetchAllDuplicateGroups()
            return !groups.isEmpty
        } catch {
            return false
        }
    }

    /// Loads the protected group count from the database.
    /// Used during init to sync with actual database state.
    private nonisolated static func loadProtectedGroupCountFromDatabase() -> Int {
        do {
            let database = DatabaseManager.shared
            if !database.isOpen {
                try database.open()
            }
            return try database.fetchProtectedGroupCount()
        } catch {
            return 0
        }
    }

    // MARK: - Persistence

    private func saveState() {
        let defaults = UserDefaults.standard

        defaults.set(currentStage.rawValue, forKey: UserDefaultsKeys.currentStage)
        defaults.set(similarityThreshold, forKey: UserDefaultsKeys.similarityThreshold)
        defaults.set(sidebarVisible, forKey: UserDefaultsKeys.sidebarVisible)
        defaults.set(inspectorVisible, forKey: UserDefaultsKeys.inspectorVisible)
        defaults.set(hasPriorScanResults, forKey: UserDefaultsKeys.hasPriorScanResults)
        defaults.set(protectedGroupCount, forKey: UserDefaultsKeys.protectedGroupCount)

        // Encode scan types
        let scanTypeRaws = scanTypes.map { $0.rawValue }
        defaults.set(scanTypeRaws, forKey: UserDefaultsKeys.scanTypes)
    }

    private func loadState() {
        let defaults = UserDefaults.standard

        // Load current stage
        if let stageRaw = defaults.string(forKey: UserDefaultsKeys.currentStage),
           let stage = JourneyStage(rawValue: stageRaw) {
            currentStage = stage
        }

        // Load similarity threshold (with default)
        // Set backing storage directly to avoid triggering saveState() during load
        let threshold = defaults.double(forKey: UserDefaultsKeys.similarityThreshold)
        _similarityThresholdStorage = max(0.80, min(0.99, threshold > 0 ? threshold : 0.95))

        // Load UI state
        sidebarVisible = defaults.object(forKey: UserDefaultsKeys.sidebarVisible) as? Bool ?? true
        inspectorVisible = defaults.object(forKey: UserDefaultsKeys.inspectorVisible) as? Bool ?? false

        // Load scan history
        hasPriorScanResults = defaults.bool(forKey: UserDefaultsKeys.hasPriorScanResults)

        // Infer hasPriorScanResults from existing state if not already set
        // This handles migration for users with existing data
        if !hasPriorScanResults {
            // If stage is beyond scanning, user has prior results
            let hasAdvancedStage = currentStage != .welcome && currentStage != .scanning
            if hasAdvancedStage {
                hasPriorScanResults = true
            } else {
                // Check database for existing groups
                hasPriorScanResults = JourneyStateManager.checkDatabaseForGroups()
            }
        }

        // Load protected group count - prefer database value over cached value
        let cachedProtectedCount = defaults.integer(forKey: UserDefaultsKeys.protectedGroupCount)
        let databaseProtectedCount = JourneyStateManager.loadProtectedGroupCountFromDatabase()
        protectedGroupCount = databaseProtectedCount > 0 ? databaseProtectedCount : cachedProtectedCount

        // Load scan types
        if let scanTypeRaws = defaults.array(forKey: UserDefaultsKeys.scanTypes) as? [String] {
            scanTypes = Set(scanTypeRaws.compactMap { ScanType(rawValue: $0) })
        }
        if scanTypes.isEmpty {
            scanTypes = [.easy]
        }

        // App launch behavior: if prior scan results exist, open to Results Summary
        // Otherwise, open to Welcome screen
        if hasPriorScanResults {
            currentStage = .resultsSummary
        } else {
            currentStage = .welcome
        }
    }

    /// Resets all journey state (for testing or user request).
    func resetState() {
        currentStage = .welcome
        hasPriorScanResults = false
        protectedGroupCount = 0
        scanTypes = [.easy]
        currentCategory = nil
        sidebarVisible = true
        inspectorVisible = false
        _similarityThresholdStorage = 0.95

        // Clear persisted state
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: UserDefaultsKeys.currentStage)
        defaults.removeObject(forKey: UserDefaultsKeys.scanTypes)
        defaults.removeObject(forKey: UserDefaultsKeys.similarityThreshold)
        defaults.removeObject(forKey: UserDefaultsKeys.sidebarVisible)
        defaults.removeObject(forKey: UserDefaultsKeys.inspectorVisible)
        defaults.removeObject(forKey: UserDefaultsKeys.hasPriorScanResults)
        defaults.removeObject(forKey: UserDefaultsKeys.protectedGroupCount)
    }
}
