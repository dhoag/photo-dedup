import Foundation
import PhotoDedupCore

// MARK: - ScanViewModel

/// View model for managing duplicate scanning operations.
///
/// This class provides the state and actions needed for the scan UI:
/// - Scan mode selection (exact vs. full)
/// - Similarity threshold configuration
/// - Scan progress tracking
/// - Scan execution and cancellation
@MainActor
@Observable
final class ScanViewModel {

    // MARK: - Configuration State

    /// The detection mode to use for scanning.
    var mode: DetectionMode = .exact

    /// The similarity threshold for visual duplicate detection (0.80 - 0.99).
    /// Only used when mode is `.full`.
    var threshold: Float = 0.95 {
        didSet {
            // Clamp to valid range
            threshold = min(max(threshold, 0.80), 0.99)
        }
    }

    // MARK: - Scan State

    /// Whether a scan is currently in progress.
    private(set) var isScanning: Bool = false

    /// Current scan progress, if scanning.
    private(set) var progress: ScanProgress?

    /// The most recent scan result, if any.
    private(set) var lastResult: ScanResult?

    /// The most recent error, if any.
    private(set) var error: Error?

    /// Whether to show an error alert.
    var showErrorAlert: Bool = false

    // MARK: - Dependencies

    /// The duplicate finder for performing scans.
    @ObservationIgnored
    private let duplicateFinder: DuplicateFinder

    /// Callback for when scan completes successfully.
    @ObservationIgnored
    var onScanComplete: ((ScanResult) -> Void)?

    // MARK: - Initialization

    /// Creates a ScanViewModel with the specified duplicate finder.
    /// - Parameter duplicateFinder: The duplicate finder to use for scans.
    init(duplicateFinder: DuplicateFinder = DuplicateFinder()) {
        self.duplicateFinder = duplicateFinder
    }

    // MARK: - Computed Properties

    /// Progress as a percentage (0 to 100).
    var progressPercentage: Int {
        guard let progress = progress else { return 0 }
        return Int(progress.progress * 100)
    }

    /// Human-readable phase description.
    var phaseDescription: String {
        guard let progress = progress else { return "" }

        switch progress.phase {
        case .hashing:
            return "Hashing photos..."
        case .embedding:
            return "Generating visual embeddings..."
        case .grouping:
            return "Finding duplicate groups..."
        case .complete:
            return "Complete"
        }
    }

    /// Formatted progress text showing photos processed.
    var progressText: String {
        guard let progress = progress else { return "" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let processed = formatter.string(from: NSNumber(value: progress.processedPhotos)) ?? "\(progress.processedPhotos)"
        let total = formatter.string(from: NSNumber(value: progress.totalPhotos)) ?? "\(progress.totalPhotos)"
        return "\(processed) / \(total) photos"
    }

    /// Estimated time remaining, formatted as a string.
    var estimatedTimeRemaining: String? {
        guard let progress = progress,
              let estimatedCompletion = progress.estimatedCompletion else {
            return nil
        }

        let remaining = estimatedCompletion.timeIntervalSinceNow
        guard remaining > 0 else { return nil }

        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2

        return formatter.string(from: remaining)
    }

    /// Whether the threshold slider should be enabled.
    var isThresholdEnabled: Bool {
        mode == .full && !isScanning
    }

    /// Whether controls should be disabled (scan in progress).
    var areControlsDisabled: Bool {
        isScanning
    }

    // MARK: - Actions

    /// Starts a duplicate scan with the current settings.
    func startScan() async {
        guard !isScanning else { return }

        isScanning = true
        progress = nil
        error = nil

        do {
            let result = try await duplicateFinder.scan(
                mode: mode,
                similarityThreshold: threshold
            ) { [weak self] scanProgress in
                // Update progress on main actor
                Task { @MainActor in
                    self?.progress = scanProgress
                }
            }

            // Scan completed successfully
            lastResult = result
            progress?.phase = .complete
            onScanComplete?(result)

        } catch {
            // Handle scan errors
            if case DuplicateFinderError.cancelled = error {
                // Cancellation is not an error to show
                self.progress = nil
            } else {
                self.error = error
                self.showErrorAlert = true
            }
        }

        isScanning = false
    }

    /// Cancels the current scan.
    func cancelScan() {
        guard isScanning else { return }
        duplicateFinder.cancelScan()
    }

    /// Clears the current error state.
    func clearError() {
        error = nil
        showErrorAlert = false
    }
}
