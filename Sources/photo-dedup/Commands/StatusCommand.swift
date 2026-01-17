import ArgumentParser
import Foundation
import PhotoDedupCore

/// Shows the current status of the photo library and any pending operations.
struct StatusCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show library status and scan information."
    )

    // MARK: - Run

    @MainActor
    mutating func run() async throws {
        let database = DatabaseManager.shared
        let photoLibrary = PhotoLibraryManager.shared

        // Try to open database (may not exist yet)
        let hasDatabase = openDatabaseIfExists(database)

        let divider = String(repeating: "-", count: 50)

        print()
        print(divider)
        print("Photo Library Status")
        print(divider)
        print()

        // Show Photos library access status
        showAuthorizationStatus(photoLibrary)

        // Show library statistics
        await showLibraryStatistics(photoLibrary)

        // Show database statistics if available
        if hasDatabase {
            showDatabaseStatistics(database)
            showPendingDeletions(database)
        } else {
            showNoScanMessage()
        }

        print()
    }

    // MARK: - Database Access

    private func openDatabaseIfExists(_ database: DatabaseManager) -> Bool {
        // Check if the database file exists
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

    // MARK: - Authorization Status

    private func showAuthorizationStatus(_ photoLibrary: PhotoLibraryManager) {
        print("Authorization Status:")

        let status = photoLibrary.authorizationStatus
        let statusString: String
        let statusIcon: String

        switch status {
        case .authorized:
            statusString = "Full Access"
            statusIcon = "[OK]"
        case .limited:
            statusString = "Limited Access"
            statusIcon = "[!]"
        case .denied:
            statusString = "Denied"
            statusIcon = "[X]"
        case .restricted:
            statusString = "Restricted"
            statusIcon = "[X]"
        case .notDetermined:
            statusString = "Not Requested"
            statusIcon = "[?]"
        @unknown default:
            statusString = "Unknown"
            statusIcon = "[?]"
        }

        print("  Photos Library: \(statusIcon) \(statusString)")

        if status == .denied {
            print()
            print("  To grant access, go to:")
            print("    System Settings > Privacy & Security > Photos")
        }

        print()
    }

    // MARK: - Library Statistics

    private func showLibraryStatistics(_ photoLibrary: PhotoLibraryManager) async {
        print("Photos Library:")

        guard photoLibrary.isAuthorized else {
            print("  Unable to access library (authorization required)")
            print()
            return
        }

        let photoCount = photoLibrary.fetchPhotoCount()
        print("  Total photos: \(Formatting.formatNumber(photoCount))")
        print()
    }

    // MARK: - Database Statistics

    private func showDatabaseStatistics(_ database: DatabaseManager) {
        print("Scan Results:")

        do {
            let stats = try database.statistics()

            if stats.photoCount == 0 {
                print("  No scan results found")
                print()
                return
            }

            print("  Indexed photos: \(Formatting.formatNumber(stats.photoCount))")
            print("  Duplicate groups: \(Formatting.formatNumber(stats.duplicateGroupCount))")

            // Calculate photos to delete (group members - groups = duplicates)
            let photosToDelete = stats.groupMemberCount - stats.duplicateGroupCount
            if photosToDelete > 0 {
                print("  Photos to delete: \(Formatting.formatNumber(photosToDelete))")
            }

            print("  Deletion history: \(Formatting.formatNumber(stats.deletionLogCount)) photos deleted")

            // Try to get more details about duplicate groups
            if let groups = try? database.fetchAllDuplicateGroups(), !groups.isEmpty {
                let estimatedSavings = calculateEstimatedSavings(groups: groups, database: database)
                if estimatedSavings > 0 {
                    print("  Estimated savings: \(Formatting.formatBytes(estimatedSavings))")
                }

                // Show last scan info
                if let mostRecentGroup = groups.max(by: { $0.createdAt < $1.createdAt }) {
                    print()
                    print("Last Scan:")
                    print("  Date: \(Formatting.formatDate(mostRecentGroup.createdAt))")
                    print("  Mode: \(mostRecentGroup.mode.rawValue)")
                }
            }

            print()

        } catch {
            print("  Error reading scan results: \(error.localizedDescription)")
            print()
        }
    }

    // MARK: - Pending Deletions

    private func showPendingDeletions(_ database: DatabaseManager) {
        do {
            let groups = try database.fetchAllDuplicateGroups()

            guard !groups.isEmpty else { return }

            // Count pending deletions (groups that haven't been processed)
            var pendingCount = 0
            for group in groups {
                pendingCount += group.duplicatesToDelete.count
            }

            if pendingCount > 0 {
                print("Pending Actions:")
                print("  \(Formatting.formatNumber(pendingCount)) photos ready for deletion")
                print()
                print("  Run 'photo-dedup review' to review and delete duplicates.")
                print()
            }

        } catch {
            // Ignore errors - this is supplementary info
        }
    }

    // MARK: - No Scan Message

    private func showNoScanMessage() {
        print("Scan Status:")
        print("  No previous scan found.")
        print()
        print("  Run 'photo-dedup scan' to find duplicates in your library.")
        print()
    }

    // MARK: - Helpers

    private func calculateEstimatedSavings(groups: [DuplicateGroup], database: DatabaseManager) -> Int64 {
        var totalSavings: Int64 = 0

        // Fetch all photos to get file sizes
        guard let photos = try? database.fetchAllPhotos() else {
            return 0
        }

        let photoDict = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

        for group in groups {
            for member in group.duplicatesToDelete {
                if let photo = photoDict[member.photoId], let fileSize = photo.fileSize {
                    totalSavings += fileSize
                }
            }
        }

        return totalSavings
    }
}
