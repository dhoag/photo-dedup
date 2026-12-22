# Plan: Trackpad Swipe Gestures for ScrollableCompareCanvas

## Summary

Add two-finger trackpad swipe gesture support to ScrollableCompareCanvas for navigating between photos. Includes wrap-around navigation (swipe right at start goes to last photo, swipe left at end goes to first photo). macOS only.

## Current State

- `ScrollableCompareCanvas.swift` uses DragGesture for scrolling (requires press+drag)
- `scrollOffset` is a binding normalized 0.0 to 1.0
- Shows 2 photos at a time with snap-to-boundary behavior
- No existing scroll wheel/trackpad swipe handling in codebase

## Design Decisions

1. **Where**: Add scroll wheel handling in ScrollableCompareCanvas via a reusable view modifier
2. **Scroll detection**: Use NSViewRepresentable to capture scroll wheel events (macOS delivers trackpad swipes as scroll wheel events)
3. **Wrap-around**: Smooth 0.3s spring animation when wrapping (respects reduced motion preference)
4. **Gesture distinction**: Trackpad two-finger swipe (scroll wheel events) navigates photos. Press+drag gesture (DragGesture) pans when zoomed. These are distinct input types in AppKit.
5. **Event passthrough**: ScrollWheelView uses `hitTest → nil` so clicks/drags pass through to underlying views. Scroll wheel events are still received because AppKit routes them via the responder chain to views under the cursor, independent of hit testing.
6. **Platform**: macOS only (uses NSViewRepresentable, NSEvent, AppKit)

## Configuration Constants

| Constant | Value | Meaning |
|----------|-------|---------|
| `sensitivity` | 0.003 | Multiplier converting scroll delta points to offset change. 0.003 means ~333 points of scroll to traverse full range. |
| `wrapAroundVelocityThreshold` | 100 | Minimum velocity (points/second) required to trigger wrap-around. Prevents accidental wraps from slow drags. |
| `scrollEndDebounce` | 0.15s | Time after last scroll event before considering gesture ended. Handles gaps in event stream. |
| `wrapOvershootLimit` | 0.1 | How far past 0.0 or 1.0 the offset can go before snapping. Provides visual feedback of boundary. |

## Edge Cases

| Condition | Behavior |
|-----------|----------|
| `photoCount < 3` | Disable wrap-around (no meaningful navigation) |
| `photoCount == 0` | Modifier does nothing |
| Rapid successive swipes | Cancel pending snap animation, start fresh gesture tracking |
| Reduced motion enabled | Use linear 0.2s animation instead of spring |

## Changes Required

### New File 1: ScrollWheelHandler.swift - [x] DONE

**Path**: `Sources/PhotoDedupApp/DesignSystem/Components/ScrollWheelHandler.swift`

Creates an NSViewRepresentable to capture scroll wheel events:

```swift
#if os(macOS)
import SwiftUI
import AppKit

/// Data from a scroll wheel event
struct ScrollWheelEventData {
    let deltaX: CGFloat
    let deltaY: CGFloat
    let phase: NSEvent.Phase
    let momentumPhase: NSEvent.Phase

    var isStart: Bool { phase == .began }
    var isEnd: Bool { phase == .ended || momentumPhase == .ended }
    var isMomentum: Bool { momentumPhase != [] && momentumPhase != .ended }
}

/// NSView that captures scroll wheel events while allowing clicks/drags to pass through.
///
/// Hit testing returns nil so mouse clicks and drag gestures pass to underlying views.
/// Scroll wheel events are still received because AppKit routes them via the responder
/// chain to views under the cursor, independent of hit testing.
final class ScrollWheelNSView: NSView {
    var onScrollWheel: ((ScrollWheelEventData) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        let data = ScrollWheelEventData(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            phase: event.phase,
            momentumPhase: event.momentumPhase
        )
        onScrollWheel?(data)
    }

    // Allow scroll events to be received
    override var acceptsFirstResponder: Bool { true }

    // Return nil so clicks and drags pass through to underlying views
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// SwiftUI wrapper for scroll wheel capture
struct ScrollWheelView: NSViewRepresentable {
    let onScrollWheel: (ScrollWheelEventData) -> Void

    func makeNSView(context: Context) -> ScrollWheelNSView {
        let view = ScrollWheelNSView()
        view.onScrollWheel = onScrollWheel
        return view
    }

    func updateNSView(_ nsView: ScrollWheelNSView, context: Context) {
        nsView.onScrollWheel = onScrollWheel
    }
}
#endif
```

### New File 2: PhotoScrollWheelModifier.swift - [x] DONE

**Path**: `Sources/PhotoDedupApp/DesignSystem/Components/PhotoScrollWheelModifier.swift`

View modifier that translates scroll events to photo navigation:

```swift
#if os(macOS)
import SwiftUI

/// View modifier for trackpad swipe photo navigation
struct PhotoScrollWheelModifier: ViewModifier {
    @Binding var scrollOffset: CGFloat
    let photoCount: Int
    let enableWrapAround: Bool

    // Configuration
    private let sensitivity: CGFloat = 0.003  // ~333 points to traverse full range
    private let wrapAroundVelocityThreshold: CGFloat = 100  // points/second minimum for wrap
    private let scrollEndDebounce: TimeInterval = 0.15
    private let wrapOvershootLimit: CGFloat = 0.1

    @State private var scrollEndWorkItem: DispatchWorkItem?
    @State private var isScrolling = false
    @State private var accumulatedDelta: CGFloat = 0
    @State private var scrollStartTime: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Number of distinct scroll positions (photoCount - 1 since we show 2 at a time)
    private var maxIndex: Int { max(1, photoCount - 2) }

    /// Only enable wrap-around if there are enough photos to make it meaningful
    private var wrapAroundEnabled: Bool { enableWrapAround && photoCount >= 3 }

    func body(content: Content) -> some View {
        content.overlay {
            ScrollWheelView { event in handleScrollEvent(event) }
        }
    }

    private func handleScrollEvent(_ event: ScrollWheelEventData) {
        guard photoCount > 0 else { return }

        // Use horizontal delta for left/right swipes
        let delta = event.deltaX

        if event.isStart {
            // Cancel any pending snap from previous gesture
            scrollEndWorkItem?.cancel()
            isScrolling = true
            accumulatedDelta = 0
            scrollStartTime = Date()
        }

        accumulatedDelta += delta

        // Cancel previous debounce timer
        scrollEndWorkItem?.cancel()

        // Apply scroll delta (ignore momentum phase to prevent drift)
        if !event.isMomentum {
            applyScrollDelta(delta)
        }

        if event.isEnd {
            handleScrollEnd()
        } else {
            // Debounce: handle scroll end if no events received
            let workItem = DispatchWorkItem { [self] in
                self.handleScrollEnd()
            }
            scrollEndWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + scrollEndDebounce, execute: workItem)
        }
    }

    private func applyScrollDelta(_ delta: CGFloat) {
        // Negative delta = swipe left = move forward (increase offset)
        // Positive delta = swipe right = move backward (decrease offset)
        let offsetDelta = -delta * sensitivity
        let newOffset = scrollOffset + offsetDelta

        // Allow slight overshoot for wrap-around visual feedback
        scrollOffset = wrapAroundEnabled
            ? max(-wrapOvershootLimit, min(1 + wrapOvershootLimit, newOffset))
            : max(0, min(1, newOffset))
    }

    private func handleScrollEnd() {
        guard isScrolling else { return }
        isScrolling = false

        // Calculate velocity: positive = swiping right (decreasing offset)
        // negative = swiping left (increasing offset)
        let velocity = calculateVelocity()

        if wrapAroundEnabled {
            // Swiping right at start (offset < 0, velocity positive) → wrap to end
            if scrollOffset < 0 && velocity > wrapAroundVelocityThreshold {
                performWrapAround(toOffset: 1.0)
                return
            }
            // Swiping left at end (offset > 1, velocity negative) → wrap to start
            if scrollOffset > 1 && velocity < -wrapAroundVelocityThreshold {
                performWrapAround(toOffset: 0.0)
                return
            }
        }

        snapToNearestPhoto()
    }

    private func calculateVelocity() -> CGFloat {
        guard let startTime = scrollStartTime else { return 0 }
        let duration = Date().timeIntervalSince(startTime)
        return duration > 0 ? accumulatedDelta / CGFloat(duration) : 0
    }

    private func performWrapAround(toOffset: CGFloat) {
        withAnimation(snapAnimation) {
            scrollOffset = toOffset
        }
    }

    private func snapToNearestPhoto() {
        let clampedOffset = max(0, min(1, scrollOffset))
        let snappedIndex = round(clampedOffset * CGFloat(maxIndex))
        let snappedOffset = maxIndex > 0 ? snappedIndex / CGFloat(maxIndex) : 0
        withAnimation(snapAnimation) {
            scrollOffset = snappedOffset
        }
    }

    private var snapAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.2)
            : .spring(response: 0.3, dampingFraction: 0.8)
    }
}

extension View {
    /// Adds trackpad swipe gesture support for photo navigation.
    /// - Parameters:
    ///   - scrollOffset: Binding to normalized scroll position (0.0 to 1.0)
    ///   - photoCount: Total number of photos in the scrollable view
    ///   - enableWrapAround: Whether to wrap from end to start and vice versa
    func photoScrollWheel(
        scrollOffset: Binding<CGFloat>,
        photoCount: Int,
        enableWrapAround: Bool = true
    ) -> some View {
        modifier(PhotoScrollWheelModifier(
            scrollOffset: scrollOffset,
            photoCount: photoCount,
            enableWrapAround: enableWrapAround
        ))
    }
}
#endif
```

### Modify: ScrollableCompareCanvas.swift - [x] DONE

**Path**: `Sources/PhotoDedupApp/DesignSystem/Components/ScrollableCompareCanvas.swift`

Add the scroll wheel modifier to the canvas body (line ~88):

```swift
// BEFORE (line 88):
    .clipped()

// AFTER:
    .clipped()
    #if os(macOS)
    .photoScrollWheel(scrollOffset: $scrollOffset, photoCount: photos.count, enableWrapAround: true)
    #endif
```

## Behavior After Changes

| Gesture | Action |
|---------|--------|
| Two-finger swipe left | Navigate to next photos |
| Two-finger swipe right | Navigate to previous photos |
| Swipe right at first photos | Wrap to last photos (if 3+ photos) |
| Swipe left at last photos | Wrap to first photos (if 3+ photos) |
| Click/tap on photo | Toggle selection (existing, passes through) |
| Double-click on photo | Open overlay (existing, passes through) |
| Press+drag gesture | Pan when zoomed (existing, passes through) |

## Accessibility

- **Reduced Motion**: When `accessibilityReduceMotion` is enabled, animations use linear 0.2s instead of spring
- **VoiceOver**: No additional work needed; photo selection already announces via existing accessibility labels
- **Keyboard**: Consider future enhancement for arrow key navigation (out of scope for this plan)

## Files Summary

| File | Action |
|------|--------|
| `Sources/PhotoDedupApp/DesignSystem/Components/ScrollWheelHandler.swift` | CREATE |
| `Sources/PhotoDedupApp/DesignSystem/Components/PhotoScrollWheelModifier.swift` | CREATE |
| `Sources/PhotoDedupApp/DesignSystem/Components/ScrollableCompareCanvas.swift` | MODIFY (add modifier) |

## Verification

1. [x] Build: `swift build`
2. [x] Run tests: `swift test` - 252 tests passed
3. Manual testing:
   - Open app with a duplicate group of 3+ photos
   - Two-finger swipe left → photos advance
   - Two-finger swipe right → photos go back
   - At first photos, swipe right → wraps to last photos
   - At last photos, swipe left → wraps to first photos
   - Photos snap to boundaries after swipe ends
   - Existing click, double-click, and drag gestures still work
   - With 2 photos: wrap-around is disabled, swipes still navigate
   - Enable reduced motion in System Settings → verify animations are shorter/linear

## Future Considerations (Out of Scope)

- Arrow key navigation for keyboard users
- Extracting `ScrollNavigationController` for unit testing scroll logic independent of views
- iOS support via UIScrollView or custom gesture recognizers
