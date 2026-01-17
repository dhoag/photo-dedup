/// PhotoDedupCore - Shared library for duplicate photo detection
///
/// This module provides:
/// - Photo library access via PhotoKit
/// - Exact duplicate detection via SHA-256 hashing
/// - Visual similarity detection via Vision framework
/// - Quality scoring to determine which photo to keep
/// - SQLite persistence for scan results

public enum PhotoDedupCore {
    public static let version = "0.1.0"
}
