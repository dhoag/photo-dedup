# Clean Button Refactor Implementation Plan

## Overview

Rename the "Deduplicate" button to "Clean" and change its behavior based on Trust Mode state:
- **Trust Mode OFF**: Immediately clean the current group using recommended selections, show toast with Undo, then move to next group (or Complete screen if last)
- **Trust Mode ON**: Navigate to Trust Dashboard for batch operations

Also simplify Trust Mode offer criteria to only require 10 groups reviewed.

## Current State Analysis

### Button Location
- **File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:1146-1157`
- Current text: `"Deduplicate \(viewModel.reviewedCount) (\(viewModel.formattedDeletionSize))"`
- Current action: `appState?.journey.transition(to: .trustDashboard)` (blocked when Trust Mode not enabled)
- Disabled when: `viewModel.reviewedCount == 0`

### Key Discoveries
- `reviewedGroupIds` tracks only groups where "Keep" was selected (not skipped) - `DuplicatesViewModel.swift:591`
- `confirmGroup()` adds to `reviewedGroupIds`, `skipGroup()` does not - lines 587-614
- `deleteMarked()` exists for batch deletion but operates on all eligible groups - lines 675-743
- Trust Mode transition is blocked by `JourneyState.swift:286` requiring `trustModeEnabled == true`
- Trust Mode offer criteria at `JourneyState.swift:145-163` includes 3 conditions (should be 1)
- `ToastManager` exists at `ToastView.swift:159-195` with undo support
- `DeletionLogEntry` stores photoId/groupId for deletion history - `Models.swift:267`
- Complete screen is `.postRunSummary` stage - `JourneyState.swift:30`

## Desired End State

1. Button labeled "Clean" (static) when Trust Mode is OFF
2. Button labeled "Clean {count} ({size})" when Trust Mode is ON
3. Clicking Clean (Trust Mode OFF):
   - Deletes current group's duplicates using recommendations
   - Shows toast: "Cleaned {n} photos ({size})" with Undo button
   - Clicking Undo restores the deleted photos
   - Advances to next group, or navigates to Complete (postRunSummary) if last group
4. Clicking Clean (Trust Mode ON) navigates to Trust Dashboard
5. Button is never disabled
6. Trust Mode is offered after 10 groups reviewed (no other criteria)

## What We're NOT Doing

- Changing the Trust Dashboard functionality
- Modifying the Keep/Skip flow
- Changing how `reviewedGroupIds` works
- Adding confirmation dialogs before deletion

## Implementation Approach

Four focused phases:
1. Add toast manager and undo infrastructure to DuplicatesViewModel
2. Add single-group deletion method with undo support
3. Update button UI, logic, and navigation
4. Simplify Trust Mode offer criteria

---

## Phase 1: Add Toast Manager and Undo Infrastructure

### Overview
Add ToastManager to DuplicatesViewModel and create structures to support undo operations.

### Changes Required:

#### 1. Add LastCleanupInfo struct and properties to DuplicatesViewModel
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Location**: After existing properties (~line 120)

```swift
/// Information about the last cleanup operation for undo support.
struct LastCleanupInfo {
    let groupId: Int64
    let deletedPhotoIds: [Int64]
    let deletedAssetIds: [String]  // PHAsset localIdentifiers for restore
    let deletionSize: Int64
    let groupInfo: GroupInfo  // Snapshot of the group before deletion
}

/// Last cleanup info for undo support.
private(set) var lastCleanup: LastCleanupInfo?

/// Toast manager for showing cleanup notifications.
let toastManager = ToastManager()
```

#### 2. Add undo method to DuplicatesViewModel
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Location**: After the new properties

```swift
/// Undoes the last cleanup operation by restoring deleted photos.
func undoLastCleanup() async {
    guard let cleanup = lastCleanup else { return }

    isDeletingInProgress = true  // Reuse for "operation in progress"

    do {
        // Fetch assets from Recently Deleted using their identifiers
        let fetchResult = PHAsset.fetchAssets(
            withLocalIdentifiers: cleanup.deletedAssetIds,
            options: nil
        )

        // Request recovery of the assets (moves them out of Recently Deleted)
        var assetsToRecover: [PHAsset] = []
        fetchResult.enumerateObjects { asset, _, _ in
            assetsToRecover.append(asset)
        }

        if !assetsToRecover.isEmpty {
            try await PHPhotoLibrary.shared().performChanges {
                // Undelete the assets - this requires the asset to still be in Recently Deleted
                PHAssetChangeRequest.undeleteAssets(assetsToRecover as NSArray)
            }
        }

        // Remove deletion log entries
        try database.deleteDeletionLogEntries(photoIds: cleanup.deletedPhotoIds)

        // Re-add group members to database
        for photoId in cleanup.deletedPhotoIds {
            try database.saveGroupMember(GroupMember(groupId: cleanup.groupId, photoId: photoId))
        }

        // Restore group to UI
        groups.insert(cleanup.groupInfo, at: 0)
        selectedGroupId = cleanup.groupId

        // Clear undo info
        lastCleanup = nil

        toastManager.show(message: "Restored \(cleanup.deletedPhotoIds.count) photos")

    } catch {
        handleError(error)
        toastManager.show(message: "Failed to undo: \(error.localizedDescription)")
    }

    isDeletingInProgress = false
}
```

#### 3. Add deleteDeletionLogEntries to Database
**File**: `Sources/PhotoDedupCore/Database.swift`
**Location**: After `saveDeletionLogEntries` (~line 585)

```swift
/// Deletes deletion log entries for the given photo IDs.
public func deleteDeletionLogEntries(photoIds: [Int64]) throws {
    try dbQueue.write { db in
        try DeletionLogEntry
            .filter(photoIds.contains(DeletionLogEntry.Columns.photoId))
            .deleteAll(db)
    }
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] No compiler warnings

#### Manual Verification:
- [ ] ToastManager is accessible from view model

---

## Phase 2: Add Single-Group Deletion Method

### Overview
Add a method to delete duplicates from the current group, store undo info, show toast, and advance (or complete).

### Changes Required:

#### 1. DuplicatesViewModel - Add cleanCurrentGroup method
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Location**: After `deleteMarked()` method (~line 743)

```swift
/// Result of a cleanup operation.
struct CleanupResult {
    let photosDeleted: Int
    let sizeFreed: Int64
    let wasLastGroup: Bool
}

/// Cleans the current group by deleting marked photos (using recommendations),
/// shows a toast with undo option, and moves to the next group.
/// Returns cleanup result for navigation decisions.
/// - Returns: CleanupResult if successful, nil if nothing to clean
@discardableResult
func cleanCurrentGroup() async -> CleanupResult? {
    guard let id = selectedGroupId,
          let groupIndex = groups.firstIndex(where: { $0.id == id }) else { return nil }

    let group = groups[groupIndex]
    let isLastGroup = groups.count == 1

    // Get photos marked for deletion in this group
    let photosToDelete = group.photosToDelete
    guard !photosToDelete.isEmpty else {
        // Nothing to delete, just move to next group
        removeGroupAndAdvance(groupIndex: groupIndex, groupId: id)
        return CleanupResult(photosDeleted: 0, sizeFreed: 0, wasLastGroup: isLastGroup)
    }

    isDeletingInProgress = true

    do {
        // Collect assets and log entries
        var assetsToDelete: [PHAsset] = []
        var deletionEntries: [DeletionLogEntry] = []
        var assetIdentifiers: [String] = []
        var totalSize: Int64 = 0

        for photo in photosToDelete {
            if let asset = photo.asset {
                assetsToDelete.append(asset)
                assetIdentifiers.append(asset.localIdentifier)
                deletionEntries.append(DeletionLogEntry(
                    photoId: photo.id,
                    groupId: id
                ))
                totalSize += photo.fileSize ?? 0
            }
        }

        // Store undo info before deletion
        lastCleanup = LastCleanupInfo(
            groupId: id,
            deletedPhotoIds: deletionEntries.map { $0.photoId },
            deletedAssetIds: assetIdentifiers,
            deletionSize: totalSize,
            groupInfo: group
        )

        // Delete from Photos library
        try await photoLibrary.deletePhotos(assetsToDelete)

        // Log deletions
        try database.saveDeletionLogEntries(deletionEntries)

        // Clean up database
        let deletedPhotoIds = deletionEntries.map { $0.photoId }
        try database.deleteGroupMembers(photoIds: deletedPhotoIds)
        try database.cleanupSingleMemberGroups()

        // Remove group from UI and advance
        removeGroupAndAdvance(groupIndex: groupIndex, groupId: id)

        // Show toast with undo option
        let sizeString = ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
        toastManager.show(
            message: "Cleaned \(photosToDelete.count) photos (\(sizeString))",
            undoAction: { [weak self] in
                Task {
                    await self?.undoLastCleanup()
                }
            }
        )

        isDeletingInProgress = false
        return CleanupResult(
            photosDeleted: photosToDelete.count,
            sizeFreed: totalSize,
            wasLastGroup: isLastGroup
        )

    } catch {
        handleError(error)
        isDeletingInProgress = false
        return nil
    }
}

/// Removes a group from the list and advances to the next group.
private func removeGroupAndAdvance(groupIndex: Int, groupId: Int64) {
    // Remove from reviewed set if present
    reviewedGroupIds.remove(groupId)

    // Remove from groups array
    groups.remove(at: groupIndex)

    // Select next group (or previous if we were at the end)
    if groups.isEmpty {
        selectedGroupId = nil
    } else if groupIndex < groups.count {
        selectedGroupId = groups[groupIndex].id
    } else {
        selectedGroupId = groups[groups.count - 1].id
    }
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] No compiler warnings in DuplicatesViewModel.swift

#### Manual Verification:
- [ ] Method can be called and returns correct result

---

## Phase 3: Update Clean Button UI and Logic

### Overview
Change button text and action based on Trust Mode state. Navigate to Complete screen when last group is cleaned.

### Changes Required:

#### 1. Add toast overlay to DuplicateBrowserView
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: In DuplicateBrowserView body, wrap content with toast modifier

Find the existing body and add the toast modifier. Also add navigation handling.

```swift
// Inside DuplicateBrowserView, add state for handling cleanup completion
@State private var cleanupTask: Task<Void, Never>?

// In the body, wrap the NavigationSplitView with the toast modifier:
NavigationSplitView {
    // ... existing sidebar content
} detail: {
    // ... existing detail content
}
.toast(
    isPresented: .init(
        get: { viewModel.toastManager.isShowing },
        set: { viewModel.toastManager.isShowing = $0 }
    ),
    message: viewModel.toastManager.message,
    undoAction: viewModel.toastManager.undoAction
)
```

#### 2. Update Button in PlaceholderViews.swift
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: Lines 1146-1157 (browserBottomBar)

Replace the current Deduplicate button with:

```swift
// Clean button - behavior depends on Trust Mode
Button {
    if appState?.journey.trustModeEnabled == true {
        appState?.journey.transition(to: .trustDashboard)
    } else {
        Task {
            if let result = await viewModel.cleanCurrentGroup() {
                // If this was the last group, navigate to Complete screen
                if result.wasLastGroup {
                    appState?.journey.transition(to: .postRunSummary)
                }
            }
        }
    }
} label: {
    Group {
        if appState?.journey.trustModeEnabled == true {
            Text("Clean \(viewModel.reviewedCount) (\(viewModel.formattedDeletionSize))")
        } else {
            Text("Clean")
        }
    }
    .font(PDTokens.Typography.bodyMedium)
    .padding(.horizontal, PDTokens.Spacing.lg)
    .padding(.vertical, PDTokens.Spacing.sm)
}
.pdPrimary()
// Never disabled - always able to clean current selection
```

#### 3. Ensure transition to postRunSummary is allowed
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Location**: Check line 287

Verify this transition is already allowed:
```swift
case (.reviewing, .postRunSummary):
    return true
```

This should already exist - no change needed.

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] No compiler warnings

#### Manual Verification:
- [ ] Button shows "Clean" when Trust Mode is OFF
- [ ] Button shows "Clean {count} ({size})" when Trust Mode is ON
- [ ] Clicking Clean (Trust Mode OFF):
  - [ ] Deletes current group duplicates
  - [ ] Shows toast "Cleaned X photos (Y MB)"
  - [ ] Toast has working Undo button
  - [ ] Clicking Undo restores photos and group
  - [ ] Advances to next group
- [ ] Clicking Clean on last group navigates to Complete (postRunSummary)
- [ ] Clicking Clean (Trust Mode ON) navigates to Trust Dashboard
- [ ] Button is never disabled

---

## Phase 4: Simplify Trust Mode Offer Criteria

### Overview
Change Trust Mode to be offered only after 10 groups are reviewed, removing acceptance rate and session count criteria.

### Changes Required:

#### 1. Update TrustModeOfferConfig
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Location**: Lines 145-163

Remove unused thresholds:

```swift
enum TrustModeOfferConfig {
    /// Minimum reviewed groups before offering Trust Mode
    static let reviewedGroupsThreshold: Int = 10

    /// Maximum dismissals before suppressing the offer
    static let maxDismissals: Int = 2

    /// Window for counting dismissals (30 days)
    static let dismissalWindow: TimeInterval = 30 * 24 * 60 * 60

    // Removed: acceptedRateThreshold, sessionsWithScanThreshold, sessionsWindow
    // Trust Mode now only requires reviewing 10 groups
}
```

#### 2. Simplify shouldOfferTrustMode()
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Location**: Lines 331-351

```swift
/// Determines if Trust Mode should be offered based on metrics.
/// Offer when user has reviewed >= 10 groups (and not suppressed).
func shouldOfferTrustMode() -> Bool {
    // Don't offer if already enabled
    guard !trustModeEnabled else { return false }

    // Suppress if dismissed too many times
    if metrics.dismissalsIn30Days >= TrustModeOfferConfig.maxDismissals {
        return false
    }

    // Offer after reviewing enough groups
    return metrics.reviewedGroups >= TrustModeOfferConfig.reviewedGroupsThreshold
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project builds without errors: `swift build`
- [x] No compiler warnings

#### Manual Verification:
- [ ] Trust Mode offer appears after reviewing 10 groups
- [ ] Trust Mode offer does NOT appear based on acceptance rate alone
- [ ] Trust Mode offer does NOT appear based on session count alone
- [ ] Dismissal suppression still works (max 2 dismissals)

---

## Testing Strategy

### Manual Testing Steps:

1. **Clean Button with Undo (Trust Mode OFF)**:
   - Open app with duplicate groups
   - Verify button shows "Clean"
   - Click Clean
   - Verify toast appears: "Cleaned X photos (Y MB)" with Undo button
   - Click Undo within 2 seconds
   - Verify photos are restored
   - Verify group reappears in list

2. **Clean Last Group Navigation**:
   - Navigate to review screen with only 1 group remaining
   - Click Clean
   - Verify toast appears
   - Verify app navigates to Complete (postRunSummary) screen

3. **Clean Button (Trust Mode ON)**:
   - Enable Trust Mode (via offer or debug)
   - Verify button shows "Clean {count} ({size})"
   - Review some groups (Keep)
   - Verify count and size update
   - Click Clean
   - Verify Trust Dashboard opens

4. **Trust Mode Offer**:
   - Start fresh (reset state)
   - Review 9 groups - verify no offer
   - Review 10th group - verify offer appears
   - Dismiss offer - verify can still use Clean button
   - Review more groups - verify offer reappears
   - Dismiss twice - verify offer is suppressed

5. **Undo Edge Cases**:
   - Clean a group, wait for toast to auto-dismiss (4 sec), try to undo - should not be possible
   - Clean a group, undo, then clean another group - should work correctly
   - Clean a group, navigate away, come back - undo should still work if toast still visible

---

## References

- Debug session findings on Trust Mode flow
- Current button implementation: `PlaceholderViews.swift:1146-1157`
- Trust Mode criteria: `JourneyState.swift:145-163`
- Deletion logic: `DuplicatesViewModel.swift:675-743`
- Toast system: `ToastView.swift:159-195`
- Complete screen: `.postRunSummary` stage
