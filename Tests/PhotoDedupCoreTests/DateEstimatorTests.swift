import XCTest
@testable import PhotoDedupCore

final class DateEstimatorTests: XCTestCase {
    private let day: TimeInterval = 86400
    private let importDate = Date(timeIntervalSince1970: 1_774_820_000) // March 2026
    private let party = Date(timeIntervalSince1970: 1_072_000_000) // December 2003

    private func embedding(similarity: Float) -> Data {
        let vector: [Float] = [1 - similarity, 0]
        return vector.withUnsafeBytes { Data($0) }
    }

    private func photo(_ id: String, _ date: Date?, _ similarity: Float) -> Photo {
        Photo(id: id, embedding: embedding(similarity: similarity), createdAt: date)
    }

    private func estimate(_ library: [Photo]) -> [DateEstimate] {
        let group = [photo("target", importDate, 1), photo("copy", importDate + 3, 0.97)]
        return DateEstimator().estimate(embedding: embedding(similarity: 1), group: group, library: group + library)
    }

    func testIgnoresGroupImportBatchAndDefaultDates() {
        let epoch = Date(timeIntervalSince1970: 0)
        let result = estimate([
            photo("sameImport", importDate - 3600, 0.9),
            photo("epoch", epoch, 0.9),
            photo("undated", nil, 0.9),
            photo("party", party, 0.54)
        ])
        XCTAssertEqual(result.map(\.bestMatchId), ["party"])
        XCTAssertEqual(result.first?.strength, .possible)
    }

    func testCopiesCountOnceAndKeepTheBetterMatch() {
        let result = estimate([photo("a", party, 0.5), photo("b", party + 1, 0.6)])
        XCTAssertEqual(result.map(\.photoCount), [1])
        XCTAssertEqual(result.first?.bestMatchId, "b")
    }

    func testNearbyDatesMergeAndDistantDatesSplit() {
        let result = estimate([
            photo("a", party, 0.6), photo("b", party + 10 * day, 0.5), photo("c", party + 50 * day, 0.4)
        ])
        XCTAssertEqual(result.map(\.photoCount), [2, 1])
        XCTAssertEqual(result.first?.earliest, party)
        XCTAssertEqual(result.first?.latest, party + 10 * day)
    }

    func testReturnsAtMostThreeWithStrongestFirst() {
        let years = (0..<5).map { photo("y\($0)", party + Double($0) * 400 * day, 0.3 + Float($0) * 0.1) }
        XCTAssertEqual(estimate(years).map(\.bestMatchId), ["y4", "y3", "y2"])
    }

    private func groupEstimate(_ dates: [Date?], fileDates: [Int: Date] = [:]) -> DateEstimate? {
        DateEstimator().groupEstimate(dates.enumerated().map {
            KeeperCandidate(id: "\($0.offset)", date: $0.element, fileDate: fileDates[$0.offset])
        })
    }

    func testGroupOffersItsOldestPlausibleDate() {
        let result = groupEstimate([importDate, party, importDate + 3])
        XCTAssertEqual(result?.bestMatchId, "1")
        XCTAssertEqual(result?.bestMatchDate, party)
        XCTAssertEqual(result?.strength, .group)
        XCTAssertEqual(result?.photoCount, 1)
    }

    func testGroupPrefersCorrectedDate() {
        let result = groupEstimate([party, party + 400 * day], fileDates: [1: importDate])
        XCTAssertEqual(result?.bestMatchId, "1")
    }

    func testGroupOffersNothingWhenDatesAgreeOrAreDefaults() {
        XCTAssertNil(groupEstimate([importDate, importDate + 3]))
        XCTAssertNil(groupEstimate([nil, Date(timeIntervalSince1970: 0)]))
        XCTAssertEqual(groupEstimate([Date(timeIntervalSince1970: 0), party])?.bestMatchId, "1")
    }

    func testNoUsablePhotosGivesNoEstimate() {
        XCTAssertEqual(estimate([]), [])
        XCTAssertEqual(estimate([photo("unrelated", party, 0)]), [])
    }
}
