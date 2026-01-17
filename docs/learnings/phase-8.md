# Phase 8: CLI Foundation & Basic Commands - Learnings

## Overview

Phase 8 implemented the command-line interface foundation using Swift ArgumentParser. This provides the user-facing CLI with subcommands for scanning and status checking.

## Implementation Summary

### Files Created

```
Sources/photo-dedup/
    PhotoDedup.swift           # Root command (renamed from main.swift)
    Commands/
        ScanCommand.swift      # Scan subcommand
        StatusCommand.swift    # Status subcommand
    Utilities/
        Formatting.swift       # Output formatting helpers
        ProgressDisplay.swift  # Terminal progress display
```

## ArgumentParser Patterns

### Root Command with Subcommands

```swift
@main
struct PhotoDedup: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "photo-dedup",
        abstract: "Find and remove duplicate photos from your Mac Photos library.",
        version: PhotoDedupCore.version,
        subcommands: [ScanCommand.self, StatusCommand.self]
    )
}
```

Key patterns:
- Use `AsyncParsableCommand` when any subcommand is async
- Register subcommands in the `CommandConfiguration`
- The version can be pulled from the core library

### Async Subcommands

```swift
struct ScanCommand: AsyncParsableCommand {
    @MainActor
    mutating func run() async throws {
        // Implementation
    }
}
```

Key requirement: If **any** subcommand uses `AsyncParsableCommand`, the root command must also use `AsyncParsableCommand`.

### File Naming Consideration

The file containing `@main` should **not** be named `main.swift`. Swift treats `main.swift` specially and can conflict with the `@main` attribute. The solution is to rename it to match the type name (e.g., `PhotoDedup.swift`).

Error message when using `main.swift`:
```
error: 'main' attribute cannot be used in a module that contains top-level code
```

### Option Definitions

```swift
@Option(name: .long, help: "Detection mode...")
var mode: String = "exact"

@Flag(name: .shortAndLong, help: "Show detailed progress...")
var verbose: Bool = false
```

Patterns:
- `.shortAndLong` creates both `-v` and `--verbose`
- `.long` creates only the long form
- Default values are set with `=`

### Validation

```swift
mutating func validate() throws {
    guard mode == "exact" || mode == "full" else {
        throw ValidationError("Invalid mode '\(mode)'.")
    }
}
```

ArgumentParser calls `validate()` before `run()` to check argument constraints.

## Terminal Progress Display

### TTY Detection

```swift
let isTTY = isatty(STDOUT_FILENO) == 1
```

This determines if we're outputting to a terminal (interactive) or being piped/redirected.

### In-Place Updates

For TTY output, we can update the same line:
```swift
print("\r\u{001B}[K", terminator: "")  // Clear line
print(progressLine, terminator: "")    // Print without newline
fflush(stdout)                          // Force output
```

For non-TTY, we print periodic updates on new lines.

### Progress Bar Rendering

```
[========>           ] 42% (4,200 / 10,000 photos)
```

Components:
- Fixed-width bar (20 characters)
- Filled portion with head character (`=>`)
- Percentage
- Counts with thousands separators

## Formatting Utilities

### Byte Formatting

```swift
static func formatBytes(_ bytes: Int64) -> String
// 0 -> "0 B"
// 1024 -> "1.0 KB"
// 1_500_000_000 -> "1.4 GB"
```

Uses logarithmic calculation to determine appropriate unit.

### Duration Formatting

```swift
static func formatDuration(_ seconds: TimeInterval) -> String
// 65 -> "1m 5s"
// 3661 -> "1h 1m 1s"
```

Separates into hours, minutes, seconds components.

### Number Formatting

```swift
static func formatNumber(_ n: Int) -> String
// 45231 -> "45,231"
```

Uses `NumberFormatter` with thousands separators.

## Output Modes

Three modes for different use cases:

| Mode | Use Case | Behavior |
|------|----------|----------|
| Normal | Interactive terminal | Progress bar, summary |
| Verbose | Debugging/detailed | Phase names, per-file info |
| Quiet | Scripts/automation | Summary only, no progress |

Conflicting modes (`--verbose --quiet`) are caught in validation.

## Error Handling

### User-Friendly Error Messages

```swift
case .authorizationDenied:
    display.printError("Photos library access denied.")
    print()
    print("To grant access:")
    print("  1. Open System Settings")
    print("  2. Go to Privacy & Security > Photos")
    print("  3. Enable access for Terminal")
```

Actionable error messages help users resolve issues.

### Exit Codes

Using ArgumentParser's `ExitCode` for proper shell integration:
```swift
throw ExitCode.failure  // Non-zero exit
```

## Database Existence Check

The status command checks if the database file exists before trying to open it:

```swift
private func openDatabaseIfExists(_ database: DatabaseManager) -> Bool {
    let dbPath = applicationSupport
        .appendingPathComponent("photo-dedup")
        .appendingPathComponent("index.db")

    guard FileManager.default.fileExists(atPath: dbPath.path) else {
        return false
    }
    // ...
}
```

This provides a better UX for first-time users who haven't run a scan yet.

## CLI Output Example

### Status Command
```
--------------------------------------------------
Photo Library Status
--------------------------------------------------

Authorization Status:
  Photos Library: [OK] Full Access

Photos Library:
  Total photos: 40,057

Scan Status:
  No previous scan found.

  Run 'photo-dedup scan' to find duplicates in your library.
```

### Help Output
```
USAGE: photo-dedup <subcommand>

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.

SUBCOMMANDS:
  scan                    Scan your Photos library for duplicate photos.
  status                  Show library status and scan information.
```

## Testing Strategy

CLI testing focuses on:
1. **Build verification**: `swift build` passes
2. **Help output**: All commands show proper help
3. **Status execution**: Runs without crashing even without Photos access

Integration testing with actual scans requires:
- Photos library with test data
- Permission grants in system settings

## Future Enhancements

Phase 8 establishes the foundation. Future phases will add:
- `review` command for interactive duplicate review
- `delete` command for batch deletion
- `export` command for scan results
- Configuration options (database path, etc.)

## Validation Results

```
$ photo-dedup --help    # Shows subcommands
$ photo-dedup scan --help   # Shows scan options
$ photo-dedup status    # Runs successfully
```

All validation criteria from the phase specification are met.
