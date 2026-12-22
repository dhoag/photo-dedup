# Incremental Hashing Implementation Plan

## Overview

Optimize the photo scanning pipeline to only hash new and modified photos on subsequent runs, rather than re-hashing the entire library every time. This significantly reduces scan time for users who have already completed an initial scan.

## Current State Analysis

**Current Flow (every scan):**
1. Fetch ALL photos from PhotoKit → `[PHAsset]`
2. Hash ALL photos (no caching across sessions)
3. Save hashes to database
4. Find duplicates by hash

**What the database already stores:**
- `photos` table with `id`, `hash`, `indexedAt` columns
- Hashes ARE saved, but never used to skip already-hashed photos

**The incremental pattern already exists for embeddings** (`DuplicateFinder.swift:707-714`):
```swift
let existingPhotos = try database.fetchAllPhotos()
for photo in existingPhotos {
    if let embedding = photo.embedding {
        existingEmbeddings[photo.id] = embedding
    }
}
```

**What's missing:**
- `modificationDate` field to detect edited photos
- Incremental logic for hashing (similar to embeddings)
- Cleanup logic for deleted photos

### Key Discoveries:
- `PHAsset.modificationDate` provides the modification timestamp
- `PhotoMetadata` struct doesn't capture modificationDate (`PhotoLibrary.swift:12-76`)
- `Photo` model doesn't have modificationDate field (`Models.swift:34-103`)
- `--fresh` flag exists in CLI (`ScanCommand.swift:109`) but only clears checkpoint, not photo hashes

## Desired End State

On subsequent scans:
1. **New photos**: Hash them (not in database)
2. **Modified photos**: Re-hash them (`modificationDate > indexedAt`)
3. **Unchanged photos**: Use cached hash from database
4. **Deleted photos**: Remove from database (no longer in PhotoKit)

**Expected Performance Improvement:**
- Initial scan: No change (must hash everything)
- Subsequent scans with few changes: 90%+ faster
- Library with no changes: Near-instant completion of hashing phase

### Verification:
1. Run a full scan on a library
2. Run scan again with no changes → hashing phase should be nearly instant
3. Add 1 new photo, run scan → only 1 photo should be hashed
4. Edit a photo in Photos.app, run scan → that photo should be re-hashed
5. Delete a photo in Photos.app, run scan → database entry should be cleaned up
6. Run with `--fresh` (CLI) or "Fresh Scan" (GUI) → all photos should be re-hashed

## What We're NOT Doing

- Changing the duplicate detection algorithm
- Adding PhotoKit change observers (real-time monitoring)
- Optimizing the loading phase (fetching PHAssets) - this is already reasonably fast
- Changing how embeddings work (already incremental)

## Implementation Approach

1. Add `modificationDate` to data models and database schema
2. Implement incremental hash logic in `DuplicateFinder`
3. Add stale entry cleanup
4. Add "Fresh Scan" option to GUI
5. Update progress reporting to distinguish cached vs. computed

---

## Phase 1: Add modificationDate to Data Model

### Overview
Add the `modificationDate` field throughout the data layer to track when photos were last modified in the Photos library.

### Changes Required:

#### 1. Add modificationDate to PhotoMetadata
**File**: `Sources/PhotoDedupCore/PhotoLibrary.swift`
**Changes**: Add field to struct and update initializer

In `PhotoMetadata` struct (around line 12):
```swift
public struct PhotoMetadata: Equatable, Sendable {
    /// Width in pixels.
    public let pixelWidth: Int

    /// Height in pixels.
    public let pixelHeight: Int

    /// Original creation date from photo metadata.
    public let creationDate: Date?

    /// When the photo was last modified in Photos.app.
    public let modificationDate: Date?

    // ... rest of existing fields
}
```

Update the initializer and add `modificationDate` parameter.

#### 2. Update fetchMetadata to capture modificationDate
**File**: `Sources/PhotoDedupCore/PhotoLibrary.swift`
**Changes**: Update `fetchMetadata(for:)` method (around line 673)

```swift
return PhotoMetadata(
    pixelWidth: asset.pixelWidth,
    pixelHeight: asset.pixelHeight,
    creationDate: asset.creationDate,
    modificationDate: asset.modificationDate,  // ADD THIS
    fileSize: fileSize,
    // ... rest unchanged
)
```

#### 3. Add modificationDate to Photo model
**File**: `Sources/PhotoDedupCore/Models.swift`
**Changes**: Add field to Photo struct

In `Photo` struct (around line 34):
```swift
/// When this photo was last modified in Photos.app
public var modificationDate: Date?
```

Update the Columns enum (around line 110):
```swift
public enum Columns: String, ColumnExpression {
    case id, hash, embedding, qualityScore, pixelCount, fileSize, createdAt, indexedAt
    case isLivePhoto, isRAW, isIncomplete, usedThumbnail, pairedPhotoId
    case modificationDate  // ADD THIS
}
```

#### 4. Add database migration for modificationDate
**File**: `Sources/PhotoDedupCore/Database.swift`
**Changes**: Add new migration (after v3_addScanCheckpoint)

```swift
migrator.registerMigration("v4_addModificationDate") { db in
    try db.alter(table: "photos") { t in
        t.add(column: "modificationDate", .datetime)
    }
}
```

#### 5. Update createPhotoModel
**File**: `Sources/PhotoDedupCore/PhotoLibrary.swift`
**Changes**: Pass modificationDate when creating Photo

In `createPhotoModel(from:metadata:)` (around line 942):
```swift
return Photo(
    id: asset.localIdentifier,
    hash: nil,
    embedding: nil,
    qualityScore: nil,
    pixelCount: meta.pixelCount,
    fileSize: meta.fileSize,
    createdAt: meta.creationDate,
    modificationDate: meta.modificationDate,  // ADD THIS
    indexedAt: Date(),
    // ... rest unchanged
)
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] All existing tests pass: `swift test`
- [x] Database migration applies cleanly (test by running app)

#### Manual Verification:
- [x] N/A - No behavioral changes yet

**Implementation Note**: After completing this phase, proceed to Phase 2.

---

## Phase 2: Implement Incremental Hash Logic

### Overview
Modify `computeHashesWithCheckpoint` to leverage cached hashes from the database for photos that haven't changed.

### Changes Required:

#### 1. Update computeHashesWithCheckpoint method
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Add incremental logic at the start of `computeHashesWithCheckpoint` (around line 607)

Replace the current implementation with:

```swift
/// Computes hashes for all assets, supporting checkpoint/resume AND incremental processing.
private func computeHashesWithCheckpoint(
    assets: [PHAsset],
    checkpoint: ScanCheckpoint?,
    mode: DetectionMode,
    initialProgress: ScanProgress,
    progressHandler: @escaping (ScanProgress) -> Void
) async throws -> ([String: String], [String: Photo], ScanProgress) {
    // Initialize with checkpoint data if available
    var hashes = checkpoint?.computedHashes ?? [:]
    let sessionProcessedIds = checkpoint?.processedPhotoIds ?? Set<String>()
    var photosDict: [String: Photo] = [:]
    var progress = initialProgress

    // INCREMENTAL PROCESSING: Get existing photos from database
    let existingPhotos = try database.fetchAllPhotos()
    var existingPhotosByID: [String: Photo] = [:]
    for photo in existingPhotos {
        existingPhotosByID[photo.id] = photo
    }

    logger.info("Found \(existingPhotos.count) existing photos in database")

    // Build current asset ID set for stale detection
    let currentAssetIds = Set(assets.map { $0.localIdentifier })

    // Create Photo models for all assets and classify them
    var assetsToHash: [PHAsset] = []
    var cachedHashCount = 0

    for asset in assets {
        let assetId = asset.localIdentifier

        // Create photo model with current metadata
        let photo = photoLibrary.createPhotoModel(from: asset)
        photosDict[assetId] = photo

        // Check if we already have this photo hashed
        if let existingPhoto = existingPhotosByID[assetId],
           let existingHash = existingPhoto.hash {

            // Check if photo was modified since we last indexed it
            let needsRehash: Bool
            if let modDate = asset.modificationDate,
               let indexDate = existingPhoto.indexedAt {
                needsRehash = modDate > indexDate
            } else {
                // If we can't determine, assume it hasn't changed
                needsRehash = false
            }

            if needsRehash {
                // Photo was modified - needs re-hashing
                assetsToHash.append(asset)
                logger.debug("Photo \(assetId) modified since indexing, will re-hash")
            } else {
                // Use cached hash
                hashes[assetId] = existingHash
                photosDict[assetId]?.hash = existingHash
                cachedHashCount += 1
            }
        } else if sessionProcessedIds.contains(assetId) {
            // Already processed in this session (from checkpoint)
            // Hash should already be in the hashes dict from checkpoint
        } else {
            // New photo - needs hashing
            assetsToHash.append(asset)
        }
    }

    logger.info("Incremental scan: \(cachedHashCount) cached, \(assetsToHash.count) to hash")

    if !assetsToHash.isEmpty {
        // Track progress state for checkpoint creation
        let progressState = HashProgressState(
            startTime: initialProgress.startedAt,
            totalPhotos: initialProgress.totalPhotos,
            previouslyProcessedCount: cachedHashCount,
            previousHashes: hashes,
            assetsToProcess: assetsToHash,
            mode: mode
        )

        // Compute hashes with progress tracking
        let newHashes = try await hashEngine.computeHashes(
            for: assetsToHash,
            using: photoLibrary
        ) { [weak self] completed, total in
            guard let self = self else { return }

            // Update progress (include cached photos in count)
            let totalProcessed = cachedHashCount + completed
            var currentProgress = ScanProgress(
                totalPhotos: progressState.totalPhotos,
                processedPhotos: totalProcessed,
                phase: .hashing,
                startedAt: progressState.startTime,
                estimatedCompletion: self.estimateCompletion(
                    startTime: progressState.startTime,
                    processed: completed,
                    total: total
                )
            )

            // Create checkpoint periodically
            if completed > 0 && completed % Self.checkpointInterval == 0 {
                let checkpointData = progressState.createCheckpoint(completedCount: completed)
                currentProgress.lastCheckpoint = checkpointData.toJSON()
            }

            progressHandler(currentProgress)
        }

        // Merge new hashes
        hashes.merge(newHashes) { _, new in new }

        // Update final progress
        progress.processedPhotos = assets.count
    } else {
        logger.info("All \(assets.count) photos already have cached hashes")
        progress.processedPhotos = assets.count
        progressHandler(progress)
    }

    // Update photos with their hashes
    for (photoId, hash) in hashes {
        photosDict[photoId]?.hash = hash
    }

    return (hashes, photosDict, progress)
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] First scan runs normally (all photos hashed)
- [ ] Second scan with no changes: hashing phase completes near-instantly
- [ ] Add a photo, scan: only new photo is hashed
- [ ] Edit a photo (crop in Photos.app), scan: edited photo is re-hashed

**Implementation Note**: After completing this phase, proceed to Phase 3.

---

## Phase 3: Add Stale Entry Cleanup

### Overview
Remove database entries for photos that no longer exist in the Photos library.

### Changes Required:

#### 1. Add cleanup method to DatabaseManager
**File**: `Sources/PhotoDedupCore/Database.swift`
**Changes**: Add method to delete photos not in a given set

```swift
/// Deletes photos from the database that are not in the provided set of IDs.
/// - Parameter validIds: The set of photo IDs that should be kept.
/// - Returns: The number of photos deleted.
@discardableResult
public func deleteStalePhotos(keepingIds validIds: Set<String>) throws -> Int {
    let db = try writer()
    return try db.write { db in
        // Count before
        let beforeCount = try Photo.fetchCount(db)

        // Delete photos not in the valid set
        // Use SQL for efficiency with large sets
        if validIds.isEmpty {
            // Delete all if no valid IDs
            try Photo.deleteAll(db)
        } else {
            // Build batched delete for photos not in set
            let idsArray = Array(validIds)
            // Delete in batches to avoid SQLite parameter limits
            let batchSize = 500

            // Get all photo IDs
            let allIds = try String.fetchAll(db, sql: "SELECT id FROM photos")
            let staleIds = allIds.filter { !validIds.contains($0) }

            for batch in stride(from: 0, to: staleIds.count, by: batchSize) {
                let end = min(batch + batchSize, staleIds.count)
                let batchIds = Array(staleIds[batch..<end])
                let placeholders = batchIds.map { _ in "?" }.joined(separator: ", ")
                try db.execute(
                    sql: "DELETE FROM photos WHERE id IN (\(placeholders))",
                    arguments: StatementArguments(batchIds)
                )
            }
        }

        // Count after
        let afterCount = try Photo.fetchCount(db)
        return beforeCount - afterCount
    }
}
```

#### 2. Call cleanup in DuplicateFinder
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Add cleanup call after fetching assets, before hashing

In `performScan`, after the loading phase completes (around line 380):

```swift
// Update progress with actual photo count, transition to hashing
let startPhase: ScanProgress.Phase = checkpoint?.phase ?? .hashing
progress = ScanProgress(
    totalPhotos: totalPhotos,
    processedPhotos: 0,
    phase: startPhase,
    startedAt: startTime
)
progressHandler(progress)

// Clean up stale entries from database
let currentIds = Set(assets.map { $0.localIdentifier })
let staleCount = try database.deleteStalePhotos(keepingIds: currentIds)
if staleCount > 0 {
    logger.info("Cleaned up \(staleCount) stale photo entries from database")
}

// Create asset lookup for efficient access
// ... rest unchanged
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] Run a scan, then delete a photo in Photos.app
- [ ] Run scan again → database should no longer have the deleted photo
- [ ] Verify duplicate groups don't reference deleted photos

**Implementation Note**: After completing this phase, proceed to Phase 4.

---

## Phase 4: Add Fresh Scan Support

### Overview
Ensure the `--fresh` flag properly clears all cached data, and add equivalent functionality to the GUI.

### Changes Required:

#### 1. Add clearAllPhotoData method to DatabaseManager
**File**: `Sources/PhotoDedupCore/Database.swift`
**Changes**: Add method to clear all photo hashes for fresh scan

```swift
/// Clears all photo hash and embedding data for a fresh re-scan.
/// This preserves the photos table structure but clears computed data.
public func clearPhotoComputedData() throws {
    let db = try writer()
    try db.write { db in
        try db.execute(sql: """
            UPDATE photos
            SET hash = NULL,
                embedding = NULL,
                qualityScore = NULL,
                indexedAt = NULL
        """)
    }
}

/// Deletes all photos from the database.
public func deleteAllPhotos() throws {
    let db = try writer()
    try db.write { db in
        try Photo.deleteAll(db)
    }
}
```

#### 2. Update DuplicateFinder for fresh scan support
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Add `freshScan` parameter to scan method

Update the public `scan` method signature (around line 200):
```swift
/// Scans the photo library for duplicates.
///
/// - Parameters:
///   - mode: The detection mode to use (exact or full).
///   - similarityThreshold: The threshold for visual similarity (0.0-1.0, default 0.95).
///   - freshScan: If true, clears all cached hashes and performs a full re-scan.
///   - progressHandler: A callback for receiving progress updates.
/// - Returns: A summary of the scan results.
/// - Throws: `DuplicateFinderError` if the scan fails.
@MainActor
public func scan(
    mode: DetectionMode,
    similarityThreshold: Float = 0.95,
    freshScan: Bool = false,
    progressHandler: @escaping (ScanProgress) -> Void
) async throws -> ScanResult {
    // Clear data if fresh scan requested
    if freshScan {
        logger.info("Fresh scan requested - clearing cached data")
        try database.deleteAllPhotos()
        try database.deleteCheckpoint()
    }

    return try await performScan(
        mode: mode,
        similarityThreshold: similarityThreshold,
        checkpoint: nil,
        progressHandler: progressHandler
    )
}
```

#### 3. Update ScanCommand to use freshScan parameter
**File**: `Sources/photo-dedup/Commands/ScanCommand.swift`
**Changes**: Pass `fresh` flag to scan method

The CLI already has `--fresh` flag. Update the scan call (around line 143):
```swift
// If fresh flag is set, clear all data
if fresh {
    finder.clearCheckpoint()
}

let result = try await finder.scan(
    mode: mode,
    similarityThreshold: threshold,
    freshScan: fresh,  // ADD THIS
    progressHandler: { progress in
        // ... existing progress handling
    }
)
```

#### 4. Add Fresh Scan option to GUI
**File**: `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift`
**Changes**: Add freshScan property

Add property (around line 30):
```swift
/// Whether to perform a fresh scan (clear cached data)
var freshScan: Bool = false
```

Update `startScan()` method to pass the flag:
```swift
let result = try await finder.scan(
    mode: mode,
    similarityThreshold: threshold,
    freshScan: freshScan,  // ADD THIS
    progressHandler: { [weak self] progress in
        // ... existing handler
    }
)
```

#### 5. Add Fresh Scan toggle to HomeView
**File**: `Sources/PhotoDedupApp/Views/HomeView.swift`
**Changes**: Add toggle in scan controls section

In `scanControlsSection` (around line 250), add after the mode picker:
```swift
Toggle("Fresh scan (re-index all photos)", isOn: $scanViewModel.freshScan)
    .help("Clear cached data and re-hash all photos. Use if scan results seem incorrect.")
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] CLI: Run `photo-dedup scan --fresh` → all photos should be hashed
- [ ] CLI: Run normal scan afterward → cached hashes should be used
- [ ] GUI: Toggle "Fresh scan" and start → all photos should be hashed
- [ ] GUI: Uncheck fresh scan, run again → cached hashes should be used

**Implementation Note**: After completing this phase, proceed to Phase 5.

---

## Phase 5: Update Progress Reporting

### Overview
Improve progress reporting to show how many photos were cached vs. newly computed.

### Changes Required:

#### 1. Add cache statistics to ScanProgress
**File**: `Sources/PhotoDedupCore/Models.swift`
**Changes**: Add optional cache stats to ScanProgress

```swift
public struct ScanProgress: Codable, Equatable {
    // ... existing fields ...

    /// Number of photos with cached hashes (incremental scan)
    public var cachedHashCount: Int?

    /// Number of photos that need new hashes
    public var newHashCount: Int?

    // ... rest unchanged
}
```

#### 2. Update DuplicateFinder to report cache stats
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Include cache stats in progress updates

In `computeHashesWithCheckpoint`, update the progress reporting:
```swift
// After classifying photos, report initial stats
var initialProgress = ScanProgress(
    totalPhotos: initialProgress.totalPhotos,
    processedPhotos: cachedHashCount,
    phase: .hashing,
    startedAt: initialProgress.startedAt,
    cachedHashCount: cachedHashCount,
    newHashCount: assetsToHash.count
)
progressHandler(initialProgress)
```

#### 3. Update CLI ProgressDisplay
**File**: `Sources/photo-dedup/Utilities/ProgressDisplay.swift`
**Changes**: Show cache stats in progress output

Update `updateProgress` to show cache info:
```swift
if let cached = progress.cachedHashCount, cached > 0 {
    print("  Cached: \(cached), Computing: \(progress.newHashCount ?? 0)")
}
```

#### 4. Update GUI HomeView
**File**: `Sources/PhotoDedupApp/Views/HomeView.swift`
**Changes**: Show cache stats in progress section

In `scanProgressSection`, add cache info display:
```swift
if let cached = scanViewModel.progress?.cachedHashCount, cached > 0 {
    HStack {
        Text("Cached hashes")
            .foregroundStyle(.secondary)
        Spacer()
        Text("\(cached) photos")
            .foregroundStyle(.green)
    }
    HStack {
        Text("Computing new hashes")
            .foregroundStyle(.secondary)
        Spacer()
        Text("\(scanViewModel.progress?.newHashCount ?? 0) photos")
    }
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] CLI: On incremental scan, shows "Cached: X, Computing: Y"
- [ ] GUI: On incremental scan, shows cached vs. new photo counts
- [ ] Fresh scan shows 0 cached, all photos being computed

**Implementation Note**: This completes the implementation.

---

## Testing Strategy

### Unit Tests:
- Test `deleteStalePhotos` with various scenarios
- Test `clearPhotoComputedData` clears hashes but keeps IDs
- Test Photo model includes modificationDate

### Integration Tests:
- Test incremental scan detects modified photos correctly
- Test stale cleanup removes correct entries
- Test fresh scan clears all cached data

### Manual Testing Steps:
1. **Initial Scan**: Run scan on library → note total time for hashing phase
2. **Incremental (no changes)**: Run scan again → hashing should be near-instant
3. **New Photo**: Add 1 photo to library, scan → only 1 photo hashed
4. **Modified Photo**: Edit a photo in Photos.app (crop), scan → that photo re-hashed
5. **Deleted Photo**: Delete a photo, scan → database cleaned up
6. **Fresh Scan (CLI)**: `photo-dedup scan --fresh` → all photos hashed
7. **Fresh Scan (GUI)**: Check "Fresh scan", start → all photos hashed

## Performance Considerations

- Database queries for existing photos add ~1-2 seconds for large libraries
- Memory usage unchanged (photo models created either way)
- Stale cleanup is O(n) where n = total photos, but uses efficient batched SQL
- Net improvement: 90%+ faster on incremental scans with few changes

## File Summary

| File | Action | Purpose |
|------|--------|---------|
| `Sources/PhotoDedupCore/Models.swift` | Modify | Add modificationDate to Photo, cache stats to ScanProgress |
| `Sources/PhotoDedupCore/PhotoLibrary.swift` | Modify | Add modificationDate to PhotoMetadata, update createPhotoModel |
| `Sources/PhotoDedupCore/Database.swift` | Modify | Add migration, deleteStalePhotos, clearPhotoComputedData |
| `Sources/PhotoDedupCore/DuplicateFinder.swift` | Modify | Implement incremental hashing, add freshScan parameter |
| `Sources/photo-dedup/Commands/ScanCommand.swift` | Modify | Pass freshScan to scan method |
| `Sources/photo-dedup/Utilities/ProgressDisplay.swift` | Modify | Show cache statistics |
| `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift` | Modify | Add freshScan property |
| `Sources/PhotoDedupApp/Views/HomeView.swift` | Modify | Add fresh scan toggle, show cache stats |

## References

- Current hashing flow: `Sources/PhotoDedupCore/DuplicateFinder.swift:607-689`
- Existing incremental embedding pattern: `Sources/PhotoDedupCore/DuplicateFinder.swift:707-714`
- Database schema: `Sources/PhotoDedupCore/Database.swift:109-197`
- Photo model: `Sources/PhotoDedupCore/Models.swift:34-103`
- CLI scan command: `Sources/photo-dedup/Commands/ScanCommand.swift`
- GUI scan controls: `Sources/PhotoDedupApp/Views/HomeView.swift`
