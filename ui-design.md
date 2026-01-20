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

Photo Dedup uses a seven-stage journey system that guides users from first launch through automated photo cleanup. The UI implements a progressive trust model where users earn access to automation features through demonstrated comfort with the app's recommendations. The application consists of seven main screens connected by a state machine that enforces valid transitions.

## User Workflow Overview

The complete user journey follows this progression:

```
Welcome → Scan → Results Summary → Duplicate Browser → Trust Offer → Trust Dashboard → Post-Run Summary
   │                                     ↑                │               │
   └─────────────────────────────────────┴────────────────┴───────────────┘
                              (can return to earlier stages)
```

### Journey Stages

| Stage | Screen | Purpose |
|-------|--------|---------|
| `.welcome` | WelcomeView | First launch, safety messaging, scan configuration |
| `.scanning` | ScanProgressView | Show scan progress with 3-step stepper |
| `.resultsSummary` | ResultsSummaryView | Display what was found (browse-first) |
| `.reviewing` | DuplicateBrowserView | Make decisions on duplicate groups |
| `.trustOffer` | TrustOfferView (modal) | Invite user to enable automation |
| `.trustDashboard` | TrustDashboardView | Configure Trust Mode rules |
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
- **Keep Left**: Swaps keeper to left photo, records review, confirms group, auto-navigates to next
- **Keep Right**: Swaps keeper to right photo, records review, confirms group, auto-navigates to next
- **Skip**: Marks group as skipped without decision
- **Clean**:
  - Normal mode: Cleans current group only
  - Trust Mode: Cleans all reviewed groups
  - Transitions to `.postRunSummary` if last group

---

### 5. Trust Offer Screen (`TrustOfferView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:1365-1517`

**Presentation**: Modal sheet (not full screen navigation)

**When It Appears**:
Trust Mode is offered when the user:
- Has reviewed at least 10 groups AND
- Has not dismissed the offer more than 2 times in 30 days AND
- Trust Mode is not already enabled

**What Users See**:
- Shield icon
- Title: "Want to speed things up next time?"
- Explanation of Trust Mode benefits:
  - "Trust Mode can automatically remove exact duplicates and apply the same choices you've made."
  - "You can review or undo at any time."
- Safety bullets:
  - "Removes exact duplicates"
  - "Keeps the best photo"
  - "Review or undo anytime"

**User Interactions**:
- Click "Not Now" → dismisses sheet, records dismissal
- Click "Enable Trust Mode" → enables Trust Mode, transitions to `.trustDashboard`

---

### 6. Trust Dashboard Screen (`TrustDashboardView`)

**Location**: `Sources/PhotoDedupApp/Views/Screens/TrustDashboardView.swift:14-216`

**What Users See**:
- Title section: "Trust Mode" with "Configure how duplicates are handled automatically"
- Three rule blocks:
  1. **Automatic actions**: "Exact duplicates", "Similar photos above X% similarity"
  2. **Always keep**: "Highest resolution", "Oldest original", "Favorites & edited photos"
  3. **Safety**: "Undo supported", "Review anytime"
- Similarity threshold slider (80% - 99%, default 95%)
- Helper text explaining the threshold

**User Interactions**:
- Adjust similarity threshold slider
- Click "Review First" → transitions to `.reviewing`
- Click "Run Cleanup" → executes cleanup, transitions to `.postRunSummary`

**Trust Mode Rules**:
- Auto-remove exact duplicates
- Auto-remove similar photos above threshold
- Always keep: highest resolution, oldest original, favorites/edited
- All actions are reversible via undo

---

### 7. Post-Run Summary Screen (`PostRunSummaryView`)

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

**Note**: `.scanning` and `.trustOffer` are excluded (transient/modal states)

**Visual States**:
- **Active**: Highlighted with accent color background
- **Enabled**: Normal color, clickable
- **Disabled**: Dimmed, not clickable

**Stage Mapping**:
- During `.scanning`, the "Home" step shows as active
- During `.trustOffer` or `.trustDashboard`, the "Review" step shows as active

**Navigation Rules**:
- Welcome is always accessible
- Other stages require scan results to exist (current or prior session)
- Transitions validated via `JourneyStateManager.canTransition(to:)`

---

## State Management Architecture

### Core State Objects

**AppState** (`Sources/PhotoDedupApp/State/AppState.swift`):
- Single source of truth for the entire application
- Contains: `JourneyStateManager`, `ScanStateManager`, `DuplicatesStateManager`
- Injected into environment at `RootView.swift:46`

**JourneyStateManager** (`Sources/PhotoDedupApp/State/JourneyState.swift`):
- Manages the seven journey stages
- Tracks Trust Mode metrics (groups reviewed, decisions made, recommendation acceptance)
- Persists state to UserDefaults
- Enforces transition rules

### State Transition Rules

From each stage, valid transitions are:

| From | Can Go To |
|------|-----------|
| `.welcome` | `.scanning` (always), `.resultsSummary`, `.reviewing`, `.postRunSummary` (if prior results exist) |
| `.scanning` | `.resultsSummary` (on completion) |
| `.resultsSummary` | `.reviewing`, `.scanning`, `.postRunSummary` |
| `.reviewing` | `.trustOffer` (if eligible), `.trustDashboard` (if enabled), `.postRunSummary`, `.resultsSummary`, `.scanning` |
| `.trustOffer` | `.trustDashboard` (accept), `.reviewing` (dismiss), `.scanning` |
| `.trustDashboard` | `.reviewing`, `.postRunSummary`, `.scanning`, `.resultsSummary` |
| `.postRunSummary` | `.scanning`, `.reviewing`, `.resultsSummary` |

**Special**: Any stage can return to `.welcome` (resets all state)

---

## Trust Mode Eligibility

Trust Mode offer is triggered when:
1. `trustModeEnabled == false`
2. Dismissals in last 30 days < 2
3. Groups reviewed >= 10

**Metrics Tracked**:
- `reviewedGroups`: Count of groups reviewed
- `totalDecisions`: Total decisions made
- `acceptedRecommendations`: Times user accepted app recommendation
- `sessionsWithScan`: Sessions within last 7 days
- `offerDismissals`: Dismissal records within 30 days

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
- `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift` - Contains WelcomeView, ScanProgressView, ResultsSummaryView, DuplicateBrowserView, TrustOfferView
- `Sources/PhotoDedupApp/Views/Screens/TrustDashboardView.swift:14-216` - Trust Mode configuration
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
- `thoughts/shared/UX/journey.md` - Onboarding → Trust Mode journey specification
- `thoughts/shared/UX/screens.yaml` - Complete screen definitions and component hierarchy
- `thoughts/shared/UX/acceptance_criteria.md` - Acceptance criteria for the journey
- `thoughts/shared/UX/copy.md` - Microcopy guidelines (calm, trustworthy, macOS-native)
- `thoughts/shared/UX/design_tokens.json` - Design token specifications

Related implementation plans:
- `thoughts/shared/plans/2026-01-19-photo-dedup-ui-redesign.md`
- `thoughts/shared/plans/2026-01-19-trust-flow-navigation.md`

---

## Key Design Principles

1. **Safety First**: "Nothing is deleted yet" appears at every stage before action
2. **Browse Before Act**: Users see what was found before any deletion option
3. **Progressive Trust**: Automation is earned through demonstrated user comfort
4. **Keyboard-First**: Full keyboard navigation for power users
5. **Undo Always Available**: Recovery path visible at every deletion point
6. **Two-Tier Detection**: Easy (exact) vs Similar (visual) kept separate throughout
7. **Ask, Don't Push**: Trust Mode is offered, never forced
