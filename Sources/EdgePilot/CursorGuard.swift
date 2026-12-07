import ApplicationServices
import CoreGraphics
import Foundation

/// Swallows pointer-motion events while a real trackpad edge contact is
/// active, so adjusting a level does not drag the cursor. Only used with raw
/// contacts; the pointer fallback must keep receiving motion events.
final class CursorGuard: @unchecked Sendable {
    nonisolated(unsafe) private static var active: CursorGuard?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let lock = NSLock()
    private var isFrozen = false
    private var frozenPoint: CGPoint?
    private var watchdog: DispatchSourceTimer?
    private var holdTimer: DispatchSourceTimer?
    private var pendingUnfreeze: DispatchWorkItem?
    private var generation = 0

    /// Modifying taps need Accessibility.
    static var available: Bool { AXIsProcessTrusted() }

    nonisolated(unsafe) var suppressing = false

    private static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let guardObject = Unmanaged<CursorGuard>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = guardObject.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if guardObject.suppressing { return nil }
        return Unmanaged.passUnretained(event)
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
            | (1 << CGEventType.otherMouseDragged.rawValue)
        guard let newTap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                            place: CGEventTapPlacement(rawValue: 0)!,
                                            options: CGEventTapOptions(rawValue: 0)!,
                                            eventsOfInterest: mask,
                                            callback: Self.callback,
                                            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = newTap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        // Keep the tap disabled while idle. An always-on tap sits in every
        // mouse-move event and adds latency to ordinary pointer movement; it is
        // only needed while a gesture is actually freezing the cursor.
        CGEvent.tapEnable(tap: newTap, enable: false)
        Self.active = self
        return true
    }

    /// Freeze the pointer while an edge gesture is in progress. The event tap
    /// alone is not enough: the WindowServer can still move the cursor when the
    /// tap is briefly disabled under load, which is why brightness and volume
    /// swipes dragged the pointer while media scrub did not.
    func freeze() {
        lock.lock()
        pendingUnfreeze?.cancel()
        pendingUnfreeze = nil
        let alreadyFrozen = isFrozen
        var point: CGPoint?
        let token: Int
        if !alreadyFrozen {
            isFrozen = true
            let location = CGEvent(source: nil)?.location
            frozenPoint = location
            point = location
            generation += 1
            CGAssociateMouseAndMouseCursorPosition(0)
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        }
        token = generation
        lock.unlock()
        guard !alreadyFrozen, let point else { return }

        startHold(point, generation: token)
        Log.input("Cursor frozen")
        startWatchdog()
    }

    /// Release after a short settle delay. The last motion event of a swipe can
    /// still arrive after the finger lifts; re-associating immediately lets that
    /// delta drag the cursor before the warp back.
    func release() {
        lock.lock()
        guard isFrozen else { lock.unlock(); return }
        pendingUnfreeze?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.unfreeze() }
        pendingUnfreeze = item
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
    }

    func unfreeze() {
        lock.lock()
        pendingUnfreeze?.cancel()
        pendingUnfreeze = nil
        holdTimer?.cancel()
        holdTimer = nil
        let wasFrozen = isFrozen
        let point = frozenPoint
        isFrozen = false
        frozenPoint = nil
        generation += 1
        let token = generation
        if wasFrozen {
            CGAssociateMouseAndMouseCursorPosition(1)
            if let point { CGWarpMouseCursorPosition(point) }
            if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        }
        lock.unlock()
        guard wasFrozen else { return }

        cancelWatchdog()
        // Association can replay the deltas that built up while frozen. Put the
        // pointer back where it was, then once more on the next runloop in case
        // the replay lands after the first warp.
        if let point {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let current = self.generation
                self.lock.unlock()
                if current == token { CGWarpMouseCursorPosition(point) }
            }
        }
        Log.input("Cursor unfrozen")
    }

    /// Keeps the pointer pinned for the whole gesture. Association alone is not
    /// enough: another process can re-associate the cursor, and the WindowServer
    /// can apply a movement before the tap or the association takes effect.
    private func startHold(_ point: CGPoint, generation token: Int) {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(16))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if self.isFrozen && self.generation == token {
                CGWarpMouseCursorPosition(point)
            }
            self.lock.unlock()
        }
        lock.lock()
        guard isFrozen, generation == token else {
            lock.unlock()
            timer.cancel()
            return
        }
        holdTimer?.cancel()
        holdTimer = timer
        lock.unlock()
        timer.resume()
    }

    /// Safety net: if the app dies mid-gesture, the watchdog restores pointer
    /// association instead of leaving the cursor frozen system-wide.
    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 15)
        timer.setEventHandler { [weak self] in self?.unfreeze() }
        timer.resume()
        lock.lock()
        watchdog?.cancel()
        watchdog = timer
        lock.unlock()
    }

    private func cancelWatchdog() {
        lock.lock()
        watchdog?.cancel()
        watchdog = nil
        lock.unlock()
    }

    func stop() {
        unfreeze()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        suppressing = false
        if Self.active === self { Self.active = nil }
    }
}
