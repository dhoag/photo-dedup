/// HashEngineTests.swift
/// Unit tests for HashEngine
///
/// Tests cover:
/// - Hash computation determinism
/// - Hash format validation (64-character hex)
/// - Duplicate grouping logic
/// - Empty input handling
/// - Performance verification

import XCTest
@testable import PhotoDedupCore

final class HashEngineTests: XCTestCase {

    // MARK: - Test Fixtures

    private var hashEngine: HashEngine!

    override func setUpWithError() throws {
        try super.setUpWithError()
        hashEngine = HashEngine()
    }

    override func tearDownWithError() throws {
        hashEngine = nil
        try super.tearDownWithError()
    }

    // MARK: - Hash Computation Tests

    func testComputeHashDeterministic() {
        // Given
        let data = Data("Hello, World!".utf8)

        // When - compute the same data multiple times
        let hash1 = hashEngine.computeHash(for: data)
        let hash2 = hashEngine.computeHash(for: data)
        let hash3 = hashEngine.computeHash(for: data)

        // Then - all hashes should be identical
        XCTAssertEqual(hash1, hash2, "Same data should produce same hash")
        XCTAssertEqual(hash2, hash3, "Same data should produce same hash")
    }

    func testComputeHashSameDataSameHash() {
        // Given
        let data1 = Data("Test content".utf8)
        let data2 = Data("Test content".utf8)

        // When
        let hash1 = hashEngine.computeHash(for: data1)
        let hash2 = hashEngine.computeHash(for: data2)

        // Then
        XCTAssertEqual(hash1, hash2, "Identical data should produce identical hashes")
    }

    func testComputeHashDifferentDataDifferentHash() {
        // Given
        let data1 = Data("Content A".utf8)
        let data2 = Data("Content B".utf8)

        // When
        let hash1 = hashEngine.computeHash(for: data1)
        let hash2 = hashEngine.computeHash(for: data2)

        // Then
        XCTAssertNotEqual(hash1, hash2, "Different data should produce different hashes")
    }

    func testComputeHashHexStringFormat() {
        // Given
        let data = Data("Any content".utf8)

        // When
        let hash = hashEngine.computeHash(for: data)

        // Then - SHA-256 produces a 64-character hex string
        XCTAssertEqual(hash.count, 64, "SHA-256 hash should be 64 characters")

        // Verify it's valid hexadecimal (lowercase)
        let hexCharacterSet = CharacterSet(charactersIn: "0123456789abcdef")
        let hashCharacters = CharacterSet(charactersIn: hash)
        XCTAssertTrue(
            hashCharacters.isSubset(of: hexCharacterSet),
            "Hash should only contain lowercase hex characters"
        )
    }

    func testComputeHashLowercaseHex() {
        // Given
        let data = Data("Test".utf8)

        // When
        let hash = hashEngine.computeHash(for: data)

        // Then
        XCTAssertEqual(hash, hash.lowercased(), "Hash should be lowercase")
    }

    func testComputeHashEmptyData() {
        // Given
        let emptyData = Data()

        // When
        let hash = hashEngine.computeHash(for: emptyData)

        // Then - Empty data should produce a valid hash
        XCTAssertEqual(hash.count, 64, "Empty data should produce a valid 64-char hash")

        // SHA-256 of empty data is a well-known constant
        let expectedEmptyHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        XCTAssertEqual(hash, expectedEmptyHash, "Empty data hash should match expected SHA-256 empty hash")
    }

    func testComputeHashKnownVector() {
        // Given - Using a known SHA-256 test vector
        let data = Data("abc".utf8)

        // When
        let hash = hashEngine.computeHash(for: data)

        // Then - Verify against known SHA-256 hash
        let expectedHash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        XCTAssertEqual(hash, expectedHash, "Hash should match known SHA-256 test vector")
    }

    func testComputeHashLargeData() {
        // Given - Create 1MB of data
        let largeData = Data(repeating: 0x42, count: 1_000_000)

        // When
        let hash = hashEngine.computeHash(for: largeData)

        // Then
        XCTAssertEqual(hash.count, 64, "Large data should produce a valid hash")

        // Verify determinism with large data
        let hash2 = hashEngine.computeHash(for: largeData)
        XCTAssertEqual(hash, hash2, "Large data hashing should be deterministic")
    }

    func testComputeHashBinaryData() {
        // Given - Binary data with all possible byte values
        var binaryData = Data()
        for byte: UInt8 in 0...255 {
            binaryData.append(byte)
        }

        // When
        let hash = hashEngine.computeHash(for: binaryData)

        // Then
        XCTAssertEqual(hash.count, 64, "Binary data should produce a valid hash")
    }

    // MARK: - Duplicate Grouping Tests

    func testFindDuplicatesByHashEmptyInput() {
        // Given
        let emptyHashes: [String: String] = [:]

        // When
        let groups = hashEngine.findDuplicatesByHash(emptyHashes)

        // Then
        XCTAssertTrue(groups.isEmpty, "Empty input should return empty groups")
    }

    func testFindDuplicatesByHashNoDuplicates() {
        // Given - All unique hashes
        let hashes: [String: String] = [
            "photo-1": "hash-a",
            "photo-2": "hash-b",
            "photo-3": "hash-c"
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertTrue(groups.isEmpty, "No duplicates should return empty groups")
    }

    func testFindDuplicatesByHashSingleDuplicatePair() {
        // Given
        let hashes: [String: String] = [
            "photo-1": "duplicate-hash",
            "photo-2": "duplicate-hash",
            "photo-3": "unique-hash"
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 1, "Should find one duplicate group")
        XCTAssertEqual(groups.first?.count, 2, "Duplicate group should have 2 photos")

        let photoIds = Set(groups.first ?? [])
        XCTAssertTrue(photoIds.contains("photo-1"))
        XCTAssertTrue(photoIds.contains("photo-2"))
        XCTAssertFalse(photoIds.contains("photo-3"))
    }

    func testFindDuplicatesByHashMultipleDuplicateGroups() {
        // Given
        let hashes: [String: String] = [
            "photo-1": "hash-a",
            "photo-2": "hash-a",
            "photo-3": "hash-b",
            "photo-4": "hash-b",
            "photo-5": "hash-c"  // Unique
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 2, "Should find two duplicate groups")

        // Verify both groups exist
        let allPhotoIds = Set(groups.flatMap { $0 })
        XCTAssertEqual(allPhotoIds.count, 4, "Should have 4 photos in duplicate groups")
        XCTAssertFalse(allPhotoIds.contains("photo-5"), "Unique photo should not be in any group")
    }

    func testFindDuplicatesByHashTripleGroup() {
        // Given - Three photos with same hash
        let hashes: [String: String] = [
            "photo-1": "same-hash",
            "photo-2": "same-hash",
            "photo-3": "same-hash"
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 1, "Should find one duplicate group")
        XCTAssertEqual(groups.first?.count, 3, "Duplicate group should have 3 photos")
    }

    func testFindDuplicatesByHashLargeGroup() {
        // Given - Many photos with same hash
        var hashes: [String: String] = [:]
        for i in 1...100 {
            hashes["photo-\(i)"] = "same-hash"
        }

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 1, "Should find one duplicate group")
        XCTAssertEqual(groups.first?.count, 100, "Duplicate group should have 100 photos")
    }

    func testFindDuplicatesByHashConsistentOrdering() {
        // Given
        let hashes: [String: String] = [
            "photo-z": "duplicate-hash",
            "photo-a": "duplicate-hash",
            "photo-m": "duplicate-hash"
        ]

        // When - Call multiple times
        let groups1 = hashEngine.findDuplicatesByHash(hashes)
        let groups2 = hashEngine.findDuplicatesByHash(hashes)

        // Then - Order should be consistent
        XCTAssertEqual(groups1, groups2, "Duplicate grouping should have consistent ordering")

        // Verify sorted order within groups
        XCTAssertEqual(groups1.first, ["photo-a", "photo-m", "photo-z"])
    }

    func testFindDuplicatesByHashMixedScenario() {
        // Given - Complex scenario with various group sizes
        let hashes: [String: String] = [
            // Group of 2
            "a1": "hash-a",
            "a2": "hash-a",
            // Group of 3
            "b1": "hash-b",
            "b2": "hash-b",
            "b3": "hash-b",
            // Group of 4
            "c1": "hash-c",
            "c2": "hash-c",
            "c3": "hash-c",
            "c4": "hash-c",
            // Unique photos
            "unique-1": "hash-u1",
            "unique-2": "hash-u2",
            "unique-3": "hash-u3"
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 3, "Should find three duplicate groups")

        let groupSizes = groups.map { $0.count }.sorted()
        XCTAssertEqual(groupSizes, [2, 3, 4], "Should have groups of sizes 2, 3, and 4")
    }

    // MARK: - HashResult Tests

    func testHashResultWithSuccess() {
        let result = HashResult(assetId: "test-asset", hash: "abc123")

        XCTAssertEqual(result.assetId, "test-asset")
        XCTAssertEqual(result.hash, "abc123")
        XCTAssertNil(result.error)
    }

    func testHashResultWithError() {
        let result = HashResult(assetId: "test-asset", hash: nil, error: "Failed to fetch")

        XCTAssertEqual(result.assetId, "test-asset")
        XCTAssertNil(result.hash)
        XCTAssertEqual(result.error, "Failed to fetch")
    }

    // MARK: - Error Tests

    func testHashEngineErrorDescriptions() {
        let fetchError = HashEngineError.imageDataFetchFailed("photo-123")
        XCTAssertTrue(fetchError.localizedDescription.contains("photo-123"))

        let cancelledError = HashEngineError.cancelled
        XCTAssertTrue(cancelledError.localizedDescription.contains("cancelled"))
    }

    // MARK: - Performance Tests

    func testHashComputationPerformance() {
        // Given - A reasonably sized chunk of data (5KB, typical JPEG thumbnail)
        let data = Data(repeating: 0x42, count: 5_000)

        // When/Then - Measure performance
        measure {
            for _ in 0..<1000 {
                _ = hashEngine.computeHash(for: data)
            }
        }
        // Target: 1000 hashes of 5KB data should complete within measurement threshold
    }

    func testLargeDataHashPerformance() {
        // Given - 10MB of data (large photo)
        let largeData = Data(repeating: 0x55, count: 10_000_000)

        // When/Then - Should still be fast
        measure {
            _ = hashEngine.computeHash(for: largeData)
        }
    }

    func testDuplicateGroupingPerformance() {
        // Given - 10,000 photos with 500 duplicate groups
        var hashes: [String: String] = [:]
        for i in 0..<10_000 {
            let groupId = i % 500  // Creates groups of ~20 photos each
            hashes["photo-\(i)"] = "hash-\(groupId)"
        }

        // When/Then - Measure grouping performance
        measure {
            _ = hashEngine.findDuplicatesByHash(hashes)
        }
    }

    // MARK: - Singleton Tests

    func testSharedInstance() {
        let instance1 = HashEngine.shared
        let instance2 = HashEngine.shared

        XCTAssertTrue(instance1 === instance2, "Shared instance should be the same object")
    }

    // MARK: - Edge Cases

    func testHashStabilityAcrossInstances() {
        // Given
        let data = Data("Consistent data".utf8)
        let engine1 = HashEngine()
        let engine2 = HashEngine()

        // When
        let hash1 = engine1.computeHash(for: data)
        let hash2 = engine2.computeHash(for: data)

        // Then
        XCTAssertEqual(hash1, hash2, "Different HashEngine instances should produce the same hash")
    }

    func testSinglePhotoNotADuplicate() {
        // Given - Single photo (even if it "duplicates itself", it's still just one photo)
        let hashes: [String: String] = [
            "single-photo": "some-hash"
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertTrue(groups.isEmpty, "Single photo should not be considered a duplicate group")
    }
}
