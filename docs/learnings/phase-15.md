# Phase 15: GUI Duplicates Browser

## Summary

Implemented a comprehensive GUI duplicates browser interface for reviewing and managing duplicate photo groups. The implementation includes a sidebar for group navigation, a detail view for photo comparison, batch action controls, and keyboard shortcuts for efficient review workflows.

## Files Created

1. **`Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`**
   - `@Observable` view model for managing duplicates review state
   - Properties: `groups`, `selectedGroupId`, `reviewedGroupIds`, `trustModeEnabled`
   - Photo and group info wrapper types (`PhotoInfo`, `GroupInfo`) with computed display properties
   - Thumbnail caching and async loading system
   - Methods: `confirmGroup()`, `skipGroup()`, `swapKeeper()`, `deleteMarked()`, `exportReport()`

2. **`Sources/PhotoDedupApp/Views/DuplicatesBrowserView.swift`**
   - Main duplicates review interface with HSplitView layout
   - Left sidebar: Groups list with thumbnails, count, and mode badges
   - Right detail area: Selected group's photos in a grid layout
   - Keyboard shortcut handling for efficient review
   - Sub-components: `GroupRowView`, `GroupDetailView`, `PhotoCardView`

3. **`Sources/PhotoDedupApp/Views/PhotoComparisonView.swift`**
   - Full-screen photo comparison with zoom and pan
   - Magnification gesture for zoom (0.5x - 5.0x)
   - Drag gesture for pan navigation
   - Metadata overlay with resolution, size, date, quality score
   - Navigation between photos with arrow keys
   - `PhotoComparisonSheet` for modal presentation

4. **`Sources/PhotoDedupApp/Views/BatchActionsBar.swift`**
   - Bottom toolbar with review progress indicator
   - Trust Mode toggle with visual feedback
   - Delete Marked button showing count and total size
   - Export Report button for generating text reports
   - `CompactBatchActionsBar` variant for smaller screens
   - `KeyboardShortcutsOverlay` help view

## Files Modified

1. **`Sources/PhotoDedupApp/Views/ContentView.swift`**
   - Added `DuplicatesViewModel` state
   - Replaced placeholder `DuplicatesView` with `DuplicatesBrowserView`
   - Updated scan completion callback to reload duplicates browser
   - Removed old placeholder views (`DuplicatesView`, `DuplicateGroupRow`)

## Technical Decisions

### 1. View Model Architecture
- Used `@Observable` macro with `@ObservationIgnored` for non-reactive properties (caches, tasks)
- Wrapper types (`PhotoInfo`, `GroupInfo`) extend core models with UI-specific state
- Thumbnail loading uses async Task cancellation pattern for cleanup

### 2. Thumbnail Loading Strategy
- Dictionary-based cache (`thumbnailCache`) for loaded images
- Task-based loading with deduplication (`loadingTasks`)
- Uses `PHCachingImageManager` for efficient prefetching
- Falls back to placeholder during loading

### 3. SwiftUI Patterns
- `@Bindable` property wrapper for two-way binding to `@Observable` objects
- Local `let vm = viewModel` captures to avoid closure scope issues with `@Bindable`
- `ScrollViewReader` for programmatic scroll to selected items
- Confirmation dialog for destructive delete action

### 4. Keyboard Navigation
- `onKeyPress` modifiers for single-key shortcuts
- Custom `keyboardShortcut` view extension for modifier combinations
- Number keys 1-9 for keeper selection
- Return/Right Arrow for confirm, S for skip, T for trust mode

### 5. Layout Design
- `HSplitView` for resizable sidebar
- `LazyVGrid` with adaptive columns for photo cards
- Sticky bottom action bar with batch controls
- Visual indicators for keeper (green border, star badge) and deletion (red badge)

## Challenges and Solutions

### Challenge 1: @Bindable Closure Scope
**Problem**: Direct method calls on `viewModel` inside closures failed when using `@Bindable` wrapper because it creates a `Binding<DuplicatesViewModel>` instead of the raw type.

**Solution**: Create a local `let vm = viewModel` capture at the beginning of view builders, then use `vm` for method calls while using `$viewModel` only for actual bindings.

```swift
@ViewBuilder
private var groupDetailView: some View {
    let vm = viewModel  // Capture raw reference
    if let group = vm.selectedGroup {
        GroupDetailView(
            selectedPhotoId: $viewModel.selectedPhotoId,  // Use $ for binding
            thumbnailProvider: { vm.thumbnail(for: $0) }  // Use vm for method calls
        )
    }
}
```

### Challenge 2: NSImage/AppKit Imports
**Problem**: View model needed AppKit types (`NSImage`, `NSSavePanel`) but didn't have the import.

**Solution**: Added explicit `import AppKit` and `import UniformTypeIdentifiers` for macOS-specific types.

### Challenge 3: Async Thumbnail Loading
**Problem**: Loading thumbnails synchronously would block the UI.

**Solution**: Implemented async loading with task tracking to prevent duplicate requests:
```swift
private var loadingTasks: [String: Task<Void, Never>] = [:]

func thumbnail(for photoId: String) -> NSImage? {
    if let cached = thumbnailCache[photoId] { return cached }
    if loadingTasks[photoId] == nil {
        loadThumbnail(for: photoId)  // Starts async task
    }
    return nil  // Show placeholder while loading
}
```

## Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| Return / Right Arrow | Confirm group and next |
| S | Skip group |
| 1-9 | Select photo as keeper |
| T | Toggle Trust Mode |
| Cmd+Delete | Delete all marked |
| Escape | Close photo preview |
| Left/Right (in preview) | Navigate photos |

## Future Improvements

1. **Undo Support**: Add undo/redo for keeper changes before deletion
2. **Side-by-side Comparison**: True split-view comparing two photos
3. **Filtering**: Filter groups by mode (exact/similar) or review status
4. **Batch Keeper Selection**: Auto-select all suggested keepers in trust mode
5. **Image Diff Overlay**: Visual diff highlighting differences between similar photos
6. **Export Options**: CSV export, JSON export, integration with other tools

## Validation

- `swift build` passes without errors
- All new files follow existing code style conventions
- View hierarchy properly structured with MARK comments
- Keyboard shortcuts documented in UI overlay
