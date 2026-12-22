# Photo Dedup

A macOS application for finding and removing duplicate photos from your Mac Photos library. Includes both a command-line interface (CLI) and a native SwiftUI GUI application.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode Command Line Tools

## Quick Start

```bash
# Build CLI
swift build

# CLI commands
.build/debug/photo-dedup scan --mode exact
.build/debug/photo-dedup report
.build/debug/photo-dedup clean --dry-run

# Build and run GUI app
./build-app.sh && open PhotoDedupApp.app

# Clean build (if needed)
rm -rf .build && ./build-app.sh

# Debug the UI
PHOTO_DEDUP_DEBUG_THUMBS=1 PHOTO_DEDUP_DEBUG_OVERLAY=1 .build/release/PhotoDedupApp
```

# Documentation

- Design spec: docs/plans/2026-01-17-photo-dedup-design.md
- Phase learnings: docs/learnings/phase-*.md

## Building

```bash
# Build (debug mode)
swift build

# Build for release (optimized)
swift build -c release

# Run directly
swift run photo-dedup <command>
```

The built executable is located at:
- Debug: `.build/debug/photo-dedup`
- Release: `.build/release/photo-dedup`

### Running Tests

```bash
swift test
```

## Usage

### Quick Start

```bash
# 1. Scan the library for duplicates
photo-dedup scan

# 2. Review what was found
photo-dedup report

# 3. Preview deletions (no changes made)
photo-dedup clean --dry-run

# 4. Delete duplicates
photo-dedup clean
```

### Commands

#### `scan` - Find Duplicates

Scans your Photos library for duplicate photos using hash-based matching.

```bash
photo-dedup scan [OPTIONS]
```

| Option | Description | Default |
|--------|-------------|---------|
| `--mode <exact\|full>` | Detection mode: `exact` for hash matching, `full` for visual similarity | `exact` |
| `--threshold <0.0-1.0>` | Similarity threshold for full mode | `0.95` |
| `--verbose, -v` | Show detailed progress | off |
| `--quiet, -q` | Suppress output (for scripting) | off |
| `--resume` | Resume a previously interrupted scan | off |
| `--fresh` | Discard saved checkpoint and start fresh | off |

Example:
```bash
$ photo-dedup scan --mode exact
Scanning Photos library...
Processed 45,231 photos in 4m 12s
Found 23 duplicate groups (89 photos)
```

> **Note:** The `full` mode (visual similarity) is not yet implemented.

#### `status` - Show Library Status

Displays current state of the photo library and scan results.

```bash
photo-dedup status
```

Output includes:
- Photos Library authorization status
- Total photo count
- Indexed photos and duplicate groups from last scan
- Estimated storage savings
- Pending deletions

#### `report` - View Duplicate Groups

Displays details of duplicate groups found during the last scan.

```bash
photo-dedup report [OPTIONS]
```

| Option | Description | Default |
|--------|-------------|---------|
| `--format <table\|json\|csv>` | Output format | `table` |
| `--output <path>` | Write to file instead of stdout | (none) |

Example:
```bash
$ photo-dedup report
Group 1: IMG_2341.jpg (3 copies)
  * Keep:   4032x3024, 4.2MB, 2023-06-15
  x Delete: 4032x3024, 4.2MB, 2023-06-15
  x Delete: 4032x3024, 4.2MB, 2023-08-01

Summary: 23 duplicate groups, 66 photos to delete, ~280MB savings
```

#### `clean` - Delete Duplicates

Deletes duplicate photos identified during the scan.

```bash
photo-dedup clean [OPTIONS]
```

| Option | Description |
|--------|-------------|
| `--dry-run` | Show what would be deleted without deleting |
| `--auto` | Skip confirmation prompt (for scripting) |

Example:
```bash
$ photo-dedup clean --dry-run
Would delete 66 photos (freeing ~280MB)
[Dry run] No photos were deleted.

$ photo-dedup clean
Continue? [y/N] y
Deleted 66 photos. Recoverable in Trash for 30 days.
```

## Photos Library Permissions

The CLI requires Photos library access. On first run, if permission isn't granted:

```
Error: Photos library access denied.

To grant access:
  1. Open System Settings
  2. Go to Privacy & Security > Photos
  3. Enable access for Terminal (or your terminal app)
```

## Data Storage

- **Index database:** `~/Library/Application Support/photo-dedup/index.db`
  - Stores photo hashes, embeddings, duplicate groups, and deletion history
  - Includes scan checkpoints for interruption recovery
- **Session logs:** `~/Library/Logs/photo-dedup/`
  - Timestamped log files for each scan session
  - Keeps last 10 log files (auto-rotates)

## Project Structure

```
photo-dedup/
├── Package.swift                 # Swift Package manifest
├── build-app.sh                  # Builds .app bundle for GUI
├── Sources/
│   ├── PhotoDedupCore/          # Shared library
│   │   ├── PhotoLibrary.swift   # PhotoKit access layer
│   │   ├── HashEngine.swift     # SHA-256 hashing
│   │   ├── SimilarityEngine.swift # Vision embeddings
│   │   ├── KeeperSelector.swift # Rules that choose keepers
│   │   ├── KeeperRecommender.swift # Photo facts for the rules
│   │   ├── QualityScorer.swift  # Old score, no longer used by scans
│   │   ├── DuplicateFinder.swift # Orchestrates detection
│   │   ├── Database.swift       # SQLite persistence
│   │   ├── Models.swift         # Shared data types
│   │   └── Logger.swift         # Session logging
│   │
│   ├── photo-dedup/             # CLI executable
│   │   ├── PhotoDedup.swift     # Entry point
│   │   ├── Commands/
│   │   │   ├── ScanCommand.swift
│   │   │   ├── ReportCommand.swift
│   │   │   ├── CleanCommand.swift
│   │   │   └── StatusCommand.swift
│   │   └── Utilities/
│   │       ├── Formatting.swift
│   │       └── ProgressDisplay.swift
│   │
│   └── PhotoDedupApp/           # Native SwiftUI GUI application
│       ├── PhotoDedupApp.swift  # App entry point
│       ├── ViewModels/
│       │   ├── AppViewModel.swift
│       │   ├── ScanViewModel.swift
│       │   └── DuplicatesViewModel.swift
│       └── Views/
│           ├── ContentView.swift
│           ├── HomeView.swift
│           ├── DuplicatesBrowserView.swift
│           ├── PhotoComparisonView.swift
│           └── BatchActionsBar.swift
│
└── Tests/
    └── PhotoDedupCoreTests/
```

## Dependencies

- [swift-argument-parser](https://github.com/apple/swift-argument-parser) (1.3.0+) - CLI argument parsing
- [GRDB.swift](https://github.com/groue/GRDB.swift) (6.24.0+) - SQLite database access
- Apple Frameworks: PhotoKit, CryptoKit, Vision

## How It Works

### Detection Modes

| Mode | What it finds | Speed |
|------|---------------|-------|
| `exact` | Identical files only (SHA-256 hash match) | Fast |
| `full` | Exact + visually similar (not yet implemented) | Slower |

### Keeper Recommendation

Ordered rules choose the keeper. Copies of one image (embedding similarity of at least 0.95, or
a pixel match of at least 0.995) go through these rules until one photo is left:

1. Higher resolution (photos within 10% count as equal)
2. Best date: a corrected date (it differs from the date in the file), then the oldest
   plausible date. Missing and placeholder dates (1970s without a file date, camera clock
   resets) come last.
3. Favorite, edited, RAW, Live Photo
4. Face quality and aesthetics (Vision; aesthetics needs macOS 15)
5. HEIC, then a file more than 10% larger

If the best image does not have the best date, both photos are kept.

Different shots are ranked by content. More than one is kept when they are favorites, from
different days, or clearly different, of similar quality and more than 60 seconds apart.

Run `photo-dedup recommend` to see the picks and reasons. It deletes nothing.

### Estimate Date

If a recommended photo has a wrong date, select **Estimate Date** in the panel under
it on the review screen. It lists up to three likely periods, each with the most similar photo as evidence.
If the group's own dates disagree, its most believable date is the first choice.
**Use This Date** sets the date in Photos to the date of that similar photo, after you confirm.
It applies to all photos in the group unless you choose only the recommended one. `photo-dedup estimate-date --validate 500` measures its accuracy.

### Safety Features

- Deleted photos go to macOS Trash (recoverable for 30 days)
- `--dry-run` flag to preview changes
- Confirmation prompt before deletion
- Deletion history saved to database
- Checkpoint saved every 50 photos (resume interrupted scans with `--resume`)
- Session logs saved to `~/Library/Logs/photo-dedup/`

### Special Photo Handling

| Photo Type | Handling |
|------------|----------|
| Live Photos | Hash only the still image (video component ignored) |
| RAW Photos | Detected and marked; RAW+JPEG pairs recognized |
| iCloud Photos | Falls back to thumbnail if full image unavailable |
| Corrupted Images | Skipped and logged; scan continues |

## GUI Application

The native macOS GUI application provides:

- **Home View**: Library status, authorization controls, scan configuration
- **Duplicates Browser**: Side-by-side comparison with keyboard navigation
- **Photo Comparison**: Full-screen zoom/pan with metadata overlay
- **Batch Actions**: Trust mode, bulk delete, export reports

### Building the GUI

The GUI requires an `.app` bundle to access the Photos library (for macOS permissions).

```bash
# Build and run the app
./build-app.sh && open PhotoDedupApp.app

# Clean build
rm -rf .build && ./build-app.sh
```

The `build-app.sh` script:
1. Builds with Swift Package Manager (`swift build -c release`)
2. Creates the `.app` bundle structure with Info.plist
3. Copies the executable into the bundle

### Creating a DMG for Distribution

```bash
# Build a distributable DMG image
./build-dmg.sh
```

The `build-dmg.sh` script:
1. Runs `build-app.sh` to build the `.app` bundle
2. Creates a staging directory with the app and an Applications symlink
3. Packages everything into a compressed DMG (`PhotoDedup.dmg`) via `hdiutil`

To install from the DMG, open it and drag Photo Dedup into the Applications folder.

## Cleanup Environment
defaults delete com.davehoag.photo-dedup.app "journeyState.metrics"
defaults delete com.davehoag.photo-dedup.app 
rm ~/Library/Application\ Support/photo-dedup/index.db
