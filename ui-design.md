---
date: 2026-01-24T10:30:00Z
researcher: Claude
git_commit: 55ccb68b255f06fd30b9c0ec932055cb6525abae
branch: main
repository: photo-dedup
topic: "UI Design - Architecture, Flow, and Implementation"
tags: [research, codebase, ui, ux, navigation, screens, workflow, state-management, multi-select, protected-groups]
status: complete
last_updated: 2026-01-24
last_updated_by: Claude
last_updated_note: "Added multi-select, protected groups, and partial delete features"
---

# UI Design - Architecture, Flow, and Implementation

**Date**: 2026-01-24T10:30:00Z
**Researcher**: Claude
**Git Commit**: 55ccb68b255f06fd30b9c0ec932055cb6525abae
**Branch**: main
**Repository**: photo-dedup

## Overview

Photo Dedup uses a five-stage journey system that guides users from first launch through photo cleanup. The application implements a SwiftUI-based architecture with:
- Five distinct screen views coordinated through a central state machine
- Observable state management using Swift's `@Observable` macro
- A comprehensive design token system for visual consistency
- Full keyboard shortcut support for power users
- **Multi-select photo management** within duplicate groups
- **Protected groups** feature for preserving photos

## File Structure

```
Sources/PhotoDedupApp/
├── PhotoDedupApp.swift                 # App entry point
├── State/
│   ├── AppState.swift                  # Unified app state container
│   └── JourneyState.swift              # Journey stage machine + protected count
├── Views/
│   ├── RootView.swift                  # Root coordinator (stage routing)
│   └── Screens/
│       ├── WelcomeView.swift           # Stage 0: Welcome
│       ├── ScanProgressView.swift      # Stage 1: Scanning
│       ├── ResultsSummaryView.swift    # Stage 2: Results summary
│       ├── DuplicateBrowserView.swift  # Stage 3: Review (multi-select enabled)
│       └── PostRunSummaryView.swift    # Stage 4: Post-run summary
├── ViewModels/
│   ├── ScanViewModel.swift             # Scan operations
│   └── DuplicatesViewModel.swift       # Duplicate groups, selection, protection
├── DesignSystem/
│   ├── Tokens.swift                    # Colors, typography, spacing
│   ├── ButtonStyles.swift              # Primary, secondary, tertiary
│   └── Components/
│       ├── StatCard.swift              # Statistics display
│       ├── ProgressStepper.swift       # Multi-step progress
│       ├── CompareCanvas.swift         # Photo comparison (2-4 photos)
│       ├── ScrollableCompareCanvas.swift # Photo comparison (5+ photos)
│       ├── DeselectedOverlay.swift     # Visual indicator for deletion candidates
│       ├── GroupStatusIndicator.swift  # Protection/review status icons
│       ├── InspectorPanel.swift        # "Why this recommendation?"
│       ├── RuleBlock.swift             # Trust dashboard rules
│       ├── ToastView.swift             # Undo notifications
│       ├── JourneyNavigator.swift      # Toolbar navigation
│       └── PhotoStripWidget.swift      # Thumbnail strip for large groups
└── Commands/
    └── KeyboardCommands.swift          # Global keyboard shortcuts
```

## User Journey Flow

```
Welcome → Scan → Results Summary → Duplicate Browser → Post-Run Summary
   │                                     ↑                    │
   └─────────────────────────────────────┴────────────────────┘
                          (can return to earlier stages)
```

### Journey Stages

| Stage | Enum Value | Screen | Purpose |
|-------|------------|--------|---------|
| 0 | `.welcome` | WelcomeView | First launch, safety messaging, scan configuration |
| 1 | `.scanning` | ScanProgressView | Show scan progress with 3-step stepper |
| 2 | `.resultsSummary` | ResultsSummaryView | Display what was found (browse-first) |
| 3 | `.reviewing` | DuplicateBrowserView | Make decisions on duplicate groups |
| 4 | `.postRunSummary` | PostRunSummaryView | Show cleanup results |

---

## Screen Implementations

### 1. Welcome Screen (`WelcomeView.swift`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/WelcomeView.swift`

**What Users See**:
- Title: "Photo Dedup" with subtitle "Clean up duplicate photos — safely"
- Three safety guarantees:
  - "You stay in control"
  - "Removed duplicates are moved to 'Recently Deleted' and recoverable"
  - "Prioritizes original content over duplicates"
- Scan type checkboxes:
  - "Easy duplicates (exact matches)" - default
  - "Similar photos (visual match)" - opt-in
- Similarity threshold slider (80%-99%) when similar photos selected

**User Interactions**:
- Toggle scan types (at least one must remain selected)
- Adjust similarity threshold via slider
- Click "Start Scan" → transitions to `.scanning`

**State Dependencies**:
- `@Environment(AppState.self)` for state access
- Reads/writes `journey.scanTypes`, `journey.similarityThreshold`

---

### 2. Scan Progress Screen (`ScanProgressView.swift`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/ScanProgressView.swift`

**Pre-Scan State**:
- "Ready to scan" title
- Summary of selected scan types
- "Click Start Scan when you're ready"
- "Back" and "Start Scan" buttons

**During Scan**:
- 3-step progress stepper:
  1. "Preparing photos"
  2. "Analyzing visual similarity"
  3. "Grouping duplicates"
- Progress bar with percentage
- "X of Y photos" counter
- Estimated time remaining
- "Cancel" button only

**User Interactions**:
- Auto-starts if `shouldAutoStartScan` flag is set (from Welcome's "Start Scan")
- Click "Back" (pre-scan) → returns to `.welcome`
- Click "Cancel" (during scan) → cancels and returns to `.welcome`

**State Dependencies**:
- `@State private var scanViewModel = ScanViewModel()`
- `@State private var hasStarted = false`
- Reads `appState.scanState.shouldAutoStartScan`

---

### 3. Results Summary Screen (`ResultsSummaryView.swift`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/ResultsSummaryView.swift`

**What Users See**:
- Success icon with "Scan Complete" title
- "Nothing is deleted yet." safety message
- Two stat cards:
  - **Easy duplicates**: Deletable photo count + potential savings
  - **Similar photos**: Group count + potential savings

**User Interactions**:
- Click "Browse Easy" → enters review with `.easy` category filter
- Click "Browse Similar" → enters review with `.similar` category filter
- Click "Remove All" → confirmation dialog, then transitions to `.postRunSummary`

**State Dependencies**:
- `@State private var viewModel = DuplicatesViewModel()`
- Loads groups in `.task` modifier
- Shows confirmation dialogs for batch removal

---

### 4. Duplicate Browser Screen (`DuplicateBrowserView.swift`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`

This is the primary workspace where users make decisions.

**Layout Structure**:
- **Sidebar** (left, 220-350px): Category filters + group list
- **Main Area** (center): Photo comparison canvas + decision buttons
- **Inspector** (right, optional): Metadata and recommendation details

**Sidebar Content**:
- Categories section:
  - "Easy" with count of exact match groups
  - "Similar" with count of visual match groups
  - "Protected" with count of protected groups (shield icon)
- Groups list (filtered by category):
  - Thumbnail, group ID, mode badge, photo count
  - GroupStatusIndicator showing review/protection status

**Main Area Content**:
- Group header: ID, mode badge, item count, progress counter
- Photo strip (for 5+ photo groups): Scrollable thumbnail navigation
- CompareCanvas/ScrollableCompareCanvas: Photo comparison with metadata overlays
- Zoom controls: +/- buttons, percentage display, reset button
- Decision bar:
  - "Keep All" / "Unprotect" buttons (protection controls)
  - "Previous" / "Next" navigation buttons
- "Why this recommendation?" link → toggles inspector

**Inspector Panel**:
- Match type info (similarity score for visual matches)
- Quality factors comparison
- Recommended photo details
- Current selection summary (photos to keep/delete, space to free)

---

## Multi-Select Photo Management

### Selection Model

Each duplicate group tracks which photos are selected via `selectedPhotoIds: Set<String>`:
- **Selected photos** = In the set = Will be kept
- **Deselected photos** = NOT in the set = Marked for deletion
- **Constraint**: At least one photo must remain selected per group

### Selection Interactions

**Single Click** (on photo):
- Toggles photo selection state
- 250ms delay to distinguish from double-click
- Disabled for protected groups

**Double Click** (on photo):
- Opens full-screen photo overlay for detailed viewing
- Cancels any pending single-click toggle

**Keyboard Shortcuts** (`1`-`9`):
- Toggle selection for photo at that position
- Disabled for protected groups

### Visual Feedback

**DeselectedOverlay Component** (`DeselectedOverlay.swift`):
Applied to photos marked for deletion:
- Semi-transparent dark overlay (50% opacity)
- Red border (3px, danger color)
- "REMOVE" ribbon with trash icon at bottom
- Animated entrance (0.15s): fade + scale from 0.5 to 1.0
- Color-blind friendly: uses shape, text, brightness, and color

**Selection State in Canvas**:
- Shortcut badges (1-4) shown in top-left corner
- Recommendation badge ("Recommended") in top-right
- Hover effect shows accent border (disabled for protected groups)

---

## Protected Groups Feature

### What is a Protected Group?

A protected group is marked as "Keep All" - all photos in the group will be preserved and the group is excluded from batch deletion operations.

### Protection States

| State | Icon | Location | Behavior |
|-------|------|----------|----------|
| Unprotected | None | Easy/Similar category | Normal selection/deletion |
| Protected | Shield (filled) | Protected category | Selection locked, all photos kept |

### User Interactions

**Protect a Group**:
- Click "Keep All" button in decision bar
- Press `A` keyboard shortcut
- Group moves to "Protected" category
- All photos reset to selected state
- Auto-navigates to next group

**Unprotect a Group**:
- Click "Unprotect" button in decision bar
- Press `U` keyboard shortcut
- Group returns to original category (Easy/Similar)
- All photos reset to selected state

### Visual Indicators

**Sidebar**:
- Protected category with shield icon and count
- GroupStatusIndicator shows blue shield for protected groups

**Main Canvas**:
- Shortcut number badges hidden
- No deselected overlays (all photos at full brightness)
- No hover border effects
- Accessibility hints indicate protection status

---

## Partial Delete Behavior

When a batch deletion is executed and not all photos in a group are deleted:

1. **If 2+ photos remain**: Group becomes protected
   - Moves to Protected category
   - Remaining photos saved as protected
   - Review status reset to `.unreviewed`

2. **If <2 photos remain**: Group is removed entirely

This ensures users can review remaining photos before any further action.

---

## Keyboard Shortcuts

### Photo Selection

| Key | Action |
|-----|--------|
| `1`-`9` | Toggle selection for photo at index |
| `A` | Keep All (protect group) |
| `U` | Unprotect group |

### Navigation

| Key | Action |
|-----|--------|
| `↑` / `←` | Previous group |
| `↓` / `→` | Next group |
| `Return` | Next group (confirm action) |

### View Controls

| Key | Action |
|-----|--------|
| `Space` | Quick Look preview |
| `=` | Zoom in |
| `-` | Zoom out |
| `0` | Reset zoom/pan |
| `Cmd+I` | Toggle inspector |

### Global Navigation

| Shortcut | Action |
|----------|--------|
| `Cmd+1` | Navigate to Home |
| `Cmd+2` | Navigate to Results |
| `Cmd+3` | Navigate to Review |
| `Cmd+4` | Navigate to Summary |
| `Cmd+Shift+R` | Rescan |
| `Cmd+L` | Toggle Sidebar |
| `Cmd+F` | Find (focus search) |

---

### 5. Post-Run Summary Screen (`PostRunSummaryView.swift`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PostRunSummaryView.swift`

**What Users See**:
- Sparkles icon with "Summary" title
- Two stat cards:
  - **This Session**: Photos cleaned + "Moved to Recently Deleted"
  - **All Time**: Cumulative total + storage saved
- Toast notification (if from batch removal)

**State Dependencies**:
- Loads stats from `appState.sessionDeletionCount`
- Queries database for all-time totals
- Shows toast if `journey.showToastOnSummary` is set

---

## State Management Architecture

### AppState (`Sources/PhotoDedupApp/State/AppState.swift`)

Central state container combining all app-level state:

```swift
@MainActor
@Observable
final class AppState {
    let journey: JourneyStateManager    // Journey stage machine
    let scanState: ScanState            // Scan operations
    let duplicatesState: DuplicatesState // Group browsing
    private(set) var sessionDeletionCount: Int
}
```

**Coordinated Actions**:
- `startScan()` - Resets state, transitions to `.scanning`
- `completeScan(result:)` - Stores result, transitions to `.resultsSummary`
- `cancelScan()` - Returns to `.welcome`
- `enterReview(category:)` - Sets filter, transitions to `.reviewing`
- `completeCleanup()` - Transitions to `.postRunSummary`
- `navigateTo(stage:)` - Validates and performs navigation with side effects

### JourneyStateManager (`Sources/PhotoDedupApp/State/JourneyState.swift`)

Manages user's position in the workflow:

```swift
enum JourneyStage: String, Codable, CaseIterable {
    case welcome         // Stage 0
    case scanning        // Stage 1
    case resultsSummary  // Stage 2
    case reviewing       // Stage 3
    case postRunSummary  // Stage 4
}
```

**Key Properties**:
- `currentStage` - Current position in journey
- `scanTypes` - Set of selected scan types (.easy, .similar)
- `similarityThreshold` - Value 0.80-0.99
- `hasPriorScanResults` - Enables navigation to post-welcome stages
- `protectedGroupCount` - Count of protected groups (persisted)
- `sidebarVisible`, `inspectorVisible` - UI state

**Protected Group Count Management**:
- `incrementProtectedGroupCount()` - Called when group is protected
- `decrementProtectedGroupCount()` - Called when group is unprotected
- `refreshProtectedGroupCount()` - Syncs from database
- Count persisted to UserDefaults and synced with database on launch

**Transition Validation** (`canTransition(to:)`):
- From any stage → `.welcome` (always allowed)
- From `.welcome` → `.scanning` (always allowed)
- From `.welcome` → other stages (only if `hasPriorScanResults`)
- From `.scanning` → `.resultsSummary` (on completion)
- Other transitions follow logical flow

**Persistence**:
- Saves to UserDefaults: stage, scan types, threshold, UI state, protected count
- Restores on app launch
- Opens to `.resultsSummary` if prior results exist

### GroupInfo Selection State (`DuplicatesViewModel.swift`)

Each group tracks its selection state:

```swift
struct GroupInfo {
    var reviewStatus: ReviewStatus      // .unreviewed, .skipped, .reviewed
    var selectedPhotoIds: Set<String>   // Photos to keep
    var isProtected: Bool { group.protectionStatus == .protected }

    var deselectedPhotos: [PhotoInfo]   // Computed: photos NOT in selectedPhotoIds
}
```

**Selection Flow**:
1. User toggles photo via click or keyboard
2. `togglePhotoSelection()` validates (not protected, not last photo)
3. Updates `selectedPhotoIds` set
4. Determines review status (deselections → `.reviewed`, none → `.skipped`)
5. Persists to database immediately

### State Injection

**Root Creation** (`RootView.swift:14`):
```swift
@State private var appState = AppState()
```

**Environment Distribution** (`RootView.swift:35-36`):
```swift
.environment(appState)
.focusedSceneValue(\.appState, appState)
```

**View Consumption**:
```swift
@Environment(AppState.self) private var appState: AppState?
```

---

## Navigation System

### RootView Routing (`Sources/PhotoDedupApp/Views/RootView.swift`)

Stage-based routing using switch statement:
```swift
switch appState.currentStage {
case .welcome: WelcomeView()
case .scanning: ScanProgressView()
case .resultsSummary: ResultsSummaryView()
case .reviewing: DuplicateBrowserView()
case .postRunSummary: PostRunSummaryView()
}
```

### JourneyNavigator (`Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift`)

Horizontal toolbar navigation showing four user-facing stages:
- Scan (`.welcome`)
- Results (`.resultsSummary`)
- Review (`.reviewing`)
- Complete (`.postRunSummary`)

Note: `.scanning` is excluded (transient state).

**Visual States**:
- **Active**: Accent color background, semibold text
- **Enabled**: Secondary text, clickable
- **Disabled**: Dimmed, not clickable

---

## Design System

### Tokens (`Sources/PhotoDedupApp/DesignSystem/Tokens.swift`)

**Colors** (system-adaptive):
- `background`, `surface`, `surfaceAlt` - Window/container backgrounds
- `textPrimary`, `textSecondary`, `textTertiary` - Text hierarchy
- `accent`, `accentHover`, `focusRing` - Interactive elements
- `successMuted`, `warningMuted`, `dangerMuted` - Semantic indicators

**Typography** (SF Pro):
- `title`: 20pt semibold
- `section`: 16pt semibold
- `body`/`bodyMedium`: 13pt regular/medium
- `meta`/`metaMedium`: 11pt regular/medium

**Spacing** (8pt grid):
- `xs`: 8pt, `sm`: 12pt, `md`: 16pt, `lg`: 24pt, `xl`: 32pt

**Radius**:
- `sm`: 8pt, `md`: 12pt, `lg`: 16pt

### Button Styles (`Sources/PhotoDedupApp/DesignSystem/ButtonStyles.swift`)

- **pdPrimary**: Accent background, white text, high emphasis
- **pdSecondary**: Surface background with border, medium emphasis
- **pdTertiary**: Transparent background, low emphasis

Usage:
```swift
Button("Action") { }.pdPrimary()
Button("Action") { }.pdSecondary()
Button("Action") { }.pdTertiary()
```

### Key Components

| Component | Purpose |
|-----------|---------|
| `StatCard` | Statistics display with optional CTA buttons |
| `ProgressStepper` | Vertical multi-step progress indicator |
| `CompareCanvas` | Side-by-side photo comparison (2-4 photos) |
| `ScrollableCompareCanvas` | Horizontally scrollable comparison (5+ photos) |
| `DeselectedOverlay` | Visual indicator for photos marked for deletion |
| `GroupStatusIndicator` | Protection/review status icons in sidebar |
| `InspectorPanel` | Side panel for contextual information |
| `PhotoStripWidget` | Thumbnail strip with draggable selection |
| `ToastView` | Bottom notification with optional undo |

---

## View Models

### ScanViewModel (`Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift`)

Manages scan operations:
- Configuration: `mode`, `threshold`, `freshScan`
- Progress: `isScanning`, `progress`, `lastResult`
- Actions: `startScan()`, `cancelScan()`
- Callback: `onScanComplete` for state coordination

### DuplicatesViewModel (`Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`)

Manages duplicate group browsing and selection:
- Groups: `groups`, `selectedGroupId`, `reviewedGroupIds`
- Thumbnails: Cache with background loading
- **Selection**: `togglePhotoSelection()`, `togglePhotoSelectionByIndex()`
- **Protection**: `protectGroup()`, `unprotectGroup()`
- Navigation: `moveToNextGroup()`, `moveToPreviousGroup()`
- Deletion: `cleanBatch()` with partial delete handling
- Statistics: `pendingDeletionCount`, `pendingDeletionSize`

**Key Methods**:
- `togglePhotoSelection(photoId)` - Toggle individual photo, prevents last photo deselection
- `protectGroup(groupId)` - Mark as "Keep All", move to Protected category
- `unprotectGroup(groupId)` - Remove protection, return to original category
- `saveCurrentGroupState()` - Auto-save selection when navigating away

---

## Key Design Principles

1. **Safety First**: "Nothing is deleted yet" appears before any action
2. **Browse Before Act**: Users see results before deletion options
3. **Keyboard-First**: Full keyboard navigation for power users
4. **Undo Always Available**: Recovery path visible at deletion points
5. **Two-Tier Detection**: Easy (exact) vs Similar (visual) kept separate
6. **Multi-Select Control**: Users choose exactly which photos to keep/delete
7. **Protected Groups**: "Keep All" option for photos users want to preserve
8. **Partial Delete Safety**: Groups with remaining photos become protected
9. **Consistent Layout**: Zoom controls stay fixed, reset button always visible

---

## App Launch Behavior

1. **First Launch**: Opens to Welcome screen (`.welcome`)
2. **With Prior Results**: Opens to Results Summary (`.resultsSummary`)
   - Checked via `hasPriorScanResults` flag
   - Inferred from database on first load

---

## Code References

### Screen Views
- `Sources/PhotoDedupApp/Views/Screens/WelcomeView.swift`
- `Sources/PhotoDedupApp/Views/Screens/ScanProgressView.swift`
- `Sources/PhotoDedupApp/Views/Screens/ResultsSummaryView.swift`
- `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`
- `Sources/PhotoDedupApp/Views/Screens/PostRunSummaryView.swift`

### Navigation
- `Sources/PhotoDedupApp/Views/RootView.swift` - Root coordinator
- `Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift` - Toolbar nav

### State Management
- `Sources/PhotoDedupApp/State/JourneyState.swift:9-24` - Journey stage enum
- `Sources/PhotoDedupApp/State/JourneyState.swift:136-187` - Transition validation
- `Sources/PhotoDedupApp/State/JourneyState.swift:214-236` - Protected count methods
- `Sources/PhotoDedupApp/State/AppState.swift:246-408` - Unified state

### Selection & Protection
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift:78-141` - GroupInfo with selection
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift:1006-1064` - togglePhotoSelection
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift:1090-1174` - protect/unprotect

### Visual Components
- `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift` - Photo canvas
- `Sources/PhotoDedupApp/DesignSystem/Components/DeselectedOverlay.swift` - Deletion indicator
- `Sources/PhotoDedupApp/DesignSystem/Components/GroupStatusIndicator.swift` - Status icons
