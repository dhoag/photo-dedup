---
date: 2026-01-20T03:08:14Z
researcher: Claude
git_commit: 2f2b064f744a69ef9c750cfafc891017003fb61a
branch: main
repository: photo-dedup
topic: "CLI Scan Process Flow Documentation"
tags: [research, codebase, cli, scan, duplicate-finder]
status: complete
last_updated: 2026-01-20
last_updated_by: Claude
---

# Research: CLI Scan Process Flow Documentation

**Date**: 2026-01-20T03:08:14Z
**Researcher**: Claude
**Git Commit**: 2f2b064f744a69ef9c750cfafc891017003fb61a
**Branch**: main
**Repository**: photo-dedup

## Research Question

Walk the CLI scan processes and document the flow. Include references to source files.

## Summary

The CLI scan process is built using Swift ArgumentParser and orchestrates duplicate photo detection through a multi-phase pipeline. The entry point is `PhotoDedup.swift` which registers five subcommands including `ScanCommand`. The scan flow proceeds through authorization, photo loading, hashing (SHA-256 for exact duplicates), optional embedding generation (Vision framework for visual similarity), grouping, quality scoring, and result persistence. Progress is reported through a callback-based system rendered by `ProgressDisplay`, and checkpoint/resume functionality enables interrupted scans to continue.

## CLI Architecture

### Entry Point Structure

**PhotoDedup.swift:4-12** - Main CLI entry point using `@main` attribute and `AsyncParsableCommand`:
```
photo-dedup
├── scan     (ScanCommand.swift)
├── status   (StatusCommand.swift)
├── report   (ReportCommand.swift)
├── review   (ReviewCommand.swift)
└── clean    (CleanCommand.swift)
```

### ScanCommand Options

| Option/Flag | Type | Default | Description |
|-------------|------|---------|-------------|
| `--mode` | String | `"exact"` | Detection mode: `exact` or `full` |
| `--threshold` | Double | `0.95` | Similarity threshold (0.0-1.0) |
| `-v/--verbose` | Bool | `false` | Show detailed progress |
| `-q/--quiet` | Bool | `false` | Suppress progress output |
| `--resume` | Bool | `false` | Resume interrupted scan |
| `--fresh` | Bool | `false` | Discard checkpoint, start fresh |

Defined at `ScanCommand.swift:15-31`

## Complete Scan Flow

### Phase 1: Command Initialization

**ScanCommand.swift:54-78**

1. `run()` method called by ArgumentParser (line 55)
2. Output mode determined from flags (lines 58-64)
3. `ProgressDisplay` created with mode (line 66)
4. `DetectionMode` parsed from string (line 69)
5. `DuplicateFinder` instantiated (line 78)

### Phase 2: Checkpoint Management

**ScanCommand.swift:80-107**

1. If `--fresh` flag, clear any existing checkpoint (lines 81-84)
2. Check for incomplete scan via `finder.getIncompleteScanInfo()` (line 89)
3. If checkpoint exists and `--resume` flag, convert to JSON (line 94)
4. If checkpoint exists but no `--resume`, show options and return (lines 96-104)

### Phase 3: Scan Execution

**ScanCommand.swift:109-135**

Two paths based on checkpoint:
- **Resume path** (lines 118-125): Call `finder.resumeScan(from: checkpoint, ...)`
- **Fresh scan path** (lines 126-135): Call `finder.scan(mode:, ...)`

Both methods take a progress callback: `{ progress in display.update(progress: progress) }`

### Phase 4: Post-Scan Processing

**ScanCommand.swift:137-146**

1. Call `display.finish()` (line 137)
2. Check for errors via `finder.currentErrorReport` (line 140)
3. Print error report if errors occurred (line 142)
4. Print summary with results (line 146)

## DuplicateFinder Orchestration

### Internal Scan Phases

The `performScan()` method at **DuplicateFinder.swift:335-741** orchestrates these phases:

```
1. Authorization (351-353)
   └── Request PhotoKit authorization

2. Database Setup (355-362)
   └── Open SQLite database

3. Preparing (364-482)
   ├── Fetch photo count
   ├── Fetch all photo IDs
   ├── Clean stale database entries
   ├── Detect new/modified photos
   └── Load necessary PHAssets

4. Hashing (490-502)
   ├── Use cached hashes from database
   ├── Merge checkpoint hashes
   └── Compute new hashes via HashEngine

5. Grouping - Exact (509-523)
   └── Group photos by identical SHA-256 hash

6. Embedding (530-645) [Full mode only]
   ├── Identify photos needing embeddings
   └── Generate via SimilarityEngine

7. Grouping - Visual (595-644) [Full mode only]
   ├── Find similar pairs via LSH index
   ├── Cluster into groups
   └── Calculate similarity scores

8. Processing Groups (652-686)
   ├── Score photo quality
   └── Select keeper for each group

9. Saving Results (688-718)
   ├── Persist duplicate groups
   ├── Save photos with hashes/embeddings
   ├── Save scan metadata
   └── Delete checkpoint

10. Complete (704-708)
    └── Set phase to .complete
```

### Checkpoint/Resume System

**Checkpoint Data Structure** (`ScanCheckpoint`, DuplicateFinder.swift:43-93):
- `processedPhotoIds: Set<String>` - Photos that have been hashed
- `computedHashes: [String: String]` - Hash results (photo ID -> hash)
- `embeddedPhotoIds: Set<String>` - Photos that have been embedded
- `mode: DetectionMode` - Detection mode in use
- `phase: ScanProgress.Phase` - Current phase when checkpoint created
- `timestamp: Date` - Checkpoint creation time

**Checkpoint Creation**:
- Created every 50 photos during hashing (lines 863-870)
- Created every 50 photos during embedding (lines 1011-1018)
- Persisted via `database.saveCheckpoint()` (line 869, 1017)

**Resume Logic** (lines 435-459):
- Photos in checkpoint AND database: skip entirely
- Photos in checkpoint but NOT database: fetch and re-hash
- Checkpoint hashes merged at lines 793-800

## Hash Engine (Exact Duplicate Detection)

**HashEngine.swift**

### Hash Computation

**Lines 118-121**: SHA-256 computation via CryptoKit:
1. Take raw image `Data` as input
2. Compute `SHA256.hash(data: data)`
3. Convert to 64-character lowercase hex string

### Batch Processing

**Lines 140-223**: Concurrent processing flow:
1. Create thread-safe collections (SafeDictionary, SafeCounter)
2. Use `withTaskGroup` with max 8 concurrent tasks (line 102)
3. Each task calls `computeHashForAsset()` (line 189)
4. Throttle progress updates to 100ms intervals (line 162)

### Single Asset Flow

**Lines 305-363**: `computeHashForAsset()`:
1. Call `photoLibrary.fetchImageDataWithFallback()` (line 312)
2. Compute SHA-256 hash (line 318)
3. Handle corrupted images and iCloud fallbacks
4. Return `HashResult` with hash, status flags, and any errors

### Duplicate Grouping

**Lines 376-394**: `findDuplicatesByHash()`:
1. Group photo IDs by hash value (lines 379-385)
2. Filter to groups with 2+ photos (line 389)
3. Return sorted array of photo ID groups

## Similarity Engine (Visual Duplicate Detection)

**SimilarityEngine.swift**

### Embedding Generation

**Lines 142-173**: Vision framework integration:
1. Create `VNImageRequestHandler` from image data
2. Execute `VNGenerateImageFeaturePrintRequest`
3. Extract `VNFeaturePrintObservation` float array
4. Return packed `Data` for memory efficiency

### Similarity Computation

**Lines 293-314**: Euclidean distance calculation:
1. Unpack embeddings to `[Float]` arrays
2. Use Accelerate framework for SIMD operations
3. Compute element-wise difference via `vDSP_vsub()`
4. Calculate sum of squares via `vDSP_svesq()`
5. Convert distance to similarity: `1.0 - distance`

### LSH-Based Pair Detection

**Lines 359-438**: `findSimilarPairsLSH()`:
1. Build `LSHIndex` with 10 tables, 16 bits per hash (line 370)
2. Insert all embeddings into index
3. Query candidates for each photo (line 393)
4. Compare exact similarity for candidates above threshold
5. Return sorted pairs by similarity

### Clustering

**Lines 502-541**: `clusterSimilarPhotos()`:
1. Filter pairs above threshold (line 509)
2. Use Union-Find data structure for clustering (line 513)
3. Union all similar pairs (line 516)
4. Group photos by their root in Union-Find
5. Return groups with 2+ members

## LSH Index (Locality-Sensitive Hashing)

**LSHIndex.swift**

### Structure

- 10 hash tables for multi-probing (line 37)
- 16 bits per hash (line 41)
- Random projection vectors (line 45)

### Hash Computation

**Lines 101-119**:
1. For each bit, compute dot product with projection vector
2. Use Accelerate `vDSP_dotpr()` for SIMD optimization
3. Set bit to 1 if dot product >= 0
4. Return 32-bit hash identifying bucket

### Query Operation

**Lines 165-188**:
1. Compute hash for query embedding across all tables
2. Union all bucket contents
3. Return candidate set (excluding self)

## Progress Display System

### ScanProgress Model

**Models.swift:294-379**

**Properties**:
- `totalPhotos`, `processedPhotos` - Count tracking
- `phase: Phase` - Current scan phase
- `startedAt`, `estimatedCompletion` - Timing
- `cachedHashCount`, `newHashCount` - Hash cache stats
- `cachedEmbeddingCount`, `newEmbeddingCount` - Embedding cache stats
- `loadingStartedAt`, `estimatedLoadTime` - Time-based progress

**Phases** (lines 334-341):
1. `.preparing` - Initial setup
2. `.loading` - Loading photo IDs
3. `.hashing` - Computing hashes
4. `.embedding` - Computing Vision embeddings
5. `.grouping` - Finding duplicate groups
6. `.complete` - Scan finished

### ProgressDisplay Rendering

**ProgressDisplay.swift**

**Output Modes** (lines 5-14):
- `.normal` - Progress bar with percentage
- `.verbose` - Detailed per-phase info with cache stats
- `.quiet` - Minimal output

**Progress Bar** (lines 307-320):
- 20 characters wide (line 25)
- Uses `=` for filled, `>` for head, space for empty
- Example: `========>           `

**Phase Transitions** (lines 262-301):
- Print completion time for previous phase
- Show cache statistics for hashing/embedding
- Print "Starting..." for new phase

**Terminal Control**:
- TTY detection at line 69: `isatty(STDOUT_FILENO)`
- ANSI escape for line clearing: `\r\u{001B}[K` (line 326)
- Non-TTY fallback: print every 10% instead of in-place updates

## Concurrency Model

Both HashEngine and SimilarityEngine use the same patterns:

### Thread-Safe Primitives

- `SafeDictionary` - NSLock-wrapped dictionary
- `SafeCounter` - NSLock-wrapped counter with atomic increment
- `SafeSet` - NSLock-wrapped set
- `SafeDate` - NSLock-wrapped timestamp

### Task Group Pattern

```swift
withTaskGroup(of: Result.self) { group in
    var activeCount = 0
    while !assets.isEmpty || activeCount > 0 {
        // Add tasks up to maxConcurrency (8)
        while activeCount < maxConcurrency && !assets.isEmpty {
            group.addTask { ... }
            activeCount += 1
        }
        // Wait for any task to complete
        if let result = await group.next() {
            activeCount -= 1
            // Process result
        }
    }
}
```

### Cancellation

- Check `Task.isCancelled` before spawning tasks
- Call `group.cancelAll()` on cancellation
- Throw `DuplicateFinderError.cancelled`

## Code References

### CLI Layer
- `Sources/photo-dedup/PhotoDedup.swift:4-12` - Main entry point
- `Sources/photo-dedup/Commands/ScanCommand.swift:6-280` - Scan command implementation
- `Sources/photo-dedup/Utilities/ProgressDisplay.swift:20-451` - Progress rendering

### Core Layer
- `Sources/PhotoDedupCore/DuplicateFinder.swift:8-38` - Error types
- `Sources/PhotoDedupCore/DuplicateFinder.swift:43-93` - ScanCheckpoint struct
- `Sources/PhotoDedupCore/DuplicateFinder.swift:206-230` - scan() method
- `Sources/PhotoDedupCore/DuplicateFinder.swift:244-266` - resumeScan() method
- `Sources/PhotoDedupCore/DuplicateFinder.swift:335-741` - performScan() implementation
- `Sources/PhotoDedupCore/HashEngine.swift:118-121` - SHA-256 computation
- `Sources/PhotoDedupCore/HashEngine.swift:140-223` - Batch hash processing
- `Sources/PhotoDedupCore/HashEngine.swift:376-394` - Duplicate grouping
- `Sources/PhotoDedupCore/SimilarityEngine.swift:142-173` - Vision embedding generation
- `Sources/PhotoDedupCore/SimilarityEngine.swift:293-314` - Similarity computation
- `Sources/PhotoDedupCore/SimilarityEngine.swift:359-438` - LSH pair detection
- `Sources/PhotoDedupCore/SimilarityEngine.swift:502-541` - Clustering
- `Sources/PhotoDedupCore/LSHIndex.swift:101-119` - LSH hash computation
- `Sources/PhotoDedupCore/Models.swift:294-379` - ScanProgress model
- `Sources/PhotoDedupCore/QualityScorer.swift` - Photo quality scoring

## Architecture Documentation

### Data Flow

```
User invokes: photo-dedup scan [options]
                    │
                    ▼
           ScanCommand.run()
                    │
           ┌───────┴───────┐
           │               │
           ▼               ▼
    Fresh Scan      Resume Scan
           │               │
           └───────┬───────┘
                   ▼
        DuplicateFinder.performScan()
                   │
    ┌──────────────┼──────────────┐
    │              │              │
    ▼              ▼              ▼
PhotoLibrary   HashEngine   SimilarityEngine
(PhotoKit)     (SHA-256)    (Vision/LSH)
    │              │              │
    └──────────────┼──────────────┘
                   ▼
            DatabaseManager
            (GRDB/SQLite)
                   │
                   ▼
             ScanResult
                   │
                   ▼
           printSummary()
```

### Detection Modes

| Mode | HashEngine | SimilarityEngine | Use Case |
|------|------------|------------------|----------|
| `exact` | Yes | No | Identical byte-for-byte copies |
| `full` | Yes | Yes | Visual similarity detection |

### Error Handling

`DuplicateFinderError` types (DuplicateFinder.swift:8-38):
- `.authorizationDenied` - PhotoKit access denied
- `.modeNotImplemented(DetectionMode)` - Unsupported mode
- `.cancelled` - User cancelled scan
- `.databaseError(String)` - Database operation failed
- `.unexpected(String)` - Unexpected error

Each error type has specific handling in `ScanCommand.handleDuplicateFinderError()` at lines 233-280.

## Historical Context (from thoughts/)

- `thoughts/shared/research/2026-01-18-architecture-overview.md` - Related architecture documentation
- `thoughts/shared/plans/2026-01-18-incremental-hashing.md` - Incremental hashing implementation plan
- `thoughts/shared/plans/2026-01-19-improve-cli-loading-progress.md` - CLI progress improvements
- `thoughts/shared/plans/2026-01-19-fix-checkpoint-and-embedding-defects.md` - Checkpoint system fixes

## Related Research

- `thoughts/shared/research/2026-01-18-architecture-overview.md` - Overall architecture including CLI and macOS app

## Open Questions

None identified during this research.
