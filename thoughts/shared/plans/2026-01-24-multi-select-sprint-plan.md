# Multi-Select Review Feature - Sprint Plan

**Date**: 2026-01-24
**Source Design**: `docs/plans/2026-01-24-multi-select-review-design.md`
**Status**: Final
**Review Revision**: Incorporates feedback from plan review

---

## Executive Summary

This sprint plan breaks down the Multi-Select Review feature into 6 sprints, each delivering demoable functionality that builds on previous work. The feature transforms the review workflow from single-keeper selection to multi-select deselection with batch operations and permanent group protection.

**Total Tickets**: 41

---

## Sprint 1: Data Model & Selection State Foundation

**Goal**: Establish the data model changes and selection state infrastructure needed for multi-select.

**Demoable Outcome**: Selection state persists per-group; groups track review status (reviewed/skipped/protected).

**Status**: COMPLETED

### Tickets

#### 1.1 Add Protection Status to DuplicateGroup Model - [x] DONE
**File**: `Sources/PhotoDedupCore/Models.swift`

**Changes**:
- [x] Add `ProtectionStatus` enum: `.none`, `.protected`
- [x] Add `protectionStatus: ProtectionStatus` field to `DuplicateGroup`
- [x] Update Codable conformance to include new field
- [x] Default to `.none` for backward compatibility

**Validation**:
- Unit test: Create group with protection status, verify encoding/decoding
- Unit test: Verify default value is `.none`

---

#### 1.2 Add Protected Photos and Selection State Tables to Database - [x] DONE
**Files**:
- `Sources/PhotoDedupCore/Database.swift`

**Changes**:
- [x] Create `protected_photos` table: `photo_id TEXT PRIMARY KEY, protected_at DATETIME`
- [x] Add `protection_status TEXT` column to `duplicate_groups` table (default 'none')
- [x] Add `selected_photo_ids TEXT` column to `duplicate_groups` table (JSON array, nullable)
- [x] Add migration for new table and columns (v7_addProtectionAndSelection)
- [x] Add `saveProtectedPhotos(_ photoIds: [String])` method
- [x] Add `removeProtectedPhotos(_ photoIds: [String])` method
- [x] Add `fetchProtectedPhotoIds() -> Set<String>` method
- [x] Add `isPhotoProtected(_ photoId: String) -> Bool` method
- [x] Add `updateGroupProtectionStatus(groupId:status:)` method
- [x] Add `updateGroupSelectedPhotos(groupId:photoIds:)` method

**Validation**:
- Unit test: Save protected photos, fetch them back
- Unit test: Remove protected photos, verify removed
- Unit test: Check isPhotoProtected returns correct values
- Unit test: Save group with protection status, reload, verify status
- Unit test: Update protection status, verify change persisted
- **Integration test: Existing database without protected_photos table migrates successfully**

---

#### 1.3 Add Selection State and Review Status to GroupInfo - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `ReviewStatus` enum: `.unreviewed`, `.skipped`, `.reviewed`
  - Note: `.protected` is NOT a review status; it's derived from `protectionStatus`
- [x] Add `reviewStatus: ReviewStatus` to `GroupInfo`
- [x] Add `selectedPhotoIds: Set<String>` to `GroupInfo`
- [x] Initialize `selectedPhotoIds` with all photo IDs (all-selected default)
- [x] Add computed property `isReviewed: Bool` → `reviewStatus == .reviewed`
- [x] Add computed property `isProtected: Bool` → derives from group's `protectionStatus`
- [x] Add computed property `deselectedPhotos: [PhotoInfo]` (inverse of selected)
- [x] Update existing `isReviewed = true/false` assignments to use `reviewStatus = .reviewed`
- [x] Updated skipGroup() to set `reviewStatus = .skipped`

**Design Note**: `ProtectionStatus` (from ticket 1.1) is the source of truth for protection. The `ReviewStatus` enum handles review workflow states only. A protected group can be identified via `group.isProtected` computed property.

**Validation**:
- Unit test: New group has all photos selected by default
- Unit test: deselectedPhotos returns correct inverse set
- Unit test: Group starts as `.unreviewed`
- Unit test: `isReviewed` returns true only for `.reviewed` status
- Unit test: `isProtected` returns true when `protectionStatus == .protected`
- **Unit test: All existing code paths that read `isReviewed` compile and behave correctly**
- Build and run app, verify no regressions

**Migration Strategy**: Existing reviewed groups are converted with keeper selected, non-keepers deselected (preserving intent).

---

#### 1.4 Add Protection State to JourneyStateManager - [x] DONE
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`

**Changes**:
- [x] Add `protectedGroupCount: Int` property
- [x] Add persistence to UserDefaults
- [x] Load protected count from database on app launch
- [x] Add increment/decrement/set/refresh methods for count updates

**Validation**:
- Unit test: Protected count persists across app restarts
- Unit test: Count updates when groups are protected

---

#### 1.5 Extend DuplicateCategory Enum for Protected - [x] DONE
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift` (DuplicateCategory is defined here)
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Add `.protected` case to `DuplicateCategory` enum
- [x] Add `displayName` for `.protected` case ("Protected")
- [x] Update `filteredGroups` logic to filter by protection status when `.protected` selected
- [x] Update `.task` switch for initial group selection

**Validation**:
- Unit test: `.protected` filter returns only protected groups
- Build succeeds with updated enum

---

## Sprint 2: Multi-Select Toggle & Visual Feedback

**Goal**: Implement the toggle selection model with visual feedback for selected/deselected states.

**Demoable Outcome**: Click or press 1-4 to toggle photo selection; deselected photos show dimmed with red X.

**Depends On**: Sprint 1

**Status**: COMPLETED

### Tickets

#### 2.0 Verify/Update Recommendation Badge Component - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`

**Changes**:
- Review existing `recommendationBadge` (line 264) against design spec
- Ensure badge remains visible even when photo is deselected
- Verify badge works correctly when combined with DeselectedOverlay (ticket 2.2)

**Validation**:
- SwiftUI Preview: Badge visible on selected photo
- SwiftUI Preview: Badge visible on deselected photo (through dimming)

---

#### 2.1 Add Toggle Selection to DuplicatesViewModel - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- Add `togglePhotoSelection(_ photoId: String)` method
- Validate at least one photo remains selected (prevent all-deselected)
- Update `selectedPhotoIds` in the current group's `GroupInfo`
- Persist selection change to database via `updateGroupSelectedPhotos()`

**Validation**:
- Unit test: Toggle deselects a selected photo
- Unit test: Toggle selects a deselected photo
- Unit test: Cannot deselect last selected photo
- Unit test: Selection state persists to database

---

#### 2.2 Create DeselectedOverlay Component - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/DeselectedOverlay.swift` (new)

**Changes**:
- Create `DeselectedOverlay` view component
- Implement 50% opacity dimming over image
- Add red X icon in top-right corner (SF Symbol `xmark.circle.fill`)
- Make it a composable overlay view

**Validation**:
- SwiftUI Preview: Verify visual appearance matches spec
- Preview with various image sizes

---

#### 2.3 Update ComparePhotoItem for Selection State - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`

**Changes**:
- Add `isSelected: Bool` property to `ComparePhotoItem`
- Rename `isKeeper` to `isRecommended` for clarity (the algorithm's recommendation)
- Update existing usages to pass both `isRecommended` and `isSelected`

**Validation**:
- Build succeeds with updated struct
- Existing previews still render correctly

---

#### 2.4 Add Selection Visual States to CompareCanvas - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`

**Changes**:
- Apply `DeselectedOverlay` when `!photo.isSelected`
- Keep "Recommended" badge visible regardless of selection state
- Update border color logic: green for recommended, no special border for selected
- Add single-click handler **without delay** (delay added in Sprint 6 polish)
- Wire click to `onToggleSelection` callback

**Note**: Delay for differentiating single/double click is implemented in Sprint 6 (ticket 6.2). This ticket establishes basic wiring.

**Validation**:
- SwiftUI Preview: Selected photo at full brightness
- SwiftUI Preview: Deselected photo dimmed with red X
- SwiftUI Preview: Recommended badge visible on both selected and deselected

---

#### 2.5 Update ScrollableCompareCanvas for Selection State - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/ScrollableCompareCanvas.swift`

**Changes**:
- Mirror changes from CompareCanvas (2.4)
- Apply `DeselectedOverlay` to deselected photos
- Add single-click handler (without delay)

**Validation**:
- SwiftUI Preview with 5+ photos showing mixed selection states

---

#### 2.6 Wire Toggle Selection to DuplicateBrowserView - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- Pass `isSelected` state to `ComparePhotoItem` based on group's `selectedPhotoIds`
- Connect single-click handler to `viewModel.togglePhotoSelection()`
- Update keyboard shortcuts (1-4) to call toggle **immediately** (no delay for keyboard)

**Note**: Keyboard shortcuts have no delay per design doc. Only mouse clicks will have delay (Sprint 6).

**Validation**:
- Run app: Click photo toggles selection state
- Run app: Press 1-4 toggles corresponding photo immediately
- Run app: Cannot deselect all photos (last one stays selected)

---

#### 2.7 Update Inspector Panel for Multi-Select - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift` (inspectorSections computed property)

**Changes**:
- Update "Why this recommendation?" to show algorithm's pick
- Add section showing current selection state
- Show which photos will be deleted vs kept

**Note**: Moving this earlier (from Sprint 6) so the inspector is consistent during Sprint 2-5 testing.

**Validation**:
- Run app: Inspector shows recommendation correctly
- Run app: Inspector updates when selection changes

---

## Sprint 3: Navigation Auto-Save & Group Status Indicators

**Goal**: Implement auto-save on navigation and visual indicators for group review status.

**Demoable Outcome**: Navigate away to auto-save; sidebar shows checkmarks/dots for reviewed/skipped groups.

**Depends On**: Sprint 2

**Status**: COMPLETED

### Tickets

#### 3.1a Create saveCurrentGroupState() Core Logic - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `saveCurrentGroupState()` private method
- [x] Logic:
  - If group is protected → no change
  - If any photos deselected → mark `.reviewed`
  - If no changes from default (all selected) → mark `.skipped`
- [x] Add navigation lock flag to prevent concurrent saves

**Validation**:
- Unit test: Group with deselections → `.reviewed`
- Unit test: Group without changes → `.skipped`
- Unit test: Protected group unchanged
- Unit test: Cannot call save while previous save in progress

---

#### 3.1b Wire Auto-Save to All Navigation Methods - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Modify `selectGroup()` to call `saveCurrentGroupState()` before switching
- [x] Update `moveToNextGroup()` to call save
- [x] Update `moveToPreviousGroup()` to call save
- [x] Handle edge cases: already at first/last group, no group selected

**Validation**:
- Unit test: Navigate with deselections → group marked reviewed
- Unit test: Navigate without changes → group marked skipped
- Unit test: Navigate when at last group → no crash
- Unit test: Navigate when no group selected → no crash
- **Integration test: Rapid navigation doesn't corrupt state**

---

#### 3.2 Create GroupStatusIndicator Component - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/GroupStatusIndicator.swift` (new)

**Changes**:
- [x] Create small indicator component for group list items
- [x] Visual states:
  - `.unreviewed`: No indicator (empty)
  - `.skipped`: Small grey dot (SF Symbol `circle.fill` at 6pt)
  - `.reviewed`: Green checkmark (SF Symbol `checkmark`)
  - Protected: Blue shield (SF Symbol `shield.fill`)

**Validation**:
- SwiftUI Preview: All four states visible and distinct

---

#### 3.3 Update Sidebar Group List with Status Indicators - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Add `GroupStatusIndicator` to each group row in sidebar
- [x] Position indicator to the left of thumbnail or group name
- [x] Ensure indicator doesn't affect row height/alignment

**Validation**:
- Run app: Groups show correct indicators based on status
- Run app: Navigate through groups, indicators update

---

#### 3.4 Remove Explicit Skip Button and Per-Group Clean Button - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Remove "Skip" button from decision bar
- [x] Remove "Clean" button from decision bar (per-group clean → batch clean)
- [x] Remove `S` keyboard shortcut for skip
- [x] Update bottom bar layout to: `| Keep All | ← Previous | Next → |`

**Note**: Users who rely on per-group Clean button need migration consideration. The Clean Batch in sidebar replaces this functionality.

**Validation**:
- Run app: Skip button no longer visible
- Run app: Clean button no longer visible
- Run app: S key does nothing

---

#### 3.5 Update Navigation to Act as Confirmation - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Remove any explicit "Confirm" or "Done" button
- [x] Remove `Return` shortcut for "keep photo 1"
- [x] `Enter` key now triggers "Next group" (navigation = confirmation)

**Validation**:
- Run app: No explicit confirm button visible
- Run app: Enter key moves to next group
- Run app: Navigating away saves the group state

---

## Sprint 4: Protected Groups Feature

**Goal**: Implement "Keep All" protection that permanently excludes groups from deletion.

**Demoable Outcome**: Click "Keep All" to protect group; protected groups appear in new category; can unprotect.

**Depends On**: Sprint 1 AND Sprint 2

**Status**: COMPLETED

### Tickets

#### 4.1 Add Keep All Action to ViewModel - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `protectGroup(_ groupId: Int64)` method
- [x] Set group's `protectionStatus` to `.protected`
- [x] Save all photo IDs to protected_photos table
- [x] Update database group protection status
- [x] Move to next group after protection

**Validation**:
- Unit test: protectGroup sets protectionStatus to .protected
- Unit test: protectGroup saves photo IDs to exclusion list
- Unit test: protectGroup advances to next group

---

#### 4.2 Add Unprotect Action to ViewModel - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `unprotectGroup(_ groupId: Int64)` method
- [x] Set group's `protectionStatus` to `.none`
- [x] Set group's `reviewStatus` to `.unreviewed`
- [x] Remove photo IDs from protected_photos table
- [x] Update database group protection status
- [x] Group returns to its original category (Easy/Similar via `mode` field)

**Note**: The `mode` field (`.exact` = Easy, `.full` = Similar) already tracks original category.

**Validation**:
- Unit test: unprotectGroup sets protectionStatus to .none
- Unit test: unprotectGroup removes photos from exclusion list
- Unit test: unprotectGroup resets reviewStatus to .unreviewed

---

#### 4.3 Add Protected Category to Sidebar - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Add "Protected" category button alongside "Easy" and "Similar"
- [x] Protected category shows count of protected groups
- [x] Clicking Protected filters to only protected groups
- [x] Protected groups should show their original mode badge (Easy/Similar) for context

**Note**: Ticket 1.5 added `.protected` case to `DuplicateCategory` enum.

**Validation**:
- Run app: Protected category visible in sidebar
- Run app: Clicking Protected shows only protected groups
- Run app: Count updates when groups are protected/unprotected

---

#### 4.4 Add Keep All Button to Bottom Bar - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Add "Keep All" button to left side of bottom bar (already existed, wired it)
- [x] Wire to `viewModel.protectGroup()`
- [x] Add `A` keyboard shortcut for Keep All
- [x] Disable button when viewing protected group (replaced with Unprotect)

**Validation**:
- Run app: Keep All button visible
- Run app: Clicking protects group and advances
- Run app: A key triggers Keep All

---

#### 4.5a Protected Group Visual State (Read-Only Display) - [x] DONE
**Files**:
- `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`
- `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`
- `Sources/PhotoDedupApp/DesignSystem/Components/ScrollableCompareCanvas.swift`

**Changes**:
- [x] When viewing protected group:
  - [x] All photos at full brightness (no DeselectedOverlay)
  - [x] "Recommended" badge still visible for context
  - [x] Single-click/number keys do nothing (ignored)
- [x] Pass `isProtectedGroup: Bool` to CompareCanvas/ScrollableCompareCanvas
- [x] Shortcut badges hidden for protected groups

**Validation**:
- Run app: Protected groups show all photos fully bright
- Run app: Clicking photos in protected group does nothing
- Run app: Number keys in protected group do nothing

---

#### 4.5b Protected Group Bottom Bar & Interactions - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] When viewing protected group:
  - [x] Replace "Keep All" with "Unprotect" button
  - [x] Bottom bar shows: `| Unprotect | ← Previous | Next → |`
- [x] Add `U` keyboard shortcut for Unprotect (only active on protected groups)

**Validation**:
- Run app: Unprotect button visible on protected groups
- Run app: U key triggers Unprotect
- Run app: Keep All button hidden on protected groups

---

#### 4.6 Filter Protected Photos from Future Scans - [x] DONE
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`

**Changes**:
- [x] At start of scan, fetch protected photo IDs
- [x] Filter out protected photos before grouping phase
- [x] Ensure protected photos never appear in new duplicate groups
- [x] Added `filterProtectedPhotos()` helper method

**Validation**:
- Integration test: Protect group, rescan, photos not in any group
- Unit test: Filter logic correctly excludes protected IDs
- **Unit test: Non-protected photos are NOT filtered from scan results**

---

## Sprint 5: Clean Batch Workflow

**Goal**: Implement the batch deletion workflow with sidebar widget and confirmation.

**Demoable Outcome**: Sidebar shows pending deletions; Clean Batch button deletes all reviewed groups at once.

**Depends On**: Sprint 3 AND Sprint 4

**Status**: COMPLETED

### Tickets

#### 5.1 Create CleanBatchWidget Component - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/CleanBatchWidget.swift` (new)

**Changes**:
- [x] Create sidebar widget showing:
  - [x] "Clean Batch" title
  - [x] Photo count (e.g., "34 photos")
  - [x] Storage savings (e.g., "1.2 GB")
  - [x] Clean Batch button (primary style)
- [x] Button disabled when count is 0
- [x] Accept count and size as parameters

**Validation**:
- SwiftUI Preview: Widget with various counts
- SwiftUI Preview: Disabled state when count = 0

---

#### 5.2 Add Batch Deletion Stats to ViewModel - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add computed `pendingDeletionCount: Int` (deselected photos in reviewed groups)
- [x] Add computed `pendingDeletionSize: Int64` (total size of pending deletions)
- [x] Add computed `formattedPendingDeletionSize: String`
- [x] These only count photos from groups with `.reviewed` status
- [x] Add `hasPhotosWritePermission: Bool` computed property

**Validation**:
- Unit test: Correct count with mix of reviewed/unreviewed groups
- Unit test: Size calculation sums deselected photos only

---

#### 5.3 Add CleanBatchWidget to Sidebar - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Add `CleanBatchWidget` at top of sidebar (above categories)
- [x] Wire count/size to viewModel computed properties
- [x] Wire button to `viewModel.cleanBatch()` via `performCleanBatch()` helper

**Validation**:
- Run app: Widget visible at top of sidebar
- Run app: Count updates as groups are reviewed

---

#### 5.4a Collect Pending Deletions for Clean Batch - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `collectPendingDeletions() -> [(groupId: Int64, photos: [PhotoInfo])]` method
- [x] Only include groups with `.reviewed` status
- [x] Only include deselected photos from each group

**Validation**:
- Unit test: Collects correct photos from reviewed groups only
- Unit test: Empty result for no reviewed groups

---

#### 5.4b Execute Clean Batch with Photos API - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `executeCleanBatch(_ deletions: [(groupId:photos:)]) async throws -> CleanupResult`
- [x] Fetch PHAssets for all photos
- [x] Call Photos.app deletion API
- [x] Log deletions to database
- [x] Handle `PhotoLibraryError.deletionCancelled`

**Validation**:
- Unit test: Photos API called with correct assets
- Unit test: Deletions logged to database
- **Unit test: Photos API error is caught and surfaced to UI**

---

#### 5.4c Post-Deletion Cleanup and UI State Update - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `cleanupAfterBatch(_ deletedGroupIds: Set<Int64>)` method
- [x] Remove cleaned groups from UI
- [x] Reset reviewedGroupIds for cleaned groups
- [x] Update selection if needed

**Validation**:
- Unit test: Groups removed from UI after clean
- Unit test: Selection updates to next available group
- **Integration test: Database transaction rolls back on failure**

---

#### 5.4d Combine Clean Batch Components - [x] DONE
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`

**Changes**:
- [x] Add `cleanBatch() async -> CleanupResult` public method
- [x] Orchestrate: collect → execute → cleanup
- [x] Handle partial failure gracefully
- [x] Return result with count and size

**Validation**:
- Integration test: End-to-end batch clean succeeds
- **Unit test: Partial deletion failure leaves UI in consistent state**

---

#### 5.5 Add Clean Batch Keyboard Shortcut - [x] DONE
**File**: `Sources/PhotoDedupApp/Commands/KeyboardCommands.swift`

**Changes**:
- [x] Add `Cmd+Shift+C` shortcut for Clean Batch
- [x] Only enabled when there are pending deletions
- [x] Trigger `viewModel.cleanBatch()` via FocusedValue

**Validation**:
- Run app: Cmd+Shift+C triggers Clean Batch
- Run app: Shortcut disabled when no pending deletions

---

#### 5.6 Show Toast After Batch Clean - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] After successful `cleanBatch()`, show toast notification
- [x] Toast shows: "Deleted X photos · Y freed"
- [x] Toast auto-dismisses after 5 seconds

**Note**: App-level Undo is complex. Instead, direct users to Photos.app's Recently Deleted which provides 30-day recovery window.

**Validation**:
- Run app: Toast appears after clean
- Run app: Toast shows correct count and size

---

#### 5.7 Update Results Screen "Remove All" to Respect Protection - [x] DONE
**File**: `Sources/PhotoDedupApp/Views/Screens/ResultsSummaryView.swift`

**Changes**:
- [x] "Remove All" should exclude protected groups
- [x] Update confirmation dialog to show "X protected groups will be kept"
- [x] Only delete from unprotected groups

**Depends On**: Ticket 4.3 for protected group counting

**Validation**:
- Run app: Protect some groups, Remove All skips them
- Run app: Confirmation shows protected group count

---

#### 5.8 Add Photos.app Permission Handling - [x] DONE
**Files**:
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
- `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

**Changes**:
- [x] Before enabling Clean Batch button, check Photos.app write permission
- [x] If permission not granted, show explanation and request dialog
- [x] Disable Clean Batch with tooltip explaining permission needed
- [x] Add `requestPhotosPermission()` method
- [x] Add `openPhotosPrivacySettings()` method
- [x] Add permission request alert dialog

**Validation**:
- Run app: Clean Batch disabled when permission not granted
- Run app: Permission request shown with clear explanation

---

## Sprint 6: Keyboard Shortcuts & Polish

**Goal**: Finalize keyboard shortcuts and polish the overall experience.

**Demoable Outcome**: Complete keyboard navigation; smooth transitions; consistent visual styling.

**Depends On**: Sprint 5

**Status**: COMPLETED

### Tickets

#### 6.1 Update Keyboard Shortcuts Documentation - [x] DONE
**File**: `Sources/PhotoDedupApp/Commands/KeyboardCommands.swift`

**Changes**:
- Update/add shortcuts:
  - `1-4`: Toggle selection (was: select keeper) - **no delay**
  - `A`: Keep All / Protect group
  - `U`: Unprotect group (only in protected view)
  - `Enter`: Next group (was: keep photo 1)
  - `→` or `↓`: Next group
  - `←` or `↑`: Previous group
  - `Cmd+Shift+C`: Clean Batch
- Preserve:
  - `Space`: Quick Look preview
  - `=`: Zoom in
  - `-`: Zoom out
  - `0`: Reset zoom/pan
  - `Cmd+I`: Toggle inspector
- Remove:
  - `S`: Skip group (navigation = skip)
  - `Return`: Keep photo 1 (replaced by toggle model)

**Validation**:
- Run app: All new shortcuts work
- Run app: Old shortcuts removed/don't work
- **Unit test: Preserved shortcuts (Space, =, -, 0, Cmd+I) continue to function**

---

#### 6.2 Add Click Delay for Single vs Double Click - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`

**Changes**:
- Implement 200-250ms delay on **mouse click only** before triggering toggle
- If double-click occurs within delay, cancel toggle and trigger zoom
- Use `Task` with cancellation for delay handling
- Keyboard shortcuts (1-4) bypass delay entirely

**Note**: Only mouse clicks have delay. Keyboard is immediate per design doc.

**Validation**:
- Run app: Single click toggles after brief delay
- Run app: Double click zooms without toggle
- Run app: Keyboard 1-4 toggles immediately (no delay)
- **Manual test: Rapid clicking, click+keyboard, click+scroll all behave predictably**

---

#### 6.3 Polish Selection Toggle Animation - [x] DONE
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/DeselectedOverlay.swift`

**Changes**:
- Add smooth fade animation for dimming (0.15s ease-in-out)
- Add scale animation for red X icon appearance
- Ensure animation doesn't interfere with rapid clicking

**Validation**:
- Run app: Toggle has smooth visual transition
- Visual inspection: Animation feels responsive

---

#### 6.4 Add Accessibility Labels - [x] DONE
**Files**:
- `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`
- `Sources/PhotoDedupApp/DesignSystem/Components/CleanBatchWidget.swift`
- `Sources/PhotoDedupApp/DesignSystem/Components/GroupStatusIndicator.swift`

**Changes**:
- Add `.accessibilityLabel` to all interactive elements
- Add `.accessibilityHint` for non-obvious actions
- Add `.accessibilityValue` for selection state
- Ensure VoiceOver can navigate review workflow

**Validation**:
- Enable VoiceOver: Navigate through review screen
- All buttons have descriptive labels
- Selection state announced correctly

---

#### 6.5 End-to-End Integration Test - [x] DONE
**File**: `Tests/PhotoDedupAppTests/MultiSelectReviewIntegrationTests.swift` (new)

**Changes**:
- Test complete workflow:
  1. Load groups with mix of Easy/Similar
  2. Toggle selections in multiple groups
  3. Protect some groups
  4. Navigate to trigger auto-save
  5. Execute Clean Batch
  6. Verify correct photos deleted
  7. Verify protected groups untouched
  8. Verify UI state after clean
- Test edge cases: empty groups, all protected, no reviewed groups

**Validation**:
- Test passes with mock data
- Test covers edge cases

---

## Sprint Summary

| Sprint | Tickets | Theme | Key Deliverable |
|--------|---------|-------|-----------------|
| 1 | 5 | Data Model Foundation | Selection state per group, protection status |
| 2 | 7 | Toggle & Visual Feedback | Click/key to toggle, dimmed + X overlay |
| 3 | 5 | Navigation Auto-Save | Save on navigate, status indicators |
| 4 | 7 | Protected Groups | Keep All, Protected category, scan exclusion |
| 5 | 9 | Clean Batch Workflow | Sidebar widget, batch delete, permission check |
| 6 | 5 | Polish & Shortcuts | Final shortcuts, animations, accessibility |

**Total Tickets**: 38 (+ 3 sub-tickets split from large tasks)

---

## Dependencies

```
Sprint 1 ─┬─► Sprint 2 ─► Sprint 3 ─┬─► Sprint 5 ─► Sprint 6
          │                         │
          └─────────────► Sprint 4 ─┘
```

- Sprint 2 depends on Sprint 1 (needs selection state model)
- Sprint 3 depends on Sprint 2 (needs toggle working)
- Sprint 4 depends on Sprint 1 AND Sprint 2 (needs protection model + understands visual states)
- Sprint 5 depends on Sprint 3 AND Sprint 4 (needs review status and protection)
- Sprint 6 depends on Sprint 5 (polish requires all features)

---

## Risk Considerations

### 1. Single/Double Click Delay
**Risk**: May feel sluggish
**Mitigation**: Tune timing carefully (200-250ms); keyboard has no delay

### 2. Photos.app API
**Risk**: Batch deletion may have size limits
**Mitigation**: Test with large batches; implement chunking if needed

### 3. Photos.app Permission
**Risk**: First-time users may not have permission
**Mitigation**: Check permission before enabling Clean Batch; show clear permission request dialog (ticket 5.8)

### 4. Migration
**Risk**: Existing users have groups without protection status
**Mitigation**: Default to `.none`; existing reviewed groups converted with keeper selected (ticket 1.3)

### 5. Concurrent Modification Race Conditions
**Risk**: Rapid navigation during auto-save may cause state corruption
**Mitigation**: Add navigation lock during save (ticket 3.1a); use async/await with proper cancellation

### 6. Data Loss on Crash
**Risk**: Crash during batch delete may leave inconsistent state
**Mitigation**: Log intended deletions before Photos API call; add startup reconciliation to detect/repair (future enhancement)

### 7. Performance with Large Protected Sets
**Risk**: Large numbers of protected photos may slow scan filtering
**Mitigation**: Consider lazy loading or bloom filter if performance issues observed (future enhancement)

---

## Testing Strategy

Each ticket includes specific validation criteria. Additionally:

- **Unit Tests**: All ViewModel logic, data model changes
- **UI Tests**: Critical paths (toggle, navigate, clean)
- **Integration Tests**: End-to-end workflow, database migration
- **Manual Testing**: Visual polish, animations, edge cases

---

## Appendix: Key Files

| File | Changes |
|------|---------|
| `Sources/PhotoDedupCore/Models.swift` | ProtectionStatus enum, DuplicateGroup updates |
| `Sources/PhotoDedupCore/DatabaseManager.swift` | protected_photos table, selection persistence |
| `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift` | Selection state, toggle, auto-save, cleanBatch |
| `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift` | Main review UI, sidebar, bottom bar |
| `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift` | Selection visuals, click/keyboard handling |
| `Sources/PhotoDedupApp/DesignSystem/Components/DeselectedOverlay.swift` | New: dimming + X overlay |
| `Sources/PhotoDedupApp/DesignSystem/Components/CleanBatchWidget.swift` | New: sidebar batch widget |
| `Sources/PhotoDedupApp/DesignSystem/Components/GroupStatusIndicator.swift` | New: status indicators |
| `Sources/PhotoDedupApp/Commands/KeyboardCommands.swift` | Updated shortcuts |
| `Sources/PhotoDedupApp/State/JourneyState.swift` | Protection count persistence |
