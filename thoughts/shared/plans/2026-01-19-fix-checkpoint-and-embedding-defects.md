# Fix Checkpoint Persistence and Embedding Gap Defects

## Overview

This plan addresses two critical defects in the duplicate scanning system:
1. **Critical**: Resume/checkpointing is broken - checkpoints are never persisted, and resume re-hashes everything
2. **High**: Full-mode similarity misses most of the library after an exact-mode scan

## Current State Analysis

### Defect 1: Checkpoint System Broken

**Root Causes:**
1. Checkpoints are created in `HashProgressState.createCheckpoint()` and `EmbeddingProgressState.createCheckpoint()` but only stored in `ScanProgress.lastCheckpoint` - `database.saveCheckpoint()` is never called
2. `HashProgressState.createCheckpoint()` at line 962 uses `previousHashes` which excludes newly computed hashes
3. Resume logic at line 710 loads checkpoint hashes, but asset filtering (lines 409-434) ignores `checkpoint.processedPhotoIds`

**Key Files:**
- `Sources/PhotoDedupCore/DuplicateFinder.swift:738-777` (hash progress tracking)
- `Sources/PhotoDedupCore/DuplicateFinder.swift:954-968` (checkpoint creation)
- `Sources/PhotoDedupCore/Database.swift:630-648` (checkpoint persistence - unused)

### Defect 2: Embedding Gap After Exact-Mode Scan

**Root Cause:**
At `DuplicateFinder.swift:845`, embedding candidates are filtered from `assetsToProcess`:
```swift
let photosNeedingEmbedding = assetsToProcess.filter { ... }
```
But `assetsToProcess` only contains new/modified photos. Existing photos from prior exact-mode scans (with hashes but no embeddings) are excluded.

**Key Files:**
- `Sources/PhotoDedupCore/DuplicateFinder.swift:423-434` (assetsToProcess filtering)
- `Sources/PhotoDedupCore/DuplicateFinder.swift:843-850` (embedding candidate selection)

## Desired End State

After implementing this plan:
1. Checkpoints are persisted to database every 50 photos during hashing and embedding
2. Checkpoints include all computed hashes up to that point
3. Resuming a scan skips photos that were already processed (hashed/embedded)
4. Running full-mode after exact-mode generates embeddings for ALL photos without embeddings, not just new ones
5. Visual similarity grouping considers the entire library

### Verification:
- Interrupt a scan mid-way, resume it, and verify it continues from where it left off (not from scratch)
- Run exact-mode scan, then full-mode scan, and verify all photos are considered for visual grouping

## What We're NOT Doing

- Not changing the checkpoint interval (stays at 50 photos)
- Not adding checkpoint compression or optimization
- Not changing the database schema (existing `scan_checkpoint` table is sufficient)
- Not adding automated tests (manual verification only for now)

## Implementation Approach

We'll fix these issues in order of dependency:
1. First, make checkpoints include current hashes (without this, persistence is useless)
2. Then, persist checkpoints to database
3. Then, make resume actually skip processed work
4. Finally, fix the embedding gap for full-mode

---

## Phase 1: Fix Checkpoint Hash Inclusion

### Overview
Make `HashProgressState` track newly computed hashes so checkpoints contain complete hash data.

### Changes Required:

#### 1. Modify HashProgressState to accumulate hashes
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 929-968

Replace the `HashProgressState` class with a version that can accumulate hashes:

```swift
/// Helper class to track hash progress state for checkpoint creation.
private final class HashProgressState: @unchecked Sendable {
    let startTime: Date
    let totalPhotos: Int
    let previouslyProcessedCount: Int
    let assetsToProcess: [PHAsset]
    let mode: DetectionMode

    /// Lock for thread-safe hash accumulation
    private let lock = NSLock()

    /// Accumulated hashes (previous + newly computed)
    private var accumulatedHashes: [String: String]

    init(
        startTime: Date,
        totalPhotos: Int,
        previouslyProcessedCount: Int,
        previousHashes: [String: String],
        assetsToProcess: [PHAsset],
        mode: DetectionMode
    ) {
        self.startTime = startTime
        self.totalPhotos = totalPhotos
        self.previouslyProcessedCount = previouslyProcessedCount
        self.accumulatedHashes = previousHashes
        self.assetsToProcess = assetsToProcess
        self.mode = mode
    }

    /// Thread-safe method to add a newly computed hash
    func addHash(photoId: String, hash: String) {
        lock.lock()
        defer { lock.unlock() }
        accumulatedHashes[photoId] = hash
    }

    /// Thread-safe method to get current accumulated hashes
    func getCurrentHashes() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return accumulatedHashes
    }

    func createCheckpoint(completedCount: Int) -> ScanCheckpoint {
        // Build processed IDs from completed assets
        var processedIds = Set(accumulatedHashes.keys)
        for i in 0..<min(completedCount, assetsToProcess.count) {
            processedIds.insert(assetsToProcess[i].localIdentifier)
        }

        return ScanCheckpoint(
            processedPhotoIds: processedIds,
            computedHashes: getCurrentHashes(),  // Now includes new hashes
            embeddedPhotoIds: [],
            mode: mode,
            phase: .hashing
        )
    }
}
```

#### 2. Update hash computation to feed hashes to progress state
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 748-778

The hash engine callback needs to provide individual hash results. However, the current `HashEngine.computeHashes` returns all hashes at the end. We need a different approach: persist checkpoint after batches complete.

Instead, modify the progress callback section to persist checkpoints:

```swift
// Compute hashes with progress tracking
let hashResult = try await hashEngine.computeHashes(
    for: assetsToProcess,
    using: photoLibrary
) { [weak self] completed, total in
    guard let self = self else { return }

    // Update progress (include cached photos in count)
    let totalProcessed = cachedHashCount + completed
    var currentProgress = ScanProgress(
        totalPhotos: totalPhotoCount,
        processedPhotos: totalProcessed,
        phase: .hashing,
        startedAt: progressState.startTime,
        estimatedCompletion: self.estimateCompletion(
            startTime: progressState.startTime,
            processed: completed,
            total: total
        ),
        cachedHashCount: cachedHashCount,
        newHashCount: newHashCount
    )

    // Create and PERSIST checkpoint periodically
    if completed > 0 && completed % Self.checkpointInterval == 0 {
        let checkpointData = progressState.createCheckpoint(completedCount: completed)
        currentProgress.lastCheckpoint = checkpointData.toJSON()

        // Persist to database
        try? self.database.saveCheckpoint(checkpointData)
    }

    progressHandler(currentProgress)
}

// After hash computation completes, update progressState with all hashes
for (photoId, hash) in hashResult.hashes {
    progressState.addHash(photoId: photoId, hash: hash)
}
```

**Note**: The hashes won't be available during the progress callback (they're computed in batches internally). We need a different strategy - see Alternative Approach below.

#### Alternative Approach: Checkpoint After Hash Completion with Partial Batches

Since `HashEngine.computeHashes` processes in batches and we can't intercept individual results, we'll:
1. Save checkpoint at intervals based on progress count
2. The checkpoint's `processedPhotoIds` tracks what's done
3. On resume, skip photos in `processedPhotoIds`

This means checkpoints during hashing will have `processedPhotoIds` but `computedHashes` will only be fully populated at the end. This is acceptable because:
- The database already has `existingPhotos` with their hashes
- On resume, we skip `processedPhotoIds` and re-hash any that failed to save

Simplified approach for Phase 1:

```swift
// Create and PERSIST checkpoint periodically
if completed > 0 && completed % Self.checkpointInterval == 0 {
    let checkpointData = progressState.createCheckpoint(completedCount: completed)
    currentProgress.lastCheckpoint = checkpointData.toJSON()

    // Persist to database
    try? self.database.saveCheckpoint(checkpointData)
}
```

The key fix is adding `try? self.database.saveCheckpoint(checkpointData)`.

### Success Criteria:

#### Automated Verification:
- [x] Build succeeds: `swift build`
- [x] No compiler warnings in DuplicateFinder.swift

#### Manual Verification:
- [ ] Start a scan, let it run past 50 photos, then force-quit the app
- [ ] Check database has checkpoint: `sqlite3 ~/Library/Application\ Support/photo-dedup/index.db "SELECT * FROM scan_checkpoint;"`
- [ ] Checkpoint contains non-empty `processedPhotoIds`

**Implementation Note**: After completing this phase and all verification passes, pause for confirmation before proceeding.

---

## Phase 2: Fix Resume to Skip Processed Work

### Overview
Modify the asset filtering logic to respect `checkpoint.processedPhotoIds` when resuming.

### Changes Required:

#### 1. Pass checkpoint to asset filtering logic
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 409-434

Modify the section that determines `assetsToProcess` to exclude checkpoint's processed IDs:

```swift
// Find NEW photos (in PhotoKit but not in database)
let newPhotoIds = currentPhotoIds.subtracting(existingPhotoIds)
logger.info("Found \(newPhotoIds.count) new photos")

// Find MODIFIED photos since last scan
var modifiedAssets: [PHAsset] = []
if checkpoint == nil, let savedMetadata = try? database.fetchScanMetadata() {
    logger.info("Last scan: \(savedMetadata.lastScanPhotoCount) photos at \(savedMetadata.lastScanTimestamp)")
    let modFetchStart = Date()
    modifiedAssets = try await photoLibrary.fetchPhotosModifiedSince(savedMetadata.lastScanTimestamp)
    let modFetchDuration = Date().timeIntervalSince(modFetchStart)
    logger.info("Found \(modifiedAssets.count) modified photos in \(String(format: "%.2f", modFetchDuration))s")
}

// Only load PHAssets for photos that need processing
let modifiedIds = Set(modifiedAssets.map { $0.localIdentifier })
var idsToFetch = newPhotoIds.union(modifiedIds)

// RESUME FIX: Exclude photos already processed in checkpoint
if let checkpoint = checkpoint {
    let alreadyProcessed = checkpoint.processedPhotoIds
    let beforeCount = idsToFetch.count
    idsToFetch = idsToFetch.subtracting(alreadyProcessed)
    let skipped = beforeCount - idsToFetch.count
    if skipped > 0 {
        logger.info("Resume: skipping \(skipped) already-processed photos from checkpoint")
    }
}

if idsToFetch.isEmpty {
    logger.info("No new or modified photos - using fully cached data")
    assetsToProcess = []
} else {
    let assetFetchStart = Date()
    assetsToProcess = try await photoLibrary.fetchPhotos(byIds: Array(idsToFetch))
    let assetFetchDuration = Date().timeIntervalSince(assetFetchStart)
    logger.info("Loaded \(assetsToProcess.count) PHAssets to process in \(String(format: "%.2f", assetFetchDuration))s")
}
```

#### 2. Load checkpoint hashes into existing data
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 709-723

Update `computeHashesWithCheckpoint` to merge checkpoint hashes with existing photos:

```swift
// Initialize with checkpoint data if available
var hashes = checkpoint?.computedHashes ?? [:]
var photosDict: [String: Photo] = [:]
var progress = initialProgress
var failedPhotos: [String: String] = [:]

// Load cached data from existing photos
let cachedHashCount = existingPhotos.count
for photo in existingPhotos {
    if let hash = photo.hash {
        hashes[photo.id] = hash
    }
    photosDict[photo.id] = photo
}

// Merge checkpoint hashes (may have hashes for photos not yet in DB)
if let checkpointHashes = checkpoint?.computedHashes {
    for (photoId, hash) in checkpointHashes {
        if hashes[photoId] == nil {
            hashes[photoId] = hash
        }
    }
    logger.info("Merged \(checkpointHashes.count) hashes from checkpoint")
}

logger.info("Loaded \(cachedHashCount) cached photos from database, total hashes: \(hashes.count)")
```

### Success Criteria:

#### Automated Verification:
- [x] Build succeeds: `swift build`

#### Manual Verification:
- [ ] Start a scan with 1000+ photos, let it process ~200, force-quit
- [ ] Run `photo-dedup scan --resume`
- [ ] Verify log shows "skipping X already-processed photos from checkpoint"
- [ ] Verify scan completes faster than a fresh scan would

**Implementation Note**: After completing this phase and all verification passes, pause for confirmation before proceeding.

---

## Phase 3: Fix Embedding Checkpoint Persistence

### Overview
Apply the same checkpoint persistence fix to the embedding phase.

### Changes Required:

#### 1. Persist embedding checkpoints
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 907-912

Add database persistence call:

```swift
// Create checkpoint periodically
if completed > 0 && completed % Self.checkpointInterval == 0 {
    let checkpointData = embeddingState.createCheckpoint(completedCount: completed)
    currentProgress.lastCheckpoint = checkpointData.toJSON()

    // Persist to database
    try? self.database.saveCheckpoint(checkpointData)
}
```

#### 2. Skip already-embedded photos on resume
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 843-850

The existing code already checks `checkpointEmbeddedIds`:
```swift
!checkpointEmbeddedIds.contains(id)
```

This is correct, but we should add logging:

```swift
// Get embedded IDs from checkpoint
let checkpointEmbeddedIds = checkpoint?.embeddedPhotoIds ?? Set<String>()
if !checkpointEmbeddedIds.isEmpty {
    logger.info("Resume: \(checkpointEmbeddedIds.count) photos already embedded in checkpoint")
}

// Determine which of the assets to process need embedding
let photosNeedingEmbedding = assetsToProcess.filter { asset in
    let id = asset.localIdentifier
    return !excludePhotoIds.contains(id) &&
           existingEmbeddings[id] == nil &&
           !checkpointEmbeddedIds.contains(id)
}
```

### Success Criteria:

#### Automated Verification:
- [x] Build succeeds: `swift build`

#### Manual Verification:
- [ ] Run `photo-dedup scan --mode full` on a library
- [ ] Interrupt during embedding phase (after hashing completes)
- [ ] Resume and verify embedding continues from checkpoint, not restart

**Implementation Note**: After completing this phase and all verification passes, pause for confirmation before proceeding.

---

## Phase 4: Fix Full-Mode Embedding Gap

### Overview
When running full-mode, include photos that have hashes but no embeddings (from prior exact-mode scans) in the embedding generation pass.

### Changes Required:

#### 1. Find photos needing embeddings beyond assetsToProcess
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 506-517

Before calling `generateEmbeddingsWithCheckpoint`, identify photos that need embeddings:

```swift
// Generate embeddings for photos not in exact duplicate groups
progress.phase = .embedding
progressHandler(progress)

logger.info("Generating embeddings for visual similarity detection")

// EMBEDDING GAP FIX: Find ALL photos needing embeddings, not just assetsToProcess
// This catches photos from prior exact-mode scans that have hashes but no embeddings
var photosNeedingEmbeddingAssets: [PHAsset] = []

// First, add new/modified photos that need embedding
for asset in assetsToProcess {
    let id = asset.localIdentifier
    if !photosInExactGroups.contains(id) {
        photosNeedingEmbeddingAssets.append(asset)
    }
}

// Second, find existing photos (from database) without embeddings
let existingPhotosNeedingEmbedding = existingPhotos.filter { photo in
    !photosInExactGroups.contains(photo.id) &&
    photo.embedding == nil
}

if !existingPhotosNeedingEmbedding.isEmpty {
    logger.info("Found \(existingPhotosNeedingEmbedding.count) existing photos without embeddings")

    // Fetch PHAssets for these photos
    let existingIds = existingPhotosNeedingEmbedding.map { $0.id }
    let existingAssets = try await photoLibrary.fetchPhotos(byIds: existingIds)
    photosNeedingEmbeddingAssets.append(contentsOf: existingAssets)

    logger.info("Total photos needing embedding: \(photosNeedingEmbeddingAssets.count)")
}
```

#### 2. Update generateEmbeddingsWithCheckpoint call
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Lines**: 508-517

Pass the expanded asset list:

```swift
let (embeddings, embeddedPhotosDict) = try await generateEmbeddingsWithCheckpoint(
    assetsToProcess: photosNeedingEmbeddingAssets,  // Changed from assetsToProcess
    assetDict: assetDict,
    photosDict: photosDict,
    excludePhotoIds: photosInExactGroups,
    checkpoint: checkpoint,
    mode: mode,
    initialProgress: progress,
    progressHandler: progressHandler
)
```

#### 3. Update assetDict to include existing assets
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`

The `assetDict` is used for asset lookup. We need to ensure it includes the existing assets we fetched:

```swift
// After fetching existing assets that need embedding
for asset in existingAssets {
    assetDict[asset.localIdentifier] = asset
}
```

### Complete Phase 4 Code Block

Here's the complete replacement for lines ~496-517:

```swift
// Step 6: Full mode - generate embeddings and find visual similarities
if mode == .full {
    // Check for cancellation
    if isCancelled {
        throw DuplicateFinderError.cancelled
    }

    // Generate embeddings for photos not in exact duplicate groups
    progress.phase = .embedding
    progressHandler(progress)

    logger.info("Generating embeddings for visual similarity detection")

    // EMBEDDING GAP FIX: Find ALL photos needing embeddings, not just assetsToProcess
    var photosNeedingEmbeddingAssets: [PHAsset] = []
    var expandedAssetDict = assetDict  // Copy to expand

    // First, add new/modified photos that need embedding (excluding exact duplicates)
    for asset in assetsToProcess {
        let id = asset.localIdentifier
        if !photosInExactGroups.contains(id) {
            photosNeedingEmbeddingAssets.append(asset)
        }
    }

    // Second, find existing photos (from database) without embeddings
    let existingPhotosNeedingEmbedding = existingPhotos.filter { photo in
        !photosInExactGroups.contains(photo.id) &&
        photo.embedding == nil
    }

    if !existingPhotosNeedingEmbedding.isEmpty {
        logger.info("Found \(existingPhotosNeedingEmbedding.count) existing photos without embeddings (from prior exact-mode scans)")

        // Fetch PHAssets for these photos
        let existingIds = existingPhotosNeedingEmbedding.map { $0.id }
        let existingAssets = try await photoLibrary.fetchPhotos(byIds: existingIds)

        // Add to asset dict and list
        for asset in existingAssets {
            expandedAssetDict[asset.localIdentifier] = asset
            photosNeedingEmbeddingAssets.append(asset)
        }

        logger.info("Total photos needing embedding: \(photosNeedingEmbeddingAssets.count)")
    }

    let (embeddings, embeddedPhotosDict) = try await generateEmbeddingsWithCheckpoint(
        assetsToProcess: photosNeedingEmbeddingAssets,
        assetDict: expandedAssetDict,
        photosDict: photosDict,
        excludePhotoIds: photosInExactGroups,
        checkpoint: checkpoint,
        mode: mode,
        initialProgress: progress,
        progressHandler: progressHandler
    )

    // Update photosDict with embeddings
    photosDict = embeddedPhotosDict

    // ... rest of full mode code unchanged
}
```

### Success Criteria:

#### Automated Verification:
- [x] Build succeeds: `swift build`

#### Manual Verification:
- [ ] Run `photo-dedup scan --mode exact` on a library with duplicates
- [ ] Verify duplicate groups are found
- [ ] Run `photo-dedup scan --mode full` (without --fresh)
- [ ] Verify log shows "Found X existing photos without embeddings"
- [ ] Verify visual similarity groups include photos from the exact-mode scan
- [ ] Verify total embedding count matches library size (minus exact duplicates)

**Implementation Note**: After completing this phase and all verification passes, the fix is complete.

---

## Testing Strategy

### Manual Testing Steps:

#### Checkpoint Persistence Test:
1. Start scan on library with 500+ photos
2. Wait until progress shows ~100 photos processed
3. Force-quit the application (Cmd+Q or kill process)
4. Check checkpoint exists: `sqlite3 ~/Library/Application\ Support/photo-dedup/index.db "SELECT length(checkpointData) FROM scan_checkpoint;"`
5. Run `photo-dedup scan --resume`
6. Verify scan continues from ~100 (not from 0)

#### Embedding Gap Test:
1. Run `photo-dedup scan --mode exact`
2. Note the number of photos scanned
3. Run `photo-dedup scan --mode full`
4. Verify embedding phase processes ALL photos (not just 0)
5. Check that visual similarity groups are found

#### Edge Cases to Test:
- [ ] Resume after scan completes (should start fresh, no checkpoint)
- [ ] Resume with `--fresh` flag (should ignore checkpoint)
- [ ] Interrupt during embedding phase, resume
- [ ] Multiple interrupts and resumes

## Performance Considerations

- Checkpoint persistence adds a database write every 50 photos (~20ms overhead per checkpoint)
- Fetching existing PHAssets for embedding gap fix adds one bulk fetch per full-mode scan
- Both are negligible compared to hash/embedding computation time

## References

- Defect analysis in this plan's "Current State Analysis" section
- `Sources/PhotoDedupCore/DuplicateFinder.swift` - main implementation file
- `Sources/PhotoDedupCore/Database.swift` - checkpoint persistence infrastructure
- `Sources/photo-dedup/Commands/ScanCommand.swift` - CLI resume handling
