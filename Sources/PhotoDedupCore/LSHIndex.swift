import Foundation
import Accelerate

// MARK: - LSH Index

/// Locality-Sensitive Hashing index for efficient similarity search.
///
/// LSH provides approximate nearest neighbor search by hashing similar vectors
/// to the same buckets with high probability. This enables sub-linear time
/// complexity for finding candidate similar pairs.
///
/// ## Algorithm Overview
/// 1. Random projection vectors are generated for each hash bit
/// 2. For each embedding, compute dot products with projections
/// 3. If dot product >= 0, set bit to 1, otherwise 0
/// 4. Similar embeddings hash to the same bucket with high probability
/// 5. Multiple hash tables increase recall by reducing false negatives
///
/// ## Usage
/// ```swift
/// let index = LSHIndex(numTables: 10, numBits: 16)
///
/// // Insert embeddings
/// for (id, embedding) in embeddings {
///     index.insert(id: id, embedding: embedding)
/// }
///
/// // Query for candidates
/// let candidates = index.queryCandidates(id: "photo1", embedding: embedding1)
/// ```
public final class LSHIndex {

    // MARK: - Properties

    /// Number of hash tables for multi-probe.
    /// More tables increase recall but use more memory.
    private let numTables: Int

    /// Number of bits per hash (bucket precision).
    /// More bits reduce collisions but may reduce recall.
    private let numBits: Int

    /// Random projection vectors (one per bit per table).
    /// Shape: [numTables * numBits][dimension]
    private var projections: [[Float]]

    /// Hash tables: table index -> bucket hash -> set of photo IDs.
    private var tables: [[UInt32: Set<String>]]

    /// Embedding dimension (set on first insert).
    private var dimension: Int?

    // MARK: - Initialization

    /// Creates a new LSH index with the specified parameters.
    ///
    /// - Parameters:
    ///   - numTables: Number of hash tables for multi-probe (default 10).
    ///                Higher values increase recall but use more memory.
    ///   - numBits: Number of bits per hash (default 16).
    ///              Higher values reduce false positives but may reduce recall.
    public init(numTables: Int = 10, numBits: Int = 16) {
        self.numTables = numTables
        self.numBits = numBits
        self.projections = []
        self.tables = Array(repeating: [:], count: numTables)
    }

    // MARK: - Projection Initialization

    /// Initializes random projection vectors for the given embedding dimension.
    ///
    /// Each projection vector has `dimension` elements drawn from a uniform
    /// distribution on [-1, 1]. These projections define the hyperplanes
    /// that partition the embedding space.
    ///
    /// - Parameter dimension: The dimensionality of the embeddings.
    private func initializeProjections(dimension: Int) {
        self.dimension = dimension

        let totalProjections = numTables * numBits
        projections = (0..<totalProjections).map { _ in
            (0..<dimension).map { _ in Float.random(in: -1...1) }
        }
    }

    // MARK: - Hash Computation

    /// Computes the LSH hash for an embedding in a specific table.
    ///
    /// For each bit position, computes the dot product of the embedding
    /// with the corresponding random projection vector. If the dot product
    /// is non-negative, the bit is set to 1; otherwise, it remains 0.
    ///
    /// Uses Accelerate framework's `vDSP_dotpr` for SIMD-optimized dot products.
    ///
    /// - Parameters:
    ///   - embedding: The embedding vector as an array of floats.
    ///   - tableIndex: The index of the hash table (0 to numTables-1).
    /// - Returns: A 32-bit hash value representing the bucket assignment.
    private func computeHash(embedding: [Float], tableIndex: Int) -> UInt32 {
        var hash: UInt32 = 0
        let startIdx = tableIndex * numBits
        let count = vDSP_Length(embedding.count)

        for bit in 0..<numBits {
            let projection = projections[startIdx + bit]
            var dotProduct: Float = 0

            // SIMD-optimized dot product using Accelerate
            vDSP_dotpr(embedding, 1, projection, 1, &dotProduct, count)

            if dotProduct >= 0 {
                hash |= (1 << bit)
            }
        }

        return hash
    }

    // MARK: - Index Operations

    /// Adds a photo embedding to the index.
    ///
    /// The photo is inserted into all hash tables at positions determined
    /// by its LSH hash values. On first insert, random projections are
    /// initialized based on the embedding dimension.
    ///
    /// - Parameters:
    ///   - id: The unique identifier for the photo (typically asset.localIdentifier).
    ///   - embedding: The photo's embedding as packed float Data.
    public func insert(id: String, embedding: Data) {
        let floats = unpackEmbedding(embedding)

        // Skip empty embeddings
        guard !floats.isEmpty else { return }

        // Validate dimension consistency (after initialization)
        if let dim = dimension, floats.count != dim {
            return // Skip embeddings with inconsistent dimensions
        }

        // Initialize projections on first insert
        if dimension == nil {
            initializeProjections(dimension: floats.count)
        }

        // Insert into all hash tables
        for tableIdx in 0..<numTables {
            let hash = computeHash(embedding: floats, tableIndex: tableIdx)
            tables[tableIdx][hash, default: []].insert(id)
        }
    }

    /// Queries for candidate similar photos.
    ///
    /// Returns all photos that share at least one hash bucket with the query
    /// across any of the hash tables. These candidates should then be verified
    /// using exact similarity computation.
    ///
    /// - Parameters:
    ///   - id: The query photo's identifier (used to exclude self from results).
    ///   - embedding: The query photo's embedding as packed float Data.
    /// - Returns: A set of photo IDs that are candidate matches (excluding the query ID).
    public func queryCandidates(id: String, embedding: Data) -> Set<String> {
        let floats = unpackEmbedding(embedding)

        // Skip empty or mismatched embeddings
        guard !floats.isEmpty, floats.count == dimension else {
            return Set<String>()
        }

        var candidates = Set<String>()

        // Collect candidates from all hash tables
        for tableIdx in 0..<numTables {
            let hash = computeHash(embedding: floats, tableIndex: tableIdx)

            if let bucket = tables[tableIdx][hash] {
                candidates.formUnion(bucket)
            }
        }

        // Remove self from candidates
        candidates.remove(id)

        return candidates
    }

    /// Clears all data from the index.
    ///
    /// Removes all indexed photos and resets the projection vectors.
    /// The index can be reused after clearing.
    public func clear() {
        tables = Array(repeating: [:], count: numTables)
        dimension = nil
        projections = []
    }

    // MARK: - Embedding Helpers

    /// Unpacks raw float data from a lightweight embedding.
    ///
    /// - Parameter data: The embedding data containing packed floats.
    /// - Returns: An array of Float values extracted from the data.
    private func unpackEmbedding(_ data: Data) -> [Float] {
        return data.withUnsafeBytes { buffer in
            Array(buffer.bindMemory(to: Float.self))
        }
    }
}
