import Foundation
import SwiftUI
import Observation
import PhotoDedupCore

// MARK: - Journey Stage

/// Represents the user's current stage in the Photo Dedup journey.
/// Trust Mode is earned through engagement, not a simple toggle.
enum JourneyStage: String, Codable, CaseIterable {
    /// First launch - establish safety and user control
    case welcome

    /// Scan in progress - provide meaningful progress
    case scanning

    /// Results summary - show what was found before any actions
    case resultsSummary

    /// Review mode - user is making decisions on duplicates
    case reviewing

    /// Trust offer - app offers Trust Mode based on observed comfort
    case trustOffer

    /// Trust dashboard - configure automation rules
    case trustDashboard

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

    var displayName: String {
        switch self {
        case .easy: return "Easy Duplicates"
        case .similar: return "Similar Photos"
        }
    }
}

// MARK: - Trust Mode Metrics

/// Tracks user behavior to determine Trust Mode eligibility.
/// Persisted across sessions.
struct TrustModeMetrics: Codable, Equatable {
    /// Number of duplicate groups the user has reviewed
    var reviewedGroups: Int = 0

    /// Total decisions made (confirm, swap, skip)
    var totalDecisions: Int = 0

    /// Number of times user accepted the app's recommendation
    var acceptedRecommendations: Int = 0

    /// Sessions where user ran a scan (within last 7 days)
    var sessionsWithScan: [SessionRecord] = []

    /// Times user dismissed the Trust Mode offer
    var offerDismissals: [DismissalRecord] = []

    // MARK: - Nested Types for Custom Codable

    struct SessionRecord: Codable, Equatable {
        let date: Date
        let completed: Bool

        init(date: Date, completed: Bool) {
            self.date = date
            self.completed = completed
        }
    }

    struct DismissalRecord: Codable, Equatable {
        let date: Date

        init(date: Date) {
            self.date = date
        }
    }

    // MARK: - Computed Properties

    /// Rate at which user accepts the app's recommendations
    var acceptedRecommendationRate: Double {
        guard totalDecisions > 0 else { return 0 }
        return Double(acceptedRecommendations) / Double(totalDecisions)
    }

    /// Number of sessions with scans in the last 7 days
    var sessionsWithScanIn7Days: Int {
        let sevenDaysAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return sessionsWithScan.filter { $0.date >= sevenDaysAgo }.count
    }

    /// Number of offer dismissals in the last 30 days
    var dismissalsIn30Days: Int {
        let thirtyDaysAgo = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        return offerDismissals.filter { $0.date >= thirtyDaysAgo }.count
    }

    // MARK: - Initialization

    init() {}

    init(
        reviewedGroups: Int = 0,
        totalDecisions: Int = 0,
        acceptedRecommendations: Int = 0,
        sessionsWithScan: [SessionRecord] = [],
        offerDismissals: [DismissalRecord] = []
    ) {
        self.reviewedGroups = reviewedGroups
        self.totalDecisions = totalDecisions
        self.acceptedRecommendations = acceptedRecommendations
        self.sessionsWithScan = sessionsWithScan
        self.offerDismissals = offerDismissals
    }
}

// MARK: - Trust Mode Offer Configuration

/// Static thresholds for Trust Mode offer eligibility.
/// Based on events_and_triggers.json specification.
enum TrustModeOfferConfig {
    /// Minimum reviewed groups before offering Trust Mode
    static let reviewedGroupsThreshold: Int = 10

    /// Minimum acceptance rate for recommendations
    static let acceptedRateThreshold: Double = 0.80

    /// Minimum sessions with scans in the window period
    static let sessionsWithScanThreshold: Int = 2

    /// Window for counting sessions (7 days)
    static let sessionsWindow: TimeInterval = 7 * 24 * 60 * 60

    /// Maximum dismissals before suppressing the offer
    static let maxDismissals: Int = 2

    /// Window for counting dismissals (30 days)
    static let dismissalWindow: TimeInterval = 30 * 24 * 60 * 60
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

    /// Behavioral metrics for Trust Mode eligibility
    private(set) var metrics: TrustModeMetrics = TrustModeMetrics()

    /// Whether Trust Mode is enabled
    private(set) var trustModeEnabled: Bool = false

    /// Selected scan types for the current/next scan
    var scanTypes: Set<ScanType> = [.easy]

    /// Currently viewing category (easy or similar)
    var currentCategory: DuplicateCategory?

    // MARK: - Scan History

    /// Whether there are prior scan results available (persisted across sessions)
    private(set) var hasPriorScanResults: Bool = false

    // MARK: - UI State

    /// Whether to show the Trust Mode offer sheet
    var showTrustOfferSheet: Bool = false

    /// Whether the sidebar is visible
    var sidebarVisible: Bool = true

    /// Whether the inspector panel is visible
    var inspectorVisible: Bool = false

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
        static let metrics = "journeyState.metrics"
        static let trustModeEnabled = "journeyState.trustModeEnabled"
        static let scanTypes = "journeyState.scanTypes"
        static let similarityThreshold = "journeyState.similarityThreshold"
        static let sidebarVisible = "journeyState.sidebarVisible"
        static let inspectorVisible = "journeyState.inspectorVisible"
        static let hasPriorScanResults = "journeyState.hasPriorScanResults"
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
        case (.reviewing, .trustOffer):
            return shouldOfferTrustMode()
        case (.reviewing, .trustDashboard):
            return trustModeEnabled
        case (.reviewing, .postRunSummary):
            return true
        case (.reviewing, .resultsSummary):
            return true // Go back
        case (.reviewing, .scanning):
            return true // Re-scan

        // From trust offer
        case (.trustOffer, .trustDashboard):
            return true // User accepted
        case (.trustOffer, .reviewing):
            return true // User dismissed
        case (.trustOffer, .scanning):
            return true // Re-scan

        // From trust dashboard
        case (.trustDashboard, .reviewing):
            return true
        case (.trustDashboard, .postRunSummary):
            return true
        case (.trustDashboard, .scanning):
            return true // Re-scan
        case (.trustDashboard, .resultsSummary):
            return true // Go back to results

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

    // MARK: - Trust Mode Logic

    /// Determines if Trust Mode should be offered based on metrics.
    /// Offer when any of the following are true (and not suppressed):
    /// - User has reviewed >= 10 groups
    /// - User has >= 80% acceptance rate
    /// - User has run scans in >= 2 sessions within 7 days
    func shouldOfferTrustMode() -> Bool {
        // Don't offer if already enabled
        guard !trustModeEnabled else { return false }

        // Suppress if dismissed too many times
        if metrics.dismissalsIn30Days >= TrustModeOfferConfig.maxDismissals {
            return false
        }

        // Check offer criteria (any true triggers offer)
        let reviewedEnough = metrics.reviewedGroups >= TrustModeOfferConfig.reviewedGroupsThreshold
        let highAcceptance = metrics.acceptedRecommendationRate >= TrustModeOfferConfig.acceptedRateThreshold
        let multipleSessionsWithScan = metrics.sessionsWithScanIn7Days >= TrustModeOfferConfig.sessionsWithScanThreshold

        return reviewedEnough || highAcceptance || multipleSessionsWithScan
    }

    /// Records a review decision for metrics tracking.
    /// - Parameter acceptedRecommendation: Whether the user accepted the app's recommendation
    func recordReview(acceptedRecommendation: Bool) {
        metrics.reviewedGroups += 1
        metrics.totalDecisions += 1
        if acceptedRecommendation {
            metrics.acceptedRecommendations += 1
        }
        saveState()

        // Check if we should now show Trust Mode offer
        if shouldOfferTrustMode() && currentStage == .reviewing {
            showTrustOfferSheet = true
        }
    }

    /// Records that a scan session occurred.
    /// - Parameter completed: Whether the scan completed successfully
    func recordScanSession(completed: Bool) {
        let session = TrustModeMetrics.SessionRecord(date: Date(), completed: completed)
        metrics.sessionsWithScan.append(session)

        // Prune old sessions (older than 30 days)
        let thirtyDaysAgo = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        metrics.sessionsWithScan = metrics.sessionsWithScan.filter { $0.date >= thirtyDaysAgo }

        // Mark that prior scan results exist if completed successfully
        if completed {
            hasPriorScanResults = true
        }

        saveState()
    }

    /// Records that the user dismissed the Trust Mode offer.
    func dismissTrustOffer() {
        let dismissal = TrustModeMetrics.DismissalRecord(date: Date())
        metrics.offerDismissals.append(dismissal)

        // Prune old dismissals (older than 60 days)
        let sixtyDaysAgo = Calendar.current.date(byAdding: .day, value: -60, to: Date()) ?? Date()
        metrics.offerDismissals = metrics.offerDismissals.filter { $0.date >= sixtyDaysAgo }

        showTrustOfferSheet = false
        saveState()
    }

    /// Enables Trust Mode.
    func enableTrustMode() {
        trustModeEnabled = true
        showTrustOfferSheet = false
        saveState()
    }

    /// Disables Trust Mode.
    func disableTrustMode() {
        trustModeEnabled = false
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

    // MARK: - Persistence

    private func saveState() {
        let defaults = UserDefaults.standard

        defaults.set(currentStage.rawValue, forKey: UserDefaultsKeys.currentStage)
        defaults.set(trustModeEnabled, forKey: UserDefaultsKeys.trustModeEnabled)
        defaults.set(similarityThreshold, forKey: UserDefaultsKeys.similarityThreshold)
        defaults.set(sidebarVisible, forKey: UserDefaultsKeys.sidebarVisible)
        defaults.set(inspectorVisible, forKey: UserDefaultsKeys.inspectorVisible)
        defaults.set(hasPriorScanResults, forKey: UserDefaultsKeys.hasPriorScanResults)

        // Encode scan types
        let scanTypeRaws = scanTypes.map { $0.rawValue }
        defaults.set(scanTypeRaws, forKey: UserDefaultsKeys.scanTypes)

        // Encode metrics
        if let metricsData = try? JSONEncoder().encode(metrics) {
            defaults.set(metricsData, forKey: UserDefaultsKeys.metrics)
        }
    }

    private func loadState() {
        let defaults = UserDefaults.standard

        // Load current stage
        if let stageRaw = defaults.string(forKey: UserDefaultsKeys.currentStage),
           let stage = JourneyStage(rawValue: stageRaw) {
            currentStage = stage
        }

        // Load trust mode
        trustModeEnabled = defaults.bool(forKey: UserDefaultsKeys.trustModeEnabled)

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

        // Load scan types
        if let scanTypeRaws = defaults.array(forKey: UserDefaultsKeys.scanTypes) as? [String] {
            scanTypes = Set(scanTypeRaws.compactMap { ScanType(rawValue: $0) })
        }
        if scanTypes.isEmpty {
            scanTypes = [.easy]
        }

        // Load metrics
        if let metricsData = defaults.data(forKey: UserDefaultsKeys.metrics),
           let loadedMetrics = try? JSONDecoder().decode(TrustModeMetrics.self, from: metricsData) {
            metrics = loadedMetrics
        }
    }

    /// Resets all journey state (for testing or user request).
    func resetState() {
        currentStage = .welcome
        metrics = TrustModeMetrics()
        trustModeEnabled = false
        hasPriorScanResults = false
        scanTypes = [.easy]
        currentCategory = nil
        showTrustOfferSheet = false
        sidebarVisible = true
        inspectorVisible = false
        _similarityThresholdStorage = 0.95

        // Clear persisted state
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: UserDefaultsKeys.currentStage)
        defaults.removeObject(forKey: UserDefaultsKeys.metrics)
        defaults.removeObject(forKey: UserDefaultsKeys.trustModeEnabled)
        defaults.removeObject(forKey: UserDefaultsKeys.scanTypes)
        defaults.removeObject(forKey: UserDefaultsKeys.similarityThreshold)
        defaults.removeObject(forKey: UserDefaultsKeys.sidebarVisible)
        defaults.removeObject(forKey: UserDefaultsKeys.inspectorVisible)
        defaults.removeObject(forKey: UserDefaultsKeys.hasPriorScanResults)
    }
}
