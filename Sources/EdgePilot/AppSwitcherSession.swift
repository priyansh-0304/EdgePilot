import AppKit
import CoreGraphics

/// Live macOS app-switcher session: Command is held while the finger moves,
/// Tab/Shift-Tab step the selection, and lifting releases Command to open the
/// highlighted app. Also tracks recently-used app order so a dropped commit
/// (hidden app, app with no windows) can be corrected.
@MainActor
final class AppSwitcherSession {
    /// Live app switcher: 4% of the edge's length moves the selection one app.
    private static let stepUnit = 0.04

    private(set) var isActive = false
    private(set) var edge: Edge?
    private var accumulator: Double = 0
    private var opened = false
    /// Frontmost app when the session began, plus the net signed steps
    /// posted. Used after commit to detect the one case macOS drops: with
    /// no windows open, releasing Command on Finder does not activate it.
    private var startBundleID: String?
    private(set) var netSteps = 0
    private var watchdog: Timer?
    /// Bundle IDs in recently-used order plus the order captured when a
    /// switcher session began, used to spot a commit macOS silently dropped.
    private var mruBundleIDs: [String] = []
    private var startOrder: [String] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    var setStatus: (String) -> Void = { _ in }
    var refreshChips: () -> Void = {}
    var haptic: () -> Void = {}
    var suppressTyping: () -> Void = {}
    var postKey: (CGKeyCode, CGEventFlags) -> Bool = { _, _ in false }
    var presentMainWindow: () -> Void = {}

    func installWorkspaceMRUObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let bundleID = app.bundleIdentifier else { return }
                if name == NSWorkspace.didTerminateApplicationNotification {
                    self.mruBundleIDs.removeAll { $0 == bundleID }
                } else {
                    self.noteFrontmost(bundleID)
                }
            }
            workspaceObservers.append(token)
        }
        if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            noteFrontmost(frontmost)
        }
    }

    private func noteFrontmost(_ bundleID: String) {
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        mruBundleIDs.removeAll { $0 == bundleID }
        mruBundleIDs.insert(bundleID, at: 0)
    }

    /// Regular running apps, most-recently-used first.
    private func orderedBundleIDs() -> [String] {
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
        var ordered = mruBundleIDs.filter { bundleID in
            running.contains { $0.bundleIdentifier == bundleID }
        }
        for app in running {
            guard let bundleID = app.bundleIdentifier else { continue }
            if !ordered.contains(bundleID) { ordered.append(bundleID) }
        }
        // The system switcher puts the current app first; mirror that so the
        // net-step correction maps to the same icon row. EdgePilot itself is
        // included (but not added to the MRU list by noteFrontmost).
        if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           let index = ordered.firstIndex(of: frontmost), index != 0 {
            ordered.remove(at: index)
            ordered.insert(frontmost, at: 0)
        }
        return ordered
    }

    func step(edge: Edge, delta: Double) {
        guard MediaActions.canPostKeys else {
            setStatus("Allow Accessibility for app switching")
            return
        }
        if !isActive {
            isActive = true
            self.edge = edge
            accumulator = 0
            opened = false
            startBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            startOrder = orderedBundleIDs()
            netSteps = 0
            postCommandKey(down: true)
            scheduleWatchdog()
            refreshChips()
        }
        guard self.edge == edge else { return }
        // Reverse immediately when the finger changes direction instead of
        // spending the leftover travel from the previous direction first.
        if accumulator * delta < 0 { accumulator = 0 }
        accumulator += delta
        let threshold = Self.stepUnit
        let direction = accumulator >= 0 ? 1.0 : -1.0
        let steps = min(3, Int(abs(accumulator) / threshold))
        if steps > 0 {
            // The macOS switcher walks the icon row left-to-right: Tab moves
            // the selection right, Shift-Tab moves it left. Map those to the
            // finger's direction along the edge.
            let flags: CGEventFlags = direction > 0
                ? .maskCommand : [.maskCommand, .maskShift]
            for _ in 0..<steps {
                guard postKey(48, flags) else { break }
                netSteps += direction > 0 ? 1 : -1
            }
            // Our own Tabs must not trip the typing guard mid-swipe.
            suppressTyping()
            opened = true
            haptic()
            accumulator -= Double(steps) * direction * threshold
            setStatus(direction > 0 ? "App switcher →" : "App switcher ←")
            refreshChips()
            Log.input("App switcher \(direction > 0 ? "right" : "left"), delta \(String(format: "%.3f", delta))")
        }
    }

    /// Command must be posted as a modifier transition (`flagsChanged`), not
    /// as a key event: the system switcher ignores a synthetic ⌘ key-down, so
    /// it never opened, and a key-up likewise cannot commit it. Posted this
    /// way the real switcher opens, steps and commits on release.
    private func postCommandKey(down: Bool) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: down) else { return }
        event.type = .flagsChanged
        event.flags = down ? .maskCommand : []
        event.post(tap: .cghidEventTap)
    }

    /// Safety net for a missed lift or a cancelled multi-touch gesture:
    /// never leave Command logically held.
    private func scheduleWatchdog() {
        watchdog?.invalidate()
        let timer = Timer(timeInterval: 10, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.cancel() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// Releasing Command is what commits the system switcher and opens the
    /// highlighted app; no Enter or click is needed.
    func finish() {
        end(cancel: false)
    }

    /// A second finger, input-off or termination should not switch apps:
    /// Escape dismisses the overlay before Command is released.
    func cancel() {
        end(cancel: true)
    }

    private func end(cancel: Bool) {
        guard isActive else { return }
        isActive = false
        edge = nil
        accumulator = 0
        watchdog?.invalidate()
        watchdog = nil
        let opened = self.opened
        let startBundleID = self.startBundleID
        let netSteps = self.netSteps
        let startOrder = self.startOrder
        self.startBundleID = nil
        self.startOrder = []
        self.netSteps = 0
        if cancel, opened {
            suppressTyping()
            _ = postKey(53, [])
        }
        self.opened = false
        Log.input("App switcher \(cancel ? "cancelled" : "committed"), opened \(opened)")
        postCommandKey(down: false)
        setStatus("App switcher")
        refreshChips()
        // Conservative correction: macOS drops some commits — releasing
        // Command on a hidden app, or one with no windows open (Finder is
        // the classic case), leaves the previous app in front. Only when
        // the frontmost app is still the one we started on despite net
        // steps away from it do we step in, and then we activate the app
        // the steps pointed at (from the order captured at session start)
        // directly. A commit that already worked is never overridden.
        guard !cancel, opened, netSteps != 0,
              let startBundleID,
              let startIndex = startOrder.firstIndex(of: startBundleID) else { return }
        let targetIndex = min(startOrder.count - 1, max(0, startIndex + netSteps))
        guard targetIndex != startIndex, startOrder.indices.contains(targetIndex) else { return }
        let targetBundleID = startOrder[targetIndex]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self,
                  let target = NSWorkspace.shared.runningApplications.first(where: {
                      $0.bundleIdentifier == targetBundleID
                  }) else { return }
            let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let noWindows = !self.hasVisibleWindows(target)
            // A hidden app (Finder is the usual one) can become "frontmost"
            // while staying hidden, so the old start-app-only test missed it.
            // Closing the last window (red X) keeps the app running with no
            // windows: on that path a plain activation only shows the menu
            // bar, so treat it as dropped too and reopen one.
            let dropped = frontmostID == startBundleID
                || (frontmostID == targetBundleID && (target.isHidden || noWindows))
            guard dropped else { return }
            target.unhide()
            target.activate(options: [.activateAllWindows])
            // Ask the app element to become frontmost; this also surfaces an
            // app that had every window closed.
            let element = AXUIElementCreateApplication(target.processIdentifier)
            AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            if noWindows { self.reopenTargetWithoutWindows(target) }
            Log.input("App switcher correction activated \(targetBundleID)")
            self.setStatus("App switcher · \(target.localizedName ?? targetBundleID)")
            self.noteFrontmost(targetBundleID)
        }
    }

    /// True when the app exposes at least one window to Accessibility. Finder
    /// with every window closed reports none.
    private func hasVisibleWindows(_ app: NSRunningApplication) -> Bool {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        return !windows.isEmpty
    }

    /// A committed switch to an app with no windows should still produce
    /// something to use. Finder opens the home folder; EdgePilot re-shows its
    /// own window; other apps get a normal reopen event so they can decide.
    private func reopenTargetWithoutWindows(_ target: NSRunningApplication) {
        if target.bundleIdentifier == Bundle.main.bundleIdentifier {
            presentMainWindow()
            return
        }
        if target.bundleIdentifier == "com.apple.finder" {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()))
            return
        }
        guard let url = target.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
