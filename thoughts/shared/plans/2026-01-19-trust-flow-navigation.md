# Trust Flow Navigation Plan

## Overview

Add a persistent journey navigation component that shows users where they are in the Photo Dedup process and allows them to navigate between stages.

## User Requirements

1. **Position Awareness**: Users need to know where they are in the process at all times
2. **Rescan Capability**: Ability to start a new scan from any stage
3. **Results Navigation**: Jump back to results summary from review
4. **Skip Ahead**: Jump to delete confirmation (post-run summary) before reviewing all photos

## Current Architecture

### Journey Stages (JourneyState.swift)
```
welcome → scanning → resultsSummary → reviewing → trustOffer → trustDashboard → postRunSummary
```

### Existing Components
- `ProgressStepper`: Vertical stepper with completed/active/pending states (designed for scan progress, not navigation)
- `RootView`: Routes to screens based on `appState.currentStage`
- `JourneyStateManager.canTransition(to:)`: Controls valid stage transitions

### Current Allowed Transitions
| From | To | Notes |
|------|-----|-------|
| welcome | scanning | Start scan |
| scanning | resultsSummary | Scan complete |
| scanning | welcome | User cancelled |
| resultsSummary | reviewing | Enter review |
| resultsSummary | scanning | Re-scan |
| reviewing | trustOffer | If eligible |
| reviewing | trustDashboard | If trust enabled |
| reviewing | postRunSummary | Finish review |
| reviewing | resultsSummary | Go back |

## Design Decisions

### 1. Component Location
**Option A: Toolbar Component (Recommended)**
- Horizontal breadcrumb-style indicator in the window toolbar
- Always visible without taking vertical space
- Clickable steps for navigation

**Option B: Sidebar**
- Vertical navigation in a collapsible sidebar
- Takes horizontal space
- More detail but less compact

**Recommendation**: Option A (Toolbar) - keeps UI clean and is consistent with macOS patterns.

### 2. User-Facing Stage Names
Simplify internal stages to user-friendly labels:

| Internal Stage | Display Name | Icon |
|---------------|--------------|------|
| welcome | Home | house |
| scanning | Scan | magnifyingglass |
| resultsSummary | Results | chart.bar |
| reviewing | Review | photo.stack |
| postRunSummary | Complete | checkmark.circle |
| trustDashboard | Settings | gearshape |

Note: `trustOffer` is a modal overlay during `reviewing`, not a separate nav step.

### 3. Navigation Rules
Expand `canTransition(to:)` to support:
- **From any stage → welcome**: Reset and start over
- **From any stage → scanning**: Start new scan (clear results first)
- **From reviewing → resultsSummary**: Go back to results overview
- **From reviewing → postRunSummary**: Skip ahead to apply all pending decisions

## Implementation Plan

### Step 1: Create JourneyNavigator Component

**File**: `Sources/PhotoDedupApp/DesignSystem/Components/JourneyNavigator.swift`

A horizontal navigation bar showing:
- Clickable step indicators (icon + label)
- Visual indication of current step (highlighted)
- Visual indication of available/unavailable steps (opacity/disabled)
- Connecting lines between steps

```swift
struct JourneyNavigator: View {
    @Environment(AppState.self) private var appState: AppState?

    // User-visible stages (excludes trustOffer which is modal)
    private let navigableStages: [JourneyStage] = [
        .welcome, .scanning, .resultsSummary, .reviewing, .postRunSummary
    ]

    var body: some View {
        HStack(spacing: PDTokens.Spacing.xs) {
            ForEach(navigableStages, id: \.self) { stage in
                JourneyStepButton(
                    stage: stage,
                    isActive: appState?.currentStage == stage,
                    isEnabled: canNavigate(to: stage)
                ) {
                    navigate(to: stage)
                }

                if stage != navigableStages.last {
                    StepConnector(isCompleted: isCompleted(stage))
                }
            }
        }
    }
}
```

### Step 2: Update Transition Rules

**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`

Add new transitions to `canTransition(to:)`:

```swift
// Add these cases to canTransition(to:)

// From any stage, can return to welcome (reset)
case (_, .welcome):
    return true

// From resultsSummary or reviewing, can rescan
case (.resultsSummary, .scanning), (.reviewing, .scanning):
    return true

// From reviewing, can skip to post-run summary
case (.reviewing, .postRunSummary):
    return true // Already exists

// From postRunSummary, can go back to reviewing to continue
case (.postRunSummary, .reviewing):
    return true // Already exists
```

### Step 3: Add Navigation Actions to AppState

**File**: `Sources/PhotoDedupApp/State/AppState.swift`

Add coordinated navigation actions:

```swift
/// Navigates to a new stage with appropriate state management.
func navigateTo(_ stage: JourneyStage) {
    switch stage {
    case .welcome:
        returnToWelcome()
    case .scanning:
        // If rescanning, preserve settings but clear results
        duplicatesState.clear()
        scanState.reset()
        startScan()
    case .resultsSummary:
        journey.transition(to: .resultsSummary)
    case .reviewing:
        if journey.currentCategory == nil {
            journey.currentCategory = .easy
        }
        journey.transition(to: .reviewing)
    case .postRunSummary:
        // Skip ahead - apply all pending decisions
        journey.transition(to: .postRunSummary)
    case .trustDashboard:
        if journey.trustModeEnabled {
            journey.transition(to: .trustDashboard)
        }
    case .trustOffer:
        // trustOffer is modal, not navigable
        break
    }
}
```

### Step 4: Integrate into RootView

**File**: `Sources/PhotoDedupApp/Views/RootView.swift`

Add the navigator to the toolbar:

```swift
var body: some View {
    Group {
        // ... existing switch statement
    }
    .environment(appState)
    .toolbar {
        ToolbarItem(placement: .principal) {
            JourneyNavigator()
                .environment(appState)
        }
    }
    // ... rest of modifiers
}
```

### Step 5: Add Keyboard Shortcuts

**File**: `Sources/PhotoDedupApp/Commands/NavigationCommands.swift`

```swift
struct NavigationCommands: Commands {
    @FocusedValue(\.appState) var appState

    var body: some Commands {
        CommandMenu("Navigate") {
            Button("Home") {
                appState?.navigateTo(.welcome)
            }
            .keyboardShortcut("1", modifiers: [.command])

            Button("Rescan") {
                appState?.navigateTo(.scanning)
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button("Results") {
                appState?.navigateTo(.resultsSummary)
            }
            .keyboardShortcut("2", modifiers: [.command])

            Button("Review") {
                appState?.navigateTo(.reviewing)
            }
            .keyboardShortcut("3", modifiers: [.command])

            Button("Apply Changes") {
                appState?.navigateTo(.postRunSummary)
            }
            .keyboardShortcut("4", modifiers: [.command])
        }
    }
}
```

### Step 6: Update App Entry Point

**File**: `Sources/PhotoDedupApp/PhotoDedupApp.swift`

Add the navigation commands:

```swift
@main
struct PhotoDedupApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .commands {
            NavigationCommands()
        }
    }
}
```

## File Changes Summary

| File | Action | Description |
|------|--------|-------------|
| `DesignSystem/Components/JourneyNavigator.swift` | Create | New navigation component |
| `State/JourneyState.swift` | Modify | Expand allowed transitions |
| `State/AppState.swift` | Modify | Add `navigateTo()` method |
| `Views/RootView.swift` | Modify | Add toolbar with navigator |
| `Commands/NavigationCommands.swift` | Create | Keyboard shortcuts |
| `PhotoDedupApp.swift` | Modify | Register commands |

## Testing Checklist

- [ ] Navigator shows correct current stage highlight
- [ ] Unavailable stages appear disabled
- [ ] Clicking Home from any stage returns to welcome
- [ ] Clicking Scan from results/review starts new scan
- [ ] Clicking Results from review returns to summary
- [ ] Clicking Complete from review skips to post-run summary
- [ ] Keyboard shortcuts work (Cmd+1, Cmd+Shift+R, etc.)
- [ ] Transitions don't break state (no orphaned data)
- [ ] Progress is preserved when going back and forth

## Visual Design

```
[Home] ─── [Scan] ─── [Results] ─── [Review] ─── [Complete]
  ○          ○          ●           ○            ○
                     (current)
```

- Current step: Filled circle, highlighted text, accent color
- Completed steps: Checkmark, normal opacity
- Available steps: Normal opacity, clickable
- Unavailable steps: Reduced opacity, not clickable

## Success Criteria

1. Users can always see their position in the workflow
2. Navigation between stages is intuitive and discoverable
3. No data loss when navigating backward
4. Keyboard power users have shortcuts
5. Visual design is consistent with existing UI
