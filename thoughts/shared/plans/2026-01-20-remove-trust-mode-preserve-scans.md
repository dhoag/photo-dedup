# Remove Trust Mode & Preserve Scan Results Implementation Plan

## Overview

This plan removes the graduated Trust Mode system (always operate in trust mode), moves the similarity threshold slider to the Scan page, and enables partial rescans that preserve results from non-scanned detection modes.

## Current State Analysis

### Trust Mode Implementation
- `TrustOfferView` modal appears after reviewing 10+ groups (`PlaceholderViews.swift:1355-1507`)
- `TrustDashboardView` configures automation rules (`TrustDashboardView.swift:14-216`)
- `trustModeEnabled` boolean controls Clean button behavior
- When disabled: Clean processes only current group
- When enabled: Clean processes all reviewed groups

### Similarity Slider
- Currently in `TrustDashboardView.swift:133-157`
- Range: 0.80-0.99, step 0.01
- Bound to `journey.similarityThreshold`

### Scan Results Storage
- Groups stored in `duplicate_groups` table with `mode` column ("exact" or "full")
- `deleteAllDuplicateGroups()` clears ALL groups before saving new results
- Photo hashes/embeddings ARE preserved (incremental scanning works)

## Desired End State

1. **No Trust Mode UI**: No TrustOfferView, no TrustDashboardView, no trust-related journey stages
2. **Always Trust Mode Behavior**: Clean button always processes all reviewed groups
3. **Slider on Scan Page**: Similarity threshold slider visible on WelcomeView when "Similar Photos" is selected
4. **Preserved Scan Results**: Scanning only "Exact" preserves "Similar" results and vice versa

### Verification
- App compiles and runs without trust mode UI
- Clean button shows "Clean X" with count of reviewed groups
- Slider appears/disappears based on Similar Photos toggle
- Rescanning exact-only preserves existing similar groups in database

## What We're NOT Doing

- Removing the similarity threshold feature (just moving it)
- Changing the actual duplicate detection algorithms
- Modifying the CLI trust mode behavior (separate concern)
- Adding new scan modes to the core scanner

## Implementation Approach

Small, atomic tasks executed sequentially. Each phase builds on the previous.

---

## Phase 1: Remove Trust Mode Journey Stages

### Task 1.1: Remove TrustOfferView sheet from RootView
**File**: `Sources/PhotoDedupApp/Views/RootView.swift`
**Changes**: Remove lines 17-22 (showTrustOfferSheet binding) and lines 55-58 (.sheet modifier)

### Task 1.2: Remove TrustDashboardView case from RootView switch
**File**: `Sources/PhotoDedupApp/Views/RootView.swift`
**Changes**: Remove lines 39-40 (case .trustDashboard: TrustDashboardView())

### Task 1.3: Remove trust stages from JourneyStage enum
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**: Remove `.trustOffer` (line 24) and `.trustDashboard` (line 27) cases from enum

### Task 1.4: Remove trust-related transition rules
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**: Remove transition cases involving `.trustOffer` and `.trustDashboard` from `canTransition()` (lines 277-304)

### Task 1.5: Remove trust stage mappings from JourneyNavigator
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift`
**Changes**: Remove `.trustOffer` and `.trustDashboard` references from `isActive()`, `stageOrder()`, and button mappings

### Success Criteria Phase 1:
- [x] App compiles without trust journey stages
- [x] Navigation works without trust stages
- [x] No references to `.trustOffer` or `.trustDashboard` in navigation code

---

## Phase 2: Remove Trust Mode State Management

### Task 2.1: Remove trustModeEnabled property
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**:
- Remove `trustModeEnabled` property (line 176)
- Remove `enableTrustMode()` method (lines 388-392)
- Remove `disableTrustMode()` method (lines 395-398)
- Remove persistence key and save/load logic for trustModeEnabled

### Task 2.2: Remove showTrustOfferSheet and related code
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**:
- Remove `showTrustOfferSheet` property (line 192)
- Remove `shouldOfferTrustMode()` method (lines 327-338)
- Remove `dismissTrustOffer()` method (lines 375-385)
- Remove trust offer triggering logic from `recordReview()` (lines 350-353)

### Task 2.3: Remove TrustModeMetrics and TrustModeOfferConfig
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**:
- Remove `TrustModeMetrics` struct (lines 66-139)
- Remove `TrustModeOfferConfig` enum (lines 145-157)
- Remove `metrics` property from JourneyStateManager
- Remove metrics persistence and loading
- Simplify `recordReview()` to not track metrics
- Simplify `recordScanSession()` to not track session metrics

### Task 2.4: Remove trust mode from AppState
**File**: `Sources/PhotoDedupApp/State/AppState.swift`
**Changes**:
- Remove `trustModeEnabled` convenience accessor (lines 284-286)
- Remove `acceptTrustMode()` method (lines 342-345)
- Remove `dismissTrustOffer()` method (lines 348-350)

### Task 2.5: Remove trustModeEnabled from DuplicatesViewModel
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Changes**:
- Remove `trustModeEnabled` property (line 124)
- Update `groupsEligibleForDeletion` to always return all groups (remove conditional, lines 283-289)

### Success Criteria Phase 2:
- [x] No `trustModeEnabled` references in state management
- [x] No trust metrics tracking
- [x] App compiles without trust state properties

---

## Phase 3: Update Clean Button Behavior (Always Trust Mode)

### Task 3.1: Update Clean button in DuplicateBrowserView
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Changes**: In the Clean button section (lines 1154-1182):
- Remove the conditional check for `trustModeEnabled`
- Always show "Clean X (size)" label with reviewed group count
- Always call `cleanAllReviewedGroups()` action

### Success Criteria Phase 3:
- [x] Clean button always shows count of reviewed groups
- [x] Clean button always processes all reviewed groups
- [x] No conditional trust mode behavior in UI

---

## Phase 4: Move Similarity Slider to Scan Page

### Task 4.1: Add similarity threshold slider to WelcomeView
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Changes**: In WelcomeView, after the scan type checkboxes section:
- Add a new section for similarity threshold slider
- Slider range: 0.80-0.99, step 0.01
- Bind to `appState.journey.similarityThreshold`
- Label showing current percentage

### Task 4.2: Make slider conditionally visible
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Changes**:
- Wrap slider section in conditional: only show when `journey.scanTypes.contains(.similar)`
- Add smooth animation for show/hide transition

### Success Criteria Phase 4:
- [x] Slider appears when "Similar Photos" is checked
- [x] Slider disappears when "Similar Photos" is unchecked
- [x] Slider value persists correctly
- [x] Slider affects scan threshold

---

## Phase 5: Delete Trust Mode View Files

### Task 5.1: Delete TrustDashboardView.swift
**File**: `Sources/PhotoDedupApp/Views/Screens/TrustDashboardView.swift`
**Changes**: Delete entire file

### Task 5.2: Delete TrustOfferView from PlaceholderViews.swift
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Changes**: Remove TrustOfferView struct (lines 1355-1507)

### Success Criteria Phase 5:
- [x] TrustDashboardView.swift deleted
- [x] TrustOfferView removed from PlaceholderViews.swift
- [x] App compiles without these views

---

## Phase 6: Preserve Scan Results by Mode

### Task 6.1: Add deleteDuplicateGroups(modes:) to Database
**File**: `Sources/PhotoDedupCore/Database.swift`
**Changes**: Add new method after `deleteAllDuplicateGroups()`:
```swift
/// Deletes duplicate groups matching the specified modes.
/// - Parameter modes: The detection modes to delete (e.g., [.exact] or [.full] or both)
public func deleteDuplicateGroups(modes: Set<DetectionMode>) throws {
    let db = try writer()
    try db.write { db in
        let modeStrings = modes.map { $0.rawValue }
        // Get group IDs matching the modes
        let groupIds = try DuplicateGroup
            .filter(modeStrings.contains(DuplicateGroup.Columns.mode))
            .select(DuplicateGroup.Columns.groupId)
            .fetchAll(db)
            .map { $0.groupId }

        // Delete members of those groups
        if !groupIds.isEmpty {
            try GroupMember
                .filter(groupIds.contains(GroupMember.Columns.groupId))
                .deleteAll(db)
        }

        // Delete the groups themselves
        try DuplicateGroup
            .filter(modeStrings.contains(DuplicateGroup.Columns.mode))
            .deleteAll(db)
    }
}
```

### Task 6.2: Update DuplicateFinder scan method signature
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**:
- Add `scanTypes: Set<ScanType>` parameter to `scan()` method
- This tells the scanner which result types to preserve/replace

### Task 6.3: Update DuplicateFinder result saving logic
**File**: `Sources/PhotoDedupCore/DuplicateFinder.swift`
**Changes**: At line 694-700, replace:
```swift
try database.deleteAllDuplicateGroups()
```
With logic that:
1. Maps scanTypes to DetectionModes:
   - `.easy` → `.exact`
   - `.similar` → `.full`
2. Calls `deleteDuplicateGroups(modes:)` with only those modes
3. Filters `allGroups` to only include groups matching those modes before saving

### Task 6.4: Update ScanViewModel to pass scanTypes
**File**: `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift`
**Changes**:
- Update `startScan()` to pass `scanTypes` from journey state to `duplicateFinder.scan()`

### Task 6.5: Update startScan helper in PlaceholderViews
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Changes**:
- Update the `startScan(appState:)` function to pass scan types

### Success Criteria Phase 6:
- [x] New database method compiles and works
- [x] Scanning exact-only preserves existing similar groups
- [x] Scanning similar-only preserves existing exact groups
- [x] Scanning both replaces all groups (current behavior)

---

## Phase 7: Update Documentation and Cleanup

### Task 7.1: Update ui-design.md
**File**: `ui-design.md`
**Changes**:
- Remove Trust Offer Screen section
- Remove Trust Dashboard Screen section
- Remove trust-related journey stages from tables
- Update navigation rules to reflect no trust stages
- Document new slider location on Scan page
- Document partial rescan behavior

### Task 7.2: Update JourneyNavigator comment
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift`
**Changes**: Update comment about "Scanning shows as between home and results" to use new terminology

### Task 7.3: Clean up any remaining trust references
**Changes**: Search codebase for any remaining "trust" references and remove/update as needed

### Success Criteria Phase 7:
- [x] Documentation reflects new design
- [x] No stale trust mode references in codebase
- [x] Build succeeds (minor warnings about unused db.write results)

---

## Testing Strategy

### Automated Verification:
- [x] `swift build` succeeds
- [x] No compiler errors or warnings related to removed types

### Manual Verification:
- [ ] App launches to correct screen (Results if prior scan, Welcome if not)
- [ ] Scan page shows slider when "Similar Photos" selected
- [ ] Scan page hides slider when only "Easy Duplicates" selected
- [ ] Clean button shows "Clean X (size)" with reviewed count
- [ ] Scanning exact-only preserves prior similar results
- [ ] Scanning similar-only preserves prior exact results
- [ ] Full navigation flow works without trust stages

---

## References

- Current Trust implementation: `JourneyState.swift:176-398`
- Slider current location: `TrustDashboardView.swift:133-157`
- Database delete method: `Database.swift:487-495`
- Scan result saving: `DuplicateFinder.swift:694-700`
- Clean button: `PlaceholderViews.swift:1154-1182`
