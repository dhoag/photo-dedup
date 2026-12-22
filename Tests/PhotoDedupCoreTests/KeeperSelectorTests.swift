import XCTest
@testable import PhotoDedupCore

final class KeeperSelectorTests: XCTestCase {
    private let selector = KeeperSelector()

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)!
    }

    private func photo(_ id: String, _ day: String?, pixels: Int = 12_192_768, bytes: Int64 = 3_000_000) -> KeeperCandidate {
        KeeperCandidate(id: id, pixelCount: pixels, fileSize: bytes, date: day.map { date("\($0) 12:00:00") })
    }

    private func keepers(_ photos: [KeeperCandidate], similarity: Float = 1) -> [String] {
        let forward = selector.recommend(photos) { _, _ in similarity }.keepers.map(\.id)
        let backward = selector.recommend(photos.reversed()) { _, _ in similarity }.keepers.map(\.id)
        XCTAssertEqual(forward, backward, "Input order must not matter")
        return forward
    }

    // MARK: - Dates

    /// Real cases where the user overrode the old size-based pick.
    func testOlderDateBeatsSlightlyLargerFile() {
        XCTAssertEqual(keepers([photo("k", "1981-07-26", bytes: 3_449_074), photo("d", "2020-05-26", bytes: 3_451_636)]), ["k"])
        XCTAssertEqual(keepers([photo("k", "1986-05-26", bytes: 3_077_982), photo("d", "2020-05-26", bytes: 3_081_763)]), ["k"])
        XCTAssertEqual(keepers([photo("k", "2020-10-10", bytes: 167_911), photo("d", "2024-10-09", bytes: 181_889)]), ["k"])
        XCTAssertEqual(keepers([
            photo("k", "2018-08-13", bytes: 563_106),
            photo("d1", "2024-08-13", bytes: 568_794),
            photo("d2", "2020-08-13", bytes: 560_279)
        ]), ["k"])
    }

    func testCorrectedDateBeatsUndatedPhoto() {
        var corrected = photo("corrected", "1981-07-26")
        corrected.fileDate = date("2023-03-01 10:00:00")
        for undated in [nil, "1970-01-01", "1969-12-31", "1974-06-15", "1980-01-01"] as [String?] {
            XCTAssertEqual(keepers([corrected, photo("undated", undated, bytes: 9_000_000)]), ["corrected"], undated ?? "nil")
        }
    }

    func testUndatedPhotoLosesToUnprovenNewerDate() {
        for undated in [nil, "1970-01-01", "1974-06-15", "1980-01-01", "2000-01-01"] as [String?] {
            XCTAssertEqual(keepers([photo("dated", "2004-07-04"), photo("undated", undated)]), ["dated"], undated ?? "nil")
        }
    }

    func testCorrectedDateBeatsOlderFileDate() {
        var corrected = photo("corrected", "2012-06-01")
        corrected.fileDate = date("2005-01-01 00:00:00")
        var wrongClock = photo("wrongClock", "2005-01-01")
        wrongClock.fileDate = date("2005-01-01 12:00:00")
        XCTAssertEqual(keepers([corrected, wrongClock]), ["corrected"])
    }

    func testCorrectionToTheSeventiesOrNewYearIsTrusted() {
        for day in ["1975-08-02", "1980-01-01", "2000-01-01"] {
            var corrected = photo("corrected", day)
            corrected.fileDate = date("2023-03-01 10:00:00")
            XCTAssertEqual(keepers([corrected, photo("scan", "2023-03-01")]), ["corrected"], day)
        }
    }

    func testDateCorrectedInsideTheFileIsRecognizedByScanDate() {
        var corrected = photo("corrected", "1975-08-02")
        corrected.fileDate = date("1975-08-02 12:00:00")
        corrected.digitizedDate = date("2023-03-01 10:00:00")
        XCTAssertEqual(corrected.dateTrust, .corrected)
    }

    func testTimeZoneOffsetIsNotACorrection() {
        var candidate = photo("a", "2020-05-26")
        candidate.fileDate = date("2020-05-27 02:00:00")
        XCTAssertEqual(candidate.dateTrust, .plausible)
    }

    // MARK: - Other Copy Rules

    func testKeepsBothWhenBestImageLacksBestDate() {
        let result = selector.recommend([
            photo("large", "2023-03-01"), photo("dated", "1981-07-26", pixels: 2_000_000)
        ]) { _, _ in 1 }
        XCTAssertEqual(result.keepers.map(\.id), ["large", "dated"])
        XCTAssertEqual(result.reason(for: "dated"), "Oldest reliable date, but lower resolution")
    }

    func testHigherResolutionWinsWhenDatesMatch() {
        XCTAssertEqual(keepers([photo("small", "2020-05-26", pixels: 2_000_000, bytes: 9_000_000), photo("large", "2020-05-26")]), ["large"])
    }

    func testFavoriteBeatsLargerFile() {
        var favorite = photo("favorite", "2020-05-26")
        favorite.isFavorite = true
        XCTAssertEqual(keepers([favorite, photo("larger", "2020-05-26", bytes: 9_000_000)]), ["favorite"])
    }

    func testHEICBeatsLargerJPEG() {
        var heic = photo("heic", "2020-05-26")
        heic.uniformTypeIdentifier = "public.heic"
        var jpeg = photo("jpeg", "2020-05-26", bytes: 9_000_000)
        jpeg.uniformTypeIdentifier = "public.jpeg"
        XCTAssertEqual(keepers([heic, jpeg]), ["heic"])
    }

    func testLargerFileWinsWhenNothingElseDiffers() {
        XCTAssertEqual(keepers([photo("a", "2020-05-26"), photo("b", "2020-05-26", bytes: 9_000_000)]), ["b"])
    }

    func testIdenticalPhotosKeepExactlyOne() {
        XCTAssertEqual(keepers([photo("b", "2020-05-26"), photo("a", "2020-05-26")]), ["a"])
    }

    func testEmptyAndSingleGroups() {
        XCTAssertEqual(keepers([]), [])
        XCTAssertEqual(keepers([photo("only", nil)]), ["only"])
    }

    // MARK: - Different Shots

    private func shot(_ id: String, quality: Double, day: String = "2020-05-26") -> KeeperCandidate {
        var result = photo(id, day)
        result.aesthetics = quality
        return result
    }

    func testCloseShotsKeepOnlyTheBest() {
        XCTAssertEqual(keepers([shot("blink", quality: 0.8), shot("smile", quality: 0.85)], similarity: 0.92), ["smile"])
    }

    func testDistinctShotsOfSimilarQualityAreBothKept() {
        var later = shot("a", quality: 0.8)
        later.date = date("2020-05-26 12:05:00")
        XCTAssertEqual(keepers([later, shot("b", quality: 0.85)], similarity: 0.85), ["b", "a"])
    }

    func testBurstKeepsOnlyTheBestEvenWhenFramesDiffer() {
        var next = shot("a", quality: 0.8)
        next.date = date("2020-05-26 12:00:01")
        XCTAssertEqual(keepers([next, shot("b", quality: 0.85)], similarity: 0.85), ["b"])
    }

    func testDistinctButPoorShotIsDropped() {
        XCTAssertEqual(keepers([shot("blurry", quality: 0.3), shot("sharp", quality: 0.85)], similarity: 0.85), ["sharp"])
    }

    func testLookalikesFromDifferentDaysAreBothKept() {
        XCTAssertEqual(
            keepers([shot("2019", quality: 0.3, day: "2019-05-26"), shot("2020", quality: 0.85)], similarity: 0.92),
            ["2020", "2019"]
        )
    }

    private func signature(_ pixel: (Int) -> Int, aspectRatio: Double = 1.5) -> ImageSignature? {
        ImageSignature(pixels: (0..<ImageSignature.side * ImageSignature.side).map { UInt8(pixel($0)) }, aspectRatio: aspectRatio)
    }

    func testResharedCopyIsRecognizedByPixels() {
        var original = shot("original", quality: 0.7, day: "2016-05-29")
        original.signature = signature { $0 % 200 }
        var reshared = shot("reshared", quality: 0.8, day: "2022-05-29")
        reshared.signature = signature { $0 % 200 + 20 }
        XCTAssertEqual(keepers([original, reshared], similarity: 0.88), ["original"])

        reshared.signature = signature { $0 / 64 * 3 }
        XCTAssertEqual(keepers([original, reshared], similarity: 0.88), ["reshared", "original"])
    }

    func testBlankAndDifferentlyShapedPicturesDoNotMatch() {
        XCTAssertNil(signature { _ in 128 })
        let wide = signature({ $0 % 200 }, aspectRatio: 1.78)!
        XCTAssertEqual(wide.match(signature { $0 % 200 }!), 0)
    }

    func testFavoriteShotIsAlwaysKept() {
        var favorite = shot("favorite", quality: 0.3)
        favorite.isFavorite = true
        XCTAssertEqual(keepers([favorite, shot("sharp", quality: 0.85)], similarity: 0.92), ["sharp", "favorite"])
    }
}
