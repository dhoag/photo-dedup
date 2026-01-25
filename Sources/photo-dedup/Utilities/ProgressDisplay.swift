import Foundation
import PhotoDedupCore

/// Display modes for progress output.
enum OutputMode {
    /// Normal output with progress bar.
    case normal

    /// Verbose output showing per-file details.
    case verbose

    /// Quiet mode with minimal output.
    case quiet
}

/// A utility for displaying progress in the terminal.
///
/// Provides a visual progress bar and percentage display that updates in place.
/// Supports different output modes: normal, verbose, and quiet.
final class ProgressDisplay {

    // MARK: - Constants

    /// Width of the progress bar in characters.
    private let barWidth = 20

    /// Character for filled portion of progress bar.
    private let filledChar = "="

    /// Character for empty portion of progress bar.
    private let emptyChar = " "

    /// Character for the progress bar "head".
    private let headChar = ">"

    // MARK: - Properties

    /// The current output mode.
    let outputMode: OutputMode

    /// Whether we're outputting to a terminal (supports ANSI codes).
    private let isTTY: Bool

    /// Last printed line length (for clearing).
    private var lastLineLength = 0

    /// Last progress value to avoid redundant updates.
    private var lastProgress: Double = -1

    /// Current phase being displayed.
    private var currentPhase: ScanProgress.Phase?

    /// When the current phase started.
    private var phaseStartTime: Date?

    /// Cached hash count for the current phase (for summary).
    private var phaseCachedCount: Int = 0

    /// New hash count for the current phase (for summary).
    private var phaseNewCount: Int = 0

    // MARK: - Initialization

    /// Creates a new ProgressDisplay with the specified output mode.
    ///
    /// - Parameter outputMode: The display mode to use.
    init(outputMode: OutputMode = .normal) {
        self.outputMode = outputMode
        self.isTTY = isatty(STDOUT_FILENO) == 1
    }

    // MARK: - Progress Display

    /// Updates the progress display with the current scan progress.
    ///
    /// In quiet mode, nothing is displayed.
    /// In verbose mode, shows detailed phase information.
    /// In normal mode, shows a progress bar with percentage and counts.
    ///
    /// - Parameter progress: The current scan progress.
    func update(progress: ScanProgress) {
        switch outputMode {
        case .quiet:
            return

        case .verbose:
            displayVerbose(progress: progress)

        case .normal:
            displayNormal(progress: progress)
        }
    }

    /// Displays verbose progress output.
    private func displayVerbose(progress: ScanProgress) {
        // Check for phase change
        if progress.phase != currentPhase {
            handlePhaseChange(to: progress.phase, progress: progress)
        }

        // Update cache counts for summary based on phase
        if progress.phase == .hashing && (progress.cachedHashCount > 0 || progress.newHashCount > 0) {
            phaseCachedCount = progress.cachedHashCount
            phaseNewCount = progress.newHashCount
        } else if progress.phase == .embedding && (progress.cachedEmbeddingCount > 0 || progress.newEmbeddingCount > 0) {
            phaseCachedCount = progress.cachedEmbeddingCount
            phaseNewCount = progress.newEmbeddingCount
        }

        // Preparing phase is just a brief message, no progress display
        if progress.phase == .preparing {
            return
        }

        // Handle time-based progress for loading phase
        if progress.phase == .loading {
            let timeProgress = calculateTimeBasedProgress(progress)
            let percent = Formatting.formatPercent(timeProgress)

            var line = "[\(phaseName(for: progress.phase))] \(percent)"

            // Add remaining time estimate
            if let loadingStartedAt = progress.loadingStartedAt,
               let estimatedLoadTime = progress.estimatedLoadTime {
                let elapsed = Date().timeIntervalSince(loadingStartedAt)
                let remaining = max(0, estimatedLoadTime - elapsed)
                line += " (\(formatRemainingTime(remaining)) remaining)"
            }

            if isTTY {
                clearLine()
                print(line, terminator: "")
                fflush(stdout)
            } else {
                print(line)
            }

            lastLineLength = line.count
            return
        }

        let phaseName = phaseName(for: progress.phase)
        let percent = Formatting.formatPercent(progress.progress)
        let processed = Formatting.formatNumber(progress.processedPhotos)
        let total = Formatting.formatNumber(progress.totalPhotos)

        var line = "[\(phaseName)] \(percent) - \(processed) / \(total) photos"

        // Add cache info during hashing phase if we have incremental data
        if progress.phase == .hashing && (progress.cachedHashCount > 0 || progress.newHashCount > 0) {
            let cached = Formatting.formatNumber(progress.cachedHashCount)
            let newCount = Formatting.formatNumber(progress.newHashCount)
            line += " (cached: \(cached), new: \(newCount))"
        }

        // Add cache info during embedding phase if we have incremental data
        if progress.phase == .embedding && (progress.cachedEmbeddingCount > 0 || progress.newEmbeddingCount > 0) {
            let cached = Formatting.formatNumber(progress.cachedEmbeddingCount)
            let newCount = Formatting.formatNumber(progress.newEmbeddingCount)
            line += " (cached: \(cached), new: \(newCount))"
        }

        if isTTY {
            clearLine()
            print(line, terminator: "")
            fflush(stdout)
        } else {
            print(line)
        }

        lastLineLength = line.count
    }

    /// Displays normal progress output with a progress bar.
    private func displayNormal(progress: ScanProgress) {
        // Check for phase change
        if progress.phase != currentPhase {
            handlePhaseChange(to: progress.phase, progress: progress)
        }

        // Update cache counts for summary based on phase
        if progress.phase == .hashing && (progress.cachedHashCount > 0 || progress.newHashCount > 0) {
            phaseCachedCount = progress.cachedHashCount
            phaseNewCount = progress.newHashCount
        } else if progress.phase == .embedding && (progress.cachedEmbeddingCount > 0 || progress.newEmbeddingCount > 0) {
            phaseCachedCount = progress.cachedEmbeddingCount
            phaseNewCount = progress.newEmbeddingCount
        }

        // Preparing phase is just a brief message, no progress bar
        if progress.phase == .preparing {
            return
        }

        // Handle time-based progress for loading phase
        if progress.phase == .loading {
            let timeProgress = calculateTimeBasedProgress(progress)

            // Only update if progress changed significantly
            let progressPercent = (timeProgress * 100).rounded()
            if progressPercent == (lastProgress * 100).rounded() {
                return
            }
            lastProgress = timeProgress

            let bar = renderProgressBar(timeProgress)
            let percent = Formatting.formatPercent(timeProgress)

            var line = "[\(bar)] \(percent)"

            // Add remaining time estimate
            if let loadingStartedAt = progress.loadingStartedAt,
               let estimatedLoadTime = progress.estimatedLoadTime {
                let elapsed = Date().timeIntervalSince(loadingStartedAt)
                let remaining = max(0, estimatedLoadTime - elapsed)
                line += " (\(formatRemainingTime(remaining)) remaining)"
            }

            if isTTY {
                clearLine()
                print(line, terminator: "")
                fflush(stdout)
            } else {
                if Int(progressPercent) % 10 == 0 {
                    print(line)
                }
            }

            lastLineLength = line.count
            return  // Don't fall through to normal count-based display
        }

        // Only update if progress changed significantly (avoid flicker)
        let progressPercent = (progress.progress * 100).rounded()
        if progressPercent == (lastProgress * 100).rounded() && progress.phase != .complete {
            return
        }
        lastProgress = progress.progress

        let bar = renderProgressBar(progress.progress)
        let percent = Formatting.formatPercent(progress.progress)
        let processed = Formatting.formatNumber(progress.processedPhotos)
        let total = Formatting.formatNumber(progress.totalPhotos)

        let line = "[\(bar)] \(percent) (\(processed) / \(total) photos)"

        if isTTY {
            clearLine()
            print(line, terminator: "")
            fflush(stdout)
        } else {
            // Non-TTY: print on new lines periodically
            if Int(progressPercent) % 10 == 0 {
                print(line)
            }
        }

        lastLineLength = line.count
    }

    /// Handles a phase change by printing the completed phase with timing.
    private func handlePhaseChange(to newPhase: ScanProgress.Phase, progress: ScanProgress) {
        // Print completion of previous phase with timing
        if let oldPhase = currentPhase, let startTime = phaseStartTime {
            let duration = Date().timeIntervalSince(startTime)
            let durationStr = Formatting.formatDuration(duration)

            // Move to new line if we were updating in place
            if isTTY && lastLineLength > 0 {
                print()
            }

            var completionLine = "[\(phaseName(for: oldPhase))] Complete - \(durationStr)"

            // Add cache summary for hashing or embedding phase
            if (oldPhase == .hashing || oldPhase == .embedding) && (phaseCachedCount > 0 || phaseNewCount > 0) {
                let cached = Formatting.formatNumber(phaseCachedCount)
                let newCount = Formatting.formatNumber(phaseNewCount)
                completionLine += " (cached: \(cached), computed: \(newCount))"
            }

            print(completionLine)
            lastLineLength = 0

            // Reset cache counts for next phase
            phaseCachedCount = 0
            phaseNewCount = 0
        }

        // Print start of new phase
        if newPhase != .complete {
            let startLine = "[\(phaseName(for: newPhase))] Starting..."
            print(startLine)
            lastLineLength = 0
        }

        // Update tracking
        currentPhase = newPhase
        phaseStartTime = Date()
        lastProgress = -1
    }

    /// Renders a progress bar string for the given progress value.
    ///
    /// - Parameter progress: A value between 0 and 1.
    /// - Returns: A string like "========>           ".
    private func renderProgressBar(_ progress: Double) -> String {
        let filledCount = Int(Double(barWidth) * progress)
        let emptyCount = barWidth - filledCount

        var bar = String(repeating: filledChar, count: max(0, filledCount - 1))

        if filledCount > 0 {
            bar += headChar
        }

        bar += String(repeating: emptyChar, count: max(0, emptyCount))

        return bar
    }

    /// Clears the current line in the terminal.
    private func clearLine() {
        if isTTY {
            // Move to start of line and clear it
            print("\r\u{001B}[K", terminator: "")
        }
    }

    /// Moves to a new line after progress is complete.
    func finish() {
        // Print final phase completion with timing
        if let oldPhase = currentPhase, oldPhase != .complete, let startTime = phaseStartTime {
            let duration = Date().timeIntervalSince(startTime)
            let durationStr = Formatting.formatDuration(duration)

            // Move to new line if we were updating in place
            if isTTY && lastLineLength > 0 {
                print()
            }

            var completionLine = "[\(phaseName(for: oldPhase))] Complete - \(durationStr)"

            // Add cache summary for hashing or embedding phase
            if (oldPhase == .hashing || oldPhase == .embedding) && (phaseCachedCount > 0 || phaseNewCount > 0) {
                let cached = Formatting.formatNumber(phaseCachedCount)
                let newCount = Formatting.formatNumber(phaseNewCount)
                completionLine += " (cached: \(cached), computed: \(newCount))"
            }

            print(completionLine)
        } else if isTTY && lastLineLength > 0 {
            print() // Move to new line
        }

        lastLineLength = 0
        lastProgress = -1
        currentPhase = nil
        phaseStartTime = nil
        phaseCachedCount = 0
        phaseNewCount = 0
    }

    // MARK: - Time-Based Progress

    /// Calculates progress based on elapsed time vs estimated time.
    private func calculateTimeBasedProgress(_ progress: ScanProgress) -> Double {
        guard let loadingStartedAt = progress.loadingStartedAt,
              let estimatedLoadTime = progress.estimatedLoadTime,
              estimatedLoadTime > 0 else {
            return 0
        }

        let elapsed = Date().timeIntervalSince(loadingStartedAt)
        // Cap at 95% to avoid showing "complete" before actually done
        return min(0.95, elapsed / estimatedLoadTime)
    }

    /// Formats remaining time for display.
    private func formatRemainingTime(_ remaining: TimeInterval) -> String {
        if remaining < 1 {
            return "<1s"
        } else if remaining < 60 {
            return "~\(Int(remaining))s"
        } else {
            let minutes = Int(remaining / 60)
            let seconds = Int(remaining.truncatingRemainder(dividingBy: 60))
            return "~\(minutes)m \(seconds)s"
        }
    }

    // MARK: - Phase Names

    /// Returns a human-readable name for a scan phase.
    private func phaseName(for phase: ScanProgress.Phase) -> String {
        switch phase {
        case .preparing:
            return "Preparing"
        case .loading:
            return "Loading photos"
        case .loadingModels:
            return "Loading models"
        case .hashing:
            return "Loading and hashing"
        case .embedding:
            return "Computing embeddings"
        case .grouping:
            return "Finding duplicates"
        case .complete:
            return "Complete"
        }
    }

    // MARK: - Status Messages

    /// Prints a status message.
    ///
    /// - Parameter message: The message to print.
    func printStatus(_ message: String) {
        guard outputMode != .quiet else { return }

        if isTTY && lastLineLength > 0 {
            clearLine()
        }
        print(message)
        lastLineLength = 0
    }

    /// Prints an error message to stderr.
    ///
    /// - Parameter message: The error message to print.
    func printError(_ message: String) {
        // Always print errors, even in quiet mode
        if isTTY && lastLineLength > 0 {
            clearLine()
        }
        fputs("Error: \(message)\n", stderr)
        lastLineLength = 0
    }

    /// Prints a verbose detail message.
    ///
    /// - Parameter message: The detail message to print.
    func printVerbose(_ message: String) {
        guard outputMode == .verbose else { return }

        if isTTY && lastLineLength > 0 {
            clearLine()
        }
        print("  \(message)")
        lastLineLength = 0
    }
}
