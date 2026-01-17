# Phase 9: CLI Report & Clean Commands - Learnings

## Overview

Phase 9 implemented the report and clean commands for the CLI, enabling users to view duplicate groups and delete duplicates from their Photos library.

## Implementation Summary

### Files Created/Modified

```
Sources/photo-dedup/
    PhotoDedup.swift           # Updated to register new commands
    Commands/
        ReportCommand.swift    # Report subcommand (NEW)
        CleanCommand.swift     # Clean subcommand (NEW)
```

## ReportCommand Implementation

### Command Structure

```swift
struct ReportCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "report",
        abstract: "Display duplicate groups found during the last scan."
    )

    @Option(name: .long, help: "Output format: table, json, or csv.")
    var format: OutputFormat = .table

    @Option(name: .long, help: "Write output to a file instead of stdout.")
    var output: String?
}
```

### Output Format Enum

```swift
enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
    case table
    case json
    case csv
}
```

Key pattern: Using `ExpressibleByArgument` allows ArgumentParser to automatically parse string values into enum cases.

### Report Data Models

Created Codable models for structured output:
- `ReportData` - Top-level container with groups and summary
- `ReportGroup` - Individual duplicate group
- `ReportPhoto` - Photo entry within a group
- `ReportSummary` - Aggregate statistics

This allows the same data structure to be rendered as table, JSON, or CSV.

### Table Format Output

```
Group 1: IMG_12345678.jpg (3 copies)
  * Keep:   4032x3024, 4.2 MB, 2023-06-15
  x Delete: 4032x3024, 4.2 MB, 2023-06-15
  x Delete: 4032x3024, 4.2 MB, 2023-08-01

Summary: 2 duplicate groups, 3 photos to delete, ~16.3 MB savings
```

Unicode markers:
- `\u{2605}` - Star for keeper
- `\u{2717}` - X mark for delete

### JSON Format

```swift
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
encoder.dateEncodingStrategy = .iso8601
```

Produces well-formatted JSON with ISO 8601 dates.

### CSV Format

```csv
group_id,group_filename,photo_id,is_keeper,resolution,file_size_bytes,date
1,"IMG_12345678.jpg","uuid/L0/001",true,"4032x3024",4398046,2023-06-15T00:00:00Z
```

CSV escaping: Wrap strings containing special characters in quotes.

### File Output

```swift
if let outputPath = output {
    let url = URL(fileURLWithPath: outputPath)
    try content.write(to: url, atomically: true, encoding: .utf8)
    print("Report written to: \(outputPath)")
}
```

Using `atomically: true` ensures the file is written completely or not at all.

## CleanCommand Implementation

### Command Structure

```swift
struct CleanCommand: AsyncParsableCommand {
    @Flag(name: .long, help: "Show what would be deleted without actually deleting.")
    var dryRun: Bool = false

    @Flag(name: .long, help: "Skip confirmation prompt (for scripting).")
    var auto: Bool = false
}
```

### Dry Run Mode

When `--dry-run` is specified:
1. Show deletion preview
2. Print "[Dry run] No photos were deleted."
3. Exit without performing deletions

This is essential for users to verify what will be deleted before committing.

### Auto Mode

The `--auto` flag skips the confirmation prompt:
- Useful for scripting and automation
- Should be used with caution
- Typically combined with `--dry-run` first to verify

### Confirmation Prompt

```swift
private func confirmDeletion(count: Int, savings: Int64) -> Bool {
    print("This will move \(count) photos to Recently Deleted.")
    print("Photos can be recovered from Recently Deleted for 30 days.")
    print()
    print("Continue? [y/N] ", terminator: "")
    fflush(stdout)

    guard let input = readLine()?.lowercased() else {
        return false
    }

    return input == "y" || input == "yes"
}
```

Key patterns:
- Default to "No" by capitalizing N in `[y/N]`
- Use `fflush(stdout)` to ensure prompt appears before reading input
- Accept both "y" and "yes"

### Batch Deletion

```swift
let batchSize = 50
for batchStart in stride(from: 0, to: photoIds.count, by: batchSize) {
    // Process batch
    try await photoLibrary.deletePhotos(assetsToDelete)
    // Log deletions
    deletedCount += 1
}
```

Batching deletions:
- Prevents memory issues with large numbers of photos
- Allows progress reporting
- Limits impact if a batch fails

### Deletion Logging

```swift
deletionEntries.append(DeletionLogEntry(
    photoId: item.photoId,
    deletedAt: Date(),
    groupId: item.groupId
))
try database.saveDeletionLogEntries(deletionEntries)
```

All deletions are logged to the database for audit purposes.

### Progress Indicator

```swift
print("  Progress: \(progress)/\(photoIds.count)", terminator: "\r")
fflush(stdout)
```

Using carriage return (`\r`) to update the same line during deletion progress.

## Resolution Formatting

### Pixel Count to Resolution

Since we store `pixelCount` but not actual dimensions, we approximate:

```swift
let commonResolutions: [(Int, String)] = [
    (12_000_000, "4032x3024"),   // iPhone 12 MP
    (8_000_000, "3264x2448"),    // 8 MP
    (24_000_000, "6000x4000"),   // DSLR 24 MP
]

// Match within 10%
for (count, resolution) in commonResolutions {
    let ratio = Double(pixelCount) / Double(count)
    if ratio > 0.9 && ratio < 1.1 {
        return resolution
    }
}

// Fallback to megapixels
let megapixels = Double(pixelCount) / 1_000_000
return String(format: "%.1f MP", megapixels)
```

### Filename Derivation

Photo IDs are UUIDs, so we derive a readable filename:

```swift
private func deriveFilename(from photoId: String) -> String {
    // "12345678-ABCD-1234-EFGH-123456789012/L0/001"
    let parts = photoId.split(separator: "/")
    if let first = parts.first {
        let uuidPart = String(first).prefix(8)
        return "IMG_\(uuidPart).jpg"
    }
    return "Unknown.jpg"
}
```

## Error Handling

### Database Not Found

```swift
guard openDatabaseIfExists(database) else {
    printError("No scan results found. Run 'photo-dedup scan' first.")
    throw ExitCode.failure
}
```

Clear guidance for users who haven't run a scan yet.

### No Duplicates Found

```swift
guard !groups.isEmpty else {
    print("No duplicate groups found.")
    print("")
    print("Run 'photo-dedup scan' to scan for duplicates.")
    return
}
```

Graceful handling when there's nothing to report/clean.

### Asset Not Found

Photos may have been deleted outside the app:

```swift
for item in batchPhotos where assets[item.photoId] == nil {
    // Photo not in library - log anyway
    deletionEntries.append(...)
    deletedCount += 1
}
```

## CLI Usage Examples

### Report Command

```bash
# Display table report
photo-dedup report

# Export JSON to file
photo-dedup report --format json --output report.json

# Export CSV
photo-dedup report --format csv --output duplicates.csv
```

### Clean Command

```bash
# Preview deletions
photo-dedup clean --dry-run

# Delete with confirmation
photo-dedup clean

# Delete without confirmation (scripting)
photo-dedup clean --auto
```

## Validation Results

```bash
$ swift build
Build complete! (1.20s)

$ photo-dedup --help
SUBCOMMANDS:
  scan, status, report, clean

$ photo-dedup report --help
OPTIONS:
  --format <format>       Output format: table, json, or csv
  --output <output>       Write output to a file

$ photo-dedup clean --help
OPTIONS:
  --dry-run               Show what would be deleted
  --auto                  Skip confirmation prompt

$ photo-dedup report
Error: No scan results found. Run 'photo-dedup scan' first.

$ photo-dedup clean --dry-run
Error: No scan results found. Run 'photo-dedup scan' first.
```

All validation criteria from the phase specification are met.

## Future Enhancements

- Interactive review command for individual group decisions
- Undo functionality (restore from Recently Deleted)
- Filter options for report (by date, size, group count)
- Summary-only mode for report
- Parallel deletion for performance
