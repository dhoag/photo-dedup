---
date: 2026-01-19T12:00:00-05:00
researcher: Claude
git_commit: 5aaec8038e9aaa45c35afcef0fdd920daae242bd
branch: main
repository: photo-dedup
topic: "UI Design - User Workflow and Screen Interactions"
tags: [research, codebase, ui, ux, navigation, screens, workflow]
status: complete
last_updated: 2026-01-19
last_updated_by: Claude
---

# Research: UI Design - User Workflow and Screen Interactions

**Date**: 2026-01-19T12:00:00-05:00
**Researcher**: Claude
**Git Commit**: 5aaec8038e9aaa45c35afcef0fdd920daae242bd
**Branch**: main
**Repository**: photo-dedup

## Research Question
Review the UI design, specifically the user workflow and how they would interact with the various screens.

## Summary

Photo Dedup uses a five-stage journey system that guides users from first launch through photo cleanup. The application consists of five main screens connected by a state machine that enforces valid transitions. Clean button behavior automatically applies decisions to all reviewed groups for efficiency.

## User Workflow Overview

The complete user journey follows this progression:

```
Welcome → Scan → Results Summary → Duplicate Browser → Post-Run Summary
   │                                     ↑                    │
   └─────────────────────────────────────┴────────────────────┘
                              (can return to earlier stages)
```

### Journey Stages

| Stage | Screen | Purpose |
|-------|--------|---------|
| `.welcome` | WelcomeView | First launch, safety messaging, scan configuration |
| `.scanning` | ScanProgressView | Show scan progress with 3-step stepper |
| `.resultsSummary` | ResultsSummaryView | Display what was found (browse-first) |
| `.reviewing` | DuplicateBrowserView | Make decisions on duplicate groups |
| `.postRunSummary` | PostRunSummaryView | Show cleanup results, offer undo |

## Detailed Screen Interactions

### 1. Welcome Screen (`WelcomeView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:12-180`

**What Users See**:
- Title: "Photo Dedup" with subtitle "Clean up duplicate photos — safely"
- Three safety guarantees as bullet points:
  - "Never deletes originals"
  - "Undo is supported"
  - "You stay in control"
- Scan type checkboxes:
  - "Easy duplicates (exact matches)" - enabled by default
  - "Similar photos (visual match)" - opt-in only

**User Interactions**:
- Toggle scan types (at least one must remain selected)
- Click "Start Scan" button → transitions to `.scanning`

**Design Notes**:
- Similar detection is opt-in, not default
- Safety messaging establishes trust before any action

---

### 2. Scan Progress Screen (`ScanProgressView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:188-486`

**What Users See Before Scan**:
- "Ready to scan" title
- Summary of selected scan types
- "Click Start Scan when you're ready"

**What Users See During Scan**:
- 3-step progress stepper:
  1. "Preparing photos"
  2. "Analyzing visual similarity"
  3. "Grouping duplicates"
- Progress bar with percentage
- "X of Y photos" counter
- Estimated time remaining
- "You can cancel at any time without losing your photos"

**User Interactions**:
- Auto-starts if `shouldAutoStartScan` flag is set
- Click "Back" (before scan) → returns to `.welcome`
- Click "Cancel" (during scan) → cancels and returns to `.welcome`

**Implementation Details**:
- Scan mode set based on `journey.scanTypes`:
  - Both easy + similar → `.full` mode
  - Only easy → `.exact` mode
- Similarity threshold passed as `journey.similarityThreshold`

---

### 3. Results Summary Screen (`ResultsSummaryView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:492-640`

**What Users See**:
- Success icon with "Scan Complete" title
- "Nothing is deleted yet." safety message
- Two stat cards:
  - **Easy duplicates**: Count of deletable exact matches
  - **Similar photos**: Count of visual match groups

**User Interactions**:
- Click "Browse Easy" → enters review with `.easy` category filter
- Click "Browse Similar" → enters review with `.similar` category filter

**Design Philosophy**:
- **Browse-first approach**: No delete CTA here
- Separate paths for Easy vs Similar duplicates
- Users choose which category to review

---

### 4. Duplicate Browser Screen (`DuplicateBrowserView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:646-1289`

This is the primary workspace where users make decisions.

**Layout Structure**:
- **Sidebar** (left): Category filters + group list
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
- CompareCanvas: Side-by-side photo comparison with metadata overlays
- Decision bar:
  - "Keep Left" button (keyboard: 1)
  - "Keep Right" button (keyboard: 2)
  - "Skip" button (keyboard: S)
  - "Clean" button (behavior varies by Trust Mode)
- "Why this recommendation?" link → toggles inspector

**Inspector Panel** (hidden by default):
- Quality factors comparison:
  - Resolution
  - File size
  - Creation date
- Recommendation explanation

**Keyboard Shortcuts**:
| Key | Action |
|-----|--------|
| `1` | Keep left photo |
| `2` | Keep right photo |
| `S` | Skip group |
| `Space` | Quick Look preview |
| `↑` | Previous group |
| `↓` | Next group |
| `Cmd+L` | Toggle sidebar |
| `Cmd+I` | Toggle inspector |

**Decision Actions**:
- **Keep Left**: Swaps keeper to left photo, confirms group, auto-navigates to next
- **Keep Right**: Swaps keeper to right photo, confirms group, auto-navigates to next
- **Skip**: Marks group as skipped without decision
- **Clean**: Cleans all reviewed groups, transitions to `.postRunSummary` if last group

---

### 5. Post-Run Summary Screen (`PostRunSummaryView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PostRunSummaryView.swift:16-277`

**What Users See**:
- "Cleanup Complete" title with sparkles icon
- Two stat cards:
  - **This Session**: Count of photos cleaned, "Moved to Recently Deleted"
  - **All Time**: Cumulative total cleaned
- Toast notification: "X items moved to Recently Deleted" with undo action

**User Interactions**:
- Click "Undo Last Run" → reverses the last cleanup operation
- Click "Browse Results" → returns to `.reviewing`
- Click "Run Again" → starts new scan

---

## Navigation System

### Journey Navigator Component

**Location**: `Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift`

The toolbar displays a horizontal navigation bar with four navigable stages:
- Home (`.welcome`)
- Results (`.resultsSummary`)
- Review (`.reviewing`)
- Complete (`.postRunSummary`)

**Note**: `.scanning` is excluded (transient state)

**Visual States**:
- **Active**: Highlighted with accent color background
- **Enabled**: Normal color, clickable
- **Disabled**: Dimmed, not clickable

**Stage Mapping**:
- During `.scanning`, the "Home" step shows as active

**Navigation Rules**:
- Welcome is always accessible
- Other stages require scan results to exist (current or prior session)
- Transitions validated via `JourneyStateManager.canTransition(to:)`

**App Launch Behavior**:
- If prior scan results exist, open directly to the Results Summary screen (`.resultsSummary`)
- If no prior results, open to the Welcome screen (`.welcome`)

---

## State Management Architecture

### Core State Objects

**AppState** (`Sources/PhotoDedupApp/State/AppState.swift`):
- Single source of truth for the entire application
- Contains: `JourneyStateManager`, `ScanStateManager`, `DuplicatesStateManager`
- Injected into environment at `RootView.swift:46`

**JourneyStateManager** (`Sources/PhotoDedupApp/State/JourneyState.swift`):
- Manages the five journey stages
- Persists state to UserDefaults
- Enforces transition rules

### State Transition Rules

From each stage, valid transitions are:

| From | Can Go To |
|------|-----------|
| `.welcome` | `.scanning` (always), `.resultsSummary`, `.reviewing`, `.postRunSummary` (if prior results exist) |
| `.scanning` | `.resultsSummary` (on completion) |
| `.resultsSummary` | `.reviewing`, `.scanning`, `.postRunSummary` |
| `.reviewing` | `.postRunSummary`, `.resultsSummary`, `.scanning` |
| `.postRunSummary` | `.scanning`, `.reviewing`, `.resultsSummary` |

**Special**: Any stage can return to `.welcome` (resets all state)

---

## Design Tokens

**Location**: `Sources/PhotoDedupApp/DesignSystem/Tokens.swift`

Standard tokens used across all screens:
- **Colors**: `.background`, `.surface`, `.accent`, `.textPrimary`, `.textSecondary`, `.textTertiary`, `.divider`
- **Spacing**: `.xs`, `.sm`, `.md`, `.lg`, `.xl`
- **Typography**: `.title`, `.section`, `.body`, `.meta`
- **Radius**: `.sm`, `.md`

---

## Code References

### Screen Views
- `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift` - Contains WelcomeView, ScanProgressView, ResultsSummaryView, DuplicateBrowserView
- `Sources/PhotoDedupApp/Views/Screens/PostRunSummaryView.swift:16-277` - Cleanup results

### Navigation
- `Sources/PhotoDedupApp/Views/RootView.swift` - Root coordinator with stage-based routing
- `Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift` - Toolbar navigation

### State Management
- `Sources/PhotoDedupApp/State/JourneyState.swift:10-31` - Journey stage enum
- `Sources/PhotoDedupApp/State/JourneyState.swift:248-321` - Transition validation
- `Sources/PhotoDedupApp/State/AppState.swift:400-435` - Navigation handling

### View Models
- `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift` - Scan state and progress
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift` - Duplicate groups management

---

## Historical Context (from thoughts/)

Existing UX documentation in the codebase:
- `thoughts/shared/UX/journey.md` - Onboarding journey specification
- `thoughts/shared/UX/screens.yaml` - Complete screen definitions and component hierarchy
- `thoughts/shared/UX/acceptance_criteria.md` - Acceptance criteria for the journey
- `thoughts/shared/UX/copy.md` - Microcopy guidelines (calm, trustworthy, macOS-native)
- `thoughts/shared/UX/design_tokens.json` - Design token specifications

Related implementation plans:
- `thoughts/shared/plans/2026-01-19-photo-dedup-ui-redesign.md`

---

## Key Design Principles

1. **Safety First**: "Nothing is deleted yet" appears at every stage before action
2. **Browse Before Act**: Users see what was found before any deletion option
3. **Keyboard-First**: Full keyboard navigation for power users
4. **Undo Always Available**: Recovery path visible at every deletion point
5. **Two-Tier Detection**: Easy (exact) vs Similar (visual) kept separate throughout
6. **Batch Clean**: Clean button applies decisions to all reviewed groups for efficiency
