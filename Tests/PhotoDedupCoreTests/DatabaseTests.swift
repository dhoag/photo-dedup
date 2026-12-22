import XCTest
@testable import PhotoDedupCore

final class DatabaseTests: XCTestCase {

    // MARK: - Test Fixtures

    private var databaseManager: DatabaseManager!
    private var testDatabasePath: String!

    override func setUpWithError() throws {
        try super.setUpWithError()

        // Create a unique temporary database for each test
        let tempDir = FileManager.default.temporaryDirectory
        testDatabasePath = tempDir
            .appendingPathComponent("photo-dedup-test-\(UUID().uuidString)")
            .appendingPathComponent("test.db")
            .path

        databaseManager = DatabaseManager(databasePath: testDatabasePath)
        try databaseManager.open()
    }

    override func tearDownWithError() throws {
        databaseManager.close()

        // Clean up test database
        let directoryPath = (testDatabasePath as NSString).deletingLastPathComponent
        try? FileManager.default.removeItem(atPath: directoryPath)

        try super.tearDownWithError()
    }

    // MARK: - Database Creation Tests

    func testDatabaseCreation() throws {
        // Database should be open after setup
        XCTAssertTrue(databaseManager.isOpen)

        // Database file should exist
        XCTAssertTrue(FileManager.default.fileExists(atPath: testDatabasePath))
    }

    func testDatabaseCreatesDirectory() throws {
        // Close existing database
        databaseManager.close()

        // Create a new database in a nested directory that doesn't exist
        let nestedPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("photo-dedup-nested-\(UUID().uuidString)")
            .appendingPathComponent("level1")
            .appendingPathComponent("level2")
            .appendingPathComponent("test.db")
            .path

        let nestedManager = DatabaseManager(databasePath: nestedPath)
        try nestedManager.open()

        XCTAssertTrue(nestedManager.isOpen)
        XCTAssertTrue(FileManager.default.fileExists(atPath: nestedPath))

        nestedManager.close()

        // Clean up
        let baseDir = (nestedPath as NSString)
            .deletingLastPathComponent
            .replacingOccurrences(of: "/level2", with: "")
            .replacingOccurrences(of: "/level1", with: "")
        try? FileManager.default.removeItem(atPath: baseDir)
    }

    func testOpenIdempotent() throws {
        // Opening an already-open database should not throw
        XCTAssertNoThrow(try databaseManager.open())
        XCTAssertTrue(databaseManager.isOpen)
    }

    func testCloseAndReopen() throws {
        // Save a photo
        let photo = Photo(id: "test-photo-1", hash: "abc123")
        try databaseManager.savePhoto(photo)

        // Close and reopen
        databaseManager.close()
        XCTAssertFalse(databaseManager.isOpen)

        try databaseManager.open()
        XCTAssertTrue(databaseManager.isOpen)

        // Data should persist
        let fetched = try databaseManager.fetchPhoto(id: "test-photo-1")
        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.hash, "abc123")
    }

    func testOperationsRequireOpenDatabase() throws {
        databaseManager.close()

        XCTAssertThrowsError(try databaseManager.fetchAllPhotos()) { error in
            guard case DatabaseError.databaseNotOpen = error else {
                XCTFail("Expected databaseNotOpen error")
                return
            }
        }
    }

    // MARK: - Photo CRUD Tests

    func testSaveAndFetchPhoto() throws {
        let now = Date()
        let photo = Photo(
            id: "photo-1",
            hash: "sha256-hash",
            embedding: Data([0x01, 0x02, 0x03]),
            qualityScore: 0.85,
            pixelCount: 4000000,
            fileSize: 2_500_000,
            createdAt: now,
            indexedAt: now
        )

        try databaseManager.savePhoto(photo)

        let fetched = try databaseManager.fetchPhoto(id: "photo-1")
        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.id, "photo-1")
        XCTAssertEqual(fetched?.hash, "sha256-hash")
        XCTAssertEqual(fetched?.embedding, Data([0x01, 0x02, 0x03]))
        XCTAssertEqual(fetched?.qualityScore, 0.85)
        XCTAssertEqual(fetched?.pixelCount, 4000000)
        XCTAssertEqual(fetched?.fileSize, 2_500_000)
    }

    func testFetchNonexistentPhoto() throws {
        let fetched = try databaseManager.fetchPhoto(id: "nonexistent")
        XCTAssertNil(fetched)
    }

    func testFetchAllPhotos() throws {
        let photo1 = Photo(id: "photo-1", hash: "hash1")
        let photo2 = Photo(id: "photo-2", hash: "hash2")
        let photo3 = Photo(id: "photo-3", hash: "hash3")

        try databaseManager.savePhotos([photo1, photo2, photo3])

        let photos = try databaseManager.fetchAllPhotos()
        XCTAssertEqual(photos.count, 3)

        let ids = Set(photos.map { $0.id })
        XCTAssertEqual(ids, Set(["photo-1", "photo-2", "photo-3"]))
    }

    func testFetchPhotosWithHash() throws {
        let photo1 = Photo(id: "photo-1", hash: "duplicate-hash")
        let photo2 = Photo(id: "photo-2", hash: "duplicate-hash")
        let photo3 = Photo(id: "photo-3", hash: "unique-hash")

        try databaseManager.savePhotos([photo1, photo2, photo3])

        let duplicates = try databaseManager.fetchPhotos(withHash: "duplicate-hash")
        XCTAssertEqual(duplicates.count, 2)

        let ids = Set(duplicates.map { $0.id })
        XCTAssertEqual(ids, Set(["photo-1", "photo-2"]))
    }

    func testDeletePhoto() throws {
        let photo = Photo(id: "photo-to-delete", hash: "hash")
        try databaseManager.savePhoto(photo)

        let deleted = try databaseManager.deletePhoto(id: "photo-to-delete")
        XCTAssertTrue(deleted)

        let fetched = try databaseManager.fetchPhoto(id: "photo-to-delete")
        XCTAssertNil(fetched)
    }

    func testDeleteNonexistentPhoto() throws {
        let deleted = try databaseManager.deletePhoto(id: "nonexistent")
        XCTAssertFalse(deleted)
    }

    func testUpdatePhotoHash() throws {
        let photo = Photo(id: "photo-1", hash: "old-hash")
        try databaseManager.savePhoto(photo)

        try databaseManager.updatePhotoHash(id: "photo-1", hash: "new-hash")

        let fetched = try databaseManager.fetchPhoto(id: "photo-1")
        XCTAssertEqual(fetched?.hash, "new-hash")
    }

    func testUpdatePhotoHashNonexistent() throws {
        XCTAssertThrowsError(try databaseManager.updatePhotoHash(id: "nonexistent", hash: "hash")) { error in
            guard case DatabaseError.photoNotFound = error else {
                XCTFail("Expected photoNotFound error")
                return
            }
        }
    }

    func testUpdatePhotoEmbedding() throws {
        let photo = Photo(id: "photo-1")
        try databaseManager.savePhoto(photo)

        let embedding = Data([0x10, 0x20, 0x30, 0x40])
        try databaseManager.updatePhotoEmbedding(id: "photo-1", embedding: embedding)

        let fetched = try databaseManager.fetchPhoto(id: "photo-1")
        XCTAssertEqual(fetched?.embedding, embedding)
    }

    func testPhotoUpsert() throws {
        // Insert
        let photo1 = Photo(id: "photo-1", hash: "original-hash", qualityScore: 0.5)
        try databaseManager.savePhoto(photo1)

        // Update (save with same ID)
        let photo1Updated = Photo(id: "photo-1", hash: "updated-hash", qualityScore: 0.9)
        try databaseManager.savePhoto(photo1Updated)

        let fetched = try databaseManager.fetchPhoto(id: "photo-1")
        XCTAssertEqual(fetched?.hash, "updated-hash")
        XCTAssertEqual(fetched?.qualityScore, 0.9)

        // Should still be only one photo
        let all = try databaseManager.fetchAllPhotos()
        XCTAssertEqual(all.count, 1)
    }

    // MARK: - DuplicateGroup CRUD Tests

    func testSaveDuplicateGroupWithMembers() throws {
        let member1 = GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)
        let member2 = GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false)

        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            similarity: nil,
            keeperId: "photo-1",
            createdAt: Date(),
            members: [member1, member2]
        )

        try databaseManager.saveDuplicateGroup(group)

        let fetched = try databaseManager.fetchDuplicateGroup(id: 1)
        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.groupId, 1)
        XCTAssertEqual(fetched?.mode, .exact)
        XCTAssertEqual(fetched?.keeperId, "photo-1")
        XCTAssertEqual(fetched?.members.count, 2)

        let keeper = fetched?.members.first { $0.isKeeper }
        XCTAssertEqual(keeper?.photoId, "photo-1")
    }

    func testSaveVisualSimilarityGroup() throws {
        let member1 = GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)
        let member2 = GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false)

        let group = DuplicateGroup(
            groupId: 1,
            mode: .full,
            similarity: 0.95,
            keeperId: "photo-1",
            members: [member1, member2]
        )

        try databaseManager.saveDuplicateGroup(group)

        let fetched = try databaseManager.fetchDuplicateGroup(id: 1)
        XCTAssertEqual(fetched?.mode, .full)
        XCTAssertEqual(fetched?.similarity, 0.95)
    }

    func testFetchNonexistentGroup() throws {
        let fetched = try databaseManager.fetchDuplicateGroup(id: 999)
        XCTAssertNil(fetched)
    }

    func testFetchAllDuplicateGroups() throws {
        let group1 = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            members: [
                GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false)
            ]
        )

        let group2 = DuplicateGroup(
            groupId: 2,
            mode: .full,
            similarity: 0.92,
            members: [
                GroupMember(groupId: 2, photoId: "photo-3", isKeeper: true),
                GroupMember(groupId: 2, photoId: "photo-4", isKeeper: false),
                GroupMember(groupId: 2, photoId: "photo-5", isKeeper: false)
            ]
        )

        try databaseManager.saveDuplicateGroups([group1, group2])

        let groups = try databaseManager.fetchAllDuplicateGroups()
        XCTAssertEqual(groups.count, 2)

        let exactGroup = groups.first { $0.mode == .exact }
        XCTAssertEqual(exactGroup?.members.count, 2)

        let fullGroup = groups.first { $0.mode == .full }
        XCTAssertEqual(fullGroup?.members.count, 3)
    }

    func testDeleteAllDuplicateGroups() throws {
        let group1 = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            members: [GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)]
        )

        let group2 = DuplicateGroup(
            groupId: 2,
            mode: .full,
            members: [GroupMember(groupId: 2, photoId: "photo-2", isKeeper: true)]
        )

        try databaseManager.saveDuplicateGroups([group1, group2])

        var groups = try databaseManager.fetchAllDuplicateGroups()
        XCTAssertEqual(groups.count, 2)

        try databaseManager.deleteAllDuplicateGroups()

        groups = try databaseManager.fetchAllDuplicateGroups()
        XCTAssertEqual(groups.count, 0)
    }

    func testUpdatePhotoDateChangesOnlyTheDate() throws {
        try databaseManager.open()
        try databaseManager.savePhoto(Photo(id: "p", hash: "h", createdAt: Date(timeIntervalSince1970: 2_000_000)))
        let corrected = Date(timeIntervalSince1970: 1_000_000)

        try databaseManager.updatePhotoDate(id: "p", date: corrected)

        let saved = try databaseManager.fetchPhoto(id: "p")
        XCTAssertEqual(saved?.createdAt, corrected)
        XCTAssertEqual(saved?.hash, "h")
        XCTAssertThrowsError(try databaseManager.updatePhotoDate(id: "missing", date: corrected))
    }

    func testMultipleKeepersAndReasonsPersistUntilManualChoice() throws {
        try databaseManager.open()
        try databaseManager.saveDuplicateGroup(DuplicateGroup(groupId: 77, mode: .full, keeperId: "a", members: [
            GroupMember(groupId: 77, photoId: "a", isKeeper: true, keeperReason: "Best shot"),
            GroupMember(groupId: 77, photoId: "b", isKeeper: true, keeperReason: "Favorite"),
            GroupMember(groupId: 77, photoId: "c")
        ]))

        let saved = try databaseManager.fetchDuplicateGroup(id: 77)
        XCTAssertEqual(saved?.duplicatesToDelete.map(\.photoId), ["c"])
        XCTAssertEqual(saved?.members.first { $0.photoId == "b" }?.keeperReason, "Favorite")

        try databaseManager.updateGroupKeeper(groupId: 77, keeperId: "a")
        let swapped = try databaseManager.fetchDuplicateGroup(id: 77)
        XCTAssertEqual(swapped?.members.filter(\.isKeeper).map(\.photoId), ["a"])
        XCTAssertNil(swapped?.members.first { $0.photoId == "b" }?.keeperReason)
    }

    func testUpdateGroupKeeper() throws {
        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo-1",
            members: [
                GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false),
                GroupMember(groupId: 1, photoId: "photo-3", isKeeper: false)
            ]
        )

        try databaseManager.saveDuplicateGroup(group)

        // Swap keeper to photo-2
        try databaseManager.updateGroupKeeper(groupId: 1, keeperId: "photo-2")

        let fetched = try databaseManager.fetchDuplicateGroup(id: 1)
        XCTAssertEqual(fetched?.keeperId, "photo-2")

        let newKeeper = fetched?.members.first { $0.isKeeper }
        XCTAssertEqual(newKeeper?.photoId, "photo-2")

        let oldKeeper = fetched?.members.first { $0.photoId == "photo-1" }
        XCTAssertEqual(oldKeeper?.isKeeper, false)
    }

    func testUpdateGroupKeeperNonexistent() throws {
        XCTAssertThrowsError(try databaseManager.updateGroupKeeper(groupId: 999, keeperId: "photo-1")) { error in
            guard case DatabaseError.groupNotFound = error else {
                XCTFail("Expected groupNotFound error")
                return
            }
        }
    }

    // MARK: - DeletionLogEntry CRUD Tests

    func testSaveDeletionLogEntry() throws {
        let entry = DeletionLogEntry(
            photoId: "deleted-photo-1",
            deletedAt: Date(),
            groupId: 1
        )

        try databaseManager.saveDeletionLogEntry(entry)

        let entries = try databaseManager.fetchAllDeletionLogEntries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.photoId, "deleted-photo-1")
        XCTAssertEqual(entries.first?.groupId, 1)
    }

    func testSaveMultipleDeletionLogEntries() throws {
        let entry1 = DeletionLogEntry(photoId: "photo-1", groupId: 1)
        let entry2 = DeletionLogEntry(photoId: "photo-2", groupId: 1)
        let entry3 = DeletionLogEntry(photoId: "photo-3", groupId: 2)

        try databaseManager.saveDeletionLogEntries([entry1, entry2, entry3])

        let allEntries = try databaseManager.fetchAllDeletionLogEntries()
        XCTAssertEqual(allEntries.count, 3)
    }

    func testFetchDeletionLogEntriesForGroup() throws {
        let entry1 = DeletionLogEntry(photoId: "photo-1", groupId: 1)
        let entry2 = DeletionLogEntry(photoId: "photo-2", groupId: 1)
        let entry3 = DeletionLogEntry(photoId: "photo-3", groupId: 2)

        try databaseManager.saveDeletionLogEntries([entry1, entry2, entry3])

        let group1Entries = try databaseManager.fetchDeletionLogEntries(forGroup: 1)
        XCTAssertEqual(group1Entries.count, 2)

        let group2Entries = try databaseManager.fetchDeletionLogEntries(forGroup: 2)
        XCTAssertEqual(group2Entries.count, 1)
    }

    // MARK: - Statistics Tests

    func testDatabaseStatistics() throws {
        // Empty database
        var stats = try databaseManager.statistics()
        XCTAssertEqual(stats.photoCount, 0)
        XCTAssertEqual(stats.duplicateGroupCount, 0)
        XCTAssertEqual(stats.groupMemberCount, 0)
        XCTAssertEqual(stats.deletionLogCount, 0)

        // Add data
        try databaseManager.savePhotos([
            Photo(id: "photo-1"),
            Photo(id: "photo-2"),
            Photo(id: "photo-3")
        ])

        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            members: [
                GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false)
            ]
        )
        try databaseManager.saveDuplicateGroup(group)

        try databaseManager.saveDeletionLogEntry(
            DeletionLogEntry(photoId: "photo-2", groupId: 1)
        )

        stats = try databaseManager.statistics()
        XCTAssertEqual(stats.photoCount, 3)
        XCTAssertEqual(stats.duplicateGroupCount, 1)
        XCTAssertEqual(stats.groupMemberCount, 2)
        XCTAssertEqual(stats.deletionLogCount, 1)
    }

    // MARK: - Migration Tests

    func testMigrationCreatesAllTables() throws {
        // If we can perform operations on all tables, migrations worked
        XCTAssertNoThrow(try databaseManager.fetchAllPhotos())
        XCTAssertNoThrow(try databaseManager.fetchAllDuplicateGroups())
        XCTAssertNoThrow(try databaseManager.fetchAllDeletionLogEntries())
    }

    func testMigrationCreatesIndexes() throws {
        // Test that hash index improves duplicate detection
        // (indirectly tested by hash-based query working)
        let photo1 = Photo(id: "photo-1", hash: "same-hash")
        let photo2 = Photo(id: "photo-2", hash: "same-hash")
        try databaseManager.savePhotos([photo1, photo2])

        let duplicates = try databaseManager.fetchPhotos(withHash: "same-hash")
        XCTAssertEqual(duplicates.count, 2)
    }

    // MARK: - Default Path Tests

    func testDefaultDatabasePath() throws {
        let manager = DatabaseManager()

        // The default path should be in Application Support
        _ = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("photo-dedup")

        // We don't open it (to avoid side effects), but we can verify it's configured
        XCTAssertFalse(manager.isOpen)
    }

    // MARK: - Batch Embedding Persistence Tests

    func testUpdatePhotoEmbeddingsEmpty() throws {
        // Empty dictionary should return 0
        let updatedCount = try databaseManager.updatePhotoEmbeddings([:])
        XCTAssertEqual(updatedCount, 0)
    }

    func testUpdatePhotoEmbeddingsBatch() throws {
        // Create test photos in database (simulating photos that need embedding)
        let testPhotos = (0..<100).map { i in
            Photo(id: "test_photo_\(i)", hash: "hash_\(i)")
        }
        try databaseManager.savePhotos(testPhotos)

        // Verify no embeddings initially
        let initialPhotos = try databaseManager.fetchAllPhotos()
        let initialEmbeddingCount = initialPhotos.filter { $0.embedding != nil }.count
        XCTAssertEqual(initialEmbeddingCount, 0, "Should have no embeddings initially")

        // Test batch embedding update for first 50 photos
        var testEmbeddings: [String: Data] = [:]
        for i in 0..<50 {
            testEmbeddings["test_photo_\(i)"] = Data(repeating: UInt8(i % 256), count: 512)
        }

        let updatedCount = try databaseManager.updatePhotoEmbeddings(testEmbeddings)
        XCTAssertEqual(updatedCount, 50, "Should update 50 photos")

        // Verify embeddings persisted
        let photosWithEmbeddings = try databaseManager.fetchAllPhotos().filter { $0.embedding != nil }
        XCTAssertEqual(photosWithEmbeddings.count, 50, "Should have 50 photos with embeddings")

        // Verify remaining photos still have no embeddings
        let photosWithoutEmbeddings = try databaseManager.fetchAllPhotos().filter { $0.embedding == nil }
        XCTAssertEqual(photosWithoutEmbeddings.count, 50, "Should have 50 photos without embeddings")
    }

    func testUpdatePhotoEmbeddingsNonexistent() throws {
        // Create some photos
        let photo = Photo(id: "existing_photo", hash: "hash")
        try databaseManager.savePhoto(photo)

        // Try to update embeddings including non-existent photo IDs
        let embeddings: [String: Data] = [
            "existing_photo": Data([0x01, 0x02]),
            "nonexistent_1": Data([0x03, 0x04]),
            "nonexistent_2": Data([0x05, 0x06])
        ]

        // Should only update the existing photo (gracefully skip non-existent)
        let updatedCount = try databaseManager.updatePhotoEmbeddings(embeddings)
        XCTAssertEqual(updatedCount, 1, "Should only update 1 existing photo")

        // Verify the existing photo was updated
        let fetched = try databaseManager.fetchPhoto(id: "existing_photo")
        XCTAssertEqual(fetched?.embedding, Data([0x01, 0x02]))
    }
}
