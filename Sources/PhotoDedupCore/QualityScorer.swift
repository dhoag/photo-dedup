import Foundation
import Photos
import os.log

// MARK: - Quality Scoring Input

/// Input data required for computing a photo's quality score.
///
/// This struct aggregates the properties needed to evaluate photo quality,
/// allowing scoring to work with data from various sources (PHAsset, database, etc.).
public struct QualityScoringInput: Equatable, Sendable {
    /// Total pixel count (width * height).
    public let pixelCount: Int

    /// Bit depth of the image (8, 10, 12, 14, or 16 bits per channel).
    /// If nil, defaults to 8-bit for scoring purposes.
    public let bitDepth: Int?

    /// Uniform Type Identifier (UTI) for the image format.
    /// Used to detect RAW formats (e.g., "com.adobe.raw-image", "com.canon.cr2-raw-image").
    public let uniformTypeIdentifier: String?

    /// File size in bytes.
    public let fileSize: Int64

    /// Original creation date from photo metadata.
    /// Used as tie-breaker when quality scores are equal.
    public let creationDate: Date?

    public init(
        pixelCount: Int,
        bitDepth: Int? = nil,
        uniformTypeIdentifier: String? = nil,
        fileSize: Int64,
        creationDate: Date? = nil
    ) {
        self.pixelCount = pixelCount
        self.bitDepth = bitDepth
        self.uniformTypeIdentifier = uniformTypeIdentifier
        self.fileSize = fileSize
        self.creationDate = creationDate
    }
}

// MARK: - Quality Scorer

/// Computes quality scores for photos to determine which duplicate to keep.
///
/// The quality scoring algorithm evaluates photos based on:
/// - **Pixel Count (50%)**: Higher resolution photos are preferred
/// - **Bit Depth (20%)**: Higher bit depth (16-bit vs 8-bit) indicates more color information
/// - **RAW Format (20%)**: RAW files contain more data than processed formats
/// - **File Size (10%)**: Larger files typically contain more detail
///
/// Each component is normalized to a 0-1 range before applying weights,
/// resulting in a final score between 0 and 1.
///
/// ## Usage
/// ```swift
/// let scorer = QualityScorer()
///
/// // Score a single photo
/// let input = QualityScoringInput(
///     pixelCount: 24_000_000,
///     bitDepth: 16,
///     uniformTypeIdentifier: "com.adobe.raw-image",
///     fileSize: 25_000_000,
///     creationDate: Date()
/// )
/// let score = scorer.computeScore(for: input)
///
/// // Select keeper from duplicates
/// let keeper = scorer.selectKeeper(from: duplicatePhotos)
/// ```
public final class QualityScorer: @unchecked Sendable {

    // MARK: - Constants

    /// Weight for pixel count component (50%)
    public static let pixelCountWeight: Double = 0.5

    /// Weight for bit depth component (20%)
    public static let bitDepthWeight: Double = 0.2

    /// Weight for RAW format component (20%)
    public static let rawFormatWeight: Double = 0.2

    /// Weight for file size component (10%)
    public static let fileSizeWeight: Double = 0.1

    /// Maximum expected pixel count for normalization (50 megapixels)
    public static let maxExpectedPixelCount: Double = 50_000_000

    /// Maximum expected file size for normalization (100 MB)
    public static let maxExpectedFileSize: Double = 100_000_000

    // MARK: - RAW Format UTIs

    /// Known RAW format Uniform Type Identifiers
    private static let rawFormatUTIs: Set<String> = [
        // Generic RAW
        "public.camera-raw-image",
        "com.adobe.raw-image",

        // Adobe DNG
        "com.adobe.dng-raw-image",
        "com.adobe.raw-image",

        // Canon
        "com.canon.cr2-raw-image",
        "com.canon.cr3-raw-image",
        "com.canon.crw-raw-image",

        // Nikon
        "com.nikon.nef-raw-image",
        "com.nikon.nrw-raw-image",

        // Sony
        "com.sony.arw-raw-image",
        "com.sony.sr2-raw-image",
        "com.sony.srf-raw-image",

        // Olympus
        "com.olympus.orf-raw-image",
        "com.olympus.raw-image",

        // Panasonic
        "com.panasonic.rw2-raw-image",
        "com.panasonic.raw-image",

        // Fujifilm
        "com.fuji.raf-raw-image",
        "com.fujifilm.raf-raw-image",

        // Pentax
        "com.pentax.pef-raw-image",
        "com.pentax.raw-image",

        // Leica
        "com.leica.rwl-raw-image",
        "com.leica.raw-image",

        // Samsung
        "com.samsung.srw-raw-image",
        "com.samsung.raw-image",

        // Hasselblad
        "com.hasselblad.3fr-raw-image",
        "com.hasselblad.fff-raw-image",

        // Phase One
        "com.phaseone.iiq-raw-image",

        // Sigma
        "com.sigma.x3f-raw-image",

        // Kodak
        "com.kodak.raw-image",

        // Mamiya
        "com.mamiya.mef-raw-image",

        // Epson
        "com.epson.erf-raw-image",
    ]

    /// RAW file extensions for fallback detection
    private static let rawFileExtensions: Set<String> = [
        "dng", "cr2", "cr3", "crw",      // Adobe, Canon
        "nef", "nrw",                     // Nikon
        "arw", "sr2", "srf",              // Sony
        "orf",                            // Olympus
        "rw2", "raw",                     // Panasonic
        "raf",                            // Fujifilm
        "pef", "ptx",                     // Pentax
        "rwl", "dng",                     // Leica
        "srw",                            // Samsung
        "3fr", "fff",                     // Hasselblad
        "iiq",                            // Phase One
        "x3f",                            // Sigma
        "dcr", "kdc",                     // Kodak
        "mef",                            // Mamiya
        "erf",                            // Epson
        "bay",                            // Casio
        "mos",                            // Leaf
    ]

    // MARK: - Properties

    /// Logger for debugging and error reporting.
    private let logger = Logger(subsystem: "com.photo-dedup", category: "QualityScorer")

    // MARK: - Initialization

    /// Creates a new QualityScorer instance.
    public init() {}

    // MARK: - Scoring

    /// Computes a quality score for the given input.
    ///
    /// The score is computed using the formula:
    /// `score = (pixelCount * 0.5) + (bitDepth * 0.2) + (isRAW * 0.2) + (fileSize * 0.1)`
    ///
    /// Each component is normalized to the 0-1 range before weighting:
    /// - **Pixel Count**: Normalized against 50MP maximum
    /// - **Bit Depth**: 8-bit = 0.5, 16-bit = 1.0, linear interpolation between
    /// - **RAW Format**: 1.0 if RAW, 0.0 otherwise
    /// - **File Size**: Normalized against 100MB maximum
    ///
    /// - Parameter input: The quality scoring input data.
    /// - Returns: A quality score between 0 and 1.
    public func computeScore(for input: QualityScoringInput) -> Double {
        let pixelScore = normalizePixelCount(input.pixelCount)
        let bitDepthScore = normalizeBitDepth(input.bitDepth)
        let rawScore = isRAWFormat(input.uniformTypeIdentifier) ? 1.0 : 0.0
        let fileSizeScore = normalizeFileSize(input.fileSize)

        let score = (pixelScore * Self.pixelCountWeight) +
                    (bitDepthScore * Self.bitDepthWeight) +
                    (rawScore * Self.rawFormatWeight) +
                    (fileSizeScore * Self.fileSizeWeight)

        // Clamp to 0-1 range (should already be in range, but be safe)
        return min(1.0, max(0.0, score))
    }

    // MARK: - RAW Detection

    /// Determines if the given UTI represents a RAW image format.
    ///
    /// RAW formats contain unprocessed sensor data and are considered
    /// higher quality than processed formats like JPEG.
    ///
    /// Supported formats include:
    /// - DNG (Adobe Digital Negative)
    /// - CR2, CR3 (Canon)
    /// - NEF (Nikon)
    /// - ARW (Sony)
    /// - ORF (Olympus)
    /// - RW2 (Panasonic)
    /// - RAF (Fujifilm)
    /// - PEF (Pentax)
    /// - And many others
    ///
    /// - Parameter uniformTypeIdentifier: The UTI string to check.
    /// - Returns: `true` if the UTI represents a RAW format, `false` otherwise.
    public func isRAWFormat(_ uniformTypeIdentifier: String?) -> Bool {
        guard let uti = uniformTypeIdentifier?.lowercased() else {
            return false
        }

        // Check exact UTI match
        if Self.rawFormatUTIs.contains(uti) {
            return true
        }

        // Check if UTI contains "raw" (catches variations)
        if uti.contains("raw") {
            return true
        }

        // Check for common raw extensions in dynamic UTIs
        // (e.g., "dyn.ah62d4rv4ge81g6pq" can occur for unregistered types)
        for ext in Self.rawFileExtensions {
            if uti.contains(ext) {
                return true
            }
        }

        return false
    }

    // MARK: - Keeper Selection

    /// Selects the highest-quality photo from a group of duplicates.
    ///
    /// The photo with the highest quality score is selected as the "keeper".
    /// In case of tie (equal scores), the oldest photo (by creation date) wins,
    /// as it is presumed to be the original.
    ///
    /// - Parameter photos: An array of Photo objects to select from.
    /// - Returns: The highest-quality Photo, or `nil` if the array is empty.
    public func selectKeeper(from photos: [Photo]) -> Photo? {
        guard !photos.isEmpty else { return nil }
        guard photos.count > 1 else { return photos.first }

        return photos.max { photo1, photo2 in
            let score1 = photo1.qualityScore ?? 0.0
            let score2 = photo2.qualityScore ?? 0.0

            if score1 == score2 {
                // Tie-breaker: oldest creation date wins (original photo)
                let date1 = photo1.createdAt ?? Date.distantFuture
                let date2 = photo2.createdAt ?? Date.distantFuture
                return date1 > date2 // Earlier date should win, so ">" means photo1 loses
            }

            return score1 < score2
        }
    }

    /// Selects the highest-quality photo from a group based on scoring inputs.
    ///
    /// This variant allows direct selection without pre-computed quality scores.
    ///
    /// - Parameter inputs: An array of tuples containing photo IDs and their scoring inputs.
    /// - Returns: The ID of the highest-quality photo, or `nil` if the array is empty.
    public func selectKeeper(from inputs: [(id: String, input: QualityScoringInput)]) -> String? {
        guard !inputs.isEmpty else { return nil }
        guard inputs.count > 1 else { return inputs.first?.id }

        var bestId = inputs[0].id
        var bestScore = computeScore(for: inputs[0].input)
        var bestDate = inputs[0].input.creationDate ?? Date.distantFuture

        for i in 1..<inputs.count {
            let score = computeScore(for: inputs[i].input)
            let date = inputs[i].input.creationDate ?? Date.distantFuture

            if score > bestScore || (score == bestScore && date < bestDate) {
                bestId = inputs[i].id
                bestScore = score
                bestDate = date
            }
        }

        return bestId
    }

    // MARK: - Batch Scoring

    /// Computes quality scores for multiple photos.
    ///
    /// This method fetches additional metadata from the photo library as needed
    /// to compute accurate quality scores.
    ///
    /// - Parameters:
    ///   - photos: The Photo objects to score.
    ///   - photoLibrary: The PhotoLibraryManager for fetching additional metadata.
    /// - Returns: A dictionary mapping photo IDs to their quality scores.
    public func scorePhotos(
        _ photos: [Photo],
        using photoLibrary: PhotoLibraryManager
    ) async -> [String: Double] {
        guard !photos.isEmpty else { return [:] }

        var scores: [String: Double] = [:]
        scores.reserveCapacity(photos.count)

        // Fetch PHAssets for all photos to get UTI information
        let photoIds = photos.map { $0.id }
        let assets = photoLibrary.fetchAssets(identifiers: photoIds)

        for photo in photos {
            let asset = assets[photo.id]
            let input = createScoringInput(from: photo, asset: asset)
            scores[photo.id] = computeScore(for: input)
        }

        return scores
    }

    /// Computes quality scores for PHAssets directly.
    ///
    /// - Parameters:
    ///   - assets: The PHAssets to score.
    ///   - photoLibrary: The PhotoLibraryManager for fetching metadata.
    /// - Returns: A dictionary mapping asset local identifiers to their quality scores.
    public func scoreAssets(
        _ assets: [PHAsset],
        using photoLibrary: PhotoLibraryManager
    ) -> [String: Double] {
        var scores: [String: Double] = [:]
        scores.reserveCapacity(assets.count)

        for asset in assets {
            let input = createScoringInput(from: asset, using: photoLibrary)
            scores[asset.localIdentifier] = computeScore(for: input)
        }

        return scores
    }

    // MARK: - Private Helpers

    /// Normalizes pixel count to a 0-1 range.
    ///
    /// - Parameter pixelCount: The total pixel count.
    /// - Returns: A normalized value between 0 and 1.
    private func normalizePixelCount(_ pixelCount: Int) -> Double {
        let normalizedValue = Double(pixelCount) / Self.maxExpectedPixelCount
        return min(1.0, max(0.0, normalizedValue))
    }

    /// Normalizes bit depth to a 0-1 range.
    ///
    /// - 8-bit = 0.5
    /// - 16-bit = 1.0
    /// - Linear interpolation for values in between
    ///
    /// - Parameter bitDepth: The bit depth (8, 10, 12, 14, or 16).
    /// - Returns: A normalized value between 0 and 1.
    private func normalizeBitDepth(_ bitDepth: Int?) -> Double {
        let depth = bitDepth ?? 8

        // Clamp to expected range
        let clampedDepth = min(16, max(8, depth))

        // Linear interpolation: 8-bit = 0.5, 16-bit = 1.0
        return 0.5 + (Double(clampedDepth - 8) / 16.0)
    }

    /// Normalizes file size to a 0-1 range.
    ///
    /// - Parameter fileSize: The file size in bytes.
    /// - Returns: A normalized value between 0 and 1.
    private func normalizeFileSize(_ fileSize: Int64) -> Double {
        let normalizedValue = Double(fileSize) / Self.maxExpectedFileSize
        return min(1.0, max(0.0, normalizedValue))
    }

    /// Creates a QualityScoringInput from a Photo model and optional PHAsset.
    ///
    /// - Parameters:
    ///   - photo: The Photo model with basic metadata.
    ///   - asset: Optional PHAsset for additional metadata (UTI, bit depth).
    /// - Returns: A QualityScoringInput with all available data.
    private func createScoringInput(from photo: Photo, asset: PHAsset?) -> QualityScoringInput {
        var uniformTypeIdentifier: String?
        var bitDepth: Int?

        if let asset = asset {
            // Extract UTI from asset resources
            let resources = PHAssetResource.assetResources(for: asset)
            if let primaryResource = resources.first(where: { $0.type == .photo })
                ?? resources.first(where: { $0.type == .fullSizePhoto })
                ?? resources.first {
                uniformTypeIdentifier = primaryResource.uniformTypeIdentifier
            }

            // Note: Bit depth is not directly available from PHAsset
            // It would require reading the actual image data, which is expensive
            // For now, we infer it from the UTI (RAW typically has higher bit depth)
            if isRAWFormat(uniformTypeIdentifier) {
                bitDepth = 14  // Most RAW formats use 12-14 bit
            }
        }

        return QualityScoringInput(
            pixelCount: photo.pixelCount ?? 0,
            bitDepth: bitDepth,
            uniformTypeIdentifier: uniformTypeIdentifier,
            fileSize: photo.fileSize ?? 0,
            creationDate: photo.createdAt
        )
    }

    /// Creates a QualityScoringInput from a PHAsset.
    ///
    /// - Parameters:
    ///   - asset: The PHAsset to extract data from.
    ///   - photoLibrary: The PhotoLibraryManager for fetching metadata.
    /// - Returns: A QualityScoringInput with all available data.
    private func createScoringInput(from asset: PHAsset, using photoLibrary: PhotoLibraryManager) -> QualityScoringInput {
        let metadata = photoLibrary.fetchMetadata(for: asset)

        // Extract UTI from asset resources
        var uniformTypeIdentifier: String?
        var bitDepth: Int?

        let resources = PHAssetResource.assetResources(for: asset)
        if let primaryResource = resources.first(where: { $0.type == .photo })
            ?? resources.first(where: { $0.type == .fullSizePhoto })
            ?? resources.first {
            uniformTypeIdentifier = primaryResource.uniformTypeIdentifier
        }

        // Infer bit depth from format
        if isRAWFormat(uniformTypeIdentifier) {
            bitDepth = 14
        }

        return QualityScoringInput(
            pixelCount: metadata.pixelCount,
            bitDepth: bitDepth,
            uniformTypeIdentifier: uniformTypeIdentifier,
            fileSize: metadata.fileSize ?? 0,
            creationDate: metadata.creationDate
        )
    }
}

// MARK: - Photo Extension

extension Photo {
    /// Creates a QualityScoringInput from this Photo's properties.
    ///
    /// Note: UTI and bit depth information are not stored in the Photo model,
    /// so these will be nil. Use QualityScorer.scorePhotos() for accurate scoring
    /// with PHAsset data.
    public func toScoringInput() -> QualityScoringInput {
        QualityScoringInput(
            pixelCount: pixelCount ?? 0,
            bitDepth: nil,
            uniformTypeIdentifier: nil,
            fileSize: fileSize ?? 0,
            creationDate: createdAt
        )
    }
}
