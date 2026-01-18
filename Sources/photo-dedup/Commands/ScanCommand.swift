import ArgumentParser
import Foundation
import PhotoDedupCore

/// Scans the Photos library for duplicate photos.
struct ScanCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "scan",
        abstract: "Scan your Photos library for duplicate photos."
    )

    // MARK: - Arguments

    @Option(name: .long, help: "Detection mode: 'exact' for hash-based matching, 'full' for visual similarity (default: exact).")
    var mode: String = "exact"

    @Option(name: .long, help: "Similarity threshold for full mode (0.0-1.0, default: 0.95).")
    var threshold: Double = 0.95

    @Flag(name: .shortAndLong, help: "Show detailed progress information.")
    var verbose: Bool = false

    @Flag(name: .shortAndLong, help: "Suppress progress output; only show final results.")
    var quiet: Bool = false

    @Flag(name: .long, help: "Resume a previously interrupted scan.")
    var resume: Bool = false

    @Flag(name: .long, help: "Discard any saved checkpoint and start fresh.")
    var fresh: Bool = false

    // MARK: - Validation

    mutating func validate() throws {
        // Validate mode
        guard mode == "exact" || mode == "full" else {
            throw ValidationError("Invalid mode '\(mode)'. Use 'exact' or 'full'.")
        }

        // Validate threshold
        guard threshold >= 0.0 && threshold <= 1.0 else {
            throw ValidationError("Threshold must be between 0.0 and 1.0.")
        }

        // Validate conflicting flags
        if verbose && quiet {
            throw ValidationError("Cannot use both --verbose and --quiet.")
        }
    }

    // MARK: - Run

    @MainActor
    mutating func run() async throws {
        // Determine output mode
        let outputMode: OutputMode
        if quiet {
            outputMode = .quiet
        } else if verbose {
            outputMode = .verbose
        } else {
            outputMode = .normal
        }

        let display = ProgressDisplay(outputMode: outputMode)

        // Parse detection mode
        guard let detectionMode = DetectionMode(rawValue: mode) else {
            display.printError("Invalid detection mode: \(mode)")
            print()
            print("Available modes:")
            print("  exact - Hash-based matching (fast, finds identical copies)")
            print("  full  - Visual similarity (slower, finds similar photos)")
            throw ExitCode.failure
        }

        let finder = DuplicateFinder()

        // Handle fresh flag - clear any saved checkpoint
        if fresh {
            finder.clearCheckpoint()
            display.printStatus("Cleared any saved checkpoint.")
        }

        // Check for incomplete scan
        var checkpointJSON: String? = nil
        if !fresh {
            if let scanInfo = finder.getIncompleteScanInfo() {
                if resume {
                    // Resume automatically
                    display.printStatus(scanInfo.description)
                    display.printStatus("Resuming interrupted scan...")
                    checkpointJSON = scanInfo.checkpoint.toJSON()
                } else {
                    // Prompt user
                    display.printStatus(scanInfo.description)
                    print()
                    print("Options:")
                    print("  --resume  Resume the interrupted scan")
                    print("  --fresh   Start a new scan (discards checkpoint)")
                    print()
                    print("Run 'photo-dedup scan --resume' to continue, or 'photo-dedup scan --fresh' to start over.")
                    return
                }
            }
        }

        // Start scan
        if checkpointJSON == nil {
            display.printStatus("Starting scan...")
        }
        display.printStatus("")

        do {
            let result: ScanResult

            if let checkpoint = checkpointJSON {
                // Resume from checkpoint
                result = try await finder.resumeScan(
                    from: checkpoint,
                    similarityThreshold: Float(threshold)
                ) { progress in
                    display.update(progress: progress)
                }
            } else {
                // Fresh scan (pass fresh flag to clear cached hashes)
                result = try await finder.scan(
                    mode: detectionMode,
                    similarityThreshold: Float(threshold),
                    freshScan: fresh
                ) { progress in
                    display.update(progress: progress)
                }
            }

            display.finish()

            // Print error report if there were issues
            let errorReport = finder.currentErrorReport
            if errorReport.hasErrors {
                printErrorReport(errorReport, display: display)
            }

            // Print summary
            printSummary(result: result, display: display)

        } catch let error as DuplicateFinderError {
            display.finish()
            handleDuplicateFinderError(error, display: display)
            throw ExitCode.failure

        } catch {
            display.finish()
            display.printError(error.localizedDescription)
            throw ExitCode.failure
        }
    }

    // MARK: - Error Report Output

    private func printErrorReport(_ report: ErrorReport, display: ProgressDisplay) {
        print()
        print("Processing Notes:")
        print("-----------------")

        if report.corruptedImageCount > 0 {
            print("  Corrupted images skipped: \(report.corruptedImageCount)")
        }

        if report.iCloudThumbnailCount > 0 {
            print("  iCloud photos (used thumbnail): \(report.iCloudThumbnailCount)")
            print("    Note: Some photos were in iCloud and used lower-resolution")
            print("    thumbnails for hashing. These are marked as 'incomplete'.")
        }

        if report.failedPhotoCount > 0 {
            print("  Failed to process: \(report.failedPhotoCount)")
        }

        print()
    }

    // MARK: - Summary Output

    private func printSummary(result: ScanResult, display: ProgressDisplay) {
        let divider = String(repeating: "-", count: 50)

        print()
        print(divider)
        print("Scan Complete")
        print(divider)
        print()

        print("Library Statistics:")
        print("  Total photos scanned: \(Formatting.formatNumber(result.totalPhotos))")
        print()

        print("Duplicate Analysis:")
        print("  Duplicate groups found: \(Formatting.formatNumber(result.duplicateGroupCount))")
        print("  Photos to delete: \(Formatting.formatNumber(result.duplicatePhotoCount))")
        print("  Estimated savings: \(Formatting.formatBytes(result.estimatedSavings))")
        print()

        print("Scan Details:")
        print("  Mode: \(result.mode.rawValue)")
        print("  Duration: \(Formatting.formatDuration(result.duration))")
        print()

        // Show failed photos if any
        if !result.failedPhotos.isEmpty {
            print("Failed Photos (\(result.failedPhotos.count)):")
            for (photoId, error) in result.failedPhotos.sorted(by: { $0.key < $1.key }) {
                print("  - \(photoId): \(error)")
            }
            print()
            print("Note: These photos will be retried on each scan until resolved.")
            print()
        }

        if result.duplicateGroupCount > 0 {
            print("Next steps:")
            print("  Run 'photo-dedup review' to review and delete duplicates.")
            print()
        } else {
            print("No duplicates found in your library.")
            print()
        }
    }

    // MARK: - Error Handling

    private func handleDuplicateFinderError(_ error: DuplicateFinderError, display: ProgressDisplay) {
        switch error {
        case .authorizationDenied:
            display.printError("Photos library access denied.")
            print()
            print("To grant access:")
            print("  1. Open System Settings")
            print("  2. Go to Privacy & Security > Photos")
            print("  3. Enable access for Terminal (or your terminal app)")
            print()
            print("Quick access: Run this command to open Settings directly:")
            print("  open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Photos'")
            print()

        case .modeNotImplemented(let mode):
            display.printError("Detection mode '\(mode.rawValue)' is not yet implemented.")
            print()
            print("Currently supported modes:")
            print("  exact - Hash-based matching (default)")
            print()

        case .cancelled:
            print()
            print("Scan was cancelled.")
            print()
            print("Your progress has been saved. To resume:")
            print("  photo-dedup scan --resume")
            print()

        case .databaseError(let message):
            display.printError("Database error: \(message)")
            print()
            print("Try these steps:")
            print("  1. Check disk space is available")
            print("  2. Delete the database: rm -rf ~/Library/Application\\ Support/photo-dedup/")
            print("  3. Run the scan again")
            print()

        case .unexpected(let message):
            display.printError("Unexpected error: \(message)")
            print()
            print("If this problem persists:")
            print("  1. Check the log file at ~/Library/Logs/photo-dedup/")
            print("  2. Try running with --verbose for more details")
            print("  3. Report the issue with the log file attached")
            print()
        }
    }
}
