import ArgumentParser
import Foundation
import PhotoDedupCore

/// Interactive review of duplicate groups in the terminal.
///
/// The review command provides an interactive terminal interface for reviewing
/// duplicate photo groups one at a time. Users can confirm the suggested keeper,
/// swap to a different photo, skip groups, or enable trust mode to auto-confirm
/// all remaining groups.
struct ReviewCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "review",
        abstract: "Interactively review duplicate groups and confirm deletions."
    )

    // MARK: - Arguments

    @Flag(name: .long, help: "Reset review progress and start from the beginning.")
    var reset: Bool = false

    @Flag(name: .long, help: "Show all groups, including previously reviewed ones.")
    var all: Bool = false

    // MARK: - Run

    @MainActor
    mutating func run() async throws {
        let database = DatabaseManager.shared

        // Open database
        guard openDatabaseIfExists(database) else {
            printError("No scan results found. Run 'photo-dedup scan' first.")
            throw ExitCode.failure
        }

        do {
            // Fetch duplicate groups
            let allGroups = try database.fetchAllDuplicateGroups()

            guard !allGroups.isEmpty else {
                printNoGroupsMessage()
                return
            }

            // Fetch photo metadata
            let photos = try database.fetchAllPhotos()
            let photoDict = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

            // Load or reset review progress
            var reviewedGroupIds: Set<Int64>
            if reset {
                reviewedGroupIds = []
                try saveReviewProgress([], database: database)
            } else {
                reviewedGroupIds = try loadReviewProgress(database: database)
            }

            // Filter to groups that need review (unless --all flag)
            let groupsToReview: [DuplicateGroup]
            if all {
                groupsToReview = allGroups
            } else {
                groupsToReview = allGroups.filter { !reviewedGroupIds.contains($0.groupId) }
            }

            // Check if there's anything to review
            if groupsToReview.isEmpty {
                printAllReviewedMessage(total: allGroups.count)
                return
            }

            // Start interactive review
            let result = try await runInteractiveReview(
                groups: groupsToReview,
                allGroups: allGroups,
                photoDict: photoDict,
                reviewedGroupIds: &reviewedGroupIds,
                database: database
            )

            // Display summary
            let ui = ReviewUI(photos: photoDict)
            ui.displaySummary(
                confirmed: result.confirmed,
                skipped: result.skipped,
                total: groupsToReview.count,
                estimatedSavings: result.estimatedSavings
            )

        } catch {
            printError("Review failed: \(error.localizedDescription)")
            throw ExitCode.failure
        }
    }

    // MARK: - Interactive Review

    /// Result of the interactive review session.
    private struct ReviewResult {
        var confirmed: Int = 0
        var skipped: Int = 0
        var estimatedSavings: Int64 = 0
    }

    /// Runs the interactive review loop.
    private func runInteractiveReview(
        groups: [DuplicateGroup],
        allGroups: [DuplicateGroup],
        photoDict: [String: Photo],
        reviewedGroupIds: inout Set<Int64>,
        database: DatabaseManager
    ) async throws -> ReviewResult {
        let ui = ReviewUI(photos: photoDict)
        var result = ReviewResult()
        var index = 0
        var trustModeEnabled = false

        while index < groups.count {
            var group = groups[index]

            // Trust mode: auto-confirm without display
            if trustModeEnabled {
                let savings = calculateGroupSavings(group, photoDict: photoDict)
                result.confirmed += 1
                result.estimatedSavings += savings
                reviewedGroupIds.insert(group.groupId)
                ui.displayTrustModeProgress(processed: index + 1, total: groups.count)
                index += 1
                continue
            }

            // Display the current group
            ui.displayGroup(group, index: index + 1, total: groups.count)

            // Get sorted members for position mapping
            let sortedMembers = sortMembersForPositionMapping(group.members, photoDict: photoDict)

            // Read and handle action
            actionLoop: while true {
                let action = ui.readAction(maxPosition: sortedMembers.count)

                switch action {
                case .confirm:
                    // Confirm current keeper
                    let savings = calculateGroupSavings(group, photoDict: photoDict)
                    result.confirmed += 1
                    result.estimatedSavings += savings
                    reviewedGroupIds.insert(group.groupId)
                    try saveReviewProgress(Array(reviewedGroupIds), database: database)
                    index += 1
                    break actionLoop

                case .skip:
                    // Skip this group
                    result.skipped += 1
                    reviewedGroupIds.insert(group.groupId)
                    try saveReviewProgress(Array(reviewedGroupIds), database: database)
                    index += 1
                    break actionLoop

                case .swapKeeper(let position):
                    // Swap to a new keeper
                    let memberIndex = position - 1
                    guard memberIndex >= 0, memberIndex < sortedMembers.count else {
                        ui.displayInvalidInput("\(position)")
                        continue actionLoop
                    }

                    let newKeeperId = sortedMembers[memberIndex].photoId

                    // Skip if already the keeper
                    if group.keeperId == newKeeperId {
                        ui.displayInvalidInput("\(position) (already keeper)")
                        continue actionLoop
                    }

                    // Update the keeper in the database
                    try database.updateGroupKeeper(groupId: group.groupId, keeperId: newKeeperId)

                    // Update our local group copy and re-display
                    group.keeperId = newKeeperId
                    for i in group.members.indices {
                        group.members[i].isKeeper = group.members[i].photoId == newKeeperId
                    }

                    // Re-display the updated group
                    ui.displayGroup(group, index: index + 1, total: groups.count)
                    continue actionLoop

                case .enableTrustMode:
                    // Confirm trust mode activation
                    let remainingCount = groups.count - index
                    if ui.confirmTrustMode(remainingCount: remainingCount) {
                        trustModeEnabled = true
                        // Process current group in trust mode
                        let savings = calculateGroupSavings(group, photoDict: photoDict)
                        result.confirmed += 1
                        result.estimatedSavings += savings
                        reviewedGroupIds.insert(group.groupId)
                        try saveReviewProgress(Array(reviewedGroupIds), database: database)
                        index += 1
                        break actionLoop
                    } else {
                        // User cancelled trust mode, re-display
                        ui.displayGroup(group, index: index + 1, total: groups.count)
                        continue actionLoop
                    }

                case .quit:
                    // Save progress and exit
                    try saveReviewProgress(Array(reviewedGroupIds), database: database)
                    return result

                case .invalid(let input):
                    ui.displayInvalidInput(input)
                    continue actionLoop
                }
            }
        }

        // Finish trust mode progress if enabled
        if trustModeEnabled {
            ui.finishTrustModeProgress()
        }

        return result
    }

    /// Sorts members for position mapping (keeper first, then by quality).
    private func sortMembersForPositionMapping(
        _ members: [GroupMember],
        photoDict: [String: Photo]
    ) -> [GroupMember] {
        members.sorted { lhs, rhs in
            if lhs.isKeeper { return true }
            if rhs.isKeeper { return false }
            let lhsScore = photoDict[lhs.photoId]?.qualityScore ?? 0
            let rhsScore = photoDict[rhs.photoId]?.qualityScore ?? 0
            return lhsScore > rhsScore
        }
    }

    /// Calculates the estimated storage savings for deleting duplicates in a group.
    private func calculateGroupSavings(_ group: DuplicateGroup, photoDict: [String: Photo]) -> Int64 {
        group.duplicatesToDelete
            .compactMap { photoDict[$0.photoId]?.fileSize }
            .reduce(0, +)
    }

    // MARK: - Review Progress Persistence

    /// File path for review progress storage.
    private var reviewProgressPath: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        return applicationSupport
            .appendingPathComponent("photo-dedup")
            .appendingPathComponent("review_progress.json")
    }

    /// Loads the set of reviewed group IDs.
    private func loadReviewProgress(database: DatabaseManager) throws -> Set<Int64> {
        let path = reviewProgressPath

        guard FileManager.default.fileExists(atPath: path.path) else {
            return []
        }

        do {
            let data = try Data(contentsOf: path)
            let ids = try JSONDecoder().decode([Int64].self, from: data)
            return Set(ids)
        } catch {
            // If file is corrupted, start fresh
            return []
        }
    }

    /// Saves the set of reviewed group IDs.
    private func saveReviewProgress(_ ids: [Int64], database: DatabaseManager) throws {
        let path = reviewProgressPath

        // Ensure directory exists
        let directory = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: nil
        )

        let data = try JSONEncoder().encode(ids)
        try data.write(to: path)
    }

    // MARK: - Database Access

    private func openDatabaseIfExists(_ database: DatabaseManager) -> Bool {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let dbPath = applicationSupport
            .appendingPathComponent("photo-dedup")
            .appendingPathComponent("index.db")

        guard FileManager.default.fileExists(atPath: dbPath.path) else {
            return false
        }

        do {
            try database.open()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Output Helpers

    private func printNoGroupsMessage() {
        print()
        print("No duplicate groups found.")
        print()
        print("Run 'photo-dedup scan' to scan for duplicates.")
        print()
    }

    private func printAllReviewedMessage(total: Int) {
        print()
        print("All \(total) duplicate group\(total == 1 ? "" : "s") have already been reviewed.")
        print()
        print("Options:")
        print("  - Run 'photo-dedup clean' to delete confirmed duplicates")
        print("  - Run 'photo-dedup review --reset' to review again from the start")
        print("  - Run 'photo-dedup review --all' to review all groups including reviewed ones")
        print()
    }

    private func printError(_ message: String) {
        fputs("Error: \(message)\n", stderr)
    }
}
