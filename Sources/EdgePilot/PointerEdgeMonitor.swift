import AppKit
import CoreGraphics
import QuartzCore

/// Public-API fallback: watches pointer motion near display edges. This does not
/// read raw trackpad contacts, so it is intentionally opt-in and labeled clearly.
final class PointerEdgeMonitor {
    var onDelta: ((Edge, Double) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var lastPoint: CGPoint?
    private var lastEdge: Edge?
    private var lastAlong: Double?

    static var hasListenEventAccess: Bool { CGPreflightListenEventAccess() }

    private static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<PointerEdgeMonitor>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = monitor.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged {
            monitor.handle(NSEvent.mouseLocation)
        }
        return Unmanaged.passUnretained(event)
    }

    func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
        guard let newTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                             options: .listenOnly, eventsOfInterest: CGEventMask(mask),
                                             callback: Self.callback,
                                             userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = newTap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: newTap, enable: true)
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil; source = nil; lastPoint = nil; lastEdge = nil; lastAlong = nil
    }

    private func handle(_ quartzPoint: CGPoint) {
        let point = quartzPoint
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -3, dy: -3).contains(point) }) else {
            lastPoint = nil; lastEdge = nil; return
        }
        let frame = screen.frame
        let distances: [(Edge, CGFloat)] = [(.left, point.x - frame.minX), (.right, frame.maxX - point.x),
                                            (.bottom, point.y - frame.minY), (.top, frame.maxY - point.y)]
        guard let nearest = distances.min(by: { $0.1 < $1.1 }), nearest.1 <= 24 else {
            lastPoint = nil; lastEdge = nil; return
        }
        let edge = nearest.0
        // Vertical edges are measured from the bottom so this matches the raw
        // touch path, which reports along = 1 - y. Without the inversion the
        // fallback adjusts volume and brightness the opposite way to a real swipe.
        let along = (edge == .left || edge == .right)
            ? 1 - (point.y - frame.minY) / max(frame.height, 1)
            : (point.x - frame.minX) / max(frame.width, 1)
        let value = min(1, max(0, Double(along)))
        lastPoint = point
        guard lastEdge == edge, let previousAlong = lastAlong else {
            lastEdge = edge
            lastAlong = value
            return
        }
        // Measure from the last applied point, not the last frame, so a very
        // slow drag adds up instead of being dropped below the step size.
        let delta = value - previousAlong
        guard abs(delta) >= 0.002 else { return }
        lastAlong = value
        onDelta?(edge, delta)
    }
}
