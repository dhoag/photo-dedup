import Foundation
import GRDB

// MARK: - Detection Mode

/// Determines which duplicate detection algorithm to use
public enum DetectionMode: String, Codable, CaseIterable {
    /// Find only exact duplicates using SHA-256 hash matching
    /// Fast: ~5 minutes for 100k photos
    case exact

    /// Find exact duplicates AND visually similar photos using Vision embeddings
    /// Slower: ~30-60 minutes for 100k photos
    case full
}

// MARK: - Review Actions

/// Actions available when reviewing a duplicate group
public enum ReviewAction: String, Codable {
    /// Confirm the suggested keeper and mark others for deletion
    case confirm

    /// Swap to a different photo as the keeper
    case swap

    /// Skip this group without making a decision
    case skip
}

// MARK: - Protection Status

/// Indicates whether a duplicate group is protected from deletion
public enum ProtectionStatus: String, Codable, CaseIterable {
    /// Default state - group can be processed normally
    case none

    /// Group is protected - all photos in this group are preserved
    case protected
}

// MARK: - Photo

/// Represents a photo in the library with its computed metadata
public struct Photo: Identifiable, Codable, Equatable, Hashable {
    /// PhotoKit localIdentifier - unique within the Photos library
    public let id: String

    /// SHA-256 hash of the image data (nil if not yet computed)
    public var hash: String?

    /// Vision framework feature vector for similarity comparison (nil if not computed)
    public var embedding: Data?

    /// Computed quality score from 0-1 (nil if not computed)
    public var qualityScore: Double?

    /// Total pixel count (width * height)
    public var pixelCount: Int?

    /// File size in bytes
    public var fileSize: Int64?

    /// Original creation date from photo metadata
    public var createdAt: Date?

    /// When this photo was last modified in Photos.app
    public var modificationDate: Date?

    /// When this photo was last indexed by photo-dedup
    public var indexedAt: Date?

    /// Whether this photo is a Live Photo
    public var isLivePhoto: Bool

    /// Whether this photo is a RAW image
    public var isRAW: Bool

    /// Whether this photo's data is incomplete (e.g., iCloud download failed)
    public var isIncomplete: Bool

    /// Whether a thumbnail was used for hashing (instead of full-size image)
    public var usedThumbnail: Bool

    /// The paired photo ID (for RAW+JPEG pairs)
    public var pairedPhotoId: String?

    public init(
        id: String,
        hash: String? = nil,
        embedding: Data? = nil,
        qualityScore: Double? = nil,
        pixelCount: Int? = nil,
        fileSize: Int64? = nil,
        createdAt: Date? = nil,
        modificationDate: Date? = nil,
        indexedAt: Date? = nil,
        isLivePhoto: Bool = false,
        isRAW: Bool = false,
        isIncomplete: Bool = false,
        usedThumbnail: Bool = false,
        pairedPhotoId: String? = nil
    ) {
        self.id = id
        self.hash = hash
        self.embedding = embedding
        self.qualityScore = qualityScore
        self.pixelCount = pixelCount
        self.fileSize = fileSize
        self.createdAt = createdAt
        self.modificationDate = modificationDate
        self.indexedAt = indexedAt
        self.isLivePhoto = isLivePhoto
        self.isRAW = isRAW
        self.isIncomplete = isIncomplete
        self.usedThumbnail = usedThumbnail
        self.pairedPhotoId = pairedPhotoId
    }
}

// MARK: - GRDB Record Conformance for Photo

extension Photo: FetchableRecord, PersistableRecord {
    public static var databaseTableName: String { "photos" }

    public enum Columns: String, ColumnExpression {
        case id, hash, embedding, qualityScore, pixelCount, fileSize, createdAt, modificationDate, indexedAt
        case isLivePhoto, isRAW, isIncomplete, usedThumbnail, pairedPhotoId
    }
}

// MARK: - Duplicate Group

/// A group of photos identified as duplicates of each other
public struct DuplicateGroup: Identifiable, Equatable {
    /// Unique identifier for this group
    public let groupId: Int64

    /// How this group was detected
    public let mode: DetectionMode

    /// Similarity score for visual matches (nil for exact matches)
    public var similarity: Double?

    /// The photo ID that should be kept
    public var keeperId: String?

    /// When this group was created
    public let createdAt: Date

    /// Protection status of this group
    public var protectionStatus: ProtectionStatus

    /// Members of this group (transient, not stored in groups table)
    public var members: [GroupMember]

    public var id: Int64 { groupId }

    public init(
        groupId: Int64,
        mode: DetectionMode,
        similarity: Double? = nil,
        keeperId: String? = nil,
        createdAt: Date = Date(),
        protectionStatus: ProtectionStatus = .none,
        members: [GroupMember] = []
    ) {
        self.groupId = groupId
        self.mode = mode
        self.similarity = similarity
        self.keeperId = keeperId
        self.createdAt = createdAt
        self.protectionStatus = protectionStatus
        self.members = members
    }

    /// Photos that would be deleted (all except the keeper)
    public var duplicatesToDelete: [GroupMember] {
        members.filter { !$0.isKeeper }
    }

    /// The member marked as keeper
    public var keeper: GroupMember? {
        members.first { $0.isKeeper }
    }

    /// Total storage that would be freed by deleting duplicates
    public func estimatedSavings(photos: [String: Photo]) -> Int64 {
        duplicatesToDelete.compactMap { photos[$0.photoId]?.fileSize }.reduce(0, +)
    }
}

// MARK: - DuplicateGroup Codable Conformance

extension DuplicateGroup: Codable {
    // Custom coding keys to handle the transient `members` property
    private enum CodingKeys: String, CodingKey {
        case groupId, mode, similarity, keeperId, createdAt, protectionStatus, members
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.groupId = try container.decode(Int64.self, forKey: .groupId)
        self.mode = try container.decode(DetectionMode.self, forKey: .mode)
        self.similarity = try container.decodeIfPresent(Double.self, forKey: .similarity)
        self.keeperId = try container.decodeIfPresent(String.self, forKey: .keeperId)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        // Default to .none for backward compatibility with existing data
        self.protectionStatus = try container.decodeIfPresent(ProtectionStatus.self, forKey: .protectionStatus) ?? .none
        self.members = try container.decodeIfPresent([GroupMember].self, forKey: .members) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(groupId, forKey: .groupId)
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(similarity, forKey: .similarity)
        try container.encodeIfPresent(keeperId, forKey: .keeperId)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(protectionStatus, forKey: .protectionStatus)
        try container.encode(members, forKey: .members)
    }
}

// MARK: - GRDB Record Conformance for DuplicateGroup

extension DuplicateGroup: FetchableRecord, PersistableRecord {
    public static var databaseTableName: String { "duplicate_groups" }

    public enum Columns: String, ColumnExpression {
        case groupId, mode, similarity, keeperId, createdAt, protectionStatus
    }

    public init(row: Row) throws {
        self.groupId = row[Columns.groupId]
        self.mode = DetectionMode(rawValue: row[Columns.mode]) ?? .exact
        self.similarity = row[Columns.similarity]
        self.keeperId = row[Columns.keeperId]
        self.createdAt = row[Columns.createdAt]
        // Default to .none for backward compatibility with existing databases
        let protectionStatusRaw: String? = row[Columns.protectionStatus]
        self.protectionStatus = protectionStatusRaw.flatMap { ProtectionStatus(rawValue: $0) } ?? .none
        self.members = [] // Loaded separately via join
    }

    public func encode(to container: inout PersistenceContainer) throws {
        container[Columns.groupId] = groupId
        container[Columns.mode] = mode.rawValue
        container[Columns.similarity] = similarity
        container[Columns.keeperId] = keeperId
        container[Columns.createdAt] = createdAt
        container[Columns.protectionStatus] = protectionStatus.rawValue
        // members are stored in group_members table, not here
    }
}

// MARK: - Group Member

/// A photo that belongs to a duplicate group
public struct GroupMember: Codable, Equatable, Hashable {
    /// The duplicate group this photo belongs to
    public let groupId: Int64

    /// The photo's identifier
    public let photoId: String

    /// Whether this photo is the keeper (highest quality)
    public var isKeeper: Bool

    /// Why the algorithm chose to keep this photo. Nil for other photos and manual choices.
    public var keeperReason: String?

    public init(groupId: Int64, photoId: String, isKeeper: Bool = false, keeperReason: String? = nil) {
        self.groupId = groupId
        self.photoId = photoId
        self.isKeeper = isKeeper
        self.keeperReason = keeperReason
    }
}

// MARK: - GRDB Record Conformance for GroupMember

extension GroupMember: FetchableRecord, PersistableRecord {
    public static var databaseTableName: String { "group_members" }

    public enum Columns: String, ColumnExpression {
        case groupId, photoId, isKeeper, keeperReason
    }
}

// MARK: - Deletion Log Entry

/// Records when a photo was deleted for audit purposes
public struct DeletionLogEntry: Codable, Equatable {
    /// The deleted photo's identifier
    public let photoId: String

    /// When the photo was deleted
    public let deletedAt: Date

    /// The duplicate group this deletion was part of
    public let groupId: Int64

    /// File size of the deleted photo in bytes (for GB tracking)
    public let fileSize: Int64

    public init(photoId: String, deletedAt: Date = Date(), groupId: Int64, fileSize: Int64 = 0) {
        self.photoId = photoId
        self.deletedAt = deletedAt
        self.groupId = groupId
        self.fileSize = fileSize
    }
}

// MARK: - GRDB Record Conformance for DeletionLogEntry

extension DeletionLogEntry: FetchableRecord, PersistableRecord {
    public static var databaseTableName: String { "deletion_log" }

    public enum Columns: String, ColumnExpression {
        case photoId, deletedAt, groupId, fileSize
    }
}

// MARK: - Scan Progress

/// Tracks the progress of a library scan
public struct ScanProgress: Codable, Equatable {
    /// Total number of photos to process
    public let totalPhotos: Int

    /// Number of photos processed so far
    public var processedPhotos: Int

    /// Current phase of the scan
    public var phase: Phase

    /// When the scan started
    public let startedAt: Date

    /// Estimated completion time
    public var estimatedCompletion: Date?

    /// Last checkpoint (photo ID) for resume capability
    public var lastCheckpoint: String?

    /// Number of photos with cached hashes (incremental scan)
    public var cachedHashCount: Int = 0

    /// Number of photos that need new hashes (incremental scan)
    public var newHashCount: Int = 0

    /// Number of photos with cached embeddings (incremental scan)
    public var cachedEmbeddingCount: Int = 0

    /// Number of photos that need new embeddings (incremental scan)
    public var newEmbeddingCount: Int = 0

    /// Estimated time for loading phase (based on photo count and rate)
    public var estimatedLoadTime: TimeInterval?

    /// When the loading phase started (for time-based progress)
    public var loadingStartedAt: Date?

    public enum Phase: String, Codable {
        case preparing      // Initial setup (fast)
        case loading        // Loading photo IDs from library (time-based progress)
        case loadingModels  // Loading photo metadata (PHAssetResource calls)
        case hashing        // Loading image data and computing hashes
        case embedding
        case grouping
        case complete
    }

    public var progress: Double {
        guard totalPhotos > 0 else { return 0 }
        return Double(processedPhotos) / Double(totalPhotos)
    }

    public var photosRemaining: Int {
        max(0, totalPhotos - processedPhotos)
    }

    public init(
        totalPhotos: Int,
        processedPhotos: Int = 0,
        phase: Phase = .hashing,
        startedAt: Date = Date(),
        estimatedCompletion: Date? = nil,
        lastCheckpoint: String? = nil,
        cachedHashCount: Int = 0,
        newHashCount: Int = 0,
        cachedEmbeddingCount: Int = 0,
        newEmbeddingCount: Int = 0,
        estimatedLoadTime: TimeInterval? = nil,
        loadingStartedAt: Date? = nil
    ) {
        self.totalPhotos = totalPhotos
        self.processedPhotos = processedPhotos
        self.phase = phase
        self.startedAt = startedAt
        self.estimatedCompletion = estimatedCompletion
        self.lastCheckpoint = lastCheckpoint
        self.cachedHashCount = cachedHashCount
        self.newHashCount = newHashCount
        self.cachedEmbeddingCount = cachedEmbeddingCount
        self.newEmbeddingCount = newEmbeddingCount
        self.estimatedLoadTime = estimatedLoadTime
        self.loadingStartedAt = loadingStartedAt
    }
}

// MARK: - Scan Result

/// Summary of a completed scan
public struct ScanResult: Codable, Equatable {
    /// Total photos in the library
    public let totalPhotos: Int

    /// Number of duplicate groups found
    public let duplicateGroupCount: Int

    /// Total number of duplicate photos (excluding keepers)
    public let duplicatePhotoCount: Int

    /// Estimated storage that could be freed
    public let estimatedSavings: Int64

    /// Detection mode used
    public let mode: DetectionMode

    /// Similarity threshold used (for full mode)
    public let similarityThreshold: Double?

    /// How long the scan took
    public let duration: TimeInterval

    /// When the scan completed
    public let completedAt: Date

    /// Photos that failed to hash (maps photo ID to error message)
    public let failedPhotos: [String: String]

    public init(
        totalPhotos: Int,
        duplicateGroupCount: Int,
        duplicatePhotoCount: Int,
        estimatedSavings: Int64,
        mode: DetectionMode,
        similarityThreshold: Double?,
        duration: TimeInterval,
        completedAt: Date = Date(),
        failedPhotos: [String: String] = [:]
    ) {
        self.totalPhotos = totalPhotos
        self.duplicateGroupCount = duplicateGroupCount
        self.duplicatePhotoCount = duplicatePhotoCount
        self.estimatedSavings = estimatedSavings
        self.mode = mode
        self.similarityThreshold = similarityThreshold
        self.duration = duration
        self.completedAt = completedAt
        self.failedPhotos = failedPhotos
    }
}
