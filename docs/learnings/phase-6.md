# Phase 6: Quality Scoring Algorithm - Learnings

## Summary

Implemented the `QualityScorer` class that computes quality scores for photos to determine which duplicate to keep. The scoring algorithm evaluates photos based on resolution, bit depth, RAW format status, and file size.

## Implementation Details

### Files Created

1. **`Sources/PhotoDedupCore/QualityScorer.swift`** - Core scoring implementation
2. **`Tests/PhotoDedupCoreTests/QualityScorerTests.swift`** - Comprehensive test suite (43 tests)

### Scoring Formula

```
qualityScore = (pixelCount * 0.5) + (bitDepth * 0.2) + (hasRAW * 0.2) + (fileSize * 0.1)
```

Each component is normalized to a 0-1 range before applying weights:

| Component   | Weight | Normalization                              |
|-------------|--------|--------------------------------------------|
| Pixel Count | 50%    | `min(pixelCount / 50,000,000, 1.0)`       |
| Bit Depth   | 20%    | `0.5 + (bitDepth - 8) / 16` (8-bit=0.5, 16-bit=1.0) |
| RAW Format  | 20%    | `1.0` if RAW, `0.0` otherwise             |
| File Size   | 10%    | `min(fileSize / 100,000,000, 1.0)`        |

### Key Classes and Structs

#### QualityScoringInput

A struct that aggregates the properties needed for scoring:

```swift
public struct QualityScoringInput: Equatable, Sendable {
    let pixelCount: Int
    let bitDepth: Int?
    let uniformTypeIdentifier: String?
    let fileSize: Int64
    let creationDate: Date?
}
```

#### QualityScorer

The main class providing:

- `computeScore(for:)` - Computes a score from 0-1 for a single photo
- `isRAWFormat(_:)` - Detects RAW formats from UTI strings
- `selectKeeper(from:)` - Selects highest-quality photo from duplicates
- `scorePhotos(_:using:)` - Batch scoring with PHAsset metadata

## Technical Decisions

### Bit Depth Extraction

**Challenge**: Bit depth is not directly available from `PHAsset` without reading the actual image data, which is expensive.

**Solution**: We infer bit depth from the file format:
- RAW formats are assumed to be 14-bit (most common for digital cameras)
- Other formats default to 8-bit
- The `bitDepth` field in `QualityScoringInput` allows explicit specification when available

```swift
// Infer bit depth from format
if isRAWFormat(uniformTypeIdentifier) {
    bitDepth = 14  // Most RAW formats use 12-14 bit
}
```

**Future Enhancement**: Could read EXIF/TIFF tags for accurate bit depth if performance allows.

### RAW Format Detection

**Challenge**: There are many RAW format UTIs across different camera manufacturers.

**Solution**: Multi-layered detection approach:

1. **Explicit UTI Set**: Maintain a comprehensive set of known RAW UTIs
2. **Substring Match**: Check if UTI contains "raw" (catches variations)
3. **Extension Match**: Check for known RAW extensions in dynamic UTIs

```swift
private static let rawFormatUTIs: Set<String> = [
    "public.camera-raw-image",
    "com.adobe.raw-image",
    "com.adobe.dng-raw-image",
    "com.canon.cr2-raw-image",
    "com.canon.cr3-raw-image",
    "com.nikon.nef-raw-image",
    "com.sony.arw-raw-image",
    // ... and many more
]
```

**Supported Manufacturers**:
- Adobe (DNG)
- Canon (CR2, CR3, CRW)
- Nikon (NEF, NRW)
- Sony (ARW, SR2, SRF)
- Olympus (ORF)
- Panasonic (RW2)
- Fujifilm (RAF)
- Pentax (PEF)
- Leica (RWL)
- Samsung (SRW)
- Hasselblad (3FR, FFF)
- Phase One (IIQ)
- Sigma (X3F)
- And others

### Tie-Breaker Strategy

When two photos have identical quality scores, the **oldest photo wins**. This preserves the "original" photo and helps maintain the chronological history of the library.

```swift
if score1 == score2 {
    let date1 = photo1.createdAt ?? Date.distantFuture
    let date2 = photo2.createdAt ?? Date.distantFuture
    return date1 > date2 // Earlier date wins
}
```

### Overloaded Method Ambiguity

**Issue**: Two `selectKeeper(from:)` overloads (one for `[Photo]`, one for `[(id:input:)]`) caused Swift compiler ambiguity with empty arrays.

**Solution**: Tests use explicit type annotations:
```swift
let emptyPhotos: [Photo] = []
let keeper = scorer.selectKeeper(from: emptyPhotos)
```

## Test Coverage

43 unit tests covering:

- Score normalization (always 0-1)
- Resolution impact on scoring
- RAW format detection for various UTIs
- File size contribution
- Bit depth contribution
- Keeper selection logic
- Tie-breaker behavior
- Edge cases (nil values, extreme inputs)

## Performance Considerations

- UTI extraction from `PHAssetResource` is fast (metadata only)
- Batch scoring avoids redundant PHAsset fetches
- Thread-safe design with `@unchecked Sendable` conformance
- No image data reading required for scoring

## Integration Points

The `QualityScorer` integrates with:

1. **Photo Model**: Extension method `toScoringInput()` for convenient conversion
2. **PhotoLibraryManager**: Uses `fetchAssets()` and `fetchMetadata()` for batch scoring
3. **DuplicateGroup**: The `selectKeeper()` result populates `keeperId` field

## Future Enhancements

1. **Accurate bit depth extraction**: Read EXIF tags when image data is already loaded
2. **Additional quality factors**:
   - Sharpness analysis via Vision framework
   - Exposure quality (histogram analysis)
   - Metadata completeness (GPS, camera info)
3. **User-configurable weights**: Allow users to prioritize different quality factors
4. **Machine learning scoring**: Train a model on user keeper selections
