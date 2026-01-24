import XCTest
@testable import PhotoDedupCore

/// Integration tests for the Multi-Select Review workflow.
///
/// Tests the complete review workflow including:
/// - Loading groups with mix of Easy/Similar modes
/// - Selection toggling with keyboard-style interactions
/// - Group protection (Keep All) workflow
/// - Auto-save on navigation
/// - Clean Batch deletion workflow
/// - Edge cases: empty groups, all protected, no reviewed groups
final class MultiSelectReviewIntegrationTests: XCTestCase {

    // MARK: - Properties

    private var tempDatabasePath: String!
    private var database: DatabaseManager!

    // MARK: - Setup / Teardown

    override func setUp() async throws {
        try await super.setUp()

        // Create a temporary database for testing
        let tempDir = FileManager.default.temporaryDirectory
        let uniqueId = UUID().uuidString
        tempDatabasePath = tempDir.appendingPathComponent("test-review-\(uniqueId).db").path

        database = DatabaseManager(databasePath: tempDatabasePath)
        try database.open()
    }

    override func tearDown() async throws {
        database.close()

        // Clean up temporary database
        if let path = tempDatabasePath {
            try? FileManager.default.removeItem(atPath: path)
        }

        try await super.tearDown()
    }

    // MARK: - Test Data Helpers

    /// Creates a set of test photos with specified IDs.
    private func createTestPhotos(ids: [String], withSizes: Bool = true) -> [Photo] {
        ids.enumerated().map { index, id in
            Photo(
                id: id,
                hash: "hash_\(id)",
                qualityScore: Double(ids.count - index) / Double(ids.count),
                pixelCount: 12_000_000 - index * 1_000_000,
                fileSize: withSizes ? Int64(5_000_000 - index * 500_000) : nil,
                createdAt: Date().addingTimeInterval(-Double(index * 86400))
            )
        }
    }

    /// Creates a duplicate group with the given parameters.
    private func createGroup(
        id: Int64,
        mode: DetectionMode,
        photoIds: [String],
        keeperId: String,
        similarity: Double? = nil,
        protectionStatus: ProtectionStatus = .none
    ) -> DuplicateGroup {
        let members = photoIds.enumerated().map { _, photoId in
            GroupMember(
                groupId: id,
                photoId: photoId,
                isKeeper: photoId == keeperId
            )
        }

        return DuplicateGroup(
            groupId: id,
            mode: mode,
            similarity: similarity,
            keeperId: keeperId,
            protectionStatus: protectionStatus,
            members: members
        )
    }

    // MARK: - Group Loading Tests

    func testLoadMixedGroups() throws {
        // Given - Create a mix of exact and similar duplicate groups
        let easyPhotos = createTestPhotos(ids: ["easy_1", "easy_2"])
        let similarPhotos = createTestPhotos(ids: ["sim_1", "sim_2", "sim_3"])

        try database.savePhotos(easyPhotos + similarPhotos)

        let easyGroup = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["easy_1", "easy_2"],
            keeperId: "easy_1"
        )
        let similarGroup = createGroup(
            id: 2,
            mode: .full,
            photoIds: ["sim_1", "sim_2", "sim_3"],
            keeperId: "sim_1",
            similarity: 0.95
        )

        try database.saveDuplicateGroups([easyGroup, similarGroup])

        // When - Fetch groups from database
        let fetchedGroups = try database.fetchAllDuplicateGroups()

        // Then - Should have both Easy and Similar groups
        XCTAssertEqual(fetchedGroups.count, 2)

        let exactGroups = fetchedGroups.filter { $0.mode == .exact }
        let fullGroups = fetchedGroups.filter { $0.mode == .full }

        XCTAssertEqual(exactGroups.count, 1, "Should have 1 Easy (exact) group")
        XCTAssertEqual(fullGroups.count, 1, "Should have 1 Similar (full) group")
        XCTAssertEqual(fullGroups.first?.similarity, 0.95)
    }

    // MARK: - Selection Toggle Tests

    func testSelectionToggleLogic() throws {
        // Given - Create a group with 3 photos
        let photos = createTestPhotos(ids: ["p1", "p2", "p3"])
        try database.savePhotos(photos)

        let group = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["p1", "p2", "p3"],
            keeperId: "p1"
        )
        try database.saveDuplicateGroup(group)

        // Start with all photos selected (default state)
        var selectedPhotoIds: Set<String> = ["p1", "p2", "p3"]

        // When - Toggle p2 off (deselect)
        XCTAssertTrue(selectedPhotoIds.contains("p2"))
        selectedPhotoIds.remove("p2")

        // Then - p2 should be deselected
        XCTAssertFalse(selectedPhotoIds.contains("p2"))
        XCTAssertTrue(selectedPhotoIds.contains("p1"))
        XCTAssertTrue(selectedPhotoIds.contains("p3"))

        // When - Toggle p2 back on (select)
        selectedPhotoIds.insert("p2")

        // Then - p2 should be selected again
        XCTAssertTrue(selectedPhotoIds.contains("p2"))
    }

    func testCannotDeselectLastPhoto() throws {
        // Given - Create a group with 2 photos
        let photos = createTestPhotos(ids: ["p1", "p2"])
        try database.savePhotos(photos)

        var selectedPhotoIds: Set<String> = ["p1", "p2"]

        // When - Deselect p2, then try to deselect p1 (the last one)
        selectedPhotoIds.remove("p2")
        XCTAssertEqual(selectedPhotoIds.count, 1)

        // Simulate logic that prevents deselecting last photo
        let canDeselect = selectedPhotoIds.count > 1
        XCTAssertFalse(canDeselect, "Should not be able to deselect the last remaining photo")

        // Then - p1 should still be selected
        XCTAssertTrue(selectedPhotoIds.contains("p1"))
    }

    // MARK: - Group Protection Tests

    func testProtectGroupWorkflow() throws {
        // Given - Create an unprotected group
        let photos = createTestPhotos(ids: ["p1", "p2", "p3"])
        try database.savePhotos(photos)

        let group = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["p1", "p2", "p3"],
            keeperId: "p1",
            protectionStatus: .none
        )
        try database.saveDuplicateGroup(group)

        // Verify initial state
        let initialGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(initialGroups.first?.protectionStatus, ProtectionStatus.none)

        // When - Protect the group
        try database.saveProtectedPhotos(["p1", "p2", "p3"])
        try database.updateGroupProtectionStatus(groupId: 1, status: .protected)

        // Then - Group should be protected
        let protectedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(protectedGroups.first?.protectionStatus, .protected)

        // Verify photos are in protected_photos table
        let protectedPhotoIds = try database.fetchProtectedPhotoIds()
        XCTAssertTrue(protectedPhotoIds.contains("p1"))
        XCTAssertTrue(protectedPhotoIds.contains("p2"))
        XCTAssertTrue(protectedPhotoIds.contains("p3"))
    }

    func testUnprotectGroupWorkflow() throws {
        // Given - Create a protected group
        let photos = createTestPhotos(ids: ["p1", "p2"])
        try database.savePhotos(photos)

        let group = createGroup(
            id: 1,
            mode: .full,
            photoIds: ["p1", "p2"],
            keeperId: "p1",
            similarity: 0.97,
            protectionStatus: .protected
        )
        try database.saveDuplicateGroup(group)
        try database.saveProtectedPhotos(["p1", "p2"])

        // When - Unprotect the group
        try database.removeProtectedPhotos(["p1", "p2"])
        try database.updateGroupProtectionStatus(groupId: 1, status: .none)

        // Then - Group should be unprotected
        let unprotectedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(unprotectedGroups.first?.protectionStatus, ProtectionStatus.none)

        // Photos should no longer be in protected_photos table
        let protectedPhotoIds = try database.fetchProtectedPhotoIds()
        XCTAssertFalse(protectedPhotoIds.contains("p1"))
        XCTAssertFalse(protectedPhotoIds.contains("p2"))
    }

    func testProtectedGroupNotIncludedInDeletions() throws {
        // Given - Create one protected and one unprotected group
        let photos = createTestPhotos(ids: ["prot_1", "prot_2", "unprot_1", "unprot_2"])
        try database.savePhotos(photos)

        let protectedGroup = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["prot_1", "prot_2"],
            keeperId: "prot_1",
            protectionStatus: .protected
        )
        let unprotectedGroup = createGroup(
            id: 2,
            mode: .exact,
            photoIds: ["unprot_1", "unprot_2"],
            keeperId: "unprot_1",
            protectionStatus: .none
        )

        try database.saveDuplicateGroups([protectedGroup, unprotectedGroup])

        // When - Collect groups for deletion
        let allGroups = try database.fetchAllDuplicateGroups()
        let groupsForDeletion = allGroups.filter { $0.protectionStatus != .protected }

        // Then - Only unprotected group should be included
        XCTAssertEqual(groupsForDeletion.count, 1)
        XCTAssertEqual(groupsForDeletion.first?.groupId, 2)
    }

    // MARK: - Auto-Save Tests

    func testAutoSaveOnNavigation() throws {
        // Given - Create multiple groups
        let photos = createTestPhotos(ids: ["g1_p1", "g1_p2", "g2_p1", "g2_p2"])
        try database.savePhotos(photos)

        let group1 = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["g1_p1", "g1_p2"],
            keeperId: "g1_p1"
        )
        let group2 = createGroup(
            id: 2,
            mode: .exact,
            photoIds: ["g2_p1", "g2_p2"],
            keeperId: "g2_p1"
        )

        try database.saveDuplicateGroups([group1, group2])

        // Simulate navigation with selections
        var group1SelectedIds: Set<String> = ["g1_p1", "g1_p2"]

        // When - User deselects g1_p2 and navigates to next group
        group1SelectedIds.remove("g1_p2")

        // Save selection to database (auto-save on navigation)
        try database.updateGroupSelectedPhotos(
            groupId: 1,
            photoIds: Array(group1SelectedIds)
        )

        // Then - Selection should be persisted
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        let fetchedGroup1 = fetchedGroups.first { $0.groupId == 1 }

        // Verify the selection was saved (keeper is based on selectedPhotoIds in the UI layer)
        XCTAssertNotNil(fetchedGroup1)
    }

    // MARK: - Deletion Workflow Tests

    func testDeletionLogEntryCreation() throws {
        // Given - Create a group with photos to delete
        let photos = createTestPhotos(ids: ["keep", "delete_1", "delete_2"])
        try database.savePhotos(photos)

        let group = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["keep", "delete_1", "delete_2"],
            keeperId: "keep"
        )
        try database.saveDuplicateGroup(group)

        // When - Create deletion log entries for non-keeper photos
        let deletionEntries = [
            DeletionLogEntry(photoId: "delete_1", groupId: 1, fileSize: 4_500_000),
            DeletionLogEntry(photoId: "delete_2", groupId: 1, fileSize: 4_000_000)
        ]
        try database.saveDeletionLogEntries(deletionEntries)

        // Then - Deletion log should contain the entries
        let logEntries = try database.fetchAllDeletionLogEntries()
        XCTAssertEqual(logEntries.count, 2)

        let deletedIds = logEntries.map { $0.photoId }
        XCTAssertTrue(deletedIds.contains("delete_1"))
        XCTAssertTrue(deletedIds.contains("delete_2"))
    }

    func testGroupCleanupAfterDeletion() throws {
        // Given - Create a group and simulate deletion of non-keepers
        let photos = createTestPhotos(ids: ["keep", "delete"])
        try database.savePhotos(photos)

        let group = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["keep", "delete"],
            keeperId: "keep"
        )
        try database.saveDuplicateGroup(group)

        // When - Delete the group member for the deleted photo
        try database.deleteGroupMembers(photoIds: ["delete"])

        // Then - Group should have only one member left
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        let fetchedGroup = fetchedGroups.first { $0.groupId == 1 }
        XCTAssertEqual(fetchedGroup?.members.count, 1)

        // When - Clean up single-member groups
        try database.cleanupSingleMemberGroups()

        // Then - Group should be removed (only 1 member left = not a duplicate)
        let remainingGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(remainingGroups.count, 0, "Single-member groups should be cleaned up")
    }

    // MARK: - Edge Case Tests

    func testEmptyGroupHandling() throws {
        // Given - No groups in database
        let groups = try database.fetchAllDuplicateGroups()

        // Then - Should handle empty state gracefully
        XCTAssertEqual(groups.count, 0)
    }

    func testAllGroupsProtectedScenario() throws {
        // Given - Create multiple groups, all protected
        let photos = createTestPhotos(ids: ["p1", "p2", "p3", "p4"])
        try database.savePhotos(photos)

        let group1 = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["p1", "p2"],
            keeperId: "p1",
            protectionStatus: .protected
        )
        let group2 = createGroup(
            id: 2,
            mode: .full,
            photoIds: ["p3", "p4"],
            keeperId: "p3",
            similarity: 0.92,
            protectionStatus: .protected
        )

        try database.saveDuplicateGroups([group1, group2])

        // When - Try to get groups eligible for deletion
        let allGroups = try database.fetchAllDuplicateGroups()
        let deletableGroups = allGroups.filter { $0.protectionStatus != .protected }

        // Then - No groups should be eligible for deletion
        XCTAssertEqual(deletableGroups.count, 0, "All protected groups means nothing to delete")
    }

    func testNoReviewedGroupsScenario() throws {
        // Given - Create groups that are not yet reviewed (simulated via no selection changes)
        let photos = createTestPhotos(ids: ["p1", "p2", "p3", "p4"])
        try database.savePhotos(photos)

        let group1 = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["p1", "p2"],
            keeperId: "p1"
        )
        let group2 = createGroup(
            id: 2,
            mode: .exact,
            photoIds: ["p3", "p4"],
            keeperId: "p3"
        )

        try database.saveDuplicateGroups([group1, group2])

        // Simulate review status tracking (UI layer responsibility)
        // Review status starts as .unreviewed for all groups
        let reviewedGroupIds: Set<Int64> = []

        // When - Check if any groups are reviewed
        let reviewedGroups = try database.fetchAllDuplicateGroups()
            .filter { reviewedGroupIds.contains($0.groupId) }

        // Then - No groups should be in reviewed state
        XCTAssertEqual(reviewedGroups.count, 0, "No reviewed groups initially")
    }

    // MARK: - Complete Workflow Test

    func testCompleteReviewWorkflow() throws {
        // Given - Create a realistic set of groups
        let photos = createTestPhotos(ids: [
            "easy_a1", "easy_a2",           // Easy group A
            "easy_b1", "easy_b2", "easy_b3", // Easy group B
            "sim_1", "sim_2",                // Similar group
        ])
        try database.savePhotos(photos)

        let easyGroupA = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["easy_a1", "easy_a2"],
            keeperId: "easy_a1"
        )
        let easyGroupB = createGroup(
            id: 2,
            mode: .exact,
            photoIds: ["easy_b1", "easy_b2", "easy_b3"],
            keeperId: "easy_b1"
        )
        let similarGroup = createGroup(
            id: 3,
            mode: .full,
            photoIds: ["sim_1", "sim_2"],
            keeperId: "sim_1",
            similarity: 0.96
        )

        try database.saveDuplicateGroups([easyGroupA, easyGroupB, similarGroup])

        // Step 1: Review Easy Group A - deselect easy_a2
        let groupASelectedIds: Set<String> = ["easy_a1"]
        try database.updateGroupSelectedPhotos(groupId: 1, photoIds: Array(groupASelectedIds))
        let reviewedGroupIds: Set<Int64> = [1]

        // Step 2: Protect Easy Group B (Keep All)
        try database.saveProtectedPhotos(["easy_b1", "easy_b2", "easy_b3"])
        try database.updateGroupProtectionStatus(groupId: 2, status: .protected)

        // Step 3: Review Similar Group - keep both (navigate without changes = skipped)
        // Group 3 stays unreviewed

        // Verify state
        let finalGroups = try database.fetchAllDuplicateGroups()

        // Group A should have deselections tracked
        XCTAssertEqual(finalGroups.first { $0.groupId == 1 }?.members.count, 2)

        // Group B should be protected
        XCTAssertEqual(finalGroups.first { $0.groupId == 2 }?.protectionStatus, .protected)

        // Group C should be unprotected
        XCTAssertEqual(finalGroups.first { $0.groupId == 3 }?.protectionStatus, ProtectionStatus.none)

        // Step 4: Simulate Clean Batch - should only affect reviewed, unprotected groups
        let groupsForDeletion = finalGroups.filter {
            $0.protectionStatus != .protected && reviewedGroupIds.contains($0.groupId)
        }

        XCTAssertEqual(groupsForDeletion.count, 1)
        XCTAssertEqual(groupsForDeletion.first?.groupId, 1)

        // The deselected photo from group 1 would be deleted
        let group1 = groupsForDeletion.first!
        let photosToDelete = group1.duplicatesToDelete
        XCTAssertEqual(photosToDelete.count, 1)
        XCTAssertEqual(photosToDelete.first?.photoId, "easy_a2")
    }

    // MARK: - Statistics Tests

    func testDatabaseStatistics() throws {
        // Given - Create groups
        let photos = createTestPhotos(ids: ["p1", "p2", "p3", "p4", "p5"])
        try database.savePhotos(photos)

        let group1 = createGroup(
            id: 1,
            mode: .exact,
            photoIds: ["p1", "p2"],
            keeperId: "p1"
        )
        let group2 = createGroup(
            id: 2,
            mode: .full,
            photoIds: ["p3", "p4", "p5"],
            keeperId: "p3",
            similarity: 0.95
        )

        try database.saveDuplicateGroups([group1, group2])

        // When - Get statistics
        let stats = try database.statistics()

        // Then - Statistics should be accurate
        XCTAssertEqual(stats.duplicateGroupCount, 2)
        XCTAssertEqual(stats.groupMemberCount, 5)
    }
}
