# Phase 4: PhotoKit Integration - Learnings

## Overview

Phase 4 implemented `PhotoLibraryManager` to provide async/await access to the macOS Photos library via PhotoKit. This class handles authorization, photo fetching, metadata extraction, and deletion operations.

## Key Implementation Details

### Authorization Flow

1. **Authorization Levels**: PhotoKit on macOS 13+ requires `.readWrite` authorization for deletion support
2. **Status Values**:
   - `.authorized` - Full access granted
   - `.limited` - Partial access (user selected specific photos)
   - `.denied` - User explicitly denied access
   - `.restricted` - Parental controls or MDM restrictions
   - `.notDetermined` - Not yet requested
3. **Request Pattern**: Use `PHPhotoLibrary.requestAuthorization(for:)` with async/await
4. **First Run**: Authorization prompt appears only on first access; subsequent runs use cached status

### Batch Fetching Strategy

- **Batch Size**: 500 assets per batch to balance memory usage and performance
- **Enumeration**: Use `PHFetchResult.enumerateObjects(at:options:)` with IndexSet for efficient batch processing
- **Async Yield**: Include `Task.yield()` between batches to prevent UI freezing during large library scans
- **Memory**: Reserve capacity for arrays to avoid reallocations during enumeration

### Image Data Retrieval

- **PHImageRequestOptions Configuration**:
  - `version = .current` - Get edited version if available
  - `deliveryMode = .highQualityFormat` - Full resolution for hashing
  - `isNetworkAccessAllowed = true` - Allow iCloud downloads
  - `isSynchronous = false` - Non-blocking requests
- **Continuation Pattern**: Bridge callback-based `requestImageDataAndOrientation` to async/await using `withCheckedThrowingContinuation`
- **Error Handling**: Check `PHImageErrorKey`, `PHImageCancelledKey`, and `PHImageResultIsInCloudKey` from info dictionary

### Thumbnail Generation

- **PHCachingImageManager**: Pre-fetches thumbnails for smooth scrolling in UI
- **Degraded Images**: `PHImageResultIsDegradedKey` indicates a low-quality placeholder; wait for final callback
- **Target Size**: Pass appropriate CGSize based on UI requirements; PhotoKit handles scaling

### Metadata Extraction

- **Fast Metadata**: `PHAsset` properties (pixelWidth, pixelHeight, creationDate) are cached and fast to access
- **File Size**: Must use `PHAssetResource.assetResources(for:)` and inspect `fileSize` key
- **Cloud Detection**: Check `locallyAvailable` key on asset resources to determine if asset is iCloud-only

### Photo Deletion

- **PHPhotoLibrary.performChanges**: Required wrapper for all modifications
- **Async/Await**: Use `performChanges(_:)` (async version) rather than completion handler version
- **User Confirmation**: System automatically shows confirmation dialog when deleting
- **Recently Deleted**: Photos move to Recently Deleted album (30-day retention)

## Error Types

Custom `PhotoLibraryError` enum provides specific error cases:
- `authorizationDenied` - User denied access
- `authorizationRestricted` - Parental controls
- `authorizationNotDetermined` - Not yet requested
- `imageDataFetchFailed(String)` - Image data unavailable with reason
- `assetNotFound(String)` - Asset no longer exists
- `thumbnailGenerationFailed(String)` - Thumbnail generation error
- `deletionFailed(String)` - Deletion operation failed
- `unexpected(String)` - Catch-all for other errors

## Testing Limitations

PhotoKit tests are inherently limited because:
1. Require actual Photos library access (authorization dialog)
2. System Photos library state is unpredictable
3. Sandboxing in test environment differs from app context

Mitigation strategies:
- Test error types and metadata structs without Photos access
- Test authorization status property (doesn't trigger dialog)
- Comment out integration tests with manual verification notes
- Use protocol abstraction for future mock injection

## Platform Considerations

- **macOS Only**: Use `#if os(macOS)` for NSImage-specific code
- **Photos Framework**: Available on macOS 10.15+ but full async/await requires macOS 13+
- **Entitlements**: CLI requires `com.apple.security.personal-information.photos-library` entitlement for deployment

## Next Steps for Phase 5

The HashingManager will use PhotoLibraryManager to:
1. Fetch image data via `fetchImageData(for:)`
2. Compute SHA-256 hashes for exact duplicate detection
3. Store results in DatabaseManager

## API Summary

```swift
// Authorization
func requestAuthorization() async throws
var authorizationStatus: PHAuthorizationStatus
var isAuthorized: Bool

// Fetching
func fetchPhotoCount() -> Int
func fetchAllPhotos() async throws -> [PHAsset]
func fetchPhotosInBatches(batchHandler:) async throws

// Data Access
func fetchImageData(for asset: PHAsset) async throws -> Data
func fetchThumbnail(for asset: PHAsset, size: CGSize) async throws -> NSImage
func fetchMetadata(for asset: PHAsset) -> PhotoMetadata

// Deletion
func deletePhotos(_ assets: [PHAsset]) async throws
func deletePhoto(_ asset: PHAsset) async throws

// Lookup
func fetchAsset(identifier: String) throws -> PHAsset
func fetchAssets(identifiers: [String]) -> [String: PHAsset]

// Caching
func startCachingImages(for:targetSize:)
func stopCachingImages(for:targetSize:)
func stopCachingAllImages()

// Conversion
func createPhotoModel(from asset: PHAsset, metadata:) -> Photo
```
