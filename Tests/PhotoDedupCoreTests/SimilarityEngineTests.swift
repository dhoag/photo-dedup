import XCTest
import Vision
@testable import PhotoDedupCore

final class SimilarityEngineTests: XCTestCase {

    var engine: SimilarityEngine!

    override func setUp() {
        super.setUp()
        engine = SimilarityEngine()
    }

    override func tearDown() {
        engine = nil
        super.tearDown()
    }

    // MARK: - Clustering Tests

    func testClusterSimilarPhotos_emptyPairs_returnsEmptyGroups() {
        let pairs: [(String, String, Float)] = []

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertTrue(groups.isEmpty)
    }

    func testClusterSimilarPhotos_singlePair_returnsOneGroup() {
        let pairs: [(String, String, Float)] = [
            ("photo1", "photo2", 0.98)
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0]), Set(["photo1", "photo2"]))
    }

    func testClusterSimilarPhotos_transitiveClustering() {
        // A similar to B, B similar to C -> A, B, C should be in same group
        let pairs: [(String, String, Float)] = [
            ("photoA", "photoB", 0.98),
            ("photoB", "photoC", 0.97)
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0]), Set(["photoA", "photoB", "photoC"]))
    }

    func testClusterSimilarPhotos_separateGroups() {
        // Two distinct groups with no connection
        let pairs: [(String, String, Float)] = [
            ("photo1", "photo2", 0.98),
            ("photo3", "photo4", 0.96)
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertEqual(groups.count, 2)

        // Find the groups by their contents
        let groupSets = groups.map { Set($0) }
        XCTAssertTrue(groupSets.contains(Set(["photo1", "photo2"])))
        XCTAssertTrue(groupSets.contains(Set(["photo3", "photo4"])))
    }

    func testClusterSimilarPhotos_thresholdFiltering() {
        // Pairs with similarity below threshold should be filtered out
        let pairs: [(String, String, Float)] = [
            ("photo1", "photo2", 0.98),  // Above threshold
            ("photo3", "photo4", 0.90)   // Below threshold
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0]), Set(["photo1", "photo2"]))
    }

    func testClusterSimilarPhotos_complexGraph() {
        // Complex scenario: A-B, B-C, D-E, E-F, F-D (forms two clusters)
        let pairs: [(String, String, Float)] = [
            ("A", "B", 0.99),
            ("B", "C", 0.98),
            ("D", "E", 0.97),
            ("E", "F", 0.96),
            ("F", "D", 0.95)
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertEqual(groups.count, 2)

        let groupSets = groups.map { Set($0) }
        XCTAssertTrue(groupSets.contains(Set(["A", "B", "C"])))
        XCTAssertTrue(groupSets.contains(Set(["D", "E", "F"])))
    }

    func testClusterSimilarPhotos_largeCluster() {
        // All photos connected in a chain
        var pairs: [(String, String, Float)] = []
        for i in 0..<9 {
            pairs.append(("photo\(i)", "photo\(i+1)", 0.98))
        }

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].count, 10)
    }

    // MARK: - Find Similar Pairs Tests

    func testFindSimilarPairs_emptyEmbeddings_returnsEmpty() {
        let embeddings: [String: Data] = [:]

        let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.95)

        XCTAssertTrue(pairs.isEmpty)
    }

    func testFindSimilarPairs_singleEmbedding_returnsEmpty() {
        let embeddings = createMockEmbeddings(count: 1)

        let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.95)

        XCTAssertTrue(pairs.isEmpty)
    }

    func testFindSimilarPairs_identicalEmbeddings_highSimilarity() {
        // Create two identical embeddings
        if let embedding = createValidEmbedding() {
            let embeddings = [
                "photo1": embedding,
                "photo2": embedding
            ]

            let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.9)

            XCTAssertEqual(pairs.count, 1)
            if pairs.count == 1 {
                XCTAssertEqual(pairs[0].0, "photo1")
                XCTAssertEqual(pairs[0].1, "photo2")
                XCTAssertEqual(pairs[0].2, 1.0, accuracy: 0.001)
            }
        }
    }

    func testFindSimilarPairs_sortedBySimilarity() {
        // Verify pairs are sorted by similarity descending
        // This test uses mock data that may not produce varied similarities,
        // but tests the sorting logic
        if let embedding = createValidEmbedding() {
            let embeddings = [
                "photo1": embedding,
                "photo2": embedding,
                "photo3": embedding
            ]

            let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.9)

            // All pairs should be present since embeddings are identical
            XCTAssertEqual(pairs.count, 3)

            // Verify sorted descending
            for i in 0..<(pairs.count - 1) {
                XCTAssertGreaterThanOrEqual(pairs[i].2, pairs[i+1].2)
            }
        }
    }

    // MARK: - Similarity Computation Tests

    func testComputeSimilarity_identicalEmbeddings() throws {
        guard let embedding = createValidEmbedding() else {
            throw XCTSkip("Could not create test embedding")
        }

        let similarity = try engine.computeSimilarity(embedding1: embedding, embedding2: embedding)

        XCTAssertEqual(similarity, 1.0, accuracy: 0.001)
    }

    func testComputeSimilarity_mismatchedSizes_throwsError() {
        // With the lightweight float format, mismatched embedding sizes should throw
        let data1 = Data([0, 1, 2, 3])  // 1 Float
        let data2 = Data([4, 5, 6, 7, 8, 9, 10, 11])  // 2 Floats

        XCTAssertThrowsError(try engine.computeSimilarity(embedding1: data1, embedding2: data2)) { error in
            XCTAssertTrue(error is SimilarityEngineError)
            if let simError = error as? SimilarityEngineError {
                switch simError {
                case .embeddingDecodingFailed:
                    break // Expected
                default:
                    XCTFail("Expected embeddingDecodingFailed error")
                }
            }
        }
    }

    func testComputeSimilarity_sameSizeData_computes() throws {
        // With the lightweight float format, any same-size data can compute similarity
        let data1 = Data([0, 0, 0, 0])  // 1 Float (0.0)
        let data2 = Data([0, 0, 0, 0])  // 1 Float (0.0)

        // Should not throw - identical floats
        let similarity = try engine.computeSimilarity(embedding1: data1, embedding2: data2)
        XCTAssertEqual(similarity, 1.0, accuracy: 0.001)
    }

    func testComputeSimilarity_emptyData_throwsError() {
        let emptyData = Data()

        XCTAssertThrowsError(try engine.computeSimilarity(embedding1: emptyData, embedding2: emptyData)) { error in
            XCTAssertTrue(error is SimilarityEngineError)
        }
    }

    // MARK: - Embedding Generation Tests

    func testGenerateEmbedding_validImage() async throws {
        // Create a simple test image
        guard let imageData = createTestImageData() else {
            throw XCTSkip("Could not create test image data")
        }

        let embedding = try await engine.generateEmbedding(for: imageData)

        XCTAssertFalse(embedding.isEmpty)
    }

    func testGenerateEmbedding_invalidData_throwsError() async {
        let invalidData = Data([0, 1, 2, 3, 4, 5])

        do {
            _ = try await engine.generateEmbedding(for: invalidData)
            XCTFail("Expected error to be thrown")
        } catch {
            XCTAssertTrue(error is SimilarityEngineError)
        }
    }

    func testGenerateEmbedding_emptyData_throwsError() async {
        let emptyData = Data()

        do {
            _ = try await engine.generateEmbedding(for: emptyData)
            XCTFail("Expected error to be thrown")
        } catch {
            XCTAssertTrue(error is SimilarityEngineError)
        }
    }

    // MARK: - Find Similar Groups Convenience Method

    func testFindSimilarGroups_emptyInput() {
        let embeddings: [String: Data] = [:]

        let groups = engine.findSimilarGroups(embeddings: embeddings, threshold: 0.95)

        XCTAssertTrue(groups.isEmpty)
    }

    func testFindSimilarGroups_withIdenticalEmbeddings() {
        if let embedding = createValidEmbedding() {
            let embeddings = [
                "photo1": embedding,
                "photo2": embedding,
                "photo3": embedding
            ]

            let groups = engine.findSimilarGroups(embeddings: embeddings, threshold: 0.9)

            // All identical embeddings should be in one group
            XCTAssertEqual(groups.count, 1)
            XCTAssertEqual(Set(groups[0]), Set(["photo1", "photo2", "photo3"]))
        }
    }

    // MARK: - Error Description Tests

    func testSimilarityEngineError_descriptions() {
        let errors: [SimilarityEngineError] = [
            .featurePrintCreationFailed,
            .embeddingGenerationFailed("test-id"),
            .invalidImageData("test-id"),
            .embeddingDecodingFailed,
            .cancelled
        ]

        for error in errors {
            XCTAssertNotNil(error.errorDescription)
            XCTAssertFalse(error.errorDescription!.isEmpty)
        }
    }

    // MARK: - EmbeddingResult Tests

    func testEmbeddingResult_success() {
        let data = Data([1, 2, 3, 4])
        let result = EmbeddingResult(assetId: "test-id", embedding: data)

        XCTAssertEqual(result.assetId, "test-id")
        XCTAssertNotNil(result.embedding)
        XCTAssertNil(result.error)
    }

    func testEmbeddingResult_failure() {
        let result = EmbeddingResult(assetId: "test-id", embedding: nil, error: "Test error")

        XCTAssertEqual(result.assetId, "test-id")
        XCTAssertNil(result.embedding)
        XCTAssertEqual(result.error, "Test error")
    }

    // MARK: - SimilarPair Tests

    func testSimilarPair_equality() {
        let pair1 = SimilarPair(id1: "a", id2: "b", similarity: 0.95)
        let pair2 = SimilarPair(id1: "a", id2: "b", similarity: 0.95)
        let pair3 = SimilarPair(id1: "a", id2: "c", similarity: 0.95)

        XCTAssertEqual(pair1, pair2)
        XCTAssertNotEqual(pair1, pair3)
    }

    // MARK: - Threshold Edge Cases

    func testClusterSimilarPhotos_exactThreshold() {
        let pairs: [(String, String, Float)] = [
            ("photo1", "photo2", 0.95)  // Exactly at threshold
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        // Pair at exactly threshold should be included
        XCTAssertEqual(groups.count, 1)
    }

    func testClusterSimilarPhotos_justBelowThreshold() {
        let pairs: [(String, String, Float)] = [
            ("photo1", "photo2", 0.9499)  // Just below threshold
        ]

        let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)

        // Pair below threshold should be excluded
        XCTAssertTrue(groups.isEmpty)
    }

    // MARK: - Helper Methods

    /// Creates mock embeddings for testing clustering logic.
    private func createMockEmbeddings(count: Int) -> [String: Data] {
        var embeddings: [String: Data] = [:]
        for i in 0..<count {
            // Use different random data for each embedding
            var bytes = [UInt8](repeating: 0, count: 64)
            for j in 0..<bytes.count {
                bytes[j] = UInt8((i * 37 + j * 13) % 256)
            }
            embeddings["photo\(i)"] = Data(bytes)
        }
        return embeddings
    }

    /// Creates a valid VNFeaturePrintObservation embedding for testing.
    private func createValidEmbedding() -> Data? {
        guard let imageData = createTestImageData() else {
            return nil
        }

        let handler = VNImageRequestHandler(data: imageData, options: [:])

        let request = VNGenerateImageFeaturePrintRequest()

        do {
            try handler.perform([request])

            guard let observation = request.results?.first as? VNFeaturePrintObservation else {
                return nil
            }

            return try NSKeyedArchiver.archivedData(
                withRootObject: observation,
                requiringSecureCoding: true
            )
        } catch {
            return nil
        }
    }

    /// Creates a simple test image as Data.
    private func createTestImageData() -> Data? {
        #if os(macOS)
        // Create a simple NSImage
        let size = NSSize(width: 100, height: 100)
        let image = NSImage(size: size)

        image.lockFocus()
        NSColor.red.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()

        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let jpegData = bitmap.representation(using: .jpeg, properties: [:]) else {
            return nil
        }

        return jpegData
        #else
        // iOS/tvOS implementation would use UIImage
        return nil
        #endif
    }
}

// MARK: - macOS-specific imports

#if os(macOS)
import AppKit
#endif
