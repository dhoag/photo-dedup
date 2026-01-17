# Phase 7: Duplicate Finder (Exact Mode) - Learnings

## Overview

Phase 7 implemented the `DuplicateFinder` class, which orchestrates the complete duplicate detection workflow for exact hash-based matching. This is the central coordinator that brings together all the components built in previous phases.

## Implementation Summary

### DuplicateFinder.swift

The `DuplicateFinder` class provides:

1. **Main Scan Workflow**: Orchestrates fetch photos, hash computation, grouping, quality scoring, keeper selection, and database persistence.

2. **Checkpoint/Resume**: Saves progress periodically (every 100 photos) so interrupted scans can resume.

3. **Progress Tracking**: Reports progress through all phases with estimated completion times.

4. **Cancellation Support**: Allows graceful cancellation of ongoing scans.

### Key Components

```
DuplicateFinder
    |
    +-- PhotoLibraryManager (fetch photos)
    |
    +-- HashEngine (compute SHA-256 hashes)
    |
    +-- QualityScorer (score and select keepers)
    |
    +-- DatabaseManager (persist results)
```

## Memory Management Patterns

### Batch Processing
- PhotoLibraryManager already processes assets in batches of 500
- HashEngine uses concurrent task groups with max 8 parallel operations
- This prevents memory pressure on large photo libraries

### Progress State Class
To handle escaping closures properly, we use a `ProgressState` helper class:

```swift
private final class ProgressState: @unchecked Sendable {
    let startTime: Date
    let totalPhotos: Int
    let previouslyProcessedCount: Int
    let previousHashes: [String: String]
    let assetsToProcess: [PHAsset]

    func createCheckpoint(completedCount: Int) -> ScanCheckpoint
}
```

This pattern:
- Captures immutable state needed for progress callbacks
- Avoids capturing `inout` parameters in escaping closures
- Maintains thread safety with `@unchecked Sendable`

### Optimal Batch Sizes

| Operation | Batch Size | Rationale |
|-----------|-----------|-----------|
| Photo fetch | 500 | Balance between memory usage and fetch overhead |
| Hash concurrency | 8 | Optimal for modern Macs without memory pressure |
| Checkpoint interval | 100 | Frequent enough for resume, not too much I/O overhead |

## Checkpoint System Design

### ScanCheckpoint Structure
```swift
public struct ScanCheckpoint: Codable {
    public let processedPhotoIds: Set<String>
    public let computedHashes: [String: String]
    public let mode: DetectionMode
    public let timestamp: Date
}
```

### Serialization
- Uses JSON encoding for portability
- ISO8601 date format for timestamps
- Stored in `ScanProgress.lastCheckpoint` as a string

### Resume Flow
1. Deserialize checkpoint from JSON
2. Filter assets to only unprocessed ones
3. Continue hashing from where we left off
4. Merge new hashes with checkpoint hashes

## Error Handling

### DuplicateFinderError
- `modeNotImplemented`: For unsupported modes (visual similarity in Phase 11)
- `authorizationDenied`: Photos permission not granted
- `cancelled`: User cancelled the scan
- `databaseError`: Database operations failed
- `unexpected`: Catch-all for unexpected failures

## Testing Strategy

Since PhotoKit is unavailable in unit tests (requires actual Photos library access), we focused on:

1. **Checkpoint serialization/deserialization**: Round-trip JSON encoding
2. **Error message formatting**: All error types have proper descriptions
3. **Database integration**: Groups and members save/retrieve correctly
4. **Component integration**: HashEngine grouping, QualityScorer selection
5. **Model behavior**: DuplicateGroup helper methods (keeper, duplicatesToDelete, estimatedSavings)

Integration tests with actual Photos libraries would need:
- UI test bundle with Photos permission
- Test photos in a sandbox library

## Swift Concurrency Considerations

### @MainActor Requirements
- `scan()` and `resumeScan()` are `@MainActor` because PhotoKit authorization requires main thread
- Progress callbacks are called from worker threads

### Escaping Closure Limitations
The progress callback to `HashEngine.computeHashes()` is escaping, which means:
- Cannot capture `inout` parameters
- Cannot capture variables before declaration
- Solution: Use immutable `ProgressState` class to hold needed state

## Future Enhancements (Phase 11)

The `DetectionMode.full` mode is stubbed but not implemented. Phase 11 will add:
- Vision framework embeddings
- Similarity threshold configuration
- Visual duplicate grouping

## Performance Expectations

Based on HashEngine design (Phase 4):
- ~5 minutes for 100k photos in exact mode
- Limited by image data fetch from disk/iCloud
- SHA-256 computation is fast compared to I/O

## Files Created

- `/Sources/PhotoDedupCore/DuplicateFinder.swift` - Main orchestrator class
- `/Tests/PhotoDedupCoreTests/DuplicateFinderTests.swift` - Unit tests

## Test Results

All 190 tests pass, including 28 new tests for DuplicateFinder functionality.
