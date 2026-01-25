#if os(macOS)
import SwiftUI

// MARK: - Discrete Navigation Modifier (for ScrollableCompareCanvas)

/// View modifier for trackpad swipe photo navigation with discrete steps.
/// One swipe gesture = one photo navigation step.
struct PhotoScrollWheelModifier: ViewModifier {
    @Binding var scrollOffset: CGFloat
    let photoCount: Int
    let enableWrapAround: Bool
    let isEnabled: Bool

    // Configuration
    private let swipeThreshold: CGFloat = 30  // Points of delta to trigger navigation
    private let scrollEndDebounce: TimeInterval = 0.15

    @State private var scrollEndWorkItem: DispatchWorkItem?
    @State private var isScrolling = false
    @State private var accumulatedDelta: CGFloat = 0
    @State private var hasNavigatedThisGesture = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Number of distinct scroll positions (photoCount - 1 since we show 2 at a time)
    private var maxIndex: Int { max(1, photoCount - 2) }

    /// Only enable wrap-around if there are enough photos to make it meaningful
    private var wrapAroundEnabled: Bool { enableWrapAround && photoCount >= 3 }

    /// Current photo index based on scroll offset
    private var currentIndex: Int {
        Int(round(scrollOffset * CGFloat(maxIndex)))
    }

    func body(content: Content) -> some View {
        content.overlay {
            ScrollWheelView { event in handleScrollEvent(event) }
        }
    }

    private func handleScrollEvent(_ event: ScrollWheelEventData) {
        // Skip if disabled (e.g., overlay is showing)
        guard isEnabled else { return }
        // No scrolling needed when 2 or fewer photos (all visible at once)
        guard photoCount > 2 else { return }

        let delta = event.deltaX

        if event.isStart {
            scrollEndWorkItem?.cancel()
            isScrolling = true
            accumulatedDelta = 0
            hasNavigatedThisGesture = false
        }

        accumulatedDelta += delta
        scrollEndWorkItem?.cancel()

        // Check if we should navigate (discrete step)
        if !event.isMomentum && !hasNavigatedThisGesture {
            if accumulatedDelta > swipeThreshold {
                // Swipe right = go to previous
                navigateToPrevious()
                hasNavigatedThisGesture = true
            } else if accumulatedDelta < -swipeThreshold {
                // Swipe left = go to next
                navigateToNext()
                hasNavigatedThisGesture = true
            }
        }

        if event.isEnd {
            handleScrollEnd()
        } else {
            let workItem = DispatchWorkItem { [self] in
                self.handleScrollEnd()
            }
            scrollEndWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + scrollEndDebounce, execute: workItem)
        }
    }

    private func navigateToNext() {
        let newIndex = currentIndex + 1
        if newIndex > maxIndex {
            if wrapAroundEnabled {
                animateToIndex(0)
            }
            // else: already at end, do nothing
        } else {
            animateToIndex(newIndex)
        }
    }

    private func navigateToPrevious() {
        let newIndex = currentIndex - 1
        if newIndex < 0 {
            if wrapAroundEnabled {
                animateToIndex(maxIndex)
            }
            // else: already at start, do nothing
        } else {
            animateToIndex(newIndex)
        }
    }

    private func animateToIndex(_ index: Int) {
        let newOffset = CGFloat(index) / CGFloat(maxIndex)
        withAnimation(snapAnimation) {
            scrollOffset = newOffset
        }
    }

    private func handleScrollEnd() {
        guard isScrolling else { return }
        isScrolling = false
        // Ensure we're snapped to a valid position
        let snappedIndex = max(0, min(maxIndex, currentIndex))
        animateToIndex(snappedIndex)
    }

    private var snapAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.2)
            : .spring(response: 0.3, dampingFraction: 0.8)
    }
}

extension View {
    /// Adds trackpad swipe gesture support for photo navigation (discrete steps).
    /// - Parameters:
    ///   - scrollOffset: Binding to normalized scroll position (0.0 to 1.0)
    ///   - photoCount: Total number of photos
    ///   - enableWrapAround: Whether to wrap from end to start and vice versa
    ///   - isEnabled: Whether scroll handling is active (set to false when overlay is showing)
    func photoScrollWheel(
        scrollOffset: Binding<CGFloat>,
        photoCount: Int,
        enableWrapAround: Bool = true,
        isEnabled: Bool = true
    ) -> some View {
        modifier(PhotoScrollWheelModifier(
            scrollOffset: scrollOffset,
            photoCount: photoCount,
            enableWrapAround: enableWrapAround,
            isEnabled: isEnabled
        ))
    }
}

// MARK: - Discrete Navigation Modifier (for Overlay - callback based)

/// View modifier for discrete swipe navigation with callbacks.
/// One swipe gesture = one onNext or onPrevious call.
struct DiscreteSwipeModifier: ViewModifier {
    let onNext: () -> Void
    let onPrevious: () -> Void

    // Configuration
    private let swipeThreshold: CGFloat = 30
    private let scrollEndDebounce: TimeInterval = 0.15

    @State private var scrollEndWorkItem: DispatchWorkItem?
    @State private var isScrolling = false
    @State private var accumulatedDelta: CGFloat = 0
    @State private var hasNavigatedThisGesture = false

    func body(content: Content) -> some View {
        content.overlay {
            ScrollWheelView { event in handleScrollEvent(event) }
        }
    }

    private func handleScrollEvent(_ event: ScrollWheelEventData) {
        let delta = event.deltaX

        if event.isStart {
            scrollEndWorkItem?.cancel()
            isScrolling = true
            accumulatedDelta = 0
            hasNavigatedThisGesture = false
        }

        accumulatedDelta += delta
        scrollEndWorkItem?.cancel()

        // Check if we should navigate (discrete step)
        if !event.isMomentum && !hasNavigatedThisGesture {
            if accumulatedDelta > swipeThreshold {
                // Swipe right = go to previous
                onPrevious()
                hasNavigatedThisGesture = true
            } else if accumulatedDelta < -swipeThreshold {
                // Swipe left = go to next
                onNext()
                hasNavigatedThisGesture = true
            }
        }

        if event.isEnd {
            isScrolling = false
        } else {
            let workItem = DispatchWorkItem { [self] in
                self.isScrolling = false
            }
            scrollEndWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + scrollEndDebounce, execute: workItem)
        }
    }
}

extension View {
    /// Adds discrete trackpad swipe gesture support with callbacks.
    func discreteSwipe(onNext: @escaping () -> Void, onPrevious: @escaping () -> Void) -> some View {
        modifier(DiscreteSwipeModifier(onNext: onNext, onPrevious: onPrevious))
    }
}
#endif
