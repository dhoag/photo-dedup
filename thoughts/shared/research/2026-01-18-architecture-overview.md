---
date: 2026-01-18T09:00:00-08:00
researcher: Claude
git_commit: 5632de315e14d61ad6e8e7003923a83326e3f1b3
branch: main
repository: photo-dedup
topic: "Architecture Overview: CLI and macOS App Implementations"
tags: [research, codebase, architecture, cli, macos-app, swift]
status: complete
last_updated: 2026-01-18
last_updated_by: Claude
---

# Research: Architecture Overview - CLI and macOS App Implementations

**Date**: 2026-01-18T09:00:00-08:00
**Researcher**: Claude
**Git Commit**: 5632de315e14d61ad6e8e7003923a83326e3f1b3
**Branch**: main
**Repository**: photo-dedup

## Research Question

Review the architecture of this code from two perspectives:
1. The CLI implementation
2. The macOS App implementation

## Summary

photo-dedup is a Swift-based duplicate photo detection application with two user interfaces sharing a common core library:

- **PhotoDedupCore** (10 files) - Shared library handling duplicate detection, photo library access, and persistence
- **photo-dedup** (9 files) - Command-line interface using Swift Argument Parser
- **PhotoDedupApp** (12 files) - macOS SwiftUI application using MVVM architecture

Both interfaces consume PhotoDedupCore through singleton services and follow platform-appropriate patterns.

---

## Detailed Findings

### Package Structure

The project is organized as a Swift Package (Swift 5.9, macOS 14+) with three products:

```
photo-dedup/
├── Package.swift
├── Sources/
│   ├── PhotoDedupCore/     # Shared library (10 files)
│   ├── photo-dedup/        # CLI executable (9 files)
│   └── PhotoDedupApp/      # macOS app (12 files)
└── Tests/
    └── PhotoDedupCoreTests/
```

**External Dependencies**:
- `swift-argument-parser` (1.3.0+) - CLI framework
- `GRDB.swift` (6.24.0+) - SQLite database

---

## CLI Architecture

### Entry Point

`Sources/photo-dedup/PhotoDedup.swift:4-12`

```swift
@main
struct PhotoDedup: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "photo-dedup",
        subcommands: [ScanCommand.self, StatusCommand.self,
                      ReportCommand.self, ReviewCommand.self, CleanCommand.self]
    )
}
```

### Command Structure

| Command | File | Purpose |
|---------|------|---------|
| `scan` | `Commands/ScanCommand.swift` | Scan Photos library for duplicates |
| `status` | `Commands/StatusCommand.swift` | Show authorization and scan status |
| `report` | `Commands/ReportCommand.swift` | Export duplicate report (table/JSON/CSV) |
| `review` | `Commands/ReviewCommand.swift` | Interactive TUI for reviewing duplicates |
| `clean` | `Commands/CleanCommand.swift` | Delete confirmed duplicate photos |

### CLI Data Flow

```
User Input
    ↓
PhotoDedup (entry point)
    ↓
[Command].run() async throws
    ↓
PhotoDedupCore Services
├── DuplicateFinder (scan)
├── DatabaseManager (persistence)
├── PhotoLibraryManager (Photos.app access)
└── ProgressDisplay (terminal output)
```

### Key CLI Components

**ScanCommand** (`Commands/ScanCommand.swift:54-163`)
- Accepts `--mode` (exact/full), `--threshold`, `--verbose`/`--quiet`, `--resume`, `--fresh` options
- Creates `DuplicateFinder` and calls `scan()` or `resumeScan()`
- Passes progress callback to `ProgressDisplay`

**ReviewCommand** (`Commands/ReviewCommand.swift:29-95`)
- Loads groups from database
- Uses `ReviewUI` for interactive terminal interface
- Persists progress to `~/Library/Application Support/photo-dedup/review_progress.json`
- Supports "trust mode" for batch confirmation

**CleanCommand** (`Commands/CleanCommand.swift:24-174`)
- Fetches confirmed groups from database
- Deletes via `PhotoLibraryManager.deletePhotos()`
- Logs deletions via `DatabaseManager.saveDeletionLogEntries()`

### Utilities

| File | Purpose |
|------|---------|
| `Utilities/ProgressDisplay.swift` | Terminal progress bar with ANSI codes |
| `Utilities/Formatting.swift` | Bytes, duration, number formatting |
| `TUI/ReviewUI.swift` | Interactive review interface with ANSI colors |

---

## macOS App Architecture

### Entry Point

`Sources/PhotoDedupApp/PhotoDedupApp.swift:11-43`

```swift
@main
struct PhotoDedupApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1000, height: 700)
    }
}
```

### MVVM Structure

```
PhotoDedupApp (entry)
    ↓
ContentView (@State owns ViewModels)
├── AppViewModel        - Authorization, photo count, scan status
├── ScanViewModel       - Scan configuration and execution
└── DuplicatesViewModel - Groups, thumbnails, deletion
    ↓
Views
├── SidebarView    - Navigation (Home/Duplicates)
├── HomeView       - Library status, scan controls
└── DuplicatesBrowserView - Browse/manage duplicates
```

### ViewModel Responsibilities

**AppViewModel** (`ViewModels/AppViewModel.swift:44-218`)
- Manages `PhotoLibraryManager` authorization
- Loads `DuplicateGroup` from database
- Tracks photo count and last scan result

**ScanViewModel** (`ViewModels/ScanViewModel.swift:15-206`)
- Holds scan configuration (mode, threshold)
- Owns `DuplicateFinder` instance
- Provides progress and time remaining calculations
- Exposes `onScanComplete` callback for inter-ViewModel communication

**DuplicatesViewModel** (`ViewModels/DuplicatesViewModel.swift:104-800`)
- Loads groups with photos from database
- Background-loads PHAssets and thumbnails
- Manages thumbnail cache with invalidation token pattern
- Handles keeper selection, group confirmation, batch deletion

### View Hierarchy

```
ContentView
├── NavigationSplitView
│   ├── SidebarView
│   │   └── NavigationLink (Home, Duplicates)
│   └── Detail
│       ├── HomeView
│       │   ├── librarySection (authorization)
│       │   ├── lastScanSection (results)
│       │   ├── scanControlsSection (mode picker, start)
│       │   └── scanProgressSection (progress bar)
│       └── DuplicatesBrowserView
│           ├── HSplitView
│           │   ├── groupsSidebar (List of groups)
│           │   └── GroupDetailView (photos grid)
│           └── BatchActionsBar (progress, delete)
└── PhotoComparisonView (modal full-screen viewer)
```

### Component Views

| File | Purpose |
|------|---------|
| `Views/ContentView.swift` | Root view, owns ViewModels |
| `Views/SidebarView.swift` | Navigation sidebar |
| `Views/HomeView.swift` | Library status and scan interface |
| `Views/DuplicatesBrowserView.swift` | Main duplicates browser |
| `Views/BatchActionsBar.swift` | Progress indicator and delete button |
| `Views/PhotoComparisonView.swift` | Full-screen photo viewer with zoom |
| `Views/Components/PhaseIndicatorRow.swift` | LED row for scan phases |
| `Views/Components/PhaseLEDView.swift` | Individual phase LED |

### App Data Flow

**Scan Flow**:
```
HomeView (Start button)
    ↓
ScanViewModel.startScan()
    ↓
DuplicateFinder.scan() with progress callback
    ↓
ScanProgress updates → ScanViewModel.progress → View refresh
    ↓
ScanResult → onScanComplete callback
    ↓
ContentView callback:
├── AppViewModel.updateScanResult()
└── DuplicatesViewModel.loadGroups()
```

**Thumbnail Loading Flow**:
```
DuplicatesViewModel.loadGroups()
    ↓
startAssetLoading() [detached Task]
    ↓
For each group (display order):
├── PhotoLibraryManager.fetchAssets()
├── Update PhotoInfo.asset on MainActor
└── For each photo:
    ├── PhotoLibraryManager.fetchThumbnail()
    ├── finishThumbnailLoad() on MainActor
    └── thumbnailCache[id] = image
        thumbnailUpdateToken += 1 (triggers view refresh)
```

---

## PhotoDedupCore Library

### Module Structure

| File | Responsibility |
|------|----------------|
| `PhotoDedupCore.swift` | Version constant, namespace |
| `Models.swift` | Data models (Photo, DuplicateGroup, ScanProgress, etc.) |
| `DuplicateFinder.swift` | Scan orchestration, checkpoint management |
| `HashEngine.swift` | SHA-256 hashing, exact duplicate detection |
| `SimilarityEngine.swift` | Vision embeddings, visual similarity |
| `LSHIndex.swift` | Locality-sensitive hashing for fast similarity search |
| `PhotoLibrary.swift` | PhotoKit integration, image fetching |
| `Database.swift` | SQLite/GRDB persistence |
| `QualityScorer.swift` | Photo quality scoring, keeper selection |
| `Logger.swift` | Session logging, error reporting |

### Scan Pipeline

**Exact Mode** (hash-based):
```
1. Authorization & Setup
2. Fetch all photos from PhotoKit
3. Compute SHA-256 hashes (HashEngine)
4. Group by identical hash (HashEngine.findDuplicatesByHash)
5. Score photos and select keeper (QualityScorer)
6. Save to database
```

**Full Mode** (adds visual similarity):
```
Steps 1-4: Same as Exact Mode
5. Generate Vision embeddings (SimilarityEngine)
6. Build LSH index for fast candidate retrieval
7. Find similar pairs above threshold
8. Cluster into groups (UnionFind algorithm)
9. Merge with exact groups
10. Score and select keepers
11. Save to database
```

### Core Services (Singletons)

```swift
PhotoLibraryManager.shared  // Photos.app access
DatabaseManager.shared      // SQLite persistence
HashEngine.shared           // SHA-256 computation
SimilarityEngine.shared     // Vision embeddings
SessionLogger.shared        // Logging
```

### Key Algorithms

**Hash-based Duplicate Detection** (`HashEngine.swift:355-373`)
- Groups photos by SHA-256 hash
- O(n) operation using dictionary inversion

**Visual Similarity** (`SimilarityEngine.swift:359-418`)
- Uses Vision framework's `VNFeaturePrintObservation`
- LSH index reduces comparison from O(n²) to O(n × candidates)
- Euclidean distance with Accelerate SIMD operations
- Union-Find clustering for transitive similarity

**Quality Scoring** (`QualityScorer.swift:213-226`)
- Weighted formula: 50% pixels + 20% bit depth + 20% RAW + 10% file size
- Tie-breaker: oldest photo wins (preserves original)

### Data Persistence

**Database Schema** (SQLite via GRDB):
- `photos` - Photo metadata, hash, embedding, quality score
- `duplicate_groups` - Group metadata, keeper ID, similarity
- `group_members` - Many-to-many photo/group relationship
- `deletion_log` - Records of deleted photos
- `scan_checkpoint` - Resume state for interrupted scans

**Location**: `~/Library/Application Support/photo-dedup/index.db`

---

## Architecture Patterns

### Shared Patterns

| Pattern | Usage |
|---------|-------|
| Singleton | Core services (DatabaseManager, PhotoLibraryManager, etc.) |
| Repository | DatabaseManager abstracts GRDB operations |
| Callback | Progress reporting via closures |
| Checkpoint | Resumable scans via serialized state |

### CLI-Specific Patterns

| Pattern | Usage |
|---------|-------|
| Command | Each subcommand is AsyncParsableCommand |
| State Machine | ReviewCommand tracks reviewed group IDs |

### App-Specific Patterns

| Pattern | Usage |
|---------|-------|
| MVVM | ViewModels own state, Views are declarative |
| Observable | `@Observable` macro for automatic view updates |
| Dependency Injection | ViewModels accept services via init |
| Cache Invalidation | Token-based thumbnail refresh |

---

## Code References

### CLI Files
- `Sources/photo-dedup/PhotoDedup.swift:4-12` - Entry point
- `Sources/photo-dedup/Commands/ScanCommand.swift:54-163` - Scan execution
- `Sources/photo-dedup/Commands/ReviewCommand.swift:108-229` - Review loop
- `Sources/photo-dedup/TUI/ReviewUI.swift:105-150` - Terminal display

### App Files
- `Sources/PhotoDedupApp/PhotoDedupApp.swift:11-43` - Entry point
- `Sources/PhotoDedupApp/Views/ContentView.swift:17-23` - ViewModel ownership
- `Sources/PhotoDedupApp/ViewModels/ScanViewModel.swift:142-190` - Scan execution
- `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift:419-515` - Background loading

### Core Files
- `Sources/PhotoDedupCore/DuplicateFinder.swift:317-590` - Scan pipeline
- `Sources/PhotoDedupCore/HashEngine.swift:126-202` - Hash computation
- `Sources/PhotoDedupCore/SimilarityEngine.swift:329-418` - LSH similarity
- `Sources/PhotoDedupCore/Database.swift:109-197` - Schema migrations

---

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              User Interfaces                                 │
├─────────────────────────────────┬───────────────────────────────────────────┤
│           CLI (photo-dedup)     │           macOS App (PhotoDedupApp)       │
│                                 │                                           │
│  ┌─────────┐ ┌─────────┐       │  ┌────────────────────────────────────┐   │
│  │ Scan    │ │ Status  │       │  │ ContentView                        │   │
│  │ Command │ │ Command │       │  │  ├── SidebarView                   │   │
│  └────┬────┘ └────┬────┘       │  │  └── HomeView / DuplicatesBrowser  │   │
│       │           │            │  └─────────────┬──────────────────────┘   │
│  ┌────┴────┐ ┌────┴────┐       │                │                          │
│  │ Review  │ │ Report  │       │  ┌─────────────┴──────────────────────┐   │
│  │ Command │ │ Command │       │  │ ViewModels                          │   │
│  └────┬────┘ └────┬────┘       │  │  ├── AppViewModel                   │   │
│       │           │            │  │  ├── ScanViewModel                  │   │
│  ┌────┴────┐      │            │  │  └── DuplicatesViewModel            │   │
│  │ Clean   │      │            │  └─────────────┬──────────────────────┘   │
│  │ Command │      │            │                │                          │
│  └────┬────┘      │            │                │                          │
│       │           │            │                │                          │
│  ┌────┴───────────┴────┐       │  ┌─────────────┴──────────────────────┐   │
│  │ Progress / ReviewUI │       │  │ Progress callbacks / onScanComplete │   │
│  └─────────────────────┘       │  └────────────────────────────────────┘   │
├─────────────────────────────────┴───────────────────────────────────────────┤
│                                                                             │
│                         PhotoDedupCore (Shared Library)                     │
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                        DuplicateFinder                               │   │
│  │    (Orchestrates scan phases, checkpoint management)                 │   │
│  └───────────────┬─────────────────────────────────────┬───────────────┘   │
│                  │                                     │                    │
│  ┌───────────────┴───────────────┐   ┌─────────────────┴───────────────┐   │
│  │         HashEngine            │   │       SimilarityEngine          │   │
│  │  • SHA-256 computation        │   │  • Vision embeddings            │   │
│  │  • Exact duplicate grouping   │   │  • LSH indexing                 │   │
│  └───────────────────────────────┘   │  • Similarity search            │   │
│                                      │  • Union-Find clustering        │   │
│  ┌───────────────────────────────┐   └─────────────────────────────────┘   │
│  │       QualityScorer           │                                         │
│  │  • Weighted quality scoring   │   ┌─────────────────────────────────┐   │
│  │  • Keeper selection           │   │         LSHIndex                │   │
│  └───────────────────────────────┘   │  • Locality-sensitive hashing   │   │
│                                      │  • Candidate retrieval          │   │
│  ┌───────────────────────────────┐   └─────────────────────────────────┘   │
│  │     PhotoLibraryManager       │                                         │
│  │  • PhotoKit authorization     │   ┌─────────────────────────────────┐   │
│  │  • Asset fetching             │   │       DatabaseManager           │   │
│  │  • Thumbnail generation       │   │  • SQLite via GRDB              │   │
│  │  • Photo deletion             │   │  • Schema migrations            │   │
│  │  • iCloud fallback            │   │  • CRUD operations              │   │
│  └───────────────────────────────┘   └─────────────────────────────────┘   │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
                    ┌─────────────────────────────────┐
                    │      External Systems           │
                    │  • Photos.app (PhotoKit)        │
                    │  • iCloud Photo Library         │
                    │  • SQLite database              │
                    └─────────────────────────────────┘
```

---

## Open Questions

None identified - comprehensive analysis complete.
