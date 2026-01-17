# Phase 2: Core Models & Data Types - Learnings

## Summary
Successfully implemented all core domain models with GRDB persistence support and comprehensive unit tests.

## Models Implemented

### Enums
- **DetectionMode**: `exact` (SHA-256 hash) and `full` (Vision embeddings)
- **ReviewAction**: `confirm`, `swap`, `skip` for user review workflow
- **ScanProgress.Phase**: `hashing`, `embedding`, `grouping`, `complete`

### Structs
- **Photo**: Core photo metadata with quality metrics and computed hashes
- **GroupMember**: Junction record linking photos to duplicate groups
- **DuplicateGroup**: Collection of duplicate photos with keeper selection
- **DeletionLogEntry**: Audit trail for photo deletions
- **ScanProgress**: Real-time progress tracking for long-running scans
- **ScanResult**: Summary statistics after scan completion

## GRDB Record Pattern Decisions

### Hybrid Codable + GRDB Approach
The models use a hybrid approach:
1. All models conform to `Codable` for JSON serialization (API responses, state persistence)
2. Database-persisted models additionally conform to `FetchableRecord` and `PersistableRecord`

### Custom Row Initialization
`DuplicateGroup` requires special handling because:
- The `members` array is stored in a separate `group_members` table (normalized design)
- We provide a custom `init(row:)` that sets `members = []` for database reads
- Members are loaded separately via joins or subsequent queries

### Column Expressions
Each GRDB-persisted model defines a `Columns` enum with `ColumnExpression` conformance:
```swift
public enum Columns: String, ColumnExpression {
    case id, hash, embedding, qualityScore, pixelCount, fileSize, createdAt, indexedAt
}
```
This enables type-safe query building without string literals.

### MutablePersistableRecord vs PersistableRecord
- `Photo`, `GroupMember` use `PersistableRecord` (immutable after creation)
- `DuplicateGroup`, `DeletionLogEntry` use `MutablePersistableRecord` for auto-generated IDs (the `didInsert` callback)

## Design Decisions

### Optional vs Required Fields
Many `Photo` fields are optional to support incremental indexing:
- First pass: Basic metadata (id, createdAt, fileSize)
- Second pass: Hashes computed
- Third pass: Embeddings generated (full mode only)

### Computed Properties
`DuplicateGroup` provides convenience computed properties:
- `duplicatesToDelete`: Returns non-keeper members
- `keeper`: Returns the designated keeper member
- `estimatedSavings(photos:)`: Calculates space savings

### Date Handling
All dates use Foundation's `Date` type directly. GRDB handles serialization:
- Stored as Unix timestamps (Double) in SQLite
- Automatically converted on read/write

## Test Coverage
42 unit tests covering:
- Model initialization with various parameter combinations
- Codable round-trip encoding/decoding
- Computed properties (duplicatesToDelete, progress calculations)
- Edge cases (empty arrays, nil values, boundary conditions)
- GRDB table name verification

## Build Performance
- Clean build: ~2 seconds (models only)
- Full package build: ~1.7 seconds (incremental after Phase 1)
- Test execution: 0.01 seconds for 43 tests

## Potential Issues Identified
1. **Codable + GRDB Conflict**: When a struct has properties that shouldn't persist to the database (like `members` in `DuplicateGroup`), you must provide custom `encode(to:)` and `init(from:)` implementations. The automatic synthesis fails without them.

2. **CodingKeys Scope**: Private `CodingKeys` in extensions work for Codable but need careful handling with GRDB's separate encoding.

## Next Steps for Phase 3
- Implement `DatabaseManager` for schema creation and migrations
- Define SQL table schemas matching the model definitions
- Implement CRUD operations for all record types
