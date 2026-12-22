import Foundation
import PhotoDedupCore

// MARK: - Review Action

/// Actions available during interactive review.
enum ReviewUserAction {
    /// Confirm current keeper, mark others for deletion, move to next group.
    case confirm

    /// Skip this group without making changes, move to next group.
    case skip

    /// Swap keeper to the photo at the specified position (1-indexed).
    case swapKeeper(Int)

    /// Enable trust mode - auto-confirm all remaining groups.
    case enableTrustMode

    /// Quit the review session and save progress.
    case quit

    /// Invalid input received.
    case invalid(String)
}

// MARK: - ANSI Color Codes

/// ANSI escape codes for terminal styling.
enum ANSIColor {
    static let reset = "\u{001B}[0m"
    static let bold = "\u{001B}[1m"
    static let dim = "\u{001B}[2m"

    static let red = "\u{001B}[31m"
    static let green = "\u{001B}[32m"
    static let yellow = "\u{001B}[33m"
    static let blue = "\u{001B}[34m"
    static let cyan = "\u{001B}[36m"
    static let white = "\u{001B}[37m"

    static let bgRed = "\u{001B}[41m"
    static let bgGreen = "\u{001B}[42m"
}

// MARK: - ReviewUI

/// Handles terminal display and input for interactive duplicate review.
///
/// Provides:
/// - ANSI color-coded output for visual clarity
/// - Clean screen transitions between groups
/// - Keyboard input handling for review actions
/// - Trust mode with auto-confirmation
final class ReviewUI {

    // MARK: - Properties

    /// Whether the terminal supports ANSI codes.
    private let isTTY: Bool

    /// Photo metadata dictionary for looking up details.
    private var photoDict: [String: Photo]

    // MARK: - Initialization

    /// Creates a new ReviewUI instance.
    ///
    /// - Parameter photos: Dictionary mapping photo IDs to Photo metadata.
    init(photos: [String: Photo]) {
        self.isTTY = isatty(STDOUT_FILENO) == 1
        self.photoDict = photos
    }

    /// Updates the photo dictionary with new data.
    func updatePhotos(_ photos: [String: Photo]) {
        self.photoDict = photos
    }

    // MARK: - Screen Management

    /// Clears the terminal screen.
    func clearScreen() {
        if isTTY {
            print("\u{001B}[2J\u{001B}[H", terminator: "")
            fflush(stdout)
        } else {
            // Non-TTY: just print a separator
            print()
            print(String(repeating: "=", count: 60))
            print()
        }
    }

    // MARK: - Group Display

    /// Displays a duplicate group for review.
    ///
    /// Shows the group header, metadata comparison table, and available actions.
    ///
    /// - Parameters:
    ///   - group: The duplicate group to display.
    ///   - index: The current group index (1-based for display).
    ///   - total: Total number of groups to review.
    func displayGroup(_ group: DuplicateGroup, index: Int, total: Int) {
        clearScreen()

        // Header with double-line box
        let headerLine = String(repeating: "=", count: 60)
        print(headerLine)

        let matchType = group.mode == .exact ? "exact match" : "visual similarity"
        let similarityStr = group.similarity.map { String(format: "%.0f%%", $0 * 100) } ?? ""
        let typeInfo = group.mode == .exact ? matchType : "\(matchType) \(similarityStr)"

        let leftText = "Group \(index) of \(total)"
        let rightText = "[\(typeInfo)]"
        let padding = 60 - leftText.count - rightText.count
        print("\(leftText)\(String(repeating: " ", count: max(1, padding)))\(rightText)")

        print(headerLine)
        print()

        // Table header
        let tableHeader = "  #  Status     Resolution    Size      Date         Score"
        print(tableHeader)
        print(String(repeating: "-", count: 62))

        // Sort members: keeper first, then by quality score descending
        let sortedMembers = sortMembersForDisplay(group.members)

        // Display each photo in the group
        for (position, member) in sortedMembers.enumerated() {
            let displayLine = formatMemberLine(
                member: member,
                position: position + 1,
                photo: photoDict[member.photoId]
            )
            print(displayLine)
            if let reason = member.keeperReason {
                print("       \(reason)")
            }
        }

        print()

        // Action hints
        let maxPosition = sortedMembers.count
        let positionRange = maxPosition > 1 ? "1-\(maxPosition)" : "1"
        print("Actions: [Enter] Confirm  [s] Skip  [\(positionRange)] Swap keeper  [t] Trust mode  [q] Quit")
        print("> ", terminator: "")
        fflush(stdout)
    }

    /// Sorts members for display with keeper first, then by quality score.
    private func sortMembersForDisplay(_ members: [GroupMember]) -> [GroupMember] {
        members.sorted { lhs, rhs in
            // Keeper always first
            if lhs.isKeeper != rhs.isKeeper { return lhs.isKeeper }

            // Then by quality score (higher first)
            let lhsScore = photoDict[lhs.photoId]?.qualityScore ?? 0
            let rhsScore = photoDict[rhs.photoId]?.qualityScore ?? 0
            return lhsScore > rhsScore
        }
    }

    /// Formats a single member line for the display table.
    private func formatMemberLine(member: GroupMember, position: Int, photo: Photo?) -> String {
        let marker: String
        let status: String
        let statusColor: String

        if member.isKeeper {
            marker = "*"
            status = "Keep"
            statusColor = isTTY ? ANSIColor.green : ""
        } else {
            marker = " "
            status = "Delete"
            statusColor = isTTY ? ANSIColor.red : ""
        }

        let resetColor = isTTY ? ANSIColor.reset : ""

        let resolution = formatResolution(photo)
        let fileSize = photo.flatMap { $0.fileSize }.map { Formatting.formatBytes($0) } ?? "Unknown"
        let date = formatDateShort(photo?.createdAt)
        let score = photo?.qualityScore.map { String(format: "%.2f", $0) } ?? "-"

        // Fixed-width columns
        let posStr = String(format: "%d", position)
        let resolutionPadded = resolution.padding(toLength: 13, withPad: " ", startingAt: 0)
        let sizePadded = fileSize.padding(toLength: 9, withPad: " ", startingAt: 0)
        let datePadded = date.padding(toLength: 12, withPad: " ", startingAt: 0)
        let scorePadded = score.padding(toLength: 4, withPad: " ", startingAt: 0)

        return "\(marker) \(posStr)  \(statusColor)\(status.padding(toLength: 10, withPad: " ", startingAt: 0))\(resetColor)\(resolutionPadded)\(sizePadded)\(datePadded)\(scorePadded)"
    }

    /// Formats the resolution string for a photo.
    private func formatResolution(_ photo: Photo?) -> String {
        guard let pixelCount = photo?.pixelCount, pixelCount > 0 else {
            return "Unknown"
        }

        // Common resolution mapping
        let commonResolutions: [(Int, String)] = [
            (12_000_000, "4032x3024"),
            (8_000_000, "3264x2448"),
            (24_000_000, "6000x4000"),
            (16_000_000, "4928x3264"),
            (48_000_000, "8000x6000"),
        ]

        for (count, resolution) in commonResolutions {
            let ratio = Double(pixelCount) / Double(count)
            if ratio > 0.9 && ratio < 1.1 {
                return resolution
            }
        }

        let megapixels = Double(pixelCount) / 1_000_000
        return String(format: "%.1f MP", megapixels)
    }

    /// Formats a date for short display.
    private func formatDateShort(_ date: Date?) -> String {
        guard let date = date else { return "Unknown" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // MARK: - Input Handling

    /// Reads an action from keyboard input.
    ///
    /// Blocks until the user enters input and presses Enter.
    ///
    /// - Parameter maxPosition: The maximum valid position for swap commands.
    /// - Returns: The parsed review action.
    func readAction(maxPosition: Int) -> ReviewUserAction {
        guard let input = readLine() else {
            return .quit
        }

        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Empty input or "y" means confirm
        if trimmed.isEmpty || trimmed == "y" || trimmed == "yes" {
            return .confirm
        }

        // Skip
        if trimmed == "s" || trimmed == "skip" {
            return .skip
        }

        // Trust mode
        if trimmed == "t" || trimmed == "trust" {
            return .enableTrustMode
        }

        // Quit
        if trimmed == "q" || trimmed == "quit" || trimmed == "exit" {
            return .quit
        }

        // Number for swap
        if let position = Int(trimmed), position >= 1, position <= maxPosition {
            return .swapKeeper(position)
        }

        return .invalid(input)
    }

    // MARK: - Trust Mode Confirmation

    /// Displays the trust mode confirmation prompt.
    ///
    /// - Parameter remainingCount: Number of groups that will be auto-confirmed.
    /// - Returns: True if the user confirms trust mode.
    func confirmTrustMode(remainingCount: Int) -> Bool {
        print()
        print("Trust Mode will auto-confirm \(remainingCount) remaining group\(remainingCount == 1 ? "" : "s").")
        print("Each group's current keeper will be kept, others marked for deletion.")
        print()
        print("Are you sure? [y/N] ", terminator: "")
        fflush(stdout)

        guard let input = readLine()?.lowercased() else {
            return false
        }

        return input == "y" || input == "yes"
    }

    // MARK: - Trust Mode Progress

    /// Displays trust mode progress.
    ///
    /// - Parameters:
    ///   - processed: Number of groups processed so far.
    ///   - total: Total number of groups to process.
    func displayTrustModeProgress(processed: Int, total: Int) {
        if isTTY {
            print("\rTrust mode: \(processed)/\(total) groups confirmed...", terminator: "")
            fflush(stdout)
        } else if processed == total || processed % 10 == 0 {
            print("Trust mode: \(processed)/\(total) groups confirmed...")
        }
    }

    /// Completes trust mode display.
    func finishTrustModeProgress() {
        print()
    }

    // MARK: - Messages

    /// Displays an error message.
    func displayError(_ message: String) {
        if isTTY {
            print("\(ANSIColor.red)Error: \(message)\(ANSIColor.reset)")
        } else {
            fputs("Error: \(message)\n", stderr)
        }
    }

    /// Displays a status message.
    func displayStatus(_ message: String) {
        print(message)
    }

    /// Displays an invalid input message and waits for new input.
    func displayInvalidInput(_ input: String) {
        print("Invalid input: '\(input)'. Please try again.")
        print("> ", terminator: "")
        fflush(stdout)
    }

    // MARK: - Summary Display

    /// Displays the review session summary.
    ///
    /// - Parameters:
    ///   - confirmed: Number of groups confirmed.
    ///   - skipped: Number of groups skipped.
    ///   - total: Total groups in the session.
    ///   - estimatedSavings: Estimated storage savings in bytes.
    func displaySummary(confirmed: Int, skipped: Int, total: Int, estimatedSavings: Int64) {
        clearScreen()

        let divider = String(repeating: "-", count: 50)

        print(divider)
        print("Review Session Complete")
        print(divider)
        print()

        print("Results:")
        print("  Groups confirmed: \(Formatting.formatNumber(confirmed))")
        print("  Groups skipped: \(Formatting.formatNumber(skipped))")
        print("  Groups remaining: \(Formatting.formatNumber(total - confirmed - skipped))")
        print()

        if estimatedSavings > 0 {
            print("Estimated savings: \(Formatting.formatBytes(estimatedSavings))")
            print()
        }

        if confirmed > 0 {
            print("Next steps:")
            print("  Run 'photo-dedup clean' to delete confirmed duplicates.")
            print()
        }
    }

    /// Displays a message when there are no groups to review.
    func displayNoGroupsMessage() {
        print()
        print("No duplicate groups to review.")
        print()
        print("Run 'photo-dedup scan' to scan for duplicates.")
        print()
    }

    /// Displays a message when all groups have been reviewed.
    func displayAllReviewedMessage(total: Int) {
        print()
        print("All \(total) duplicate groups have already been reviewed.")
        print()
        print("Run 'photo-dedup clean' to delete confirmed duplicates,")
        print("or 'photo-dedup review --reset' to review again.")
        print()
    }
}
