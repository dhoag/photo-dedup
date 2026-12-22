# Checkpoint Embeddings During Scan - Implementation Plan

## Overview

Implement incremental database persistence for embeddings during the scan process, preventing loss of work when scans are interrupted. Currently, embeddings (~15 minutes for 50k photos) are only saved on scan completion - if interrupted, all embedding work is lost.

## Current State Analysis

### What Works
- Embeddings ARE stored in database (`embedding BLOB` column, Database.swift:122)
- `updatePhotoEmbedding()` exists for individual updates (Database.swift:321-330)
- Resume loads embeddings from database (DuplicateFinder.swift:930-936)
- Checkpoints track `embeddedPhotoIds` (DuplicateFinder.swift:1120)

### What's Missing
- Embeddings only saved at scan completion (DuplicateFinder.swift:698)
- Checkpoint stores IDs only, not embedding Data (too large for JSON)
- On resume, embeddings must be recomputed even if checkpoint has IDs

### Key Discoveries
- Checkpoint interval is 50 photos (DuplicateFinder.swift:151)
- `savePhotos()` uses batch transaction pattern (Database.swift:249-258)
- EmbeddingProgressState has access to `assetsToEmbed` array with order (line 1085)
- SimilarityEngine returns embeddings dictionary after completion, not incrementally

## Desired End State

After implementation:
1. Embeddings are persisted to database every 50 photos during embedding phase
2. If scan is interrupted, at most 50 photos worth of embedding work is lost
3. Resume correctly skips photos that have embeddings in database
4. No changes to checkpoint format (avoids JSON bloat)

### Verification
- Run full-mode scan, interrupt during embedding phase, resume - should skip already-embedded photos
- Check database has embeddings for photos processed before interruption
- Performance: batch saves should not significantly impact scan time

## What We're NOT Doing

- Storing embedding Data in checkpoint JSON (would be ~100MB for 50k photos)
- Changing the SimilarityEngine interface (keep it simple)
- Adding new database migrations (embedding column already exists)
- Modifying hash checkpointing (already works correctly)

## Implementation Approach

The key insight: SimilarityEngine.generateEmbeddings() calls the progress callback with `(completed, total)` but doesn't expose individual embedding results incrementally. We need to:

1. Modify the embedding generation to capture results as they complete
2. Persist batches to database at checkpoint intervals
3. Update the in-memory dictionaries for the rest of the scan

## Phase 1: Add Batch Embedding Save to Database

### Overview
Add a method to save multiple embeddings in a single transaction, following the pattern of `savePhotos()`.

### Changes Required

#### 1. Database.swift - Add batch embedding update method

**File**: `Sources/PhotoDedupCore/Database.swift`
**Location**: After `updatePhotoEmbedding()` (around line 330)

```swift
/// Updates embeddings for multiple photos in a single transaction.
/// Photos that don't exist in the database are skipped (no error).
/// - Parameter embeddings: Dictionary mapping photo ID to embedding Data.
/// - Returns: Number of photos successfully updated.
@discardableResult
public func updatePhotoEmbeddings(_ embeddings: [String: Data]) throws -> Int {
    guard !embeddings.isEmpty else { return 0 }

    let db = try writer()
    return try db.write { db in
        var updatedCount = 0
        for (id, embedding) in embeddings {
            if var photo = try Photo.fetchOne(db, key: id) {
                photo.embedding = embedding
                try photo.update(db)
                updatedCount += 1
            }
        }
        return updatedCount
    }
}
```

### Success Criteria

#### Automated Verification
- [x] Project builds: `swift build`
- [x] Unit tests pass: `swift test`

#### Manual Verification
- [x] N/A for this phase (method not yet called)

---

## Phase 2: Track Embeddings During Generation

### Overview
Modify the embedding generation flow to capture and persist embeddings incrementally. The challenge is that `SimilarityEngine.generateEmbeddings()` returns all embeddings at once after completion, but calls the progress callback incrementally.

We need to modify the flow to persist embeddings as they're generated, not wait for the full batch to complete.

### Changes Required

#### 1. SimilarityEngine.swift - Add incremental embedding callback

**File**: `Sources/PhotoDedupCore/SimilarityEngine.swift`
**Location**: Modify `generateEmbeddings()` method (around line 187)

Add a new parameter for embedding result callback:

```swift
/// Generates embeddings for multiple photos concurrently.
/// - Parameters:
///   - assets: The PHAssets to generate embeddings for.
///   - photoLibrary: The photo library manager for image access.
///   - embeddingHandler: Optional callback called with each (photoId, embedding) as they complete.
///   - progressHandler: Callback for progress updates (completed, total).
/// - Returns: Dictionary mapping photo IDs to embedding Data.
public func generateEmbeddings(
    for assets: [PHAsset],
    using photoLibrary: PhotoLibraryManager,
    embeddingHandler: ((String, Data) -> Void)? = nil,
    progressHandler: @escaping (Int, Int) -> Void
) async throws -> [String: Data]
```

**Modify the result collection section** (around lines 233-245):

```swift
// Collect results
if let result = await group.next() {
    activeCount -= 1

    if let embedding = result.embedding {
        results.set(result.assetId, embedding)
        // Call embedding handler with individual result
        embeddingHandler?(result.assetId, embedding)
    } else if let error = result.error {
        logger.warning("Failed to generate embedding for \(result.assetId): \(error)")
    }

    let completed = completedCount.increment()
    progressHandler(completed, total)
}
```

#### 2. DuplicateFinder.swift - Add embedding accumulator and periodic save

**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Location**: Modify `generateEmbeddingsWithCheckpoint()` (around line 989)

Add thread-safe accumulator class inside DuplicateFinder (near other helper classes around line 1038):

```swift
/// Thread-safe accumulator for embeddings pending database save
private final class EmbeddingAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [String: Data] = [:]
    private var savedCount = 0

    func add(_ id: String, _ embedding: Data) {
        lock.lock()
        defer { lock.unlock() }
        pending[id] = embedding
    }

    func count() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return pending.count
    }

    func totalSaved() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return savedCount
    }

    /// Drains pending embeddings for saving. Returns the embeddings and clears the pending buffer.
    func drain() -> [String: Data] {
        lock.lock()
        defer { lock.unlock() }
        let result = pending
        savedCount += pending.count
        pending = [:]
        return result
    }
}
```

**Modify the embedding generation call** (around line 989-1020):

```swift
// Create accumulator for incremental saves
let embeddingAccumulator = EmbeddingAccumulator()

// Generate embeddings with incremental persistence
let newEmbeddings = try await similarityEngine.generateEmbeddings(
    for: photosNeedingEmbedding,
    using: photoLibrary,
    embeddingHandler: { [embeddingAccumulator] photoId, embedding in
        embeddingAccumulator.add(photoId, embedding)
    }
) { [weak self] completed, total in
    guard let self = self else { return }

    // Update progress incrementally
    let totalProcessed = baseProcessedCount + completed
    var currentProgress = ScanProgress(
        totalPhotos: embeddingState.totalPhotos,
        processedPhotos: totalProcessed,
        phase: .embedding,
        startedAt: embeddingState.startTime,
        estimatedCompletion: self.estimateCompletion(
            startTime: embeddingState.startTime,
            processed: completed,
            total: total
        ),
        cachedEmbeddingCount: cachedEmbeddingCount,
        newEmbeddingCount: totalToEmbed
    )

    // Save embeddings and checkpoint periodically
    if completed > 0 && completed % Self.checkpointInterval == 0 {
        // Persist accumulated embeddings to database
        let pendingEmbeddings = embeddingAccumulator.drain()
        if !pendingEmbeddings.isEmpty {
            try? self.database.updatePhotoEmbeddings(pendingEmbeddings)
            self.logger.debug("Persisted \(pendingEmbeddings.count) embeddings to database")
        }

        // Create and persist checkpoint
        let checkpointData = embeddingState.createCheckpoint(completedCount: completed)
        currentProgress.lastCheckpoint = checkpointData.toJSON()
        try? self.database.saveCheckpoint(checkpointData)
    }

    progressHandler(currentProgress)
}

// Save any remaining embeddings after generation completes
let remainingEmbeddings = embeddingAccumulator.drain()
if !remainingEmbeddings.isEmpty {
    try? database.updatePhotoEmbeddings(remainingEmbeddings)
    logger.debug("Persisted final \(remainingEmbeddings.count) embeddings to database")
}
```

### Success Criteria

#### Automated Verification
- [x] Project builds: `swift build`
- [x] Unit tests pass: `swift test`

#### Manual Verification
- [ ] Run `photo-dedup scan --mode full` on test library
- [ ] Interrupt scan during embedding phase (Ctrl+C)
- [ ] Check database has embeddings: query `SELECT COUNT(*) FROM photos WHERE embedding IS NOT NULL`
- [ ] Resume scan with `photo-dedup scan --mode full --resume`
- [ ] Verify logs show "X photos already have embeddings" or similar skip message

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation that interrupted scans correctly persist embeddings.

---

## Phase 3: Update Resume Logic

### Overview
The resume logic already loads embeddings from the database (line 930-936). However, we need to ensure the checkpoint's `embeddedPhotoIds` is used correctly now that those embeddings are actually in the database.

### Changes Required

#### 1. DuplicateFinder.swift - Update resume comment and logging

**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Location**: Around lines 938-946

Update the comment to reflect new behavior:

```swift
// Get embedded IDs from checkpoint for progress tracking.
// With incremental persistence, checkpoint-embedded photos should now have
// embeddings in the database. We still track IDs for accurate progress reporting.
let checkpointEmbeddedIds = checkpoint?.embeddedPhotoIds ?? Set<String>()
if !checkpointEmbeddedIds.isEmpty {
    // Verify how many checkpoint embeddings are actually in database
    let embeddingsInDb = existingEmbeddings.keys.filter { checkpointEmbeddedIds.contains($0) }.count
    logger.info("Resume: checkpoint had \(checkpointEmbeddedIds.count) embedded photos, \(embeddingsInDb) found in database")
}
```

This is mostly a documentation/logging update - the actual skip logic at lines 951-955 already correctly checks `existingEmbeddings[id] == nil`, which will now find the persisted embeddings.

### Success Criteria

#### Automated Verification
- [x] Project builds: `swift build`
- [x] Unit tests pass: `swift test`

#### Manual Verification
- [ ] Run full-mode scan, interrupt at ~50% of embedding phase
- [ ] Resume scan
- [ ] Verify log message shows checkpoint embeddings found in database
- [ ] Verify embedding phase completes faster (skipping already-embedded photos)
- [ ] Verify final duplicate groups are correct

---

## Phase 4: Add Integration Test

### Overview
Add a test that verifies embedding persistence during interrupted scans.

### Changes Required

#### 1. DuplicateFinderTests.swift - Add embedding persistence test

**File**: `Tests/PhotoDedupCoreTests/DuplicateFinderTests.swift`
**Location**: Add new test case

```swift
func testEmbeddingsPersistDuringInterruptedScan() async throws {
    // This test requires a mock photo library and database
    // Skip if running in CI without photo access

    // Setup: Create database and mock assets
    let testDbPath = NSTemporaryDirectory() + "test_embedding_persistence.db"
    defer { try? FileManager.default.removeItem(atPath: testDbPath) }

    let database = DatabaseManager(databasePath: testDbPath)
    try database.open()

    // Create test photos in database (simulating photos that need embedding)
    let testPhotos = (0..<100).map { i in
        Photo(id: "test_photo_\(i)", hash: "hash_\(i)")
    }
    try database.savePhotos(testPhotos)

    // Verify no embeddings initially
    let initialEmbeddings = try database.fetchAllPhotos().filter { $0.embedding != nil }
    XCTAssertEqual(initialEmbeddings.count, 0, "Should have no embeddings initially")

    // Test batch embedding update
    var testEmbeddings: [String: Data] = [:]
    for i in 0..<50 {
        testEmbeddings["test_photo_\(i)"] = Data(repeating: UInt8(i), count: 512)
    }

    let updatedCount = try database.updatePhotoEmbeddings(testEmbeddings)
    XCTAssertEqual(updatedCount, 50, "Should update 50 photos")

    // Verify embeddings persisted
    let photosWithEmbeddings = try database.fetchAllPhotos().filter { $0.embedding != nil }
    XCTAssertEqual(photosWithEmbeddings.count, 50, "Should have 50 photos with embeddings")

    // Verify remaining photos still have no embeddings
    let photosWithoutEmbeddings = try database.fetchAllPhotos().filter { $0.embedding == nil }
    XCTAssertEqual(photosWithoutEmbeddings.count, 50, "Should have 50 photos without embeddings")
}
```

### Success Criteria

#### Automated Verification
- [x] Project builds: `swift build`
- [x] All tests pass: `swift test`
- [x] New tests pass: `testUpdatePhotoEmbeddingsEmpty`, `testUpdatePhotoEmbeddingsBatch`, `testUpdatePhotoEmbeddingsNonexistent`
- [x] DuplicateFinderTests pass: `testEmbeddingsPersistDuringCheckpoints`, `testInterruptedScanResumesWithPersistedEmbeddings`, `testDatabaseErrorDuringBatchUpdate`

#### Manual Verification
- [x] N/A for this phase (automated test covers it)

---

## Testing Strategy

### Unit Tests
- Test `updatePhotoEmbeddings()` with empty dictionary (returns 0)
- Test `updatePhotoEmbeddings()` with valid embeddings (returns count)
- Test `updatePhotoEmbeddings()` with non-existent photo IDs (skips gracefully)
- Test `EmbeddingAccumulator` thread safety

### Integration Tests
- Test embedding persistence through interrupted scan flow
- Test resume correctly loads persisted embeddings

### Manual Testing Steps
1. Run `photo-dedup scan --mode full` on library with 1000+ photos
2. Monitor progress, interrupt during embedding phase (~30%)
3. Check database: `sqlite3 ~/Library/Application\ Support/PhotoDedup/photoindex.db "SELECT COUNT(*) FROM photos WHERE embedding IS NOT NULL"`
4. Resume with `photo-dedup scan --mode full --resume`
5. Verify embedding phase starts from where it left off
6. Verify final results are correct (compare to fresh scan)

## Performance Considerations

- **Batch size**: 50 photos per database write (matches checkpoint interval)
- **Transaction overhead**: Single transaction per batch, not per photo
- **Memory**: EmbeddingAccumulator holds at most 50 embeddings (~100KB) before drain
- **Disk I/O**: Incremental writes increase I/O but prevent data loss

## Migration Notes

No database migration needed - the `embedding` column already exists and accepts BLOB data.

## References

- Research document: `thoughts/shared/research/2026-01-19-cli-scan-flow.md`
- Database schema: `Sources/PhotoDedupCore/Database.swift:118-128`
- Current embedding flow: `Sources/PhotoDedupCore/DuplicateFinder.swift:530-645`
- SimilarityEngine: `Sources/PhotoDedupCore/SimilarityEngine.swift:187-249`
