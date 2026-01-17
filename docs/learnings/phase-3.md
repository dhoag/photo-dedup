# Phase 3: Database Layer - Learnings

## Summary
Successfully implemented the database layer using GRDB with full CRUD operations, migrations, and comprehensive unit tests. All 72 tests pass (29 new database tests + 43 existing model tests).

## Components Implemented

### DatabaseManager
Central class managing SQLite database access:
- **Singleton pattern** with `shared` instance for production use
- **Injectable design** for testing with custom database paths
- **Lifecycle methods**: `open()` and `close()` for connection management
- **Statistics API** for monitoring database contents

### Database Schema
Four tables matching the Phase 2 models:

```sql
photos (
  id TEXT PRIMARY KEY,
  hash TEXT,
  embedding BLOB,
  qualityScore REAL,
  pixelCount INTEGER,
  fileSize INTEGER,
  createdAt DATETIME,
  indexedAt DATETIME
)

duplicate_groups (
  groupId INTEGER PRIMARY KEY,
  mode TEXT NOT NULL,
  similarity REAL,
  keeperId TEXT,
  createdAt DATETIME NOT NULL
)

group_members (
  groupId INTEGER NOT NULL,
  photoId TEXT NOT NULL,
  isKeeper BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (groupId, photoId)
)

deletion_log (
  photoId TEXT NOT NULL,
  deletedAt DATETIME NOT NULL,
  groupId INTEGER NOT NULL
)
```

### Performance Indexes
Two indexes for optimizing common queries:
- `idx_photos_hash`: Fast duplicate detection by hash value
- `idx_group_members_groupId`: Efficient member loading for groups

## GRDB Integration Patterns

### Configuration
```swift
public static func makeConfiguration(_ base: Configuration = Configuration()) -> Configuration {
    var config = base
    #if DEBUG
    config.publicStatementArguments = true
    #endif
    return config
}
```

### Migration Pattern
Using GRDB's `DatabaseMigrator` for schema evolution:
```swift
migrator.registerMigration("v1_createTables") { db in
    try db.create(table: "photos") { t in
        t.column("id", .text).primaryKey()
        // ...
    }
}
```

The `eraseDatabaseOnSchemaChange = true` flag in DEBUG mode simplifies development by recreating the database when schema changes.

### Read/Write Separation
All operations use GRDB's proper read/write APIs:
```swift
// Reads
try db.read { db in
    try Photo.fetchAll(db)
}

// Writes
try db.write { db in
    try photo.save(db)
}
```

### Transient Properties
`DuplicateGroup.members` is not stored in the groups table (normalized design). Members are:
1. Saved separately to `group_members` table during save
2. Loaded via a secondary query during fetch
3. Aggregated in memory after fetching

## CRUD Operations

### Photo Operations
- `savePhoto(_:)` / `savePhotos(_:)`: Insert or update (upsert)
- `fetchPhoto(id:)` / `fetchAllPhotos()`: Read operations
- `fetchPhotos(withHash:)`: Hash-based duplicate detection
- `deletePhoto(id:)`: Soft deletion
- `updatePhotoHash(id:hash:)` / `updatePhotoEmbedding(id:embedding:)`: Partial updates

### DuplicateGroup Operations
- `saveDuplicateGroup(_:)`: Saves group with all members in a transaction
- `fetchAllDuplicateGroups()`: Returns groups with members populated
- `fetchDuplicateGroup(id:)`: Single group lookup
- `deleteAllDuplicateGroups()`: Clears all groups and members
- `updateGroupKeeper(groupId:keeperId:)`: Swaps the keeper designation

### DeletionLogEntry Operations
- `saveDeletionLogEntry(_:)` / `saveDeletionLogEntries(_:)`: Audit logging
- `fetchAllDeletionLogEntries()` / `fetchDeletionLogEntries(forGroup:)`: Retrieval

## Error Handling

Custom `DatabaseError` enum for domain-specific errors:
- `databaseNotOpen`: Operations attempted before `open()` called
- `photoNotFound(String)`: Photo ID doesn't exist (for updates)
- `groupNotFound(Int64)`: Group ID doesn't exist (for updates)

## Testing Approach

### Test Isolation
Each test uses a unique temporary database:
```swift
testDatabasePath = tempDir
    .appendingPathComponent("photo-dedup-test-\(UUID().uuidString)")
    .appendingPathComponent("test.db")
    .path
```

### Cleanup
Tests clean up after themselves:
```swift
override func tearDownWithError() throws {
    databaseManager.close()
    try? FileManager.default.removeItem(atPath: directoryPath)
}
```

### Coverage
29 database tests covering:
- Database creation and directory creation
- Open/close lifecycle and idempotency
- All CRUD operations for each model type
- Error conditions (not found, database not open)
- Upsert behavior (insert vs update)
- Multi-record operations
- Statistics computation
- Migration verification

## Design Decisions

### Singleton vs Dependency Injection
The `DatabaseManager` supports both patterns:
- `DatabaseManager.shared` for simple production use
- `DatabaseManager(databasePath:)` for testing and alternative configurations

### Database Path
Default location follows macOS conventions:
```
~/Library/Application Support/photo-dedup/index.db
```
Directory is created automatically if it doesn't exist.

### Sendable Conformance
`DatabaseManager` conforms to `@unchecked Sendable` because GRDB's `DatabaseQueue` is thread-safe internally, but the class manages mutable state (the `dbWriter` property).

### Upsert Strategy
Photo saves use GRDB's `save()` method which:
1. Attempts INSERT
2. Falls back to UPDATE on conflict
This simplifies the "index or re-index" workflow.

## Performance Characteristics

- Build time: ~2 seconds (incremental)
- Test execution: 0.15 seconds for 29 database tests
- Database operations: Sub-millisecond for single record operations

## Potential Issues Identified

1. **Large Embeddings**: Vision embeddings are ~4KB per photo. With 100k photos, the database could reach 400MB+ just for embeddings. Consider:
   - Lazy loading embeddings
   - External blob storage for large libraries

2. **No Foreign Keys**: The schema doesn't enforce foreign key constraints. This is intentional for:
   - Performance (no FK checks on writes)
   - Flexibility (orphaned members are harmless)

3. **Manual Member Loading**: `fetchAllDuplicateGroups()` performs N+1 queries. For large numbers of groups, consider a JOIN-based approach or batch loading.

## Next Steps for Phase 4
- Implement PhotoKit integration for library access
- Create photo indexing pipeline (hash computation)
- Connect to database for persistence of indexed photos
