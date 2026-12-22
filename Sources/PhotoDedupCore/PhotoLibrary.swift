import Foundation
import Photos
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#endif

// MARK: - Photo Metadata

/// Metadata extracted from a PHAsset for use in duplicate detection.
public struct PhotoMetadata: Equatable, Sendable {
    /// Width in pixels.
    public let pixelWidth: Int

    /// Height in pixels.
    public let pixelHeight: Int

    /// Original creation date from photo metadata.
    public let creationDate: Date?

    /// When the photo was last modified in Photos.app.
    public let modificationDate: Date?

    /// File size in bytes (may be nil for iCloud-only assets).
    public let fileSize: Int64?

    /// Whether the asset is stored only in iCloud.
    public let isCloudAsset: Bool

    /// Whether the asset is a Live Photo.
    public let isLivePhoto: Bool

    /// Whether the asset is a RAW photo.
    public let isRAW: Bool

    /// The burst identifier if this photo is part of a burst.
    public let burstIdentifier: String?

    /// The original filename of the photo.
    public let originalFilename: String?

    /// The uniform type identifier of the photo (e.g., "public.heic", "com.adobe.raw-image").
    public let uniformTypeIdentifier: String?

    public init(
        pixelWidth: Int,
        pixelHeight: Int,
        creationDate: Date? = nil,
        modificationDate: Date? = nil,
        fileSize: Int64? = nil,
        isCloudAsset: Bool = false,
        isLivePhoto: Bool = false,
        isRAW: Bool = false,
        burstIdentifier: String? = nil,
        originalFilename: String? = nil,
        uniformTypeIdentifier: String? = nil
    ) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.fileSize = fileSize
        self.isCloudAsset = isCloudAsset
        self.isLivePhoto = isLivePhoto
        self.isRAW = isRAW
        self.burstIdentifier = burstIdentifier
        self.originalFilename = originalFilename
        self.uniformTypeIdentifier = uniformTypeIdentifier
    }

    /// Total pixel count (width * height).
    public var pixelCount: Int {
        pixelWidth * pixelHeight
    }

    /// Whether this photo might be paired with a RAW/JPEG counterpart.
    public var mightHavePairedPhoto: Bool {
        isRAW || burstIdentifier != nil
    }
}

// MARK: - Photo Library Errors

/// Errors that can occur during Photos library operations.
public enum PhotoLibraryError: Error, LocalizedError {
    /// User denied access to the Photos library.
    case authorizationDenied

    /// User has restricted (parental control) access to Photos.
    case authorizationRestricted

    /// Authorization status is unknown or not determined.
    case authorizationNotDetermined

    /// Could not fetch image data for the asset.
    case imageDataFetchFailed(String)

    /// The requested asset was not found.
    case assetNotFound(String)

    /// Could not generate a thumbnail for the asset.
    case thumbnailGenerationFailed(String)

    /// The photo's date could not be changed.
    case dateChangeFailed(String)

    /// Photo deletion failed.
    case deletionFailed(String)

    /// User cancelled the deletion confirmation dialog.
    case deletionCancelled

    /// The image data is corrupted or unreadable.
    case corruptedImage(String)

    /// The asset is only available in iCloud and could not be downloaded.
    case iCloudDownloadFailed(String)

    /// Permission was revoked during operation.
    case permissionRevoked

    /// An unexpected error occurred.
    case unexpected(String)

    public var errorDescription: String? {
        switch self {
        case .authorizationDenied:
            return "Access to Photos library was denied."
        case .authorizationRestricted:
            return "Access to Photos library is restricted by parental controls."
        case .authorizationNotDetermined:
            return "Photos authorization has not been requested yet."
        case .imageDataFetchFailed(let identifier):
            return "Failed to fetch image data for photo: \(identifier)"
        case .assetNotFound(let identifier):
            return "Photo not found in library: \(identifier)"
        case .thumbnailGenerationFailed(let identifier):
            return "Failed to generate thumbnail for photo: \(identifier)"
        case .dateChangeFailed(let message):
            return "Could not change the date: \(message)"
        case .deletionFailed(let message):
            return "Photo deletion failed: \(message)"
        case .deletionCancelled:
            return "Photo deletion was cancelled."
        case .corruptedImage(let identifier):
            return "Image data is corrupted or unreadable: \(identifier)"
        case .iCloudDownloadFailed(let identifier):
            return "Could not download photo from iCloud: \(identifier)"
        case .permissionRevoked:
            return "Photos library access was revoked. Please grant access again."
        case .unexpected(let message):
            return "Unexpected error: \(message)"
        }
    }

    /// Provides actionable recovery suggestions for the error.
    public var recoverySuggestion: String? {
        switch self {
        case .authorizationDenied:
            return "Open System Settings > Privacy & Security > Photos and enable access for this app."
        case .authorizationRestricted:
            return "Contact your device administrator to remove the restriction."
        case .authorizationNotDetermined:
            return "The app will request permission when you start a scan."
        case .imageDataFetchFailed:
            return "Try re-syncing your Photos library or restarting the app."
        case .assetNotFound:
            return "The photo may have been deleted. Try running a new scan."
        case .thumbnailGenerationFailed:
            return "The photo may be corrupted. Try opening it in the Photos app."
        case .dateChangeFailed:
            return "Change the date in the Photos app instead."
        case .deletionFailed:
            return "Make sure you have permission to delete photos. Try again later."
        case .deletionCancelled:
            return nil  // User action, no recovery needed
        case .corruptedImage:
            return "The photo is damaged and cannot be processed. It will be skipped."
        case .iCloudDownloadFailed:
            return "Check your internet connection and iCloud status. The photo will be processed with a thumbnail."
        case .permissionRevoked:
            return "Open System Settings > Privacy & Security > Photos and re-enable access."
        case .unexpected:
            return "Try restarting the app. If the problem persists, check the logs."
        }
    }

    /// Returns the URL to open System Settings to the Photos privacy section.
    public static var systemSettingsURL: URL? {
        #if os(macOS)
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")
        #else
        return nil
        #endif
    }
}

// MARK: - Photo Fetch Result

/// Result of fetching image data, including fallback handling.
public struct PhotoFetchResult: Sendable {
    /// The fetched image data.
    public let data: Data

    /// Whether a thumbnail was used instead of full-size image.
    public let usedThumbnail: Bool

    /// Whether the photo is marked as incomplete (iCloud download failed).
    public let isIncomplete: Bool

    /// The source of the data.
    public let source: PhotoDataSource

    public init(data: Data, usedThumbnail: Bool = false, isIncomplete: Bool = false, source: PhotoDataSource = .local) {
        self.data = data
        self.usedThumbnail = usedThumbnail
        self.isIncomplete = isIncomplete
        self.source = source
    }
}

/// Source of photo data.
public enum PhotoDataSource: String, Sendable {
    case local
    case iCloud
    case thumbnail
}

// MARK: - PhotoLibraryManager

/// Manages access to the macOS Photos library via PhotoKit.
///
/// PhotoLibraryManager provides:
/// - Authorization handling for Photos library access
/// - Batch fetching of photos with memory-efficient pagination
/// - Full-resolution image data retrieval for hashing
/// - Thumbnail generation for UI display
/// - Photo metadata extraction
/// - Photo deletion (sends to Trash)
public final class PhotoLibraryManager: @unchecked Sendable {

    // MARK: - Singleton

    /// Shared singleton instance.
    public static let shared = PhotoLibraryManager()

    // MARK: - Constants

    /// Number of assets to fetch per batch for memory efficiency.
    public static let batchSize = 500

    // MARK: - Properties

    /// The shared PHPhotoLibrary instance.
    private let photoLibrary: PHPhotoLibrary

    /// The image manager for fetching image data.
    private let imageManager: PHCachingImageManager

    // MARK: - Initialization

    /// Creates a PhotoLibraryManager.
    /// - Parameter photoLibrary: The photo library instance to use (defaults to shared).
    public init(photoLibrary: PHPhotoLibrary = .shared()) {
        self.photoLibrary = photoLibrary
        self.imageManager = PHCachingImageManager()
    }

    // MARK: - Authorization

    /// Current authorization status for accessing the Photos library.
    public var authorizationStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// Requests authorization to access the Photos library.
    ///
    /// This method presents a system dialog asking the user for permission if
    /// authorization has not been determined. If already authorized, it returns
    /// immediately.
    ///
    /// - Throws: `PhotoLibraryError.authorizationDenied` if the user denies access,
    ///           `PhotoLibraryError.authorizationRestricted` if access is restricted.
    @MainActor
    public func requestAuthorization() async throws {
        let currentStatus = authorizationStatus

        switch currentStatus {
        case .authorized, .limited:
            // Already authorized
            return

        case .denied:
            throw PhotoLibraryError.authorizationDenied

        case .restricted:
            throw PhotoLibraryError.authorizationRestricted

        case .notDetermined:
            // Request authorization
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)

            switch status {
            case .authorized, .limited:
                return
            case .denied:
                throw PhotoLibraryError.authorizationDenied
            case .restricted:
                throw PhotoLibraryError.authorizationRestricted
            case .notDetermined:
                throw PhotoLibraryError.authorizationNotDetermined
            @unknown default:
                throw PhotoLibraryError.unexpected("Unknown authorization status")
            }

        @unknown default:
            throw PhotoLibraryError.unexpected("Unknown authorization status")
        }
    }

    /// Checks if the library is currently authorized for access.
    public var isAuthorized: Bool {
        let status = authorizationStatus
        return status == .authorized || status == .limited
    }

    // MARK: - Fetching Photos

    /// Returns the total count of photos in the library.
    ///
    /// This is a fast operation that doesn't load the assets into memory.
    ///
    /// - Returns: The number of photos (not videos) in the library.
    public func fetchPhotoCount() -> Int {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        return result.count
    }

    /// Fetches all photos from the library.
    ///
    /// This method retrieves all image assets (not videos) from the Photos library.
    /// Assets are fetched in batches for memory efficiency.
    ///
    /// - Returns: An array of PHAsset objects representing all photos.
    /// - Throws: `PhotoLibraryError` if authorization fails or fetching fails.
    public func fetchAllPhotos() async throws -> [PHAsset] {
        guard isAuthorized else {
            throw PhotoLibraryError.authorizationDenied
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

        let fetchResult = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(fetchResult.count)

        // Process in batches to avoid memory pressure
        let totalCount = fetchResult.count
        var currentIndex = 0

        while currentIndex < totalCount {
            let endIndex = min(currentIndex + Self.batchSize, totalCount)
            let indexSet = IndexSet(integersIn: currentIndex..<endIndex)

            fetchResult.enumerateObjects(at: indexSet, options: []) { asset, _, _ in
                assets.append(asset)
            }

            currentIndex = endIndex

            // Yield to allow other tasks to run
            await Task.yield()
        }

        return assets
    }

    /// Fetches just the photo IDs (localIdentifiers) without loading full assets.
    ///
    /// This is a lightweight operation useful for checking which photos exist
    /// in the library without the overhead of loading PHAsset metadata.
    ///
    /// - Returns: A set of photo localIdentifiers.
    /// - Throws: `PhotoLibraryError` if authorization fails.
    public func fetchAllPhotoIds() async throws -> Set<String> {
        guard isAuthorized else {
            throw PhotoLibraryError.authorizationDenied
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)

        let fetchResult = PHAsset.fetchAssets(with: options)
        var ids = Set<String>()
        ids.reserveCapacity(fetchResult.count)

        fetchResult.enumerateObjects { asset, _, _ in
            ids.insert(asset.localIdentifier)
        }

        return ids
    }

    /// Fetches specific photos by their localIdentifiers.
    ///
    /// This is useful for loading only the photos that need processing,
    /// rather than loading the entire library.
    ///
    /// - Parameter ids: The localIdentifiers of photos to fetch.
    /// - Returns: An array of PHAsset objects for the requested IDs.
    /// - Throws: `PhotoLibraryError` if authorization fails.
    public func fetchPhotos(byIds ids: [String]) async throws -> [PHAsset] {
        guard isAuthorized else {
            throw PhotoLibraryError.authorizationDenied
        }

        guard !ids.isEmpty else {
            return []
        }

        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var assets: [PHAsset] = []
        assets.reserveCapacity(fetchResult.count)

        fetchResult.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        return assets
    }

    /// Fetches photos modified since a given date.
    ///
    /// This is a fast query that only returns photos whose modificationDate
    /// is after the specified timestamp. Used for incremental scan optimization.
    ///
    /// - Parameter date: The timestamp to check against.
    /// - Returns: An array of PHAsset objects that were modified after the date.
    /// - Throws: `PhotoLibraryError` if authorization fails.
    public func fetchPhotosModifiedSince(_ date: Date) async throws -> [PHAsset] {
        guard isAuthorized else {
            throw PhotoLibraryError.authorizationDenied
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "mediaType == %d AND modificationDate > %@",
            PHAssetMediaType.image.rawValue,
            date as NSDate
        )
        options.sortDescriptors = [NSSortDescriptor(key: "modificationDate", ascending: true)]

        let fetchResult = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(fetchResult.count)

        fetchResult.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        return assets
    }

    /// Fetches photos in batches, calling a handler for each batch.
    ///
    /// This method is useful for processing large libraries with progress reporting.
    ///
    /// - Parameters:
    ///   - batchHandler: A closure called for each batch of assets.
    ///     Returns `true` to continue processing, `false` to stop.
    /// - Throws: `PhotoLibraryError` if authorization fails.
    public func fetchPhotosInBatches(
        batchHandler: ([PHAsset]) async throws -> Bool
    ) async throws {
        guard isAuthorized else {
            throw PhotoLibraryError.authorizationDenied
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

        let fetchResult = PHAsset.fetchAssets(with: options)
        let totalCount = fetchResult.count
        var currentIndex = 0

        while currentIndex < totalCount {
            let endIndex = min(currentIndex + Self.batchSize, totalCount)
            let indexSet = IndexSet(integersIn: currentIndex..<endIndex)

            var batchAssets: [PHAsset] = []
            batchAssets.reserveCapacity(endIndex - currentIndex)

            fetchResult.enumerateObjects(at: indexSet, options: []) { asset, _, _ in
                batchAssets.append(asset)
            }

            let shouldContinue = try await batchHandler(batchAssets)
            if !shouldContinue {
                break
            }

            currentIndex = endIndex
        }
    }

    // MARK: - Photo Data Access

    /// Fetches the full image data for an asset.
    ///
    /// This retrieves the original, full-resolution image data suitable for
    /// computing a hash. For iCloud-only assets, this may trigger a download.
    ///
    /// - Parameter asset: The PHAsset to fetch data for.
    /// - Returns: The image data.
    /// - Throws: `PhotoLibraryError.imageDataFetchFailed` if the data cannot be fetched.
    public func fetchImageData(for asset: PHAsset) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true  // Allow downloading from iCloud
            options.isSynchronous = false

            imageManager.requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: PhotoLibraryError.imageDataFetchFailed(
                        "\(asset.localIdentifier): \(error.localizedDescription)"
                    ))
                    return
                }

                guard let data = data else {
                    let isCancelled = info?[PHImageCancelledKey] as? Bool ?? false
                    let isInCloud = info?[PHImageResultIsInCloudKey] as? Bool ?? false

                    let message: String
                    if isCancelled {
                        message = "Request was cancelled"
                    } else if isInCloud {
                        message = "Asset is in iCloud and could not be downloaded"
                    } else {
                        message = "Unknown error"
                    }

                    continuation.resume(throwing: PhotoLibraryError.imageDataFetchFailed(
                        "\(asset.localIdentifier): \(message)"
                    ))
                    return
                }

                continuation.resume(returning: data)
            }
        }
    }

    /// Fetches a thumbnail image for an asset.
    ///
    /// This is optimized for displaying in a UI and returns a scaled-down image.
    ///
    /// - Parameters:
    ///   - asset: The PHAsset to generate a thumbnail for.
    ///   - size: The desired size of the thumbnail.
    /// - Returns: The thumbnail image.
    /// - Throws: `PhotoLibraryError.thumbnailGenerationFailed` if thumbnail cannot be generated.
    #if os(macOS)
    public func fetchThumbnail(for asset: PHAsset, size: CGSize) async throws -> NSImage {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.version = .current
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            imageManager.requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                // Check for errors
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: PhotoLibraryError.thumbnailGenerationFailed(
                        "\(asset.localIdentifier): \(error.localizedDescription)"
                    ))
                    return
                }

                // Check if this is the final result (not degraded)
                let isDegraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false

                if let image = image, !isDegraded {
                    continuation.resume(returning: image)
                } else if image == nil {
                    let isCancelled = info?[PHImageCancelledKey] as? Bool ?? false
                    if isCancelled {
                        continuation.resume(throwing: PhotoLibraryError.thumbnailGenerationFailed(
                            "\(asset.localIdentifier): Request was cancelled"
                        ))
                    }
                    // If degraded, wait for the final callback
                }
            }
        }
    }
    #endif

    /// Fetches image data with fallback to thumbnail for iCloud-only photos.
    ///
    /// This method first attempts to fetch the full-resolution image. If that fails
    /// (e.g., for iCloud-only photos without network), it falls back to a thumbnail.
    ///
    /// - Parameters:
    ///   - asset: The PHAsset to fetch data for.
    ///   - allowThumbnailFallback: Whether to fall back to thumbnail if full-size fails.
    ///   - errorReport: Optional error report to track issues.
    /// - Returns: The photo fetch result containing data and metadata.
    /// - Throws: `PhotoLibraryError` if both full-size and thumbnail fetch fail.
    public func fetchImageDataWithFallback(
        for asset: PHAsset,
        allowThumbnailFallback: Bool = true,
        errorReport: ThreadSafeErrorReport? = nil
    ) async throws -> PhotoFetchResult {
        // Check if authorization is still valid
        guard isAuthorized else {
            throw PhotoLibraryError.permissionRevoked
        }

        // First, try to fetch full-resolution data
        do {
            let data = try await fetchImageData(for: asset)

            // Validate the data is not corrupted
            guard isValidImageData(data) else {
                errorReport?.addCorruptedImage(id: asset.localIdentifier)
                throw PhotoLibraryError.corruptedImage(asset.localIdentifier)
            }

            // Determine source
            let metadata = fetchMetadata(for: asset)
            let source: PhotoDataSource = metadata.isCloudAsset ? .iCloud : .local

            return PhotoFetchResult(data: data, source: source)

        } catch let error as PhotoLibraryError {
            // Check if it's an iCloud download failure
            if case .imageDataFetchFailed(let message) = error,
               message.contains("iCloud") || message.contains("cloud") {
                // Fall back to thumbnail if allowed
                if allowThumbnailFallback {
                    return try await fetchThumbnailFallback(for: asset, errorReport: errorReport)
                }
                errorReport?.addFailedPhoto(id: asset.localIdentifier, error: message)
                throw PhotoLibraryError.iCloudDownloadFailed(asset.localIdentifier)
            }

            // For other errors, try thumbnail fallback if allowed
            if allowThumbnailFallback {
                do {
                    return try await fetchThumbnailFallback(for: asset, errorReport: errorReport)
                } catch {
                    // Thumbnail also failed
                    errorReport?.addFailedPhoto(id: asset.localIdentifier, error: error.localizedDescription)
                    throw error
                }
            }

            throw error

        } catch {
            // For unexpected errors, try thumbnail fallback if allowed
            if allowThumbnailFallback {
                do {
                    return try await fetchThumbnailFallback(for: asset, errorReport: errorReport)
                } catch {
                    errorReport?.addFailedPhoto(id: asset.localIdentifier, error: error.localizedDescription)
                    throw error
                }
            }
            throw error
        }
    }

    /// Fetches a thumbnail as a fallback.
    private func fetchThumbnailFallback(
        for asset: PHAsset,
        errorReport: ThreadSafeErrorReport?
    ) async throws -> PhotoFetchResult {
        // Use a reasonably large thumbnail for hashing
        let targetSize = CGSize(width: 1024, height: 1024)

        do {
            #if os(macOS)
            let thumbnail = try await fetchThumbnail(for: asset, size: targetSize)

            // Convert NSImage to Data
            guard let tiffData = thumbnail.tiffRepresentation,
                  let bitmapRep = NSBitmapImageRep(data: tiffData),
                  let jpegData = bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else {
                throw PhotoLibraryError.thumbnailGenerationFailed(asset.localIdentifier)
            }

            errorReport?.addICloudThumbnail()
            SessionLogger.shared.logICloudPhoto(photoId: asset.localIdentifier)

            return PhotoFetchResult(
                data: jpegData,
                usedThumbnail: true,
                isIncomplete: true,
                source: .thumbnail
            )
            #else
            throw PhotoLibraryError.thumbnailGenerationFailed(asset.localIdentifier)
            #endif
        } catch {
            throw PhotoLibraryError.thumbnailGenerationFailed(asset.localIdentifier)
        }
    }

    /// Validates that image data is not corrupted.
    private func isValidImageData(_ data: Data) -> Bool {
        // Check minimum size (a valid image should have some data)
        guard data.count > 100 else { return false }

        // Check for common image format magic bytes
        let bytes = [UInt8](data.prefix(12))

        // JPEG: FF D8 FF
        if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
            return true
        }

        // PNG: 89 50 4E 47
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
            return true
        }

        // HEIC: Check for 'ftyp' box
        if bytes.count >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70 {
            return true
        }

        // TIFF (Intel): 49 49 2A 00
        if bytes.count >= 4 && bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x2A && bytes[3] == 0x00 {
            return true
        }

        // TIFF (Motorola): 4D 4D 00 2A
        if bytes.count >= 4 && bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0x00 && bytes[3] == 0x2A {
            return true
        }

        // GIF: 47 49 46 38
        if bytes.count >= 4 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 {
            return true
        }

        // If we can't identify the format, assume it might be valid
        // (could be a RAW format or other proprietary format)
        return true
    }

    /// Extracts metadata from a PHAsset.
    ///
    /// This is a fast operation that uses cached metadata from the asset.
    ///
    /// - Parameter asset: The PHAsset to extract metadata from.
    /// - Returns: The photo metadata.
    public func fetchMetadata(for asset: PHAsset) -> PhotoMetadata {
        // Determine if the asset is only in iCloud
        let resources = PHAssetResource.assetResources(for: asset)
        let isCloudAsset = resources.allSatisfy { resource in
            // Check if the local file is not available
            // A resource stored locally has a non-empty originalFilename
            resource.value(forKey: "locallyAvailable") as? Bool == false
        }

        // Get file size from resources (may not be available for cloud-only assets)
        let fileSize: Int64? = resources
            .filter { $0.type == .photo || $0.type == .fullSizePhoto }
            .compactMap { resource -> Int64? in
                if let size = resource.value(forKey: "fileSize") as? Int64 {
                    return size
                }
                return nil
            }
            .first

        // Detect Live Photo (has .photoLive in mediaSubtypes)
        let isLivePhoto = asset.mediaSubtypes.contains(.photoLive)

        // Detect RAW photo
        let isRAW = Self.isRAWAsset(asset, resources: resources)

        // Get original filename
        let originalFilename = resources.first?.originalFilename

        // Get uniform type identifier
        let uniformTypeIdentifier = resources.first?.uniformTypeIdentifier

        return PhotoMetadata(
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            creationDate: asset.creationDate,
            modificationDate: asset.modificationDate,
            fileSize: fileSize,
            isCloudAsset: isCloudAsset,
            isLivePhoto: isLivePhoto,
            isRAW: isRAW,
            burstIdentifier: asset.burstIdentifier,
            originalFilename: originalFilename,
            uniformTypeIdentifier: uniformTypeIdentifier
        )
    }

    /// Determines if an asset is a RAW photo.
    private static func isRAWAsset(_ asset: PHAsset, resources: [PHAssetResource]) -> Bool {
        // Check for RAW resource types
        for resource in resources {
            if resource.type == .alternatePhoto {
                // This is typically the RAW version when both RAW+JPEG exist
                return true
            }

            // Check UTI for RAW types
            let uti = resource.uniformTypeIdentifier
            let rawUTIs = [
                "com.adobe.raw-image",
                "public.camera-raw-image",
                "com.canon.cr2-raw-image",
                "com.canon.cr3-raw-image",
                "com.nikon.raw-image",
                "com.nikon.nrw-raw-image",
                "com.sony.raw-image",
                "com.sony.arw-raw-image",
                "com.fuji.raw-image",
                "com.olympus.raw-image",
                "com.panasonic.raw-image",
                "com.leica.raw-image",
                "com.apple.proraw-image"
            ]
            if rawUTIs.contains(uti) {
                return true
            }
        }
        return false
    }

    /// Checks if two assets are a RAW+JPEG pair.
    ///
    /// - Parameters:
    ///   - asset1: First asset.
    ///   - asset2: Second asset.
    /// - Returns: True if the assets are a RAW+JPEG pair.
    public func areRAWJPEGPair(_ asset1: PHAsset, _ asset2: PHAsset) -> Bool {
        let metadata1 = fetchMetadata(for: asset1)
        let metadata2 = fetchMetadata(for: asset2)

        // One should be RAW, the other not
        guard metadata1.isRAW != metadata2.isRAW else { return false }

        // Check burst identifier
        if let burst1 = metadata1.burstIdentifier,
           let burst2 = metadata2.burstIdentifier,
           burst1 == burst2 {
            return true
        }

        // Check filename similarity (same base name, different extension)
        if let name1 = metadata1.originalFilename,
           let name2 = metadata2.originalFilename {
            let baseName1 = (name1 as NSString).deletingPathExtension
            let baseName2 = (name2 as NSString).deletingPathExtension
            if baseName1 == baseName2 {
                return true
            }
        }

        // Check if taken at the same time (within 1 second)
        if let date1 = metadata1.creationDate,
           let date2 = metadata2.creationDate {
            let interval = abs(date1.timeIntervalSince(date2))
            if interval < 1.0 {
                return true
            }
        }

        return false
    }

    /// Finds RAW+JPEG pairs in a set of photo IDs.
    ///
    /// - Parameter photoIds: The photo IDs to check.
    /// - Returns: A dictionary mapping photo IDs to their paired photo ID (if any).
    public func findRAWJPEGPairs(in photoIds: [String]) -> [String: String] {
        guard photoIds.count >= 2 else { return [:] }

        let assets = fetchAssets(identifiers: photoIds)
        var pairs: [String: String] = [:]

        let sortedIds = photoIds.sorted()
        for i in 0..<sortedIds.count {
            for j in (i+1)..<sortedIds.count {
                let id1 = sortedIds[i]
                let id2 = sortedIds[j]

                guard let asset1 = assets[id1],
                      let asset2 = assets[id2] else {
                    continue
                }

                if areRAWJPEGPair(asset1, asset2) {
                    pairs[id1] = id2
                    pairs[id2] = id1
                }
            }
        }

        return pairs
    }

    // MARK: - Deletion

    /// Deletes photos from the library (sends to Trash).
    ///
    /// This method prompts the user for confirmation before deleting. The photos
    /// are moved to the Recently Deleted album where they remain for 30 days.
    ///
    /// - Parameter assets: The PHAssets to delete.
    /// - Throws: `PhotoLibraryError.deletionCancelled` if user cancels the confirmation dialog.
    /// - Throws: `PhotoLibraryError.deletionFailed` if deletion fails for other reasons.
    public func deletePhotos(_ assets: [PHAsset]) async throws {
        guard !assets.isEmpty else { return }

        do {
            try await photoLibrary.performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSFastEnumeration)
            }
        } catch {
            // Check if user cancelled the deletion confirmation dialog
            // PHPhotosError.userCancelled has code 3072
            let nsError = error as NSError
            if nsError.domain == "PHPhotosErrorDomain" && nsError.code == 3072 {
                throw PhotoLibraryError.deletionCancelled
            }
            throw PhotoLibraryError.deletionFailed(error.localizedDescription)
        }
    }

    /// Deletes a single photo from the library.
    ///
    /// - Parameter asset: The PHAsset to delete.
    /// - Throws: `PhotoLibraryError.deletionFailed` if deletion fails.
    public func deletePhoto(_ asset: PHAsset) async throws {
        try await deletePhotos([asset])
    }

    // MARK: - Date Change

    /// Sets the date that Photos shows. The original files are not changed.
    ///
    /// Either all photos change or none do.
    /// Photos does not ask for confirmation, so the caller must.
    public func setCreationDate(_ date: Date, for assets: [PHAsset]) async throws {
        guard assets.allSatisfy({ $0.canPerform(.properties) }) else {
            throw PhotoLibraryError.dateChangeFailed("Photos does not allow changes to one or more of these photos.")
        }
        do {
            try await photoLibrary.performChanges {
                for asset in assets {
                    PHAssetChangeRequest(for: asset).creationDate = date
                }
            }
        } catch {
            throw PhotoLibraryError.dateChangeFailed(error.localizedDescription)
        }
    }

    // MARK: - Asset Lookup

    /// Fetches a PHAsset by its local identifier.
    ///
    /// - Parameter identifier: The local identifier of the asset.
    /// - Returns: The PHAsset if found.
    /// - Throws: `PhotoLibraryError.assetNotFound` if the asset doesn't exist.
    public func fetchAsset(identifier: String) throws -> PHAsset {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
        guard let asset = result.firstObject else {
            throw PhotoLibraryError.assetNotFound(identifier)
        }
        return asset
    }

    /// Fetches multiple PHAssets by their local identifiers.
    ///
    /// - Parameter identifiers: The local identifiers of the assets.
    /// - Returns: A dictionary mapping identifiers to their PHAssets.
    ///            Identifiers not found will not be present in the dictionary.
    public func fetchAssets(identifiers: [String]) -> [String: PHAsset] {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var assets: [String: PHAsset] = [:]
        assets.reserveCapacity(result.count)

        result.enumerateObjects { asset, _, _ in
            assets[asset.localIdentifier] = asset
        }

        return assets
    }

    // MARK: - Caching

    /// Starts caching images for the specified assets.
    ///
    /// Use this to pre-fetch thumbnails for assets that will be displayed.
    ///
    /// - Parameters:
    ///   - assets: The assets to cache.
    ///   - size: The target size for cached images.
    public func startCachingImages(for assets: [PHAsset], targetSize size: CGSize) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast

        imageManager.startCachingImages(
            for: assets,
            targetSize: size,
            contentMode: .aspectFill,
            options: options
        )
    }

    /// Stops caching images for the specified assets.
    ///
    /// - Parameters:
    ///   - assets: The assets to stop caching.
    ///   - size: The target size that was being cached.
    public func stopCachingImages(for assets: [PHAsset], targetSize size: CGSize) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast

        imageManager.stopCachingImages(
            for: assets,
            targetSize: size,
            contentMode: .aspectFill,
            options: options
        )
    }

    /// Stops caching all images.
    public func stopCachingAllImages() {
        imageManager.stopCachingImagesForAllAssets()
    }
}

// MARK: - Conversion Helpers

extension PhotoLibraryManager {

    /// Creates a Photo model from a PHAsset and its metadata.
    ///
    /// - Parameters:
    ///   - asset: The PHAsset to convert.
    ///   - metadata: The metadata for the asset (will be fetched if nil).
    /// - Returns: A Photo model populated with the asset's information.
    public func createPhotoModel(from asset: PHAsset, metadata: PhotoMetadata? = nil) -> Photo {
        let meta = metadata ?? fetchMetadata(for: asset)

        return Photo(
            id: asset.localIdentifier,
            hash: nil,
            embedding: nil,
            qualityScore: nil,
            pixelCount: meta.pixelCount,
            fileSize: meta.fileSize,
            createdAt: meta.creationDate,
            modificationDate: meta.modificationDate,
            indexedAt: Date(),
            isLivePhoto: meta.isLivePhoto,
            isRAW: meta.isRAW,
            isIncomplete: meta.isCloudAsset,  // Mark as incomplete if iCloud-only initially
            usedThumbnail: false,
            pairedPhotoId: nil
        )
    }
}
