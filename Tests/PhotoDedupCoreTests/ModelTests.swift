/// ModelTests.swift
/// Unit tests for PhotoDedupCore model types
///
/// Tests cover:
/// - Model initialization with various parameter combinations
/// - Codable round-trip encoding/decoding
/// - Computed properties and derived values
/// - Edge cases and boundary conditions

import XCTest
@testable import PhotoDedupCore

final class ModelTests: XCTestCase {

    // MARK: - DetectionMode Tests

    func testDetectionModeRawValues() {
        XCTAssertEqual(DetectionMode.exact.rawValue, "exact")
        XCTAssertEqual(DetectionMode.full.rawValue, "full")
    }

    func testDetectionModeCaseIterable() {
        let allCases = DetectionMode.allCases
        XCTAssertEqual(allCases.count, 2)
        XCTAssertTrue(allCases.contains(.exact))
        XCTAssertTrue(allCases.contains(.full))
    }

    func testDetectionModeCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for mode in DetectionMode.allCases {
            let data = try encoder.encode(mode)
            let decoded = try decoder.decode(DetectionMode.self, from: data)
            XCTAssertEqual(mode, decoded)
        }
    }

    // MARK: - ReviewAction Tests

    func testReviewActionRawValues() {
        XCTAssertEqual(ReviewAction.confirm.rawValue, "confirm")
        XCTAssertEqual(ReviewAction.swap.rawValue, "swap")
        XCTAssertEqual(ReviewAction.skip.rawValue, "skip")
    }

    func testReviewActionCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let actions: [ReviewAction] = [.confirm, .swap, .skip]
        for action in actions {
            let data = try encoder.encode(action)
            let decoded = try decoder.decode(ReviewAction.self, from: data)
            XCTAssertEqual(action, decoded)
        }
    }

    // MARK: - Photo Tests

    func testPhotoInitialization() {
        let photo = Photo(
            id: "test-photo-1",
            hash: "abc123hash",
            embedding: Data([0x01, 0x02, 0x03]),
            qualityScore: 0.85,
            pixelCount: 12000000,
            fileSize: 5_000_000,
            createdAt: Date(timeIntervalSince1970: 1000),
            indexedAt: Date(timeIntervalSince1970: 2000)
        )

        XCTAssertEqual(photo.id, "test-photo-1")
        XCTAssertEqual(photo.hash, "abc123hash")
        XCTAssertEqual(photo.embedding, Data([0x01, 0x02, 0x03]))
        XCTAssertEqual(photo.qualityScore, 0.85)
        XCTAssertEqual(photo.pixelCount, 12000000)
        XCTAssertEqual(photo.fileSize, 5_000_000)
        XCTAssertEqual(photo.createdAt, Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(photo.indexedAt, Date(timeIntervalSince1970: 2000))
    }

    func testPhotoInitializationWithOptionalFields() {
        let photo = Photo(
            id: "test-photo-2",
            hash: nil,
            embedding: nil,
            qualityScore: nil,
            pixelCount: nil,
            fileSize: nil,
            createdAt: nil,
            indexedAt: nil
        )

        XCTAssertEqual(photo.id, "test-photo-2")
        XCTAssertNil(photo.hash)
        XCTAssertNil(photo.embedding)
        XCTAssertNil(photo.qualityScore)
        XCTAssertNil(photo.pixelCount)
        XCTAssertNil(photo.fileSize)
        XCTAssertNil(photo.createdAt)
        XCTAssertNil(photo.indexedAt)
    }

    func testPhotoCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let photo = Photo(
            id: "test-photo-1",
            hash: "abc123hash",
            embedding: Data([0x01, 0x02, 0x03]),
            qualityScore: 0.85,
            pixelCount: 12000000,
            fileSize: 5_000_000,
            createdAt: Date(timeIntervalSince1970: 1000),
            indexedAt: Date(timeIntervalSince1970: 2000)
        )

        let data = try encoder.encode(photo)
        let decoded = try decoder.decode(Photo.self, from: data)

        XCTAssertEqual(photo, decoded)
    }

    func testPhotoCodableRoundTripWithNilFields() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let photo = Photo(id: "minimal-photo")

        let data = try encoder.encode(photo)
        let decoded = try decoder.decode(Photo.self, from: data)

        XCTAssertEqual(photo.id, decoded.id)
        XCTAssertNil(decoded.hash)
        XCTAssertNil(decoded.embedding)
    }

    func testPhotoEquatable() {
        let photo1 = Photo(id: "photo-1", hash: "hash1")
        let photo2 = Photo(id: "photo-1", hash: "hash1")
        let photo3 = Photo(id: "photo-2", hash: "hash1")

        XCTAssertEqual(photo1, photo2)
        XCTAssertNotEqual(photo1, photo3)
    }

    func testPhotoIdentifiable() {
        let photo = Photo(id: "unique-id")
        XCTAssertEqual(photo.id, "unique-id")
    }

    func testPhotoHashable() {
        let photo1 = Photo(id: "photo-1", hash: "hash1")
        let photo2 = Photo(id: "photo-1", hash: "hash1")

        var set: Set<Photo> = []
        set.insert(photo1)
        set.insert(photo2)

        XCTAssertEqual(set.count, 1)
    }

    // MARK: - GroupMember Tests

    func testGroupMemberInitialization() {
        let member = GroupMember(groupId: 42, photoId: "photo-1", isKeeper: true)

        XCTAssertEqual(member.groupId, 42)
        XCTAssertEqual(member.photoId, "photo-1")
        XCTAssertTrue(member.isKeeper)
    }

    func testGroupMemberDefaultIsKeeper() {
        let member = GroupMember(groupId: 1, photoId: "photo-1")

        XCTAssertFalse(member.isKeeper)
    }

    func testGroupMemberCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let member = GroupMember(groupId: 42, photoId: "photo-1", isKeeper: true)

        let data = try encoder.encode(member)
        let decoded = try decoder.decode(GroupMember.self, from: data)

        XCTAssertEqual(member, decoded)
    }

    func testGroupMemberEquatable() {
        let member1 = GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)
        let member2 = GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)
        let member3 = GroupMember(groupId: 1, photoId: "photo-2", isKeeper: true)

        XCTAssertEqual(member1, member2)
        XCTAssertNotEqual(member1, member3)
    }

    func testGroupMemberHashable() {
        let member1 = GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)
        let member2 = GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true)

        var set: Set<GroupMember> = []
        set.insert(member1)
        set.insert(member2)

        XCTAssertEqual(set.count, 1)
    }

    // MARK: - DuplicateGroup Tests

    func testDuplicateGroupInitialization() {
        let members = [
            GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true),
            GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false),
            GroupMember(groupId: 1, photoId: "photo-3", isKeeper: false)
        ]

        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            similarity: 1.0,
            keeperId: "photo-1",
            createdAt: Date(timeIntervalSince1970: 1000),
            members: members
        )

        XCTAssertEqual(group.groupId, 1)
        XCTAssertEqual(group.mode, .exact)
        XCTAssertEqual(group.similarity, 1.0)
        XCTAssertEqual(group.keeperId, "photo-1")
        XCTAssertEqual(group.createdAt, Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(group.members.count, 3)
    }

    func testDuplicateGroupIdentifiable() {
        let group = DuplicateGroup(groupId: 42, mode: .exact)
        XCTAssertEqual(group.id, 42)
    }

    func testDuplicateGroupDuplicatesToDelete() {
        let members = [
            GroupMember(groupId: 1, photoId: "keeper-photo", isKeeper: true),
            GroupMember(groupId: 1, photoId: "duplicate-1", isKeeper: false),
            GroupMember(groupId: 1, photoId: "duplicate-2", isKeeper: false)
        ]

        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "keeper-photo",
            members: members
        )

        let toDelete = group.duplicatesToDelete
        XCTAssertEqual(toDelete.count, 2)
        XCTAssertTrue(toDelete.contains { $0.photoId == "duplicate-1" })
        XCTAssertTrue(toDelete.contains { $0.photoId == "duplicate-2" })
        XCTAssertFalse(toDelete.contains { $0.photoId == "keeper-photo" })
    }

    func testDuplicateGroupKeeper() {
        let members = [
            GroupMember(groupId: 1, photoId: "keeper-photo", isKeeper: true),
            GroupMember(groupId: 1, photoId: "duplicate-1", isKeeper: false)
        ]

        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "keeper-photo",
            members: members
        )

        let keeper = group.keeper
        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.photoId, "keeper-photo")
        XCTAssertTrue(keeper?.isKeeper ?? false)
    }

    func testDuplicateGroupKeeperWhenNoneMarked() {
        let members = [
            GroupMember(groupId: 1, photoId: "photo-1", isKeeper: false),
            GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false)
        ]

        let group = DuplicateGroup(groupId: 1, mode: .exact, members: members)
        XCTAssertNil(group.keeper)
    }

    func testDuplicateGroupEstimatedSavings() {
        let members = [
            GroupMember(groupId: 1, photoId: "keeper", isKeeper: true),
            GroupMember(groupId: 1, photoId: "dup-1", isKeeper: false),
            GroupMember(groupId: 1, photoId: "dup-2", isKeeper: false)
        ]

        let photos: [String: Photo] = [
            "keeper": Photo(id: "keeper", fileSize: 5_000_000),
            "dup-1": Photo(id: "dup-1", fileSize: 4_500_000),
            "dup-2": Photo(id: "dup-2", fileSize: 4_000_000)
        ]

        let group = DuplicateGroup(groupId: 1, mode: .exact, members: members)
        let savings = group.estimatedSavings(photos: photos)

        XCTAssertEqual(savings, 8_500_000) // 4.5M + 4M = 8.5M
    }

    func testDuplicateGroupCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let members = [
            GroupMember(groupId: 1, photoId: "photo-1", isKeeper: true),
            GroupMember(groupId: 1, photoId: "photo-2", isKeeper: false)
        ]

        let group = DuplicateGroup(
            groupId: 1,
            mode: .full,
            similarity: 0.95,
            keeperId: "photo-1",
            createdAt: Date(timeIntervalSince1970: 1000),
            members: members
        )

        let data = try encoder.encode(group)
        let decoded = try decoder.decode(DuplicateGroup.self, from: data)

        XCTAssertEqual(group.groupId, decoded.groupId)
        XCTAssertEqual(group.mode, decoded.mode)
        XCTAssertEqual(group.similarity, decoded.similarity)
        XCTAssertEqual(group.keeperId, decoded.keeperId)
        XCTAssertEqual(group.createdAt, decoded.createdAt)
        XCTAssertEqual(group.members.count, decoded.members.count)
    }

    func testDuplicateGroupWithEmptyMembers() {
        let group = DuplicateGroup(groupId: 1, mode: .exact, members: [])

        XCTAssertEqual(group.duplicatesToDelete.count, 0)
        XCTAssertNil(group.keeper)
    }

    // MARK: - DeletionLogEntry Tests

    func testDeletionLogEntryInitialization() {
        let now = Date()
        let entry = DeletionLogEntry(photoId: "deleted-photo", deletedAt: now, groupId: 42)

        XCTAssertEqual(entry.photoId, "deleted-photo")
        XCTAssertEqual(entry.deletedAt, now)
        XCTAssertEqual(entry.groupId, 42)
    }

    func testDeletionLogEntryDefaultDate() {
        let beforeCreation = Date()
        let entry = DeletionLogEntry(photoId: "photo", groupId: 1)
        let afterCreation = Date()

        XCTAssertGreaterThanOrEqual(entry.deletedAt, beforeCreation)
        XCTAssertLessThanOrEqual(entry.deletedAt, afterCreation)
    }

    func testDeletionLogEntryCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let entry = DeletionLogEntry(
            photoId: "deleted-photo",
            deletedAt: Date(timeIntervalSince1970: 1000),
            groupId: 42
        )

        let data = try encoder.encode(entry)
        let decoded = try decoder.decode(DeletionLogEntry.self, from: data)

        XCTAssertEqual(entry, decoded)
    }

    // MARK: - ScanProgress Tests

    func testScanProgressInitialization() {
        let now = Date()
        let progress = ScanProgress(
            totalPhotos: 1000,
            processedPhotos: 500,
            phase: .hashing,
            startedAt: now,
            estimatedCompletion: now.addingTimeInterval(60),
            lastCheckpoint: "checkpoint-photo"
        )

        XCTAssertEqual(progress.totalPhotos, 1000)
        XCTAssertEqual(progress.processedPhotos, 500)
        XCTAssertEqual(progress.phase, .hashing)
        XCTAssertEqual(progress.startedAt, now)
        XCTAssertEqual(progress.lastCheckpoint, "checkpoint-photo")
    }

    func testScanProgressComputedProgress() {
        let progress = ScanProgress(totalPhotos: 100, processedPhotos: 50)
        XCTAssertEqual(progress.progress, 0.5, accuracy: 0.001)
    }

    func testScanProgressZeroTotal() {
        let progress = ScanProgress(totalPhotos: 0, processedPhotos: 0)
        XCTAssertEqual(progress.progress, 0.0)
    }

    func testScanProgressPhotosRemaining() {
        let progress = ScanProgress(totalPhotos: 100, processedPhotos: 75)
        XCTAssertEqual(progress.photosRemaining, 25)
    }

    func testScanProgressPhotosRemainingNeverNegative() {
        let progress = ScanProgress(totalPhotos: 50, processedPhotos: 100)
        XCTAssertEqual(progress.photosRemaining, 0)
    }

    func testScanProgressPhases() {
        XCTAssertEqual(ScanProgress.Phase.hashing.rawValue, "hashing")
        XCTAssertEqual(ScanProgress.Phase.embedding.rawValue, "embedding")
        XCTAssertEqual(ScanProgress.Phase.grouping.rawValue, "grouping")
        XCTAssertEqual(ScanProgress.Phase.complete.rawValue, "complete")
    }

    func testScanProgressCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let progress = ScanProgress(
            totalPhotos: 1000,
            processedPhotos: 500,
            phase: .embedding,
            startedAt: Date(timeIntervalSince1970: 1000),
            estimatedCompletion: Date(timeIntervalSince1970: 2000),
            lastCheckpoint: "photo-500"
        )

        let data = try encoder.encode(progress)
        let decoded = try decoder.decode(ScanProgress.self, from: data)

        XCTAssertEqual(progress, decoded)
    }

    // MARK: - ScanResult Tests

    func testScanResultInitialization() {
        let result = ScanResult(
            totalPhotos: 10000,
            duplicateGroupCount: 150,
            duplicatePhotoCount: 500,
            estimatedSavings: 2_500_000_000, // 2.5 GB
            mode: .full,
            similarityThreshold: 0.9,
            duration: 1800.5, // 30 minutes
            completedAt: Date(timeIntervalSince1970: 1000)
        )

        XCTAssertEqual(result.totalPhotos, 10000)
        XCTAssertEqual(result.duplicateGroupCount, 150)
        XCTAssertEqual(result.duplicatePhotoCount, 500)
        XCTAssertEqual(result.estimatedSavings, 2_500_000_000)
        XCTAssertEqual(result.mode, .full)
        XCTAssertEqual(result.similarityThreshold, 0.9)
        XCTAssertEqual(result.duration, 1800.5, accuracy: 0.001)
    }

    func testScanResultExactModeNoThreshold() {
        let result = ScanResult(
            totalPhotos: 1000,
            duplicateGroupCount: 10,
            duplicatePhotoCount: 50,
            estimatedSavings: 100_000_000,
            mode: .exact,
            similarityThreshold: nil,
            duration: 60.0
        )

        XCTAssertEqual(result.mode, .exact)
        XCTAssertNil(result.similarityThreshold)
    }

    func testScanResultCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let result = ScanResult(
            totalPhotos: 10000,
            duplicateGroupCount: 150,
            duplicatePhotoCount: 500,
            estimatedSavings: 2_500_000_000,
            mode: .full,
            similarityThreshold: 0.9,
            duration: 1800.5,
            completedAt: Date(timeIntervalSince1970: 1000)
        )

        let data = try encoder.encode(result)
        let decoded = try decoder.decode(ScanResult.self, from: data)

        XCTAssertEqual(result, decoded)
    }

    // MARK: - GRDB Table Names Tests

    func testPhotoTableName() {
        XCTAssertEqual(Photo.databaseTableName, "photos")
    }

    func testDuplicateGroupTableName() {
        XCTAssertEqual(DuplicateGroup.databaseTableName, "duplicate_groups")
    }

    func testGroupMemberTableName() {
        XCTAssertEqual(GroupMember.databaseTableName, "group_members")
    }

    func testDeletionLogEntryTableName() {
        XCTAssertEqual(DeletionLogEntry.databaseTableName, "deletion_log")
    }
}
