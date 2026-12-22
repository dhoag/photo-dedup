import Foundation

/// A period in which a photo was probably taken, judged from similar photos.
public struct DateEstimate: Equatable, Sendable {
    public enum Strength: String, Sendable {
        case group = "Already in this group"
        case good = "Good match"
        case possible = "Possible"
        case weak = "Weak guess"
    }

    public let earliest: Date
    public let latest: Date
    public let bestMatchId: String
    public let bestMatchDate: Date
    /// Similarity of the best match, 0-1.
    public let similarity: Double
    /// Photos that support this period, not counting copies.
    public let photoCount: Int
    /// True when the date comes from the group itself, not from similar photos.
    public var isFromGroup = false

    public var strength: Strength {
        if isFromGroup { return .group }
        switch similarity {
        case 0.60...: return .good
        case 0.45...: return .possible
        default: return .weak
        }
    }
}

/// Estimates when a photo was taken from the dates of similar photos.
public struct DateEstimator: Sendable {
    public static let maxEstimates = 3
    static let neighborCount = 20
    /// Photos dated this close to the group probably share its wrong import date.
    static let importWindow: TimeInterval = 24 * 3600
    static let periodGap: TimeInterval = 30 * 24 * 3600
    static let copyInterval: TimeInterval = 5

    private struct Neighbor {
        let id: String
        let date: Date
        let similarity: Double
    }

    private let similarityEngine: SimilarityEngine

    public init(similarityEngine: SimilarityEngine = .shared) {
        self.similarityEngine = similarityEngine
    }

    /// - Parameters:
    ///   - embedding: The embedding of the photo to date.
    ///   - group: The photo and its duplicates. Their dates are not believed.
    ///   - library: All indexed photos.
    /// - Returns: At most three periods, most likely first.
    public func estimate(embedding: Data, group: [Photo], library: [Photo]) -> [DateEstimate] {
        let neighbors = library
            .compactMap { neighbor($0, embedding: embedding, group: group) }
            .sorted { $0.similarity > $1.similarity }
            .prefix(Self.neighborCount)

        let photosPerYear = Dictionary(grouping: library.compactMap(\.createdAt), by: year).mapValues(\.count)
        return splitIntoPeriods(Array(neighbors))
            .map { period in (estimate: summarize(period), score: score(period, photosPerYear: photosPerYear)) }
            .sorted { $0.score > $1.score }
            .prefix(Self.maxEstimates)
            .map(\.estimate)
    }

    /// The most believable date in the group, or nil when no photo's date is better than the rest.
    ///
    /// When all dates agree there is nothing to offer: that is the date the user doubts.
    public func groupEstimate(_ candidates: [KeeperCandidate]) -> DateEstimate? {
        let wellDated = KeeperSelector().bestDated(candidates)
        guard wellDated.count < candidates.count,
              let trust = wellDated.map(\.dateTrust).max(), trust > .placeholder,
              let best = wellDated.filter({ $0.dateTrust == trust }).min(by: { $0.date! < $1.date! }),
              let date = best.date else {
            return nil
        }
        return DateEstimate(
            earliest: date, latest: date, bestMatchId: best.id, bestMatchDate: date,
            similarity: 1, photoCount: wellDated.count, isFromGroup: true
        )
    }

    private func neighbor(_ photo: Photo, embedding: Data, group: [Photo]) -> Neighbor? {
        guard let date = photo.createdAt, let candidate = photo.embedding,
              !DateTrust.isDefaultDate(date),
              !group.contains(where: { $0.id == photo.id || isSameImport($0.createdAt, date) }),
              let similarity = try? similarityEngine.computeSimilarity(embedding1: embedding, embedding2: candidate),
              similarity > 0 else {
            return nil
        }
        return Neighbor(id: photo.id, date: date, similarity: Double(similarity))
    }

    private func isSameImport(_ groupDate: Date?, _ date: Date) -> Bool {
        groupDate.map { abs($0.timeIntervalSince(date)) <= Self.importWindow } ?? false
    }

    /// Splits by date at large gaps and drops copies, keeping the more similar one.
    private func splitIntoPeriods(_ neighbors: [Neighbor]) -> [[Neighbor]] {
        var periods: [[Neighbor]] = []
        for neighbor in neighbors.sorted(by: { $0.date < $1.date }) {
            guard let previous = periods.last?.last,
                  neighbor.date.timeIntervalSince(previous.date) <= Self.periodGap else {
                periods.append([neighbor])
                continue
            }
            if neighbor.date.timeIntervalSince(previous.date) > Self.copyInterval {
                periods[periods.count - 1].append(neighbor)
            } else if neighbor.similarity > previous.similarity {
                periods[periods.count - 1][periods[periods.count - 1].count - 1] = neighbor
            }
        }
        return periods
    }

    /// Without the division, years with many photos would win by volume alone.
    private func score(_ period: [Neighbor], photosPerYear: [Int: Int]) -> Double {
        let support = period.reduce(0) { $0 + pow($1.similarity, 3) }
        return support / Double(photosPerYear[year(best(period).date)] ?? 1).squareRoot()
    }

    private func summarize(_ period: [Neighbor]) -> DateEstimate {
        let best = best(period)
        return DateEstimate(
            earliest: period[0].date,
            latest: period[period.count - 1].date,
            bestMatchId: best.id,
            bestMatchDate: best.date,
            similarity: best.similarity,
            photoCount: period.count
        )
    }

    private func best(_ period: [Neighbor]) -> Neighbor {
        period.max { $0.similarity < $1.similarity }!
    }

    private func year(_ date: Date) -> Int {
        Calendar.current.component(.year, from: date)
    }
}
