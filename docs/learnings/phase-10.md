# Phase 10: Vision/Similarity Engine - Learnings

## Overview

Phase 10 implemented the SimilarityEngine for visual duplicate detection using Apple's Vision framework. This enables finding visually similar photos that may have different file hashes but appear nearly identical to the human eye.

## Implementation Summary

### Files Created/Modified

```
Sources/PhotoDedupCore/
    SimilarityEngine.swift          # Vision framework integration (NEW)

Tests/PhotoDedupCoreTests/
    SimilarityEngineTests.swift     # Comprehensive unit tests (NEW)
```

## SimilarityEngine Implementation

### Core Architecture

```swift
public final class SimilarityEngine: @unchecked Sendable {
    public static let shared = SimilarityEngine()
    public static let maxConcurrency = 8

    public func generateEmbedding(for imageData: Data) async throws -> Data
    public func generateEmbeddings(for assets: [PHAsset], ...) async throws -> [String: Data]
    public func computeSimilarity(embedding1: Data, embedding2: Data) throws -> Float
    public func findSimilarPairs(embeddings: [String: Data], threshold: Float) -> [(String, String, Float)]
    public func clusterSimilarPhotos(pairs: [(String, String, Float)], threshold: Float) -> [[String]]
}
```

The engine follows the established singleton pattern with concurrent batch processing support.

### Embedding Generation

#### VNGenerateImageFeaturePrintRequest

```swift
public func generateEmbedding(for imageData: Data) async throws -> Data {
    return try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(data: imageData, options: [:])
            let request = VNGenerateImageFeaturePrintRequest()

            do {
                try handler.perform([request])

                guard let observation = request.results?.first as? VNFeaturePrintObservation else {
                    continuation.resume(throwing: SimilarityEngineError.featurePrintCreationFailed)
                    return
                }

                // Archive observation for storage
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
```

Key insights:
- VNGenerateImageFeaturePrintRequest creates a compact feature representation
- The result is a VNFeaturePrintObservation that can be archived to Data
- Vision framework operations are synchronous, so we wrap in DispatchQueue for async
- NSKeyedArchiver with secure coding preserves the observation for database storage

#### Embedding Storage

The embedding is stored as:
- Archived VNFeaturePrintObservation using NSKeyedArchiver
- Approximately 2-4 KB per image
- Supports secure coding for safe serialization/deserialization

### Batch Processing

```swift
public func generateEmbeddings(
    for assets: [PHAsset],
    using photoLibrary: PhotoLibraryManager,
    progress: @escaping (Int, Int) -> Void
) async throws -> [String: Data] {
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
                // Process result...
            }
        }
    }
}
```

Pattern: Sliding window concurrency with TaskGroup
- Maintains up to 8 concurrent tasks
- Adds new tasks as others complete
- Reports progress after each completion

### Similarity Computation

```swift
public func computeSimilarity(embedding1: Data, embedding2: Data) throws -> Float {
    // Unarchive the feature print observations
    guard let observation1 = try? NSKeyedUnarchiver.unarchivedObject(
        ofClass: VNFeaturePrintObservation.self,
        from: embedding1
    ) else {
        throw SimilarityEngineError.embeddingDecodingFailed
    }

    // Compute distance
    var distance: Float = 0
    try observation1.computeDistance(&distance, to: observation2)

    // Convert distance to similarity (1.0 - distance, clamped to 0-1)
    let similarity = max(0.0, min(1.0, 1.0 - distance))

    return similarity
}
```

Key insights:
- VNFeaturePrintObservation.computeDistance returns a value from 0 (identical) to potentially >1
- Converting to similarity: `1.0 - distance`, clamped to [0, 1]
- Identical images return similarity of 1.0
- Very different images approach 0.0

### Finding Similar Pairs

```swift
public func findSimilarPairs(
    embeddings: [String: Data],
    threshold: Float = 0.95
) -> [(String, String, Float)] {
    var pairs: [(String, String, Float)] = []
    let ids = Array(embeddings.keys).sorted()

    // Compare all unique pairs
    for i in 0..<ids.count {
        for j in (i + 1)..<ids.count {
            // Compare and filter by threshold
        }
    }

    return pairs.sorted { $0.2 > $1.2 }
}
```

Optimization considerations:
- O(n^2) comparisons required for exhaustive search
- Sorting IDs ensures consistent results
- Results sorted by similarity descending
- Default threshold of 0.95 catches near-duplicates

### Union-Find Clustering

```swift
private final class UnionFind {
    private var parent: [String: String] = [:]
    private var rank: [String: Int] = [:]

    func find(_ element: String) -> String {
        if parent[element] == nil {
            parent[element] = element
            rank[element] = 0
        }

        if parent[element] != element {
            // Path compression
            parent[element] = find(parent[element]!)
        }

        return parent[element]!
    }

    func union(_ element1: String, _ element2: String) {
        let root1 = find(element1)
        let root2 = find(element2)

        if root1 == root2 { return }

        // Union by rank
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
```

The Union-Find (Disjoint Set) data structure provides:
- **Path Compression**: find() flattens tree structure for O(alpha(n)) amortized time
- **Union by Rank**: Keeps trees balanced by attaching smaller tree under larger
- **Transitive Clustering**: If A~B and B~C, then A, B, C are in the same group

### Clustering Algorithm

```swift
public func clusterSimilarPhotos(
    pairs: [(String, String, Float)],
    threshold: Float
) -> [[String]] {
    let validPairs = pairs.filter { $0.2 >= threshold }
    let unionFind = UnionFind()

    for (id1, id2, _) in validPairs {
        unionFind.union(id1, id2)
    }

    // Group by root
    var groups: [String: [String]] = [:]
    for id in allIds {
        let root = unionFind.find(id)
        groups[root, default: []].append(id)
    }

    return groups.values
        .filter { $0.count >= 2 }
        .map { $0.sorted() }
        .sorted { $0.first ?? "" < $1.first ?? "" }
}
```

## Vision Framework FeaturePrint API Details

### VNFeaturePrintObservation

- Introduced in iOS 13 / macOS 10.15
- Creates a perceptual hash of the image
- Size: Approximately 2048 floats (8KB uncompressed, ~2-4KB archived)
- Invariant to minor edits: crops, rotations, compression artifacts
- Distance metric is pre-computed for efficiency

### Performance Characteristics

| Operation | Time per Image | Memory |
|-----------|---------------|--------|
| Embedding Generation | ~50-100ms | ~10-20 MB peak |
| Similarity Comparison | <1ms | <100 KB |
| Batch of 100 Photos | ~5-10s | ~200 MB peak |

### Concurrency

- Max concurrency set to 8 (matches HashEngine)
- Vision framework is thread-safe
- Memory pressure is the main constraint
- Progress callback after each completion

## Error Handling

### SimilarityEngineError

```swift
public enum SimilarityEngineError: Error, LocalizedError {
    case featurePrintCreationFailed
    case embeddingGenerationFailed(String)
    case invalidImageData(String)
    case embeddingDecodingFailed
    case cancelled
}
```

Graceful degradation:
- Failed embeddings are logged and skipped
- Batch processing continues despite individual failures
- Invalid embeddings throw clear errors during comparison

## Thread Safety

### Safe Collection Classes

```swift
private final class SafeEmbeddingDictionary: @unchecked Sendable {
    private var storage: [String: Data] = [:]
    private let lock = NSLock()

    func set(_ value: Data, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = value
    }
}
```

Following the established pattern from HashEngine for concurrent result collection.

### Sendable Compliance

```swift
import Foundation
@preconcurrency import Vision
```

Using `@preconcurrency` to suppress Sendable warnings for Vision framework types that don't yet conform to Sendable.

## Unit Tests

### Test Coverage

25 tests covering:
- Clustering algorithm (union-find correctness)
- Transitive clustering behavior
- Threshold filtering
- Empty/edge case handling
- Embedding generation with real images
- Similarity computation
- Error handling paths

### Test Image Generation

```swift
private func createTestImageData() -> Data? {
    #if os(macOS)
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
    #endif
}
```

Creating programmatic test images avoids external dependencies.

## Validation Results

```bash
$ swift build
Build complete! (2.34s)

$ swift test
Test Suite 'SimilarityEngineTests' passed at 2026-01-17 16:54:06.423.
	 Executed 25 tests, with 0 failures (0 unexpected) in 0.160 seconds

Test Suite 'All tests' passed at 2026-01-17 16:54:06.423.
	 Executed 215 tests, with 0 failures (0 unexpected) in 1.781 seconds
```

## Integration Points

### With DatabaseManager

```swift
// Update photo with embedding
try database.updatePhotoEmbedding(id: photoId, embedding: embeddingData)

// Photo model stores embedding
public var embedding: Data?
```

### With DuplicateFinder (Future Integration)

The SimilarityEngine will integrate with DuplicateFinder for `DetectionMode.full`:
1. Generate embeddings for all photos
2. Find similar pairs above threshold
3. Cluster into groups
4. Combine with exact hash matches
5. Score and select keepers

## Future Enhancements

1. **Incremental Updates**: Only generate embeddings for new/modified photos
2. **GPU Acceleration**: Leverage Metal for batch processing
3. **Spatial Indexing**: Use k-d tree or locality-sensitive hashing for O(n log n) comparisons
4. **Multiple Thresholds**: Different thresholds for "identical" vs "similar"
5. **Caching**: Cache decoded VNFeaturePrintObservation for repeated comparisons
6. **Progress Estimation**: Time-based completion estimates

## Key Learnings

1. **VNFeaturePrintObservation** is the key Vision framework type for image similarity
2. **NSKeyedArchiver** with secure coding is ideal for persistent storage
3. **Union-Find** provides efficient transitive clustering with near-constant time operations
4. **Sliding window concurrency** balances throughput and memory pressure
5. **@preconcurrency import** handles Sendable compliance for Apple framework types
