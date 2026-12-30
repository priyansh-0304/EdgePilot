import AppKit
import QuartzCore

enum SpaceChangePolicy {
    static func shouldManageWindow(isApplicationHidden: Bool, isVisible: Bool,
                                   isMissionControlPresenting: Bool) -> Bool {
        !isApplicationHidden && isVisible && !isMissionControlPresenting
    }

    /// A closed or hidden main window must stay out of the window server even
    /// when the app becomes active, a Space has a live-wallpaper overlay, or
    /// a palette rebuild finishes.
    static func shouldOrderMainWindow(isApplicationHidden: Bool, isWindowVisible: Bool,
                                      isMiniaturized: Bool) -> Bool {
        !isApplicationHidden && isWindowVisible && !isMiniaturized
    }

    static func shouldRefreshTheme(isEnabled: Bool) -> Bool {
        isEnabled
    }

    /// The window follows a normal desktop Space (and a live-wallpaper overlay
    /// Space, where a full-display window is the picture), but never a native
    /// full-screen app Space: pulling it there made theme rebuilds defer until
    /// after leaving full screen.
    static func shouldFollowActiveSpace(activeSpaceIsNotDesktop: Bool,
                                        hasFullDisplayOverlay: Bool) -> Bool {
        !activeSpaceIsNotDesktop || hasFullDisplayOverlay
    }

    static func shouldApplyPalette(isWindowVisible: Bool, isOnActiveSpace: Bool) -> Bool {
        !isWindowVisible || isOnActiveSpace
    }

    static func shouldDeferPaletteRebuild(isApplicationHidden: Bool, isWindowVisible: Bool,
                                          isOnActiveSpace: Bool,
                                          isMissionControlPresenting: Bool) -> Bool {
        isApplicationHidden || isMissionControlPresenting
            || (isWindowVisible && !isOnActiveSpace)
    }

    static func shouldDemoteMovedWindow(isApplicationActive: Bool, isWindowKey: Bool) -> Bool {
        !isApplicationActive && !isWindowKey
    }

    static func shouldSuppressMovedWindow(isApplicationActive: Bool, isWindowKey: Bool) -> Bool {
        shouldDemoteMovedWindow(isApplicationActive: isApplicationActive, isWindowKey: isWindowKey)
    }

    static func canRestoreMovedWindow(isOnActiveSpace: Bool, zOrderSettled: Bool) -> Bool {
        isOnActiveSpace && zOrderSettled
    }
}

extension AppDelegate {
    func checkAutoOff() {
        guard inputEnabled, autoOffMinutes > 0,
              Date().timeIntervalSince(lastGestureAt) >= autoOffMinutes * 60 else { return }
        Log.lifecycle("Input auto-off after \(Int(autoOffMinutes)) min idle")
        toggleInput()
    }

    /// Closing the window must not quit: gestures and the menu bar item keep
    /// running in the background.

    @objc func windowOcclusionChanged(_ notification: Notification) {
        guard window.occlusionState.contains(.visible) else {
            // Covered (full-screen app, Mission Control shield, leaving):
            // stop polling; ordering churn here stalls Mission Control
            // thumbnails.
            demotePollGeneration += 1
            return
        }
        attemptPendingWakeCapture()
        guard !NSApp.isActive else { return }
        // Commit the window surface now: after full-screen occlusion the
        // backing store can be stale/purged, and Mission Control snapshots
        // windows at expose entry — a late commit makes this thumbnail
        // arrive after the animation started and snap into place instead
        // of scaling with the others. Force a redraw (displayIfNeeded
        // alone is a no-op when nothing is marked dirty, which is exactly
        // the purged-after-occlusion case).
        window.contentView?.needsDisplay = true
        window.displayIfNeeded()
        // A palette deferred during Mission Control applies as soon as the
        // window is presented outside it again (otherwise it would wait
        // for the next activation while showing the wrong Space's theme).
        if windowPaletteStale {
            windowPaletteStale = false
            refreshWallpaperTheme(force: true)
        }
        // Start the poll 300 ms later, revalidated. Entering Mission
        // Control from a full-screen Space fires this same occlusion
        // signal; polling (a window-list query every 10 ms) during expose
        // entry starves this window's surface commits, so its thumbnail
        // froze mid-animation and teleported when the poll cancelled.
        // Real Space raises land ~450 ms after occlusion-visible, so a
        // 300 ms delayed start still covers them. No window-list query is
        // made in the meantime, keeping WindowServer free to snapshot
        // this window for the expose animation.
        let token = demotePollGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            guard let self, self.demotePollGeneration == token,
                  !NSApp.isActive,
                  self.window.occlusionState.contains(.visible),
                  !self.missionControlPresenting() else { return }
            // A window assigned to all Desktops does not need this
            // single-Space ordering repair; polling it during a transition
            // churns its Mission Control thumbnail.
            if self.windowIsOnMultipleSpaces() {
                self.demotePollGeneration += 1
                return
            }
            self.beginDemotePoll()
        }
    }

    func currentCGWindowSize() -> CGSize? {
        let listed = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]]) ?? []
        guard let entry = listed.first(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }),
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? CGFloat,
              let height = bounds["Height"] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    func missionControlPresenting() -> Bool {
        missionControlPresenting(listed: windowListSnapshot())
    }

    func missionControlPresenting(listed: [[String: Any]]) -> Bool {
        if listed.contains(where: {
            ($0[kCGWindowOwnerName as String] as? String) == "WindowManager"
                && ($0[kCGWindowName as String] as? String) == "ExposeShieldWindow"
        }) { return true }
        guard let settled = lastSettledWindowSize,
              let entry = listed.first(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }),
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? CGFloat,
              let height = bounds["Height"] as? CGFloat else { return false }
        return CGSize(width: width, height: height) != settled
    }

    /// Returns true when the window is settled (not above the frontmost
    /// app's topmost real window), false while still transitioning.
    func demoteWindowIfRaisedBehindActiveApp() -> Bool {
        demoteWindowIfRaisedBehindActiveApp(listed: windowListSnapshot())
    }

    func windowListSnapshot() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                    kCGNullWindowID) as? [[String: Any]]) ?? []
    }

    func demoteWindowIfRaisedBehindActiveApp(listed: [[String: Any]]) -> Bool {
        guard !NSApp.isActive, window.isVisible, !window.isMiniaturized,
              let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.bundleIdentifier != Bundle.main.bundleIdentifier,
              let frontmostName = frontmost.localizedName else { return true }
        let layer0 = listed.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        guard let ours = layer0.firstIndex(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }) else { return false }
        func isReal(_ candidate: [String: Any]) -> Bool {
            guard let alpha = candidate[kCGWindowAlpha as String] as? Double, alpha > 0.5,
                  let bounds = candidate[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? CGFloat,
                  let height = bounds["Height"] as? CGFloat,
                  width * height > 5_000 else { return false }
            return true
        }
        // Demote when we sit above the frontmost app's topmost real window
        // (the raise can put us there while full-screen strips still cover
        // the merged list), or when we are topmost outright — below the
        // first real window beneath us, skipping alpha-0 offscreen stubs
        // (e.g. TypeWhisper's 1×1 window parked at −9999).
        let target: [String: Any]?
        if let frontIndex = layer0.firstIndex(where: {
            isReal($0) && ($0[kCGWindowOwnerName as String] as? String) == frontmostName
        }), ours < frontIndex {
            target = layer0[frontIndex]
        } else if ours == 0 {
            target = layer0.dropFirst().first { isReal($0) }
        } else {
            target = nil
        }
        guard let below = target,
              let belowNumber = below[kCGWindowNumber as String] as? Int else { return true }
        window.order(.below, relativeTo: belowNumber)
        return true
    }

    /// Polls the demote check every 10 ms for ~1.2 s, one window-list
    /// snapshot per step (Mission Control check first, from the same
    /// snapshot). A new poll (new transition) supersedes the previous one
    /// via the generation counter. Stop once ordering settles, EdgePilot
    /// activates, or the transition has had time to complete.
    /// True when the main window lives on more than one Space (Mission
    /// Control assignment or canJoinAllSpaces). Such a window is on the
    /// active Space everywhere, and WindowManager does not scale its
    /// single CG window-list entry during expose — both facts break
    /// the transition machinery's assumptions (see call sites).
    func windowIsOnMultipleSpaces() -> Bool {
        window.collectionBehavior.contains(.canJoinAllSpaces)
            || WallpaperTheme.windowIsOnMultipleSpaces(window.windowNumber)
    }

    /// WindowServer's committed alpha for the main window. An NSWindow alpha
    /// write is batched with the next AppKit transaction, while the SkyLight
    /// Space assignment below is applied immediately; checking this value
    /// keeps the move from landing while the window is still visible.
    func windowServerAlphaForMainWindow() -> Double? {
        let listed = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        guard let entry = listed.first(where: {
            ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
        }) else { return nil }
        return entry[kCGWindowAlpha as String] as? Double
    }

    /// Moves the window onto the active Space when the user switches Spaces.
    /// The window keeps `collectionBehavior` `.moveToActiveSpace` and belongs
    /// to one Space at a time (no All-Desktops assignment, which flashed
    /// during transitions). AppKit does not always follow (it refuses a
    /// Desktop covered by a live-wallpaper overlay such as VinylPod), and a
    /// WindowServer binding from an earlier run can leave the window on
    /// several Spaces at launch, so assign the process to the active Space
    /// directly and fall back to re-ordering the visible window.
    func moveWindowToActiveSpaceIfNeeded(alphaCommitVerified: Bool = false) {
        guard let window,
              SpaceChangePolicy.shouldOrderMainWindow(
                  isApplicationHidden: NSApp.isHidden,
                  isWindowVisible: window.isVisible,
                  isMiniaturized: window.isMiniaturized),
              !missionControlPresenting(),
              SpaceChangePolicy.shouldFollowActiveSpace(
                  activeSpaceIsNotDesktop: WallpaperTheme.activeSpaceIsNotDesktop(),
                  hasFullDisplayOverlay: WallpaperTheme.hasFullDisplayOverlay()) else { return }
        if window.collectionBehavior.contains(.canJoinAllSpaces) {
            window.collectionBehavior.remove(.canJoinAllSpaces)
            window.collectionBehavior.insert(.moveToActiveSpace)
        }
        let space = WallpaperTheme.activeSpaceID()
        guard space != 0 else { return }
        let spaces = WallpaperTheme.windowSpaces(window.windowNumber)
        if spaces.count == 1 && spaces.first == space { return }
        let shouldSuppress = SpaceChangePolicy.shouldSuppressMovedWindow(
            isApplicationActive: NSApp.isActive, isWindowKey: window.isKeyWindow)
        if shouldSuppress, moveAlphaToRestore == nil {
            moveAlphaToRestore = window.alphaValue
            moveAlphaSuppressedAt = Date()
            window.alphaValue = 0
            window.displayIfNeeded()
            CATransaction.flush()
            Log.lifecycle("Space move: suppressed main window alpha from \(moveAlphaToRestore ?? -1) to 0 for Space \(space)")
            let recovery = DispatchWorkItem { [weak self] in
                self?.restoreMovedWindowAlphaIfNeeded()
            }
            moveAlphaRestoreWorkItem = recovery
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: recovery)
        }
        if shouldSuppress, !alphaCommitVerified {
            let serverAlpha = windowServerAlphaForMainWindow() ?? 0
            if serverAlpha > 0.01 {
                Log.lifecycle("Space move: waiting for WindowServer alpha 0 (currently \(String(format: "%.1f", serverAlpha)))")
                scheduleSpaceMoveAfterAlphaCommit()
                return
            }
        }
        if WallpaperTheme.assignProcessToActiveSpace() {
            Log.lifecycle("Moved window \(window.windowNumber) from \(spaces) to active Space \(space)")
            repairWindowOrderingAfterSpaceMove()
            if pendingPalette != nil || windowPaletteStale {
                rebuildWindowForPalette(note: "Wallpaper palette applied after Space move")
            }
            return
        }
        Log.lifecycle("Move window \(window.windowNumber) from \(spaces) to active Space \(space) via AppKit")
        window.orderFrontRegardless()
        repairWindowOrderingAfterSpaceMove()
    }

    /// Retries the pending Space assignment once WindowServer reports the
    /// suppressed window at alpha 0, so the move cannot show a frame at full
    /// opacity on the destination Space.
    func scheduleSpaceMoveAfterAlphaCommit() {
        pendingSpaceMoveGeneration += 1
        let generation = pendingSpaceMoveGeneration
        scheduleSpaceMoveAfterAlphaCommit(generation: generation, attempt: 0)
    }

    private func scheduleSpaceMoveAfterAlphaCommit(generation: Int, attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in
            guard let self, self.pendingSpaceMoveGeneration == generation else { return }
            guard SpaceChangePolicy.shouldOrderMainWindow(
                isApplicationHidden: NSApp.isHidden,
                isWindowVisible: self.window.isVisible,
                isMiniaturized: self.window.isMiniaturized) else {
                self.restoreMovedWindowAlphaIfNeeded()
                return
            }
            let serverAlpha = self.windowServerAlphaForMainWindow() ?? 0
            let stillSuppressed = SpaceChangePolicy.shouldSuppressMovedWindow(
                isApplicationActive: NSApp.isActive, isWindowKey: self.window.isKeyWindow)
            if stillSuppressed, serverAlpha > 0.01, attempt < 20 {
                self.scheduleSpaceMoveAfterAlphaCommit(generation: generation, attempt: attempt + 1)
                return
            }
            self.moveWindowToActiveSpaceIfNeeded(alphaCommitVerified: true)
        }
    }

    func repairWindowOrderingAfterSpaceMove() {
        raiseAboveDesktopOverlayIfNeeded()
        guard SpaceChangePolicy.shouldDemoteMovedWindow(isApplicationActive: NSApp.isActive,
                                                        isWindowKey: window.isKeyWindow) else {
            restoreMovedWindowAlphaIfNeeded()
            return
        }
        _ = demoteWindowIfRaisedBehindActiveApp()
        if moveAlphaToRestore != nil { beginDemotePoll() }
    }

    func restoreMovedWindowAlphaIfNeeded() {
        moveAlphaRestoreWorkItem?.cancel()
        moveAlphaRestoreWorkItem = nil
        guard let alpha = moveAlphaToRestore else { return }
        pendingSpaceMoveGeneration += 1
        let heldMS = moveAlphaSuppressedAt.map { Date().timeIntervalSince($0) * 1000 } ?? 0
        moveAlphaToRestore = nil
        moveAlphaSuppressedAt = nil
        window.alphaValue = alpha
        Log.lifecycle("Space move: restored main window alpha \(alpha) after \(String(format: "%.0f", heldMS)) ms")
    }

    /// Live-wallpaper apps (e.g. VinylPod) draw a full-display overlay above
    /// normal windows on their Desktop; lift this window just above it while
    /// EdgePilot is active so the window is visible there, and drop back to
    /// normal on resign key. Matching the overlay layer keeps EdgePilot's own
    /// status-bar HUD/dropdown panels above it.
    func raiseAboveDesktopOverlayIfNeeded() {
        // Hide-from-Dock temporarily floats the window through a synthetic
        // deactivate/reactivate; leave that pre-raise alone.
        guard !dockTransitionInFlight else { return }
        guard SpaceChangePolicy.shouldOrderMainWindow(
            isApplicationHidden: NSApp.isHidden,
            isWindowVisible: window.isVisible,
            isMiniaturized: window.isMiniaturized) else { return }
        guard NSApp.isActive || window.isKeyWindow else {
            // Drop a lift left over from a live-wallpaper Desktop once the
            // app is inactive (e.g. after returning to a normal Desktop).
            window.level = .normal
            return
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard count > 0, CGGetActiveDisplayList(count, &displayIDs, &count) == .success else {
            window.level = .normal
            return
        }
        let displayFrames = displayIDs.prefix(Int(count)).map { CGDisplayBounds($0) }
        let minimumOverlayLayer = Int(NSWindow.Level.mainMenu.rawValue)
        var overlayLayer = Int(NSWindow.Level.normal.rawValue)
        for info in windowListSnapshot() {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer > minimumOverlayLayer,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? CGFloat, let y = bounds["Y"] as? CGFloat,
                  let width = bounds["Width"] as? CGFloat, let height = bounds["Height"] as? CGFloat
            else { continue }
            let frame = CGRect(x: x, y: y, width: width, height: height)
            if WallpaperTheme.coversDisplay(frame, displays: displayFrames), layer > overlayLayer {
                overlayLayer = layer
            }
        }
        if overlayLayer > Int(NSWindow.Level.normal.rawValue) {
            window.level = NSWindow.Level(rawValue: overlayLayer + 1)
            window.orderFrontRegardless()
        } else {
            window.level = .normal
        }
    }

    func beginDemotePoll() {
        demotePollGeneration += 1
        let generation = demotePollGeneration
        let multiSpace = windowIsOnMultipleSpaces()
        for step in 0..<120 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.01) { [weak self] in
                guard let self, self.demotePollGeneration == generation else { return }
                let listed = self.windowListSnapshot()
                if self.missionControlPresenting(listed: listed) {
                    self.restoreMovedWindowAlphaIfNeeded()
                    self.demotePollGeneration += 1
                    return
                }
                if multiSpace, !self.window.isOnActiveSpace {
                    self.restoreMovedWindowAlphaIfNeeded()
                    self.demotePollGeneration += 1
                    return
                }
                let settled = self.demoteWindowIfRaisedBehindActiveApp(listed: listed)
                let minimumSuppressionElapsed = self.moveAlphaSuppressedAt.map {
                    Date().timeIntervalSince($0) >= 0.30
                } ?? true
                if settled && self.window.isOnActiveSpace, minimumSuppressionElapsed {
                    if let entry = listed.first(where: {
                           ($0[kCGWindowNumber as String] as? Int) == self.window.windowNumber
                       }),
                       let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                       let width = bounds["Width"] as? CGFloat,
                       let height = bounds["Height"] as? CGFloat {
                        self.lastSettledWindowSize = CGSize(width: width, height: height)
                    }
                    self.restoreMovedWindowAlphaIfNeeded()
                    self.demotePollGeneration += 1
                } else if NSApp.isActive || step == 119 {
                    self.restoreMovedWindowAlphaIfNeeded()
                    self.demotePollGeneration += 1
                }
            }
        }
    }

    @objc func systemWallpaperChanged(_ notification: Notification) {
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperTheme(force: true, settleConfirm: true)
    }

    @objc func systemDidWake(_ notification: Notification) {
        refreshScreenLockState()
        lastWallpaperThemeCheck = .distantPast
        // didWake also fires on dark wake while the display is still off.
        // Queue one fresh post-wake sample; attemptPendingWakeCapture only
        // runs it after display wake and unlock.
        wallpaperWakeState.noteWake()
        attemptPendingWakeCapture()
        scheduleSystemRefresh(reason: "wake", delay: 0.2)
    }

    @objc func systemScreensDidWake(_ notification: Notification) {
        refreshScreenLockState()
        lastWallpaperThemeCheck = .distantPast
        wallpaperWakeState.noteWake()
        attemptPendingWakeCapture()
        scheduleSystemRefresh(reason: "display wake", delay: 0.2)
    }

    @objc func systemSpaceChanged(_ notification: Notification) {
        lastSpaceChange = Date()
        spaceChangeGeneration += 1
        let generation = spaceChangeGeneration
        hideStatusDropdown()

        let presentingMissionControl = missionControlPresenting()
        guard SpaceChangePolicy.shouldManageWindow(
            isApplicationHidden: NSApp.isHidden,
            isVisible: window.isVisible && window.occlusionState.contains(.visible),
            isMissionControlPresenting: presentingMissionControl) else {
            // Hidden/occluded windows must not be ordered forward, but the
            // active Desktop still changed. Keep theme tracking alive and
            // defer only the palette application until the window returns.
            windowPaletteStale = true
            demotePollGeneration += 1
            if SpaceChangePolicy.shouldRefreshTheme(isEnabled: wallpaperThemeEnabled) {
                lastWallpaperThemeCheck = .distantPast
                refreshWallpaperThemeForSettledSpace(generation: generation)
            }
            return
        }

        moveWindowToActiveSpaceIfNeeded()
        raiseAboveDesktopOverlayIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.moveWindowToActiveSpaceIfNeeded()
            self?.raiseAboveDesktopOverlayIfNeeded()
        }
        if windowIsOnMultipleSpaces() {
            demotePollGeneration += 1
        } else {
            _ = demoteWindowIfRaisedBehindActiveApp()
            beginDemotePoll()
        }
        refreshAppearanceNow()
        guard SpaceChangePolicy.shouldRefreshTheme(isEnabled: wallpaperThemeEnabled) else { return }
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperThemeForSettledSpace(generation: generation)
    }
}
