import Foundation
@preconcurrency import Vision
import Photos
import os.log

// MARK: - Similarity Engine Errors

/// Errors that can occur during similarity computation.
public enum SimilarityEngineError: Error, LocalizedError {
    /// Failed to create a feature print request.
    case featurePrintCreationFailed

    /// Failed to generate an embedding for the image.
    case embeddingGenerationFailed(String)

    /// The image data is corrupted or invalid.
    case invalidImageData(String)

    /// Failed to decode embedding data.
    case embeddingDecodingFailed

    /// The similarity computation was cancelled.
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .featurePrintCreationFailed:
            return "Failed to create Vision feature print request"
        case .embeddingGenerationFailed(let identifier):
            return "Failed to generate embedding for image: \(identifier)"
        case .invalidImageData(let identifier):
            return "Invalid or corrupted image data: \(identifier)"
        case .embeddingDecodingFailed:
            return "Failed to decode embedding data"
        case .cancelled:
            return "Similarity computation was cancelled"
        }
    }
}

// MARK: - Embedding Result

/// Result of generating an embedding for a single asset.
public struct EmbeddingResult: Sendable {
    /// The asset's local identifier.
    public let assetId: String

    /// The computed embedding as Data (nil if computation failed).
    public let embedding: Data?

    /// Error message if computation failed.
    public let error: String?

    public init(assetId: String, embedding: Data?, error: String? = nil) {
        self.assetId = assetId
        self.embedding = embedding
        self.error = error
    }
}

// MARK: - Similar Pair

/// Represents a pair of similar photos.
public struct SimilarPair: Equatable, Sendable {
    /// First photo identifier.
    public let id1: String

    /// Second photo identifier.
    public let id2: String

    /// Similarity score (0.0 to 1.0).
    public let similarity: Float

    public init(id1: String, id2: String, similarity: Float) {
        self.id1 = id1
        self.id2 = id2
        self.similarity = similarity
    }
}

// MARK: - Similarity Engine

/// Engine for computing visual similarity between photos using Vision framework.
///
/// The SimilarityEngine provides:
/// - Embedding generation using VNGenerateImageFeaturePrintRequest
/// - Batch processing with concurrent operations
/// - Similarity comparison between feature vectors
/// - Clustering of similar photos into groups
///
/// ## Usage
/// ```swift
/// let engine = SimilarityEngine()
///
/// // Generate embeddings for photos
/// let embeddings = try await engine.generateEmbeddings(
///     for: assets,
///     using: photoLibrary
/// ) { completed, total in
///     print("Progress: \(completed)/\(total)")
/// }
///
/// // Find similar pairs
/// let pairs = engine.findSimilarPairs(embeddings: embeddings, threshold: 0.95)
///
/// // Cluster into groups
/// let groups = engine.clusterSimilarPhotos(pairs: pairs, threshold: 0.95)
/// ```
public final class SimilarityEngine: @unchecked Sendable {

    // MARK: - Singleton

    /// Shared singleton instance.
    public static let shared = SimilarityEngine()

    // MARK: - Properties

    /// Logger for debugging and error reporting.
    private let logger = Logger(subsystem: "com.photo-dedup", category: "SimilarityEngine")

    /// Maximum number of concurrent embedding operations.
    /// Tuned for optimal performance on modern Macs while avoiding memory pressure.
    /// Vision feature print generation is memory-intensive, so we use fewer concurrent operations than hashing.
    public static let maxConcurrency = 8

    // MARK: - Initialization

    /// Creates a new SimilarityEngine instance.
    public init() {}

    // MARK: - Embedding Generation

    /// Generates a feature vector embedding for the given image data.
    ///
    /// Uses Vision framework's VNGenerateImageFeaturePrintRequest to create
    /// a compact feature representation of the image suitable for similarity comparison.
    ///
    /// - Parameter imageData: The raw image data (JPEG, PNG, HEIC, etc.).
    /// - Returns: The feature vector as Data (archived VNFeaturePrintObservation).
    /// - Throws: `SimilarityEngineError` if embedding generation fails.
    public func generateEmbedding(for imageData: Data) async throws -> Data {
        // Perform the request on a background thread
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                // Create a request handler for the image data
                let handler = VNImageRequestHandler(data: imageData, options: [:])

                // Create the feature print request
                let request = VNGenerateImageFeaturePrintRequest()

                do {
                    try handler.perform([request])

                    // Get the result
                    guard let observation = request.results?.first as? VNFeaturePrintObservation else {
                        continuation.resume(throwing: SimilarityEngineError.featurePrintCreationFailed)
                        return
                    }

                    // Archive the observation to Data
                    let data = try NSKeyedArchiver.archivedData(
                        withRootObject: observation,
                        requiringSecureCoding: true
                    )
                    continuation.resume(returning: data)
                } catch {
                    continuation.resume(throwing: SimilarityEngineError.embeddingGenerationFailed(
                        error.localizedDescription
                    ))
                }
            }
        }
    }

    /// Generates embeddings for multiple PHAssets concurrently.
    ///
    /// This method efficiently processes large numbers of photos using concurrent
    /// operations while respecting memory constraints. Progress is reported via
    /// the callback.
    ///
    /// - Parameters:
    ///   - assets: The PHAssets to generate embeddings for.
    ///   - photoLibrary: The PhotoLibraryManager to use for fetching image data.
    ///   - progress: A callback reporting (completed, total) counts.
    /// - Returns: A dictionary mapping asset.localIdentifier to embedding Data.
    /// - Throws: SimilarityEngineError if a critical error occurs.
    public func generateEmbeddings(
        for assets: [PHAsset],
        using photoLibrary: PhotoLibraryManager,
        progress: @escaping (Int, Int) -> Void
    ) async throws -> [String: Data] {
        let total = assets.count
        guard total > 0 else {
            progress(0, 0)
            return [:]
        }

        // Report initial progress
        progress(0, total)

        // Use a thread-safe dictionary for collecting results
        let results = SafeEmbeddingDictionary()
        let completedCount = SafeEmbeddingCounter()

        // Process assets concurrently with limited parallelism
        await withTaskGroup(of: EmbeddingResult.self) { group in
            var activeCount = 0
            var assetIndex = 0

            while assetIndex < assets.count || activeCount > 0 {
                // Add tasks up to max concurrency
                while activeCount < Self.maxConcurrency && assetIndex < assets.count {
                    let asset = assets[assetIndex]
                    assetIndex += 1
                    activeCount += 1

                    group.addTask {
                        await self.generateEmbeddingForAsset(asset, using: photoLibrary)
                    }
                }

                // Wait for a task to complete
                if let result = await group.next() {
                    activeCount -= 1

                    if let embedding = result.embedding {
                        results.set(embedding, for: result.assetId)
                    } else if let error = result.error {
                        self.logger.warning("Failed to generate embedding for asset \(result.assetId): \(error)")
                    }

                    let completed = completedCount.increment()
                    progress(completed, total)
                }
            }
        }

        return results.dictionary
    }

    /// Generates embedding for a single asset, handling errors gracefully.
    private func generateEmbeddingForAsset(
        _ asset: PHAsset,
        using photoLibrary: PhotoLibraryManager
    ) async -> EmbeddingResult {
        do {
            let data = try await photoLibrary.fetchImageData(for: asset)
            let embedding = try await generateEmbedding(for: data)
            return EmbeddingResult(assetId: asset.localIdentifier, embedding: embedding)
        } catch {
            return EmbeddingResult(
                assetId: asset.localIdentifier,
                embedding: nil,
                error: error.localizedDescription
            )
        }
    }

    // MARK: - Similarity Comparison

    /// Computes the similarity between two embeddings.
    ///
    /// Uses VNFeaturePrintObservation's computeDistance method to calculate
    /// the distance between two feature vectors, then converts to a similarity score.
    ///
    /// - Parameters:
    ///   - embedding1: The first embedding Data (archived VNFeaturePrintObservation).
    ///   - embedding2: The second embedding Data (archived VNFeaturePrintObservation).
    /// - Returns: A similarity score from 0.0 (completely different) to 1.0 (identical).
    /// - Throws: `SimilarityEngineError.embeddingDecodingFailed` if embeddings cannot be decoded.
    public func computeSimilarity(embedding1: Data, embedding2: Data) throws -> Float {
        // Unarchive the feature print observations
        guard let observation1 = try? NSKeyedUnarchiver.unarchivedObject(
            ofClass: VNFeaturePrintObservation.self,
            from: embedding1
        ) else {
            throw SimilarityEngineError.embeddingDecodingFailed
        }

        guard let observation2 = try? NSKeyedUnarchiver.unarchivedObject(
            ofClass: VNFeaturePrintObservation.self,
            from: embedding2
        ) else {
            throw SimilarityEngineError.embeddingDecodingFailed
        }

        // Compute the distance between the feature prints
        var distance: Float = 0
        do {
            try observation1.computeDistance(&distance, to: observation2)
        } catch {
            throw SimilarityEngineError.embeddingDecodingFailed
        }

        // Convert distance to similarity (1.0 - distance, clamped to 0-1)
        // The distance is typically in the range 0-1 for similar images
        // and can exceed 1 for very different images
        let similarity = max(0.0, min(1.0, 1.0 - distance))

        return similarity
    }

    // MARK: - Finding Similar Pairs

    /// Finds all pairs of photos with similarity above the threshold.
    ///
    /// This method compares all pairs of embeddings and returns those
    /// that exceed the similarity threshold.
    ///
    /// - Parameters:
    ///   - embeddings: A dictionary mapping photo IDs to their embedding Data.
    ///   - threshold: The minimum similarity score to consider (default 0.95).
    /// - Returns: An array of tuples (id1, id2, similarity) for pairs above threshold.
    public func findSimilarPairs(
        embeddings: [String: Data],
        threshold: Float = 0.95
    ) -> [(String, String, Float)] {
        guard embeddings.count >= 2 else { return [] }

        var pairs: [(String, String, Float)] = []
        let ids = Array(embeddings.keys).sorted()

        // Compare all unique pairs
        for i in 0..<ids.count {
            for j in (i + 1)..<ids.count {
                let id1 = ids[i]
                let id2 = ids[j]

                guard let embedding1 = embeddings[id1],
                      let embedding2 = embeddings[id2] else {
                    continue
                }

                do {
                    let similarity = try computeSimilarity(embedding1: embedding1, embedding2: embedding2)

                    if similarity >= threshold {
                        pairs.append((id1, id2, similarity))
                    }
                } catch {
                    // Skip pairs that fail to compare
                    logger.warning("Failed to compare \(id1) and \(id2): \(error.localizedDescription)")
                }
            }
        }

        // Sort by similarity descending
        return pairs.sorted { $0.2 > $1.2 }
    }

    // MARK: - Clustering

    /// Clusters similar photos into groups using union-find algorithm.
    ///
    /// This method takes pairs of similar photos and groups them together.
    /// If A is similar to B, and B is similar to C, then A, B, and C will
    /// all be in the same group (transitive closure).
    ///
    /// - Parameters:
    ///   - pairs: An array of similar pairs (id1, id2, similarity).
    ///   - threshold: The minimum similarity to consider (used for filtering).
    /// - Returns: An array of groups, where each group is an array of photo IDs.
    public func clusterSimilarPhotos(
        pairs: [(String, String, Float)],
        threshold: Float
    ) -> [[String]] {
        guard !pairs.isEmpty else { return [] }

        // Filter pairs by threshold
        let validPairs = pairs.filter { $0.2 >= threshold }
        guard !validPairs.isEmpty else { return [] }

        // Build union-find data structure
        let unionFind = UnionFind()

        for (id1, id2, _) in validPairs {
            unionFind.union(id1, id2)
        }

        // Group by root
        var groups: [String: [String]] = [:]

        // Collect all unique IDs
        var allIds = Set<String>()
        for (id1, id2, _) in validPairs {
            allIds.insert(id1)
            allIds.insert(id2)
        }

        for id in allIds {
            let root = unionFind.find(id)
            groups[root, default: []].append(id)
        }

        // Filter to groups with 2+ members and sort
        let result = groups.values
            .filter { $0.count >= 2 }
            .map { $0.sorted() }
            .sorted { $0.first ?? "" < $1.first ?? "" }

        return result
    }

    // MARK: - Convenience Methods

    /// Finds and clusters similar photos in a single operation.
    ///
    /// This is a convenience method that combines `findSimilarPairs` and
    /// `clusterSimilarPhotos` for common use cases.
    ///
    /// - Parameters:
    ///   - embeddings: A dictionary mapping photo IDs to their embedding Data.
    ///   - threshold: The minimum similarity score (default 0.95).
    /// - Returns: An array of groups, where each group contains similar photo IDs.
    public func findSimilarGroups(
        embeddings: [String: Data],
        threshold: Float = 0.95
    ) -> [[String]] {
        let pairs = findSimilarPairs(embeddings: embeddings, threshold: threshold)
        return clusterSimilarPhotos(pairs: pairs, threshold: threshold)
    }
}

// MARK: - Union-Find Data Structure

/// A union-find (disjoint set) data structure for clustering.
private final class UnionFind {
    /// Maps each element to its parent.
    private var parent: [String: String] = [:]

    /// Stores the rank (approximate tree depth) for each root.
    private var rank: [String: Int] = [:]

    /// Finds the root of the set containing the given element.
    ///
    /// Uses path compression to flatten the tree structure.
    ///
    /// - Parameter element: The element to find.
    /// - Returns: The root of the set containing the element.
    func find(_ element: String) -> String {
        if parent[element] == nil {
            parent[element] = element
            rank[element] = 0
        }

        if parent[element] != element {
            // Path compression: point directly to root
            parent[element] = find(parent[element]!)
        }

        return parent[element]!
    }

    /// Unites the sets containing the two elements.
    ///
    /// Uses union by rank to keep trees balanced.
    ///
    /// - Parameters:
    ///   - element1: The first element.
    ///   - element2: The second element.
    func union(_ element1: String, _ element2: String) {
        let root1 = find(element1)
        let root2 = find(element2)

        if root1 == root2 {
            return
        }

        // Union by rank
        let rank1 = rank[root1] ?? 0
        let rank2 = rank[root2] ?? 0

        if rank1 < rank2 {
            parent[root1] = root2
        } else if rank1 > rank2 {
            parent[root2] = root1
        } else {
            parent[root2] = root1
            rank[root1] = rank1 + 1
        }
    }
}

// MARK: - Thread-Safe Helpers

/// A thread-safe dictionary wrapper for concurrent embedding collection.
private final class SafeEmbeddingDictionary: @unchecked Sendable {
    private var storage: [String: Data] = [:]
    private let lock = NSLock()

    func set(_ value: Data, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = value
    }

    var dictionary: [String: Data] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// A thread-safe counter for tracking progress.
private final class SafeEmbeddingCounter: @unchecked Sendable {
    private var value: Int = 0
    private let lock = NSLock()

    /// Increments the counter and returns the new value.
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}
