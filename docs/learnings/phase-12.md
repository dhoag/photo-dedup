# Phase 12: CLI Review Command

## Overview

Phase 12 implements an interactive terminal-based review command for the photo-dedup CLI. This command allows users to review duplicate groups one at a time, confirm keepers, swap keeper selections, and efficiently process large numbers of duplicates using trust mode.

## Implementation Details

### 1. ReviewUI Component (TUI/ReviewUI.swift)

The ReviewUI class handles all terminal display and input:

```swift
final class ReviewUI {
    private let isTTY: Bool
    private var photoDict: [String: Photo]

    func displayGroup(_ group: DuplicateGroup, index: Int, total: Int)
    func readAction(maxPosition: Int) -> ReviewUserAction
    func confirmTrustMode(remainingCount: Int) -> Bool
    func displayTrustModeProgress(processed: Int, total: Int)
    func displaySummary(confirmed: Int, skipped: Int, total: Int, estimatedSavings: Int64)
}
```

### 2. ANSI Color Support

Terminal styling uses ANSI escape codes for visual clarity:

```swift
enum ANSIColor {
    static let reset = "\u{001B}[0m"
    static let bold = "\u{001B}[1m"
    static let red = "\u{001B}[31m"
    static let green = "\u{001B}[32m"
    // ... additional colors
}
```

Colors are conditionally applied based on TTY detection:
- Green: Keeper status (photo to keep)
- Red: Delete status (photo to remove)
- Clear screen between groups for clean UI

### 3. Review Action Handling

User actions are modeled as an enum for type safety:

```swift
enum ReviewUserAction {
    case confirm           // Enter or 'y'
    case skip              // 's'
    case swapKeeper(Int)   // 1-9 position number
    case enableTrustMode   // 't'
    case quit              // 'q'
    case invalid(String)   // Invalid input
}
```

### 4. ReviewCommand (Commands/ReviewCommand.swift)

The command provides interactive review with these flags:

```swift
@Flag(name: .long, help: "Reset review progress and start from the beginning.")
var reset: Bool = false

@Flag(name: .long, help: "Show all groups, including previously reviewed ones.")
var all: Bool = false
```

### 5. Progress Persistence

Review progress is stored in a JSON file to allow resuming:

```swift
private var reviewProgressPath: URL {
    applicationSupport
        .appendingPathComponent("photo-dedup")
        .appendingPathComponent("review_progress.json")
}

private func loadReviewProgress(database: DatabaseManager) throws -> Set<Int64>
private func saveReviewProgress(_ ids: [Int64], database: DatabaseManager) throws
```

The file stores an array of reviewed group IDs in JSON format. This approach was chosen over database storage for:
- Simplicity (no schema migration needed)
- Easy manual reset (delete the file)
- Separation from core scan data

### 6. Trust Mode

Trust mode auto-confirms all remaining groups using the current keeper selection:

```swift
if trustModeEnabled {
    let savings = calculateGroupSavings(group, photoDict: photoDict)
    result.confirmed += 1
    result.estimatedSavings += savings
    reviewedGroupIds.insert(group.groupId)
    ui.displayTrustModeProgress(processed: index + 1, total: groups.count)
    index += 1
    continue
}
```

Features:
- Requires explicit confirmation before enabling
- Shows running progress tally
- Useful for large libraries with many similar duplicates

### 7. Display Format

Groups are displayed in a clear tabular format:

```
============================================================
Group 1 of 23                                    [exact match]
============================================================

  #  Status     Resolution    Size      Date         Score
--------------------------------------------------------------
* 1  Keep       4032x3024    4.2 MB    2023-06-15    0.85
  2  Delete     4032x3024    4.2 MB    2023-06-15    0.85
  3  Delete     4032x3024    4.2 MB    2023-08-01    0.82

Actions: [Enter] Confirm  [s] Skip  [1-3] Swap keeper  [t] Trust mode  [q] Quit
> _
```

Members are sorted with the keeper first, then by quality score descending.

## Key Design Decisions

### 1. Separation of UI and Logic

The ReviewUI class is separate from ReviewCommand to:
- Enable testing of display logic independently
- Keep command logic focused on workflow
- Allow potential reuse in other contexts

### 2. File-Based Progress Storage

Using a JSON file instead of database table for progress:
- Avoids database schema migration
- Easy to clear (delete file)
- Doesn't pollute core data model
- Fast read/write for simple list

### 3. Position-Based Swapping

Using 1-indexed position numbers for swap commands:
- Intuitive (matches displayed numbers)
- Quick single-character input
- Supports up to 9 photos per group efficiently

### 4. Immediate Progress Saving

Progress is saved after each action (not just on quit):
- Prevents data loss on crash
- Supports Ctrl+C interruption gracefully
- Small write overhead is acceptable

## Terminal Input Patterns

### Raw Input Handling

```swift
func readAction(maxPosition: Int) -> ReviewUserAction {
    guard let input = readLine() else {
        return .quit  // EOF or Ctrl+D
    }

    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

    if trimmed.isEmpty || trimmed == "y" || trimmed == "yes" {
        return .confirm
    }
    // ... additional parsing
}
```

### TTY Detection

```swift
self.isTTY = isatty(STDOUT_FILENO) == 1
```

When not running in a TTY (e.g., piped output):
- Screen clearing becomes simple line separators
- Colors are disabled
- Progress updates are less frequent

### Screen Clearing

```swift
func clearScreen() {
    if isTTY {
        print("\u{001B}[2J\u{001B}[H", terminator: "")
        fflush(stdout)
    }
}
```

ANSI sequences:
- `\u{001B}[2J` - Clear entire screen
- `\u{001B}[H` - Move cursor to home position

## Usage Examples

### Basic Review

```bash
photo-dedup review
```

### Reset and Start Over

```bash
photo-dedup review --reset
```

### Review All Groups (Including Reviewed)

```bash
photo-dedup review --all
```

## Files Created/Modified

### New Files
- `Sources/photo-dedup/TUI/ReviewUI.swift` - Terminal UI component
- `Sources/photo-dedup/Commands/ReviewCommand.swift` - Review command

### Modified Files
- `Sources/photo-dedup/PhotoDedup.swift` - Added ReviewCommand to subcommands

## Testing

The implementation can be verified by:

1. `swift build` - Build succeeds
2. `photo-dedup review --help` - Shows usage information
3. `photo-dedup` - Lists review in subcommands

## Lessons Learned

### 1. Terminal Input Blocking

Using `readLine()` provides simple blocking input but means the UI cannot be updated while waiting. For more complex TUIs, consider raw terminal mode with non-blocking input.

### 2. ANSI Code Compatibility

Not all terminals support ANSI codes identically. The `isatty()` check helps, but some terminal emulators may have quirks. Testing across iTerm2, Terminal.app, and basic TTY is recommended.

### 3. State Management

The action loop with re-display after swap keeps the UI responsive. The pattern of breaking out of the action loop vs. continuing is important:
- `break actionLoop` - Move to next group
- `continue actionLoop` - Stay on current group, read next action

### 4. Progress File Location

Using `Application Support/photo-dedup/` for progress file keeps it alongside the database, making manual cleanup simple (delete the entire directory).

### 5. Member Ordering Consistency

Both ReviewUI and ReviewCommand sort members the same way to ensure position numbers match across display and swap operations.
