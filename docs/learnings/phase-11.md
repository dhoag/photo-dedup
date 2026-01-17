# Phase 11: Full Mode Duplicate Finder

## Overview

Phase 11 implements full mode duplicate detection in the DuplicateFinder class. This mode combines exact hash matching with visual similarity detection using embeddings from the SimilarityEngine. Full mode finds both identical duplicates and visually similar photos that may have been edited, resized, or compressed differently.

## Implementation Details

### 1. SimilarityEngine Dependency

Added SimilarityEngine as a dependency to DuplicateFinder:

```swift
private let similarityEngine: SimilarityEngine

public init(
    photoLibrary: PhotoLibraryManager = .shared,
    hashEngine: HashEngine = .shared,
    similarityEngine: SimilarityEngine = .shared,  // New
    qualityScorer: QualityScorer = QualityScorer(),
    database: DatabaseManager = .shared
)
```

### 2. Full Mode Scan Workflow

The scan() method now supports full mode with four phases:

1. **Phase 1: Hashing** - Compute SHA-256 hashes for all photos (existing logic)
2. **Phase 2: Find Exact Groups** - Group photos with identical hashes
3. **Phase 3: Embedding Generation** - Generate Vision framework embeddings for non-exact-duplicate photos
4. **Phase 4: Visual Similarity** - Find visually similar photos using cosine similarity
5. **Phase 5: Group Merging** - Merge exact and visual groups, avoiding duplicates

### 3. Progress Tracking

Updated ScanProgress.Phase to include the embedding phase:

```swift
public enum Phase: String, Codable {
    case hashing
    case embedding  // New for full mode
    case grouping
    case complete
}
```

Progress flow in full mode:
- hashing (typically fast, ~1-5 min for 100k photos)
- embedding (slowest, ~30-60 min for 100k photos)
- grouping (fast, < 1 min)
- complete

### 4. Similarity Threshold Support

Added `similarityThreshold` parameter to scan():

```swift
public func scan(
    mode: DetectionMode,
    similarityThreshold: Float = 0.95,  // New
    progressHandler: @escaping (ScanProgress) -> Void
) async throws -> ScanResult
```

- Default threshold: 0.95 (95% similarity)
- Higher values = stricter matching (fewer false positives)
- Lower values = more matches (may include false positives)
- Stored in ScanResult for reference

### 5. Incremental Processing

Full mode supports incremental embedding generation:

1. **Database Check** - Checks for existing embeddings in the database
2. **Checkpoint Check** - Checks for embeddings from checkpoint (resume)
3. **Skip Exact Duplicates** - Photos in exact duplicate groups are skipped
4. **Only Generate Missing** - Only generates embeddings for photos that need them

This makes subsequent full scans much faster (only new photos need embedding).

### 6. Checkpoint System Updates

Extended ScanCheckpoint to support full mode:

```swift
public struct ScanCheckpoint: Codable, Equatable {
    public let processedPhotoIds: Set<String>
    public let computedHashes: [String: String]
    public let embeddedPhotoIds: Set<String>  // New
    public let mode: DetectionMode
    public let phase: ScanProgress.Phase  // New
    public let timestamp: Date
}
```

Checkpoints are saved during both hashing and embedding phases.

### 7. Group Merging

Visual groups are filtered to avoid overlap with exact groups:

```swift
private func filterVisualGroups(
    visualGroups: [[String]],
    exactGroupPhotoIds: Set<String>
) -> [[String]]
```

Groups are saved with the appropriate mode:
- Exact groups: `mode = .exact`, `similarity = nil`
- Visual groups: `mode = .full`, `similarity = <average>`

## Key Design Decisions

### 1. Sequential Phase Execution

Phases execute sequentially rather than in parallel because:
- Embedding generation excludes photos in exact groups (need exact groups first)
- Memory constraints (embedding uses significant memory)
- Progress tracking clarity

### 2. Excluding Exact Duplicates from Embedding

Photos in exact duplicate groups are excluded from embedding generation because:
- They are already identified as duplicates
- Saves significant processing time
- Reduces memory usage
- Exact matches are more reliable than visual similarity

### 3. Separate Group Storage

Exact and visual groups are stored separately with their mode to:
- Allow UI to distinguish between "exact same" and "visually similar"
- Enable different confidence thresholds per mode
- Support filtering by match type

## Performance Characteristics

### Time Estimates (approximate)

| Library Size | Exact Mode | Full Mode |
|-------------|------------|-----------|
| 1,000 photos | ~30 sec | ~5 min |
| 10,000 photos | ~5 min | ~30 min |
| 100,000 photos | ~30 min | ~2-4 hours |

### Resource Usage

- **Memory**: Embedding generation is memory-intensive (~2-4 GB for large libraries)
- **CPU**: Embedding uses all available cores
- **Disk**: Embeddings stored in database (~2KB per photo)

### Optimization Notes

1. Incremental processing: Second full scan only processes new photos
2. Batch processing: Hashing and embedding use batched processing
3. Checkpoint support: Can resume interrupted scans
4. Concurrency: Uses `SimilarityEngine.maxConcurrency` (8) for embedding

## Testing

Added tests for:
- Checkpoint serialization with embedding data
- ScanResult with full mode and similarity threshold
- Visual duplicate group saving and retrieval
- Mixed mode groups (exact + visual)
- ScanProgress embedding phase
- SimilarityEngine integration

## Usage Example

```swift
let finder = DuplicateFinder()

// Full mode with custom threshold
let result = try await finder.scan(
    mode: .full,
    similarityThreshold: 0.90  // More permissive
) { progress in
    switch progress.phase {
    case .hashing:
        print("Hashing: \(progress.progress * 100)%")
    case .embedding:
        print("Generating embeddings...")
    case .grouping:
        print("Finding similar photos...")
    case .complete:
        print("Scan complete!")
    }
}

print("Found \(result.duplicateGroupCount) groups")
print("Threshold used: \(result.similarityThreshold ?? 0.95)")
```

## Files Changed

- `Sources/PhotoDedupCore/DuplicateFinder.swift` - Main implementation
- `Tests/PhotoDedupCoreTests/DuplicateFinderTests.swift` - Unit tests

## Lessons Learned

1. **Memory Management**: Large photo libraries require careful memory management during embedding generation. Using incremental processing and excluding already-processed photos helps.

2. **Progress Granularity**: The embedding phase benefits from separate progress tracking since it's typically the slowest phase.

3. **Checkpoint Complexity**: Supporting resume for multi-phase operations requires tracking phase-specific state (e.g., embeddedPhotoIds).

4. **Group Merging**: Careful filtering is needed to avoid photos appearing in both exact and visual groups.

5. **Threshold Tuning**: The default 0.95 threshold balances accuracy and recall well. Users with specific needs can adjust.
