# Improve CLI Loading Progress Implementation Plan

## Overview

Improve the CLI progress feedback during the photo loading phase. Currently, users see "Preparing... Starting..." with no feedback while `fetchAllPhotoIds()` and `fetchPhotos(byIds:)` run, which can take significant time on large libraries. The solution adds a time-based progress bar during loading, using the known photo count and estimated loading rate (~725 photos/second).

## Current State Analysis

**Problem Flow:**
1. `ScanCommand.swift:111` prints "Starting scan..."
2. `DuplicateFinder.swift:368-374` creates progress with `phase: .preparing`, calls handler once
3. `DuplicateFinder.swift:394` runs `fetchAllPhotoIds()` - **NO PROGRESS** (slow on large libs)
4. `DuplicateFinder.swift:443` runs `fetchPhotos(byIds:)` - **NO PROGRESS** (loads PHAssets)
5. `DuplicateFinder.swift:451-459` finally transitions to `.hashing` with actual progress

**Key Discoveries:**
- Photo count is already fetched early at `DuplicateFinder.swift:365`
- The loading rate is approximately 725 photos/second (user-observed)
- `ProgressDisplay` already handles phase transitions at line 186-226
- The `ScanProgress.Phase` enum is at `Models.swift:328-334`

## Desired End State

When a scan starts:
1. Brief "Preparing..." message appears
2. Transitions to "Loading photos..." with a time-based progress bar
3. Progress bar shows estimated time remaining (e.g., "Loading photos... [========>     ] 45% (~12s remaining)")
4. Once loading completes, transitions to "Loading and hashing..." with the existing count-based progress

**Verification:**
- Run `photo-dedup scan --fresh` on a library with 10,000+ photos
- Observe time-based progress during loading phase
- Progress should be smooth and give reasonable time estimates

## What We're NOT Doing

- Not modifying `fetchAllPhotoIds()` to report actual item-by-item progress (would require significant refactoring)
- Not adding checkpointing to the loading phase (too transient)
- Not changing the hashing or embedding progress (already works well)

## Implementation Approach

Add a new `.loading` phase to `ScanProgress.Phase` that uses time-based progress estimation rather than item counting. Update `ProgressDisplay` to handle time-based progress with estimated remaining time. Update `DuplicateFinder` to report progress during the loading phase.

---

## Phase 1: Add Loading Phase to Model

### Overview
Add a new `.loading` phase enum case and support for time-based progress in `ScanProgress`.

### Changes Required:

#### 1. Update ScanProgress.Phase Enum
**File**: `Sources/PhotoDedupCore/Models.swift`
**Changes**: Add `.loading` case after `.preparing`

```swift
public enum Phase: String, Codable {
    case preparing  // Initial setup (fast)
    case loading    // Loading photo IDs from library (time-based progress)
    case hashing    // Loading image data and computing hashes
    case embedding
    case grouping
    case complete
}
```

#### 2. Add Time-Based Progress Fields to ScanProgress
**File**: `Sources/PhotoDedupCore/Models.swift`
**Changes**: Add fields for estimated load time tracking

```swift
public struct ScanProgress: Codable, Equatable {
    // ... existing fields ...

    /// Estimated time for loading phase (based on photo count and rate)
    public var estimatedLoadTime: TimeInterval?

    /// When the loading phase started (for time-based progress)
    public var loadingStartedAt: Date?

    // ... rest of struct ...
}
```

Update the `init` to include new parameters with default values.

### Success Criteria:

#### Automated Verification:
- [x] Project builds successfully: `swift build`
- [x] Tests pass: `swift test`

#### Manual Verification:
- [ ] N/A for this phase (model changes only)

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation before proceeding to the next phase.

---

## Phase 2: Update ProgressDisplay for Loading Phase

### Overview
Modify `ProgressDisplay` to handle the new `.loading` phase with time-based progress display.

### Changes Required:

#### 1. Add Phase Name
**File**: `Sources/photo-dedup/Utilities/ProgressDisplay.swift`
**Changes**: Add case for `.loading` in `phaseName(for:)` method

```swift
private func phaseName(for phase: ScanProgress.Phase) -> String {
    switch phase {
    case .preparing:
        return "Preparing"
    case .loading:
        return "Loading photos"
    case .hashing:
        return "Loading and hashing"
    case .embedding:
        return "Computing embeddings"
    case .grouping:
        return "Finding duplicates"
    case .complete:
        return "Complete"
    }
}
```

#### 2. Add Time-Based Progress Display
**File**: `Sources/photo-dedup/Utilities/ProgressDisplay.swift`
**Changes**: Add method to calculate and display time-based progress

```swift
/// Calculates progress based on elapsed time vs estimated time.
private func calculateTimeBasedProgress(_ progress: ScanProgress) -> Double {
    guard let loadingStartedAt = progress.loadingStartedAt,
          let estimatedLoadTime = progress.estimatedLoadTime,
          estimatedLoadTime > 0 else {
        return 0
    }

    let elapsed = Date().timeIntervalSince(loadingStartedAt)
    // Cap at 95% to avoid showing "complete" before actually done
    return min(0.95, elapsed / estimatedLoadTime)
}

/// Formats remaining time for display.
private func formatRemainingTime(_ remaining: TimeInterval) -> String {
    if remaining < 1 {
        return "<1s"
    } else if remaining < 60 {
        return "~\(Int(remaining))s"
    } else {
        let minutes = Int(remaining / 60)
        let seconds = Int(remaining.truncatingRemainder(dividingBy: 60))
        return "~\(minutes)m \(seconds)s"
    }
}
```

#### 3. Update displayNormal for Time-Based Progress
**File**: `Sources/photo-dedup/Utilities/ProgressDisplay.swift`
**Changes**: Handle `.loading` phase specially in `displayNormal`

In `displayNormal(progress:)`, after the phase change handling, add:

```swift
// Handle time-based progress for loading phase
if progress.phase == .loading {
    let timeProgress = calculateTimeBasedProgress(progress)

    // Only update if progress changed significantly
    let progressPercent = (timeProgress * 100).rounded()
    if progressPercent == (lastProgress * 100).rounded() {
        return
    }
    lastProgress = timeProgress

    let bar = renderProgressBar(timeProgress)
    let percent = Formatting.formatPercent(timeProgress)

    var line = "[\(bar)] \(percent)"

    // Add remaining time estimate
    if let loadingStartedAt = progress.loadingStartedAt,
       let estimatedLoadTime = progress.estimatedLoadTime {
        let elapsed = Date().timeIntervalSince(loadingStartedAt)
        let remaining = max(0, estimatedLoadTime - elapsed)
        line += " (\(formatRemainingTime(remaining)) remaining)"
    }

    if isTTY {
        clearLine()
        print(line, terminator: "")
        fflush(stdout)
    } else {
        if Int(progressPercent) % 10 == 0 {
            print(line)
        }
    }

    lastLineLength = line.count
    return  // Don't fall through to normal count-based display
}
```

Similarly update `displayVerbose` to handle the `.loading` phase.

### Success Criteria:

#### Automated Verification:
- [x] Project builds successfully: `swift build`
- [x] Tests pass: `swift test`

#### Manual Verification:
- [ ] N/A for this phase (display changes only, not yet connected)

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation before proceeding to the next phase.

---

## Phase 3: Update DuplicateFinder to Report Loading Progress

### Overview
Modify `DuplicateFinder.performScan()` to transition to the `.loading` phase and report time-based progress during photo loading.

### Changes Required:

#### 1. Add Loading Rate Constant
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Add estimated loading rate constant near other constants

```swift
/// Estimated photo loading rate (photos per second) for progress estimation.
/// Based on observed performance on typical hardware.
public static let estimatedLoadingRate: Double = 725.0
```

#### 2. Add Timer-Based Progress Reporting During Loading
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: In `performScan()`, after getting photo count, start time-based progress

After line 366 (`logger.info("Photo library reports \(expectedCount) photos")`), add:

```swift
// Calculate estimated loading time for progress display
let estimatedLoadTime = Double(expectedCount) / Self.estimatedLoadingRate

// Transition to loading phase with time-based progress
var loadingProgress = ScanProgress(
    totalPhotos: expectedCount,
    processedPhotos: 0,
    phase: .loading,
    startedAt: startTime,
    estimatedLoadTime: estimatedLoadTime,
    loadingStartedAt: Date()
)
progressHandler(loadingProgress)

// Start a task to update progress periodically during loading
let progressUpdateTask = Task { [weak self] in
    guard let self = self else { return }

    // Update every 500ms during loading
    while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 500_000_000)

        // Only update if still in loading phase
        guard loadingProgress.phase == .loading else { break }

        progressHandler(loadingProgress)
    }
}
```

Before the `fetchAllPhotoIds()` call, the progress task is already running.

After all loading is complete (after line 449 `logger.info("Total loading time: ...)`), cancel the progress task and transition:

```swift
// Stop the progress update task
progressUpdateTask.cancel()
```

Then the existing transition to `.hashing` phase continues.

### Success Criteria:

#### Automated Verification:
- [x] Project builds successfully: `swift build`
- [x] Tests pass: `swift test`

#### Manual Verification:
- [ ] Run `photo-dedup scan --fresh` on a library with 5,000+ photos
- [ ] Observe "Loading photos" phase with time-based progress bar
- [ ] Progress bar updates smoothly every ~500ms
- [ ] Remaining time estimate is reasonable
- [ ] Transition to "Loading and hashing" phase happens correctly

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 4: Polish and Edge Cases

### Overview
Handle edge cases and ensure smooth user experience.

### Changes Required:

#### 1. Handle Small Libraries
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Skip loading phase for small libraries where it would be instant

```swift
// Only show loading progress for larger libraries (>1000 photos, >1.5s estimated)
let minLoadTimeForProgress = 1.5  // seconds
if estimatedLoadTime > minLoadTimeForProgress {
    // Show loading progress (as implemented in Phase 3)
} else {
    // For small libraries, just show preparing, then jump to hashing
}
```

#### 2. Handle Accurate Completion
**File**: `Sources/photo-dedup/Utilities/ProgressDisplay.swift`
**Changes**: When `.loading` phase completes, ensure progress shows 100%

In `handlePhaseChange`, when transitioning from `.loading`:

```swift
if oldPhase == .loading {
    // Clear the time-based progress line cleanly
    if isTTY && lastLineLength > 0 {
        print()
    }
    let completionLine = "[\(phaseName(for: oldPhase))] Complete - \(durationStr)"
    print(completionLine)
    lastLineLength = 0
}
```

### Success Criteria:

#### Automated Verification:
- [ ] Project builds successfully: `swift build`
- [ ] Tests pass: `swift test`

#### Manual Verification:
- [ ] Small library (<500 photos): Loading phase is skipped or very brief
- [ ] Large library (10,000+ photos): Smooth progress during loading
- [ ] Progress transitions cleanly from loading to hashing

**Implementation Note**: After completing this phase and all automated verification passes, pause here for final manual verification.

---

## Testing Strategy

### Unit Tests:
- Test `calculateTimeBasedProgress` with various elapsed/estimated combinations
- Test `formatRemainingTime` with edge cases (0s, 59s, 1m, 1h+)

### Integration Tests:
- Mock photo library with configurable delay to test progress updates

### Manual Testing Steps:
1. Run on empty library - should complete quickly with minimal progress display
2. Run on small library (100 photos) - loading phase should be brief
3. Run on medium library (5,000 photos) - should see ~7s of loading progress
4. Run on large library (50,000+ photos) - should see ~70s of loading progress
5. Verify time estimates are reasonably accurate (within 50%)
6. Verify smooth transitions between phases
7. Test with `--verbose` flag to ensure verbose output works
8. Test with `--quiet` flag to ensure it suppresses loading progress

## Performance Considerations

- Progress updates every 500ms are lightweight (just time calculation)
- No additional photo loading overhead (same operations, just with feedback)
- Timer task is cancelled promptly when loading completes

## References

- ScanProgress model: `Sources/PhotoDedupCore/Models.swift:294-368`
- ProgressDisplay: `Sources/photo-dedup/Utilities/ProgressDisplay.swift`
- DuplicateFinder.performScan: `Sources/PhotoDedupCore/DuplicateFinder.swift:330-718`
- Current phase handling: `ProgressDisplay.swift:186-226`
