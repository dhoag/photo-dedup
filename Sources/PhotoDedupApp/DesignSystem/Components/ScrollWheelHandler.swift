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

/// NSView that captures scroll wheel events using an event monitor.
///
/// Uses NSEvent.addLocalMonitorForEvents to intercept scroll wheel events
/// when the mouse is over this view. This approach allows clicks and drags
/// to pass through naturally without interfering with hit testing.
final class ScrollWheelNSView: NSView {
    var onScrollWheel: ((ScrollWheelEventData) -> Void)?
    private var eventMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            setupEventMonitor()
        } else {
            removeEventMonitor()
        }
    }

    private func setupEventMonitor() {
        guard eventMonitor == nil else { return }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self = self else { return event }

            // Check if mouse is over this view
            guard self.window != nil else {
                return event
            }

            // Convert event location to view coordinates
            let locationInWindow = event.locationInWindow
            let locationInView = self.convert(locationInWindow, from: nil)

            // Check if the event is within our bounds
            if self.bounds.contains(locationInView) {
                let data = ScrollWheelEventData(
                    deltaX: event.scrollingDeltaX,
                    deltaY: event.scrollingDeltaY,
                    phase: event.phase,
                    momentumPhase: event.momentumPhase
                )
                self.onScrollWheel?(data)
                // Return nil to consume the event (prevent it from reaching other views)
                return nil
            }

            return event
        }
    }

    private func removeEventMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    deinit {
        removeEventMonitor()
    }

    // Make view transparent to hit testing so clicks/drags pass through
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
