import Foundation

// MARK: - Keeper Candidate

/// Everything the selector needs to know about one photo in a group.
public struct KeeperCandidate: Equatable, Sendable {
    public let id: String
    public var pixelCount: Int
    public var fileSize: Int64
    /// The date shown in Photos.
    public var date: Date?
    /// DateTimeOriginal stored in the original file.
    public var fileDate: Date?
    /// DateTimeDigitized (scan date) stored in the original file.
    public var digitizedDate: Date?
    public var isFavorite: Bool
    public var isEdited: Bool
    public var isRAW: Bool
    public var isLivePhoto: Bool
    public var uniformTypeIdentifier: String?
    /// Vision face capture quality, 0-1. Nil when no face was found.
    public var faceQuality: Double?
    /// Vision aesthetics score, 0-1. Nil when unavailable.
    public var aesthetics: Double?
    /// Small grayscale picture used to tell a copy from a new shot of the same scene.
    public var signature: ImageSignature?

    public init(
        id: String,
        pixelCount: Int = 0,
        fileSize: Int64 = 0,
        date: Date? = nil,
        fileDate: Date? = nil,
        digitizedDate: Date? = nil,
        isFavorite: Bool = false,
        isEdited: Bool = false,
        isRAW: Bool = false,
        isLivePhoto: Bool = false,
        uniformTypeIdentifier: String? = nil,
        faceQuality: Double? = nil,
        aesthetics: Double? = nil,
        signature: ImageSignature? = nil
    ) {
        self.id = id
        self.pixelCount = pixelCount
        self.fileSize = fileSize
        self.date = date
        self.fileDate = fileDate
        self.digitizedDate = digitizedDate
        self.isFavorite = isFavorite
        self.isEdited = isEdited
        self.isRAW = isRAW
        self.isLivePhoto = isLivePhoto
        self.uniformTypeIdentifier = uniformTypeIdentifier
        self.faceQuality = faceQuality
        self.aesthetics = aesthetics
        self.signature = signature
    }

    var dateTrust: DateTrust { DateTrust(candidate: self) }
}

// MARK: - Image Signature

/// A small grayscale picture, normalized so that brightness and contrast do not matter.
public struct ImageSignature: Equatable, Sendable {
    static let side = 64
    private static let aspectTolerance = 0.03

    private let values: [Double]
    private let aspectRatio: Double

    /// Returns nil for a blank picture, which would match nothing reliably.
    init?(pixels: [UInt8], aspectRatio: Double) {
        let mean = pixels.reduce(0) { $0 + Double($1) } / Double(max(pixels.count, 1))
        let centered = pixels.map { Double($0) - mean }
        let length = centered.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length > Double(pixels.count).squareRoot() else { return nil }
        self.values = centered.map { $0 / length }
        self.aspectRatio = aspectRatio
    }

    /// Pixel correlation, up to 1.0 for the same picture. Zero when the shapes differ.
    public func match(_ other: ImageSignature) -> Double {
        guard abs(aspectRatio / other.aspectRatio - 1) <= Self.aspectTolerance else { return 0 }
        return zip(values, other.values).reduce(0) { $0 + $1.0 * $1.1 }
    }
}

// MARK: - Date Trust

/// How much a photo's date can be believed, from least to most.
enum DateTrust: Int, Comparable {
    case missing
    /// Looks like a default for "no date" or a camera clock reset.
    case placeholder
    case plausible
    /// The date differs from the file's own date, so someone corrected it.
    case corrected

    /// EXIF dates carry no time zone, so smaller differences prove nothing.
    static let correctionTolerance: TimeInterval = 36 * 3600

    init(candidate: KeeperCandidate) {
        guard let date = candidate.date else { self = .missing; return }
        if Self.isNear(date, Self.epochDates) { self = .placeholder; return }
        if Self.wasCorrected(date, candidate) { self = .corrected; return }
        if Self.isNear(date, Self.clockResetDates) { self = .placeholder; return }

        // Undated photos can surface as some date in the 1970s, before digital cameras.
        let hasFileDate = candidate.fileDate != nil || candidate.digitizedDate != nil
        self = !hasFileDate && Self.seventies.contains(date) ? .placeholder : .plausible
    }

    /// Whether the date is one that software or a camera sets when it has no date.
    static func isDefaultDate(_ date: Date) -> Bool {
        isNear(date, epochDates + clockResetDates)
    }

    static func < (lhs: DateTrust, rhs: DateTrust) -> Bool { lhs.rawValue < rhs.rawValue }

    private static let epochDates = [utcDate(1904), utcDate(1970)]
    private static let clockResetDates = [utcDate(1980), utcDate(2000), utcDate(2001)]
    private static let seventies = utcDate(1970)..<utcDate(1980)

    private static func wasCorrected(_ date: Date, _ candidate: KeeperCandidate) -> Bool {
        [candidate.fileDate, candidate.digitizedDate].contains { embedded in
            embedded.map { abs($0.timeIntervalSince(date)) > correctionTolerance } ?? false
        }
    }

    private static func isNear(_ date: Date, _ references: [Date]) -> Bool {
        references.contains { abs($0.timeIntervalSince(date)) <= 24 * 3600 }
    }

    private static func utcDate(_ year: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
    }
}

// MARK: - Recommendation

public struct KeeperRecommendation: Equatable, Sendable {
    public struct Keeper: Equatable, Sendable {
        public let id: String
        public let reason: String
    }

    /// Photos to keep, best first. Empty only when the group is empty.
    public let keepers: [Keeper]

    public func reason(for id: String) -> String? {
        keepers.first { $0.id == id }?.reason
    }
}

// MARK: - Keeper Selector

/// Chooses which photos of a group to keep.
///
/// Copies of one image go through ordered rules, and the first rule that separates them
/// decides. Different shots are ranked by content, and more than one can be kept.
/// When signals conflict the selector keeps more, because the rest gets deleted.
public struct KeeperSelector: Sendable {
    /// At or above this similarity, two photos are copies of one image.
    public static let copySimilarity: Float = 0.95
    /// At or above this pixel match, two photos are copies even if resized or re-encoded.
    static let copyPixelMatch = 0.995
    /// Below this similarity, two shots differ enough to keep both.
    static let distinctSimilarity: Float = 0.90
    static let comparableResolution = 0.9
    static let sameMoment: TimeInterval = 24 * 3600
    /// Shots closer together than this are one burst, which needs only its best shot.
    static let burstInterval: TimeInterval = 60
    static let qualityMargin = 0.1
    static let fileSizeMargin = 1.1

    public init() {}

    /// - Parameter similarity: Visual similarity of two photo IDs, or nil if unknown.
    public func recommend(
        _ candidates: [KeeperCandidate],
        similarity: (String, String) -> Float?
    ) -> KeeperRecommendation {
        let shots = groupCopies(candidates, similarity: similarity).map(selectCopies)
        guard shots.count > 1 else {
            return KeeperRecommendation(keepers: (shots.first ?? []).map(\.keeper))
        }
        return KeeperRecommendation(keepers: selectShots(shots, similarity: similarity))
    }

    // MARK: - Copies

    private struct Pick {
        let candidate: KeeperCandidate
        let reasons: [String]

        var keeper: KeeperRecommendation.Keeper {
            .init(id: candidate.id, reason: reasons.isEmpty ? "Copies are equivalent" : reasons.joined(separator: "; "))
        }
    }

    private func groupCopies(
        _ candidates: [KeeperCandidate],
        similarity: (String, String) -> Float?
    ) -> [[KeeperCandidate]] {
        var clusters: [[KeeperCandidate]] = []
        for candidate in candidates {
            func isCopy(_ cluster: [KeeperCandidate]) -> Bool {
                cluster.contains { member in
                    if (similarity(member.id, candidate.id) ?? 0) >= Self.copySimilarity { return true }
                    guard let left = member.signature, let right = candidate.signature else { return false }
                    return left.match(right) >= Self.copyPixelMatch
                }
            }
            let merged = clusters.filter(isCopy).flatMap { $0 } + [candidate]
            clusters = clusters.filter { !isCopy($0) } + [merged]
        }
        return clusters
    }

    /// Returns the best copy, plus a second one if the best image lacks the best date.
    private func selectCopies(_ copies: [KeeperCandidate]) -> [Pick] {
        let best = selectBest(copies)
        let wellDated = bestDated(copies)
        guard !wellDated.contains(where: { $0.id == best.candidate.id }) else { return [best] }

        let dated = selectBest(wellDated).candidate
        return [best, Pick(candidate: dated, reasons: ["\(dateReason(dated)), but lower resolution"])]
    }

    private func selectBest(_ copies: [KeeperCandidate]) -> Pick {
        var remaining = copies
        var reasons: [String] = []

        func narrow(_ reason: (KeeperCandidate) -> String, _ rule: ([KeeperCandidate]) -> [KeeperCandidate]) {
            let kept = rule(remaining)
            guard !kept.isEmpty, kept.count < remaining.count else { return }
            remaining = kept
            reasons.append(reason(kept[0]))
        }

        narrow({ _ in "Higher resolution" }, highestResolution)
        narrow(dateReason, bestDated)
        narrow({ _ in "Favorite" }) { $0.filter(\.isFavorite) }
        narrow({ _ in "Edited" }) { $0.filter(\.isEdited) }
        narrow({ _ in "RAW" }) { $0.filter(\.isRAW) }
        narrow({ _ in "Live Photo" }) { $0.filter(\.isLivePhoto) }
        narrow({ _ in "Better faces or composition" }, bestContent)
        narrow({ _ in "Camera original format" }) { $0.filter { $0.uniformTypeIdentifier == "public.heic" } }
        narrow({ _ in "Larger file" }, largestFile)

        let winner = remaining.min { ($0.date ?? .distantFuture, $0.id) < ($1.date ?? .distantFuture, $1.id) }!
        return Pick(candidate: winner, reasons: reasons)
    }

    // MARK: - Rules

    private func highestResolution(_ copies: [KeeperCandidate]) -> [KeeperCandidate] {
        let largest = Double(copies.map(\.pixelCount).max() ?? 0)
        return copies.filter { Double($0.pixelCount) >= largest * Self.comparableResolution }
    }

    /// Keeps photos that carry the most believable date; the oldest wins among equals.
    func bestDated(_ copies: [KeeperCandidate]) -> [KeeperCandidate] {
        guard let trust = copies.map(\.dateTrust).max(), trust != .missing,
              let target = copies.filter({ $0.dateTrust == trust }).compactMap(\.date).min() else {
            return copies
        }
        return copies.filter { copy in
            copy.date.map { abs($0.timeIntervalSince(target)) <= Self.sameMoment } ?? false
        }
    }

    private func dateReason(_ candidate: KeeperCandidate) -> String {
        candidate.dateTrust == .corrected ? "Corrected date" : "Oldest reliable date"
    }

    private func bestContent(_ copies: [KeeperCandidate]) -> [KeeperCandidate] {
        guard let scores = contentScores(copies), let best = scores.values.max() else { return copies }
        return copies.filter { scores[$0.id]! >= best - Self.qualityMargin }
    }

    private func largestFile(_ copies: [KeeperCandidate]) -> [KeeperCandidate] {
        let largest = Double(copies.map(\.fileSize).max() ?? 0)
        return copies.filter { Double($0.fileSize) * Self.fileSizeMargin >= largest }
    }

    /// Content scores, or nil unless every photo can be scored the same way.
    private func contentScores(_ photos: [KeeperCandidate]) -> [String: Double]? {
        let faces = photos.compactMap(\.faceQuality)
        let aesthetics = photos.compactMap(\.aesthetics)
        let hasFaces = faces.count == photos.count
        let hasAesthetics = aesthetics.count == photos.count
        guard hasFaces || hasAesthetics else { return nil }

        return Dictionary(uniqueKeysWithValues: photos.map { photo in
            let parts = [hasFaces ? photo.faceQuality : nil, hasAesthetics ? photo.aesthetics : nil].compactMap { $0 }
            return (photo.id, parts.reduce(0, +) / Double(parts.count))
        })
    }

    // MARK: - Different Shots

    private func selectShots(
        _ shots: [[Pick]],
        similarity: (String, String) -> Float?
    ) -> [KeeperRecommendation.Keeper] {
        let leads = shots.map { $0[0].candidate }
        let scores = contentScores(leads)
        let rank: (KeeperCandidate) -> (Double, Int, Int64) = { (scores?[$0.id] ?? 0, $0.pixelCount, $0.fileSize) }
        let ordered = shots.sorted { lhs, rhs in
            let (left, right) = (lhs[0].candidate, rhs[0].candidate)
            return rank(left) == rank(right) ? left.id < right.id : rank(left) > rank(right)
        }
        let bestScore = scores?.values.max() ?? 0

        var kept: [KeeperCandidate] = []
        var keepers: [KeeperRecommendation.Keeper] = []

        for shot in ordered {
            let lead = shot[0].candidate
            let reason: String
            if kept.isEmpty {
                reason = scores == nil ? "Highest resolution shot" : "Best shot"
            } else if shot.contains(where: { $0.candidate.isFavorite }) {
                reason = "Favorite"
            } else if kept.allSatisfy({ areTaken($0, lead, apartBy: Self.sameMoment) }) {
                reason = "Taken on a different day"
            } else if (scores?[lead.id] ?? 0) >= bestScore - Self.qualityMargin,
                      kept.allSatisfy({
                          (similarity($0.id, lead.id) ?? 0) < Self.distinctSimilarity
                              && areTaken($0, lead, apartBy: Self.burstInterval)
                      }) {
                reason = "Different shot of similar quality"
            } else {
                continue
            }
            kept.append(lead)
            keepers.append(.init(id: lead.id, reason: reason))
            keepers += shot.dropFirst().map(\.keeper)
        }
        return keepers
    }

    private func areTaken(_ lhs: KeeperCandidate, _ rhs: KeeperCandidate, apartBy interval: TimeInterval) -> Bool {
        guard let left = lhs.date, let right = rhs.date else { return false }
        return abs(left.timeIntervalSince(right)) > interval
    }
}
