import AppKit
import CoreGraphics
import QuartzCore

extension AppDelegate {
    /// Applies the current palette to every long-lived surface. Cheap enough
    /// to call on focus changes; it does not rebuild the window.
    func refreshAppearanceNow() {
        let appearance = NSAppearance(named: AppTheme.current.appearance)
        // Assigning an equal appearance still invalidates every window, and
        // this runs on every Space change; only write when it differs.
        if NSApp.appearance?.name != appearance?.name { NSApp.appearance = appearance }
        if window?.appearance?.name != appearance?.name { window?.appearance = appearance }
        levelHUD.applyTheme()
        inputHUD.applyTheme()
        liveStrokeHUD.applyTheme()
    }

    /// Small callout behind the ⓘ next to the Theme picker. Auto is
    /// deliberately lazy (sampling timer plus the palette guard), so the
    /// delay is worth stating plainly instead of leaving it a mystery.
    /// Bubble copy follows the Spaces answer: periodic sampling (Yes) can
    /// lag by seconds; event-only sampling (No) updates on the events below.
    var themeTimingMessage: String {
        wallpapersPerSpace
            ? "The Auto theme can take 5–10 seconds to apply."
            : "One picture everywhere: Auto updates within seconds of a wallpaper change, and on launch or activation."
    }

    @objc func showThemeTimingInfo(_ sender: NSButton) {
        HoverButton.setTipsSuppressed(true)
        activePopover?.performClose(nil)
        activePopover = nil

        let message = themeTimingMessage
        let width: CGFloat = 212
        let inset: CGFloat = 12
        let textWidth = width - inset * 2
        let font = Ink.type(11.5)
        let attributed = NSAttributedString(
            string: message,
            attributes: [.font: font, .foregroundColor: Ink.primary])
        let measured = attributed.boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        // Tight to the measured glyphs: the earlier +16/+24 padding left a
        // visible empty band under the second line.
        let textHeight = ceil(measured.height) + 2
        let height = textHeight + 20

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let text = NSTextField(frame: NSRect(x: inset, y: 10, width: textWidth, height: textHeight))
        text.isEditable = false
        text.isSelectable = false
        text.isBordered = false
        text.drawsBackground = false
        text.attributedStringValue = attributed
        text.lineBreakMode = .byWordWrapping
        text.maximumNumberOfLines = 0
        container.addSubview(text)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.appearance = NSAppearance(named: AppTheme.current.appearance)
        popover.delegate = self
        popover.contentSize = NSSize(width: width, height: height)
        let controller = NSViewController()
        controller.view = container
        popover.contentViewController = controller

        activePopover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    /// One-line description under the Theme picker for the selected mode.
    func themeDescription(_ mode: ThemeMode) -> String {
        switch mode {
        case .auto: return "Auto — uses the colours of your Mac's wallpaper"
        case .light: return "Light — pale sage surfaces with deep green accents"
        case .dark: return "Dark — deep green surfaces with lime accents"
        }
    }

    /// Palette changes rebuild the window because the custom surfaces draw
    /// from resolved colours rather than dynamic system ones. Rebuilding also
    /// keeps every card, chip, and the sidebar on the same palette.
    @objc func changeTheme(_ sender: ThemePicker) {
        switch sender.mode {
        case .auto:
            enableWallpaperTheme()
        case .light, .dark:
            wallpaperThemeEnabled = false
            stopWallpaperThemeTracking()
            if let theme = sender.mode.theme {
                applyTheme(theme, reason: "theme picker")
            }
        }
    }

    /// Turns Auto on. Ordinary wallpaper files can be measured without any
    /// permission; a picture inside another app's container (wallpaper apps)
    /// cannot be opened, so that case asks for Screen Recording once.
    func enableWallpaperTheme() {
        if let seed = WallpaperTheme.readableSeed() {
            wallpaperThemeEnabled = true
            startWallpaperThemeTracking()
            rememberWallpaperSeed(seed, for: WallpaperTheme.fileIdentity())
            applyWallpaperPalette(seed, reason: "wallpaper file")
            return
        }
        guard #available(macOS 14.0, *) else {
            showThemedMessage(
                title: "This wallpaper can't be sampled",
                message: "The picture lives inside another app, and this version of macOS can't measure it. Choose Light or Dark instead.",
                icon: "exclamationmark.triangle")
            rebuildSettingsPreservingScroll()
            return
        }
        guard !CGPreflightScreenCaptureAccess() else {
            wallpaperThemeEnabled = true
            startWallpaperThemeTracking()
            refreshWallpaperTheme(force: true)
            return
        }
        let accepted = confirmThemed(
            title: "Match your wallpaper?",
            message: "This wallpaper lives inside another app, so EdgePilot needs a small, low-resolution sample of the desktop picture to colour the app to match it. macOS asks for Screen Recording permission for that. The sample is only measured on this Mac. If the permission is off, EdgePilot opens the setting — turn on EdgePilot, then quit and reopen it.",
            confirmTitle: "Continue", icon: "photo")
        guard accepted else {
            // Put the picker back on the palette that is actually in use.
            rebuildSettingsPreservingScroll()
            return
        }
        wallpaperThemeEnabled = true
        startWallpaperThemeTracking()
        // The system alert's affirmative button opens System Settings instead
        // of granting here, and after a denial the alert does not appear
        // again. Open the exact pane so Auto always has a way forward; the
        // sample resolves after the grant and a relaunch.
        if CGRequestScreenCaptureAccess() {
            refreshWallpaperTheme(force: true)
        } else {
            Log.lifecycle("Screen Recording off; opening the Screen Recording pane")
            openScreenRecordingSettings()
        }
    }

    /// The Appearance card's warning row and the Auto flow share this check:
    /// Auto is on, the picture lives inside another app, and Screen Recording
    /// has not been granted yet.
    func wallpaperPermissionNeeded() -> Bool {
        guard wallpaperThemeEnabled else { return false }
        if #available(macOS 14.0, *) {
            return !CGPreflightScreenCaptureAccess() && !WallpaperTheme.hasReadableFile()
        }
        return false
    }

    @objc func openWallpaperSettings() {
        openScreenRecordingSettings()
    }

    func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        else { return }
        NSWorkspace.shared.open(url)
    }

    func applyTheme(_ theme: AppTheme, reason: String) {
        guard theme != AppTheme.current || Ink.wallpaper != nil || pendingPalette != nil else { return }
        // Manual Light or Dark restores the fixed Sage palette. Deferred
        // like a wallpaper palette: Ink/AppTheme change only once the
        // rebuild actually runs, so a held-back rebuild cannot leave the
        // window half old palette, half new.
        pendingPalette = .fixed(theme)
        lastWallpaperSeed = nil
        rebuildWindowForPalette(
            note: "Theme changed to \(theme.rawValue) (\(reason))")
    }

    /// Generates and applies the full palette from the sampled wallpaper.
    func applyWallpaperPalette(_ seed: WallpaperPaletteSeed, reason: String,
                               persistForLaunch: Bool = true) {
        if inkWallpaperMatches(seed) && !windowPaletteStale { return }
        lastWallpaperSeed = seed
        pendingPalette = .wallpaper(seed, persistForLaunch: persistForLaunch)
        rebuildWindowForPalette(
            note: "Wallpaper palette h \(String(format: "%.2f/%.2f", seed.surfaceHue, seed.accentHue)) "
                + "s \(String(format: "%.2f/%.2f", seed.surfaceSaturation, seed.accentSaturation)) "
                + "\(seed.isDark ? "dark" : "light") (\(reason))")
    }

    func inkWallpaperMatches(_ seed: WallpaperPaletteSeed) -> Bool {
        Ink.wallpaper != nil
            && lastWallpaperSeed?.matches(seed) == true
            && AppTheme.current.isDark == seed.isDark
    }

    /// Seed to reuse without capturing, if any. Per-Space mode must not
    /// reuse the file-identity cache: the desktop picture file is the
    /// same on every Space (and a live wallpaper such as VinylPod does
    /// not change the file at all), so an identity hit would replay
    /// another Space's palette forever and never sample this Space.
    func reusableWallpaperSeed(spaceID: UInt64, identity: String?,
                               hasFullDisplayOverlay: Bool? = nil) -> WallpaperPaletteSeed? {
        guard let identity else { return nil }
        let overlayShowing = hasFullDisplayOverlay ?? WallpaperTheme.hasFullDisplayOverlay()
        // While a live-wallpaper overlay is showing there is no reuse at
        // all, in either mode: every tick re-samples, so a track change
        // lands within one tick instead of replaying a seed even though
        // the desktop-image file never changes.
        if overlayShowing { return nil }
        // This Space's own sampled seed always wins, in both modes: it is
        // the only entry that can describe a live wallpaper with no file.
        // In per-Space mode it expires quickly, though: there the timer
        // is expected to re-sample on cadence (a playing track changes
        // a live wallpaper's colours with no file change to notice).
        if let seed = wallpaperSeedBySpace[spaceID],
           WallpaperTheme.identityMatches(lastSampleFileBySpace[spaceID], identity) {
            if wallpapersPerSpace {
                guard let sampledAt = lastWallpaperSampleDateBySpace[spaceID],
                      Date().timeIntervalSince(sampledAt) < 15 else { return nil }
            }
            return seed
        }
        // No seed for this Space yet: per-Space mode samples it now. A
        // full-display overlay (live wallpaper) also needs a Space-local
        // sample in event-only mode; its image differs despite the shared
        // desktop-image file identity.
        guard WallpaperTheme.shouldReuseSharedSeed(
            wallpapersPerSpace: wallpapersPerSpace,
            hasFullDisplayOverlay: overlayShowing)
        else { return nil }
        guard let seed = cachedWallpaperSeed(for: identity),
              WallpaperRefreshPolicy.shouldReuseSharedCachedSeed(
                  matchesCurrentPalette: lastWallpaperSeed?.matches(seed) ?? false)
        else { return nil }
        return seed
    }

    func cachedWallpaperSeed(for identity: String) -> WallpaperPaletteSeed? {
        if let exact = wallpaperSeedCache.first(where: { $0.identity == identity }) {
            return exact.seed
        }
        return wallpaperSeedCache.first {
            WallpaperTheme.identityMatches($0.identity, identity)
        }?.seed
    }

    func rememberWallpaperSeed(_ seed: WallpaperPaletteSeed, for identity: String?) {
        guard let identity else { return }
        wallpaperSeedCache.removeAll {
            WallpaperTheme.identityMatches($0.identity, identity)
        }
        wallpaperSeedCache.insert(CachedWallpaperSeed(identity: identity, seed: seed), at: 0)
        if wallpaperSeedCache.count > Self.wallpaperSeedCacheLimit {
            wallpaperSeedCache.removeLast(wallpaperSeedCache.count - Self.wallpaperSeedCacheLimit)
        }
        if let data = try? JSONEncoder().encode(wallpaperSeedCache) {
            UserDefaults.standard.set(data, forKey: Self.wallpaperSeedCacheKey)
        }
    }

    /// Drops any persisted seed for an identity whose fresh sample merely
    /// matched the palette already on screen. That sample may be a crossfade
    /// blend or this window leaking into the capture, so mapping the current
    /// seed onto the new identity would poison the shared cache: later
    /// launches would replay the previous picture's palette for this picture
    /// forever without sampling. The in-memory identity still stops
    /// re-captures for the rest of this run.
    func forgetWallpaperSeed(for identity: String) {
        let kept = wallpaperSeedCache.filter {
            !WallpaperTheme.identityMatches($0.identity, identity)
        }
        guard kept.count != wallpaperSeedCache.count else { return }
        wallpaperSeedCache = kept
        if let data = try? JSONEncoder().encode(wallpaperSeedCache) {
            UserDefaults.standard.set(data, forKey: Self.wallpaperSeedCacheKey)
        }
    }

    func rebuildWindowForPalette(note: String, retryAttempt: Int = 0) {
        // Activation can arrive (inside the crash-restore prompt) before
        // applicationDidFinishLaunching has built the window; the launch
        // path applies the palette again once the window exists.
        guard window != nil, content != nil else { return }
        // A closed window can be rebuilt in the background so its first
        // visible frame uses the latest palette. A hidden app, Mission Control,
        // or a visible window on another Space still defers the rebuild.
        guard !SpaceChangePolicy.shouldDeferPaletteRebuild(
            isApplicationHidden: NSApp.isHidden,
            isWindowVisible: window.isVisible,
            isOnActiveSpace: window.isOnActiveSpace,
            isMissionControlPresenting: missionControlPresenting()) else {
            windowPaletteStale = true
            scheduleDeferredPaletteRetry(attempt: retryAttempt)
            return
        }
        windowPaletteStale = false
        // The rebuild is really happening now: commit the pending palette
        // to the global tokens. Before this point a deferred apply left
        // Ink/AppTheme untouched, matching the views still on screen.
        if let pending = pendingPalette {
            pendingPalette = nil
            switch pending {
            case .wallpaper(let seed, let persistForLaunch):
                Ink.wallpaper = seed.palette
                // Only a desktop picture can seed the next launch globally;
                // a live-wallpaper overlay is Space-specific even when its
                // backing wallpaper URL is shared with other Desktops.
                if persistForLaunch { seed.save() }
                AppTheme.current = seed.isDark ? .dark : .light
            case .fixed(let theme):
                Ink.wallpaper = nil
                AppTheme.current = theme
            }
        }
        // Use the full window frame, not contentLayoutRect: the latter excludes
        // the titlebar, so restoring it shaved 28 pt off the bottom on every
        // switch.
        let frame = window.frame
        // Rebuilding the window replaces the page's scroll view, which would
        // otherwise jump back to the top. Keep the reader where they were.
        let scrollOrigin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        // Snapshot cross-dissolve instead of fading through blank: capture
        // the old content, rebuild underneath it, fade the snapshot out.
        // Right after a Space switch the window has only just appeared, so
        // cross-fading there looks like the window disappearing; snap in
        // that case instead (and always under Reduce Motion). Capture before
        // touching appearances: changing NSApp/window appearance can restyle
        // system-drawn parts of the old content immediately.
        let justSwitchedSpace = Date().timeIntervalSince(lastSpaceChange) < 0.8
        let wasKey = window.isKeyWindow
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || justSwitchedSpace
        // Consume the picker's previous choice before the old page goes away:
        // the rebuilt picker holds its highlight there until the fade ends.
        let slideFrom = themePicker?.consumePreviousMode()
        paletteGeneration += 1
        let generation = paletteGeneration
        paletteSnapshotView?.removeFromSuperview()
        paletteSnapshotView = nil
        var snapshotImage: NSImage?
        if !reduceMotion,
           let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: rep)
            let image = NSImage(size: rep.size)
            image.addRepresentation(rep)
            snapshotImage = image
        }
        Log.lifecycle(note)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.levelHUD.applyTheme()
            self.inputHUD.applyTheme()
            self.liveStrokeHUD.applyTheme()
            AppIcon.apply()
            self.updateDropdownTint()
            self.pendingThemePickerSlideFrom = slideFrom
            self.buildWindow()
            self.pendingThemePickerSlideFrom = nil
            // Replacing the content view can drop key status, which on an
            // active app hands the front slot to another window. The window
            // was frontmost before the rebuild; keep it there. Only if it is
            // still meant to be on screen: hiding or closing it during the
            // async rebuild must not order it back in.
            if wasKey, NSApp.isActive, !self.window.isKeyWindow,
               SpaceChangePolicy.shouldOrderMainWindow(
                   isApplicationHidden: NSApp.isHidden,
                   isWindowVisible: self.window.isVisible,
                   isMiniaturized: self.window.isMiniaturized) {
                self.window.makeKeyAndOrderFront(nil)
            }
            // Restoring the same frame is enough; only resize when the
            // rebuild actually changed it. Touching the frame of a window
            // that is behind another app can raise it mid-swipe.
            if self.window.frame != frame {
                self.window.setFrame(frame, display: true)
            }
            self.restoreScroll(scrollOrigin)
            // Rebuilding content can disturb WindowServer stacking after the
            // Space-transition demote poll has already ended. If another app
            // is frontmost, repair ordering immediately and watch briefly for
            // a late server-side raise.
            if self.window.isVisible,
               SpaceChangePolicy.shouldDemoteMovedWindow(isApplicationActive: NSApp.isActive,
                                                        isWindowKey: wasKey) {
                _ = self.demoteWindowIfRaisedBehindActiveApp()
                self.beginDemotePoll()
            }
            var overlay: NSImageView?
            if !reduceMotion, let snapshotImage {
                let view = NSImageView(image: snapshotImage)
                view.imageScaling = .scaleNone
                view.wantsLayer = true
                view.frame = self.content.bounds
                view.autoresizingMask = [.width, .height]
                self.content.addSubview(view)
                self.paletteSnapshotView = view
                overlay = view
            }
            // Change the appearance only after the old page has been replaced
            // and covered by its snapshot. Applying it while the old page is
            // still on screen makes its text and buttons re-render instantly,
            // producing a flicker before the crossfade begins.
            let appearance = NSAppearance(named: AppTheme.current.appearance)
            if NSApp.appearance?.name != appearance?.name { NSApp.appearance = appearance }
            if self.window.appearance?.name != appearance?.name { self.window.appearance = appearance }
            if let overlay {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.26
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    overlay.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        // Always take this snapshot off screen, even when a
                        // newer rebuild superseded it: the generation guard
                        // below owns only the slide, never the cleanup.
                        overlay.removeFromSuperview()
                        if self.paletteSnapshotView === overlay {
                            self.paletteSnapshotView = nil
                        }
                        guard self.paletteGeneration == generation else { return }
                        if let slideFrom {
                            self.themePicker?.animateHighlight(from: slideFrom)
                        }
                    }
                })
            } else if let slideFrom {
                self.themePicker?.animateHighlight(from: slideFrom)
            }
            self.scrollRestoreGeneration += 1
            let restoreGeneration = self.scrollRestoreGeneration
            let restoredPage = self.selectedPage
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self,
                      self.scrollRestoreGeneration == restoreGeneration,
                      self.selectedPage == restoredPage else { return }
                self.restoreScroll(scrollOrigin)
            }
        }
    }

    /// Retries a deferred palette rebuild until the transition that caused
    /// the deferral settles. Without this, a palette applied during a
    /// full-screen exit (Mission Control still presenting / window not yet
    /// on the active Space) stayed stale indefinitely: activation already
    /// happened inside the transition, and no later event reliably
    /// re-applies it. Bounded to ~20 s; the stale flag still applies the
    /// palette on the next activation/unhide after that.
    private func scheduleDeferredPaletteRetry(attempt: Int) {
        guard attempt < 40 else { return }
        paletteRetryGeneration += 1
        let token = paletteRetryGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.paletteRetryGeneration == token,
                  self.pendingPalette != nil || self.windowPaletteStale else { return }
            self.rebuildWindowForPalette(
                note: "Wallpaper palette applied after transition settles",
                retryAttempt: attempt + 1)
        }
    }

    /// Sampling is allowed on a normal desktop Space, and also on a
    /// non-desktop (fullscreen-type) Space when a live-wallpaper overlay
    /// window is what's showing — there the overlay *is* the picture, so
    /// the capture (which excepts full-display overlays) sees it fine.
    func spaceAllowsWallpaperSampling() -> Bool {
        SpaceChangePolicy.shouldFollowActiveSpace(
            activeSpaceIsNotDesktop: WallpaperTheme.activeSpaceIsNotDesktop(),
            hasFullDisplayOverlay: WallpaperTheme.hasFullDisplayOverlay())
    }

    /// Samples the desktop picture and applies the generated palette. Called
    /// on launch, on wallpaper changes, after wake, and when EdgePilot becomes
    /// active (which is also how the app picks up a Screen Recording grant).
    func refreshWallpaperTheme(force: Bool = false, onlyIfChanged: Bool = false,
                               settleConfirm: Bool = false, afterWake: Bool = false) {
        guard wallpaperThemeEnabled, !showingWelcome, themedDialogPanel == nil else {
            if force || afterWake { wallpaperWakeState.markPending() }
            return
        }
        // A dark wake runs with the display off, and the lock screen hides
        // the desktop picture. Capturing there returns nil or a bad sample
        // and can consume the wake trigger; remember it and wait for the
        // display to wake and the screen to unlock.
        if WallpaperRefreshPolicy.shouldDeferCapture(displayAsleep: WallpaperTheme.displayIsAsleep(),
                                                     screenLocked: screenIsLocked) {
            if force || afterWake { wallpaperWakeState.markPending() }
            return
        }
        guard !wallpaperThemeCheckInFlight else {
            if afterWake { wallpaperWakeState.markPending() }
            return
        }
        // A full-screen app's Space has no wallpaper window for ScreenCaptureKit
        // to see, so it returns the app itself. That is what repainted the UI
        // black/white 1–2 s after the Input banner appeared (and after leaving
        // full screen). Keep the last desktop palette and sample again when a
        // normal desktop Space is active.
        let spaceAllowsSampling = spaceAllowsWallpaperSampling()
        guard spaceAllowsSampling else {
            if WallpaperRefreshPolicy.shouldQueuePendingCapture(
                force: force, afterWake: afterWake, spaceAllowsSampling: spaceAllowsSampling) {
                wallpaperWakeState.markPending()
            }
            return
        }
        // Capturing/rebuilding during Mission Control stalls this window's
        // thumbnail surface; defer (the stale path applies it afterwards).
        guard !missionControlPresenting() else {
            windowPaletteStale = true
            if afterWake { wallpaperWakeState.markPending() }
            return
        }
        // Event-only mode (one picture everywhere): activation/wake checks
        // first compare this Space's sampled file identity, so bringing
        // EdgePilot forward does not capture again for the same picture.
        // Live-wallpaper overlays are the exception: their pixels change
        // with no change to the underlying desktop-image file.
        let sampleSpaceID = WallpaperTheme.activeSpaceID()
        let sampleFileIdentity = WallpaperTheme.fileIdentity()
        let sampleHasFullDisplayOverlay = WallpaperTheme.hasFullDisplayOverlay()
        if WallpaperRefreshPolicy.shouldSkipForUnchangedIdentity(
            onlyIfChanged: onlyIfChanged,
            hasFullDisplayOverlay: sampleHasFullDisplayOverlay,
            identityMatches: WallpaperTheme.identityMatches(
                lastSampleFileBySpace[sampleSpaceID], sampleFileIdentity)) {
            return
        }
        if !WallpaperRefreshPolicy.shouldBypassSeedCache(
            afterWake: afterWake, hasFullDisplayOverlay: sampleHasFullDisplayOverlay),
           let reusable = reusableWallpaperSeed(spaceID: sampleSpaceID,
                                                identity: sampleFileIdentity,
                                                hasFullDisplayOverlay: sampleHasFullDisplayOverlay) {
            lastSampleFileBySpace[sampleSpaceID] = sampleFileIdentity
            wallpaperSeedBySpace[sampleSpaceID] = reusable
            lastWallpaperThemeCheck = Date()
            applyWallpaperPalette(reusable,
                                  reason: wallpapersPerSpace ? "Space palette" : "cached wallpaper",
                                  persistForLaunch: !sampleHasFullDisplayOverlay)
            return
        }
        let now = Date()
        // The per-Space sampler fires every 10 s; a 12 s throttle skipped
        // every other tick, so "re-samples every 10 s" actually took 20 s.
        if !force, now.timeIntervalSince(lastWallpaperThemeCheck) < 8 { return }
        lastWallpaperThemeCheck = now
        wallpaperThemeCheckInFlight = true
        wallpaperRefreshGeneration += 1
        let generation = wallpaperRefreshGeneration
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.finishWallpaperCapture() }
            var seed = await WallpaperTheme.sample()
            // A picture change crossfades over ~1 s: a sample taken in the
            // first moments blends old and new pictures (verified: a blend
            // seed then stuck via identity gating). When the trigger knows
            // the picture just changed, wait for it to settle and re-sample.
            // Pending post-transition captures (full-screen exit, wake,
            // unlock) settle-wait too: sampling inside the exit animation
            // captures a transition frame that can match the current
            // palette by hue and store the new identity, after which no
            // trigger ever re-samples the settled desktop.
            if settleConfirm || afterWake {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                // The guards were checked at entry, but a Space switch or
                // Mission Control can begin during the wait; sampling
                // then captures the transition (own window included).
                // Abort instead: no identity is stored, so the watcher
                // or next activation re-samples from a settled desktop.
                if !self.spaceAllowsWallpaperSampling() || self.missionControlPresenting() {
                    seed = nil
                } else if let confirmed = await WallpaperTheme.sample() {
                    seed = confirmed
                }
            } else if force, let sample = seed,
               sample.luminance < 0.08
                   || ((lastWallpaperSeed?.surfaceSaturation ?? 0) > 0.10
                       && sample.surfaceSaturation <= 0.06) {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if self.spaceAllowsWallpaperSampling(), !self.missionControlPresenting() {
                    seed = await WallpaperTheme.sample()
                }
            }
            guard self.wallpaperThemeEnabled,
                  self.themedDialogPanel == nil, !self.showingWelcome else { return }
            // The user may have switched Spaces (or a newer sample may have
            // started) while this capture was running. Applying a seed
            // sampled on another Space paints that Space's palette over
            // this one's; drop it and let the watcher/timer re-sample here.
            guard generation == self.wallpaperRefreshGeneration,
                  WallpaperTheme.activeSpaceID() == sampleSpaceID else {
                Log.lifecycle("Wallpaper theme: sample discarded (superseded or Space changed)")
                return
            }
            guard let seed else {
                if afterWake, self.wallpaperWakeState.consumeRetry() {
                    let attempt = WallpaperWakeState.maxRetries
                        - self.wallpaperWakeState.retriesRemaining
                    let delay = attempt == 1 ? 0.7 : 1.5
                    Log.lifecycle("Wallpaper theme: capture not ready after wake; retry \(attempt)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.wallpaperThemeEnabled else { return }
                        self.wallpaperWakeState.markPending()
                        self.attemptPendingWakeCapture()
                    }
                } else if force {
                    let permission = CGPreflightScreenCaptureAccess() ? "on" : "off"
                    Log.lifecycle("Wallpaper theme: no sample (Screen Recording \(permission))")
                }
                return
            }
            Log.lifecycle("Wallpaper theme: sampled h \(String(format: "%.2f/%.2f", seed.surfaceHue, seed.accentHue)) for Space \(sampleSpaceID), overlay \(sampleHasFullDisplayOverlay)")
            // A near-black overlay sample is a screen blackout (cleaning
            // mode and similar), not a picture to match. Ignore it entirely:
            // keep the current palette and store nothing, so the theme
            // never turns black-and-white while the blackout is up. The
            // watcher's overlay-end transition re-resolves afterwards.
            if WallpaperRefreshPolicy.isBlackoutOverlaySample(
                hasFullDisplayOverlay: sampleHasFullDisplayOverlay,
                luminance: seed.luminance) {
                Log.lifecycle("Wallpaper theme: ignored near-black overlay sample (possible screen blackout), kept current palette")
                return
            }
            // A sample matching the palette already on screen is either
            // the same picture re-sampled or EdgePilot's own window
            // leaking into the capture mid-transition (its colours are
            // by definition the current palette). Discard it: keep the
            // current palette and saved seed, but remember the picture
            // identity in memory so triggers do not capture in a loop.
            // A genuine new picture with colours this close looks the
            // same either way.
            if let current = lastWallpaperSeed, seed.matches(current) {
                if let sampleFileIdentity {
                    lastSampleFileBySpace[sampleSpaceID] = sampleFileIdentity
                    lastWallpaperSampleDateBySpace[sampleSpaceID] = Date()
                    if !sampleHasFullDisplayOverlay {
                        // In memory only: persisting current-seed-for-this-
                        // identity would replay this palette for the picture
                        // on every later launch (see forgetWallpaperSeed).
                        forgetWallpaperSeed(for: sampleFileIdentity)
                    }
                }
                if WallpaperRefreshPolicy.shouldStoreSpaceSeed(
                    hasFullDisplayOverlay: sampleHasFullDisplayOverlay,
                    luminance: current.luminance) {
                    wallpaperSeedBySpace[sampleSpaceID] = current
                }
                if afterWake { self.wallpaperWakeState.markCaptureSucceeded() }
                Log.lifecycle("Wallpaper theme: sample matches current palette, kept")
                return
            }
            if let sampleFileIdentity {
                lastSampleFileBySpace[sampleSpaceID] = sampleFileIdentity
                lastWallpaperSampleDateBySpace[sampleSpaceID] = Date()
                if !sampleHasFullDisplayOverlay {
                    UserDefaults.standard.set(sampleFileIdentity,
                                              forKey: Self.wallpaperSampleIdentityKey)
                    rememberWallpaperSeed(seed, for: sampleFileIdentity)
                }
            }
            if WallpaperRefreshPolicy.shouldStoreSpaceSeed(
                hasFullDisplayOverlay: sampleHasFullDisplayOverlay,
                luminance: seed.luminance) {
                wallpaperSeedBySpace[sampleSpaceID] = seed
            }
            lastWallpaperSamplePermission = CGPreflightScreenCaptureAccess()
            if afterWake { self.wallpaperWakeState.markCaptureSucceeded() }
            // A failed sample keeps the last generated palette on screen.
            self.applyWallpaperPalette(seed, reason: "wallpaper",
                                       persistForLaunch: !sampleHasFullDisplayOverlay)
            if settleConfirm {
                // A change noticed while Mission Control is open samples
                // the overview (blurred desktop, window thumbnails), not
                // the picture itself — and storing that identity would
                // block correction until the next change. Re-check once
                // more shortly after, unless a newer sample superseded us.
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                    guard let self, self.wallpaperRefreshGeneration == generation else { return }
                    self.refreshWallpaperTheme(force: true)
                }
            }
        }
    }

    /// Clears the in-flight flag and immediately services a wake/unlock that
    /// arrived while the previous capture was still running.
    func finishWallpaperCapture() {
        wallpaperThemeCheckInFlight = false
        guard wallpaperWakeState.pendingFreshCapture, wallpaperThemeEnabled else { return }
        DispatchQueue.main.async { [weak self] in
            self?.attemptPendingWakeCapture()
        }
    }

    /// Starts the fresh post-wake capture once the display is awake and the
    /// screen is unlocked. Dark wakes and lock-screen notifications only
    /// leave `pendingFreshCapture` set; they must not consume a capture.
    func attemptPendingWakeCapture(attempt: Int = 0) {
        guard wallpaperThemeEnabled, wallpaperWakeState.pendingFreshCapture else { return }
        let displayAsleep = WallpaperTheme.displayIsAsleep()
        if WallpaperRefreshPolicy.shouldDeferCapture(displayAsleep: displayAsleep,
                                                     screenLocked: screenIsLocked) {
            // While locked, the unlock notification will call us again. If
            // only the display flag is lagging right after display wake,
            // re-check briefly before relying on another notification.
            if displayAsleep, !screenIsLocked, attempt < 6 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    self?.attemptPendingWakeCapture(attempt: attempt + 1)
                }
            }
            return
        }
        // A full-screen Space has no desktop picture to sample; leave the
        // request pending until a Space change, unlock, or activation calls
        // us back on a normal desktop.
        guard spaceAllowsWallpaperSampling() else { return }
        guard !showingWelcome, themedDialogPanel == nil else { return }
        guard !wallpaperThemeCheckInFlight, !missionControlPresenting() else {
            guard attempt < 6 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.attemptPendingWakeCapture(attempt: attempt + 1)
            }
            return
        }
        guard wallpaperWakeState.takePendingCapture(displayAsleep: displayAsleep,
                                                    screenLocked: screenIsLocked) else { return }
        lastWallpaperThemeCheck = .distantPast
        Log.lifecycle("Wallpaper theme: sampling pending fresh capture")
        refreshWallpaperTheme(force: true, afterWake: true)
    }

    /// Waits until the Space transition and any prior capture have settled,
    /// then applies that Space's cached seed or samples it. This runs even if
    /// EdgePilot is hidden; palette rebuilding remains deferred until unhide.
    func refreshWallpaperThemeForSettledSpace(generation: Int, attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self,
                  self.spaceChangeGeneration == generation,
                  self.wallpaperThemeEnabled else { return }
            let paletteReady = SpaceChangePolicy.shouldApplyPalette(
                isWindowVisible: self.window.isVisible,
                isOnActiveSpace: self.window.isOnActiveSpace)
            guard !self.missionControlPresenting(), !self.wallpaperThemeCheckInFlight,
                  paletteReady else {
                guard attempt < 20 else {
                    Log.lifecycle("Space theme deferred: window/desktop did not settle")
                    return
                }
                self.refreshWallpaperThemeForSettledSpace(generation: generation,
                                                          attempt: attempt + 1)
                return
            }
            if self.wallpaperWakeState.pendingFreshCapture,
               self.spaceAllowsWallpaperSampling() {
                self.attemptPendingWakeCapture()
                return
            }
            let spaceID = WallpaperTheme.activeSpaceID()
            guard spaceID != 0 else { return }
            let identity = WallpaperTheme.fileIdentity()
            let overlayShowing = WallpaperTheme.hasFullDisplayOverlay()
            self.lastWallpaperIdentitySpace = spaceID
            if let cached = self.wallpaperSeedBySpace[spaceID],
               identity == nil || WallpaperTheme.identityMatches(self.lastSampleFileBySpace[spaceID], identity) {
                self.applyWallpaperPalette(cached, reason: "Space palette",
                                           persistForLaunch: !overlayShowing)
                return
            }
            self.refreshWallpaperTheme(force: true)
        }
    }

    func startWallpaperThemeTracking() {
        // Change detection is separate from sampling: a stat-only watcher
        // (no capture, no Screen Recording dot) notices a new picture file
        // within seconds and triggers one sample. The distributed
        // notification above is not delivered on this macOS (verified by
        // changing the picture and seeing no callback), so the watcher is
        // what makes changes appear promptly in event-only mode.
        startWallpaperIdentityWatcher()
        // Single-picture setups sample only on events (launch, activation,
        // wake, wallpaper change); the capture timer exists solely to catch
        // per-Space wallpapers, which post no notification.
        guard wallpapersPerSpace, wallpaperThemeTimer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshWallpaperTheme() }
        }
        RunLoop.main.add(timer, forMode: .common)
        wallpaperThemeTimer = timer
    }

    func stopWallpaperThemeTracking() {
        stopWallpaperCaptureTimer()
        wallpaperIdentityTimer?.invalidate()
        wallpaperIdentityTimer = nil
        if let wallpaperTimerActivity {
            ProcessInfo.processInfo.endActivity(wallpaperTimerActivity)
            self.wallpaperTimerActivity = nil
        }
    }

    /// Stops only the periodic capture timer; the stat-only identity
    /// watcher keeps running so genuine changes still appear promptly.
    func stopWallpaperCaptureTimer() {
        wallpaperThemeTimer?.invalidate()
        wallpaperThemeTimer = nil
    }

    func startWallpaperIdentityWatcher() {
        guard wallpaperIdentityTimer == nil else { return }
        let timer = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkWallpaperIdentityChanged() }
        }
        RunLoop.main.add(timer, forMode: .common)
        wallpaperIdentityTimer = timer
        // Same App Nap protection as the hotkey poll timer: without it the
        // 4 s watcher and 10 s sampler are throttled to about once a
        // minute whenever the window is occluded on another Space.
        if wallpaperTimerActivity == nil {
            wallpaperTimerActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Sampling the desktop picture for the Auto theme")
        }
    }

    func checkWallpaperIdentityChanged() {
        moveWindowToActiveSpaceIfNeeded()
        // A sample already in flight will store this Space's identity; a
        // second capture here would only race it.
        guard wallpaperThemeEnabled, !wallpaperThemeCheckInFlight else { return }
        let fileIdentity = WallpaperTheme.fileIdentity()
        let overlayShowing = WallpaperTheme.hasFullDisplayOverlay()
        guard fileIdentity != nil || overlayShowing else { return }
        let spaceID = WallpaperTheme.activeSpaceID()
        // A Space switch presents a static picture, so only an in-place
        // picture edit (same Space across ticks) needs the settle wait that
        // avoids sampling a crossfade blend.
        let spaceChanged = lastWallpaperIdentitySpace != spaceID
        lastWallpaperIdentitySpace = spaceID
        let overlayEnded = lastOverlayShowing && !overlayShowing
        lastOverlayShowing = overlayShowing
        if spaceChanged {
            Log.lifecycle("Wallpaper watcher detected Space \(spaceID) change while hidden \(NSApp.isHidden)")
            if !overlayShowing,
               let cached = wallpaperSeedBySpace[spaceID],
               WallpaperTheme.identityMatches(lastSampleFileBySpace[spaceID], fileIdentity) {
                applyWallpaperPalette(cached, reason: "Space palette",
                                      persistForLaunch: true)
            } else {
                refreshWallpaperTheme(force: true)
            }
            return
        }
        if overlayEnded {
            // A temporary full-display overlay just ended (screen-cleaning
            // blackout, live wallpaper quit). The desktop identity looks
            // unchanged and the palette on screen may be the overlay's, so
            // re-resolve once against the real desktop instead of waiting
            // for the next picture change that may never re-trigger.
            refreshWallpaperTheme(force: true)
            return
        }
        let identityMatches = WallpaperTheme.identityMatches(
            lastSampleFileBySpace[spaceID], fileIdentity)
        if !identityMatches {
            refreshWallpaperTheme(force: true, settleConfirm: true)
        } else if overlayShowing {
            // A live wallpaper changes pixels while its backing file stays
            // identical; keep sampling on the watcher cadence (throttled by
            // refreshWallpaperTheme) instead of letting identity hide it.
            refreshWallpaperTheme()
        }
    }
}
