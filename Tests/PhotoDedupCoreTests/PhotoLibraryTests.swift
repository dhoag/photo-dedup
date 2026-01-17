import XCTest
@testable import PhotoDedupCore
import Photos

final class PhotoLibraryTests: XCTestCase {

    // MARK: - PhotoMetadata Tests

    func testPhotoMetadataInitialization() {
        let metadata = PhotoMetadata(
            pixelWidth: 4032,
            pixelHeight: 3024,
            creationDate: Date(timeIntervalSince1970: 1700000000),
            fileSize: 5_000_000,
            isCloudAsset: false
        )

        XCTAssertEqual(metadata.pixelWidth, 4032)
        XCTAssertEqual(metadata.pixelHeight, 3024)
        XCTAssertNotNil(metadata.creationDate)
        XCTAssertEqual(metadata.fileSize, 5_000_000)
        XCTAssertFalse(metadata.isCloudAsset)
    }

    func testPhotoMetadataPixelCount() {
        let metadata = PhotoMetadata(
            pixelWidth: 1920,
            pixelHeight: 1080
        )

        XCTAssertEqual(metadata.pixelCount, 1920 * 1080)
        XCTAssertEqual(metadata.pixelCount, 2_073_600)
    }

    func testPhotoMetadataWithNilOptionals() {
        let metadata = PhotoMetadata(
            pixelWidth: 100,
            pixelHeight: 100,
            creationDate: nil,
            fileSize: nil,
            isCloudAsset: true
        )

        XCTAssertNil(metadata.creationDate)
        XCTAssertNil(metadata.fileSize)
        XCTAssertTrue(metadata.isCloudAsset)
    }

    func testPhotoMetadataEquality() {
        let date = Date()
        let metadata1 = PhotoMetadata(
            pixelWidth: 100,
            pixelHeight: 100,
            creationDate: date,
            fileSize: 1000,
            isCloudAsset: false
        )

        let metadata2 = PhotoMetadata(
            pixelWidth: 100,
            pixelHeight: 100,
            creationDate: date,
            fileSize: 1000,
            isCloudAsset: false
        )

        XCTAssertEqual(metadata1, metadata2)
    }

    func testPhotoMetadataInequality() {
        let metadata1 = PhotoMetadata(
            pixelWidth: 100,
            pixelHeight: 100
        )

        let metadata2 = PhotoMetadata(
            pixelWidth: 200,
            pixelHeight: 200
        )

        XCTAssertNotEqual(metadata1, metadata2)
    }

    // MARK: - PhotoLibraryError Tests

    func testAuthorizationDeniedError() {
        let error = PhotoLibraryError.authorizationDenied

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("denied"))
    }

    func testAuthorizationRestrictedError() {
        let error = PhotoLibraryError.authorizationRestricted

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("restricted"))
    }

    func testAuthorizationNotDeterminedError() {
        let error = PhotoLibraryError.authorizationNotDetermined

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("not been requested"))
    }

    func testImageDataFetchFailedError() {
        let error = PhotoLibraryError.imageDataFetchFailed("test-identifier")

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("test-identifier"))
        XCTAssertTrue(error.errorDescription!.contains("fetch"))
    }

    func testAssetNotFoundError() {
        let error = PhotoLibraryError.assetNotFound("missing-asset-123")

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("missing-asset-123"))
        XCTAssertTrue(error.errorDescription!.contains("not found"))
    }

    func testThumbnailGenerationFailedError() {
        let error = PhotoLibraryError.thumbnailGenerationFailed("asset-456")

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("asset-456"))
        XCTAssertTrue(error.errorDescription!.contains("thumbnail"))
    }

    func testDeletionFailedError() {
        let error = PhotoLibraryError.deletionFailed("Permission denied")

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("Permission denied"))
        XCTAssertTrue(error.errorDescription!.contains("deletion"))
    }

    func testUnexpectedError() {
        let error = PhotoLibraryError.unexpected("Something went wrong")

        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("Something went wrong"))
    }

    // MARK: - PhotoLibraryManager Basic Tests

    func testPhotoLibraryManagerSingleton() {
        let manager1 = PhotoLibraryManager.shared
        let manager2 = PhotoLibraryManager.shared

        XCTAssertTrue(manager1 === manager2)
    }

    func testBatchSizeConstant() {
        XCTAssertEqual(PhotoLibraryManager.batchSize, 500)
    }

    func testPhotoLibraryManagerInitialization() {
        // Test that a new instance can be created
        let manager = PhotoLibraryManager()
        XCTAssertNotNil(manager)
    }

    func testAuthorizationStatusProperty() {
        // This test verifies the authorizationStatus property exists and returns a valid status
        let manager = PhotoLibraryManager()
        let status = manager.authorizationStatus

        // The status should be one of the valid PHAuthorizationStatus values
        let validStatuses: [PHAuthorizationStatus] = [
            .notDetermined,
            .restricted,
            .denied,
            .authorized,
            .limited
        ]
        XCTAssertTrue(validStatuses.contains(status))
    }

    func testIsAuthorizedProperty() {
        let manager = PhotoLibraryManager()
        let isAuthorized = manager.isAuthorized
        let status = manager.authorizationStatus

        // isAuthorized should match the authorization status
        if status == .authorized || status == .limited {
            XCTAssertTrue(isAuthorized)
        } else {
            XCTAssertFalse(isAuthorized)
        }
    }

    // MARK: - Integration Tests (Require Authorization)

    // Note: These tests require actual Photos library access and will be skipped
    // if authorization is not granted. They are marked with a comment indicating
    // they should be run manually.

    /*
    // Manual test: Verify authorization prompt appears
    func testRequestAuthorization() async throws {
        let manager = PhotoLibraryManager()
        try await manager.requestAuthorization()
        XCTAssertTrue(manager.isAuthorized)
    }

    // Manual test: Verify photo count works
    func testFetchPhotoCount() {
        let manager = PhotoLibraryManager.shared
        guard manager.isAuthorized else {
            print("Skipping test: Photos not authorized")
            return
        }

        let count = manager.fetchPhotoCount()
        XCTAssertGreaterThanOrEqual(count, 0)
    }

    // Manual test: Verify photo fetching works
    func testFetchAllPhotos() async throws {
        let manager = PhotoLibraryManager.shared
        guard manager.isAuthorized else {
            print("Skipping test: Photos not authorized")
            return
        }

        let photos = try await manager.fetchAllPhotos()
        XCTAssertGreaterThanOrEqual(photos.count, 0)
    }
    */

    // MARK: - Error Handling Tests

    func testDeletePhotosEmptyArrayDoesNotThrow() async throws {
        // Deleting an empty array should succeed without errors
        let manager = PhotoLibraryManager()

        // This should not throw even without authorization
        // because it's a no-op for empty arrays
        do {
            try await manager.deletePhotos([])
        } catch {
            // Expected to fail with authorization error if not authorized
            // but the empty array check happens first
            XCTFail("deletePhotos with empty array should not throw: \(error)")
        }
    }

    // MARK: - Photo Model Conversion Test

    func testPhotoMetadataDefaultValues() {
        let metadata = PhotoMetadata(pixelWidth: 640, pixelHeight: 480)

        XCTAssertEqual(metadata.pixelWidth, 640)
        XCTAssertEqual(metadata.pixelHeight, 480)
        XCTAssertNil(metadata.creationDate)
        XCTAssertNil(metadata.fileSize)
        XCTAssertFalse(metadata.isCloudAsset)
    }
}
