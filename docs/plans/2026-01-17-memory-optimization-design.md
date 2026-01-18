# Memory Optimization for Large Photo Library Scans

## Problem Summary
Full-mode scans with 45,000+ photos exhaust system memory (70GB+) during the grouping phase. The root cause is the O(n^2) pairwise comparison in `findSimilarPairs()` which loads all embeddings into memory and creates/destroys `VNFeaturePrintObservation` objects 800+ million times.

## Solution Overview
Three-layer optimization strategy:
1. **Lightweight embeddings** - Extract raw floats instead of archived VNFeaturePrintObservation objects
2. **LSH-based candidate selection** - Use Locality-Sensitive Hashing to avoid O(n^2) comparisons
3. **Batched comparison with memory barriers** - Process candidates in memory-bounded batches

**Target: Peak memory under 500MB for 45,000 photos** (well under 16GB constraint)

---

## Implementation Plan

### Step 1: Lightweight Embedding Format

**File: `Sources/PhotoDedupCore/SimilarityEngine.swift`**

Modify `generateEmbedding()` to extract raw floats:

```swift
public func generateEmbedding(for imageData: Data) async throws -> Data {
    // ... existing Vision request code ...

    guard let observation = request.results?.first as? VNFeaturePrintObservation else {
        throw SimilarityEngineError.featurePrintCreationFailed
    }

    // NEW: Extract raw float data instead of archiving the observation
    let floatCount = observation.elementCount
    var floats = [Float](repeating: 0, count: floatCount)
    observation.copyFloats(&floats, stride: 1, startingAt: 0)

    // Pack floats into Data (4 bytes per float)
    return floats.withUnsafeBytes { Data($0) }
}
```

Add helper to unpack floats for comparison:

```swift
private func unpackEmbedding(_ data: Data) -> [Float] {
    return data.withUnsafeBytes { buffer in
        Array(buffer.bindMemory(to: Float.self))
    }
}
```

Update `computeSimilarity()` to use Accelerate framework:

```swift
import Accelerate

public func computeSimilarity(embedding1: Data, embedding2: Data) throws -> Float {
    let vec1 = unpackEmbedding(embedding1)
    let vec2 = unpackEmbedding(embedding2)

    guard vec1.count == vec2.count else {
        throw SimilarityEngineError.embeddingDecodingFailed
    }

    // Euclidean distance using Accelerate (SIMD optimized)
    var diff = [Float](repeating: 0, count: vec1.count)
    vDSP_vsub(vec2, 1, vec1, 1, &diff, 1, vDSP_Length(vec1.count))

    var sumSquares: Float = 0
    vDSP_svesq(diff, 1, &sumSquares, vDSP_Length(diff.count))

    let distance = sqrt(sumSquares)

    // Normalize to 0-1 similarity (Vision distances typically 0-1.5)
    return max(0.0, min(1.0, 1.0 - distance))
}
```

### Step 2: LSH Index for Candidate Selection

**New File: `Sources/PhotoDedupCore/LSHIndex.swift`**

```swift
import Foundation
import Accelerate

/// Locality-Sensitive Hashing index for efficient similarity search
public final class LSHIndex {
    /// Number of hash tables for multi-probe
    private let numTables: Int

    /// Number of bits per hash (bucket precision)
    private let numBits: Int

    /// Random projection vectors (one per bit per table)
    private var projections: [[Float]]

    /// Hash tables: table index -> bucket hash -> set of photo IDs
    private var tables: [[UInt32: Set<String>]]

    /// Embedding dimension (set on first insert)
    private var dimension: Int?

    public init(numTables: Int = 10, numBits: Int = 16) {
        self.numTables = numTables
        self.numBits = numBits
        self.projections = []
        self.tables = Array(repeating: [:], count: numTables)
    }

    /// Initialize projections for the given dimension
    private func initializeProjections(dimension: Int) {
        self.dimension = dimension
        projections = (0..<(numTables * numBits)).map { _ in
            (0..<dimension).map { _ in Float.random(in: -1...1) }
        }
    }

    /// Compute LSH hash for an embedding
    private func computeHash(embedding: [Float], tableIndex: Int) -> UInt32 {
        var hash: UInt32 = 0
        let startIdx = tableIndex * numBits

        for bit in 0..<numBits {
            let projection = projections[startIdx + bit]
            var dotProduct: Float = 0
            vDSP_dotpr(embedding, 1, projection, 1, &dotProduct, vDSP_Length(embedding.count))

            if dotProduct >= 0 {
                hash |= (1 << bit)
            }
        }
        return hash
    }

    /// Add a photo embedding to the index
    public func insert(id: String, embedding: Data) {
        let floats = unpackEmbedding(embedding)

        if dimension == nil {
            initializeProjections(dimension: floats.count)
        }

        for tableIdx in 0..<numTables {
            let hash = computeHash(embedding: floats, tableIndex: tableIdx)
            tables[tableIdx][hash, default: []].insert(id)
        }
    }

    /// Query for candidate similar photos
    public func queryCandidates(id: String, embedding: Data) -> Set<String> {
        let floats = unpackEmbedding(embedding)
        var candidates = Set<String>()

        for tableIdx in 0..<numTables {
            let hash = computeHash(embedding: floats, tableIndex: tableIdx)
            if let bucket = tables[tableIdx][hash] {
                candidates.formUnion(bucket)
            }
        }

        candidates.remove(id) // Don't return self
        return candidates
    }

    /// Clear the index
    public func clear() {
        tables = Array(repeating: [:], count: numTables)
        dimension = nil
        projections = []
    }

    private func unpackEmbedding(_ data: Data) -> [Float] {
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
```

### Step 3: Memory-Bounded Similarity Finder

**File: `Sources/PhotoDedupCore/SimilarityEngine.swift`**

Replace `findSimilarPairs()`:

```swift
/// Finds similar pairs using LSH for candidate selection (memory-efficient)
public func findSimilarPairsLSH(
    embeddings: [String: Data],
    threshold: Float = 0.95,
    progressHandler: ((Int, Int) -> Void)? = nil
) -> [(String, String, Float)] {
    guard embeddings.count >= 2 else { return [] }

    // Phase 1: Build LSH index
    let lshIndex = LSHIndex(numTables: 10, numBits: 16)
    for (id, embedding) in embeddings {
        lshIndex.insert(id: id, embedding: embedding)
    }

    // Phase 2: Find candidates and compare
    var pairs: [(String, String, Float)] = []
    var processedPairs = Set<String>() // Avoid duplicate pair comparisons
    let ids = Array(embeddings.keys).sorted()
    var processed = 0

    for id in ids {
        autoreleasepool {
            guard let embedding = embeddings[id] else { return }

            let candidates = lshIndex.queryCandidates(id: id, embedding: embedding)

            for candidateId in candidates {
                // Create canonical pair key to avoid duplicates
                let pairKey = id < candidateId ? "\(id)|\(candidateId)" : "\(candidateId)|\(id)"
                guard !processedPairs.contains(pairKey) else { continue }
                processedPairs.insert(pairKey)

                guard let candidateEmbedding = embeddings[candidateId] else { continue }

                do {
                    let similarity = try computeSimilarity(
                        embedding1: embedding,
                        embedding2: candidateEmbedding
                    )

                    if similarity >= threshold {
                        pairs.append((id, candidateId, similarity))
                    }
                } catch {
                    // Skip failed comparisons
                }
            }
        }

        processed += 1
        if processed % 1000 == 0 {
            progressHandler?(processed, embeddings.count)
        }
    }

    return pairs.sorted { $0.2 > $1.2 }
}
```

### Step 4: Database Migration for Embedding Format

**File: `Sources/PhotoDedupCore/Database.swift`**

Add migration to handle old archived embeddings:

```swift
private func migrateEmbeddingsIfNeeded() throws {
    // Check if any embeddings are in old format (start with NSKeyedArchiver signature)
    // If so, leave them - they'll be regenerated on next scan
    // New embeddings will use lightweight format

    // For now, just clear old embeddings on schema update
    // They'll be regenerated efficiently
}
```

### Step 5: Update DuplicateFinder Integration

**File: `Sources/PhotoDedupCore/DuplicateFinder.swift`**

Update the grouping phase call:

```swift
// Replace line 454:
let similarPairs = similarityEngine.findSimilarPairs(...)

// With:
let similarPairs = similarityEngine.findSimilarPairsLSH(
    embeddings: embeddings,
    threshold: similarityThreshold
) { processed, total in
    // Optional: update progress during LSH comparison
    logger.debug("LSH comparison progress: \(processed)/\(total)")
}
```

---

## Files to Modify

1. `Sources/PhotoDedupCore/SimilarityEngine.swift` - Core changes
2. `Sources/PhotoDedupCore/LSHIndex.swift` - New file
3. `Sources/PhotoDedupCore/DuplicateFinder.swift` - Integration
4. `Sources/PhotoDedupCore/Database.swift` - Migration (optional, for clean upgrade)

---

## Memory Budget Analysis

| Component | Memory Usage (45K photos) |
|-----------|--------------------------|
| Lightweight embeddings | 45,000 x 2KB = 90 MB |
| LSH index | 45,000 x 10 tables x 4 bytes = 1.8 MB |
| Candidate pairs buffer | ~5% of pairs at a time = ~10 MB |
| Working memory | ~50 MB |
| **Total Peak** | **~150-200 MB** |

---

## Verification Plan

1. **Unit tests**: Add tests for LSHIndex with known similar/dissimilar embeddings
2. **Integration test**: Run full-mode scan on 45,000+ photo library
3. **Memory profiling**: Use Instruments to verify peak memory stays under 500MB
4. **Accuracy check**: Compare results with old O(n^2) method on subset to ensure no missed duplicates
5. **Performance benchmark**: Measure time reduction from O(n^2) to O(n * candidates)

---

## Rollback Plan

If issues arise:
- Keep `findSimilarPairs()` as fallback (rename to `findSimilarPairsBruteForce()`)
- Add config option to switch between methods
- Old embedding format can be auto-detected and regenerated

---

## Future Enhancements (Not in Scope)

- Persist LSH index to database for faster incremental scans
- Parallel LSH index building
- Multi-probe LSH for better recall
- Approximate nearest neighbor with HNSW for even faster search
