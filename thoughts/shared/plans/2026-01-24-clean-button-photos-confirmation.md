# Clean Button: Photos Confirmation First Implementation Plan

## Overview

Modify the Clean button behavior in the Duplicate Browser to rely on the Photos app's native confirmation dialog instead of a pre-deletion toast. The key change is deferring all state changes (UI updates, database cleanup, statistics recording) until after the user confirms deletion through the Photos system dialog.

## Current State Analysis

**Current Flow:**
1. User clicks Clean → `cleanAllReviewedGroups()` called
2. Groups **immediately removed from UI** (lines 899-910)
3. Toast shown with 4-second undo window
4. After 4 seconds, `commitPendingBatchCleanup()` calls Photos API
5. Photos shows system confirmation dialog
6. If user cancels Photos dialog → Error thrown, but **UI already modified**

**Problem:** The UI state is mutated before the user confirms in Photos. If user cancels the Photos confirmation, the groups have already been removed from the list, creating an inconsistent state.

### Key Discoveries:
- `photoLibrary.deletePhotos()` at `PhotoLibrary.swift:926-936` uses async/await with `PHPhotoLibrary.performChanges` which automatically presents the system confirmation dialog
- When user cancels the Photos dialog, `performChanges` throws an error that can be caught
- The 4-second delay in `cleanAllReviewedGroups()` (line 924) serves the toast undo, not the Photos API
- `commitPendingBatchCleanup()` at `DuplicatesViewModel.swift:1224-1270` contains the actual deletion and cleanup logic

## Desired End State

**New Flow:**
1. User clicks Clean button
2. Immediately call Photos API for deletion (no toast, no delay)
3. Photos shows system confirmation dialog
4. await the result
5. If user **confirms** → Remove groups from UI, clean database, record stats, navigate if needed
6. If user **cancels** → Do nothing - state unchanged, as if button was never clicked

**Verification:**
- Clicking Clean shows Photos confirmation immediately
- Canceling Photos confirmation leaves UI unchanged
- Confirming Photos confirmation removes groups, updates database, navigates to summary if last group

## What We're NOT Doing

- Changing the Results screen "Remove All" flow - it uses `deleteBatchImmediately()` with its own SwiftUI confirmation dialog, then shows an informational toast on PostRunSummaryView (this is a separate toast implementation using `showToastOnSummary` flag, not the `toastManager`)
- Changing the `deleteBatchImmediately` method
- Changing keyboard shortcut behavior
- Modifying PostRunSummaryView's toast (it has its own implementation separate from `DuplicatesViewModel.toastManager`)

## Implementation Approach

Create a new async method `cleanAllReviewedGroupsWithConfirmation()` that:
1. Collects all photos to delete
2. Calls Photos API directly and awaits user confirmation
3. Only on success: updates UI state, database, and returns result
4. On cancellation: returns a "cancelled" result with no side effects

The Clean button will call this new async method and only perform navigation on successful confirmation.

---

## Phase 1: Add New Deletion Method

### Overview
Create a new async method in `DuplicatesViewModel` that calls the Photos API first, then cleans up state only on success.

### Changes Required:

#### 1. DuplicatesViewModel - New Async Method
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Location**: After `cleanAllReviewedGroups()` (around line 937)

**Changes**: Add new `CleanupResult` property and new async method

```swift
// Add a new property to CleanupResult to indicate if operation was cancelled
// Modify the struct around line 158:
struct CleanupResult {
    let photosDeleted: Int
    let sizeFreed: Int64
    let wasLastGroup: Bool
    let wasCancelled: Bool  // NEW: true if user cancelled Photos confirmation

    // Convenience for cancelled result
    static var cancelled: CleanupResult {
        CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: false, wasCancelled: true)
    }
}
```

**New method to add** (after `cleanAllReviewedGroups` around line 937):

```swift
/// Cleans all reviewed groups by first requesting Photos confirmation,
/// then updating UI and database only after user confirms.
/// - Returns: CleanupResult indicating outcome. If user cancels Photos dialog,
///   returns .cancelled with no state changes.
func cleanAllReviewedGroupsWithConfirmation() async -> CleanupResult {
    // Get reviewed groups
    let reviewedGroups = groups.filter { reviewedGroupIds.contains($0.id) }

    // If no reviewed groups, clean current group with confirmation
    guard !reviewedGroups.isEmpty else {
        return await cleanCurrentGroupWithConfirmation()
    }

    let wasLastGroups = reviewedGroups.count == groups.count

    // Collect all photos to delete from reviewed groups
    var allPhotosToDelete: [PhotoInfo] = []
    var totalDeletionSize: Int64 = 0
    var photoToGroupMap: [String: Int64] = [:]

    for group in reviewedGroups {
        let photosToDelete = group.photosToDelete
        allPhotosToDelete.append(contentsOf: photosToDelete)
        for photo in photosToDelete {
            totalDeletionSize += photo.photo.fileSize ?? 0
            photoToGroupMap[photo.id] = group.id
        }
    }

    // If nothing to delete, just remove groups and return
    if allPhotosToDelete.isEmpty {
        let reviewedGroupIdSet = Set(reviewedGroups.map { $0.id })
        for groupId in reviewedGroupIdSet {
            self.reviewedGroupIds.remove(groupId)
        }
        groups.removeAll { reviewedGroupIdSet.contains($0.id) }

        if groups.isEmpty {
            selectedGroupId = nil
        } else if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
            selectedGroupId = groups.first?.id
        }

        return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: wasLastGroups, wasCancelled: false)
    }

    isDeletingInProgress = true

    do {
        // Collect assets and log entries
        var assetsToDelete: [PHAsset] = []
        var deletionEntries: [DeletionLogEntry] = []

        for photo in allPhotosToDelete {
            if let asset = photo.asset, let groupId = photoToGroupMap[photo.id] {
                assetsToDelete.append(asset)
                deletionEntries.append(DeletionLogEntry(
                    photoId: photo.id,
                    groupId: groupId,
                    fileSize: photo.photo.fileSize ?? 0
                ))
            }
        }

        // Call Photos API - this shows the system confirmation dialog
        // If user cancels, this throws an error
        try await photoLibrary.deletePhotos(assetsToDelete)

        // User confirmed - now update state

        // Log deletions
        try database.saveDeletionLogEntries(deletionEntries)

        // Clean up database
        let deletedPhotoIds = deletionEntries.map { $0.photoId }
        try database.deleteGroupMembers(photoIds: deletedPhotoIds)
        try database.cleanupSingleMemberGroups()

        // Remove groups from UI (only after successful deletion)
        let reviewedGroupIdSet = Set(reviewedGroups.map { $0.id })
        for groupId in reviewedGroupIdSet {
            self.reviewedGroupIds.remove(groupId)
        }
        groups.removeAll { reviewedGroupIdSet.contains($0.id) }

        // Select next available group
        if groups.isEmpty {
            selectedGroupId = nil
        } else if let currentId = selectedGroupId, !groups.contains(where: { $0.id == currentId }) {
            selectedGroupId = groups.first?.id
        }

        isDeletingInProgress = false

        return CleanupResult(
            photosDeleted: allPhotosToDelete.count,
            sizeFreed: totalDeletionSize,
            wasLastGroup: wasLastGroups,
            wasCancelled: false
        )

    } catch {
        // User cancelled or error occurred - no state changes
        isDeletingInProgress = false
        // Don't call handleError for cancellation - it's expected user behavior
        return .cancelled
    }
}

/// Cleans current group by first requesting Photos confirmation,
/// then updating UI and database only after user confirms.
func cleanCurrentGroupWithConfirmation() async -> CleanupResult {
    guard let groupId = selectedGroupId,
          let groupIndex = groups.firstIndex(where: { $0.id == groupId }) else {
        return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: true, wasCancelled: false)
    }

    let group = groups[groupIndex]
    let wasLastGroup = groups.count == 1
    let photosToDelete = group.photosToDelete
    let deletionSize = group.totalDeletionSize

    // If nothing to delete, just remove the group
    if photosToDelete.isEmpty {
        removeGroupAndAdvance(groupIndex: groupIndex, groupId: groupId)
        return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: wasLastGroup, wasCancelled: false)
    }

    isDeletingInProgress = true

    do {
        // Collect assets and log entries
        var assetsToDelete: [PHAsset] = []
        var deletionEntries: [DeletionLogEntry] = []

        for photo in photosToDelete {
            if let asset = photo.asset {
                assetsToDelete.append(asset)
                deletionEntries.append(DeletionLogEntry(
                    photoId: photo.id,
                    groupId: groupId,
                    fileSize: photo.photo.fileSize ?? 0
                ))
            }
        }

        // Call Photos API - shows system confirmation dialog
        try await photoLibrary.deletePhotos(assetsToDelete)

        // User confirmed - now update state

        // Log deletions
        try database.saveDeletionLogEntries(deletionEntries)

        // Clean up database
        let deletedPhotoIds = deletionEntries.map { $0.photoId }
        try database.deleteGroupMembers(photoIds: deletedPhotoIds)
        try database.cleanupSingleMemberGroups()

        // Remove group from UI (only after successful deletion)
        removeGroupAndAdvance(groupIndex: groupIndex, groupId: groupId)

        isDeletingInProgress = false

        return CleanupResult(
            photosDeleted: photosToDelete.count,
            sizeFreed: deletionSize,
            wasLastGroup: wasLastGroup,
            wasCancelled: false
        )

    } catch {
        // User cancelled or error - no state changes
        isDeletingInProgress = false
        return .cancelled
    }
}
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] No compiler errors or warnings related to new code

#### Manual Verification:
- [ ] N/A for this phase - methods not yet called from UI

**Implementation Note**: After completing this phase and all automated verification passes, proceed to Phase 2 to wire up the UI.

---

## Phase 2: Update CleanupResult Structure

### Overview
Modify the existing `CleanupResult` struct to include the `wasCancelled` property and update all existing usages.

### Changes Required:

#### 1. Update CleanupResult Struct
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Location**: Around line 158

```swift
// FROM:
struct CleanupResult {
    let photosDeleted: Int
    let sizeFreed: Int64
    let wasLastGroup: Bool
}

// TO:
struct CleanupResult {
    let photosDeleted: Int
    let sizeFreed: Int64
    let wasLastGroup: Bool
    let wasCancelled: Bool

    /// Convenience initializer for non-cancelled results (backwards compatibility)
    init(photosDeleted: Int, sizeFreed: Int64, wasLastGroup: Bool, wasCancelled: Bool = false) {
        self.photosDeleted = photosDeleted
        self.sizeFreed = sizeFreed
        self.wasLastGroup = wasLastGroup
        self.wasCancelled = wasCancelled
    }

    /// Result indicating user cancelled the operation
    static var cancelled: CleanupResult {
        CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: false, wasCancelled: true)
    }
}
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] Existing code using `CleanupResult` still compiles (default parameter)

#### Manual Verification:
- [ ] N/A for this phase

---

## Phase 3: Update Clean Button in DuplicateBrowserView

### Overview
Modify the Clean button to call the new async method and only navigate on successful confirmation.

### Changes Required:

#### 1. Update Clean Button Action
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`
**Location**: Lines 783-788 (the Clean button action)

```swift
// FROM:
Button {
    let result = viewModel.cleanAllReviewedGroups()
    // If all groups are cleaned, navigate to post-run summary
    if result.wasLastGroup {
        appState?.journey.transition(to: .postRunSummary)
    }
} label: {

// TO:
Button {
    Task {
        let result = await viewModel.cleanAllReviewedGroupsWithConfirmation()
        // Only navigate if user confirmed and all groups were cleaned
        if !result.wasCancelled && result.wasLastGroup {
            appState?.journey.transition(to: .postRunSummary)
        }
    }
} label: {
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] App launches without crashes

#### Manual Verification:
- [ ] Click Clean button → Photos confirmation dialog appears immediately (no toast)
- [ ] Cancel Photos dialog → UI remains unchanged, groups still visible
- [ ] Confirm Photos dialog → Groups removed, database updated
- [ ] When last group, confirm → Navigates to Post-Run Summary
- [ ] When last group, cancel → Stays on review screen, group still visible

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 4: Clean Up Unused Toast Code

### Overview
The toast-based undo flow in `cleanAllReviewedGroups()` and `cleanCurrentGroup()` is no longer used by the Clean button. Remove these methods, all related pending cleanup infrastructure, and the toast UI from DuplicateBrowserView.

**Note:** The Results screen toast on PostRunSummaryView is a separate implementation (uses local `showToast` state and `showToastOnSummary` flag) and is NOT affected by these changes.

### Changes Required:

#### 1. Remove toast modifier from DuplicateBrowserView
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`
**Location**: Lines 289-296

Remove the `.toast()` modifier:
```swift
// REMOVE these lines:
.toast(
    isPresented: Binding(
        get: { viewModel.toastManager.isShowing },
        set: { viewModel.toastManager.isShowing = $0 }
    ),
    message: viewModel.toastManager.message,
    undoAction: viewModel.toastManager.undoAction
)
```

#### 2. Remove toastManager from DuplicatesViewModel
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Location**: Line 155

Remove:
```swift
let toastManager = ToastManager()
```

#### 3. Remove old cleanup methods from DuplicatesViewModel
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

Remove the following methods:
- `cleanAllReviewedGroups()` (lines 848-937)
- `cleanCurrentGroup()` (lines 787-843)
- `undoPendingCleanup()` (lines 1131-1147)
- `undoPendingBatchCleanup()` (lines 1193-1220)
- `commitPendingCleanup()` (lines 1151-1189)
- `commitPendingBatchCleanup()` (lines 1224-1270)

#### 4. Remove pending cleanup data structures
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

Remove the following structs and properties:
- `PendingCleanupInfo` struct (lines 129-136)
- `PendingBatchCleanupInfo` struct (lines 137-143)
- `pendingCleanup` property (line 145)
- `pendingBatchCleanup` property (line 148)
- `pendingDeletionTask` property (line 150)

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] No compiler warnings about unused code
- [ ] No references to removed methods, properties, or `toastManager`

#### Manual Verification:
- [ ] Clean button still works correctly with Photos confirmation
- [ ] Results screen "Remove All" still works (uses `deleteBatchImmediately`, not affected)
- [ ] Results screen batch deletion still shows toast on PostRunSummaryView
- [ ] No UI regressions

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful.

---

## Testing Strategy

### Unit Tests:
- Test `CleanupResult.cancelled` returns correct values
- Test that `cleanAllReviewedGroupsWithConfirmation()` returns `.cancelled` when Photos throws

### Integration Tests:
- N/A - requires Photos framework interaction

### Manual Testing Steps:

**Clean Button (DuplicateBrowserView):**
1. Open app, run scan to find duplicates
2. Navigate to Review screen with multiple groups
3. Review at least 2 groups (mark them as reviewed)
4. Click Clean button
5. Verify Photos confirmation dialog appears **immediately** (no toast visible)
6. Click "Don't Allow" or Cancel in Photos dialog
7. Verify: Groups still in list, no changes to UI
8. Click Clean again, this time confirm in Photos
9. Verify: Groups removed from list, navigate to summary if last group
10. Check database: Deleted photos logged, group_members cleaned up

**Clean Current Group Fallback:**
11. Navigate to Review screen with groups
12. Do NOT review any groups (no checkmarks)
13. Click Clean button - should clean the currently visible group
14. Verify Photos confirmation appears for just that one group
15. Confirm → Current group removed, advances to next group

**Results Screen "Remove All" (verify unchanged):**
16. Run a new scan
17. On Results Summary screen, click "Remove Easy" or "Remove Similar"
18. Confirm in the SwiftUI confirmation dialog
19. Confirm in the Photos confirmation dialog
20. Verify: Navigates to PostRunSummary with toast showing "X photos moved to Recently Deleted"
21. Toast auto-dismisses after ~5 seconds

## Performance Considerations

The new flow removes the 4-second delay, making the operation feel more responsive. The Photos confirmation dialog appears immediately after clicking Clean instead of after a toast countdown.

## References

- UI Design: `ui-design.md` - Duplicate Browser documentation
- Current implementation: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift:848-937`
- Photos API: `Sources/PhotoDedupCore/PhotoLibrary.swift:926-936`
- Clean button UI: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift:781-814`
