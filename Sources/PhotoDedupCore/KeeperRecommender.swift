import AppKit
import Foundation
import ImageIO
import Photos
import Vision

/// Gathers photo facts from Photos and Vision, then applies `KeeperSelector`.
public final class KeeperRecommender: @unchecked Sendable {
    private static let maxConcurrentGroups = 4
    private static let analysisSize = CGSize(width: 1024, height: 1024)

    private let photoLibrary: PhotoLibraryManager
    private let similarityEngine: SimilarityEngine
    private let selector = KeeperSelector()

    public init(photoLibrary: PhotoLibraryManager = .shared, similarityEngine: SimilarityEngine = .shared) {
        self.photoLibrary = photoLibrary
        self.similarityEngine = similarityEngine
    }

    /// Recommends keepers for each group. Results are in the same order as `groups`.
    ///
    /// - Parameter areExactCopies: True when the groups were matched by hash.
    public func recommend(
        groups: [[Photo]],
        areExactCopies: Bool,
        isCancelled: @escaping () -> Bool = { false },
        progressHandler: ((Int, Int) -> Void)? = nil
    ) async -> [KeeperRecommendation] {
        var results = [KeeperRecommendation](repeating: KeeperRecommendation(keepers: []), count: groups.count)
        var next = 0
        var completed = 0

        await withTaskGroup(of: (Int, KeeperRecommendation).self) { tasks in
            func addNext() {
                guard next < groups.count, !isCancelled() else { return }
                let index = next
                next += 1
                tasks.addTask {
                    let candidates = await self.candidates(for: groups[index], areExactCopies: areExactCopies)
                    return (index, self.recommend(candidates, photos: groups[index], areExactCopies: areExactCopies))
                }
            }
            for _ in 0..<Self.maxConcurrentGroups { addNext() }
            for await (index, recommendation) in tasks {
                results[index] = recommendation
                completed += 1
                progressHandler?(completed, groups.count)
                addNext()
            }
        }
        return results
    }

    public func recommend(
        _ candidates: [KeeperCandidate],
        photos: [Photo],
        areExactCopies: Bool
    ) -> KeeperRecommendation {
        let embeddings = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0.embedding) })
        return selector.recommend(candidates) { first, second in
            if areExactCopies { return 1 }
            guard let left = embeddings[first] ?? nil, let right = embeddings[second] ?? nil else { return nil }
            return try? similarityEngine.computeSimilarity(embedding1: left, embedding2: right)
        }
    }

    // MARK: - Candidates

    /// Builds candidates, reading files and pixels only when they can affect the result.
    public func candidates(for photos: [Photo], areExactCopies: Bool) async -> [KeeperCandidate] {
        let assets = photoLibrary.fetchAssets(identifiers: photos.map(\.id))
        var candidates = photos.map { makeCandidate(photo: $0, asset: assets[$0.id]) }

        let dates = candidates.compactMap(\.date)
        let span = (dates.max() ?? .distantPast).timeIntervalSince(dates.min() ?? .distantPast)
        let datesDisagree = dates.count < candidates.count || span > KeeperSelector.sameMoment

        for index in candidates.indices {
            guard let asset = assets[candidates[index].id] else { continue }
            if datesDisagree {
                (candidates[index].fileDate, candidates[index].digitizedDate) = await readFileDates(asset)
            }
            if !areExactCopies {
                let content = await analyzeContent(asset)
                candidates[index].faceQuality = content.faceQuality
                candidates[index].aesthetics = content.aesthetics
                candidates[index].signature = content.signature
            }
        }
        return candidates
    }

    private func makeCandidate(photo: Photo, asset: PHAsset?) -> KeeperCandidate {
        let resource = asset.flatMap(Self.originalResource)
        return KeeperCandidate(
            id: photo.id,
            pixelCount: photo.pixelCount ?? 0,
            fileSize: photo.fileSize ?? 0,
            // The indexed date can be stale if the user corrected it after the scan.
            date: asset.map(\.creationDate) ?? photo.createdAt,
            isFavorite: asset?.isFavorite ?? false,
            isEdited: asset?.hasAdjustments ?? false,
            isRAW: photo.isRAW,
            isLivePhoto: photo.isLivePhoto,
            uniformTypeIdentifier: resource?.uniformTypeIdentifier
        )
    }

    private static func originalResource(_ asset: PHAsset) -> PHAssetResource? {
        PHAssetResource.assetResources(for: asset).first { $0.type == .photo }
    }

    // MARK: - File Dates

    /// Reads the capture and scan dates stored in the original file, if it is on this Mac.
    private func readFileDates(_ asset: PHAsset) async -> (original: Date?, digitized: Date?) {
        guard let resource = Self.originalResource(asset), let data = await readData(resource),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] else {
            return (nil, nil)
        }
        return (
            Self.parseEXIFDate(exif[kCGImagePropertyExifDateTimeOriginal]),
            Self.parseEXIFDate(exif[kCGImagePropertyExifDateTimeDigitized])
        )
    }

    private func readData(_ resource: PHAssetResource) async -> Data? {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            var data = Data()
            PHAssetResourceManager.default().requestData(for: resource, options: options) {
                data.append($0)
            } completionHandler: { error in
                continuation.resume(returning: error == nil ? data : nil)
            }
        }
    }

    static func parseEXIFDate(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.hasPrefix("0000") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    // MARK: - Content Analysis

    private struct Content {
        var faceQuality: Double?
        var aesthetics: Double?
        var signature: ImageSignature?
    }

    private func analyzeContent(_ asset: PHAsset) async -> Content {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = autoreleasepool { () -> Content in
                    guard let image = Self.loadImage(asset) else { return Content() }
                    return Content(
                        faceQuality: Self.faceQuality(image),
                        aesthetics: Self.aesthetics(image),
                        signature: Self.signature(image)
                    )
                }
                continuation.resume(returning: result)
            }
        }
    }

    private static func loadImage(_ asset: PHAsset) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast

        var result: CGImage?
        PHImageManager.default().requestImage(
            for: asset, targetSize: analysisSize, contentMode: .aspectFit, options: options
        ) { image, _ in
            result = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return result
    }

    private static func signature(_ image: CGImage) -> ImageSignature? {
        let side = ImageSignature.side
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? ImageSignature(pixels: pixels, aspectRatio: Double(image.width) / Double(image.height)) : nil
    }

    private static func faceQuality(_ image: CGImage) -> Double? {
        let request = VNDetectFaceCaptureQualityRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let qualities = (request.results ?? []).compactMap(\.faceCaptureQuality).map(Double.init)
        return qualities.isEmpty ? nil : qualities.reduce(0, +) / Double(qualities.count)
    }

    private static func aesthetics(_ image: CGImage) -> Double? {
        guard #available(macOS 15.0, *) else { return nil }
        let request = VNCalculateImageAestheticsScoresRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.first.map { (Double($0.overallScore) + 1) / 2 }
    }
}
