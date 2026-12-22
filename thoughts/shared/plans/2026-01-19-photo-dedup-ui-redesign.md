# Photo Dedup UI Redesign Implementation Plan

## Overview

This plan replaces the existing Photo Dedup UI with a new SwiftUI-based implementation that follows the design specification package. The new UI implements a 7-stage onboarding → trust mode journey with 7 distinct screens, a state machine for navigation, and full keyboard shortcut support.

**Key Constraint**: The scan logic and delete functions (move to recycle bin) work and must not be changed. Only the UI layer is being replaced.

## Current State Analysis

### Existing UI Files (to be deprecated/removed)
- `Sources/PhotoDedupApp/PhotoDedupApp.swift` - Main entry point (will be modified)
- `Sources/PhotoDedupApp/Views/ContentView.swift` - NavigationSplitView-based (will be replaced)
- `Sources/PhotoDedupApp/Views/HomeView.swift` - Combined welcome/scan UI (will be replaced)
- `Sources/PhotoDedupApp/Views/SidebarView.swift` - Simple navigation (will be replaced)
- `Sources/PhotoDedupApp/Views/DuplicatesBrowserView.swift` - Duplicates browser (will be replaced)
- `Sources/PhotoDedupApp/Views/PhotoComparisonView.swift` - Photo comparison (will be replaced)
- `Sources/PhotoDedupApp/Views/BatchActionsBar.swift` - Batch actions (will be replaced)
- `Sources/PhotoDedupApp/Views/Components/PhaseLEDView.swift` - LED indicators (can be reused)
- `Sources/PhotoDedupApp/Views/Components/PhaseIndicatorRow.swift` - Phase row (can be reused)
- `Sources/PhotoDedupApp/ViewModels/AppViewModel.swift` - App state (will be replaced)
- `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift` - Scan state (will be partially reused)
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift` - Duplicates state (will be partially reused)

### Core Components (unchanged)
- `PhotoDedupCore/Models.swift` - Photo, DuplicateGroup, ScanProgress, etc.
- `PhotoDedupCore/DuplicateFinder.swift` - Scan logic
- `PhotoDedupCore/PhotoLibrary.swift` - Photos API interface
- `PhotoDedupCore/Database.swift` - Persistence

## Desired End State

A complete UI overhaul with:
1. 7 navigable screens matching `screens.yaml` specifications
2. State machine managing the onboarding → trust mode journey
3. Design tokens applied from `design_tokens.json`
4. All keyboard shortcuts from `events_and_triggers.json`
5. Trust Mode offer logic with behavior-based triggers
6. macOS-native patterns (NavigationSplitView, Toolbar, Inspector)
7. No "Delete" language during decision-making (Keep Left / Keep Right / Skip)

### Verification
- App compiles and runs
- All 7 screens render correctly
- Navigation between screens works
- Keyboard shortcuts function
- Trust Mode offer triggers appropriately
- Design tokens (colors, typography, spacing) are applied
- Acceptance criteria from `acceptance_criteria.md` are met

## What We're NOT Doing

- Changing scan logic in `DuplicateFinder`
- Changing delete functionality (move to Recently Deleted)
- Adding new core features
- Implementing Photos API changes
- Adding analytics/telemetry (optional per spec)
- Light mode support (dark mode first per spec)

## Journey State Machine

Based on `journey.md`, the user journey has these stages:

```
Stage 0 (First Launch) → Stage 1 (First Scan) → Stage 2 (Results Summary)
       ↓                       ↓                        ↓
       F0_Welcome              F1_ScanProgress          F2_ResultsSummary
                                                              ↓
                                                        Stage 3 (Review)
                                                              ↓
                                                        F3_DuplicateBrowser
                                                              ↓
                                                        Stage 4 (Trust Invitation)
                                                              ↓
                                                        F4_TrustOffer (modal)
                                                              ↓
                                                        Stage 5 (Trust Dashboard)
                                                              ↓
                                                        F5_TrustDashboard
                                                              ↓
                                                        Stage 6 (Repeat Use)
                                                              ↓
                                                        F6_PostRunSummary
```

### State Machine Transitions

```swift
enum JourneyStage: String, Codable {
    case welcome           // Stage 0: First launch
    case scanning          // Stage 1: Scan in progress
    case resultsSummary    // Stage 2: Scan complete, show results
    case reviewing         // Stage 3: Browsing duplicates
    case trustOffer        // Stage 4: Offering trust mode (modal)
    case trustDashboard    // Stage 5: Trust mode configuration
    case postRunSummary    // Stage 6: Cleanup complete
}
```

### Transition Guards
- `welcome → scanning`: User clicks "Continue" (scan types selected)
- `scanning → resultsSummary`: Scan completes
- `resultsSummary → reviewing`: User clicks "Browse Easy" or "Browse Similar"
- `reviewing → trustOffer`: Trust offer criteria met (see below)
- `trustOffer → trustDashboard`: User enables Trust Mode
- `trustOffer → reviewing`: User clicks "Not Now"
- `trustDashboard → postRunSummary`: User clicks "Run Cleanup"
- `trustDashboard → reviewing`: User clicks "Review First"
- `postRunSummary → scanning`: User clicks "Run Again"
- `postRunSummary → reviewing`: User clicks "Browse Results"

### Trust Mode Offer Triggers (from `events_and_triggers.json`)
Offer when ANY of these conditions are true:
- `reviewed_groups >= 10`
- `accepted_recommendation_rate >= 0.80` (current session)
- `sessions_with_scan >= 2` (within 7 days)

Suppress if:
- `user_dismissed_offer_times >= 2` (within 30 days)

## Navigation Graph

```
F0_Welcome ──────────────────────────────────────┐
     │                                           │
     └─[Continue]─→ F1_ScanProgress              │
                         │                       │
                         └─[scan.complete]─→ F2_ResultsSummary
                                                 │
                         ┌───────────────────────┼───────────────────────┐
                         │                       │                       │
                    [Browse Easy]          [Browse Similar]              │
                         │                       │                       │
                         └───────┬───────────────┘                       │
                                 ↓                                       │
                         F3_DuplicateBrowser ←───────────────────────────┤
                              │  │  │                                    │
              [trigger met]   │  │  │                                    │
                   ↓          │  │  │                                    │
             F4_TrustOffer    │  │  │                                    │
              (modal)         │  │  │                                    │
                 │            │  │  │                                    │
    [Enable]─────┴─[Not Now]  │  │  │                                    │
        ↓              │      │  │  │                                    │
F5_TrustDashboard ←────┘      │  │  │                                    │
        │                     │  │  │                                    │
   [Run Cleanup]──────────────│──│──│────────→ F6_PostRunSummary        │
        │                     │  │  │               │   │                │
   [Review First]─────────────┘  │  │          [Run Again]              │
                                 │  │               │                    │
                                 │  │               └────────────────────┘
                                 │  │
                                 │  └─[Browse Results]───────────────────┘
```

## Implementation Approach

### Phase 1: Design System Foundation
Create the token system and reusable components before building screens.

### Phase 2: State Machine & App Structure
Implement the journey state machine and new app entry point.

### Phase 3: Individual Screens
Build each screen following the spec, wiring to existing ViewModels where appropriate.

### Phase 4: Keyboard Shortcuts & Polish
Add all keyboard shortcuts and final polish.

### Phase 5: Deprecation & Cleanup
Remove old UI files and update entry points.

---

## Phase 1: Design System Foundation

### Overview
Establish the design token system and reusable component library that all screens will use.

### Changes Required

#### 1. Design Tokens
**File**: `Sources/PhotoDedupApp/DesignSystem/Tokens.swift`
**Changes**: Create new file with color, typography, spacing, radius, and shadow tokens from `design_tokens.json`

```swift
import SwiftUI

// MARK: - Design Tokens

/// Design tokens from design_tokens.json
/// Mode: dark (primary)
enum DesignTokens {

    // MARK: - Colors

    enum Colors {
        static let background = Color(hex: "#0F1115")
        static let surface = Color(hex: "#161A22")
        static let surfaceAlt = Color(hex: "#121620")
        static let divider = Color(hex: "#242B36")
        static let textPrimary = Color(hex: "#E8EBF0")
        static let textSecondary = Color(hex: "#9AA4B2")
        static let textTertiary = Color(hex: "#6B7586")
        static let accent = Color(hex: "#4C8DFF")
        static let accentHover = Color(hex: "#377BFF")
        static let focusRing = Color(hex: "#79A7FF")
        static let successMuted = Color(hex: "#3FA67A")
        static let warningMuted = Color(hex: "#C9A227")
        static let dangerMuted = Color(hex: "#C15858")
    }

    // MARK: - Typography

    enum Typography {
        static let family = "SF Pro"

        enum Size {
            static let title: CGFloat = 20
            static let section: CGFloat = 16
            static let body: CGFloat = 13
            static let meta: CGFloat = 11
        }

        enum Weight {
            static let regular: Font.Weight = .regular
            static let medium: Font.Weight = .medium
            static let semibold: Font.Weight = .semibold
        }

        enum LineHeight {
            static let title: CGFloat = 26
            static let section: CGFloat = 22
            static let body: CGFloat = 18
            static let meta: CGFloat = 14
        }
    }

    // MARK: - Spacing

    enum Spacing {
        static let grid: CGFloat = 8
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    // MARK: - Radius

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
    }
}

// MARK: - Color Extension

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
```

#### 2. Button Styles
**File**: `Sources/PhotoDedupApp/DesignSystem/ButtonStyles.swift`
**Changes**: Create button styles for primary, secondary, tertiary variants

```swift
import SwiftUI

// MARK: - Primary Button Style

struct PDPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: DesignTokens.Typography.Size.body, weight: .medium))
            .foregroundColor(isEnabled ? .white : DesignTokens.Colors.textTertiary)
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .fill(isEnabled ?
                        (configuration.isPressed ? DesignTokens.Colors.accentHover : DesignTokens.Colors.accent) :
                        DesignTokens.Colors.surface
                    )
            )
            .opacity(configuration.isPressed ? 0.9 : 1.0)
    }
}

// MARK: - Secondary Button Style

struct PDSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: DesignTokens.Typography.Size.body, weight: .medium))
            .foregroundColor(isEnabled ? DesignTokens.Colors.textPrimary : DesignTokens.Colors.textTertiary)
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .fill(DesignTokens.Colors.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .stroke(DesignTokens.Colors.divider, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.8 : 1.0)
    }
}

// MARK: - Tertiary Button Style

struct PDTertiaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: DesignTokens.Typography.Size.body, weight: .medium))
            .foregroundColor(isEnabled ? DesignTokens.Colors.textSecondary : DesignTokens.Colors.textTertiary)
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .background(Color.clear)
            .opacity(configuration.isPressed ? 0.6 : 1.0)
    }
}

// MARK: - Button Extensions

extension ButtonStyle where Self == PDPrimaryButtonStyle {
    static var pdPrimary: PDPrimaryButtonStyle { PDPrimaryButtonStyle() }
}

extension ButtonStyle where Self == PDSecondaryButtonStyle {
    static var pdSecondary: PDSecondaryButtonStyle { PDSecondaryButtonStyle() }
}

extension ButtonStyle where Self == PDTertiaryButtonStyle {
    static var pdTertiary: PDTertiaryButtonStyle { PDTertiaryButtonStyle() }
}
```

#### 3. Stat Card Component
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/StatCard.swift`
**Changes**: Create StatCard component per `components.json`

```swift
import SwiftUI

struct StatCard: View {
    let title: String
    let value: String
    var subtext: String? = nil
    var icon: String? = nil
    var ctaPrimary: (() -> Void)? = nil
    var ctaPrimaryLabel: String? = nil
    var ctaSecondary: (() -> Void)? = nil
    var ctaSecondaryLabel: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            // Title row
            HStack {
                if let icon = icon {
                    Image(systemName: icon)
                        .foregroundColor(DesignTokens.Colors.textSecondary)
                }
                Text(title)
                    .font(.system(size: DesignTokens.Typography.Size.meta))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }

            // Value
            Text(value)
                .font(.system(size: DesignTokens.Typography.Size.title, weight: .semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)

            // Subtext
            if let subtext = subtext {
                Text(subtext)
                    .font(.system(size: DesignTokens.Typography.Size.meta))
                    .foregroundColor(DesignTokens.Colors.textTertiary)
            }

            // CTAs
            if ctaPrimary != nil || ctaSecondary != nil {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    if let action = ctaPrimary, let label = ctaPrimaryLabel {
                        Button(label, action: action)
                            .buttonStyle(.pdPrimary)
                    }
                    if let action = ctaSecondary, let label = ctaSecondaryLabel {
                        Button(label, action: action)
                            .buttonStyle(.pdSecondary)
                    }
                }
                .padding(.top, DesignTokens.Spacing.xs)
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(DesignTokens.Colors.surface)
        )
    }
}
```

#### 4. Progress Stepper Component
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/ProgressStepper.swift`
**Changes**: Create ProgressStepper component for scan progress

```swift
import SwiftUI

struct ProgressStepper: View {
    let steps: [String]
    let activeStepIndex: Int
    var percentByStep: [Double]? = nil

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: DesignTokens.Spacing.md) {
                    // Step indicator
                    ZStack {
                        Circle()
                            .stroke(stepColor(for: index), lineWidth: 2)
                            .frame(width: 24, height: 24)

                        if index < activeStepIndex {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(DesignTokens.Colors.successMuted)
                        } else if index == activeStepIndex {
                            Circle()
                                .fill(DesignTokens.Colors.accent)
                                .frame(width: 10, height: 10)
                        }
                    }

                    // Step label
                    Text(step)
                        .font(.system(size: DesignTokens.Typography.Size.body))
                        .foregroundColor(index <= activeStepIndex ?
                            DesignTokens.Colors.textPrimary :
                            DesignTokens.Colors.textTertiary
                        )

                    Spacer()

                    // Progress percentage if available
                    if index == activeStepIndex,
                       let percents = percentByStep,
                       index < percents.count {
                        Text("\(Int(percents[index] * 100))%")
                            .font(.system(size: DesignTokens.Typography.Size.meta))
                            .foregroundColor(DesignTokens.Colors.textSecondary)
                            .monospacedDigit()
                    }
                }

                // Connector line (except for last step)
                if index < steps.count - 1 {
                    Rectangle()
                        .fill(index < activeStepIndex ?
                            DesignTokens.Colors.successMuted :
                            DesignTokens.Colors.divider
                        )
                        .frame(width: 2, height: 20)
                        .padding(.leading, 11)
                }
            }
        }
    }

    private func stepColor(for index: Int) -> Color {
        if index < activeStepIndex {
            return DesignTokens.Colors.successMuted
        } else if index == activeStepIndex {
            return DesignTokens.Colors.accent
        } else {
            return DesignTokens.Colors.divider
        }
    }
}
```

#### 5. Compare Canvas Component
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`
**Changes**: Create side-by-side comparison view

```swift
import SwiftUI
import AppKit

struct CompareCanvas: View {
    let leftImage: NSImage?
    let rightImage: NSImage?
    var recommendation: RecommendationSide? = nil
    var metaLeft: PhotoMetadata? = nil
    var metaRight: PhotoMetadata? = nil
    var onSelectLeft: (() -> Void)? = nil
    var onSelectRight: (() -> Void)? = nil

    enum RecommendationSide {
        case left, right
    }

    struct PhotoMetadata {
        let resolution: String
        let fileSize: String
        let date: String
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.lg) {
            // Left image
            photoPanel(
                image: leftImage,
                isRecommended: recommendation == .left,
                meta: metaLeft,
                shortcutHint: "1",
                onSelect: onSelectLeft
            )

            // Right image
            photoPanel(
                image: rightImage,
                isRecommended: recommendation == .right,
                meta: metaRight,
                shortcutHint: "2",
                onSelect: onSelectRight
            )
        }
        .padding(DesignTokens.Spacing.md)
    }

    @ViewBuilder
    private func photoPanel(
        image: NSImage?,
        isRecommended: Bool,
        meta: PhotoMetadata?,
        shortcutHint: String,
        onSelect: (() -> Void)?
    ) -> some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            // Image container
            ZStack(alignment: .topLeading) {
                if let image = image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Rectangle()
                        .fill(DesignTokens.Colors.surfaceAlt)
                        .overlay {
                            ProgressView()
                        }
                }

                // Recommendation badge
                if isRecommended {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                        Text("Recommended")
                    }
                    .font(.system(size: DesignTokens.Typography.Size.meta, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, DesignTokens.Spacing.xs)
                    .padding(.vertical, 4)
                    .background(DesignTokens.Colors.successMuted)
                    .clipShape(Capsule())
                    .padding(DesignTokens.Spacing.sm)
                }

                // Shortcut hint
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(shortcutHint)
                            .font(.system(size: DesignTokens.Typography.Size.meta, weight: .bold))
                            .foregroundColor(DesignTokens.Colors.textSecondary)
                            .frame(width: 24, height: 24)
                            .background(DesignTokens.Colors.surface.opacity(0.8))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .padding(DesignTokens.Spacing.sm)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignTokens.Colors.surfaceAlt)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                    .stroke(isRecommended ? DesignTokens.Colors.successMuted : DesignTokens.Colors.divider, lineWidth: isRecommended ? 2 : 1)
            )
            .onTapGesture {
                onSelect?()
            }

            // Metadata
            if let meta = meta {
                VStack(alignment: .leading, spacing: 4) {
                    metaRow(icon: "aspectratio", value: meta.resolution)
                    metaRow(icon: "doc", value: meta.fileSize)
                    metaRow(icon: "calendar", value: meta.date)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func metaRow(icon: String, value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: DesignTokens.Typography.Size.meta))
                .foregroundColor(DesignTokens.Colors.textTertiary)
                .frame(width: 14)
            Text(value)
                .font(.system(size: DesignTokens.Typography.Size.meta))
                .foregroundColor(DesignTokens.Colors.textSecondary)
        }
    }
}
```

#### 6. Inspector Component
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/InspectorPanel.swift`
**Changes**: Create inspector panel for "Why this recommendation?"

```swift
import SwiftUI

struct InspectorPanel: View {
    let sections: [InspectorSection]
    @Binding var isOpen: Bool

    struct InspectorSection: Identifiable {
        let id = UUID()
        let title: String
        let content: AnyView
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("Inspector")
                    .font(.system(size: DesignTokens.Typography.Size.section, weight: .semibold))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isOpen = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .foregroundColor(DesignTokens.Colors.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(DesignTokens.Spacing.md)
            .background(DesignTokens.Colors.surfaceAlt)

            Divider()
                .background(DesignTokens.Colors.divider)

            // Sections
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                            Text(section.title)
                                .font(.system(size: DesignTokens.Typography.Size.meta, weight: .medium))
                                .foregroundColor(DesignTokens.Colors.textTertiary)
                                .textCase(.uppercase)

                            section.content
                        }
                    }
                }
                .padding(DesignTokens.Spacing.md)
            }
        }
        .frame(width: 280)
        .background(DesignTokens.Colors.surface)
    }
}
```

#### 7. Rule Block Component
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/RuleBlock.swift`
**Changes**: Create RuleBlock for Trust Dashboard

```swift
import SwiftUI

struct RuleBlock: View {
    let title: String
    let items: [String]
    var isEditable: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(title)
                .font(.system(size: DesignTokens.Typography.Size.section, weight: .medium))
                .foregroundColor(DesignTokens.Colors.textPrimary)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                ForEach(items, id: \.self) { item in
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(DesignTokens.Colors.successMuted)
                            .font(.system(size: 14))

                        Text(item)
                            .font(.system(size: DesignTokens.Typography.Size.body))
                            .foregroundColor(DesignTokens.Colors.textSecondary)
                    }
                }
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(DesignTokens.Colors.surface)
        )
    }
}
```

### Success Criteria

#### Automated Verification:
- [ ] App compiles: `swift build -Xswiftc "-sdk" -Xswiftc "$(xcrun --sdk macosx --show-sdk-path)"`
- [ ] No SwiftUI preview crashes
- [ ] All component previews render

#### Manual Verification:
- [ ] Colors match `design_tokens.json` hex values
- [ ] Typography uses SF Pro system font
- [ ] Button styles look macOS-native (not iOS bright-blue)

---

## Phase 2: State Machine & App Structure

### Overview
Implement the journey state machine and new application structure.

### Changes Required

#### 1. Journey State Machine
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**: Create journey state machine with stages, transitions, and persistence

```swift
import Foundation
import Observation

// MARK: - Journey Stage

enum JourneyStage: String, Codable, CaseIterable {
    case welcome
    case scanning
    case resultsSummary
    case reviewing
    case trustOffer
    case trustDashboard
    case postRunSummary
}

// MARK: - Trust Mode Metrics

struct TrustModeMetrics: Codable {
    var reviewedGroups: Int = 0
    var totalDecisions: Int = 0
    var acceptedRecommendations: Int = 0
    var sessionsWithScan: [(date: Date, completed: Bool)] = []
    var offerDismissals: [(date: Date)] = []

    var acceptedRecommendationRate: Double {
        guard totalDecisions > 0 else { return 0 }
        return Double(acceptedRecommendations) / Double(totalDecisions)
    }

    var sessionsWithScanIn7Days: Int {
        let sevenDaysAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return sessionsWithScan.filter { $0.date > sevenDaysAgo && $0.completed }.count
    }

    var dismissalsIn30Days: Int {
        let thirtyDaysAgo = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        return offerDismissals.filter { $0.date > thirtyDaysAgo }.count
    }

    // Custom Codable for tuples
    enum CodingKeys: String, CodingKey {
        case reviewedGroups, totalDecisions, acceptedRecommendations
        case sessionsWithScanDates, sessionsWithScanCompleted
        case offerDismissalDates
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reviewedGroups = try container.decode(Int.self, forKey: .reviewedGroups)
        totalDecisions = try container.decode(Int.self, forKey: .totalDecisions)
        acceptedRecommendations = try container.decode(Int.self, forKey: .acceptedRecommendations)

        let dates = try container.decode([Date].self, forKey: .sessionsWithScanDates)
        let completed = try container.decode([Bool].self, forKey: .sessionsWithScanCompleted)
        sessionsWithScan = zip(dates, completed).map { ($0, $1) }

        let dismissalDates = try container.decode([Date].self, forKey: .offerDismissalDates)
        offerDismissals = dismissalDates.map { ($0) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(reviewedGroups, forKey: .reviewedGroups)
        try container.encode(totalDecisions, forKey: .totalDecisions)
        try container.encode(acceptedRecommendations, forKey: .acceptedRecommendations)
        try container.encode(sessionsWithScan.map { $0.date }, forKey: .sessionsWithScanDates)
        try container.encode(sessionsWithScan.map { $0.completed }, forKey: .sessionsWithScanCompleted)
        try container.encode(offerDismissals.map { $0.date }, forKey: .offerDismissalDates)
    }
}

// MARK: - Trust Mode Offer Config

struct TrustModeOfferConfig {
    // Offer when ANY of these are true
    static let reviewedGroupsThreshold = 10
    static let acceptedRateThreshold = 0.80
    static let sessionsWithScanThreshold = 2
    static let sessionsWindow = 7 // days

    // Suppress if
    static let maxDismissals = 2
    static let dismissalWindow = 30 // days
}

// MARK: - Journey State Manager

@MainActor
@Observable
final class JourneyStateManager {

    // MARK: - State

    private(set) var currentStage: JourneyStage = .welcome
    private(set) var metrics: TrustModeMetrics = TrustModeMetrics()
    private(set) var trustModeEnabled: Bool = false

    // Scan state
    var scanTypes: Set<ScanType> = [.easy, .similar]
    var currentCategory: DuplicateCategory? = nil

    // UI state
    var showTrustOfferSheet: Bool = false
    var sidebarVisible: Bool = true
    var inspectorVisible: Bool = false

    enum ScanType: String, Codable {
        case easy    // Exact matches
        case similar // Visual matches
    }

    enum DuplicateCategory: String {
        case easy
        case similar
    }

    // MARK: - Initialization

    init() {
        loadPersistedState()
    }

    // MARK: - Transitions

    func transition(to stage: JourneyStage) {
        guard canTransition(to: stage) else { return }
        currentStage = stage
        persistState()
    }

    private func canTransition(to stage: JourneyStage) -> Bool {
        switch (currentStage, stage) {
        case (.welcome, .scanning): return true
        case (.scanning, .resultsSummary): return true
        case (.resultsSummary, .reviewing): return true
        case (.reviewing, .trustOffer): return shouldOfferTrustMode
        case (.reviewing, .postRunSummary): return true
        case (.trustOffer, .trustDashboard): return true
        case (.trustOffer, .reviewing): return true
        case (.trustDashboard, .postRunSummary): return true
        case (.trustDashboard, .reviewing): return true
        case (.postRunSummary, .scanning): return true
        case (.postRunSummary, .reviewing): return true
        // Allow returning to welcome
        case (_, .welcome): return true
        default: return false
        }
    }

    // MARK: - Trust Mode Logic

    var shouldOfferTrustMode: Bool {
        // Don't offer if already enabled
        guard !trustModeEnabled else { return false }

        // Check suppression
        if metrics.dismissalsIn30Days >= TrustModeOfferConfig.maxDismissals {
            return false
        }

        // Check offer criteria (any one true)
        if metrics.reviewedGroups >= TrustModeOfferConfig.reviewedGroupsThreshold {
            return true
        }
        if metrics.acceptedRecommendationRate >= TrustModeOfferConfig.acceptedRateThreshold {
            return true
        }
        if metrics.sessionsWithScanIn7Days >= TrustModeOfferConfig.sessionsWithScanThreshold {
            return true
        }

        return false
    }

    func recordReview(acceptedRecommendation: Bool) {
        metrics.reviewedGroups += 1
        metrics.totalDecisions += 1
        if acceptedRecommendation {
            metrics.acceptedRecommendations += 1
        }
        persistState()

        // Check if should offer trust mode
        if shouldOfferTrustMode && currentStage == .reviewing {
            showTrustOfferSheet = true
        }
    }

    func recordScanSession(completed: Bool) {
        metrics.sessionsWithScan.append((Date(), completed))
        persistState()
    }

    func dismissTrustOffer() {
        metrics.offerDismissals.append((Date()))
        showTrustOfferSheet = false
        persistState()
    }

    func enableTrustMode() {
        trustModeEnabled = true
        showTrustOfferSheet = false
        transition(to: .trustDashboard)
    }

    // MARK: - Persistence

    private func persistState() {
        let state = PersistedJourneyState(
            stage: currentStage,
            metrics: metrics,
            trustModeEnabled: trustModeEnabled
        )
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: "journeyState")
        }
    }

    private func loadPersistedState() {
        guard let data = UserDefaults.standard.data(forKey: "journeyState"),
              let state = try? JSONDecoder().decode(PersistedJourneyState.self, from: data) else {
            return
        }
        currentStage = state.stage
        metrics = state.metrics
        trustModeEnabled = state.trustModeEnabled
    }

    private struct PersistedJourneyState: Codable {
        let stage: JourneyStage
        let metrics: TrustModeMetrics
        let trustModeEnabled: Bool
    }
}
```

#### 2. App State
**File**: `Sources/PhotoDedupApp/State/AppState.swift`
**Changes**: Create unified app state combining journey, scan, and duplicates state

```swift
import Foundation
import Observation
import PhotoDedupCore

// MARK: - App State

@MainActor
@Observable
final class AppState {

    // MARK: - State Managers

    let journey: JourneyStateManager
    private(set) var scanState: ScanState
    private(set) var duplicatesState: DuplicatesState

    // MARK: - Initialization

    init() {
        self.journey = JourneyStateManager()
        self.scanState = ScanState()
        self.duplicatesState = DuplicatesState()
    }

    // MARK: - Convenience Accessors

    var currentStage: JourneyStage { journey.currentStage }
    var isScanning: Bool { scanState.isScanning }
    var scanProgress: ScanProgress? { scanState.progress }
    var lastScanResult: ScanResult? { scanState.lastResult }
    var duplicateGroups: [GroupInfo] { duplicatesState.groups }
}

// MARK: - Scan State

@Observable
final class ScanState {
    var isScanning: Bool = false
    var progress: ScanProgress?
    var lastResult: ScanResult?
    var error: Error?

    // Configuration
    var mode: DetectionMode = .full
    var threshold: Float = 0.95
    var freshScan: Bool = false

    // Computed
    var easyCount: Int {
        lastResult?.duplicateGroupCount ?? 0
    }

    var similarCount: Int {
        // This would need to be tracked separately in actual implementation
        0
    }
}

// MARK: - Duplicates State

@Observable
final class DuplicatesState {
    var groups: [GroupInfo] = []
    var selectedGroupId: Int64?
    var selectedPhotoId: String?
    var isLoading: Bool = false
    var error: Error?

    var selectedGroup: GroupInfo? {
        guard let id = selectedGroupId else { return nil }
        return groups.first { $0.id == id }
    }

    var easyGroups: [GroupInfo] {
        groups.filter { $0.group.mode == .exact }
    }

    var similarGroups: [GroupInfo] {
        groups.filter { $0.group.mode == .full }
    }
}
```

#### 3. Root View
**File**: `Sources/PhotoDedupApp/Views/RootView.swift`
**Changes**: Create new root view that routes based on journey stage

```swift
import SwiftUI

struct RootView: View {
    @State private var appState = AppState()

    var body: some View {
        Group {
            switch appState.currentStage {
            case .welcome:
                WelcomeView()

            case .scanning:
                ScanProgressView()

            case .resultsSummary:
                ResultsSummaryView()

            case .reviewing:
                DuplicateBrowserView()

            case .trustOffer:
                // Trust offer is a sheet, shown over reviewing
                DuplicateBrowserView()

            case .trustDashboard:
                TrustDashboardView()

            case .postRunSummary:
                PostRunSummaryView()
            }
        }
        .environment(appState)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $appState.journey.showTrustOfferSheet) {
            TrustOfferView()
                .environment(appState)
        }
    }
}
```

### Success Criteria

#### Automated Verification:
- [ ] App compiles
- [ ] State machine transitions work correctly
- [ ] State persists across app launches

#### Manual Verification:
- [ ] Navigation between stages works
- [ ] Trust mode offer appears at correct times
- [ ] State is maintained when navigating back

---

## Phase 3: Individual Screens

### Overview
Implement each of the 7 screens following the specifications in `screens.yaml`.

### Changes Required

#### 1. F0_Welcome View
**File**: `Sources/PhotoDedupApp/Views/Screens/WelcomeView.swift`
**Changes**: Create Welcome screen with scan type selection

```swift
import SwiftUI

struct WelcomeView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Spacer()

            // Header region
            VStack(spacing: DesignTokens.Spacing.md) {
                Text("Photo Dedup")
                    .font(.system(size: DesignTokens.Typography.Size.title, weight: .semibold))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                Text("Clean up duplicate photos — safely")
                    .font(.system(size: DesignTokens.Typography.Size.section))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                // Bullet points
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                    bulletPoint("Never deletes originals")
                    bulletPoint("Undo is supported")
                    bulletPoint("You stay in control")
                }
                .padding(.top, DesignTokens.Spacing.md)
            }

            // Choices region
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                Text("What to scan for:")
                    .font(.system(size: DesignTokens.Typography.Size.body))
                    .foregroundColor(DesignTokens.Colors.textSecondary)

                scanTypeToggle(
                    "Easy duplicates (exact matches)",
                    type: .easy
                )

                scanTypeToggle(
                    "Similar photos (visual match)",
                    type: .similar
                )
            }
            .padding(DesignTokens.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                    .fill(DesignTokens.Colors.surface)
            )

            Spacer()

            // Footer region
            Button("Continue") {
                appState.journey.transition(to: .scanning)
            }
            .buttonStyle(.pdPrimary)
            .disabled(appState.journey.scanTypes.isEmpty)
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(minWidth: 600, minHeight: 400)
        .background(DesignTokens.Colors.background)
    }

    @ViewBuilder
    private func bulletPoint(_ text: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(DesignTokens.Colors.successMuted)
                .font(.system(size: 14))
            Text(text)
                .font(.system(size: DesignTokens.Typography.Size.body))
                .foregroundColor(DesignTokens.Colors.textSecondary)
        }
    }

    @ViewBuilder
    private func scanTypeToggle(_ label: String, type: JourneyStateManager.ScanType) -> some View {
        @Bindable var journey = appState.journey

        Toggle(isOn: Binding(
            get: { journey.scanTypes.contains(type) },
            set: { isOn in
                if isOn {
                    journey.scanTypes.insert(type)
                } else {
                    journey.scanTypes.remove(type)
                }
            }
        )) {
            Text(label)
                .font(.system(size: DesignTokens.Typography.Size.body))
                .foregroundColor(DesignTokens.Colors.textPrimary)
        }
        .toggleStyle(.checkbox)
    }
}
```

#### 2. F1_ScanProgress View
**File**: `Sources/PhotoDedupApp/Views/Screens/ScanProgressView.swift`
**Changes**: Create scan progress screen with stepper

```swift
import SwiftUI
import PhotoDedupCore

struct ScanProgressView: View {
    @Environment(AppState.self) private var appState
    @State private var scanViewModel = ScanViewModel()

    private let steps = [
        "Preparing photos",
        "Analyzing visual similarity",
        "Grouping duplicates"
    ]

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Spacer()

            // Title
            Text("Scanning your library")
                .font(.system(size: DesignTokens.Typography.Size.section, weight: .semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)

            // Progress Stepper
            ProgressStepper(
                steps: steps,
                activeStepIndex: currentStepIndex,
                percentByStep: stepPercentages
            )
            .frame(maxWidth: 400)

            // Helper text
            Text("This may take a few minutes.")
                .font(.system(size: DesignTokens.Typography.Size.body))
                .foregroundColor(DesignTokens.Colors.textSecondary)

            Spacer()

            // Cancel button
            Button("Cancel") {
                scanViewModel.cancelScan()
                appState.journey.transition(to: .welcome)
            }
            .buttonStyle(.pdTertiary)
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(minWidth: 700, minHeight: 500)
        .background(DesignTokens.Colors.background)
        .task {
            await startScan()
        }
    }

    private var currentStepIndex: Int {
        guard let phase = scanViewModel.progress?.phase else { return 0 }
        switch phase {
        case .preparing: return 0
        case .hashing, .embedding: return 1
        case .grouping: return 2
        case .complete: return 3
        }
    }

    private var stepPercentages: [Double] {
        guard let progress = scanViewModel.progress else {
            return [0, 0, 0]
        }

        switch progress.phase {
        case .preparing:
            return [progress.progress, 0, 0]
        case .hashing, .embedding:
            return [1.0, progress.progress, 0]
        case .grouping:
            return [1.0, 1.0, progress.progress]
        case .complete:
            return [1.0, 1.0, 1.0]
        }
    }

    private func startScan() async {
        scanViewModel.mode = appState.journey.scanTypes.contains(.similar) ? .full : .exact
        scanViewModel.onScanComplete = { result in
            appState.scanState.lastResult = result
            appState.journey.recordScanSession(completed: true)
            appState.journey.transition(to: .resultsSummary)
        }
        await scanViewModel.startScan()
    }
}
```

#### 3. F2_ResultsSummary View
**File**: `Sources/PhotoDedupApp/Views/Screens/ResultsSummaryView.swift`
**Changes**: Create results summary screen with stat cards

```swift
import SwiftUI

struct ResultsSummaryView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Spacer()

            // Header
            VStack(spacing: DesignTokens.Spacing.sm) {
                Text("Scan Complete")
                    .font(.system(size: DesignTokens.Typography.Size.section, weight: .semibold))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                Text("Nothing is deleted yet.")
                    .font(.system(size: DesignTokens.Typography.Size.body))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
            }

            // Stats
            HStack(spacing: DesignTokens.Spacing.lg) {
                StatCard(
                    title: "Easy duplicates",
                    value: "\(easyCount) photos",
                    ctaPrimary: { browseCategory(.easy) },
                    ctaPrimaryLabel: "Browse Easy"
                )

                StatCard(
                    title: "Similar photos",
                    value: "\(similarCount) groups",
                    ctaSecondary: { browseCategory(.similar) },
                    ctaSecondaryLabel: "Browse Similar"
                )
            }
            .frame(maxWidth: 600)

            Spacer()
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(minWidth: 800, minHeight: 500)
        .background(DesignTokens.Colors.background)
    }

    private var easyCount: Int {
        appState.duplicatesState.easyGroups.flatMap { $0.photos }.count
    }

    private var similarCount: Int {
        appState.duplicatesState.similarGroups.count
    }

    private func browseCategory(_ category: JourneyStateManager.DuplicateCategory) {
        appState.journey.currentCategory = category
        appState.journey.transition(to: .reviewing)
    }
}
```

#### 4. F3_DuplicateBrowser View
**File**: `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift`
**Changes**: Create main browser with NavigationSplitView and optional inspector

```swift
import SwiftUI

struct DuplicateBrowserView: View {
    @Environment(AppState.self) private var appState
    @State private var searchText = ""

    var body: some View {
        NavigationSplitView(columnVisibility: sidebarBinding) {
            // Sidebar
            browserSidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 350)
        } detail: {
            // Main content + optional inspector
            HStack(spacing: 0) {
                compareView
                    .frame(maxWidth: .infinity)

                if appState.journey.inspectorVisible {
                    Divider()
                    inspectorView
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .navigationTitle(navigationTitle)
        .toolbar {
            toolbarContent
        }
        .searchable(text: $searchText, prompt: "Search groups…")
        .background(DesignTokens.Colors.background)
        // Keyboard shortcuts
        .onKeyPress(.leftArrow) { handleKeyLeft() }
        .onKeyPress(.rightArrow) { handleKeyRight() }
        .onKeyPress(.upArrow) { handleKeyUp() }
        .onKeyPress(.downArrow) { handleKeyDown() }
        .onKeyPress(.return) { handleKeyEnter() }
        .onKeyPress(.space) { handleKeySpace() }
        .onKeyPress("1") { handleKey1() }
        .onKeyPress("2") { handleKey2() }
        .onKeyPress("s") { handleKeyS() }
    }

    private var sidebarBinding: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { appState.journey.sidebarVisible ? .all : .detailOnly },
            set: { appState.journey.sidebarVisible = ($0 != .detailOnly) }
        )
    }

    private var navigationTitle: String {
        switch appState.journey.currentCategory {
        case .easy: return "Easy Duplicates"
        case .similar: return "Similar Photos"
        case .none: return "Duplicates"
        }
    }

    // MARK: - Sidebar

    @ViewBuilder
    private var browserSidebar: some View {
        List(selection: selectedGroupBinding) {
            // Category list
            Section("Categories") {
                categoryRow("Easy", count: appState.duplicatesState.easyGroups.count, category: .easy)
                categoryRow("Similar", count: appState.duplicatesState.similarGroups.count, category: .similar)
            }

            // Group list
            Section("Groups") {
                ForEach(filteredGroups) { group in
                    groupRow(group)
                        .tag(group.id)
                }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private func categoryRow(_ name: String, count: Int, category: JourneyStateManager.DuplicateCategory) -> some View {
        Button {
            appState.journey.currentCategory = category
        } label: {
            HStack {
                Text(name)
                Spacer()
                Text("\(count)")
                    .foregroundColor(DesignTokens.Colors.textTertiary)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func groupRow(_ group: GroupInfo) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            // Thumbnail placeholder
            RoundedRectangle(cornerRadius: 4)
                .fill(DesignTokens.Colors.surfaceAlt)
                .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text("Group \(group.id)")
                    .font(.system(size: DesignTokens.Typography.Size.body))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                HStack(spacing: 4) {
                    Text("\(group.photos.count) items")
                        .font(.system(size: DesignTokens.Typography.Size.meta))
                        .foregroundColor(DesignTokens.Colors.textTertiary)

                    if group.isReviewed {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(DesignTokens.Colors.successMuted)
                            .font(.system(size: 10))
                    }
                }
            }
        }
    }

    private var selectedGroupBinding: Binding<Int64?> {
        Binding(
            get: { appState.duplicatesState.selectedGroupId },
            set: { appState.duplicatesState.selectedGroupId = $0 }
        )
    }

    private var filteredGroups: [GroupInfo] {
        let groups: [GroupInfo]
        switch appState.journey.currentCategory {
        case .easy:
            groups = appState.duplicatesState.easyGroups
        case .similar:
            groups = appState.duplicatesState.similarGroups
        case .none:
            groups = appState.duplicatesState.groups
        }

        if searchText.isEmpty {
            return groups
        }
        return groups.filter { group in
            "Group \(group.id)".localizedCaseInsensitiveContains(searchText)
        }
    }

    // MARK: - Compare View

    @ViewBuilder
    private var compareView: some View {
        if let group = appState.duplicatesState.selectedGroup {
            VStack(spacing: 0) {
                // Group header
                HStack {
                    Text("Group \(group.id) · \(group.group.mode == .exact ? "Easy" : "Similar") · \(group.photos.count) items")
                        .font(.system(size: DesignTokens.Typography.Size.section, weight: .medium))
                        .foregroundColor(DesignTokens.Colors.textPrimary)

                    Spacer()
                }
                .padding(DesignTokens.Spacing.md)
                .background(DesignTokens.Colors.surfaceAlt)

                // Compare canvas
                if group.photos.count >= 2 {
                    CompareCanvas(
                        leftImage: nil, // Would load from photo library
                        rightImage: nil,
                        recommendation: .left,
                        metaLeft: metadataForPhoto(group.photos[0]),
                        metaRight: metadataForPhoto(group.photos[1]),
                        onSelectLeft: { keepLeft() },
                        onSelectRight: { keepRight() }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Decision bar
                decisionBar

                // Why link
                Button {
                    withAnimation {
                        appState.journey.inspectorVisible.toggle()
                    }
                } label: {
                    Text("Why this recommendation?")
                        .font(.system(size: DesignTokens.Typography.Size.meta))
                        .foregroundColor(DesignTokens.Colors.accent)
                }
                .buttonStyle(.plain)
                .padding(.bottom, DesignTokens.Spacing.md)
            }
        } else {
            ContentUnavailableView(
                "Select a Group",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Select a duplicate group from the sidebar to review it.")
            )
        }
    }

    @ViewBuilder
    private var decisionBar: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            Button {
                keepLeft()
            } label: {
                HStack {
                    Text("Keep Left")
                    Text("1")
                        .font(.system(size: DesignTokens.Typography.Size.meta))
                        .foregroundColor(DesignTokens.Colors.textTertiary)
                }
            }
            .buttonStyle(.pdPrimary)

            Button {
                keepRight()
            } label: {
                HStack {
                    Text("Keep Right")
                    Text("2")
                        .font(.system(size: DesignTokens.Typography.Size.meta))
                        .foregroundColor(DesignTokens.Colors.textTertiary)
                }
            }
            .buttonStyle(.pdSecondary)

            Button {
                skip()
            } label: {
                HStack {
                    Text("Skip")
                    Text("S")
                        .font(.system(size: DesignTokens.Typography.Size.meta))
                        .foregroundColor(DesignTokens.Colors.textTertiary)
                }
            }
            .buttonStyle(.pdTertiary)
        }
        .padding(DesignTokens.Spacing.md)
    }

    // MARK: - Inspector

    @ViewBuilder
    private var inspectorView: some View {
        InspectorPanel(
            sections: [
                .init(title: "Recommendation", content: AnyView(
                    Text("Keep left: Higher resolution")
                        .font(.system(size: DesignTokens.Typography.Size.body))
                        .foregroundColor(DesignTokens.Colors.textPrimary)
                )),
                .init(title: "Resolution", content: AnyView(
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Left: 4032 x 3024")
                        Text("Right: 3024 x 3024")
                    }
                    .font(.system(size: DesignTokens.Typography.Size.body))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
                )),
                .init(title: "Date", content: AnyView(
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Left: Jan 15, 2024")
                        Text("Right: Jan 16, 2024")
                    }
                    .font(.system(size: DesignTokens.Typography.Size.body))
                    .foregroundColor(DesignTokens.Colors.textSecondary)
                ))
            ],
            isOpen: $appState.journey.inspectorVisible
        )
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation {
                    appState.journey.sidebarVisible.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
            }
            .keyboardShortcut("l", modifiers: .command)
            .help("Toggle Sidebar (⌘L)")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation {
                    appState.journey.inspectorVisible.toggle()
                }
            } label: {
                Image(systemName: "sidebar.right")
            }
            .keyboardShortcut("i", modifiers: .command)
            .help("Toggle Inspector (⌘I)")
        }
    }

    // MARK: - Actions

    private func metadataForPhoto(_ photo: PhotoInfo) -> CompareCanvas.PhotoMetadata {
        CompareCanvas.PhotoMetadata(
            resolution: photo.resolution,
            fileSize: photo.formattedFileSize,
            date: photo.formattedDate
        )
    }

    private func keepLeft() {
        guard let group = appState.duplicatesState.selectedGroup,
              let firstPhoto = group.photos.first else { return }

        // Record as accepting recommendation (assuming left is recommended)
        appState.journey.recordReview(acceptedRecommendation: true)
        moveToNextGroup()
    }

    private func keepRight() {
        guard let group = appState.duplicatesState.selectedGroup,
              group.photos.count >= 2 else { return }

        // Record as not accepting recommendation
        appState.journey.recordReview(acceptedRecommendation: false)
        moveToNextGroup()
    }

    private func skip() {
        moveToNextGroup()
    }

    private func moveToNextGroup() {
        // Move to next group in filtered list
        guard let currentId = appState.duplicatesState.selectedGroupId,
              let currentIndex = filteredGroups.firstIndex(where: { $0.id == currentId }),
              currentIndex + 1 < filteredGroups.count else {
            return
        }
        appState.duplicatesState.selectedGroupId = filteredGroups[currentIndex + 1].id
    }

    // MARK: - Keyboard Handlers

    private func handleKeyLeft() -> KeyPress.Result {
        // Swap focus to left image
        return .handled
    }

    private func handleKeyRight() -> KeyPress.Result {
        // Swap focus to right image
        return .handled
    }

    private func handleKeyUp() -> KeyPress.Result {
        // Move to previous group
        guard let currentId = appState.duplicatesState.selectedGroupId,
              let currentIndex = filteredGroups.firstIndex(where: { $0.id == currentId }),
              currentIndex > 0 else {
            return .ignored
        }
        appState.duplicatesState.selectedGroupId = filteredGroups[currentIndex - 1].id
        return .handled
    }

    private func handleKeyDown() -> KeyPress.Result {
        // Move to next group
        guard let currentId = appState.duplicatesState.selectedGroupId,
              let currentIndex = filteredGroups.firstIndex(where: { $0.id == currentId }),
              currentIndex + 1 < filteredGroups.count else {
            return .ignored
        }
        appState.duplicatesState.selectedGroupId = filteredGroups[currentIndex + 1].id
        return .handled
    }

    private func handleKeyEnter() -> KeyPress.Result {
        // Open selected group
        return .handled
    }

    private func handleKeySpace() -> KeyPress.Result {
        // Quick preview
        return .handled
    }

    private func handleKey1() -> KeyPress.Result {
        keepLeft()
        return .handled
    }

    private func handleKey2() -> KeyPress.Result {
        keepRight()
        return .handled
    }

    private func handleKeyS() -> KeyPress.Result {
        skip()
        return .handled
    }
}
```

#### 5. F4_TrustOffer View (Modal)
**File**: `Sources/PhotoDedupApp/Views/Screens/TrustOfferView.swift`
**Changes**: Create Trust Mode offer modal sheet

```swift
import SwiftUI

struct TrustOfferView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            // Title
            Text("Want to speed things up next time?")
                .font(.system(size: DesignTokens.Typography.Size.section, weight: .semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)
                .multilineTextAlignment(.center)

            // Body
            Text("Trust Mode can automatically remove exact duplicates and apply the same choices you've made.")
                .font(.system(size: DesignTokens.Typography.Size.body))
                .foregroundColor(DesignTokens.Colors.textSecondary)
                .multilineTextAlignment(.center)

            // Bullets
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                bulletPoint("Removes exact duplicates")
                bulletPoint("Keeps the best photo")
                bulletPoint("Review or undo anytime")
            }
            .padding(DesignTokens.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                    .fill(DesignTokens.Colors.surface)
            )

            // CTAs
            HStack(spacing: DesignTokens.Spacing.md) {
                Button("Enable Trust Mode") {
                    appState.journey.enableTrustMode()
                    dismiss()
                }
                .buttonStyle(.pdPrimary)

                Button("Not Now") {
                    appState.journey.dismissTrustOffer()
                    dismiss()
                }
                .buttonStyle(.pdSecondary)
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(width: 500, height: 400)
        .background(DesignTokens.Colors.background)
    }

    @ViewBuilder
    private func bulletPoint(_ text: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(DesignTokens.Colors.successMuted)
                .font(.system(size: 14))
            Text(text)
                .font(.system(size: DesignTokens.Typography.Size.body))
                .foregroundColor(DesignTokens.Colors.textSecondary)
        }
    }
}
```

#### 6. F5_TrustDashboard View
**File**: `Sources/PhotoDedupApp/Views/Screens/TrustDashboardView.swift`
**Changes**: Create Trust Mode dashboard with rule blocks

```swift
import SwiftUI

struct TrustDashboardView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.Spacing.xl) {
                // Title
                Text("Trust Mode")
                    .font(.system(size: DesignTokens.Typography.Size.section, weight: .semibold))
                    .foregroundColor(DesignTokens.Colors.textPrimary)

                // Rule blocks
                VStack(spacing: DesignTokens.Spacing.lg) {
                    RuleBlock(
                        title: "Automatic actions",
                        items: [
                            "Exact duplicates",
                            "Similar photos above 95% similarity"
                        ]
                    )

                    RuleBlock(
                        title: "Always keep",
                        items: [
                            "Highest resolution",
                            "Oldest original",
                            "Favorites & edited photos"
                        ]
                    )

                    RuleBlock(
                        title: "Safety",
                        items: [
                            "Undo supported",
                            "Review anytime"
                        ]
                    )
                }
                .frame(maxWidth: 600)

                // CTAs
                HStack(spacing: DesignTokens.Spacing.md) {
                    Button("Run Cleanup") {
                        // Execute cleanup and transition
                        appState.journey.transition(to: .postRunSummary)
                    }
                    .buttonStyle(.pdPrimary)

                    Button("Review First") {
                        appState.journey.transition(to: .reviewing)
                    }
                    .buttonStyle(.pdSecondary)
                }
            }
            .padding(DesignTokens.Spacing.xl)
        }
        .frame(minWidth: 700, minHeight: 500)
        .background(DesignTokens.Colors.background)
    }
}
```

#### 7. F6_PostRunSummary View
**File**: `Sources/PhotoDedupApp/Views/Screens/PostRunSummaryView.swift`
**Changes**: Create post-cleanup summary screen

```swift
import SwiftUI

struct PostRunSummaryView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Spacer()

            // Title
            Text("Cleanup Complete")
                .font(.system(size: DesignTokens.Typography.Size.section, weight: .semibold))
                .foregroundColor(DesignTokens.Colors.textPrimary)

            // Stats
            StatCard(
                title: "Removed",
                value: "388 items",
                subtext: "Moved to Recently Deleted",
                icon: "trash"
            )
            .frame(maxWidth: 300)

            // Undo button
            Button("Undo Last Run") {
                // Undo action
            }
            .buttonStyle(.pdSecondary)

            Spacer()

            // Primary actions
            HStack(spacing: DesignTokens.Spacing.md) {
                Button("Run Again") {
                    appState.journey.transition(to: .scanning)
                }
                .buttonStyle(.pdPrimary)

                Button("Browse Results") {
                    appState.journey.transition(to: .reviewing)
                }
                .buttonStyle(.pdSecondary)
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(minWidth: 700, minHeight: 500)
        .background(DesignTokens.Colors.background)
    }
}
```

### Success Criteria

#### Automated Verification:
- [ ] All screens compile
- [ ] SwiftUI previews render
- [ ] Navigation between screens works

#### Manual Verification:
- [ ] Each screen matches `screens.yaml` spec
- [ ] Components render correctly
- [ ] Microcopy matches `copy.md`
- [ ] Visual hierarchy is correct (1 primary CTA per screen)

---

## Phase 4: Keyboard Shortcuts & Polish

### Overview
Implement all keyboard shortcuts and add final polish.

### Changes Required

#### 1. Global Keyboard Commands
**File**: `Sources/PhotoDedupApp/Commands/KeyboardCommands.swift`
**Changes**: Add menu commands with keyboard shortcuts

```swift
import SwiftUI

struct PhotoDedupCommands: Commands {
    @FocusedBinding(\.appState) var appState

    var body: some Commands {
        // View menu
        CommandGroup(after: .sidebar) {
            Button("Toggle Sidebar") {
                appState?.journey.sidebarVisible.toggle()
            }
            .keyboardShortcut("l", modifiers: .command)

            Button("Toggle Inspector") {
                appState?.journey.inspectorVisible.toggle()
            }
            .keyboardShortcut("i", modifiers: .command)
        }

        // Find menu
        CommandGroup(replacing: .textEditing) {
            Button("Find...") {
                // Focus search field
            }
            .keyboardShortcut("f", modifiers: .command)
        }
    }
}

// Focus key for app state
struct AppStateFocusKey: FocusedValueKey {
    typealias Value = Binding<AppState>
}

extension FocusedValues {
    var appState: Binding<AppState>? {
        get { self[AppStateFocusKey.self] }
        set { self[AppStateFocusKey.self] = newValue }
    }
}
```

#### 2. Update PhotoDedupApp Entry Point
**File**: `Sources/PhotoDedupApp/PhotoDedupApp.swift`
**Changes**: Update to use new RootView and commands

```swift
import SwiftUI
import PhotoDedupCore

@main
struct PhotoDedupApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(
                    minWidth: 900,
                    minHeight: 600
                )
        }
        .windowStyle(.automatic)
        .windowResizability(.contentMinSize)
        .commands {
            PhotoDedupCommands()

            CommandGroup(replacing: .appInfo) {
                Button("About Photo Dedup") {
                    NSApplication.shared.orderFrontStandardAboutPanel(
                        options: [
                            .applicationName: "Photo Dedup",
                            .applicationVersion: PhotoDedupCore.version,
                            .credits: NSAttributedString(
                                string: "Find and remove duplicate photos from your library."
                            )
                        ]
                    )
                }
            }
        }
        .defaultSize(width: 1200, height: 800)
    }
}
```

### Success Criteria

#### Automated Verification:
- [ ] App compiles with new entry point
- [ ] Menu commands appear correctly

#### Manual Verification:
- [ ] Cmd+F focuses search
- [ ] Cmd+L toggles sidebar
- [ ] Cmd+I toggles inspector
- [ ] Arrow keys navigate groups
- [ ] Enter opens group
- [ ] Space triggers quick preview
- [ ] 1/2/S keys work for decisions

---

## Phase 5: Deprecation & Cleanup

### Overview
Remove old UI files and ensure clean integration.

### Changes Required

#### 1. Files to Delete
Remove these files completely:
- `Sources/PhotoDedupApp/Views/ContentView.swift`
- `Sources/PhotoDedupApp/Views/HomeView.swift`
- `Sources/PhotoDedupApp/Views/SidebarView.swift`
- `Sources/PhotoDedupApp/Views/DuplicatesBrowserView.swift`
- `Sources/PhotoDedupApp/Views/PhotoComparisonView.swift`
- `Sources/PhotoDedupApp/Views/BatchActionsBar.swift`
- `Sources/PhotoDedupApp/ViewModels/AppViewModel.swift`

#### 2. Files to Keep (Reused)
These files can be kept or adapted:
- `Sources/PhotoDedupApp/Views/Components/PhaseLEDView.swift` - Keep as-is
- `Sources/PhotoDedupApp/Views/Components/PhaseIndicatorRow.swift` - Keep as-is
- `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift` - Keep, used by new UI
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift` - Adapt for new state

#### 3. New File Structure
```
Sources/PhotoDedupApp/
├── PhotoDedupApp.swift (modified)
├── DesignSystem/
│   ├── Tokens.swift
│   ├── ButtonStyles.swift
│   └── Components/
│       ├── StatCard.swift
│       ├── ProgressStepper.swift
│       ├── CompareCanvas.swift
│       ├── InspectorPanel.swift
│       └── RuleBlock.swift
├── State/
│   ├── AppState.swift
│   └── JourneyState.swift
├── Views/
│   ├── RootView.swift
│   ├── Screens/
│   │   ├── WelcomeView.swift
│   │   ├── ScanProgressView.swift
│   │   ├── ResultsSummaryView.swift
│   │   ├── DuplicateBrowserView.swift
│   │   ├── TrustOfferView.swift
│   │   ├── TrustDashboardView.swift
│   │   └── PostRunSummaryView.swift
│   └── Components/
│       ├── PhaseLEDView.swift (kept)
│       └── PhaseIndicatorRow.swift (kept)
├── ViewModels/
│   ├── ScanViewModel.swift (kept)
│   └── DuplicatesViewModel.swift (adapted)
└── Commands/
    └── KeyboardCommands.swift
```

### Success Criteria

#### Automated Verification:
- [ ] App compiles after cleanup
- [ ] All tests pass
- [ ] No references to deleted files

#### Manual Verification:
- [ ] App launches and shows Welcome screen
- [ ] Full journey flow works
- [ ] No visual regressions

---

## Testing Strategy

### Unit Tests
- JourneyStateManager transitions
- Trust mode offer trigger logic
- Trust mode suppression rules

### Integration Tests
- Navigation flow through all screens
- Keyboard shortcut handling
- State persistence

### Manual Testing Steps
1. Fresh launch shows Welcome screen
2. Select scan types and continue to Scan Progress
3. Wait for scan to complete, see Results Summary
4. Browse Easy → opens Duplicate Browser
5. Use 1/2/S keys to make decisions
6. After 10 decisions, Trust Offer appears
7. Enable Trust Mode → Trust Dashboard
8. Run Cleanup → Post Run Summary
9. Close and reopen app, state persists

---

## Migration Notes

### Entry Point Change
The new root view is `RootView` instead of `ContentView`. Update `PhotoDedupApp.swift` to use:
```swift
WindowGroup {
    RootView()
}
```

### State Migration
The old `AppViewModel`, `ScanViewModel`, and `DuplicatesViewModel` pattern is replaced with:
- `AppState` - Unified state container
- `JourneyStateManager` - Journey stage and trust mode
- `ScanState` - Scan progress (embedded in AppState)
- `DuplicatesState` - Duplicates browsing (embedded in AppState)

Existing `ScanViewModel` can be kept for scan execution logic but should report to `AppState`.

### Data Compatibility
- Database schema unchanged
- User preferences (journey state) stored in UserDefaults
- Photo library access unchanged

---

## References

- Design spec: `thoughts/shared/UX/screens.yaml`
- Design tokens: `thoughts/shared/UX/design_tokens.json`
- Components: `thoughts/shared/UX/components.json`
- Journey flow: `thoughts/shared/UX/journey.md`
- Triggers: `thoughts/shared/UX/events_and_triggers.json`
- Copy: `thoughts/shared/UX/copy.md`
- Acceptance criteria: `thoughts/shared/UX/acceptance_criteria.md`
