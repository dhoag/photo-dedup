# Multi-Select Review Screen Design

**Date**: 2026-01-24
**Status**: Approved
**Author**: Claude (brainstorming session)

## Overview

Redesign the Review screen (DuplicateBrowserView) to support multi-select for keeping photos, batch deletion workflow, and permanent group protection. The goal is to build user trust in the algorithm while enabling efficient batch operations.

## Core Interaction Model

### Default Selection State

When viewing a duplicate group:
- All photos start **selected** (marked to keep)
- The algorithm's recommended keeper displays a **"Recommended" badge**
- Users **deselect** photos they want to delete

This "opt-out" model feels safer and helps users understand what the algorithm would do.

### Toggle Interaction

| Action | Result |
|--------|--------|
| Single click on photo | Toggle selection (with 200-250ms delay to differentiate from double-click) |
| Double click on photo | Zoom into photo (existing behavior preserved) |
| Press number key (1-4) | Toggle selection on photo at that index (no delay) |

### Visual States

| State | Visual Treatment |
|-------|------------------|
| Selected (keep) | Full brightness, normal appearance |
| Selected + Recommended | Full brightness + "Recommended" badge |
| Deselected (delete) | Dimmed to 50% opacity + red X overlay in corner |

The dimming makes kept photos visually dominant while the X clearly indicates pending deletion.

## Navigation and Auto-Save

When the user navigates to another group (Next button, arrow keys, or sidebar click), the current selection auto-saves:

| User Action | Result |
|-------------|--------|
| Navigate away with deselections | Group marked **"reviewed"**, queued for Clean Batch |
| Navigate away without changes | Group marked **"skipped"** with subtle seen indicator |
| Click Keep All | Group marked **"protected"** permanently |

This eliminates explicit Save/Done/Skip buttons. Navigation *is* confirmation.

## Action Buttons

### Bottom Bar (Per-Group)

```
| Keep All | ← Previous | Next → |
```

- **Keep All**: Protects entire group permanently (see Protected Groups section)
- **Previous / Next**: Navigate between groups

The Clean button is intentionally absent—deletion is a batch operation.

### Sidebar Layout

```
┌─────────────────────────┐
│ Clean Batch             │
│ 34 photos · 1.2 GB      │
│ [Clean Batch Button]    │
├─────────────────────────┤
│ Categories              │
│   Easy (23)             │
│   Similar (18)          │
│   Protected (5)         │
├─────────────────────────┤
│ Groups                  │
│ ┌─────────────────────┐ │
│ │ ✓ Group 1    2 imgs │ │  ← reviewed (checkmark)
│ │ · Group 2    3 imgs │ │  ← skipped (seen dot)
│ │   Group 3    2 imgs │ │  ← unreviewed (no indicator)
│ └─────────────────────┘ │
└─────────────────────────┘
```

**Clean Batch Button**:
- Disabled until at least one group is reviewed
- Shows pending photo count and storage savings
- Executes deletion for all reviewed groups at once

**Categories**: Clickable filter buttons (not radio buttons). Protected is a new category alongside Easy and Similar.

## Protected Groups

### What Protection Means

When a group is marked "Keep All" (protected):
- Excluded from Clean Batch
- Excluded from "Remove All" on Results screen
- Photos excluded from future rescans entirely
- User is saying: "These aren't duplicates to me, stop asking"

### Accessing Protected Groups

Click the "Protected" category in the sidebar to filter the group list.

### Viewing a Protected Group

- All photos at full brightness (no selection toggles)
- "Recommended" badge still visible for context
- No dimming or X overlays

### Bottom Bar for Protected Groups

```
| Unprotect | ← Previous | Next → |
```

**Unprotect**: Removes protection. Group returns to its original category (Easy or Similar) as an unreviewed group.

## Keyboard Shortcuts

### Updated Shortcuts

| Key | Action | Context |
|-----|--------|---------|
| `1` `2` `3` `4` | Toggle selection on photo at index | Review mode |
| `A` | Keep All (protect group) | Review mode |
| `U` | Unprotect group | Protected group view |
| `Enter` | Next group | Review mode |
| `→` or `↓` | Next group | Review mode |
| `←` or `↑` | Previous group | Review mode |
| `Cmd+Shift+C` | Execute Clean Batch | Any (when enabled) |
| `Space` | Quick Look preview | Review mode |
| `=` | Zoom in | Review mode |
| `-` | Zoom out | Review mode |
| `0` | Reset zoom/pan | Review mode |
| `Cmd+I` | Toggle inspector | Review mode |

### Removed Shortcuts

| Key | Previous Action | Reason |
|-----|-----------------|--------|
| `S` | Skip group | No longer needed; navigation without changes = skip |
| `Return` | Keep photo 1 | Replaced by toggle model |

## Data Model Changes

### Group Protection Status

Groups need a `protectionStatus` field:

| Status | Behavior |
|--------|----------|
| `none` | Normal group, subject to review and Clean Batch |
| `protected` | Excluded from Clean Batch, Remove All, and future rescans |

### Photo Exclusion List

When a group is protected, all photo identifiers in that group are stored in an exclusion list. During scans, the duplicate detection pipeline filters out these photos before grouping.

## Session Flow

```
User opens Review screen
    ↓
For each group:
    - View photos (all selected by default)
    - See "Recommended" badge on algorithm's pick
    - Toggle photos to deselect duplicates (click or 1-4 keys)
    - Navigate away → auto-saves as "reviewed"
    - Or press A / Keep All → group protected
    - Or navigate without changes → marked "skipped"
    ↓
When ready: Click Clean Batch in sidebar
    → Deletes deselected photos from all reviewed groups
    → Moves deleted photos to Recently Deleted
    → Shows confirmation toast with undo option
```

## Implementation Notes

### Files to Modify

- `Sources/PhotoDedupApp/Views/Screens/DuplicateBrowserView.swift` - Main review screen
- `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift` - Photo selection UI
- `Sources/PhotoDedupApp/DesignSystem/Components/ScrollableCompareCanvas.swift` - Same for 5+ photos
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift` - Selection state, protection logic
- `Sources/PhotoDedupApp/Commands/KeyboardCommands.swift` - Updated shortcuts
- `Sources/PhotoDedupApp/State/` - Protection status persistence

### New Components Needed

- Selection overlay view (dimmed + X for deselected photos)
- "Recommended" badge component
- Clean Batch sidebar widget with count/size display
- Skipped/reviewed indicators for group list items

## Design Principles

1. **Trust through transparency**: Show the algorithm's pick so users learn it's reliable
2. **Safety by default**: All photos start selected; user must actively mark deletions
3. **Batch efficiency**: Review many groups quickly, delete in one operation
4. **Permanent protection**: "Keep All" means never ask again about these photos
5. **Keyboard-first**: Full keyboard navigation for power users
