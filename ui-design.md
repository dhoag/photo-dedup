---
date: 2026-01-23T14:49:15Z
researcher: Claude
git_commit: aa207432bab74f893e6a5371312261307e331a22
branch: main
repository: photo-dedup
topic: "UI Design - Architecture, Flow, and Implementation"
tags: [research, codebase, ui, ux, navigation, screens, workflow, state-management]
status: complete
last_updated: 2026-01-23
last_updated_by: Claude
---

# UI Design - Architecture, Flow, and Implementation

**Date**: 2026-01-23T14:49:15Z
**Researcher**: Claude
**Git Commit**: aa207432bab74f893e6a5371312261307e331a22
**Branch**: main
**Repository**: photo-dedup

## Overview

Photo Dedup uses a five-stage journey system that guides users from first launch through photo cleanup. The application implements a SwiftUI-based architecture with:
- Five distinct screen views coordinated through a central state machine
- Observable state management using Swift's `@Observable` macro
- A comprehensive design token system for visual consistency
- Full keyboard shortcut support for power users

## File Structure

```
Sources/PhotoDedupApp/
├── PhotoDedupApp.swift                 # App entry point
├── State/
│   ├── AppState.swift                  # Unified app state container
│   └── JourneyState.swift              # Journey stage machine
├── Views/
│   ├── RootView.swift                  # Root coordinator (stage routing)
│   └── Screens/
│       ├── WelcomeView.swift           # Stage 0: Welcome
│       ├── ScanProgressView.swift      # Stage 1: Scanning
│       ├── ResultsSummaryView.swift    # Stage 2: Results summary
│       ├── DuplicateBrowserView.swift  # Stage 3: Review
│       └── PostRunSummaryView.swift    # Stage 4: Post-run summary
├── ViewModels/
│   ├── ScanViewModel.swift             # Scan operations
│   └── DuplicatesViewModel.swift       # Duplicate groups management
├── DesignSystem/
│   ├── Tokens.swift                    # Colors, typography, spacing
│   ├── ButtonStyles.swift              # Primary, secondary, tertiary
│   └── Components/
│       ├── StatCard.swift              # Statistics display
│       ├── ProgressStepper.swift       # Multi-step progress
│       ├── CompareCanvas.swift         # Photo comparison (2-4 photos)
│       ├── ScrollableCompareCanvas.swift # Photo comparison (5+ photos)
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
- Groups list (filtered by category):
  - Thumbnail, group ID, mode badge, photo count
  - Reviewed indicator checkmark

**Main Area Content**:
- Group header: ID, mode badge, item count, progress counter
- Photo strip (for 5+ photo groups): Scrollable thumbnail navigation
- CompareCanvas/ScrollableCompareCanvas: Photo comparison with metadata overlays
- Zoom controls: +/- buttons, percentage display, reset button
- Decision bar:
  - "Keep 1", "Keep 2", etc. buttons (primary/secondary styling)
  - "Skip" button
  - "Clean" button showing count and size
- "Why this recommendation?" link → toggles inspector

**Inspector Panel**:
- Match type info (similarity score for visual matches)
- Quality factors comparison
- Recommended photo details

**Keyboard Shortcuts**:

| Key | Action |
|-----|--------|
| `1`/`2`/`3`/`4` | Keep photo at index |
| `S` | Skip group |
| `Return` | Keep photo 1 (default) |
| `Space` | Quick Look preview |
| `↑` | Previous group |
| `↓` | Next group |
| `=` | Zoom in |
| `-` | Zoom out |
| `0` | Reset zoom/pan |
| `Cmd+I` | Toggle inspector |

**State Dependencies**:
- `@State private var viewModel = DuplicatesViewModel()`
- `@State private var zoomLevel`, `dragOffset`, `accumulatedOffset`
- `@State private var photoScrollOffset` (for 5+ photo groups)
- `@State private var overlayPhotoId` (full-screen preview)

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
- `sidebarVisible`, `inspectorVisible` - UI state

**Transition Validation** (`canTransition(to:)`):
- From any stage → `.welcome` (always allowed)
- From `.welcome` → `.scanning` (always allowed)
- From `.welcome` → other stages (only if `hasPriorScanResults`)
- From `.scanning` → `.resultsSummary` (on completion)
- Other transitions follow logical flow

**Persistence**:
- Saves to UserDefaults: stage, scan types, threshold, UI state
- Restores on app launch
- Opens to `.resultsSummary` if prior results exist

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

### Global Keyboard Shortcuts (`Sources/PhotoDedupApp/Commands/KeyboardCommands.swift`)

| Shortcut | Action |
|----------|--------|
| `Cmd+1` | Navigate to Home |
| `Cmd+2` | Navigate to Results |
| `Cmd+3` | Navigate to Review |
| `Cmd+4` | Navigate to Summary |
| `Cmd+Shift+R` | Rescan |
| `Cmd+L` | Toggle Sidebar |
| `Cmd+I` | Toggle Inspector |
| `Cmd+F` | Find (focus search) |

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

Manages duplicate group browsing:
- Groups: `groups`, `selectedGroupId`, `reviewedGroupIds`
- Thumbnails: Cache with background loading
- Actions: `loadGroups()`, `swapKeeper()`, `confirmGroup()`, `skipGroup()`
- Deletion: `cleanAllReviewedGroups()`, `deleteBatchImmediately()`
- Undo: Deferred deletion with toast notifications

---

## Key Design Principles

1. **Safety First**: "Nothing is deleted yet" appears before any action
2. **Browse Before Act**: Users see results before deletion options
3. **Keyboard-First**: Full keyboard navigation for power users
4. **Undo Always Available**: Recovery path visible at deletion points
5. **Two-Tier Detection**: Easy (exact) vs Similar (visual) kept separate
6. **Batch Clean**: Clean button applies decisions to all reviewed groups
7. **Consistent Layout**: Zoom controls stay fixed, reset button always visible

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
- `Sources/PhotoDedupApp/State/AppState.swift:246-408` - Unified state

### View Models
- `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift` - Scan operations
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift` - Groups management
