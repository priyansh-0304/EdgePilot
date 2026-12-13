import AppKit
import ApplicationServices

/// Snaps the frontmost window to a screen region (halves, full visible
/// area, or back to where it was) through Accessibility. Tiling is not
/// full screen: the menu bar and Dock stay visible.
@MainActor
enum WindowTiler {
    enum Target {
        case leftHalf, rightHalf, maximize, restore
    }

    private struct Frame {
        var pid: pid_t
        var origin: CGPoint
        var size: CGSize
    }

    // The frame a tiled window had before we first moved it, and the frame
    // we last applied, so re-tiling (left then right) does not overwrite
    // the restore point with an intermediate tiled frame.
    private static var savedFrame: Frame?
    private static var lastApplied: Frame?

    @discardableResult
    static func apply(_ target: Target) -> Bool {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              let window = focusedWindow(of: front.processIdentifier),
              !isFullScreen(window) else { return false }

        let currentOrigin = point(of: window)
        let currentSize = size(of: window)
        let pid = front.processIdentifier

        let destination: (origin: CGPoint, size: CGSize)
        if target == .restore {
            guard let saved = savedFrame, saved.pid == pid else { return false }
            destination = (saved.origin, saved.size)
        } else {
            guard let rect = targetRect(target, for: window, currentOrigin: currentOrigin, currentSize: currentSize) else { return false }
            destination = rect
        }

        let isOurTile = lastApplied.map {
            $0.pid == pid && framesEqual($0.origin, $0.size, currentOrigin, currentSize)
        } ?? false
        if target != .restore && !isOurTile {
            savedFrame = Frame(pid: pid, origin: currentOrigin, size: currentSize)
        }

        // Order matters visually: resizing first at the current origin makes
        // the window manager shove the window sideways before it lands.
        // Move first when the destination shares the screen's left edge,
        // resize first when it does not (right half).
        let positionFirst = target != .rightHalf
        let firstOK = positionFirst
            ? setPosition(destination.origin, on: window)
            : setSize(destination.size, on: window)
        let secondOK = positionFirst
            ? setSize(destination.size, on: window)
            : setPosition(destination.origin, on: window)
        guard firstOK || secondOK else { return false }

        // A window can refuse the requested size (minimum width, aspect
        // ratio). Right-half then leaves a wide window hanging off the right
        // edge: read back what actually landed and pull it back on-screen.
        let landedSize = size(of: window)
        let landedOrigin = point(of: window)
        let clampedOrigin = clampedOrigin(landedOrigin, size: landedSize)
        if abs(clampedOrigin.x - landedOrigin.x) > 0.5
            || abs(clampedOrigin.y - landedOrigin.y) > 0.5 {
            _ = setPosition(clampedOrigin, on: window)
        }

        if target == .restore {
            savedFrame = nil
            lastApplied = nil
        } else {
            lastApplied = Frame(pid: pid, origin: clampedOrigin, size: landedSize)
        }
        return true
    }

    private static func framesEqual(_ aOrigin: CGPoint, _ aSize: CGSize, _ bOrigin: CGPoint, _ bSize: CGSize) -> Bool {
        abs(aOrigin.x - bOrigin.x) < 2 && abs(aOrigin.y - bOrigin.y) < 2
            && abs(aSize.width - bSize.width) < 2 && abs(aSize.height - bSize.height) < 2
    }

    private static func targetRect(_ target: Target, for window: AXUIElement,
                                   currentOrigin: CGPoint, currentSize: CGSize) -> (origin: CGPoint, size: CGSize)? {
        guard let screen = screen(containing: currentOrigin, size: currentSize) else { return nil }
        // Accessibility coordinates are top-left origin on the primary
        // screen; AppKit visibleFrame is bottom-left. Convert.
        let axVisible = axVisibleFrame(for: screen)
        switch target {
        case .leftHalf:
            return (CGPoint(x: axVisible.minX, y: axVisible.minY),
                    CGSize(width: axVisible.width / 2, height: axVisible.height))
        case .rightHalf:
            return (CGPoint(x: axVisible.minX + axVisible.width / 2, y: axVisible.minY),
                    CGSize(width: axVisible.width / 2, height: axVisible.height))
        case .maximize:
            return (axVisible.origin, axVisible.size)
        case .restore:
            return nil
        }
    }

    private static func screen(containing origin: CGPoint, size: CGSize) -> NSScreen? {
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let center = CGPoint(x: origin.x + size.width / 2,
                             y: primaryHeight - (origin.y + size.height / 2))
        return NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Pull a landed frame back inside the visible area of its screen. The
    /// size is left alone: if the window is wider than the screen it sits at
    /// the left edge instead of disappearing off the right.
    private static func clampedOrigin(_ origin: CGPoint, size: CGSize) -> CGPoint {
        guard let screen = screen(containing: origin, size: size) else { return origin }
        let visible = axVisibleFrame(for: screen)
        let maxX = max(visible.minX, visible.maxX - size.width)
        let maxY = max(visible.minY, visible.maxY - size.height)
        return CGPoint(x: min(max(origin.x, visible.minX), maxX),
                       y: min(max(origin.y, visible.minY), maxY))
    }

    private static func axVisibleFrame(for screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? screen.frame.height
        let visible = screen.visibleFrame
        return CGRect(x: visible.minX, y: primaryHeight - visible.maxY,
                      width: visible.width, height: visible.height)
    }

    private static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        return window as! AXUIElement
    }

    private static func isFullScreen(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value) == .success,
              let flag = value as? Bool else { return false }
        return flag
    }

    private static func point(of window: AXUIElement) -> CGPoint {
        var point = CGPoint.zero
        if let value = copy(window, kAXPositionAttribute) {
            AXValueGetValue(value, .cgPoint, &point)
        }
        return point
    }

    private static func size(of window: AXUIElement) -> CGSize {
        var size = CGSize.zero
        if let value = copy(window, kAXSizeAttribute) {
            AXValueGetValue(value, .cgSize, &size)
        }
        return size
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        return (value as! AXValue)
    }

    private static func setSize(_ size: CGSize, on window: AXUIElement) -> Bool {
        var value = size
        guard let axValue = AXValueCreate(.cgSize, &value) else { return false }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, axValue) == .success
    }

    private static func setPosition(_ point: CGPoint, on window: AXUIElement) -> Bool {
        var value = point
        guard let axValue = AXValueCreate(.cgPoint, &value) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, axValue) == .success
    }
}
