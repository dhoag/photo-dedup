# Photo Strip Navigation for Large Duplicate Groups - Implementation Plan

## Overview

Add a photo strip widget to the Duplicate Browser that allows users to navigate through groups with 5+ photos. The strip displays thumbnails with a draggable selection box indicating which photos are currently visible in the main canvas. Both the strip and main canvas are synchronized for intuitive navigation.

## Current State Analysis

### Key Files
- `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:861-869` - `displayPhotos` limits to 2 photos for groups ≥5
- `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift:1288-1333` - `browserGroupHeader` with left title, Spacer, right progress
- `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift:66-308` - Current 2-photo side-by-side layout

### Current Behavior
- Groups with ≥5 photos only show first 2 photos
- Users cannot see or compare the remaining photos
- No visual indicator of total photos in the group

## Desired End State

1. **Photo Strip Widget**: Horizontal thumbnail strip in the group header showing all photos
2. **Draggable Selection Box**: Blue outline (transparent fill, solid border) around 2 thumbnails
3. **Scrollable Main Canvas**: All photos laid out horizontally, with 2 visible at a time
4. **Full Synchronization**: Dragging either the selection box or main canvas updates both

### Verification
- Groups with 5+ photos show the photo strip widget
- Dragging the selection box scrolls the main canvas
- Dragging the main canvas moves the selection box
- All photos in the group are accessible for comparison

## What We're NOT Doing

- Changing the 2x2 grid layout for groups with 3-4 photos
- Modifying keyboard shortcuts (these still work on visible photos)
- Changing the decision/keeper logic
- Adding multi-select capabilities
- Modifying the inspector panel

## Implementation Approach

Create a new `PhotoStripWidget` component that displays thumbnails with a draggable selector. Modify `DuplicateBrowserView` to track scroll position state, pass all photos to the canvas, and synchronize both components.

---

## Phase 1: Create PhotoStripWidget Component

### Overview
Create a new SwiftUI component that displays a horizontal strip of photo thumbnails with a draggable selection box.

### Changes Required:

#### 1. Create PhotoStripWidget.swift
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/PhotoStripWidget.swift`
**Changes**: New file

```swift
import SwiftUI
import AppKit

/// A horizontal strip of photo thumbnails with a draggable selection window.
///
/// Used in the duplicate browser header to show all photos in a group
/// and allow users to navigate by dragging a selection box.
struct PhotoStripWidget: View {

    // MARK: - Properties

    /// All photo thumbnails to display
    let thumbnails: [(id: String, image: NSImage?)]

    /// Current scroll position (0.0 to max offset)
    @Binding var scrollOffset: CGFloat

    /// Number of photos visible at once (default: 2)
    let visibleCount: Int

    /// Size of each thumbnail
    let thumbnailSize: CGFloat

    /// Spacing between thumbnails
    let spacing: CGFloat

    // MARK: - State

    @State private var isDragging = false
    @State private var dragStartOffset: CGFloat = 0

    // MARK: - Computed Properties

    /// Total width of all thumbnails plus spacing
    private var totalContentWidth: CGFloat {
        CGFloat(thumbnails.count) * thumbnailSize + CGFloat(thumbnails.count - 1) * spacing
    }

    /// Width of the selection box
    private var selectionBoxWidth: CGFloat {
        CGFloat(visibleCount) * thumbnailSize + CGFloat(visibleCount - 1) * spacing
    }

    /// Maximum scroll offset
    private var maxOffset: CGFloat {
        max(0, totalContentWidth - selectionBoxWidth)
    }

    /// Selection box X position based on scroll offset
    private var selectionBoxX: CGFloat {
        guard maxOffset > 0 else { return 0 }
        return scrollOffset / maxOffset * (totalContentWidth - selectionBoxWidth)
    }

    // MARK: - Initialization

    init(
        thumbnails: [(id: String, image: NSImage?)],
        scrollOffset: Binding<CGFloat>,
        visibleCount: Int = 2,
        thumbnailSize: CGFloat = 36,
        spacing: CGFloat = 4
    ) {
        self.thumbnails = thumbnails
        self._scrollOffset = scrollOffset
        self.visibleCount = visibleCount
        self.thumbnailSize = thumbnailSize
        self.spacing = spacing
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .leading) {
            // Thumbnail strip
            HStack(spacing: spacing) {
                ForEach(Array(thumbnails.enumerated()), id: \.element.id) { index, item in
                    thumbnailView(image: item.image, index: index)
                }
            }

            // Selection box overlay
            selectionBox
                .offset(x: selectionBoxX)
                .gesture(dragGesture)
        }
        .frame(height: thumbnailSize)
    }

    // MARK: - Thumbnail View

    @ViewBuilder
    private func thumbnailView(image: NSImage?, index: Int) -> some View {
        Group {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(PDTokens.Colors.surfaceAlt)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 12))
                            .foregroundColor(PDTokens.Colors.textTertiary)
                    )
            }
        }
        .frame(width: thumbnailSize, height: thumbnailSize)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - Selection Box

    @ViewBuilder
    private var selectionBox: some View {
        RoundedRectangle(cornerRadius: 6)
            .stroke(Color.blue, lineWidth: 2)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.clear)
            )
            .frame(width: selectionBoxWidth + 4, height: thumbnailSize + 4)
            .offset(x: -2, y: 0) // Center the border around thumbnails
            .contentShape(Rectangle())
            .shadow(color: Color.blue.opacity(isDragging ? 0.3 : 0), radius: 4)
    }

    // MARK: - Drag Gesture

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = scrollOffset
                }

                // Calculate new offset based on drag
                let dragProgress = value.translation.width / (totalContentWidth - selectionBoxWidth)
                let newOffset = dragStartOffset + dragProgress * maxOffset
                scrollOffset = max(0, min(maxOffset, newOffset))
            }
            .onEnded { _ in
                isDragging = false
                // Snap to nearest photo boundary
                let photoWidth = thumbnailSize + spacing
                let snappedIndex = round(scrollOffset / (maxOffset / CGFloat(thumbnails.count - visibleCount)))
                scrollOffset = snappedIndex * (maxOffset / CGFloat(max(1, thumbnails.count - visibleCount)))
            }
    }
}

// MARK: - Preview

#Preview("Photo Strip Widget") {
    struct PreviewContainer: View {
        @State private var offset: CGFloat = 0

        var body: some View {
            VStack(spacing: 20) {
                PhotoStripWidget(
                    thumbnails: (0..<8).map { ("photo-\($0)", nil) },
                    scrollOffset: $offset
                )

                Text("Offset: \(offset, specifier: "%.1f")")
                    .font(.caption)
            }
            .padding()
            .background(PDTokens.Colors.surface)
        }
    }

    return PreviewContainer()
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project compiles without errors: `xcodebuild build -scheme PhotoDedupApp`
- [ ] SwiftUI preview renders without crashes

#### Manual Verification:
- [ ] Selection box appears with blue border and transparent fill
- [ ] Dragging the selection box moves it horizontally
- [ ] Selection box snaps to photo boundaries when released

---

## Phase 2: Add Scroll State to DuplicateBrowserView

### Overview
Add state management for tracking the photo scroll position and wire up synchronization between the strip and canvas.

### Changes Required:

#### 1. Add State Variables
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: After line 811 (existing state variables section in DuplicateBrowserView)
**Changes**: Add new state for photo scroll position

```swift
/// Scroll offset for photo navigation in groups with 5+ photos (normalized 0.0 to 1.0)
@State private var photoScrollOffset: CGFloat = 0

/// Reset scroll offset when group changes
private func resetPhotoScroll() {
    photoScrollOffset = 0
    accumulatedOffset = .zero
    dragOffset = .zero
    zoomLevel = 0
}
```

#### 2. Modify displayPhotos Computed Property
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: Lines 861-869
**Changes**: Use scroll offset to determine which photos to show

Replace:
```swift
private var displayPhotos: [PhotoInfo] {
    guard let photos = selectedGroup?.photos else { return [] }
    if photos.count < 5 {
        return Array(photos.prefix(4))
    } else {
        return Array(photos.prefix(2))
    }
}
```

With:
```swift
/// Photos to display in the compare canvas
private var displayPhotos: [PhotoInfo] {
    guard let photos = selectedGroup?.photos else { return [] }
    if photos.count < 5 {
        return Array(photos.prefix(4))
    } else {
        // For 5+ photos, use scroll offset to determine visible window
        let maxStartIndex = photos.count - 2
        let startIndex = Int(round(photoScrollOffset * CGFloat(maxStartIndex)))
        let clampedStart = max(0, min(maxStartIndex, startIndex))
        return Array(photos[clampedStart..<(clampedStart + 2)])
    }
}

/// Start index of currently visible photos (for 5+ photo groups)
private var visiblePhotoStartIndex: Int {
    guard let photos = selectedGroup?.photos, photos.count >= 5 else { return 0 }
    let maxStartIndex = photos.count - 2
    return Int(round(photoScrollOffset * CGFloat(maxStartIndex)))
}
```

#### 3. Add Thumbnail Array for Strip
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: After comparePhotoItems computed property (line 886)
**Changes**: Add computed property for strip thumbnails

```swift
/// All thumbnails for the photo strip (for groups with 5+ photos)
private var stripThumbnails: [(id: String, image: NSImage?)] {
    guard let photos = selectedGroup?.photos else { return [] }
    return photos.map { photo in
        (id: photo.id, image: viewModel.thumbnail(for: photo.id))
    }
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project compiles without errors: `xcodebuild build -scheme PhotoDedupApp`

#### Manual Verification:
- [ ] When `photoScrollOffset` is 0, first 2 photos are shown
- [ ] Changing `photoScrollOffset` to 1.0 shows the last 2 photos

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation that the state management is working correctly before proceeding.

---

## Phase 3: Integrate Photo Strip into Header

### Overview
Add the PhotoStripWidget to the browserGroupHeader for groups with 5+ photos.

### Changes Required:

#### 1. Modify browserGroupHeader
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: Lines 1288-1333
**Changes**: Add photo strip between title and progress indicator

Replace the entire `browserGroupHeader` function:
```swift
@ViewBuilder
private func browserGroupHeader(_ group: GroupInfo) -> some View {
    HStack(spacing: PDTokens.Spacing.md) {
        // Left: Group info
        VStack(alignment: .leading, spacing: PDTokens.Spacing.xs / 2) {
            Text("Group \(group.id)")
                .font(PDTokens.Typography.section)
                .foregroundColor(PDTokens.Colors.textPrimary)

            HStack(spacing: PDTokens.Spacing.sm) {
                // Mode badge
                Text(group.group.mode == .exact ? "Easy" : "Similar")
                    .font(PDTokens.Typography.meta)
                    .padding(.horizontal, PDTokens.Spacing.xs)
                    .padding(.vertical, 2)
                    .background(
                        group.group.mode == .exact
                            ? PDTokens.Colors.accent.opacity(0.2)
                            : PDTokens.Colors.warningMuted.opacity(0.2)
                    )
                    .clipShape(Capsule())

                Text("\(group.photos.count) items")
                    .font(PDTokens.Typography.meta)
                    .foregroundColor(PDTokens.Colors.textSecondary)

                if group.isReviewed {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(PDTokens.Colors.successMuted)
                        Text("Reviewed")
                    }
                    .font(PDTokens.Typography.meta)
                    .foregroundColor(PDTokens.Colors.successMuted)
                }
            }
        }

        // Center: Photo strip (only for groups with 5+ photos)
        if group.photos.count >= 5 {
            Spacer()

            PhotoStripWidget(
                thumbnails: stripThumbnails,
                scrollOffset: $photoScrollOffset,
                visibleCount: 2,
                thumbnailSize: 36,
                spacing: 4
            )
            .frame(maxWidth: 300) // Constrain max width

            Spacer()
        } else {
            Spacer()
        }

        // Right: Progress indicator
        Text("\(viewModel.reviewedCount)/\(viewModel.totalGroups) reviewed")
            .font(PDTokens.Typography.meta)
            .foregroundColor(PDTokens.Colors.textTertiary)
    }
    .padding(PDTokens.Spacing.md)
    .background(PDTokens.Colors.surface)
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project compiles without errors: `xcodebuild build -scheme PhotoDedupApp`

#### Manual Verification:
- [ ] Photo strip appears in header for groups with 5+ photos
- [ ] Photo strip does NOT appear for groups with <5 photos
- [ ] Dragging the selection box updates the photos in the main canvas
- [ ] Thumbnails in the strip match the photos in the group

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation that the photo strip integration is working correctly before proceeding.

---

## Phase 4: Add Canvas Drag Synchronization

### Overview
Make the main canvas horizontally draggable for groups with 5+ photos, synchronized with the photo strip.

### Changes Required:

#### 1. Create ScrollableCompareCanvas Component
**File**: `Sources/PhotoDedupApp/DesignSystem/Components/ScrollableCompareCanvas.swift`
**Changes**: New file - A horizontally scrollable version of CompareCanvas

```swift
import SwiftUI
import AppKit

/// A horizontally scrollable photo comparison canvas.
///
/// For groups with 5+ photos, displays all photos in a horizontal row
/// where 2 photos are visible at a time. Supports drag-to-scroll and
/// synchronizes with external scroll offset binding.
struct ScrollableCompareCanvas: View {

    // MARK: - Properties

    /// All photos in the group
    let photos: [ComparePhotoItem]

    /// Scroll offset binding (normalized 0.0 to 1.0)
    @Binding var scrollOffset: CGFloat

    /// Called when a photo is double-tapped
    var onDoubleTap: ((String) -> Void)?

    // MARK: - State

    @State private var containerWidth: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartOffset: CGFloat = 0
    @State private var hoveredPhotoId: String?

    // MARK: - Computed Properties

    /// Width of a single photo panel (including spacing)
    private var photoPanelWidth: CGFloat {
        // Each visible photo takes half the container width
        (containerWidth - DesignTokens.Spacing.md) / 2
    }

    /// Total scrollable width
    private var totalContentWidth: CGFloat {
        CGFloat(photos.count) * photoPanelWidth + CGFloat(photos.count - 1) * DesignTokens.Spacing.md
    }

    /// Maximum scroll offset in points
    private var maxScrollPoints: CGFloat {
        max(0, totalContentWidth - containerWidth)
    }

    /// Current scroll position in points
    private var scrollPositionPoints: CGFloat {
        scrollOffset * maxScrollPoints
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { geometry in
            let _ = updateContainerWidth(geometry.size.width)

            HStack(spacing: DesignTokens.Spacing.md) {
                ForEach(photos) { photo in
                    photoPanel(photo: photo)
                        .frame(width: photoPanelWidth)
                }
            }
            .padding(DesignTokens.Spacing.md)
            .offset(x: -scrollPositionPoints)
            .gesture(canvasDragGesture)
            .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.8), value: scrollOffset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.lg))
        .clipped()
    }

    // MARK: - Update Container Width

    private func updateContainerWidth(_ width: CGFloat) {
        DispatchQueue.main.async {
            if containerWidth != width {
                containerWidth = width
            }
        }
    }

    // MARK: - Canvas Drag Gesture

    private var canvasDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = scrollOffset
                }

                guard maxScrollPoints > 0 else { return }

                // Convert drag translation to scroll offset change
                let dragDelta = -value.translation.width / maxScrollPoints
                let newOffset = dragStartOffset + dragDelta
                scrollOffset = max(0, min(1, newOffset))
            }
            .onEnded { _ in
                isDragging = false

                // Snap to nearest photo boundary
                guard photos.count > 2 else { return }
                let maxIndex = photos.count - 2
                let currentIndex = scrollOffset * CGFloat(maxIndex)
                let snappedIndex = round(currentIndex)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    scrollOffset = snappedIndex / CGFloat(maxIndex)
                }
            }
    }

    // MARK: - Photo Panel

    @ViewBuilder
    private func photoPanel(photo: ComparePhotoItem) -> some View {
        let isHovered = hoveredPhotoId == photo.id

        VStack(spacing: DesignTokens.Spacing.sm) {
            // Image container
            ZStack {
                imageView(image: photo.image)

                // Overlays
                VStack {
                    HStack {
                        shortcutBadge(number: photo.shortcutNumber)
                        Spacer()
                        if photo.isKeeper {
                            recommendationBadge
                        }
                    }
                    Spacer()
                }
                .padding(DesignTokens.Spacing.sm)
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                    .stroke(
                        photo.isKeeper
                            ? DesignTokens.Colors.successMuted
                            : (isHovered ? DesignTokens.Colors.accent : Color.clear),
                        lineWidth: 2
                    )
            )

            // Metadata
            if let metadata = photo.metadata {
                metadataView(metadata: metadata)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredPhotoId = hovering ? photo.id : nil
            }
        }
        .onTapGesture(count: 2) {
            onDoubleTap?(photo.id)
        }
    }

    // MARK: - Image View

    @ViewBuilder
    private func imageView(image: NSImage?) -> some View {
        if let image = image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Rectangle()
                .fill(DesignTokens.Colors.surfaceAlt)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    VStack(spacing: DesignTokens.Spacing.sm) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .progressViewStyle(.circular)
                        Text("Loading...")
                            .font(DesignTokens.Typography.meta)
                            .foregroundStyle(DesignTokens.Colors.textTertiary)
                    }
                )
        }
    }

    // MARK: - Badges

    @ViewBuilder
    private func shortcutBadge(number: Int) -> some View {
        Text("\(number)")
            .font(DesignTokens.Typography.metaMedium)
            .frame(width: 24, height: 24)
            .background(Color.black.opacity(0.6))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var recommendationBadge: some View {
        HStack(spacing: DesignTokens.Spacing.xs / 2) {
            Image(systemName: "star.fill")
                .font(.system(size: 10))
            Text("Recommended")
                .font(DesignTokens.Typography.metaMedium)
        }
        .padding(.horizontal, DesignTokens.Spacing.sm)
        .padding(.vertical, DesignTokens.Spacing.xs / 2)
        .background(DesignTokens.Colors.successMuted)
        .foregroundStyle(.white)
        .clipShape(Capsule())
    }

    // MARK: - Metadata View

    @ViewBuilder
    private func metadataView(metadata: PhotoMetadata) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs / 2) {
            metadataRow(icon: "aspectratio", value: metadata.resolution)
            metadataRow(icon: "doc", value: metadata.formattedFileSize)
            metadataRow(icon: "calendar", value: metadata.formattedDate)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Spacing.sm)
        .background(DesignTokens.Colors.surfaceAlt)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
    }

    @ViewBuilder
    private func metadataRow(icon: String, value: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(DesignTokens.Colors.textTertiary)
                .frame(width: 14)
            Text(value)
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }
    }
}

// MARK: - Preview

#Preview("Scrollable Compare Canvas") {
    struct PreviewContainer: View {
        @State private var offset: CGFloat = 0

        var body: some View {
            VStack {
                ScrollableCompareCanvas(
                    photos: (1...6).map { index in
                        ComparePhotoItem(
                            id: "photo-\(index)",
                            image: nil,
                            metadata: PhotoMetadata(
                                resolution: "4032 x 3024",
                                fileSize: Int64(index * 1_000_000),
                                date: Date()
                            ),
                            isKeeper: index == 1,
                            shortcutNumber: index
                        )
                    },
                    scrollOffset: $offset
                )
                .frame(height: 400)

                Slider(value: $offset, in: 0...1)
                    .padding()
            }
            .padding()
        }
    }

    return PreviewContainer()
}
```

#### 2. Modify browserCompareCanvasSection
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: Lines 1337-1345
**Changes**: Use ScrollableCompareCanvas for groups with 5+ photos

Replace:
```swift
@ViewBuilder
private var browserCompareCanvasSection: some View {
    CompareCanvas(
        photos: comparePhotoItems,
        onDoubleTap: { photoId in
            overlayPhotoId = photoId
        }
    )
}
```

With:
```swift
@ViewBuilder
private var browserCompareCanvasSection: some View {
    if let group = selectedGroup, group.photos.count >= 5 {
        // Scrollable canvas for large groups
        ScrollableCompareCanvas(
            photos: allComparePhotoItems,
            scrollOffset: $photoScrollOffset,
            onDoubleTap: { photoId in
                overlayPhotoId = photoId
            }
        )
    } else {
        // Standard canvas for small groups
        CompareCanvas(
            photos: comparePhotoItems,
            onDoubleTap: { photoId in
                overlayPhotoId = photoId
            }
        )
    }
}
```

#### 3. Add allComparePhotoItems Computed Property
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: After comparePhotoItems (line 886)
**Changes**: Add property for all photos in the group

```swift
/// All photo items for scrollable canvas (used for groups with 5+ photos)
private var allComparePhotoItems: [ComparePhotoItem] {
    guard let photos = selectedGroup?.photos else { return [] }
    return photos.enumerated().map { index, photo in
        ComparePhotoItem(
            id: photo.id,
            image: viewModel.thumbnail(for: photo.id),
            metadata: PhotoMetadata(
                resolution: photo.resolution,
                fileSize: photo.photo.fileSize ?? 0,
                date: photo.photo.createdAt ?? Date()
            ),
            isKeeper: photo.isKeeper,
            shortcutNumber: index + 1
        )
    }
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project compiles without errors: `xcodebuild build -scheme PhotoDedupApp`
- [ ] ScrollableCompareCanvas preview renders without crashes

#### Manual Verification:
- [ ] Dragging the main canvas scrolls through photos horizontally
- [ ] Canvas drag and photo strip are synchronized
- [ ] Photos snap to boundaries when drag ends
- [ ] Double-tap on photos still opens overlay view

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation that full synchronization is working before proceeding.

---

## Phase 5: Reset State on Group Change

### Overview
Ensure scroll state resets when the user selects a different group.

### Changes Required:

#### 1. Add onChange Handler
**File**: `Sources/PhotoDedupApp/Views/Screens/PlaceholderViews.swift`
**Location**: In body (after line 1000)
**Changes**: Reset scroll when selected group changes

Add to the NavigationSplitView body:
```swift
.onChange(of: viewModel.selectedGroupId) { _, _ in
    resetPhotoScroll()
}
```

### Success Criteria:

#### Automated Verification:
- [x] Project compiles without errors: `xcodebuild build -scheme PhotoDedupApp`

#### Manual Verification:
- [ ] Switching groups resets photo strip to first position
- [ ] Scroll offset resets to 0 when changing groups

---

## Testing Strategy

### Unit Tests:
- PhotoStripWidget calculates correct selection box position
- ScrollableCompareCanvas computes correct scroll points
- Scroll offset normalization (0.0 to 1.0) works correctly

### Integration Tests:
- Photo strip and canvas stay synchronized during drag operations
- State resets correctly when switching groups

### Manual Testing Steps:
1. Open a duplicate group with 5+ photos
2. Verify photo strip appears in header with blue selection box
3. Drag the selection box and verify canvas updates
4. Drag the canvas and verify selection box moves
5. Release drag and verify photos snap to boundaries
6. Switch to a different group and verify state resets
7. Verify groups with <5 photos still use original layout

## Performance Considerations

- Thumbnail loading is already handled by existing `viewModel.thumbnail(for:)` which has caching
- Photo strip only renders visible thumbnails (typically 8-12 max)
- ScrollableCompareCanvas uses lazy rendering and clipping

## References

- Original UI design: `ui-design.md` (lines 130-183 for Duplicate Browser)
- Existing patterns: `Sources/PhotoDedupApp/DesignSystem/Components/CompareCanvas.swift`
- Design tokens: `Sources/PhotoDedupApp/DesignSystem/Tokens.swift`
