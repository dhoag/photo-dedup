# Phase 16: Polish & Error Handling

## Summary

Implemented comprehensive error handling, edge case management, and user experience improvements across the entire photo-dedup application. This phase focused on making the application robust for real-world usage scenarios including iCloud photo handling, corrupted image detection, Live Photos support, session logging, and interruption recovery.

## Files Created

1. **`Sources/PhotoDedupCore/Logger.swift`**
   - File-based session logger with log levels (debug, info, warning, error)
   - Thread-safe writing using `NSLock`
   - Auto-creates log directory at `~/Library/Logs/photo-dedup/`
   - Log rotation keeping the last 10 session files
   - `SessionLogger` class with singleton pattern for global access
   - `ErrorReport` struct for aggregating scan issues (corrupted images, iCloud thumbnails, failures)
   - `ThreadSafeErrorReport` actor for concurrent error tracking
   - Specialized logging methods: `logScanStart()`, `logProgressMilestone()`, `logScanComplete()`

## Files Modified

1. **`Sources/PhotoDedupCore/PhotoLibrary.swift`**
   - Extended `PhotoMetadata` with new fields: `isLivePhoto`, `isRAW`, `burstIdentifier`, `originalFilename`, `uniformTypeIdentifier`
   - Added `PhotoLibraryError` cases: `corruptedImage`, `iCloudDownloadFailed`, `permissionRevoked`
   - Added `PhotoFetchResult` struct combining image data, source, and metadata
   - Added `PhotoDataSource` enum: `.fullResolution`, `.thumbnail`, `.failed`
   - Added `fetchImageDataWithFallback()` method for iCloud photo handling with thumbnail fallback
   - Added `isRAWAsset()` static method for RAW file detection via uniform type identifiers
   - Added `areRAWJPEGPair()` and `findRAWJPEGPairs()` for RAW+JPEG pair recognition
   - Added `isValidImageData()` for corruption detection using magic bytes
   - Supported formats for validation: JPEG, PNG, HEIC, TIFF, GIF

2. **`Sources/PhotoDedupCore/Models.swift`**
   - Extended `Photo` struct with new fields:
     - `isLivePhoto: Bool` - Indicates Live Photo (hash only still image)
     - `isRAW: Bool` - Indicates RAW format
     - `isIncomplete: Bool` - Photo data was unavailable (iCloud)
     - `usedThumbnail: Bool` - Hash based on thumbnail, not full image
     - `pairedPhotoId: String?` - Link to RAW+JPEG pair

3. **`Sources/PhotoDedupCore/Database.swift`**
   - Added `v2_addPhotoMetadata` migration for new photo columns
   - Added `v3_addScanCheckpoint` migration for checkpoint persistence table
   - Added checkpoint CRUD operations: `saveCheckpoint()`, `fetchCheckpoint()`, `deleteCheckpoint()`, `hasCheckpoint()`
   - Checkpoint table stores: id, timestamp, JSON data

4. **`Sources/PhotoDedupCore/HashEngine.swift`**
   - Extended `HashResult` with `isIncomplete` and `usedThumbnail` fields
   - Added progress throttling (100ms minimum between UI updates)
   - Added `Task.yield()` for rate limiting in tight loops
   - Added `computeHashesExtended()` returning additional metadata
   - Added `SafeSet` class for thread-safe Set operations
   - Added `SafeDate` class for thread-safe Date tracking
   - Integrated with `ThreadSafeErrorReport` for error aggregation

5. **`Sources/PhotoDedupCore/DuplicateFinder.swift`**
   - Changed `checkpointInterval` from 100 to 50 for more frequent saves
   - Added `errorReport` property with thread-safe access
   - Added `hasIncompleteScan()` method to check for saved checkpoints
   - Added `getIncompleteScanInfo()` returning checkpoint details and human-readable description
   - Added `clearCheckpoint()` to discard saved progress
   - Integrated session logging for scan lifecycle events

6. **`Sources/photo-dedup/Commands/ScanCommand.swift`**
   - Added `--resume` flag to continue interrupted scans
   - Added `--fresh` flag to discard checkpoints and start new scan
   - Added incomplete scan detection with user prompts
   - Added error report printing showing corrupted/iCloud/failed counts
   - Enhanced error messages with actionable steps (System Settings URLs, file paths)

7. **`Sources/PhotoDedupApp/Views/HomeView.swift`**
   - Enhanced `authorizationRow` with detail messages for denied/limited/restricted states
   - Added `authorizationDetailMessage` computed property with instructions for each state
   - Improved UX by showing actionable guidance based on authorization status

8. **`Sources/PhotoDedupApp/Views/PhotoComparisonView.swift`**
   - Added Live Photo badge (yellow with `livephoto` icon)
   - Added RAW badge (orange with `camera.filters` icon)
   - Added iCloud/Incomplete badge (blue with `icloud` icon)
   - Added warning text "Hash based on thumbnail" for incomplete photos

9. **`Tests/PhotoDedupCoreTests/DuplicateFinderTests.swift`**
   - Updated `testCheckpointInterval` to expect 50 instead of 100

## Technical Decisions

### 1. Session Logging Architecture
- Used singleton pattern (`SessionLogger.shared`) for global access
- Thread-safe writes using `NSLock` to prevent interleaving
- Timestamped log files: `photo-dedup-YYYY-MM-DD-HH-mm-ss.log`
- Log rotation keeps only the 10 most recent files to prevent disk bloat
- Log levels are comparable (`Comparable` protocol) for filtering

```swift
public final class SessionLogger: @unchecked Sendable {
    public static let shared = SessionLogger()
    private let lock = NSLock()

    private func log(level: LogLevel, message: String, ...) {
        lock.lock()
        defer { lock.unlock() }
        // Write to file...
    }
}
```

### 2. iCloud Photo Handling Strategy
- Primary attempt: Request full-resolution image from Photos
- Fallback: Use degraded thumbnail if full image unavailable
- Track usage via `usedThumbnail` flag for transparency
- Mark photos as `isIncomplete` when using degraded data
- Report iCloud thumbnail count in scan summary

```swift
public func fetchImageDataWithFallback(
    for asset: PHAsset,
    allowThumbnailFallback: Bool = true,
    errorReport: ThreadSafeErrorReport? = nil
) async throws -> PhotoFetchResult {
    // Try full resolution first
    // Fall back to thumbnail on failure
    // Track in errorReport
}
```

### 3. Image Validation via Magic Bytes
- Check first bytes of image data against known signatures
- Supported formats:
  - JPEG: `FF D8 FF`
  - PNG: `89 50 4E 47 0D 0A 1A 0A`
  - HEIC: Contains `ftyp` box
  - TIFF: `49 49 2A 00` or `4D 4D 00 2A`
  - GIF: `47 49 46 38`
- Skip corrupted images and log to error report

### 4. RAW File Detection
- Use `PHAssetResource` to get uniform type identifiers
- Match against known RAW UTIs:
  - `com.adobe.raw-image`
  - `com.canon.cr2-raw-image`, `com.canon.cr3-raw-image`
  - `com.nikon.nef-raw-image`
  - `com.sony.arw-raw-image`
  - `com.apple.proraw-image`
  - And many more...

### 5. Checkpoint Persistence
- Store checkpoint in SQLite database (survives app crashes)
- Checkpoint every 50 photos (reduced from 100 for better recovery)
- JSON serialization for checkpoint state
- Clear checkpoint on scan completion or user request

### 6. Progress Throttling
- Minimum 100ms between progress updates to UI
- Prevents UI thread saturation during fast processing
- Still reports final progress regardless of throttle

```swift
let progressThrottleInterval: TimeInterval = 0.1
if now.timeIntervalSince(lastProgressUpdate.value) >= progressThrottleInterval || completed == total {
    progress(completed, total)
    lastProgressUpdate.setValue(now)
}
```

## Challenges and Solutions

### Challenge 1: PHAssetResource.uniformTypeIdentifier Not Optional
**Problem**: Build error when using `if let` binding for `uniformTypeIdentifier` since it's not optional in modern PhotoKit.

**Solution**: Removed conditional binding and used direct property access:
```swift
// Before (wrong):
if let uti = resource.uniformTypeIdentifier { ... }

// After (correct):
let uti = resource.uniformTypeIdentifier
```

### Challenge 2: Thread-Safe Error Aggregation
**Problem**: Multiple concurrent tasks needed to report errors during parallel hash computation.

**Solution**: Created `ThreadSafeErrorReport` actor for safe concurrent access:
```swift
public actor ThreadSafeErrorReport {
    private var report = ErrorReport()

    public func incrementCorruptedImages() {
        report.corruptedImageCount += 1
    }
    // ... other increment methods
}
```

### Challenge 3: Checkpoint Interval Test Failure
**Problem**: Test expected checkpoint interval of 100 but implementation changed to 50.

**Solution**: Updated test to match new intended behavior:
```swift
// Before:
XCTAssertEqual(DuplicateFinder.checkpointInterval, 100)

// After:
XCTAssertEqual(DuplicateFinder.checkpointInterval, 50)
```

### Challenge 4: Live Photo Detection
**Problem**: Needed reliable way to detect Live Photos without examining file extensions.

**Solution**: Use PHAsset's `mediaSubtypes` property:
```swift
let isLivePhoto = asset.mediaSubtypes.contains(.photoLive)
```

## New CLI Flags

| Flag | Description |
|------|-------------|
| `--resume` | Continue a previously interrupted scan |
| `--fresh` | Discard any saved checkpoint and start new scan |

## Error Handling Improvements

### Authorization Denied
```
Error: Photos library access denied.

To grant access:
  1. Open System Settings
  2. Go to Privacy & Security > Photos
  3. Enable access for Terminal (or your terminal app)

Quick access: Run this command to open Settings directly:
  open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Photos'
```

### Scan Interrupted
```
Scan was cancelled.

Your progress has been saved. To resume:
  photo-dedup scan --resume
```

### Database Error
```
Database error: <message>

Try these steps:
  1. Check disk space is available
  2. Delete the database: rm -rf ~/Library/Application\ Support/photo-dedup/
  3. Run the scan again
```

## GUI Badges

| Badge | Color | Meaning |
|-------|-------|---------|
| Live | Yellow | Live Photo (still image hashed) |
| RAW | Orange | RAW format image |
| Incomplete | Blue | Hash based on thumbnail (iCloud) |

## Future Improvements

1. **Automatic iCloud Download**: Option to download full-resolution before hashing
2. **RAW+JPEG Auto-Grouping**: Automatically group RAW+JPEG pairs as duplicates
3. **Smart Retry**: Retry failed photos after network improvements
4. **Export Logs**: Add CLI command to export/view session logs
5. **Log Levels**: Add `--log-level` flag for configurable verbosity

## Validation

- `swift build` passes without errors
- All 231 tests pass
- Session logging writes to `~/Library/Logs/photo-dedup/`
- Checkpoint saved every 50 photos
- GUI displays badges for Live Photos, RAW, and incomplete photos
- CLI provides actionable error messages with System Settings links
