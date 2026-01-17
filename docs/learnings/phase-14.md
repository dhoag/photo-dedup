# Phase 14: GUI Home/Status View with Scanning

## Summary

Implemented the full Home/Status view for the Photo Dedup macOS application, including authorization status display, library statistics, scan configuration controls, and real-time progress tracking during scans.

## Files Created

### 1. `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift`

Observable view model for managing scan operations:
- **Configuration State**: `mode` (DetectionMode) and `threshold` (Float, 0.80-0.99)
- **Scan State**: `isScanning`, `progress`, `lastResult`, `error`
- **Actions**: `startScan()` async, `cancelScan()`
- **Computed Properties**: `progressPercentage`, `phaseDescription`, `progressText`, `estimatedTimeRemaining`
- Uses `@ObservationIgnored` for the DuplicateFinder dependency
- Provides callback `onScanComplete` for notifying when scan finishes

### 2. `Sources/PhotoDedupApp/Views/HomeView.swift`

Complete home view implementation with:

**Library Section**:
- Authorization status with icon and color coding
- "Request Access" button when not determined
- "Open Settings" button when denied (opens System Preferences)
- Photo count display when authorized

**Last Scan Section**:
- Shows scan date, mode, and duplicate counts
- Only visible when there's scan history or existing duplicate groups

**Scan Controls Section**:
- Segmented picker for Exact/Full detection mode
- Similarity threshold slider (0.80-0.99) - only enabled for Full mode
- Prominent "Start Scan" button
- Mode descriptions explaining speed/capability tradeoffs

**Scan Progress Section**:
- Replaces scan controls during active scan
- Shows current phase (Hashing, Embedding, Grouping, Complete)
- Progress bar with percentage and photo count
- Estimated time remaining
- Cancel button

**Helper Components**:
- `SectionContainer`: Reusable container with title and icon
- `InfoRow`: Label/value pair display

## Files Modified

### 1. `Sources/PhotoDedupApp/Views/ContentView.swift`

- Removed inline HomeView (now in separate file)
- Added `@State private var scanViewModel = ScanViewModel()`
- Updated HomeView and DuplicatesView to receive scanViewModel
- Added `configureScanViewModel()` to wire up scan completion callback
- Updated DuplicatesView to accept scanViewModel and enable scan button

### 2. `Sources/PhotoDedupApp/ViewModels/AppViewModel.swift`

- Added `updateScanResult(_ result: ScanResult)` method
- This method updates `lastScanResult` and reloads duplicate groups from database

## Architecture Decisions

### 1. Separate ScanViewModel

Created a dedicated ScanViewModel rather than adding scan state to AppViewModel because:
- Clear separation of concerns (scan operations vs. app-wide state)
- Scan state is transient, not persisted
- Easier to test scan logic in isolation
- Follows single responsibility principle

### 2. @Bindable for ScanViewModel

Used `@Bindable var scanViewModel: ScanViewModel` in HomeView to enable two-way binding for mode picker and threshold slider. This is the proper SwiftUI pattern for @Observable classes when you need to bind to their properties.

### 3. Progress Updates via Callback

The DuplicateFinder uses a closure-based progress handler that's called from background threads. The ScanViewModel uses `Task { @MainActor in ... }` to ensure progress updates happen on the main thread for UI safety.

### 4. Open Settings Link

For denied authorization, the view opens System Preferences directly using:
```swift
URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")
```

## Technical Notes

### SwiftUI Observations

1. **@Observable with @State**: When using @Observable classes with @State in SwiftUI, changes to observed properties automatically trigger view updates.

2. **@Bindable**: Use @Bindable when you need to create two-way bindings to properties of an @Observable object (like with Picker or Slider).

3. **@ObservationIgnored**: Used for properties that shouldn't trigger view updates (like the DuplicateFinder instance).

### Thread Safety

- ScanViewModel is marked `@MainActor` to ensure all state updates happen on the main thread
- Progress updates from DuplicateFinder are wrapped in `Task { @MainActor in }` blocks

### Async/Await Integration

- `startScan()` is an async method that wraps the DuplicateFinder's async scan operation
- Button actions use `Task { }` to call async methods from synchronous context
- After scan completion, `viewModel.refreshData()` is called to reload duplicate groups

## Testing Notes

To test the implementation:
1. Run the app and verify authorization status displays correctly
2. Request access if not authorized
3. Verify photo count appears after authorization
4. Configure scan mode and threshold
5. Start a scan and observe progress updates
6. Cancel a scan to verify cancellation works
7. Complete a scan and verify results appear

## Future Enhancements

1. **Scan History**: Persist scan results to database for historical tracking
2. **Resume Capability**: Use checkpoint data to resume interrupted scans
3. **Notifications**: System notification when scan completes in background
4. **Estimated Duration**: Pre-scan estimation based on library size and mode
