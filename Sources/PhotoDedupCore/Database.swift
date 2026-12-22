import Foundation
import GRDB

// MARK: - DatabaseManager

/// Manages the SQLite database for storing photo metadata and duplicate detection results.
///
/// The DatabaseManager provides:
/// - Singleton access via `shared` or injectable instance for testing
/// - Database migrations using GRDB's migrator
/// - CRUD operations for Photo, DuplicateGroup, GroupMember, and DeletionLogEntry
/// - Performance indexes for duplicate detection queries
public final class DatabaseManager: @unchecked Sendable {

    // MARK: - Singleton

    /// Shared singleton instance using the default database path.
    public static let shared = DatabaseManager()

    // MARK: - Properties

    /// The database writer (DatabaseQueue or DatabasePool).
    private var dbWriter: (any DatabaseWriter)?

    /// Database file path.
    private let databasePath: String

    /// Whether the database is currently open.
    public var isOpen: Bool {
        dbWriter != nil
    }

    // MARK: - Initialization

    /// Creates a DatabaseManager with the default path in Application Support.
    public convenience init() {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let appDirectory = applicationSupport.appendingPathComponent("photo-dedup")
        let dbPath = appDirectory.appendingPathComponent("index.db").path

        self.init(databasePath: dbPath)
    }

    /// Creates a DatabaseManager with a custom database path.
    /// - Parameter databasePath: The file path for the SQLite database.
    public init(databasePath: String) {
        self.databasePath = databasePath
    }

    // MARK: - Database Lifecycle

    /// Opens the database, creating it if necessary, and runs migrations.
    /// - Throws: Database errors if the database cannot be opened or migrated.
    public func open() throws {
        guard dbWriter == nil else { return }

        // Create directory if needed
        let directoryPath = (databasePath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: directoryPath,
            withIntermediateDirectories: true,
            attributes: nil
        )

        // Open database
        let configuration = Self.makeConfiguration()
        let dbQueue = try DatabaseQueue(path: databasePath, configuration: configuration)

        // Run migrations
        try migrator.migrate(dbQueue)

        self.dbWriter = dbQueue
    }

    /// Closes the database connection.
    public func close() {
        dbWriter = nil
    }

    /// Returns the database writer, throwing if not open.
    private func writer() throws -> any DatabaseWriter {
        guard let dbWriter = dbWriter else {
            throw DatabaseError.databaseNotOpen
        }
        return dbWriter
    }

    // MARK: - Configuration

    /// Creates a database configuration with appropriate settings.
    public static func makeConfiguration(_ base: Configuration = Configuration()) -> Configuration {
        var config = base

        #if DEBUG
        // Enable verbose debugging in DEBUG builds
        config.publicStatementArguments = true
        #endif

        return config
    }

    // MARK: - Migrations

    /// The DatabaseMigrator that defines the database schema.
    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        #if DEBUG
        // Speed up development by nuking the database when migrations change
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("v1_createTables") { db in
            // Create photos table
            try db.create(table: "photos") { t in
                t.column("id", .text).primaryKey()
                t.column("hash", .text)
                t.column("embedding", .blob)
                t.column("qualityScore", .double)
                t.column("pixelCount", .integer)
                t.column("fileSize", .integer)
                t.column("createdAt", .datetime)
                t.column("indexedAt", .datetime)
            }

            // Create duplicate_groups table
            try db.create(table: "duplicate_groups") { t in
                t.column("groupId", .integer).primaryKey()
                t.column("mode", .text).notNull()
                t.column("similarity", .double)
                t.column("keeperId", .text)
                t.column("createdAt", .datetime).notNull()
            }

            // Create group_members table
            try db.create(table: "group_members") { t in
                t.column("groupId", .integer).notNull()
                t.column("photoId", .text).notNull()
                t.column("isKeeper", .boolean).notNull().defaults(to: false)
                t.primaryKey(["groupId", "photoId"])
            }

            // Create deletion_log table
            try db.create(table: "deletion_log") { t in
                t.column("photoId", .text).notNull()
                t.column("deletedAt", .datetime).notNull()
                t.column("groupId", .integer).notNull()
            }

            // Create indexes for performance
            try db.create(index: "idx_photos_hash", on: "photos", columns: ["hash"])
            try db.create(index: "idx_group_members_groupId", on: "group_members", columns: ["groupId"])
        }

        // Phase 16: Add new columns for Live Photos, RAW, and incomplete status
        migrator.registerMigration("v2_addPhotoMetadata") { db in
            // Add Live Photo flag
            try db.alter(table: "photos") { t in
                t.add(column: "isLivePhoto", .boolean).notNull().defaults(to: false)
            }

            // Add RAW flag
            try db.alter(table: "photos") { t in
                t.add(column: "isRAW", .boolean).notNull().defaults(to: false)
            }

            // Add incomplete flag (for iCloud download failures)
            try db.alter(table: "photos") { t in
                t.add(column: "isIncomplete", .boolean).notNull().defaults(to: false)
            }

            // Add thumbnail usage flag
            try db.alter(table: "photos") { t in
                t.add(column: "usedThumbnail", .boolean).notNull().defaults(to: false)
            }

            // Add paired photo ID (for RAW+JPEG pairs)
            try db.alter(table: "photos") { t in
                t.add(column: "pairedPhotoId", .text)
            }
        }

        // Phase 16: Add scan_progress table for checkpoint persistence
        migrator.registerMigration("v3_addScanCheckpoint") { db in
            try db.create(table: "scan_checkpoint") { t in
                t.column("id", .integer).primaryKey()
                t.column("checkpointData", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }
        }

        // Add modificationDate for incremental hashing
        migrator.registerMigration("v4_addModificationDate") { db in
            try db.alter(table: "photos") { t in
                t.add(column: "modificationDate", .datetime)
            }
        }

        // Add scan_metadata table for fast-path optimization
        migrator.registerMigration("v5_addScanMetadata") { db in
            try db.create(table: "scan_metadata") { t in
                t.column("id", .integer).primaryKey()
                t.column("lastScanPhotoCount", .integer).notNull()
                t.column("lastScanTimestamp", .datetime).notNull()
            }
        }

        // Add fileSize column to deletion_log for GB tracking
        migrator.registerMigration("v6_addFileSizeToDeletionLog") { db in
            try db.alter(table: "deletion_log") { t in
                t.add(column: "fileSize", .integer).notNull().defaults(to: 0)
            }
        }

        // Add protected_photos table and protection/selection columns to duplicate_groups
        migrator.registerMigration("v7_addProtectionAndSelection") { db in
            // Create protected_photos table
            try db.create(table: "protected_photos") { t in
                t.column("photoId", .text).primaryKey()
                t.column("protectedAt", .datetime).notNull()
            }

            // Add protection_status column to duplicate_groups (default 'none')
            try db.alter(table: "duplicate_groups") { t in
                t.add(column: "protectionStatus", .text).notNull().defaults(to: "none")
            }

            // Add selected_photo_ids column to duplicate_groups (JSON array, nullable)
            try db.alter(table: "duplicate_groups") { t in
                t.add(column: "selectedPhotoIds", .text)
            }
        }

        // Add review_status column to duplicate_groups for persisting review state
        migrator.registerMigration("v8_addReviewStatus") { db in
            // Add review_status column (default 'unreviewed')
            // Values: 'unreviewed', 'skipped', 'reviewed'
            try db.alter(table: "duplicate_groups") { t in
                t.add(column: "reviewStatus", .text).notNull().defaults(to: "unreviewed")
            }
        }

        // Record why the algorithm chose each keeper
        migrator.registerMigration("v9_addKeeperReason") { db in
            try db.alter(table: "group_members") { t in
                t.add(column: "keeperReason", .text)
            }
        }

        return migrator
    }
}

// MARK: - Database Errors

/// Errors that can occur during database operations.
public enum DatabaseError: Error, LocalizedError {
    case databaseNotOpen
    case photoNotFound(String)
    case groupNotFound(Int64)

    public var errorDescription: String? {
        switch self {
        case .databaseNotOpen:
            return "Database is not open. Call open() first."
        case .photoNotFound(let id):
            return "Photo not found: \(id)"
        case .groupNotFound(let id):
            return "Duplicate group not found: \(id)"
        }
    }
}

// MARK: - Photo CRUD Operations

extension DatabaseManager {

    /// Saves a photo to the database (insert or update).
    /// - Parameter photo: The photo to save.
    public func savePhoto(_ photo: Photo) throws {
        let db = try writer()
        try db.write { db in
            try photo.save(db)
        }
    }

    /// Saves multiple photos to the database in a single transaction.
    /// - Parameter photos: The photos to save.
    public func savePhotos(_ photos: [Photo]) throws {
        let db = try writer()
        try db.write { db in
            for photo in photos {
                try photo.save(db)
            }
        }
    }

    /// Fetches a photo by its ID.
    /// - Parameter id: The photo's localIdentifier.
    /// - Returns: The photo if found, nil otherwise.
    public func fetchPhoto(id: String) throws -> Photo? {
        let db = try writer()
        return try db.read { db in
            try Photo.fetchOne(db, key: id)
        }
    }

    /// Fetches all photos from the database.
    /// - Returns: An array of all photos.
    public func fetchAllPhotos() throws -> [Photo] {
        let db = try writer()
        return try db.read { db in
            try Photo.fetchAll(db)
        }
    }

    /// Fetches photos that have a specific hash value.
    /// - Parameter hash: The SHA-256 hash to search for.
    /// - Returns: An array of photos with the matching hash.
    public func fetchPhotos(withHash hash: String) throws -> [Photo] {
        let db = try writer()
        return try db.read { db in
            try Photo
                .filter(Photo.Columns.hash == hash)
                .fetchAll(db)
        }
    }

    /// Deletes a photo from the database.
    /// - Parameter id: The photo's localIdentifier.
    /// - Returns: True if a photo was deleted, false otherwise.
    @discardableResult
    public func deletePhoto(id: String) throws -> Bool {
        let db = try writer()
        return try db.write { db in
            try Photo.deleteOne(db, key: id)
        }
    }

    /// Updates the hash for a photo.
    /// - Parameters:
    ///   - id: The photo's localIdentifier.
    ///   - hash: The new SHA-256 hash value.
    public func updatePhotoHash(id: String, hash: String) throws {
        let db = try writer()
        try db.write { db in
            guard var photo = try Photo.fetchOne(db, key: id) else {
                throw DatabaseError.photoNotFound(id)
            }
            photo.hash = hash
            try photo.update(db)
        }
    }

    /// Updates the creation date for a photo.
    public func updatePhotoDate(id: String, date: Date) throws {
        let db = try writer()
        try db.write { db in
            guard var photo = try Photo.fetchOne(db, key: id) else {
                throw DatabaseError.photoNotFound(id)
            }
            photo.createdAt = date
            try photo.update(db)
        }
    }

    /// Updates the embedding for a photo.
    /// - Parameters:
    ///   - id: The photo's localIdentifier.
    ///   - embedding: The Vision framework feature vector.
    public func updatePhotoEmbedding(id: String, embedding: Data) throws {
        let db = try writer()
        try db.write { db in
            guard var photo = try Photo.fetchOne(db, key: id) else {
                throw DatabaseError.photoNotFound(id)
            }
            photo.embedding = embedding
            try photo.update(db)
        }
    }

    /// Updates embeddings for multiple photos in a single transaction.
    /// Photos that don't exist in the database are skipped (no error).
    /// - Parameter embeddings: Dictionary mapping photo ID to embedding Data.
    /// - Returns: Number of photos successfully updated.
    @discardableResult
    public func updatePhotoEmbeddings(_ embeddings: [String: Data]) throws -> Int {
        guard !embeddings.isEmpty else { return 0 }

        let db = try writer()
        return try db.write { db in
            var updatedCount = 0
            for (id, embedding) in embeddings {
                if var photo = try Photo.fetchOne(db, key: id) {
                    photo.embedding = embedding
                    try photo.update(db)
                    updatedCount += 1
                }
            }
            return updatedCount
        }
    }

    /// Deletes photos from the database that are not in the provided set of IDs.
    /// - Parameter validIds: The set of photo IDs that should be kept.
    /// - Returns: The number of photos deleted.
    @discardableResult
    public func deleteStalePhotos(keepingIds validIds: Set<String>) throws -> Int {
        let db = try writer()
        return try db.write { db in
            // Count before
            let beforeCount = try Photo.fetchCount(db)

            // Delete photos not in the valid set
            if validIds.isEmpty {
                // Delete all if no valid IDs
                try Photo.deleteAll(db)
            } else {
                // Get all photo IDs
                let allIds = try String.fetchAll(db, sql: "SELECT id FROM photos")
                let staleIds = allIds.filter { !validIds.contains($0) }

                // Delete in batches to avoid SQLite parameter limits
                let batchSize = 500
                for batch in stride(from: 0, to: staleIds.count, by: batchSize) {
                    let end = min(batch + batchSize, staleIds.count)
                    let batchIds = Array(staleIds[batch..<end])
                    let placeholders = batchIds.map { _ in "?" }.joined(separator: ", ")
                    try db.execute(
                        sql: "DELETE FROM photos WHERE id IN (\(placeholders))",
                        arguments: StatementArguments(batchIds)
                    )
                }
            }

            // Count after
            let afterCount = try Photo.fetchCount(db)
            return beforeCount - afterCount
        }
    }

    /// Clears all photo hash and embedding data for a fresh re-scan.
    /// This preserves the photos table structure but clears computed data.
    public func clearPhotoComputedData() throws {
        let db = try writer()
        try db.write { db in
            try db.execute(sql: """
                UPDATE photos
                SET hash = NULL,
                    embedding = NULL,
                    qualityScore = NULL,
                    indexedAt = NULL
            """)
        }
    }

    /// Deletes all photos from the database.
    public func deleteAllPhotos() throws {
        let db = try writer()
        try db.write { db in
            try Photo.deleteAll(db)
        }
    }
}

// MARK: - DuplicateGroup CRUD Operations

extension DatabaseManager {

    /// Saves a duplicate group with its members to the database.
    /// - Parameter group: The duplicate group to save (including members).
    public func saveDuplicateGroup(_ group: DuplicateGroup) throws {
        let db = try writer()
        try db.write { db in
            // Save the group
            try group.save(db)

            // Save all members
            for member in group.members {
                try member.save(db)
            }
        }
    }

    /// Saves multiple duplicate groups with their members.
    /// - Parameter groups: The duplicate groups to save.
    /// - Note: This method deletes existing members for each group before saving new ones
    ///   to prevent stale members from persisting when a group is re-used.
    public func saveDuplicateGroups(_ groups: [DuplicateGroup]) throws {
        let db = try writer()
        try db.write { db in
            for group in groups {
                try group.save(db)
                // Delete existing members before saving new ones
                // This prevents stale members from persisting when group IDs are reused
                try GroupMember
                    .filter(GroupMember.Columns.groupId == group.groupId)
                    .deleteAll(db)
                for member in group.members {
                    try member.save(db)
                }
            }
        }
    }

    /// Fetches all duplicate groups with their members.
    /// - Returns: An array of duplicate groups, each populated with its members.
    public func fetchAllDuplicateGroups() throws -> [DuplicateGroup] {
        let db = try writer()
        return try db.read { db in
            var groups = try DuplicateGroup.fetchAll(db)

            // Load members for each group
            for i in groups.indices {
                let members = try GroupMember
                    .filter(GroupMember.Columns.groupId == groups[i].groupId)
                    .fetchAll(db)
                groups[i].members = members
            }

            return groups
        }
    }

    /// Fetches a duplicate group by ID with its members.
    /// - Parameter groupId: The group's ID.
    /// - Returns: The duplicate group if found, nil otherwise.
    public func fetchDuplicateGroup(id groupId: Int64) throws -> DuplicateGroup? {
        let db = try writer()
        return try db.read { db in
            guard var group = try DuplicateGroup.fetchOne(db, key: groupId) else {
                return nil
            }

            let members = try GroupMember
                .filter(GroupMember.Columns.groupId == groupId)
                .fetchAll(db)
            group.members = members

            return group
        }
    }

    /// Deletes all duplicate groups and their members, preserving protected groups.
    public func deleteAllDuplicateGroups() throws {
        let db = try writer()
        try db.write { db in
            // Find non-protected group IDs
            let groupIds = try Int64.fetchAll(db, sql: """
                SELECT groupId FROM duplicate_groups WHERE protectionStatus != 'protected'
            """)

            guard !groupIds.isEmpty else { return }

            // Delete members of non-protected groups
            try GroupMember
                .filter(groupIds.contains(GroupMember.Columns.groupId))
                .deleteAll(db)

            // Delete the non-protected groups
            try DuplicateGroup
                .filter(groupIds.contains(DuplicateGroup.Columns.groupId))
                .deleteAll(db)
        }
    }

    /// Deletes duplicate groups matching a specific detection mode.
    /// When mode is nil, deletes all groups (same as deleteAllDuplicateGroups).
    /// - Parameter mode: The detection mode to filter by, or nil for all groups.
    public func clearDuplicateGroups(mode: DetectionMode? = nil) throws {
        guard let mode = mode else {
            // No mode specified - delete all
            try deleteAllDuplicateGroups()
            return
        }

        let db = try writer()
        try db.write { db in
            // Find groups matching the mode, excluding protected groups
            let groupIds = try Int64.fetchAll(db, sql: """
                SELECT groupId FROM duplicate_groups
                WHERE mode = ? AND protectionStatus != 'protected'
            """, arguments: [mode.rawValue])

            guard !groupIds.isEmpty else { return }

            // Delete members of these groups
            try GroupMember
                .filter(groupIds.contains(GroupMember.Columns.groupId))
                .deleteAll(db)

            // Delete the groups themselves
            try DuplicateGroup
                .filter(groupIds.contains(DuplicateGroup.Columns.groupId))
                .deleteAll(db)
        }
    }

    /// Resets selection state for newly created groups.
    /// Sets selectedPhotoIds to NULL so UI defaults to "all selected".
    public func resetGroupSelectionState(groupIds: [Int64]) throws {
        guard !groupIds.isEmpty else { return }

        let db = try writer()
        try db.write { db in
            let placeholders = groupIds.map { _ in "?" }.joined(separator: ", ")
            try db.execute(
                sql: """
                    UPDATE duplicate_groups
                    SET selectedPhotoIds = NULL, reviewStatus = 'unreviewed'
                    WHERE groupId IN (\(placeholders))
                """,
                arguments: StatementArguments(groupIds)
            )
        }
    }

    /// Updates the keeper for a duplicate group.
    /// - Parameters:
    ///   - groupId: The group's ID.
    ///   - keeperId: The photo ID of the new keeper.
    public func updateGroupKeeper(groupId: Int64, keeperId: String) throws {
        let db = try writer()
        try db.write { db in
            // Update the group's keeperId
            guard var group = try DuplicateGroup.fetchOne(db, key: groupId) else {
                throw DatabaseError.groupNotFound(groupId)
            }
            group.keeperId = keeperId
            try group.update(db)

            // Update member isKeeper flags
            let members = try GroupMember
                .filter(GroupMember.Columns.groupId == groupId)
                .fetchAll(db)

            for var member in members {
                let shouldBeKeeper = member.photoId == keeperId
                if member.isKeeper != shouldBeKeeper {
                    member.isKeeper = shouldBeKeeper
                    member.keeperReason = nil
                    try member.update(db)
                }
            }
        }
    }

    /// Deletes group members by their photo IDs.
    /// - Parameter photoIds: The photo IDs to remove from groups.
    public func deleteGroupMembers(photoIds: [String]) throws {
        guard !photoIds.isEmpty else { return }
        let db = try writer()
        try db.write { db in
            try GroupMember
                .filter(photoIds.contains(GroupMember.Columns.photoId))
                .deleteAll(db)
        }
    }

    /// Saves a group member to the database (insert or update).
    /// - Parameter member: The group member to save.
    public func saveGroupMember(_ member: GroupMember) throws {
        let db = try writer()
        try db.write { db in
            try member.save(db)
        }
    }

    /// Returns the maximum groupId in the database, or nil if no groups exist.
    public func getMaxGroupId() throws -> Int64? {
        let db = try writer()
        return try db.read { db in
            try Int64.fetchOne(db, sql: "SELECT MAX(groupId) FROM duplicate_groups")
        }
    }

    /// Deletes groups that have fewer than 2 members (no longer valid duplicate groups).
    /// Also cleans up orphaned groups that have no members at all.
    /// - Returns: The number of groups deleted.
    @discardableResult
    public func cleanupSingleMemberGroups() throws -> Int {
        let db = try writer()
        return try db.write { db in
            // Find groups with exactly 1 member
            let groupsWithOneOrFewerMembers = try Int64.fetchAll(db, sql: """
                SELECT groupId FROM group_members
                GROUP BY groupId
                HAVING COUNT(*) < 2
            """)

            // Find orphaned groups (exist in duplicate_groups but have no members)
            let orphanedGroups = try Int64.fetchAll(db, sql: """
                SELECT dg.groupId FROM duplicate_groups dg
                LEFT JOIN group_members gm ON dg.groupId = gm.groupId
                WHERE gm.groupId IS NULL
            """)

            // Combine both sets
            let allGroupsToDelete = Set(groupsWithOneOrFewerMembers + orphanedGroups)

            guard !allGroupsToDelete.isEmpty else { return 0 }

            let groupsArray = Array(allGroupsToDelete)

            // Delete the members of these groups (if any)
            try GroupMember
                .filter(groupsArray.contains(GroupMember.Columns.groupId))
                .deleteAll(db)

            // Delete the groups themselves
            try DuplicateGroup
                .filter(groupsArray.contains(DuplicateGroup.Columns.groupId))
                .deleteAll(db)

            return allGroupsToDelete.count
        }
    }
}

// MARK: - DeletionLogEntry CRUD Operations

extension DatabaseManager {

    /// Saves a deletion log entry to the database.
    /// - Parameter entry: The deletion log entry to save.
    public func saveDeletionLogEntry(_ entry: DeletionLogEntry) throws {
        let db = try writer()
        try db.write { db in
            try entry.insert(db)
        }
    }

    /// Saves multiple deletion log entries.
    /// - Parameter entries: The deletion log entries to save.
    public func saveDeletionLogEntries(_ entries: [DeletionLogEntry]) throws {
        let db = try writer()
        try db.write { db in
            for entry in entries {
                try entry.insert(db)
            }
        }
    }

    /// Fetches all deletion log entries.
    /// - Returns: An array of all deletion log entries.
    public func fetchAllDeletionLogEntries() throws -> [DeletionLogEntry] {
        let db = try writer()
        return try db.read { db in
            try DeletionLogEntry.fetchAll(db)
        }
    }

    /// Fetches deletion log entries for a specific group.
    /// - Parameter groupId: The group's ID.
    /// - Returns: An array of deletion log entries for the group.
    public func fetchDeletionLogEntries(forGroup groupId: Int64) throws -> [DeletionLogEntry] {
        let db = try writer()
        return try db.read { db in
            try DeletionLogEntry
                .filter(DeletionLogEntry.Columns.groupId == groupId)
                .fetchAll(db)
        }
    }

    /// Deletes deletion log entries for the given photo IDs.
    /// - Parameter photoIds: The photo IDs whose deletion log entries should be removed.
    public func deleteDeletionLogEntries(photoIds: [String]) throws {
        guard !photoIds.isEmpty else { return }
        let db = try writer()
        try db.write { db in
            try DeletionLogEntry
                .filter(photoIds.contains(DeletionLogEntry.Columns.photoId))
                .deleteAll(db)
        }
    }
}

// MARK: - Checkpoint Operations

extension DatabaseManager {

    /// Saves a scan checkpoint to the database.
    /// - Parameter checkpoint: The checkpoint to save.
    public func saveCheckpoint(_ checkpoint: ScanCheckpoint) throws {
        guard let json = checkpoint.toJSON() else {
            throw DatabaseError.databaseNotOpen
        }

        let db = try writer()
        try db.write { db in
            // Delete any existing checkpoint
            try db.execute(sql: "DELETE FROM scan_checkpoint")

            // Insert new checkpoint
            try db.execute(
                sql: "INSERT INTO scan_checkpoint (id, checkpointData, createdAt) VALUES (1, ?, ?)",
                arguments: [json, Date()]
            )
        }
    }

    /// Retrieves the saved scan checkpoint, if any.
    /// - Returns: The checkpoint if one exists, nil otherwise.
    public func fetchCheckpoint() throws -> ScanCheckpoint? {
        let db = try writer()
        return try db.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT checkpointData FROM scan_checkpoint WHERE id = 1")
            guard let json = row?["checkpointData"] as? String else {
                return nil
            }
            return ScanCheckpoint.fromJSON(json)
        }
    }

    /// Deletes any saved checkpoint.
    public func deleteCheckpoint() throws {
        let db = try writer()
        try db.write { db in
            try db.execute(sql: "DELETE FROM scan_checkpoint")
        }
    }

    /// Checks if there is a saved checkpoint.
    /// - Returns: True if a checkpoint exists.
    public func hasCheckpoint() throws -> Bool {
        let db = try writer()
        return try db.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM scan_checkpoint")
            return (count ?? 0) > 0
        }
    }
}

// MARK: - Scan Metadata Operations

/// Metadata about the last successful scan, used for fast-path optimization.
public struct ScanMetadata: Equatable {
    /// Number of photos in the library at last scan.
    public let lastScanPhotoCount: Int

    /// Timestamp of the last successful scan.
    public let lastScanTimestamp: Date

    public init(lastScanPhotoCount: Int, lastScanTimestamp: Date) {
        self.lastScanPhotoCount = lastScanPhotoCount
        self.lastScanTimestamp = lastScanTimestamp
    }
}

extension DatabaseManager {

    /// Saves scan metadata after a successful scan.
    /// - Parameter metadata: The scan metadata to save.
    public func saveScanMetadata(_ metadata: ScanMetadata) throws {
        let db = try writer()
        try db.write { db in
            // Delete any existing metadata
            try db.execute(sql: "DELETE FROM scan_metadata")

            // Insert new metadata
            try db.execute(
                sql: "INSERT INTO scan_metadata (id, lastScanPhotoCount, lastScanTimestamp) VALUES (1, ?, ?)",
                arguments: [metadata.lastScanPhotoCount, metadata.lastScanTimestamp]
            )
        }
    }

    /// Retrieves the saved scan metadata, if any.
    /// - Returns: The scan metadata if it exists, nil otherwise.
    public func fetchScanMetadata() throws -> ScanMetadata? {
        let db = try writer()
        return try db.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT lastScanPhotoCount, lastScanTimestamp FROM scan_metadata WHERE id = 1")
            guard let count = row?["lastScanPhotoCount"] as? Int,
                  let timestamp = row?["lastScanTimestamp"] as? Date else {
                return nil
            }
            return ScanMetadata(lastScanPhotoCount: count, lastScanTimestamp: timestamp)
        }
    }

    /// Deletes any saved scan metadata.
    public func deleteScanMetadata() throws {
        let db = try writer()
        try db.write { db in
            try db.execute(sql: "DELETE FROM scan_metadata")
        }
    }

    /// Returns the count of indexed photos in the database.
    public func fetchPhotoCount() throws -> Int {
        let db = try writer()
        return try db.read { db in
            try Photo.fetchCount(db)
        }
    }
}

// MARK: - Statistics

extension DatabaseManager {

    /// Returns statistics about the database contents.
    public func statistics() throws -> DatabaseStatistics {
        let db = try writer()
        return try db.read { db in
            let photoCount = try Photo.fetchCount(db)
            let groupCount = try DuplicateGroup.fetchCount(db)
            let memberCount = try GroupMember.fetchCount(db)
            let deletionCount = try DeletionLogEntry.fetchCount(db)

            return DatabaseStatistics(
                photoCount: photoCount,
                duplicateGroupCount: groupCount,
                groupMemberCount: memberCount,
                deletionLogCount: deletionCount
            )
        }
    }

    /// Returns the total count of photos deleted (all-time).
    /// - Returns: Total number of deletion log entries
    public func fetchTotalDeletionCount() throws -> Int {
        let db = try writer()
        return try db.read { db in
            try DeletionLogEntry.fetchCount(db)
        }
    }

    /// Returns the total bytes of all deleted photos (all-time).
    /// - Returns: Total file size of all deletion log entries
    public func fetchTotalDeletionBytes() throws -> Int64 {
        let db = try writer()
        return try db.read { db in
            let sql = "SELECT COALESCE(SUM(fileSize), 0) FROM deletion_log"
            return try Int64.fetchOne(db, sql: sql) ?? 0
        }
    }
}

// MARK: - Database Statistics

/// Statistics about the database contents.
public struct DatabaseStatistics: Equatable {
    /// Number of indexed photos.
    public let photoCount: Int

    /// Number of duplicate groups.
    public let duplicateGroupCount: Int

    /// Total number of group members.
    public let groupMemberCount: Int

    /// Number of deletion log entries.
    public let deletionLogCount: Int

    public init(
        photoCount: Int,
        duplicateGroupCount: Int,
        groupMemberCount: Int,
        deletionLogCount: Int
    ) {
        self.photoCount = photoCount
        self.duplicateGroupCount = duplicateGroupCount
        self.groupMemberCount = groupMemberCount
        self.deletionLogCount = deletionLogCount
    }
}

// MARK: - Protected Photos Operations

extension DatabaseManager {

    /// Saves photo IDs to the protected_photos table.
    /// - Parameter photoIds: The photo IDs to protect.
    public func saveProtectedPhotos(_ photoIds: [String]) throws {
        guard !photoIds.isEmpty else { return }
        let db = try writer()
        try db.write { db in
            let now = Date()
            for photoId in photoIds {
                try db.execute(
                    sql: """
                        INSERT OR REPLACE INTO protected_photos (photoId, protectedAt)
                        VALUES (?, ?)
                    """,
                    arguments: [photoId, now]
                )
            }
        }
    }

    /// Removes photo IDs from the protected_photos table.
    /// - Parameter photoIds: The photo IDs to unprotect.
    public func removeProtectedPhotos(_ photoIds: [String]) throws {
        guard !photoIds.isEmpty else { return }
        let db = try writer()
        try db.write { db in
            let placeholders = photoIds.map { _ in "?" }.joined(separator: ", ")
            try db.execute(
                sql: "DELETE FROM protected_photos WHERE photoId IN (\(placeholders))",
                arguments: StatementArguments(photoIds)
            )
        }
    }

    /// Fetches all protected photo IDs.
    /// - Returns: A set of protected photo IDs.
    public func fetchProtectedPhotoIds() throws -> Set<String> {
        let db = try writer()
        return try db.read { db in
            let ids = try String.fetchAll(db, sql: "SELECT photoId FROM protected_photos")
            return Set(ids)
        }
    }

    /// Checks if a photo is protected.
    /// - Parameter photoId: The photo ID to check.
    /// - Returns: True if the photo is protected, false otherwise.
    public func isPhotoProtected(_ photoId: String) throws -> Bool {
        let db = try writer()
        return try db.read { db in
            let count = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM protected_photos WHERE photoId = ?",
                arguments: [photoId]
            )
            return (count ?? 0) > 0
        }
    }

    /// Returns the count of protected photos.
    /// - Returns: The number of protected photos.
    public func fetchProtectedPhotoCount() throws -> Int {
        let db = try writer()
        return try db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM protected_photos") ?? 0
        }
    }
}

// MARK: - Group Protection and Selection Operations

extension DatabaseManager {

    /// Updates the protection status for a duplicate group.
    /// - Parameters:
    ///   - groupId: The group's ID.
    ///   - status: The new protection status.
    public func updateGroupProtectionStatus(groupId: Int64, status: ProtectionStatus) throws {
        let db = try writer()
        try db.write { db in
            guard try DuplicateGroup.fetchOne(db, key: groupId) != nil else {
                throw DatabaseError.groupNotFound(groupId)
            }
            try db.execute(
                sql: "UPDATE duplicate_groups SET protectionStatus = ? WHERE groupId = ?",
                arguments: [status.rawValue, groupId]
            )
        }
    }

    /// Updates the selected photo IDs for a duplicate group.
    /// - Parameters:
    ///   - groupId: The group's ID.
    ///   - photoIds: The selected photo IDs (stored as JSON array).
    public func updateGroupSelectedPhotos(groupId: Int64, photoIds: [String]?) throws {
        let db = try writer()
        try db.write { db in
            guard try DuplicateGroup.fetchOne(db, key: groupId) != nil else {
                throw DatabaseError.groupNotFound(groupId)
            }

            let jsonValue: String?
            if let ids = photoIds {
                let encoder = JSONEncoder()
                let data = try encoder.encode(ids)
                jsonValue = String(data: data, encoding: .utf8)
            } else {
                jsonValue = nil
            }

            try db.execute(
                sql: "UPDATE duplicate_groups SET selectedPhotoIds = ? WHERE groupId = ?",
                arguments: [jsonValue, groupId]
            )
        }
    }

    /// Fetches the selected photo IDs for a duplicate group.
    /// - Parameter groupId: The group's ID.
    /// - Returns: The selected photo IDs, or nil if not set.
    public func fetchGroupSelectedPhotos(groupId: Int64) throws -> [String]? {
        let db = try writer()
        return try db.read { db in
            let jsonString: String? = try String.fetchOne(
                db,
                sql: "SELECT selectedPhotoIds FROM duplicate_groups WHERE groupId = ?",
                arguments: [groupId]
            )

            guard let json = jsonString,
                  let data = json.data(using: .utf8) else { return nil }

            let decoder = JSONDecoder()
            return try? decoder.decode([String].self, from: data)
        }
    }

    /// Updates the review status for a duplicate group.
    /// - Parameters:
    ///   - groupId: The group's ID.
    ///   - reviewStatus: The new review status ('unreviewed', 'skipped', 'reviewed').
    public func updateGroupReviewStatus(groupId: Int64, reviewStatus: String) throws {
        let db = try writer()
        try db.write { db in
            guard try DuplicateGroup.fetchOne(db, key: groupId) != nil else {
                throw DatabaseError.groupNotFound(groupId)
            }
            try db.execute(
                sql: "UPDATE duplicate_groups SET reviewStatus = ? WHERE groupId = ?",
                arguments: [reviewStatus, groupId]
            )
        }
    }

    /// Fetches the review status for a duplicate group.
    /// - Parameter groupId: The group's ID.
    /// - Returns: The review status string, or 'unreviewed' if not set.
    public func fetchGroupReviewStatus(groupId: Int64) throws -> String {
        let db = try writer()
        return try db.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT reviewStatus FROM duplicate_groups WHERE groupId = ?",
                arguments: [groupId]
            ) ?? "unreviewed"
        }
    }

    /// Fetches all protected duplicate groups.
    /// - Returns: An array of duplicate groups with protected status.
    public func fetchProtectedDuplicateGroups() throws -> [DuplicateGroup] {
        let db = try writer()
        return try db.read { db in
            var groups = try DuplicateGroup
                .filter(DuplicateGroup.Columns.protectionStatus == ProtectionStatus.protected.rawValue)
                .fetchAll(db)

            // Load members for each group
            for i in groups.indices {
                let members = try GroupMember
                    .filter(GroupMember.Columns.groupId == groups[i].groupId)
                    .fetchAll(db)
                groups[i].members = members
            }

            return groups
        }
    }

    /// Returns the count of protected duplicate groups.
    /// - Returns: The number of protected groups.
    public func fetchProtectedGroupCount() throws -> Int {
        let db = try writer()
        return try db.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM duplicate_groups WHERE protectionStatus = ?",
                arguments: [ProtectionStatus.protected.rawValue]
            ) ?? 0
        }
    }
}
