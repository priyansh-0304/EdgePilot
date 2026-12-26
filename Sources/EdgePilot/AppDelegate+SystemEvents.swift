import AppKit
import QuartzCore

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

    /// Moves the window onto the active Space when the user switches Spaces.
    /// The window keeps `collectionBehavior` `.moveToActiveSpace` and belongs
    /// to one Space at a time (no All-Desktops assignment, which flashed
    /// during transitions). AppKit does not always follow (it refuses a
    /// Desktop covered by a live-wallpaper overlay such as VinylPod), and a
    /// WindowServer binding from an earlier run can leave the window on
    /// several Spaces at launch, so assign the process to the active Space
    /// directly and fall back to re-ordering the visible window.
    func moveWindowToActiveSpaceIfNeeded() {
        guard let window, window.isVisible, !window.isMiniaturized,
              !missionControlPresenting() else { return }
        if window.collectionBehavior.contains(.canJoinAllSpaces) {
            window.collectionBehavior.remove(.canJoinAllSpaces)
            window.collectionBehavior.insert(.moveToActiveSpace)
        }
        let space = WallpaperTheme.activeSpaceID()
        guard space != 0 else { return }
        let spaces = WallpaperTheme.windowSpaces(window.windowNumber)
        if spaces.count == 1 && spaces.first == space { return }
        if WallpaperTheme.assignProcessToActiveSpace() {
            Log.lifecycle("Moved window \(window.windowNumber) from \(spaces) to active Space \(space)")
            raiseAboveDesktopOverlayIfNeeded()
            return
        }
        Log.lifecycle("Move window \(window.windowNumber) from \(spaces) to active Space \(space) via AppKit")
        window.orderFrontRegardless()
        raiseAboveDesktopOverlayIfNeeded()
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
                    self.demotePollGeneration += 1
                    return
                }
                if multiSpace, !self.window.isOnActiveSpace {
                    self.demotePollGeneration += 1
                    return
                }
                let settled = self.demoteWindowIfRaisedBehindActiveApp(listed: listed)
                if settled && self.window.isOnActiveSpace {
                    if let entry = listed.first(where: {
                           ($0[kCGWindowNumber as String] as? Int) == self.window.windowNumber
                       }),
                       let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                       let width = bounds["Width"] as? CGFloat,
                       let height = bounds["Height"] as? CGFloat {
                        self.lastSettledWindowSize = CGSize(width: width, height: height)
                    }
                    self.demotePollGeneration += 1
                } else if NSApp.isActive || step == 119 {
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
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperTheme(force: true, onlyIfChanged: !wallpapersPerSpace)
    }

    @objc func systemSpaceChanged(_ notification: Notification) {
        lastSpaceChange = Date()
        // A dropdown left open belongs to the Space it was opened on.
        hideStatusDropdown()
        // Mission Control posts a Space change for its second phase. Palette
        // work (rebuild, capture, even ordering queries) then would replace
        // the content view or stall surface commits mid-animation and snap
        // this window's thumbnail. Defer everything until occlusion/
        // activation outside Mission Control. Occlusion is checked first:
        // while the expose shield covers the screen the window is occluded,
        // so this path needs no window-list query at the shield moment.
        if !window.occlusionState.contains(.visible) || missionControlPresenting() {
            windowPaletteStale = true
            demotePollGeneration += 1
            return
        }
        // AppKit's moveToActiveSpace only follows on activation; move the
        // window onto the new Space ourselves so it is present (and themed)
        // on every Desktop while assigned to one Space at a time.
        moveWindowToActiveSpaceIfNeeded()
        // A window already on this Space (e.g. on an earlier visit) is not
        // re-ordered above; re-apply the overlay lift while active.
        raiseAboveDesktopOverlayIfNeeded()
        // The Space ID can still read as the origin Space at notification
        // time, so check once more after the transition settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.moveWindowToActiveSpaceIfNeeded()
            self?.raiseAboveDesktopOverlayIfNeeded()
        }
        if windowIsOnMultipleSpaces() {
            // Avoid demoting against whichever app is active on another
            // Desktop.
            demotePollGeneration += 1
        } else {
            // Correct any stale ordering while leaving the window visible
            // throughout the Desktop transition.
            _ = demoteWindowIfRaisedBehindActiveApp()
            // The raise can begin before this notification (final transition
            // frames); poll briefly to catch it whenever it lands.
            beginDemotePoll()
        }
        // Re-pin before anything asynchronous: leaving a full-screen Space
        // can otherwise show the window in the system appearance for a beat.
        refreshAppearanceNow()
        guard wallpaperThemeEnabled else { return }
        lastWallpaperThemeCheck = .distantPast
        // Detect the picture change here, even in event-only mode ("No"),
        // instead of waiting for the 4 s identity watcher: the check is a
        // file stat, so the palette update starts on the switch. When this
        // Space's picture is unchanged, its cached palette is reapplied
        // without any capture at all.
        let spaceID = WallpaperTheme.activeSpaceID()
        let identity = WallpaperTheme.fileIdentity()
        lastWallpaperIdentitySpace = spaceID
        if let cached = wallpaperSeedBySpace[spaceID],
           identity == nil || WallpaperTheme.identityMatches(lastSampleFileBySpace[spaceID], identity) {
            applyWallpaperPalette(cached, reason: "Space palette")
            return
        }
        // A Space's picture is static, not crossfading, so no settle wait.
        refreshWallpaperTheme(force: true)
    }
}
