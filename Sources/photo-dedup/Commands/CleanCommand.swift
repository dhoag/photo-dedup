import ArgumentParser
import Foundation
import PhotoDedupCore

/// Deletes duplicate photos identified during the scan.
struct CleanCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "clean",
        abstract: "Delete duplicate photos (sends to Recently Deleted)."
    )

    // MARK: - Arguments

    @Flag(name: .long, help: "Show what would be deleted without actually deleting.")
    var dryRun: Bool = false

    @Flag(name: .long, help: "Skip confirmation prompt (for scripting).")
    var auto: Bool = false

    // MARK: - Run

    @MainActor
    mutating func run() async throws {
        let database = DatabaseManager.shared
        let photoLibrary = PhotoLibraryManager.shared

        // Open database
        guard openDatabaseIfExists(database) else {
            printError("No scan results found. Run 'photo-dedup scan' first.")
            throw ExitCode.failure
        }

        do {
            // Fetch duplicate groups
            let groups = try database.fetchAllDuplicateGroups()

            guard !groups.isEmpty else {
                print("No duplicate groups found.")
                print("")
                print("Run 'photo-dedup scan' to scan for duplicates.")
                return
            }

            // Fetch all photos for metadata lookup
            let photos = try database.fetchAllPhotos()
            let photoDict = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

            // Collect all photos to delete
            var photosToDelete: [(photoId: String, groupId: Int64, fileSize: Int64)] = []
            for group in groups {
                for member in group.duplicatesToDelete {
                    let fileSize = photoDict[member.photoId]?.fileSize ?? 0
                    photosToDelete.append((member.photoId, group.groupId, fileSize))
                }
            }

            guard !photosToDelete.isEmpty else {
                print("No photos marked for deletion.")
                print("")
                print("All duplicate groups have already been processed or have no duplicates to delete.")
                return
            }

            // Calculate totals
            let totalCount = photosToDelete.count
            let totalSavings = photosToDelete.reduce(Int64(0)) { $0 + $1.fileSize }

            // Show preview
            printDeletionPreview(
                groups: groups,
                photosToDelete: photosToDelete,
                photoDict: photoDict,
                totalCount: totalCount,
                totalSavings: totalSavings
            )

            // If dry run, stop here
            if dryRun {
                print("")
                print("[Dry run] No photos were deleted.")
                return
            }

            // Confirm deletion (unless auto mode)
            if !auto {
                guard confirmDeletion(count: totalCount, savings: totalSavings) else {
                    print("")
                    print("Deletion cancelled.")
                    return
                }
            }

            // Perform deletion
            print("")
            print("Deleting photos...")

            var deletedCount = 0
            var failedCount = 0
            var deletionEntries: [DeletionLogEntry] = []

            // Delete in batches
            let batchSize = 50
            let photoIds = photosToDelete.map { $0.photoId }

            for batchStart in stride(from: 0, to: photoIds.count, by: batchSize) {
                let batchEnd = min(batchStart + batchSize, photoIds.count)
                let batchIds = Array(photoIds[batchStart..<batchEnd])
                let batchPhotos = photosToDelete[batchStart..<batchEnd]

                // Fetch PHAssets for this batch
                let assets = photoLibrary.fetchAssets(identifiers: batchIds)

                // Delete assets that were found
                let assetsToDelete = batchIds.compactMap { assets[$0] }

                if !assetsToDelete.isEmpty {
                    do {
                        try await photoLibrary.deletePhotos(assetsToDelete)

                        // Log successful deletions
                        for item in batchPhotos where assets[item.photoId] != nil {
                            deletionEntries.append(DeletionLogEntry(
                                photoId: item.photoId,
                                deletedAt: Date(),
                                groupId: item.groupId
                            ))
                            deletedCount += 1
                        }
                    } catch {
                        // Count as failed if deletion throws
                        failedCount += assetsToDelete.count
                        printError("Failed to delete batch: \(error.localizedDescription)")
                    }
                }

                // Count assets not found
                let notFoundCount = batchIds.count - assetsToDelete.count
                if notFoundCount > 0 {
                    // Photos not in library (already deleted?) - log them anyway
                    for item in batchPhotos where assets[item.photoId] == nil {
                        deletionEntries.append(DeletionLogEntry(
                            photoId: item.photoId,
                            deletedAt: Date(),
                            groupId: item.groupId
                        ))
                        deletedCount += 1
                    }
                }

                // Progress indicator
                let progress = min(batchEnd, photoIds.count)
                print("  Progress: \(progress)/\(photoIds.count)", terminator: "\r")
                fflush(stdout)
            }

            // Save deletion log entries
            if !deletionEntries.isEmpty {
                try database.saveDeletionLogEntries(deletionEntries)
            }

            // Print summary
            print("") // Clear progress line
            print("")
            printDeletionSummary(
                deletedCount: deletedCount,
                failedCount: failedCount,
                totalSavings: totalSavings
            )

        } catch {
            printError("Clean operation failed: \(error.localizedDescription)")
            throw ExitCode.failure
        }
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

    // MARK: - Preview Display

    private func printDeletionPreview(
        groups: [DuplicateGroup],
        photosToDelete: [(photoId: String, groupId: Int64, fileSize: Int64)],
        photoDict: [String: Photo],
        totalCount: Int,
        totalSavings: Int64
    ) {
        let divider = String(repeating: "-", count: 50)

        print()
        print(divider)
        print("Deletion Preview")
        print(divider)
        print()

        // Show summary by group (limit to first 10 groups for brevity)
        let displayGroups = Array(groups.prefix(10))
        for (index, group) in displayGroups.enumerated() {
            let deleteCount = group.duplicatesToDelete.count
            let groupSavings = group.duplicatesToDelete
                .compactMap { photoDict[$0.photoId]?.fileSize }
                .reduce(Int64(0), +)

            let filename = deriveFilename(from: group.keeper?.photoId ?? group.members.first?.photoId ?? "Unknown")
            print("Group \(index + 1): \(filename)")
            let keepCount = group.members.count - deleteCount
            print("  \u{2605} Keeping: \(keepCount) photo\(keepCount == 1 ? "" : "s")")
            print("  \u{2717} Deleting: \(deleteCount) photo\(deleteCount == 1 ? "" : "s") (\(Formatting.formatBytes(groupSavings)))")
            print()
        }

        if groups.count > 10 {
            print("... and \(groups.count - 10) more groups")
            print()
        }

        print(divider)
        print("Total: \(totalCount) photo\(totalCount == 1 ? "" : "s") to delete")
        print("Estimated savings: \(Formatting.formatBytes(totalSavings))")
        print(divider)
    }

    // MARK: - Confirmation

    private func confirmDeletion(count: Int, savings: Int64) -> Bool {
        print()
        print("This will move \(count) photo\(count == 1 ? "" : "s") to Recently Deleted.")
        print("Photos can be recovered from Recently Deleted for 30 days.")
        print()
        print("Continue? [y/N] ", terminator: "")
        fflush(stdout)

        guard let input = readLine()?.lowercased() else {
            return false
        }

        return input == "y" || input == "yes"
    }

    // MARK: - Summary Display

    private func printDeletionSummary(
        deletedCount: Int,
        failedCount: Int,
        totalSavings: Int64
    ) {
        let divider = String(repeating: "-", count: 50)

        print(divider)
        print("Deletion Complete")
        print(divider)
        print()

        print("Results:")
        print("  Photos deleted: \(Formatting.formatNumber(deletedCount))")

        if failedCount > 0 {
            print("  Failed to delete: \(Formatting.formatNumber(failedCount))")
        }

        print("  Storage freed: ~\(Formatting.formatBytes(totalSavings))")
        print()

        print("Note: Deleted photos are in 'Recently Deleted' for 30 days.")
        print()
    }

    // MARK: - Helpers

    private func deriveFilename(from photoId: String) -> String {
        let parts = photoId.split(separator: "/")
        if let first = parts.first {
            let uuidPart = String(first).prefix(8)
            return "IMG_\(uuidPart).jpg"
        }
        return "Unknown.jpg"
    }

    private func printError(_ message: String) {
        fputs("Error: \(message)\n", stderr)
    }
}
