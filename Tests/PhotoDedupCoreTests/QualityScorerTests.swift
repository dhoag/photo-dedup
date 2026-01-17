import XCTest
@testable import PhotoDedupCore

final class QualityScorerTests: XCTestCase {

    var scorer: QualityScorer!

    override func setUp() {
        super.setUp()
        scorer = QualityScorer()
    }

    override func tearDown() {
        scorer = nil
        super.tearDown()
    }

    // MARK: - Score Normalization Tests

    func testScoreIsAlwaysInZeroToOneRange() {
        // Test with various extreme inputs
        let testCases: [QualityScoringInput] = [
            // Minimum values
            QualityScoringInput(pixelCount: 0, bitDepth: nil, uniformTypeIdentifier: nil, fileSize: 0, creationDate: nil),

            // Maximum values (beyond expected)
            QualityScoringInput(pixelCount: 200_000_000, bitDepth: 32, uniformTypeIdentifier: "com.adobe.raw-image", fileSize: 500_000_000, creationDate: nil),

            // Typical JPEG
            QualityScoringInput(pixelCount: 12_000_000, bitDepth: 8, uniformTypeIdentifier: "public.jpeg", fileSize: 5_000_000, creationDate: nil),

            // Typical RAW
            QualityScoringInput(pixelCount: 24_000_000, bitDepth: 14, uniformTypeIdentifier: "com.canon.cr2-raw-image", fileSize: 25_000_000, creationDate: nil),
        ]

        for input in testCases {
            let score = scorer.computeScore(for: input)
            XCTAssertGreaterThanOrEqual(score, 0.0, "Score should be >= 0")
            XCTAssertLessThanOrEqual(score, 1.0, "Score should be <= 1")
        }
    }

    func testScoreWithAllZeroInputsIsMinimum() {
        let input = QualityScoringInput(
            pixelCount: 0,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )

        let score = scorer.computeScore(for: input)

        // With 0 pixels, 8-bit (0.5 normalized), no RAW, 0 file size:
        // score = (0 * 0.5) + (0.5 * 0.2) + (0 * 0.2) + (0 * 0.1) = 0.1
        XCTAssertEqual(score, 0.1, accuracy: 0.001)
    }

    func testScoreWithMaximumInputsApproachesOne() {
        let input = QualityScoringInput(
            pixelCount: 50_000_000,  // Max expected
            bitDepth: 16,             // Max expected
            uniformTypeIdentifier: "com.adobe.raw-image",
            fileSize: 100_000_000,    // Max expected
            creationDate: nil
        )

        let score = scorer.computeScore(for: input)

        // score = (1.0 * 0.5) + (1.0 * 0.2) + (1.0 * 0.2) + (1.0 * 0.1) = 1.0
        XCTAssertEqual(score, 1.0, accuracy: 0.001)
    }

    // MARK: - Resolution Tests

    func testHigherResolutionScoresHigher() {
        let lowRes = QualityScoringInput(
            pixelCount: 2_000_000,  // 2 MP
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 1_000_000,
            creationDate: nil
        )

        let highRes = QualityScoringInput(
            pixelCount: 24_000_000,  // 24 MP
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 1_000_000,
            creationDate: nil
        )

        let lowScore = scorer.computeScore(for: lowRes)
        let highScore = scorer.computeScore(for: highRes)

        XCTAssertGreaterThan(highScore, lowScore, "Higher resolution photo should score higher")
    }

    func testResolutionHasHalfOfTotalWeight() {
        // Test that pixel count contributes 50% of the score
        let baseInput = QualityScoringInput(
            pixelCount: 0,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )

        let maxPixelInput = QualityScoringInput(
            pixelCount: 50_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )

        let baseScore = scorer.computeScore(for: baseInput)
        let maxPixelScore = scorer.computeScore(for: maxPixelInput)

        // Difference should be 0.5 (the weight of pixel count)
        XCTAssertEqual(maxPixelScore - baseScore, 0.5, accuracy: 0.001)
    }

    // MARK: - RAW Format Tests

    func testRAWScoresHigherThanJPEGWithSameResolution() {
        let jpeg = QualityScoringInput(
            pixelCount: 24_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 5_000_000,
            creationDate: nil
        )

        let raw = QualityScoringInput(
            pixelCount: 24_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "com.canon.cr2-raw-image",
            fileSize: 5_000_000,
            creationDate: nil
        )

        let jpegScore = scorer.computeScore(for: jpeg)
        let rawScore = scorer.computeScore(for: raw)

        XCTAssertGreaterThan(rawScore, jpegScore, "RAW photo should score higher than JPEG with same resolution")
    }

    func testRAWFormatContributesTwentyPercent() {
        let nonRaw = QualityScoringInput(
            pixelCount: 25_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 50_000_000,
            creationDate: nil
        )

        let raw = QualityScoringInput(
            pixelCount: 25_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "com.adobe.raw-image",
            fileSize: 50_000_000,
            creationDate: nil
        )

        let nonRawScore = scorer.computeScore(for: nonRaw)
        let rawScore = scorer.computeScore(for: raw)

        // Difference should be 0.2 (the weight of RAW format)
        XCTAssertEqual(rawScore - nonRawScore, 0.2, accuracy: 0.001)
    }

    // MARK: - RAW Detection Tests

    func testIsRAWFormatDetectsCanonFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.canon.cr2-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("com.canon.cr3-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("com.canon.crw-raw-image"))
    }

    func testIsRAWFormatDetectsNikonFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.nikon.nef-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("com.nikon.nrw-raw-image"))
    }

    func testIsRAWFormatDetectsSonyFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.sony.arw-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("com.sony.sr2-raw-image"))
    }

    func testIsRAWFormatDetectsAdobeDNG() {
        XCTAssertTrue(scorer.isRAWFormat("com.adobe.dng-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("com.adobe.raw-image"))
    }

    func testIsRAWFormatDetectsOlympusFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.olympus.orf-raw-image"))
    }

    func testIsRAWFormatDetectsPanasonicFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.panasonic.rw2-raw-image"))
    }

    func testIsRAWFormatDetectsFujifilmFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.fuji.raf-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("com.fujifilm.raf-raw-image"))
    }

    func testIsRAWFormatDetectsPentaxFormats() {
        XCTAssertTrue(scorer.isRAWFormat("com.pentax.pef-raw-image"))
    }

    func testIsRAWFormatDetectsGenericRAW() {
        XCTAssertTrue(scorer.isRAWFormat("public.camera-raw-image"))
    }

    func testIsRAWFormatReturnsFalseForJPEG() {
        XCTAssertFalse(scorer.isRAWFormat("public.jpeg"))
        XCTAssertFalse(scorer.isRAWFormat("public.jpg"))
    }

    func testIsRAWFormatReturnsFalseForPNG() {
        XCTAssertFalse(scorer.isRAWFormat("public.png"))
    }

    func testIsRAWFormatReturnsFalseForHEIC() {
        XCTAssertFalse(scorer.isRAWFormat("public.heic"))
        XCTAssertFalse(scorer.isRAWFormat("public.heif"))
    }

    func testIsRAWFormatReturnsFalseForNil() {
        XCTAssertFalse(scorer.isRAWFormat(nil))
    }

    func testIsRAWFormatIsCaseInsensitive() {
        XCTAssertTrue(scorer.isRAWFormat("COM.CANON.CR2-RAW-IMAGE"))
        XCTAssertTrue(scorer.isRAWFormat("Com.Adobe.Raw-Image"))
    }

    func testIsRAWFormatDetectsUTIsContainingRAW() {
        // Some dynamic UTIs may contain "raw" but not be in our explicit list
        XCTAssertTrue(scorer.isRAWFormat("com.unknown.camera-raw-image"))
        XCTAssertTrue(scorer.isRAWFormat("dyn.rawformat"))
    }

    // MARK: - File Size Tests

    func testLargerFileSizeScoresHigher() {
        let smallFile = QualityScoringInput(
            pixelCount: 12_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 1_000_000,  // 1 MB
            creationDate: nil
        )

        let largeFile = QualityScoringInput(
            pixelCount: 12_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 50_000_000,  // 50 MB
            creationDate: nil
        )

        let smallScore = scorer.computeScore(for: smallFile)
        let largeScore = scorer.computeScore(for: largeFile)

        XCTAssertGreaterThan(largeScore, smallScore, "Larger file should score higher")
    }

    func testFileSizeContributesTenPercent() {
        let zeroSize = QualityScoringInput(
            pixelCount: 25_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )

        let maxSize = QualityScoringInput(
            pixelCount: 25_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 100_000_000,
            creationDate: nil
        )

        let zeroScore = scorer.computeScore(for: zeroSize)
        let maxScore = scorer.computeScore(for: maxSize)

        // Difference should be 0.1 (the weight of file size)
        XCTAssertEqual(maxScore - zeroScore, 0.1, accuracy: 0.001)
    }

    // MARK: - Bit Depth Tests

    func testHigherBitDepthScoresHigher() {
        let eightBit = QualityScoringInput(
            pixelCount: 24_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 10_000_000,
            creationDate: nil
        )

        let sixteenBit = QualityScoringInput(
            pixelCount: 24_000_000,
            bitDepth: 16,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 10_000_000,
            creationDate: nil
        )

        let eightBitScore = scorer.computeScore(for: eightBit)
        let sixteenBitScore = scorer.computeScore(for: sixteenBit)

        XCTAssertGreaterThan(sixteenBitScore, eightBitScore, "16-bit photo should score higher than 8-bit")
    }

    func testBitDepthNormalization() {
        // 8-bit should normalize to 0.5
        let eightBit = QualityScoringInput(
            pixelCount: 0,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )
        let eightBitScore = scorer.computeScore(for: eightBit)
        // Only bit depth contributes: 0.5 * 0.2 = 0.1
        XCTAssertEqual(eightBitScore, 0.1, accuracy: 0.001)

        // 16-bit should normalize to 1.0
        let sixteenBit = QualityScoringInput(
            pixelCount: 0,
            bitDepth: 16,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )
        let sixteenBitScore = scorer.computeScore(for: sixteenBit)
        // Only bit depth contributes: 1.0 * 0.2 = 0.2
        XCTAssertEqual(sixteenBitScore, 0.2, accuracy: 0.001)
    }

    func testNilBitDepthDefaultsToEight() {
        let nilBitDepth = QualityScoringInput(
            pixelCount: 25_000_000,
            bitDepth: nil,
            uniformTypeIdentifier: nil,
            fileSize: 50_000_000,
            creationDate: nil
        )

        let eightBit = QualityScoringInput(
            pixelCount: 25_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 50_000_000,
            creationDate: nil
        )

        XCTAssertEqual(scorer.computeScore(for: nilBitDepth), scorer.computeScore(for: eightBit))
    }

    // MARK: - Keeper Selection Tests

    func testSelectKeeperReturnsHighestScoringPhoto() {
        let photos = [
            Photo(id: "low", qualityScore: 0.3, createdAt: Date()),
            Photo(id: "high", qualityScore: 0.9, createdAt: Date()),
            Photo(id: "medium", qualityScore: 0.5, createdAt: Date()),
        ]

        let keeper = scorer.selectKeeper(from: photos)

        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.id, "high")
    }

    func testSelectKeeperUsesCreationDateAsTieBreaker() {
        let oldDate = Date(timeIntervalSince1970: 1_000_000)
        let newDate = Date(timeIntervalSince1970: 2_000_000)

        let photos = [
            Photo(id: "newer", qualityScore: 0.5, createdAt: newDate),
            Photo(id: "older", qualityScore: 0.5, createdAt: oldDate),
        ]

        let keeper = scorer.selectKeeper(from: photos)

        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.id, "older", "Oldest photo should win as tie-breaker")
    }

    func testSelectKeeperHandlesNilScores() {
        let photos = [
            Photo(id: "noScore", qualityScore: nil, createdAt: Date()),
            Photo(id: "hasScore", qualityScore: 0.5, createdAt: Date()),
        ]

        let keeper = scorer.selectKeeper(from: photos)

        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.id, "hasScore", "Photo with score should win over photo without score")
    }

    func testSelectKeeperHandlesNilDates() {
        let photos = [
            Photo(id: "noDate", qualityScore: 0.5, createdAt: nil),
            Photo(id: "hasDate", qualityScore: 0.5, createdAt: Date()),
        ]

        let keeper = scorer.selectKeeper(from: photos)

        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.id, "hasDate", "Photo with date should win in tie-breaker when other has nil")
    }

    func testSelectKeeperReturnsNilForEmptyArray() {
        let emptyPhotos: [Photo] = []
        let keeper = scorer.selectKeeper(from: emptyPhotos)
        XCTAssertNil(keeper)
    }

    func testSelectKeeperReturnsSinglePhotoWhenOnlyOne() {
        let photo = Photo(id: "only", qualityScore: 0.5, createdAt: Date())
        let keeper = scorer.selectKeeper(from: [photo])

        XCTAssertNotNil(keeper)
        XCTAssertEqual(keeper?.id, "only")
    }

    // MARK: - Keeper Selection with Inputs Tests

    func testSelectKeeperFromInputsReturnsHighestScoring() {
        let inputs: [(id: String, input: QualityScoringInput)] = [
            ("low", QualityScoringInput(pixelCount: 2_000_000, fileSize: 1_000_000)),
            ("high", QualityScoringInput(pixelCount: 50_000_000, fileSize: 100_000_000)),
            ("medium", QualityScoringInput(pixelCount: 10_000_000, fileSize: 5_000_000)),
        ]

        let keeperId = scorer.selectKeeper(from: inputs)

        XCTAssertEqual(keeperId, "high")
    }

    func testSelectKeeperFromInputsUsesDateTieBreaker() {
        let oldDate = Date(timeIntervalSince1970: 1_000_000)
        let newDate = Date(timeIntervalSince1970: 2_000_000)

        let inputs: [(id: String, input: QualityScoringInput)] = [
            ("newer", QualityScoringInput(pixelCount: 10_000_000, fileSize: 5_000_000, creationDate: newDate)),
            ("older", QualityScoringInput(pixelCount: 10_000_000, fileSize: 5_000_000, creationDate: oldDate)),
        ]

        let keeperId = scorer.selectKeeper(from: inputs)

        XCTAssertEqual(keeperId, "older")
    }

    func testSelectKeeperFromInputsReturnsNilForEmpty() {
        let emptyInputs: [(id: String, input: QualityScoringInput)] = []
        let keeperId = scorer.selectKeeper(from: emptyInputs)
        XCTAssertNil(keeperId)
    }

    // MARK: - Photo toScoringInput Extension Tests

    func testPhotoToScoringInputConversion() {
        let date = Date()
        let photo = Photo(
            id: "test",
            pixelCount: 24_000_000,
            fileSize: 10_000_000,
            createdAt: date
        )

        let input = photo.toScoringInput()

        XCTAssertEqual(input.pixelCount, 24_000_000)
        XCTAssertEqual(input.fileSize, 10_000_000)
        XCTAssertEqual(input.creationDate, date)
        XCTAssertNil(input.bitDepth)
        XCTAssertNil(input.uniformTypeIdentifier)
    }

    func testPhotoToScoringInputHandlesNilValues() {
        let photo = Photo(id: "test")

        let input = photo.toScoringInput()

        XCTAssertEqual(input.pixelCount, 0)
        XCTAssertEqual(input.fileSize, 0)
        XCTAssertNil(input.creationDate)
    }

    // MARK: - Edge Cases

    func testExtremelyHighResolutionIsCapped() {
        // A 200MP image should normalize to 1.0, not > 1.0
        let input = QualityScoringInput(
            pixelCount: 200_000_000,  // 200 MP
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )

        let score = scorer.computeScore(for: input)

        // Pixel contribution should be capped at 0.5 (1.0 * 0.5 weight)
        // Total = 0.5 (pixels) + 0.1 (8-bit depth) = 0.6
        XCTAssertEqual(score, 0.6, accuracy: 0.001)
    }

    func testNegativePixelCountTreatedAsZero() {
        // This shouldn't happen in practice, but be defensive
        let input = QualityScoringInput(
            pixelCount: -1_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: nil,
            fileSize: 0,
            creationDate: nil
        )

        let score = scorer.computeScore(for: input)

        XCTAssertGreaterThanOrEqual(score, 0.0)
    }

    func testWeightsSumToOne() {
        let totalWeight = QualityScorer.pixelCountWeight +
                          QualityScorer.bitDepthWeight +
                          QualityScorer.rawFormatWeight +
                          QualityScorer.fileSizeWeight

        XCTAssertEqual(totalWeight, 1.0, accuracy: 0.001, "Weights should sum to 1.0")
    }

    // MARK: - Comprehensive Scoring Tests

    func testTypicalJPEGScore() {
        // 12 MP JPEG, 8-bit, 3 MB file
        let input = QualityScoringInput(
            pixelCount: 12_000_000,
            bitDepth: 8,
            uniformTypeIdentifier: "public.jpeg",
            fileSize: 3_000_000,
            creationDate: nil
        )

        let score = scorer.computeScore(for: input)

        // Expected:
        // pixels: 12M/50M = 0.24 * 0.5 = 0.12
        // depth: 0.5 * 0.2 = 0.1
        // raw: 0 * 0.2 = 0
        // size: 3M/100M = 0.03 * 0.1 = 0.003
        // total = 0.223
        XCTAssertEqual(score, 0.223, accuracy: 0.01)
    }

    func testTypicalRAWScore() {
        // 24 MP RAW (CR2), 14-bit, 25 MB file
        let input = QualityScoringInput(
            pixelCount: 24_000_000,
            bitDepth: 14,
            uniformTypeIdentifier: "com.canon.cr2-raw-image",
            fileSize: 25_000_000,
            creationDate: nil
        )

        let score = scorer.computeScore(for: input)

        // Expected:
        // pixels: 24M/50M = 0.48 * 0.5 = 0.24
        // depth: (0.5 + (14-8)/16) = 0.875 * 0.2 = 0.175
        // raw: 1 * 0.2 = 0.2
        // size: 25M/100M = 0.25 * 0.1 = 0.025
        // total = 0.64
        XCTAssertEqual(score, 0.64, accuracy: 0.01)
    }
}
