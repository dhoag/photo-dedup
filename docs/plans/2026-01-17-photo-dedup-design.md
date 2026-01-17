# Photo Dedup Design

A macOS application to find and remove duplicate photos from the Mac Photos library.

## Requirements

- Find both exact duplicates (hash match) and visually similar photos
- Support 10k-100k photo libraries
- CLI for scripting and quick runs
- GUI for visual review and interactive decisions
- Delete duplicates directly from Photos library
- Review workflow: sample review, one-by-one confirmation, then autonomous mode
- Keep highest quality photo from each duplicate group
- Configurable similarity threshold for visual matching
- Detection mode configurable: exact-only or exact + visual similarity

## Architecture

```
┌─────────────┐     ┌─────────────┐
│   CLI App   │     │   GUI App   │
└──────┬──────┘     └──────┬──────┘
       │                   │
       └─────────┬─────────┘
                 ▼
       ┌─────────────────┐
       │   Core Library  │
       │  (Swift Package)│
       └────────┬────────┘
                ▼
    ┌───────────────────────┐
    │  PhotoKit + Vision    │
    │  (Apple Frameworks)   │
    └───────────────────────┘
```

### Components

1. **Core Library** (Swift Package) — Duplicate detection logic, PhotoKit access, deletion operations. Shared between CLI and GUI.

2. **CLI App** — Command-line interface for scanning, reporting, and batch operations.

3. **GUI App** — SwiftUI application for visual review with side-by-side comparison.

### Apple Frameworks

- **PhotoKit** — Access Photos library, read metadata, delete assets
- **Vision** — Generate image feature vectors for similarity comparison
- **CryptoKit** — Fast hashing for exact duplicate detection

## Duplicate Detection Strategy

### Detection Modes

| Mode | What it finds | Speed |
|------|---------------|-------|
| `exact` | Identical files only (hash match) | Fast (~5 min for 100k) |
| `full` | Exact + visually similar | Slower (~30-60 min for 100k) |

Default: `exact`

### Two-Phase Detection

**Phase 1: Exact Duplicates (fast)**
- Compute SHA-256 hash of each photo's raw data
- Group photos with identical hashes

**Phase 2: Visual Similarity (full mode only)**
- Use Vision framework to generate feature vector for each image
- Store embeddings in local SQLite database for incremental scans
- Compare embeddings using cosine similarity
- Group photos exceeding user-configured similarity threshold

### Similarity Threshold Scale

```
0.99+ = Nearly identical (minor color/crop edits)
0.95  = Very similar (same photo, different processing)
0.90  = Similar (same scene, slight angle change)
0.80  = Loosely similar (same subject, different shot)
```

Default: `0.95` (conservative)

### Quality Scoring

```swift
qualityScore = (pixelCount * 0.5) +
               (bitDepth * 0.2) +
               (hasRAW * 0.2) +
               (fileSize * 0.1)
```

Highest-scoring photo in each group is the "keeper."

## Review & Deletion Workflow

### Three Interaction Modes

**1. Report Only (default)**
- Scan completes, displays summary
- No deletions performed
- Exports detailed report (JSON or CSV)

**2. Interactive Review**
- Presents duplicate groups one at a time
- Side-by-side comparison: keeper vs candidates
- Actions: Confirm, Swap, Skip, Trust mode

**3. Auto Mode (trust mode)**
- CLI flag (`--auto`) or GUI toggle
- Auto-confirms remaining groups
- Requires explicit opt-in

### Safety Features

- Deleted photos go to macOS Trash (recoverable 30 days)
- Dry-run flag (`--dry-run`)
- Session log saved to `~/Library/Logs/photo-dedup/`

## CLI Interface

### Commands

```bash
# Scan the Photos library
photo-dedup scan [--mode exact|full] [--threshold 0.95]

# Show results from last scan
photo-dedup report [--format table|json|csv]

# Interactive review of duplicates
photo-dedup review

# Auto-delete duplicates (requires prior scan)
photo-dedup clean [--dry-run] [--auto]

# Show stats about the Photos library and duplicate index
photo-dedup status
```

### Global Flags

- `--verbose` — detailed progress output
- `--quiet` — minimal output (for scripting)
- `--help` — usage info

### Example Session

```bash
$ photo-dedup scan --mode exact
Scanning Photos library...
Processed 45,231 photos in 4m 12s
Found 23 duplicate groups (89 photos)

$ photo-dedup report
Group 1: IMG_2341.jpg (3 copies)
  ★ Keep: 4032x3024, 4.2MB, 2023-06-15
  ✗ Delete: 4032x3024, 4.2MB, 2023-06-15
  ✗ Delete: 4032x3024, 4.2MB, 2023-08-01

$ photo-dedup clean --dry-run
Would delete 66 photos (freeing ~280MB)

$ photo-dedup clean --auto
Deleted 66 photos. Recoverable in Trash for 30 days.
```

## GUI Application

### Views

**1. Home / Status View**
- Library stats: total photos, last scan date, duplicates found
- Scan button with mode selector (exact / full)
- Similarity threshold slider (enabled for full mode)
- Progress indicator during scan

**2. Duplicates Browser View**
- Left sidebar: list of duplicate groups with thumbnails
- Main area: selected group expanded with keeper highlighted
- Metadata comparison: resolution, file size, date, album
- Per-group actions: Confirm, Swap Keeper, Skip

**3. Batch Actions Bar (bottom)**
- Running tally of reviewed groups and marked deletions
- Trust Mode toggle
- Delete Marked button
- Export Report button

### Keyboard Shortcuts

- `→` / `Enter` — Confirm and next
- `S` — Skip
- `1-9` — Select different keeper
- `T` — Toggle trust mode
- `⌘+Delete` — Delete all marked

## Data Storage

SQLite database at `~/Library/Application Support/photo-dedup/index.db`

### Schema

```sql
-- Track processed photos
photos (
  id TEXT PRIMARY KEY,        -- PhotoKit localIdentifier
  hash TEXT,                  -- SHA-256 of image data
  embedding BLOB,             -- Vision feature vector (for full mode)
  quality_score REAL,
  pixel_count INTEGER,
  file_size INTEGER,
  created_at TEXT,
  indexed_at TEXT
)

-- Duplicate groups from last scan
duplicate_groups (
  group_id INTEGER PRIMARY KEY,
  mode TEXT,                  -- 'exact' or 'visual'
  similarity REAL,            -- NULL for exact matches
  keeper_id TEXT,             -- photo to keep
  created_at TEXT
)

-- Members of each group
group_members (
  group_id INTEGER,
  photo_id TEXT,
  is_keeper BOOLEAN
)

-- Audit log
deletion_log (
  photo_id TEXT,
  deleted_at TEXT,
  group_id INTEGER
)
```

### Storage Estimate

~1KB per photo for metadata + embedding. 100k photos ≈ 100MB index.

## Error Handling

### PhotoKit Permissions

- Request Photos library access on first launch
- Clear error message with link to System Settings if denied
- CLI exits with helpful error if permission not granted

### Edge Cases

| Scenario | Behavior |
|----------|----------|
| Photo deleted externally during scan | Skip gracefully, log warning |
| Photo in iCloud but not downloaded | Use thumbnail for hashing, flag as "incomplete" |
| Corrupted/unreadable image | Skip, log to error report |
| Duplicate group where all photos have same quality | Keep oldest (original) |
| Live Photos | Treat as single asset, compare still image |
| RAW + JPEG pairs | Recognize as related, prefer RAW as keeper |

### Interruption Recovery

- Scan progress saved every 100 photos
- Resume from checkpoint if interrupted
- GUI shows "Resume interrupted scan?" if applicable

### Rate Limiting

- PhotoKit fetches batched (500 assets at a time)
- Embedding generation throttled to prevent CPU overload
- GUI remains responsive during background scan

## Project Structure

```
photo-dedup/
├── Package.swift                 # Swift Package manifest
├── Sources/
│   ├── PhotoDedupCore/          # Shared library
│   │   ├── PhotoLibrary.swift   # PhotoKit access layer
│   │   ├── HashEngine.swift     # SHA-256 hashing
│   │   ├── SimilarityEngine.swift # Vision embeddings + comparison
│   │   ├── QualityScorer.swift  # Photo quality ranking
│   │   ├── DuplicateFinder.swift # Orchestrates detection
│   │   ├── Database.swift       # SQLite persistence
│   │   └── Models.swift         # Shared data types
│   │
│   ├── photo-dedup/             # CLI executable
│   │   ├── main.swift
│   │   ├── Commands/
│   │   │   ├── ScanCommand.swift
│   │   │   ├── ReportCommand.swift
│   │   │   ├── ReviewCommand.swift
│   │   │   ├── CleanCommand.swift
│   │   │   └── StatusCommand.swift
│   │   └── TUI/                 # Terminal UI for review
│   │
│   └── PhotoDedupApp/           # GUI executable
│       ├── PhotoDedupApp.swift  # App entry point
│       ├── Views/
│       ├── ViewModels/
│       └── Resources/
│
└── Tests/
    └── PhotoDedupCoreTests/
```

## Dependencies

- `swift-argument-parser` — CLI argument handling
- `GRDB` or `SQLite.swift` — Database access
- System frameworks: Vision, PhotoKit, CryptoKit (no external dependencies)
