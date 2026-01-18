import Foundation
import CryptoKit
import Photos
import os.log

// MARK: - Hash Engine Errors

/// Errors that can occur during hash computation.
public enum HashEngineError: Error, LocalizedError {
    /// Failed to fetch image data for hashing.
    case imageDataFetchFailed(String)

    /// The hash computation was cancelled.
    case cancelled

    /// The image data is corrupted.
    case corruptedImage(String)

    public var errorDescription: String? {
        switch self {
        case .imageDataFetchFailed(let identifier):
            return "Failed to fetch image data for hashing: \(identifier)"
        case .cancelled:
            return "Hash computation was cancelled"
        case .corruptedImage(let identifier):
            return "Image data is corrupted: \(identifier)"
        }
    }
}

// MARK: - Hash Result

/// Result of computing a hash for a single asset.
public struct HashResult: Sendable {
    /// The asset's local identifier.
    public let assetId: String

    /// The computed SHA-256 hash as a hex string (nil if computation failed).
    public let hash: String?

    /// Error message if computation failed.
    public let error: String?

    /// Whether the image was incomplete (iCloud fallback used).
    public let isIncomplete: Bool

    /// Whether a thumbnail was used for hashing.
    public let usedThumbnail: Bool

    public init(
        assetId: String,
        hash: String?,
        error: String? = nil,
        isIncomplete: Bool = false,
        usedThumbnail: Bool = false
    ) {
        self.assetId = assetId
        self.hash = hash
        self.error = error
        self.isIncomplete = isIncomplete
        self.usedThumbnail = usedThumbnail
    }
}

/// Result of batch hash computation including failures.
public struct BatchHashResult: Sendable {
    /// Successfully computed hashes (photo ID -> hash)
    public let hashes: [String: String]

    /// Failed photos (photo ID -> error message)
    public let failures: [String: String]

    public init(hashes: [String: String], failures: [String: String]) {
        self.hashes = hashes
        self.failures = failures
    }
}

// MARK: - Hash Engine

/// Engine for computing SHA-256 hashes of photo data for exact duplicate detection.
///
/// The HashEngine provides:
/// - Fast, deterministic SHA-256 hashing using CryptoKit
/// - Batch processing with progress reporting
/// - Concurrent processing for optimal performance
/// - Duplicate grouping based on matching hashes
public final class HashEngine: @unchecked Sendable {

    // MARK: - Singleton

    /// Shared singleton instance.
    public static let shared = HashEngine()

    // MARK: - Properties

    /// Logger for debugging and error reporting.
    private let logger = Logger(subsystem: "com.photo-dedup", category: "HashEngine")

    /// Maximum number of concurrent hash operations.
    /// Tuned for optimal performance on modern Macs while avoiding memory pressure.
    public static let maxConcurrency = 8

    // MARK: - Initialization

    /// Creates a new HashEngine instance.
    public init() {}

    // MARK: - Core Hashing

    /// Computes a SHA-256 hash for the given data.
    ///
    /// This method is deterministic: the same data will always produce the same hash.
    /// The hash is returned as a lowercase hexadecimal string (64 characters).
    ///
    /// - Parameter data: The data to hash.
    /// - Returns: The SHA-256 hash as a 64-character lowercase hex string.
    public func computeHash(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Batch Processing

    /// Computes hashes for multiple PHAssets concurrently.
    ///
    /// This method efficiently processes large numbers of photos using concurrent
    /// operations while respecting memory constraints. Progress is reported via
    /// the callback.
    ///
    /// For Live Photos, only the still image component is hashed.
    ///
    /// - Parameters:
    ///   - assets: The PHAssets to compute hashes for.
    ///   - photoLibrary: The PhotoLibraryManager to use for fetching image data.
    ///   - progress: A callback reporting (completed, total) counts.
    ///   - errorReport: Optional error report to track issues.
    /// - Returns: A dictionary mapping asset.localIdentifier to hash string.
    /// - Throws: HashEngineError if a critical error occurs.
    public func computeHashes(
        for assets: [PHAsset],
        using photoLibrary: PhotoLibraryManager,
        progress: @escaping (Int, Int) -> Void,
        errorReport: ThreadSafeErrorReport? = nil
    ) async throws -> BatchHashResult {
        let total = assets.count
        guard total > 0 else {
            progress(0, 0)
            return BatchHashResult(hashes: [:], failures: [:])
        }

        // Report initial progress
        progress(0, total)

        // Use a thread-safe dictionary for collecting results
        let results = SafeDictionary<String, String>()
        let failedPhotos = SafeDictionary<String, String>()  // Track failed photos: id -> error
        let completedCount = SafeCounter()

        // Progress throttling - don't update too frequently
        let lastProgressUpdate = SafeDate()
        let progressThrottleInterval: TimeInterval = 0.1 // 100ms minimum between updates

        // Process assets concurrently with limited parallelism
        await withTaskGroup(of: HashResult.self) { group in
            var activeCount = 0
            var assetIndex = 0

            while assetIndex < assets.count || activeCount > 0 {
                // Check for cancellation
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }

                // Add tasks up to max concurrency
                while activeCount < Self.maxConcurrency && assetIndex < assets.count {
                    let asset = assets[assetIndex]
                    assetIndex += 1
                    activeCount += 1

                    group.addTask {
                        // Check cancellation before starting work
                        if Task.isCancelled {
                            return HashResult(assetId: asset.localIdentifier, hash: nil, error: "Cancelled")
                        }
                        // Yield to allow other tasks to run (rate limiting)
                        await Task.yield()
                        return await self.computeHashForAsset(asset, using: photoLibrary, errorReport: errorReport)
                    }
                }

                // Wait for a task to complete
                if let result = await group.next() {
                    activeCount -= 1

                    if let hash = result.hash {
                        results.set(hash, for: result.assetId)
                    } else if let error = result.error, error != "Cancelled" {
                        failedPhotos.set(error, for: result.assetId)
                        SessionLogger.shared.logPhotoError(photoId: result.assetId, errorMessage: error)
                    }

                    let completed = completedCount.increment()

                    // Throttle progress updates
                    let now = Date()
                    if now.timeIntervalSince(lastProgressUpdate.value) >= progressThrottleInterval || completed == total {
                        lastProgressUpdate.value = now
                        progress(completed, total)
                    }
                }
            }
        }

        // Log summary of failed photos
        let failures = failedPhotos.dictionary
        if !failures.isEmpty {
            logger.warning("Hash computation failed for \(failures.count) photos")
        }

        return BatchHashResult(hashes: results.dictionary, failures: failures)
    }

    /// Computes hashes with extended result including metadata.
    ///
    /// This method returns additional information about the processing results,
    /// including which photos were incomplete or used thumbnails.
    ///
    /// - Parameters:
    ///   - assets: The PHAssets to compute hashes for.
    ///   - photoLibrary: The PhotoLibraryManager to use for fetching image data.
    ///   - progress: A callback reporting (completed, total) counts.
    ///   - errorReport: Optional error report to track issues.
    /// - Returns: A tuple containing (hashes dictionary, incomplete photo IDs, thumbnail photo IDs).
    public func computeHashesExtended(
        for assets: [PHAsset],
        using photoLibrary: PhotoLibraryManager,
        progress: @escaping (Int, Int) -> Void,
        errorReport: ThreadSafeErrorReport? = nil
    ) async throws -> (hashes: [String: String], incompleteIds: Set<String>, thumbnailIds: Set<String>) {
        let total = assets.count
        guard total > 0 else {
            progress(0, 0)
            return ([:], [], [])
        }

        progress(0, total)

        let results = SafeDictionary<String, String>()
        let incompleteIds = SafeSet<String>()
        let thumbnailIds = SafeSet<String>()
        let completedCount = SafeCounter()
        let lastProgressUpdate = SafeDate()
        let progressThrottleInterval: TimeInterval = 0.1

        await withTaskGroup(of: HashResult.self) { group in
            var activeCount = 0
            var assetIndex = 0

            while assetIndex < assets.count || activeCount > 0 {
                while activeCount < Self.maxConcurrency && assetIndex < assets.count {
                    let asset = assets[assetIndex]
                    assetIndex += 1
                    activeCount += 1

                    group.addTask {
                        await Task.yield()
                        return await self.computeHashForAsset(asset, using: photoLibrary, errorReport: errorReport)
                    }
                }

                if let result = await group.next() {
                    activeCount -= 1

                    if let hash = result.hash {
                        results.set(hash, for: result.assetId)

                        if result.isIncomplete {
                            incompleteIds.insert(result.assetId)
                        }
                        if result.usedThumbnail {
                            thumbnailIds.insert(result.assetId)
                        }
                    } else if let error = result.error {
                        self.logger.warning("Failed to hash asset \(result.assetId): \(error)")
                        SessionLogger.shared.logPhotoError(photoId: result.assetId, errorMessage: error)
                    }

                    let completed = completedCount.increment()

                    let now = Date()
                    if now.timeIntervalSince(lastProgressUpdate.value) >= progressThrottleInterval || completed == total {
                        lastProgressUpdate.value = now
                        progress(completed, total)
                    }
                }
            }
        }

        return (results.dictionary, incompleteIds.set, thumbnailIds.set)
    }

    /// Computes hash for a single asset, handling errors gracefully.
    private func computeHashForAsset(
        _ asset: PHAsset,
        using photoLibrary: PhotoLibraryManager,
        errorReport: ThreadSafeErrorReport? = nil
    ) async -> HashResult {
        do {
            // Use the fallback method that handles iCloud and corrupted images
            let fetchResult = try await photoLibrary.fetchImageDataWithFallback(
                for: asset,
                allowThumbnailFallback: true,
                errorReport: errorReport
            )

            let hash = computeHash(for: fetchResult.data)

            return HashResult(
                assetId: asset.localIdentifier,
                hash: hash,
                error: nil,
                isIncomplete: fetchResult.isIncomplete,
                usedThumbnail: fetchResult.usedThumbnail
            )
        } catch let error as PhotoLibraryError {
            // Handle specific photo library errors
            switch error {
            case .corruptedImage:
                errorReport?.addCorruptedImage(id: asset.localIdentifier)
                SessionLogger.shared.logCorruptedImage(photoId: asset.localIdentifier, errorMessage: error.localizedDescription)
                return HashResult(
                    assetId: asset.localIdentifier,
                    hash: nil,
                    error: "Corrupted image - skipped"
                )

            case .permissionRevoked:
                // This is a critical error that should stop processing
                return HashResult(
                    assetId: asset.localIdentifier,
                    hash: nil,
                    error: "Permission revoked"
                )

            default:
                errorReport?.addFailedPhoto(id: asset.localIdentifier, error: error.localizedDescription)
                return HashResult(
                    assetId: asset.localIdentifier,
                    hash: nil,
                    error: error.localizedDescription
                )
            }
        } catch {
            errorReport?.addFailedPhoto(id: asset.localIdentifier, error: error.localizedDescription)
            return HashResult(
                assetId: asset.localIdentifier,
                hash: nil,
                error: error.localizedDescription
            )
        }
    }

    // MARK: - Duplicate Detection

    /// Groups photo IDs by their hash values to find exact duplicates.
    ///
    /// This method takes a dictionary of photo IDs to hashes and returns groups
    /// of photo IDs that share the same hash (i.e., are exact duplicates).
    /// Only groups with 2 or more photos are returned.
    ///
    /// - Parameter hashes: A dictionary mapping photo IDs to their SHA-256 hashes.
    /// - Returns: An array of duplicate groups, where each group is an array of photo IDs
    ///            that share the same hash. Empty if no duplicates found.
    public func findDuplicatesByHash(_ hashes: [String: String]) -> [[String]] {
        guard !hashes.isEmpty else { return [] }

        // Group photo IDs by their hash
        var hashToPhotoIds: [String: [String]] = [:]
        hashToPhotoIds.reserveCapacity(hashes.count)

        for (photoId, hash) in hashes {
            hashToPhotoIds[hash, default: []].append(photoId)
        }

        // Filter to only groups with 2+ photos (actual duplicates)
        let duplicateGroups = hashToPhotoIds.values
            .filter { $0.count >= 2 }
            .map { $0.sorted() } // Sort for consistent ordering

        // Sort groups by first photo ID for consistent ordering
        return duplicateGroups.sorted { $0.first ?? "" < $1.first ?? "" }
    }

    // MARK: - Convenience Methods

    /// Computes hashes and finds duplicates in a single operation.
    ///
    /// This is a convenience method that combines `computeHashes` and
    /// `findDuplicatesByHash` for common use cases.
    ///
    /// - Parameters:
    ///   - assets: The PHAssets to process.
    ///   - photoLibrary: The PhotoLibraryManager to use for fetching image data.
    ///   - progress: A callback reporting (completed, total) counts.
    /// - Returns: A tuple of (hashes dictionary, duplicate groups).
    /// - Throws: HashEngineError if a critical error occurs.
    public func findExactDuplicates(
        in assets: [PHAsset],
        using photoLibrary: PhotoLibraryManager,
        progress: @escaping (Int, Int) -> Void
    ) async throws -> (hashes: [String: String], duplicateGroups: [[String]]) {
        let result = try await computeHashes(for: assets, using: photoLibrary, progress: progress)
        let groups = findDuplicatesByHash(result.hashes)
        return (result.hashes, groups)
    }
}

// MARK: - Thread-Safe Helpers

/// A thread-safe dictionary wrapper for concurrent access.
private final class SafeDictionary<Key: Hashable, Value>: @unchecked Sendable {
    private var storage: [Key: Value] = [:]
    private let lock = NSLock()

    func set(_ value: Value, for key: Key) {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = value
    }

    var dictionary: [Key: Value] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// A thread-safe counter for tracking progress.
private final class SafeCounter: @unchecked Sendable {
    private var value: Int = 0
    private let lock = NSLock()

    /// Increments the counter and returns the new value.
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

/// A thread-safe set wrapper for concurrent access.
private final class SafeSet<Element: Hashable>: @unchecked Sendable {
    private var storage: Set<Element> = []
    private let lock = NSLock()

    func insert(_ element: Element) {
        lock.lock()
        defer { lock.unlock() }
        storage.insert(element)
    }

    var set: Set<Element> {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// A thread-safe date wrapper for progress throttling.
private final class SafeDate: @unchecked Sendable {
    var value: Date = Date.distantPast
    private let lock = NSLock()

    init() {}

    func update(_ newValue: Date) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }

    var current: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
