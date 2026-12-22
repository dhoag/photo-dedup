# LED Phase Indicators Implementation Plan

## Overview

Add LED-style phase indicators to the scan progress UI that show the status of each scan phase. Each phase gets a small round LED light that displays: unlit (pending), red (in progress), green (complete), or gray (disabled/skipped).

## Current State Analysis

- **UI Framework**: SwiftUI (macOS 14+)
- **Progress tracking**: `ScanProgress` struct in `Models.swift:289-342`
- **Current phases**: `hashing`, `embedding`, `grouping`, `complete`
- **Progress UI**: `HomeView.swift:320-380` with linear progress bar
- **Phase text**: `ScanViewModel.swift:74-88` provides human-readable descriptions

### Key Discoveries:
- Photo fetching is NOT currently a tracked phase (`DuplicateFinder.swift:348`)
- Embedding phase only runs in "Full" mode, skipped in "Exact Match" mode
- Progress callbacks already marshal updates to main thread via `Task { @MainActor in ... }`

## Desired End State

The scan progress section will display 4 LED indicators in a horizontal row:
1. **Loading** - Fetching photos from library
2. **Hashing** - Computing SHA-256 hashes
3. **Embedding** - Generating visual embeddings (gray if Exact Match mode)
4. **Grouping** - Finding duplicate groups

LED States:
- **Unlit**: Phase not yet started (no fill, subtle border)
- **Red**: Phase currently in progress (red fill with subtle glow)
- **Green**: Phase complete (green fill)
- **Gray**: Phase skipped/disabled (gray fill, used for embedding in Exact Match mode)

When scan completes, all applicable LEDs will be green.

### Verification:
- Run app, start a scan in Full mode - see all 4 LEDs light up sequentially
- Run app, start a scan in Exact Match mode - embedding LED stays gray, others light up
- Cancel mid-scan - LEDs reflect the state at cancellation

## What We're NOT Doing

- Removing the existing linear progress bar (it stays alongside LEDs)
- Adding individual progress bars per phase
- Changing the backend scan logic
- Adding animations beyond a simple glow effect

## Implementation Approach

1. Add a new `loading` phase to `ScanProgress.Phase`
2. Update `DuplicateFinder` to report the loading phase during photo fetch
3. Create a reusable `PhaseLEDView` SwiftUI component
4. Create a `PhaseIndicatorRow` that displays all 4 LEDs with labels
5. Update `ScanViewModel` to track which phases are applicable (for gray/disabled state)
6. Integrate into `HomeView.scanProgressSection`

---

## Phase 1: Add Loading Phase to Data Model

### Overview
Add a `loading` phase to track photo fetching and update the phase enum.

### Changes Required:

#### 1. Update ScanProgress.Phase enum
**File**: `Sources/PhotoDedupCore/Models.swift`
**Changes**: Add `loading` case before `hashing`

```swift
public enum Phase: String, Codable {
    case loading    // NEW: Fetching photos from library
    case hashing
    case embedding
    case grouping
    case complete
}
```

#### 2. Update ScanViewModel phase descriptions
**File**: `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift`
**Changes**: Add description for loading phase in `phaseDescription` computed property

```swift
var phaseDescription: String {
    guard let progress = progress else { return "" }

    switch progress.phase {
    case .loading:
        return "Loading photos..."
    case .hashing:
        return "Hashing photos..."
    case .embedding:
        return "Generating visual embeddings..."
    case .grouping:
        return "Finding duplicate groups..."
    case .complete:
        return "Complete"
    }
}
```

### Success Criteria:

#### Automated Verification:
- [ ] Project builds without errors: `swift build`
- [ ] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] N/A - No UI changes yet

**Implementation Note**: After completing this phase, proceed to Phase 2.

---

## Phase 2: Report Loading Phase from DuplicateFinder

### Overview
Update DuplicateFinder to report progress during the photo fetching step.

### Changes Required:

#### 1. Report loading phase before fetching photos
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: Add progress callback before and after `fetchAllPhotos()`

In the `performScan` method, around line 346-349, update to:

```swift
// Step 3: Fetch all photos - report loading phase
logger.info("Fetching photos from library")
var progress = ScanProgress(
    totalPhotos: 0,  // Unknown until fetch completes
    processedPhotos: 0,
    phase: .loading,
    startedAt: startTime
)
progressHandler(progress)

let assets = try await photoLibrary.fetchAllPhotos()
let totalPhotos = assets.count

guard totalPhotos > 0 else {
    // No photos to process
    return ScanResult(
        totalPhotos: 0,
        duplicateGroupCount: 0,
        duplicatePhotoCount: 0,
        estimatedSavings: 0,
        mode: mode,
        similarityThreshold: mode == .full ? Double(similarityThreshold) : nil,
        duration: Date().timeIntervalSince(startTime)
    )
}

// Update progress with actual photo count, transition to hashing
progress = ScanProgress(
    totalPhotos: totalPhotos,
    processedPhotos: 0,
    phase: .hashing,
    startedAt: startTime
)
progressHandler(progress)
```

### Success Criteria:

#### Automated Verification:
- [ ] Project builds without errors: `swift build`
- [ ] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] Start a scan and observe the phase description shows "Loading photos..." initially

**Implementation Note**: After completing this phase, proceed to Phase 3.

---

## Phase 3: Create LED View Components

### Overview
Create reusable SwiftUI components for the LED indicators.

### Changes Required:

#### 1. Create PhaseLEDView component
**File**: `Sources/PhotoDedupApp/Views/Components/PhaseLEDView.swift` (NEW FILE)
**Changes**: Create the LED view component

```swift
import SwiftUI

/// Represents the visual state of a phase LED indicator.
enum LEDState {
    case unlit      // Not yet started
    case active     // Currently in progress (red)
    case complete   // Finished (green)
    case disabled   // Skipped/not applicable (gray)
}

/// A small round LED indicator for a scan phase.
struct PhaseLEDView: View {
    let state: LEDState
    let label: String

    private var fillColor: Color {
        switch state {
        case .unlit:
            return .clear
        case .active:
            return .red
        case .complete:
            return .green
        case .disabled:
            return .gray.opacity(0.5)
        }
    }

    private var borderColor: Color {
        switch state {
        case .unlit:
            return .secondary.opacity(0.3)
        case .active:
            return .red
        case .complete:
            return .green
        case .disabled:
            return .gray.opacity(0.3)
        }
    }

    private var glowRadius: CGFloat {
        state == .active ? 4 : 0
    }

    var body: some View {
        VStack(spacing: 6) {
            Circle()
                .fill(fillColor)
                .frame(width: 12, height: 12)
                .overlay(
                    Circle()
                        .stroke(borderColor, lineWidth: 1.5)
                )
                .shadow(color: state == .active ? .red.opacity(0.5) : .clear, radius: glowRadius)

            Text(label)
                .font(.caption2)
                .foregroundStyle(state == .disabled ? .secondary.opacity(0.5) : .secondary)
        }
    }
}

#Preview {
    HStack(spacing: 24) {
        PhaseLEDView(state: .unlit, label: "Unlit")
        PhaseLEDView(state: .active, label: "Active")
        PhaseLEDView(state: .complete, label: "Complete")
        PhaseLEDView(state: .disabled, label: "Disabled")
    }
    .padding()
}
```

#### 2. Create PhaseIndicatorRow component
**File**: `Sources/PhotoDedupApp/Views/Components/PhaseIndicatorRow.swift` (NEW FILE)
**Changes**: Create the row of LED indicators

```swift
import SwiftUI
import PhotoDedupCore

/// A row of LED indicators showing the status of each scan phase.
struct PhaseIndicatorRow: View {
    let currentPhase: ScanProgress.Phase?
    let isEmbeddingEnabled: Bool  // false for Exact Match mode

    private func ledState(for phase: ScanProgress.Phase) -> LEDState {
        guard let current = currentPhase else {
            return .unlit
        }

        // Special handling for embedding phase when disabled
        if phase == .embedding && !isEmbeddingEnabled {
            return .disabled
        }

        // Determine state based on phase ordering
        let phaseOrder: [ScanProgress.Phase] = [.loading, .hashing, .embedding, .grouping, .complete]

        guard let currentIndex = phaseOrder.firstIndex(of: current),
              let phaseIndex = phaseOrder.firstIndex(of: phase) else {
            return .unlit
        }

        if current == .complete {
            // All phases complete (except disabled embedding)
            if phase == .embedding && !isEmbeddingEnabled {
                return .disabled
            }
            return .complete
        }

        if phaseIndex < currentIndex {
            return .complete
        } else if phaseIndex == currentIndex {
            return .active
        } else {
            return .unlit
        }
    }

    var body: some View {
        HStack(spacing: 24) {
            PhaseLEDView(state: ledState(for: .loading), label: "Loading")
            PhaseLEDView(state: ledState(for: .hashing), label: "Hashing")
            PhaseLEDView(state: ledState(for: .embedding), label: "Embedding")
            PhaseLEDView(state: ledState(for: .grouping), label: "Grouping")
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Loading Phase") {
    PhaseIndicatorRow(currentPhase: .loading, isEmbeddingEnabled: true)
        .padding()
}

#Preview("Hashing Phase") {
    PhaseIndicatorRow(currentPhase: .hashing, isEmbeddingEnabled: true)
        .padding()
}

#Preview("Embedding Disabled") {
    PhaseIndicatorRow(currentPhase: .hashing, isEmbeddingEnabled: false)
        .padding()
}

#Preview("Complete") {
    PhaseIndicatorRow(currentPhase: .complete, isEmbeddingEnabled: true)
        .padding()
}
```

### Success Criteria:

#### Automated Verification:
- [ ] Project builds without errors: `swift build`
- [ ] SwiftUI previews render correctly in Xcode

#### Manual Verification:
- [ ] Preview the PhaseLEDView and verify all 4 states display correctly
- [ ] Preview the PhaseIndicatorRow and verify phase transitions work

**Implementation Note**: After completing this phase, proceed to Phase 4.

---

## Phase 4: Integrate LEDs into HomeView

### Overview
Add the PhaseIndicatorRow to the scan progress section and wire up the state.

### Changes Required:

#### 1. Update ScanViewModel with embedding mode flag
**File**: `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift`
**Changes**: Add computed property to indicate if embedding is enabled

Add this computed property around line 117 (after `areControlsDisabled`):

```swift
/// Whether embedding phase is enabled (true for full mode).
var isEmbeddingEnabled: Bool {
    mode == .full
}
```

#### 2. Update HomeView scanProgressSection
**File**: `Sources/PhotoDedupApp/Views/HomeView.swift`
**Changes**: Add PhaseIndicatorRow above the existing progress bar

Replace the `scanProgressSection` (lines 320-380) with:

```swift
@ViewBuilder
private var scanProgressSection: some View {
    SectionContainer(
        title: "Scanning...",
        systemImage: "arrow.triangle.2.circlepath"
    ) {
        VStack(spacing: 20) {
            // Phase LED indicators
            PhaseIndicatorRow(
                currentPhase: scanViewModel.progress?.phase,
                isEmbeddingEnabled: scanViewModel.isEmbeddingEnabled
            )
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Phase description
            HStack {
                Text("Phase")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(scanViewModel.phaseDescription)
                    .fontWeight(.medium)
            }
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Progress bar
            VStack(spacing: 8) {
                ProgressView(value: scanViewModel.progress?.progress ?? 0) {
                    HStack {
                        Text(scanViewModel.progressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(scanViewModel.progressPercentage)%")
                            .font(.caption)
                            .fontWeight(.medium)
                            .monospacedDigit()
                    }
                }
                .progressViewStyle(.linear)

                if let timeRemaining = scanViewModel.estimatedTimeRemaining {
                    Text("Estimated time remaining: \(timeRemaining)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Cancel button
            Button(role: .destructive) {
                scanViewModel.cancelScan()
            } label: {
                HStack {
                    Image(systemName: "xmark")
                    Text("Cancel")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}
```

### Success Criteria:

#### Automated Verification:
- [ ] Project builds without errors: `swift build`
- [ ] All existing tests pass: `swift test`

#### Manual Verification:
- [ ] Start a Full mode scan - see Loading LED turn red, then green as it transitions to Hashing
- [ ] See all 4 LEDs light up green→red→green sequentially through the phases
- [ ] Start an Exact Match scan - see Embedding LED stay gray throughout
- [ ] When scan completes, all applicable LEDs are green
- [ ] Cancel mid-scan and verify LEDs reflect the cancelled state

**Implementation Note**: This completes the implementation.

---

## Testing Strategy

### Unit Tests:
- Test `LEDState` determination logic for various phase combinations
- Test that `isEmbeddingEnabled` returns correct value based on mode

### Integration Tests:
- N/A - UI changes primarily require manual verification

### Manual Testing Steps:
1. Launch app and start a Full mode scan with a large photo library (1000+ photos)
2. Observe Loading LED turns red during photo fetch
3. Observe sequential phase transitions: Loading→Hashing→Embedding→Grouping
4. Verify all LEDs green at completion
5. Start an Exact Match scan
6. Verify Embedding LED stays gray/disabled
7. Cancel a scan mid-hashing and verify LED states
8. Test with a small library to ensure quick transitions still work

## Performance Considerations

- LED updates happen on the main thread via existing `@MainActor` progress callbacks
- No additional computation required - just reading existing phase state
- Shadow/glow effect is minimal and GPU-accelerated

## File Summary

| File | Action | Purpose |
|------|--------|---------|
| `Sources/PhotoDedupCore/Models.swift` | Modify | Add `loading` phase |
| `Sources/PhotoDedupCore/DuplicateFinder.swift` | Modify | Report loading phase |
| `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift` | Modify | Add phase description & embedding flag |
| `Sources/PhotoDedupApp/Views/Components/PhaseLEDView.swift` | Create | LED indicator component |
| `Sources/PhotoDedupApp/Views/Components/PhaseIndicatorRow.swift` | Create | Row of phase LEDs |
| `Sources/PhotoDedupApp/Views/HomeView.swift` | Modify | Integrate PhaseIndicatorRow |

## References

- Current progress UI: `Sources/PhotoDedupApp/Views/HomeView.swift:320-380`
- ScanProgress model: `Sources/PhotoDedupCore/Models.swift:289-342`
- DuplicateFinder workflow: `Sources/PhotoDedupCore/DuplicateFinder.swift:315-582`
