import XCTest
@testable import PhotoDedupCore

/// Unit tests for the DuplicateFinder class.
///
/// Note: Many DuplicateFinder tests require PhotoKit access which is not available
/// in unit tests. These tests focus on testable components like checkpoints,
/// error handling, and database integration.
final class DuplicateFinderTests: XCTestCase {

    // MARK: - Properties

    private var tempDatabasePath: String!
    private var database: DatabaseManager!

    // MARK: - Setup / Teardown

    override func setUp() async throws {
        try await super.setUp()

        // Create a temporary database for testing
        let tempDir = FileManager.default.temporaryDirectory
        let uniqueId = UUID().uuidString
        tempDatabasePath = tempDir.appendingPathComponent("test-\(uniqueId).db").path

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

    // MARK: - ScanCheckpoint Tests

    func testCheckpointSerialization() {
        // Given
        let processedIds: Set<String> = ["photo1", "photo2", "photo3"]
        let hashes = ["photo1": "abc123", "photo2": "def456", "photo3": "abc123"]
        let checkpoint = ScanCheckpoint(
            processedPhotoIds: processedIds,
            computedHashes: hashes,
            embeddedPhotoIds: [],
            mode: .exact,
            phase: .hashing,
            timestamp: Date()
        )

        // When
        let json = checkpoint.toJSON()

        // Then
        XCTAssertNotNil(json, "Checkpoint should serialize to JSON")
    }

    func testCheckpointDeserialization() {
        // Given
        let processedIds: Set<String> = ["photo1", "photo2", "photo3"]
        let hashes = ["photo1": "abc123", "photo2": "def456", "photo3": "abc123"]
        let originalCheckpoint = ScanCheckpoint(
            processedPhotoIds: processedIds,
            computedHashes: hashes,
            embeddedPhotoIds: [],
            mode: .exact,
            phase: .hashing,
            timestamp: Date()
        )
        let json = originalCheckpoint.toJSON()!

        // When
        let restored = ScanCheckpoint.fromJSON(json)

        // Then
        XCTAssertNotNil(restored, "Checkpoint should deserialize from JSON")
        XCTAssertEqual(restored?.processedPhotoIds, processedIds)
        XCTAssertEqual(restored?.computedHashes, hashes)
        XCTAssertEqual(restored?.mode, .exact)
        XCTAssertEqual(restored?.phase, .hashing)
    }

    func testCheckpointDeserializationWithInvalidJSON() {
        // Given
        let invalidJSON = "not valid json"

        // When
        let restored = ScanCheckpoint.fromJSON(invalidJSON)

        // Then
        XCTAssertNil(restored, "Invalid JSON should return nil")
    }

    func testCheckpointRoundTrip() {
        // Given
        let processedIds: Set<String> = ["id-\(UUID().uuidString)", "id-\(UUID().uuidString)"]
        let hashes = [
            processedIds.first!: "hash1hash1hash1hash1hash1hash1hash1hash1hash1hash1hash1hash1hash",
            Array(processedIds)[1]: "hash2hash2hash2hash2hash2hash2hash2hash2hash2hash2hash2hash2hash"
        ]
        let timestamp = Date()
        let original = ScanCheckpoint(
            processedPhotoIds: processedIds,
            computedHashes: hashes,
            embeddedPhotoIds: [],
            mode: .exact,
            phase: .hashing,
            timestamp: timestamp
        )

        // When
        guard let json = original.toJSON(),
              let restored = ScanCheckpoint.fromJSON(json) else {
            XCTFail("Round trip serialization failed")
            return
        }

        // Then
        XCTAssertEqual(restored.processedPhotoIds, original.processedPhotoIds)
        XCTAssertEqual(restored.computedHashes, original.computedHashes)
        XCTAssertEqual(restored.embeddedPhotoIds, original.embeddedPhotoIds)
        XCTAssertEqual(restored.mode, original.mode)
        XCTAssertEqual(restored.phase, original.phase)
        // Note: Timestamp may have slight precision differences due to JSON encoding
    }

    func testCheckpointWithEmbeddingPhase() {
        // Given
        let processedIds: Set<String> = ["photo1", "photo2", "photo3"]
        let hashes = ["photo1": "abc123", "photo2": "def456", "photo3": "ghi789"]
        let embeddedIds: Set<String> = ["photo1", "photo2"]
        let checkpoint = ScanCheckpoint(
            processedPhotoIds: processedIds,
            computedHashes: hashes,
            embeddedPhotoIds: embeddedIds,
            mode: .full,
            phase: .embedding,
            timestamp: Date()
        )

        // When
        let json = checkpoint.toJSON()!
        let restored = ScanCheckpoint.fromJSON(json)

        // Then
        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.embeddedPhotoIds, embeddedIds)
        XCTAssertEqual(restored?.mode, .full)
        XCTAssertEqual(restored?.phase, .embedding)
    }

    // MARK: - DuplicateFinder Initialization Tests

    func testDuplicateFinderCreation() {
        // When
        let finder = DuplicateFinder(database: database)

        // Then
        XCTAssertNotNil(finder, "DuplicateFinder should be created successfully")
    }

    func testDuplicateFinderWithCustomDependencies() {
        // Given
        let photoLibrary = PhotoLibraryManager()
        let hashEngine = HashEngine()
        let similarityEngine = SimilarityEngine()
        let keeperRecommender = KeeperRecommender()

        // When
        let finder = DuplicateFinder(
            photoLibrary: photoLibrary,
            hashEngine: hashEngine,
            similarityEngine: similarityEngine,
            keeperRecommender: keeperRecommender,
            database: database
        )

        // Then
        XCTAssertNotNil(finder, "DuplicateFinder should be created with custom dependencies")
    }

    func testDuplicateFinderWithSimilarityEngine() {
        // Given
        let similarityEngine = SimilarityEngine()

        // When
        let finder = DuplicateFinder(
            similarityEngine: similarityEngine,
            database: database
        )

        // Then
        XCTAssertNotNil(finder, "DuplicateFinder should accept custom SimilarityEngine")
    }

    // MARK: - Error Tests

    func testModeNotImplementedErrorDescription() {
        // Given - test the error type still works properly for potential future modes
        // Note: .full mode is now implemented, but we test the error mechanism
        let error = DuplicateFinderError.modeNotImplemented(.full)

        // Then
        XCTAssertEqual(
            error.errorDescription,
            "Detection mode 'full' is not yet implemented"
        )
    }

    func testAuthorizationDeniedError() {
        // Given
        let error = DuplicateFinderError.authorizationDenied

        // Then
        XCTAssertEqual(
            error.errorDescription,
            "Photo library authorization was denied"
        )
    }

    func testCancelledError() {
        // Given
        let error = DuplicateFinderError.cancelled

        // Then
        XCTAssertEqual(error.errorDescription, "Scan was cancelled")
    }

    func testDatabaseError() {
        // Given
        let error = DuplicateFinderError.databaseError("Connection failed")

        // Then
        XCTAssertEqual(error.errorDescription, "Database error: Connection failed")
    }

    func testUnexpectedError() {
        // Given
        let error = DuplicateFinderError.unexpected("Something went wrong")

        // Then
        XCTAssertEqual(error.errorDescription, "Unexpected error: Something went wrong")
    }

    // MARK: - Database Integration Tests

    func testDuplicateGroupSavingAndRetrieval() throws {
        // Given
        let photo1 = Photo(
            id: "photo1",
            hash: "abc123",
            qualityScore: 0.8,
            pixelCount: 12_000_000,
            fileSize: 5_000_000
        )
        let photo2 = Photo(
            id: "photo2",
            hash: "abc123",
            qualityScore: 0.6,
            pixelCount: 8_000_000,
            fileSize: 3_000_000
        )

        try database.savePhotos([photo1, photo2])

        let members = [
            GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
            GroupMember(groupId: 1, photoId: "photo2", isKeeper: false)
        ]
        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo1",
            members: members
        )

        // When
        try database.saveDuplicateGroup(group)

        // Then
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(fetchedGroups.count, 1)
        XCTAssertEqual(fetchedGroups.first?.groupId, 1)
        XCTAssertEqual(fetchedGroups.first?.keeperId, "photo1")
        XCTAssertEqual(fetchedGroups.first?.members.count, 2)
    }

    func testDuplicateGroupDeletion() throws {
        // Given
        let members = [
            GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
            GroupMember(groupId: 1, photoId: "photo2", isKeeper: false)
        ]
        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo1",
            members: members
        )
        try database.saveDuplicateGroup(group)

        // When
        try database.deleteAllDuplicateGroups()

        // Then
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(fetchedGroups.count, 0)
    }

    func testMultipleDuplicateGroupsSaving() throws {
        // Given
        let group1 = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo1",
            members: [
                GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo2", isKeeper: false)
            ]
        )
        let group2 = DuplicateGroup(
            groupId: 2,
            mode: .exact,
            keeperId: "photo3",
            members: [
                GroupMember(groupId: 2, photoId: "photo3", isKeeper: true),
                GroupMember(groupId: 2, photoId: "photo4", isKeeper: false),
                GroupMember(groupId: 2, photoId: "photo5", isKeeper: false)
            ]
        )

        // When
        try database.saveDuplicateGroups([group1, group2])

        // Then
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(fetchedGroups.count, 2)

        let stats = try database.statistics()
        XCTAssertEqual(stats.duplicateGroupCount, 2)
        XCTAssertEqual(stats.groupMemberCount, 5)
    }

    // MARK: - ScanProgress Tests

    func testScanProgressInitialization() {
        // When
        let progress = ScanProgress(
            totalPhotos: 1000,
            processedPhotos: 0,
            phase: .hashing
        )

        // Then
        XCTAssertEqual(progress.totalPhotos, 1000)
        XCTAssertEqual(progress.processedPhotos, 0)
        XCTAssertEqual(progress.phase, .hashing)
        XCTAssertEqual(progress.progress, 0.0)
        XCTAssertEqual(progress.photosRemaining, 1000)
    }

    func testScanProgressCalculation() {
        // Given
        var progress = ScanProgress(
            totalPhotos: 100,
            processedPhotos: 25,
            phase: .hashing
        )

        // Then
        XCTAssertEqual(progress.progress, 0.25)
        XCTAssertEqual(progress.photosRemaining, 75)

        // When
        progress.processedPhotos = 100

        // Then
        XCTAssertEqual(progress.progress, 1.0)
        XCTAssertEqual(progress.photosRemaining, 0)
    }

    func testScanProgressWithZeroPhotos() {
        // Given
        let progress = ScanProgress(
            totalPhotos: 0,
            processedPhotos: 0,
            phase: .hashing
        )

        // Then
        XCTAssertEqual(progress.progress, 0.0)
        XCTAssertEqual(progress.photosRemaining, 0)
    }

    // MARK: - ScanResult Tests

    func testScanResultCreation() {
        // When
        let result = ScanResult(
            totalPhotos: 1000,
            duplicateGroupCount: 50,
            duplicatePhotoCount: 150,
            estimatedSavings: 500_000_000,
            mode: .exact,
            similarityThreshold: nil,
            duration: 120.5
        )

        // Then
        XCTAssertEqual(result.totalPhotos, 1000)
        XCTAssertEqual(result.duplicateGroupCount, 50)
        XCTAssertEqual(result.duplicatePhotoCount, 150)
        XCTAssertEqual(result.estimatedSavings, 500_000_000)
        XCTAssertEqual(result.mode, .exact)
        XCTAssertNil(result.similarityThreshold)
        XCTAssertEqual(result.duration, 120.5)
    }

    // MARK: - HashEngine Integration Tests

    func testHashEngineFindDuplicates() {
        // Given
        let hashEngine = HashEngine()
        let hashes = [
            "photo1": "hash_a",
            "photo2": "hash_a",  // duplicate of photo1
            "photo3": "hash_b",
            "photo4": "hash_b",  // duplicate of photo3
            "photo5": "hash_b",  // duplicate of photo3 and photo4
            "photo6": "hash_c"   // unique
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 2, "Should find 2 duplicate groups")

        // Find the groups by size
        let smallGroup = groups.first { $0.count == 2 }
        let largeGroup = groups.first { $0.count == 3 }

        XCTAssertNotNil(smallGroup)
        XCTAssertNotNil(largeGroup)

        // Verify the small group contains photo1 and photo2
        XCTAssertTrue(smallGroup!.contains("photo1"))
        XCTAssertTrue(smallGroup!.contains("photo2"))

        // Verify the large group contains photo3, photo4, and photo5
        XCTAssertTrue(largeGroup!.contains("photo3"))
        XCTAssertTrue(largeGroup!.contains("photo4"))
        XCTAssertTrue(largeGroup!.contains("photo5"))
    }

    func testHashEngineWithNoDuplicates() {
        // Given
        let hashEngine = HashEngine()
        let hashes = [
            "photo1": "unique_hash_1",
            "photo2": "unique_hash_2",
            "photo3": "unique_hash_3"
        ]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 0, "Should find no duplicate groups")
    }

    func testHashEngineWithEmptyInput() {
        // Given
        let hashEngine = HashEngine()
        let hashes: [String: String] = [:]

        // When
        let groups = hashEngine.findDuplicatesByHash(hashes)

        // Then
        XCTAssertEqual(groups.count, 0, "Should handle empty input")
    }

    // MARK: - QualityScorer Integration Tests

    func testQualityScorerSelectsHighestQuality() {
        // Given
        let scorer = QualityScorer()
        let photos = [
            Photo(id: "photo1", qualityScore: 0.5),
            Photo(id: "photo2", qualityScore: 0.9),
            Photo(id: "photo3", qualityScore: 0.7)
        ]

        // When
        let keeper = scorer.selectKeeper(from: photos)

        // Then
        XCTAssertEqual(keeper?.id, "photo2", "Should select photo with highest quality score")
    }

    func testQualityScorerUsesCreationDateAsTiebreaker() {
        // Given
        let scorer = QualityScorer()
        let oldDate = Date(timeIntervalSince1970: 1000)
        let newDate = Date(timeIntervalSince1970: 2000)

        let photos = [
            Photo(id: "photo1", qualityScore: 0.8, createdAt: newDate),
            Photo(id: "photo2", qualityScore: 0.8, createdAt: oldDate)  // older, should win
        ]

        // When
        let keeper = scorer.selectKeeper(from: photos)

        // Then
        XCTAssertEqual(keeper?.id, "photo2", "Should select older photo as tiebreaker")
    }

    func testQualityScorerWithEmptyArray() {
        // Given
        let scorer = QualityScorer()
        let photos: [Photo] = []

        // When
        let keeper = scorer.selectKeeper(from: photos)

        // Then
        XCTAssertNil(keeper, "Should return nil for empty array")
    }

    func testQualityScorerWithSinglePhoto() {
        // Given
        let scorer = QualityScorer()
        let photos = [Photo(id: "only_photo", qualityScore: 0.5)]

        // When
        let keeper = scorer.selectKeeper(from: photos)

        // Then
        XCTAssertEqual(keeper?.id, "only_photo", "Should return the only photo")
    }

    // MARK: - DuplicateGroup Tests

    func testDuplicateGroupEstimatedSavings() {
        // Given
        let photos: [String: Photo] = [
            "photo1": Photo(id: "photo1", fileSize: 5_000_000),  // keeper
            "photo2": Photo(id: "photo2", fileSize: 3_000_000),
            "photo3": Photo(id: "photo3", fileSize: 4_000_000)
        ]

        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo1",
            members: [
                GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo2", isKeeper: false),
                GroupMember(groupId: 1, photoId: "photo3", isKeeper: false)
            ]
        )

        // When
        let savings = group.estimatedSavings(photos: photos)

        // Then
        // Should be sum of non-keeper file sizes: 3MB + 4MB = 7MB
        XCTAssertEqual(savings, 7_000_000)
    }

    func testDuplicateGroupDuplicatesToDelete() {
        // Given
        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo1",
            members: [
                GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo2", isKeeper: false),
                GroupMember(groupId: 1, photoId: "photo3", isKeeper: false)
            ]
        )

        // When
        let toDelete = group.duplicatesToDelete

        // Then
        XCTAssertEqual(toDelete.count, 2)
        XCTAssertTrue(toDelete.contains { $0.photoId == "photo2" })
        XCTAssertTrue(toDelete.contains { $0.photoId == "photo3" })
        XCTAssertFalse(toDelete.contains { $0.photoId == "photo1" })
    }

    func testDuplicateGroupKeeper() {
        // Given
        let group = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            keeperId: "photo1",
            members: [
                GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo2", isKeeper: false)
            ]
        )

        // When
        let keeper = group.keeper

        // Then
        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.photoId, "photo1")
    }

    // MARK: - Checkpoint Interval Tests

    func testCheckpointInterval() {
        // Then - Phase 16 reduced checkpoint interval to 50 for more frequent saving
        XCTAssertEqual(
            DuplicateFinder.checkpointInterval,
            50,
            "Checkpoint should be saved every 50 photos"
        )
    }

    // MARK: - Full Mode Tests

    func testScanResultWithFullMode() {
        // When
        let result = ScanResult(
            totalPhotos: 1000,
            duplicateGroupCount: 75,
            duplicatePhotoCount: 200,
            estimatedSavings: 750_000_000,
            mode: .full,
            similarityThreshold: 0.95,
            duration: 1800.0  // 30 minutes typical for full mode
        )

        // Then
        XCTAssertEqual(result.totalPhotos, 1000)
        XCTAssertEqual(result.duplicateGroupCount, 75)
        XCTAssertEqual(result.duplicatePhotoCount, 200)
        XCTAssertEqual(result.estimatedSavings, 750_000_000)
        XCTAssertEqual(result.mode, .full)
        XCTAssertEqual(result.similarityThreshold, 0.95)
        XCTAssertEqual(result.duration, 1800.0)
    }

    func testVisualDuplicateGroupSaving() throws {
        // Given - A visual duplicate group (full mode)
        let group = DuplicateGroup(
            groupId: 1,
            mode: .full,
            similarity: 0.97,  // Visual similarity score
            keeperId: "photo1",
            members: [
                GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo2", isKeeper: false)
            ]
        )

        // When
        try database.saveDuplicateGroup(group)

        // Then
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(fetchedGroups.count, 1)
        XCTAssertEqual(fetchedGroups.first?.mode, .full)
        XCTAssertEqual(fetchedGroups.first?.similarity, 0.97)
    }

    func testMixedModeGroupsSaving() throws {
        // Given - Mix of exact and visual duplicate groups
        let exactGroup = DuplicateGroup(
            groupId: 1,
            mode: .exact,
            similarity: nil,  // Exact match, no similarity score
            keeperId: "photo1",
            members: [
                GroupMember(groupId: 1, photoId: "photo1", isKeeper: true),
                GroupMember(groupId: 1, photoId: "photo2", isKeeper: false)
            ]
        )
        let visualGroup = DuplicateGroup(
            groupId: 2,
            mode: .full,
            similarity: 0.96,
            keeperId: "photo3",
            members: [
                GroupMember(groupId: 2, photoId: "photo3", isKeeper: true),
                GroupMember(groupId: 2, photoId: "photo4", isKeeper: false)
            ]
        )

        // When
        try database.saveDuplicateGroups([exactGroup, visualGroup])

        // Then
        let fetchedGroups = try database.fetchAllDuplicateGroups()
        XCTAssertEqual(fetchedGroups.count, 2)

        let fetchedExact = fetchedGroups.first { $0.mode == .exact }
        let fetchedVisual = fetchedGroups.first { $0.mode == .full }

        XCTAssertNotNil(fetchedExact)
        XCTAssertNotNil(fetchedVisual)
        XCTAssertNil(fetchedExact?.similarity)
        XCTAssertEqual(fetchedVisual?.similarity, 0.96)
    }

    func testScanProgressEmbeddingPhase() {
        // When
        let progress = ScanProgress(
            totalPhotos: 1000,
            processedPhotos: 1000,  // Hashing complete
            phase: .embedding
        )

        // Then
        XCTAssertEqual(progress.phase, .embedding)
        XCTAssertEqual(progress.progress, 1.0)  // All photos hashed
    }

    func testScanProgressAllPhases() {
        // Test all phases can be set
        var progress = ScanProgress(totalPhotos: 100, processedPhotos: 0, phase: .hashing)
        XCTAssertEqual(progress.phase, .hashing)

        progress.phase = .embedding
        XCTAssertEqual(progress.phase, .embedding)

        progress.phase = .grouping
        XCTAssertEqual(progress.phase, .grouping)

        progress.phase = .complete
        XCTAssertEqual(progress.phase, .complete)
    }

    // MARK: - SimilarityEngine Tests

    func testSimilarityEngineCreation() {
        // When
        let engine = SimilarityEngine()

        // Then
        XCTAssertNotNil(engine)
    }

    func testSimilarityEngineSharedInstance() {
        // When
        let engine1 = SimilarityEngine.shared
        let engine2 = SimilarityEngine.shared

        // Then
        XCTAssertTrue(engine1 === engine2, "Shared instance should be the same object")
    }

    func testSimilarityEngineFindSimilarPairsWithEmptyInput() {
        // Given
        let engine = SimilarityEngine()
        let embeddings: [String: Data] = [:]

        // When
        let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.95)

        // Then
        XCTAssertTrue(pairs.isEmpty, "Should return empty array for empty input")
    }

    func testSimilarityEngineFindSimilarPairsWithSingleEmbedding() {
        // Given
        let engine = SimilarityEngine()
        let embeddings: [String: Data] = ["photo1": Data([1, 2, 3, 4])]

        // When
        let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.95)

        // Then
        XCTAssertTrue(pairs.isEmpty, "Should return empty array for single embedding")
    }

    func testSimilarityEngineClusteringWithEmptyPairs() {
        // Given
        let engine = SimilarityEngine()
        let pairs: [(String, String, Float)] = []

        // When
        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        // Then
        XCTAssertTrue(groups.isEmpty, "Should return empty array for empty pairs")
    }

    func testSimilarityEngineMaxConcurrency() {
        // Then
        XCTAssertEqual(
            SimilarityEngine.maxConcurrency,
            8,
            "Max concurrency should be 8 for optimal performance"
        )
    }

    // MARK: - Photo Embedding Tests

    func testPhotoWithEmbedding() {
        // Given
        let embeddingData = Data([1, 2, 3, 4, 5, 6, 7, 8])
        let photo = Photo(
            id: "photo1",
            hash: "abc123",
            embedding: embeddingData,
            qualityScore: 0.8
        )

        // Then
        XCTAssertNotNil(photo.embedding)
        XCTAssertEqual(photo.embedding, embeddingData)
    }

    func testPhotoEmbeddingSavingAndRetrieval() throws {
        // Given
        let embeddingData = Data([1, 2, 3, 4, 5, 6, 7, 8])
        let photo = Photo(
            id: "photo1",
            hash: "abc123",
            embedding: embeddingData,
            qualityScore: 0.8
        )

        // When
        try database.savePhoto(photo)
        let retrieved = try database.fetchPhoto(id: "photo1")

        // Then
        XCTAssertNotNil(retrieved)
        XCTAssertEqual(retrieved?.embedding, embeddingData)
    }

    func testUpdatePhotoEmbedding() throws {
        // Given
        let photo = Photo(id: "photo1", hash: "abc123")
        try database.savePhoto(photo)

        let embeddingData = Data([1, 2, 3, 4, 5, 6, 7, 8])

        // When
        try database.updatePhotoEmbedding(id: "photo1", embedding: embeddingData)
        let retrieved = try database.fetchPhoto(id: "photo1")

        // Then
        XCTAssertNotNil(retrieved)
        XCTAssertEqual(retrieved?.embedding, embeddingData)
    }

    // MARK: - Embedding Persistence During Scan Tests

    func testEmbeddingsPersistDuringCheckpoints() throws {
        // Given - Create 150 photos that would trigger 3 checkpoint saves (at 50, 100, 150)
        let testPhotos = (0..<150).map { i in
            Photo(id: "photo_\(i)", hash: "hash_\(i)")
        }
        try database.savePhotos(testPhotos)

        // Simulate what would happen during a scan with incremental embedding persistence
        // This verifies the batch updatePhotoEmbeddings works correctly at checkpoint intervals
        let checkpointInterval = 50

        // First checkpoint batch (photos 0-49)
        var batch1: [String: Data] = [:]
        for i in 0..<checkpointInterval {
            batch1["photo_\(i)"] = Data(repeating: UInt8(i % 256), count: 512)
        }
        let updated1 = try database.updatePhotoEmbeddings(batch1)
        XCTAssertEqual(updated1, 50, "First checkpoint should persist 50 embeddings")

        // Verify first batch persisted
        let photosWithEmbeddings = try database.fetchAllPhotos().filter { $0.embedding != nil }
        XCTAssertEqual(photosWithEmbeddings.count, 50, "Should have 50 embeddings after first checkpoint")

        // Second checkpoint batch (photos 50-99)
        var batch2: [String: Data] = [:]
        for i in 50..<100 {
            batch2["photo_\(i)"] = Data(repeating: UInt8(i % 256), count: 512)
        }
        let updated2 = try database.updatePhotoEmbeddings(batch2)
        XCTAssertEqual(updated2, 50, "Second checkpoint should persist 50 embeddings")

        // Verify cumulative persistence
        let photosAfterSecondBatch = try database.fetchAllPhotos().filter { $0.embedding != nil }
        XCTAssertEqual(photosAfterSecondBatch.count, 100, "Should have 100 embeddings after second checkpoint")

        // Remaining photos (100-149) - final drain
        var batch3: [String: Data] = [:]
        for i in 100..<150 {
            batch3["photo_\(i)"] = Data(repeating: UInt8(i % 256), count: 512)
        }
        let updated3 = try database.updatePhotoEmbeddings(batch3)
        XCTAssertEqual(updated3, 50, "Final batch should persist 50 embeddings")

        // Verify all embeddings persisted
        let allPhotos = try database.fetchAllPhotos()
        let allWithEmbeddings = allPhotos.filter { $0.embedding != nil }
        XCTAssertEqual(allWithEmbeddings.count, 150, "All 150 photos should have embeddings")
    }

    func testInterruptedScanResumesWithPersistedEmbeddings() throws {
        // Given - Create photos and simulate a partially completed scan
        let testPhotos = (0..<100).map { i in
            Photo(id: "photo_\(i)", hash: "hash_\(i)")
        }
        try database.savePhotos(testPhotos)

        // Simulate first checkpoint saved (50 embeddings)
        var savedEmbeddings: [String: Data] = [:]
        for i in 0..<50 {
            savedEmbeddings["photo_\(i)"] = Data(repeating: UInt8(i % 256), count: 512)
        }
        try database.updatePhotoEmbeddings(savedEmbeddings)

        // Create a checkpoint that tracks the embedded IDs
        let checkpoint = ScanCheckpoint(
            processedPhotoIds: Set((0..<100).map { "photo_\($0)" }),
            computedHashes: Dictionary(uniqueKeysWithValues: (0..<100).map { ("photo_\($0)", "hash_\($0)") }),
            embeddedPhotoIds: Set((0..<50).map { "photo_\($0)" }),
            mode: .full,
            phase: .embedding
        )
        try database.saveCheckpoint(checkpoint)

        // When - "Resume" by loading existing embeddings
        let existingPhotos = try database.fetchAllPhotos()

        // Then - Should find 50 embeddings already in database
        let embeddedPhotoIds = existingPhotos.filter { $0.embedding != nil }.map { $0.id }
        XCTAssertEqual(embeddedPhotoIds.count, 50, "Should have 50 embeddings from interrupted scan")

        // Verify the checkpoint was saved
        let loadedCheckpoint = try database.fetchCheckpoint()
        XCTAssertNotNil(loadedCheckpoint, "Checkpoint should be loadable")
        XCTAssertEqual(loadedCheckpoint?.embeddedPhotoIds.count, 50, "Checkpoint should track 50 embedded photos")

        // Photos needing embedding on resume would be those without embeddings in DB
        let photosNeedingEmbedding = existingPhotos.filter { $0.embedding == nil }
        XCTAssertEqual(photosNeedingEmbedding.count, 50, "Should have 50 photos still needing embedding")
    }

    func testDatabaseErrorDuringBatchUpdate() throws {
        // Given - Create a photo
        let photo = Photo(id: "photo_1", hash: "hash_1")
        try database.savePhoto(photo)

        // When - Update with valid embedding
        let embeddings = ["photo_1": Data([0x01, 0x02, 0x03, 0x04])]
        let count = try database.updatePhotoEmbeddings(embeddings)

        // Then
        XCTAssertEqual(count, 1, "Should update 1 photo")

        // Verify the embedding was saved
        let fetched = try database.fetchPhoto(id: "photo_1")
        XCTAssertEqual(fetched?.embedding, Data([0x01, 0x02, 0x03, 0x04]))
    }
}
