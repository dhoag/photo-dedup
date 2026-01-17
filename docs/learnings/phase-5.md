# Phase 5: Hash Engine - Learnings

## Overview

Phase 5 implemented `HashEngine` to provide SHA-256 hashing for exact duplicate detection. This class computes cryptographic hashes of photo data and groups photos with identical hashes as duplicates.

## Key Implementation Details

### CryptoKit SHA-256 Hashing

1. **Framework Choice**: Apple's CryptoKit provides hardware-accelerated SHA-256 on Apple Silicon
2. **Determinism**: SHA-256 is cryptographically deterministic - identical data always produces identical hashes
3. **Hash Format**: 64-character lowercase hexadecimal string (256 bits / 4 bits per hex char)
4. **Known Test Vectors**:
   - Empty data: `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`
   - "abc": `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`

### Implementation Pattern

```swift
import CryptoKit

func computeHash(for data: Data) -> String {
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
}
```

Key points:
- `SHA256.hash(data:)` returns a `SHA256Digest` struct
- Iterate over bytes and format each as two hex characters
- Use lowercase hex for consistency with Unix conventions

### Concurrent Batch Processing

**TaskGroup Pattern**:
- Use `withTaskGroup(of: HashResult.self)` for structured concurrency
- Limit concurrent operations with a sliding window approach
- `maxConcurrency = 8` balances throughput and memory pressure

**Thread-Safe Progress Tracking**:
```swift
private final class SafeCounter: @unchecked Sendable {
    private var value: Int = 0
    private let lock = NSLock()

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}
```

**Thread-Safe Result Collection**:
- Use `SafeDictionary` wrapper with NSLock for concurrent writes
- Collect results incrementally as tasks complete
- Return final snapshot only after all tasks finish

### Duplicate Grouping Algorithm

```swift
func findDuplicatesByHash(_ hashes: [String: String]) -> [[String]] {
    // 1. Invert the mapping: hash -> [photoIds]
    var hashToPhotoIds: [String: [String]] = [:]
    for (photoId, hash) in hashes {
        hashToPhotoIds[hash, default: []].append(photoId)
    }

    // 2. Filter to groups with 2+ photos
    let duplicateGroups = hashToPhotoIds.values
        .filter { $0.count >= 2 }
        .map { $0.sorted() }  // Consistent ordering

    return duplicateGroups.sorted { $0.first ?? "" < $1.first ?? "" }
}
```

Key decisions:
- Only return groups with 2+ photos (single photo is not a "duplicate")
- Sort photo IDs within groups for deterministic output
- Sort groups by first ID for consistent iteration order

## Performance Characteristics

### Hash Computation Speed

Measured on Apple Silicon Mac:
- **1,000 hashes of 5KB data**: ~38ms average (26,000+ hashes/second)
- **10MB single file**: ~4ms (handles large RAW files efficiently)
- **Target**: 100+ images/second easily achieved

### Memory Efficiency

- Don't load all image data at once
- Process with limited concurrency (8 parallel tasks)
- Use `Task.yield()` indirectly through TaskGroup scheduling
- Progress callback enables UI updates without blocking

### Duplicate Grouping Speed

- **10,000 photos with 500 groups**: ~10ms
- Dictionary-based grouping is O(n) time complexity
- Sorting adds O(k log k) per group but k is typically small

## Error Handling Strategy

**Graceful Degradation**:
- Failed hash computations return `HashResult` with nil hash and error message
- Batch processing continues past individual failures
- Logging via `os.log` for debugging
- Caller receives partial results (successful hashes only)

**Error Types**:
```swift
public enum HashEngineError: Error {
    case imageDataFetchFailed(String)  // Photo library access failed
    case cancelled                       // Operation was cancelled
}
```

## Live Photos and RAW+JPEG

**Live Photos**:
- `PhotoLibraryManager.fetchImageData(for:)` returns the still image component
- Video component is separate and not hashed (handled by PhotoKit configuration)

**RAW+JPEG Pairs**:
- Each format produces a different hash (different data)
- Will appear as separate photos, not duplicates
- Grouping logic in later phases will handle pairing

## Testing Approach

### Unit Tests (26 tests)

1. **Determinism**: Same data produces same hash across calls and instances
2. **Uniqueness**: Different data produces different hashes
3. **Format Validation**: 64 characters, lowercase hex only
4. **Known Vectors**: Verify against published SHA-256 test vectors
5. **Edge Cases**: Empty data, binary data, large files
6. **Grouping Logic**: Empty input, no duplicates, single/multiple groups
7. **Performance**: Measure hash speed, grouping speed

### Test Isolation

- HashEngine tests don't require Photos library access
- Use synthetic `Data` objects for hash computation tests
- Test grouping with dictionary inputs, not actual assets

## Sendable Conformance

The `HashEngine` class is marked `@unchecked Sendable` because:
1. It has no mutable state (stateless operations)
2. Internal helpers use proper synchronization (NSLock)
3. Logger is thread-safe

`HashResult` struct is `Sendable` for use in TaskGroup results.

## Next Steps for Phase 6

The HashEngine will be used by a ScanManager to:
1. Iterate through photos from PhotoLibraryManager
2. Compute hashes and store in DatabaseManager
3. Group duplicates and create DuplicateGroup records
4. Track progress via ScanProgress model

## API Summary

```swift
// Core Hashing
func computeHash(for data: Data) -> String

// Batch Processing
func computeHashes(
    for assets: [PHAsset],
    using photoLibrary: PhotoLibraryManager,
    progress: @escaping (Int, Int) -> Void
) async throws -> [String: String]

// Duplicate Detection
func findDuplicatesByHash(_ hashes: [String: String]) -> [[String]]

// Convenience
func findExactDuplicates(
    in assets: [PHAsset],
    using photoLibrary: PhotoLibraryManager,
    progress: @escaping (Int, Int) -> Void
) async throws -> (hashes: [String: String], duplicateGroups: [[String]])

// Singleton
static let shared: HashEngine

// Configuration
static let maxConcurrency: Int = 8
```
