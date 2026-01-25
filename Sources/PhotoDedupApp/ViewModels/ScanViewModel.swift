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
    /// Uses backing storage to avoid infinite recursion with @Observable.
    private var _thresholdStorage: Float = 0.95
    var threshold: Float {
        get { _thresholdStorage }
        set { _thresholdStorage = min(max(newValue, 0.80), 0.99) }
    }

    /// Whether to perform a fresh scan (clear cached data).
    var freshScan: Bool = false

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

    /// Reference to the current scan task for cancellation.
    @ObservationIgnored
    private var scanTask: Task<Void, Never>?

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
        case .preparing:
            return "Preparing..."
        case .loading:
            return "Loading photos..."
        case .loadingModels:
            return "Loading photo metadata..."
        case .hashing:
            return "Loading and hashing..."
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

    /// Whether embedding phase is enabled (true for full mode).
    var isEmbeddingEnabled: Bool {
        mode == .full
    }

    // MARK: - Cache Counts

    /// Number of photos with cached hashes.
    var hashingCachedCount: Int {
        progress?.cachedHashCount ?? 0
    }

    /// Number of photos needing new hashes.
    var hashingNewCount: Int {
        progress?.newHashCount ?? 0
    }

    /// Number of photos with cached embeddings.
    var embeddingCachedCount: Int {
        progress?.cachedEmbeddingCount ?? 0
    }

    /// Number of photos needing new embeddings.
    var embeddingNewCount: Int {
        progress?.newEmbeddingCount ?? 0
    }

    /// Total photo count for preparing step.
    var preparingTotalCount: Int {
        progress?.totalPhotos ?? 0
    }

    // MARK: - Actions

    /// Starts a duplicate scan with the current settings.
    func startScan() async {
        guard !isScanning else { return }

        isScanning = true
        progress = nil
        error = nil

        // Store task reference for cancellation
        scanTask = Task {
            do {
                let result = try await duplicateFinder.scan(
                    mode: mode,
                    similarityThreshold: threshold,
                    freshScan: freshScan
                ) { [weak self] scanProgress in
                    // Update progress on main actor
                    Task { @MainActor in
                        self?.progress = scanProgress
                    }
                }

                // Check if cancelled before updating results
                if !Task.isCancelled {
                    // Scan completed successfully
                    lastResult = result
                    progress?.phase = .complete
                    onScanComplete?(result)
                }

            } catch {
                // Handle scan errors
                if Task.isCancelled || error is CancellationError {
                    // Cancellation - clear progress
                    self.progress = nil
                } else if case DuplicateFinderError.cancelled = error {
                    // Cancellation is not an error to show
                    self.progress = nil
                } else {
                    self.error = error
                    self.showErrorAlert = true
                }
            }

            isScanning = false
            scanTask = nil
        }

        // Wait for the task to complete
        await scanTask?.value
    }

    /// Cancels the current scan.
    func cancelScan() {
        guard isScanning else { return }
        duplicateFinder.cancelScan()
        scanTask?.cancel()
        isScanning = false
        progress = nil
    }

    /// Clears the current error state.
    func clearError() {
        error = nil
        showErrorAlert = false
    }
}
