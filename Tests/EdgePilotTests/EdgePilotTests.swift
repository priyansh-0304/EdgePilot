import AppKit
import Carbon.HIToolbox
import Testing
@testable import EdgePilot

@MainActor
private final class ThemePickerActionRecorder: NSObject {
    var modes: [ThemeMode] = []

    @objc func record(_ sender: ThemePicker) {
        modes.append(sender.mode)
    }
}

@Suite("EdgePilot model and shortcut tests")
struct EdgePilotTests {
    @Test func edgeActionAvailability() {
        for edge in Edge.allCases {
            #expect(EdgeAction.brightness.isAvailable(on: edge))
            #expect(EdgeAction.off.isAvailable(on: edge))
        }
        #expect(EdgeAction.appSwitcher.isAvailable(on: .top))
        #expect(EdgeAction.appSwitcher.isAvailable(on: .bottom))
        #expect(!EdgeAction.appSwitcher.isAvailable(on: .left))
        #expect(!EdgeAction.appSwitcher.isAvailable(on: .right))

        let secondaryOnly: [EdgeAction] = [.nextWindow, .previousWindow, .snippet, .emoji, .dictation]
        for action in secondaryOnly {
            #expect(action.isSecondaryOnly)
            for edge in Edge.allCases {
                #expect(!action.isAvailable(on: edge), "\(action) should not be a primary action")
            }
        }
    }

    @Test func secondaryOnlyActionsMapToSecondary() {
        #expect(EdgeAction.nextWindow.secondaryEquivalent == .nextWindow)
        #expect(EdgeAction.previousWindow.secondaryEquivalent == .previousWindow)
        #expect(EdgeAction.snippet.secondaryEquivalent == .pasteSnippet)
        #expect(EdgeAction.emoji.secondaryEquivalent == .emojiPicker)
        #expect(EdgeAction.dictation.secondaryEquivalent == .dictation)
        #expect(EdgeAction.brightness.secondaryEquivalent == nil)
        #expect(EdgeAction.off.secondaryEquivalent == nil)
    }

    @Test func secondaryDefaultsStayFixedWhenPrimaryChanges() {
        var primary: [Edge: EdgeAction] = [.top: .keyboard]
        var secondary = SecondaryEdgeAction.materializeDefaults(
            for: primary,
            existing: [:]
        )

        #expect(secondary[.top] == .keyboardToggle)
        primary[.top] = .brightness
        secondary = SecondaryEdgeAction.materializeDefaults(
            for: primary,
            existing: secondary
        )

        #expect(secondary[.top] == .keyboardToggle)
    }

    @Test func wallpaperAccentPreservesDistinctSunsetColor() {
        let samples =
            Array(repeating: WallpaperTheme.RGB(red: 0.04, green: 0.13, blue: 0.48), count: 60)
            + Array(repeating: WallpaperTheme.RGB(red: 0.92, green: 0.16, blue: 0.24), count: 15)
            + Array(repeating: WallpaperTheme.RGB(red: 0.96, green: 0.96, blue: 0.96), count: 25)

        let seed = WallpaperTheme.seed(from: samples)

        #expect(seed != nil)
        #expect(seed!.surfaceHue > 0.55 && seed!.surfaceHue < 0.70)
        #expect(seed!.accentHue > 0.90 || seed!.accentHue < 0.10)
    }

    @Test func nearBlackWallpaperFadesSaturationButVividOnBlackKeepsAccent() {
        // Faint quantisation tints on an essentially black picture must not
        // be normalised into a saturated blue/pink palette.
        let nearBlack =
            Array(repeating: WallpaperTheme.RGB(red: 0.01, green: 0.015, blue: 0.03), count: 85)
            + Array(repeating: WallpaperTheme.RGB(red: 0.05, green: 0.02, blue: 0.035), count: 15)
        let blackSeed = WallpaperTheme.seed(from: nearBlack)
        #expect(blackSeed != nil)
        #expect(blackSeed!.surfaceSaturation < 0.25)
        #expect(blackSeed!.accentSaturation < 0.25)
        #expect(blackSeed!.isDark)

        // A vivid subject on black keeps a strong accent (proportional
        // fade, no cliff).
        let vividOnBlack =
            Array(repeating: WallpaperTheme.RGB(red: 0, green: 0, blue: 0), count: 85)
            + Array(repeating: WallpaperTheme.RGB(red: 1.0, green: 0.25, blue: 0.7), count: 15)
        let vividSeed = WallpaperTheme.seed(from: vividOnBlack)
        #expect(vividSeed != nil)
        #expect(vividSeed!.accentSaturation > 0.4)

        // Ordinary bright pictures are untouched by the fade.
        let bright = Array(repeating: WallpaperTheme.RGB(red: 0.4, green: 0.62, blue: 0.86), count: 100)
        let brightSeed = WallpaperTheme.seed(from: bright)
        #expect(brightSeed != nil)
        #expect(brightSeed!.surfaceSaturation > 0.45)
    }

    @Test @MainActor func wallpaperTrackingHoldsActivityAssertionWhileRunning() {
        let app = AppDelegate()
        defer { app.stopWallpaperThemeTracking() }

        // App Nap throttles main-run-loop timers while the window is
        // occluded (another Space, another app frontmost), which turned
        // the 10 s sampling timer into ~40 s resamples. Tracking must
        // hold an activity assertion, released when tracking stops.
        app.startWallpaperIdentityWatcher()
        #expect(app.wallpaperIdentityTimer != nil)
        #expect(app.wallpaperTimerActivity != nil)

        app.stopWallpaperThemeTracking()
        #expect(app.wallpaperIdentityTimer == nil)
        #expect(app.wallpaperTimerActivity == nil)
    }

    @Test func sharedWallpaperSeedIsNotReusedForLiveOverlaySpaces() {
        #expect(WallpaperTheme.shouldReuseSharedSeed(wallpapersPerSpace: false,
                                                    hasFullDisplayOverlay: false))
        #expect(!WallpaperTheme.shouldReuseSharedSeed(wallpapersPerSpace: false,
                                                     hasFullDisplayOverlay: true))
        #expect(!WallpaperTheme.shouldReuseSharedSeed(wallpapersPerSpace: true,
                                                     hasFullDisplayOverlay: false))
    }

    @Test @MainActor func commandHidesMainWindowAndReleasesMenuBar() {
        let app = AppDelegate()
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 320, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window = window
        let wasApplicationHidden = NSApp.isHidden
        defer {
            window.orderOut(nil)
            if !wasApplicationHidden { NSApp.unhide(nil) }
        }

        window.orderFrontRegardless()
        app.hideMainWindow(nil)

        #expect(!window.isVisible)
        #expect(NSApp.isHidden)
    }

    @Test func hiddenSpaceSwitchStillRefreshesThemeWithoutMovingWindow() {
        #expect(SpaceChangePolicy.shouldRefreshTheme(isEnabled: true))
        #expect(!SpaceChangePolicy.shouldManageWindow(isApplicationHidden: true,
                                                      isVisible: true,
                                                      isMissionControlPresenting: false))
        #expect(!SpaceChangePolicy.shouldManageWindow(isApplicationHidden: false,
                                                      isVisible: false,
                                                      isMissionControlPresenting: false))
        #expect(SpaceChangePolicy.shouldOrderMainWindow(isApplicationHidden: false,
                                                        isWindowVisible: true,
                                                        isMiniaturized: false))
        #expect(!SpaceChangePolicy.shouldOrderMainWindow(isApplicationHidden: true,
                                                         isWindowVisible: true,
                                                         isMiniaturized: false))
        #expect(!SpaceChangePolicy.shouldOrderMainWindow(isApplicationHidden: false,
                                                         isWindowVisible: false,
                                                         isMiniaturized: false))
        #expect(!SpaceChangePolicy.shouldOrderMainWindow(isApplicationHidden: false,
                                                         isWindowVisible: true,
                                                         isMiniaturized: true))
        #expect(!SpaceChangePolicy.shouldApplyPalette(isWindowVisible: true, isOnActiveSpace: false))
        #expect(SpaceChangePolicy.shouldApplyPalette(isWindowVisible: false, isOnActiveSpace: false))
        #expect(!SpaceChangePolicy.shouldDeferPaletteRebuild(isApplicationHidden: false,
                                                            isWindowVisible: false,
                                                            isOnActiveSpace: false,
                                                            isMissionControlPresenting: false))
        #expect(SpaceChangePolicy.shouldDeferPaletteRebuild(isApplicationHidden: true,
                                                           isWindowVisible: false,
                                                           isOnActiveSpace: false,
                                                           isMissionControlPresenting: false))
        #expect(SpaceChangePolicy.shouldDemoteMovedWindow(isApplicationActive: false,
                                                          isWindowKey: false))
        #expect(!SpaceChangePolicy.shouldDemoteMovedWindow(isApplicationActive: true,
                                                           isWindowKey: false))
        #expect(SpaceChangePolicy.shouldSuppressMovedWindow(isApplicationActive: false,
                                                            isWindowKey: false))
        #expect(!SpaceChangePolicy.shouldSuppressMovedWindow(isApplicationActive: true,
                                                             isWindowKey: false))
        #expect(!SpaceChangePolicy.canRestoreMovedWindow(isOnActiveSpace: false,
                                                        zOrderSettled: true))
        #expect(!SpaceChangePolicy.canRestoreMovedWindow(isOnActiveSpace: true,
                                                        zOrderSettled: false))
        #expect(SpaceChangePolicy.canRestoreMovedWindow(isOnActiveSpace: true,
                                                       zOrderSettled: true))
        #expect(!SpaceChangePolicy.shouldRefreshTheme(isEnabled: false))
        #expect(SpaceChangePolicy.shouldFollowActiveSpace(activeSpaceIsNotDesktop: false,
                                                          hasFullDisplayOverlay: false))
        #expect(!SpaceChangePolicy.shouldFollowActiveSpace(activeSpaceIsNotDesktop: true,
                                                           hasFullDisplayOverlay: false))
        #expect(SpaceChangePolicy.shouldFollowActiveSpace(activeSpaceIsNotDesktop: true,
                                                          hasFullDisplayOverlay: true))
    }

    @Test func fullDisplayOverlayCoverPredicate() {
        let display = CGRect(x: 0, y: 0, width: 1470, height: 956)
        // A live-wallpaper window covering the whole display counts…
        #expect(WallpaperTheme.coversDisplay(display, displays: [display]))
        // …a maximized app window inset by the menu bar does not.
        let maximized = CGRect(x: 0, y: 33, width: 1470, height: 923)
        #expect(!WallpaperTheme.coversDisplay(maximized, displays: [display]))
        // …nor does a window covering only a second display.
        let second = CGRect(x: 1470, y: 0, width: 1920, height: 1080)
        #expect(!WallpaperTheme.coversDisplay(second, displays: [display]))
        #expect(WallpaperTheme.coversDisplay(second, displays: [display, second]))
    }

    @Test @MainActor func perSpaceRefreshReusesSpaceSeedNotIdentityCache() {
        let app = AppDelegate()
        let oldPerSpace = UserDefaults.standard.object(forKey: "edgePilotWallpapersPerSpace") as? Bool
        defer {
            if let oldPerSpace {
                UserDefaults.standard.set(oldPerSpace, forKey: "edgePilotWallpapersPerSpace")
            } else {
                UserDefaults.standard.removeObject(forKey: "edgePilotWallpapersPerSpace")
            }
        }
        let identity = "file:///same-picture.jpg|123"
        let spaceSeed = WallpaperPaletteSeed(
            surfaceHue: 0.75, surfaceSaturation: 0.52,
            accentHue: 0.61, accentSaturation: 0.55,
            isDark: true, luminance: 0.2)
        let identitySeed = WallpaperPaletteSeed(
            surfaceHue: 0.09, surfaceSaturation: 0.52,
            accentHue: 0.57, accentSaturation: 0.52,
            isDark: false, luminance: 0.6)
        app.wallpaperSeedBySpace[7] = spaceSeed
        app.lastSampleFileBySpace[7] = identity
        app.wallpaperSeedCache = [
            AppDelegate.CachedWallpaperSeed(identity: identity, seed: identitySeed)
        ]

        // Per-Space mode: reuse this Space's own seed, never the
        // file-identity cache (the picture file is shared by every Space,
        // so an identity hit would replay another Space's palette and
        // never sample this Space's actual picture).
        app.wallpapersPerSpace = true
        app.lastWallpaperSampleDateBySpace[7] = Date()
        #expect(app.reusableWallpaperSeed(spaceID: 7, identity: identity,
                                          hasFullDisplayOverlay: false)?.surfaceHue == 0.75)
        #expect(app.reusableWallpaperSeed(spaceID: 8, identity: identity,
                                          hasFullDisplayOverlay: false) == nil)

        // A stale per-Space seed expires in per-Space mode (live
        // wallpapers change with the playing track, no file change), so
        // the next timer tick re-samples instead of reusing forever.
        app.lastWallpaperSampleDateBySpace[7] = Date.distantPast
        #expect(app.reusableWallpaperSeed(spaceID: 7, identity: identity,
                                          hasFullDisplayOverlay: false) == nil)

        // While a live-wallpaper overlay is showing, even a fresh seed
        // is not reused: every tick re-samples so track changes land
        // within one tick. Without an overlay, reuse applies as above.
        app.lastWallpaperSampleDateBySpace[7] = Date()
        #expect(app.reusableWallpaperSeed(spaceID: 7, identity: identity, hasFullDisplayOverlay: true) == nil)
        #expect(app.reusableWallpaperSeed(spaceID: 7, identity: identity, hasFullDisplayOverlay: false)?.surfaceHue == 0.75)

        // Event-only mode still prefers this Space's own seed, and falls
        // back to the identity cache for Spaces never sampled — except
        // under a live-wallpaper overlay, whose pixels change despite the
        // unchanged desktop-image file.
        app.wallpapersPerSpace = false
        #expect(app.reusableWallpaperSeed(spaceID: 7, identity: identity,
                                          hasFullDisplayOverlay: false)?.surfaceHue == 0.75)
        #expect(app.reusableWallpaperSeed(spaceID: 7, identity: identity,
                                          hasFullDisplayOverlay: true) == nil)
        #expect(app.reusableWallpaperSeed(spaceID: 8, identity: identity,
                                          hasFullDisplayOverlay: false)?.surfaceHue == 0.09)
        // A live-wallpaper Space has different pixels despite sharing the
        // same desktop-image URL, so never borrow another Space's file seed.
        #expect(app.reusableWallpaperSeed(spaceID: 8, identity: identity,
                                          hasFullDisplayOverlay: true) == nil)
    }

    @Test func darkWakeAndLockDeferWallpaperCaptureUntilUnlock() {
        var state = WallpaperWakeState()
        // Dark wake while the display is still asleep: remember the wake, do
        // not try to capture.
        state.noteWake()
        let darkWake = state.takePendingCapture(displayAsleep: true, screenLocked: false)
        #expect(!darkWake)
        // Display woke but the screen is still locked (lid-open before
        // password): keep waiting instead of capturing the lock screen.
        let lockedWake = state.takePendingCapture(displayAsleep: false, screenLocked: true)
        #expect(!lockedWake)
        // Unlock: exactly one fresh sample, then quiet until the next wake.
        let unlocked = state.takePendingCapture(displayAsleep: false, screenLocked: false)
        let again = state.takePendingCapture(displayAsleep: false, screenLocked: false)
        #expect(unlocked)
        #expect(!again)
    }

    @Test func wakeCaptureRetriesBrieflyThenStops() {
        var state = WallpaperWakeState()
        state.noteWake()
        let tookPending = state.takePendingCapture(displayAsleep: false, screenLocked: false)
        #expect(tookPending)
        let firstRetry = state.consumeRetry()
        let secondRetry = state.consumeRetry()
        let noMoreRetries = state.consumeRetry()
        #expect(firstRetry)
        #expect(secondRetry)
        #expect(!noMoreRetries)

        // A successful wake sample clears the retry allowance.
        state.noteWake()
        let tookAfterNewWake = state.takePendingCapture(displayAsleep: false, screenLocked: false)
        #expect(tookAfterNewWake)
        state.markCaptureSucceeded()
        let afterSuccess = state.consumeRetry()
        #expect(!afterSuccess)
    }

    @Test func wakeCaptureStaysQueuedWhenBlockedByFullscreenSpace() {
        // A wake or explicit wallpaper refresh that lands on a full-screen
        // Space cannot sample the desktop and must stay pending for the next
        // desktop Space; ordinary periodic checks are simply dropped.
        #expect(WallpaperRefreshPolicy.shouldQueuePendingCapture(
            force: false, afterWake: true, spaceAllowsSampling: false))
        #expect(WallpaperRefreshPolicy.shouldQueuePendingCapture(
            force: true, afterWake: false, spaceAllowsSampling: false))
        #expect(!WallpaperRefreshPolicy.shouldQueuePendingCapture(
            force: false, afterWake: true, spaceAllowsSampling: true))
        #expect(!WallpaperRefreshPolicy.shouldQueuePendingCapture(
            force: false, afterWake: false, spaceAllowsSampling: false))
        #expect(!WallpaperRefreshPolicy.shouldQueuePendingCapture(
            force: true, afterWake: false, spaceAllowsSampling: true))
    }

    @Test func signedSeekTextFormatsCumulativeSeek() {
        // Unknown-duration scrub HUD shows seconds actually seeked this
        // swipe, signed, instead of a fake progress bar.
        #expect(MediaActions.signedSeekText(0) == "+0:00")
        #expect(MediaActions.signedSeekText(45) == "+0:45")
        #expect(MediaActions.signedSeekText(75) == "+1:15")
        #expect(MediaActions.signedSeekText(-20) == "-0:20")
        #expect(MediaActions.signedSeekText(-95) == "-1:35")
        #expect(MediaActions.signedSeekText(3605) == "+60:05")
    }

    @Test func mediaScrubPreviewMovesProportionallyAndBatchesSeeks() {
        var preview = MediaScrubPreview()
        // No cached position: starts mid-track. A cached position seeds the
        // slider so the HUD resumes where playback actually is.
        preview.reset(actual: nil)
        #expect(preview.fraction == 0.5)
        preview.reset(actual: 0.3)
        #expect(preview.fraction == 0.3)
        #expect(preview.sentFraction == 0.3)

        // Small moves slide the bar immediately without sending a seek.
        #expect(abs(preview.move(by: 0.02) - 0.02) < 0.0001)
        #expect(abs(preview.fraction - 0.32) < 0.0001)
        #expect(preview.takeSeekDelta() == nil)
        // Crossing the threshold sends the whole pending movement at once,
        // so a fast swipe is not truncated to a few fixed steps.
        #expect(abs(preview.move(by: 0.5) - 0.5) < 0.0001)
        let seek = preview.takeSeekDelta()
        #expect(seek != nil && abs(seek! - 0.52) < 0.0001)
        // A coarse seek (rounded up) moves the sent anchor past the slider;
        // the next seek waits for the slider to catch up.
        preview.commitSeek(applied: 0.55)
        #expect(abs(preview.sentFraction - 0.85) < 0.0001)
        #expect(preview.takeSeekDelta() == nil)

        // Clamping at the ends applies the same limit to what is sent.
        #expect(abs(preview.move(by: 1.0) - 0.18) < 0.0001)
        #expect(preview.fraction == 1)
        #expect(abs(preview.takeSeekDelta()! - 0.15) < 0.0001)
        preview.commitSeek(applied: 0.15)
        #expect(preview.move(by: 0.5) == 0)
        #expect(preview.takeSeekDelta() == nil)

        // Reversing mid-gesture sends a negative delta once it crosses too.
        #expect(abs(preview.move(by: -0.07) + 0.07) < 0.0001)
        #expect(abs(preview.takeSeekDelta()! + 0.07) < 0.0001)
        preview.commitSeek(applied: -0.07)
        #expect(preview.takeSeekDelta() == nil)
    }

    @Test func unchangedWallpaperSkipsCaptureButLiveOverlayRefreshes() {
        #expect(WallpaperRefreshPolicy.shouldDeferCapture(displayAsleep: true, screenLocked: false))
        #expect(WallpaperRefreshPolicy.shouldDeferCapture(displayAsleep: false, screenLocked: true))
        #expect(!WallpaperRefreshPolicy.shouldDeferCapture(displayAsleep: false, screenLocked: false))

        // Unchanged ordinary wallpaper: activation/periodic checks skip.
        #expect(WallpaperRefreshPolicy.shouldSkipForUnchangedIdentity(
            onlyIfChanged: true, hasFullDisplayOverlay: false, identityMatches: true))
        #expect(!WallpaperRefreshPolicy.shouldSkipForUnchangedIdentity(
            onlyIfChanged: true, hasFullDisplayOverlay: false, identityMatches: false))
        // A live-wallpaper overlay keeps changing pixels even when the file
        // identity is unchanged, so it must still be re-sampled.
        #expect(!WallpaperRefreshPolicy.shouldSkipForUnchangedIdentity(
            onlyIfChanged: true, hasFullDisplayOverlay: true, identityMatches: true))

        // Post-wake and overlay samples cannot reuse a cached seed.
        #expect(WallpaperRefreshPolicy.shouldBypassSeedCache(afterWake: true,
                                                             hasFullDisplayOverlay: false))
        #expect(WallpaperRefreshPolicy.shouldBypassSeedCache(afterWake: false,
                                                             hasFullDisplayOverlay: true))
        #expect(!WallpaperRefreshPolicy.shouldBypassSeedCache(afterWake: false,
                                                              hasFullDisplayOverlay: false))
    }

    @Test func sharedCachedSeedMatchingCurrentPaletteIsNotTrusted() {
        // A cached seed equal to the palette on screen may be a legacy entry
        // that mapped the previous picture's seed onto this identity;
        // replaying it would never sample the current picture.
        #expect(!WallpaperRefreshPolicy.shouldReuseSharedCachedSeed(
            matchesCurrentPalette: true))
        // A differing cached seed (rotating back to an earlier picture) is
        // safe to replay without capturing.
        #expect(WallpaperRefreshPolicy.shouldReuseSharedCachedSeed(
            matchesCurrentPalette: false))
    }

    @Test func nearBlackOverlaySampleIsNotStoredAsSpaceSeed() {
        // A screen-cleaning blackout is a full-display overlay whose sample
        // is near-black grey. Storing it as this Space's seed for the
        // (unchanged) desktop identity replays black forever after the
        // overlay ends, because identity checks never re-trigger.
        #expect(!WallpaperRefreshPolicy.shouldStoreSpaceSeed(
            hasFullDisplayOverlay: true, luminance: 0.0))
        #expect(!WallpaperRefreshPolicy.shouldStoreSpaceSeed(
            hasFullDisplayOverlay: true, luminance: 0.05))
        // Genuine live-wallpaper frames still store.
        #expect(WallpaperRefreshPolicy.shouldStoreSpaceSeed(
            hasFullDisplayOverlay: true, luminance: 0.4))
        // Ordinary desktop samples always store, however dark the picture.
        #expect(WallpaperRefreshPolicy.shouldStoreSpaceSeed(
            hasFullDisplayOverlay: false, luminance: 0.0))
    }

    @Test func nearBlackOverlaySampleIsIgnoredEntirely() {
        // Screen-cleaning blackouts and similar full-display black overlays
        // must not change the theme at all while they are up — not merely
        // avoid being stored for later.
        #expect(WallpaperRefreshPolicy.isBlackoutOverlaySample(
            hasFullDisplayOverlay: true, luminance: 0.0))
        #expect(WallpaperRefreshPolicy.isBlackoutOverlaySample(
            hasFullDisplayOverlay: true, luminance: 0.05))
        #expect(!WallpaperRefreshPolicy.isBlackoutOverlaySample(
            hasFullDisplayOverlay: true, luminance: 0.4))
        // A genuinely near-black desktop picture (no overlay) still applies.
        #expect(!WallpaperRefreshPolicy.isBlackoutOverlaySample(
            hasFullDisplayOverlay: false, luminance: 0.0))
    }

    @Test @MainActor func deferredPaletteApplyDoesNotMutateInkUntilRebuild() {
        let app = AppDelegate()
        let oldTheme = UserDefaults.standard.string(forKey: "edgePilotTheme")
        defer {
            Ink.wallpaper = nil
            if let oldTheme {
                UserDefaults.standard.set(oldTheme, forKey: "edgePilotTheme")
            } else {
                UserDefaults.standard.removeObject(forKey: "edgePilotTheme")
            }
        }
        Ink.wallpaper = nil
        AppTheme.current = .dark
        app.window = nil

        let seed = WallpaperPaletteSeed(
            surfaceHue: 0.72, surfaceSaturation: 0.52,
            accentHue: 0.03, accentSaturation: 0.56,
            isDark: true, luminance: 0.3)
        app.applyWallpaperPalette(seed, reason: "test")

        // No window to rebuild into: the global palette must stay untouched
        // (on-screen views still show it), with the new palette pending.
        #expect(Ink.wallpaper == nil)
        #expect(AppTheme.current == .dark)
    }

    @Test func bluetoothVolumeMappingKeepsOnePercentAudible() {
        // Plain outputs keep the scalar unchanged.
        #expect(SystemActions.hardwareVolume(forLogical: 0.25, quantized: false) == 0.25)
        #expect(SystemActions.logicalVolume(fromHardware: 0.25, quantized: false) == 0.25)

        // Bluetooth outputs: 0 is true mute, 1% maps to the first audible
        // 1/16 step, and reads back as 1%.
        #expect(SystemActions.hardwareVolume(forLogical: 0, quantized: true) == 0)
        #expect(SystemActions.hardwareVolume(forLogical: 0.005, quantized: true) == 0)
        let onePercent = SystemActions.hardwareVolume(forLogical: 0.01, quantized: true)
        #expect(abs(onePercent - 1.0 / 16.0) < 0.0001)
        #expect(abs(SystemActions.logicalVolume(fromHardware: onePercent, quantized: true) - 0.01) < 0.0001)
        #expect(SystemActions.hardwareVolume(forLogical: 1, quantized: true) == 1)
        let mid = SystemActions.hardwareVolume(forLogical: 0.5, quantized: true)
        #expect(abs(SystemActions.logicalVolume(fromHardware: mid, quantized: true) - 0.5) < 0.0001)
    }

    @Test func muteToggleRestoresHardwareMutedLevel() {
        #expect(SystemActions.muteToggle(volume: 0.55, isMuted: false, rememberedVolume: 0.2)
                == .mute(previousVolume: 0.55))
        // The system mute property can be set while the scalar stays at 55%:
        // one EdgePilot unmute must both restore the scalar and clear mute.
        #expect(SystemActions.muteToggle(volume: 0.55, isMuted: true, rememberedVolume: 0.2)
                == .unmute(target: 0.55))
        #expect(SystemActions.muteToggle(volume: 0, isMuted: false, rememberedVolume: 0.55)
                == .unmute(target: 0.55))
        #expect(SystemActions.muteToggle(volume: 0, isMuted: false, rememberedVolume: 0)
                == .unmute(target: 0.05))
    }

    @Test func externalVolumeSyncIgnoresOwnWriteEchoes() {
        // EdgePilot's own queued write echoes through the CoreAudio listener;
        // a near-identical level must not trigger HUD/persistence churn.
        #expect(SystemActions.externallyChangedVolume(current: 0.5, live: 0.5) == nil)
        #expect(SystemActions.externallyChangedVolume(current: 0.5, live: 0.501) == nil)
        // A Mac volume key or Control Center change is adopted.
        #expect(SystemActions.externallyChangedVolume(current: 0, live: 0.5625) == 0.5625)
        #expect(SystemActions.externallyChangedVolume(current: 0.5, live: 0) == 0)
        #expect(SystemActions.externallyChangedVolume(current: 0.5, live: 1.2) == 1)
        #expect(SystemActions.externallyChangedVolume(current: 0.5, live: -0.2) == 0)
    }

    @Test @MainActor func volumeHUDRefreshOnlyTargetsVisibleVolumeCards() {
        #expect(LevelHUD.canRefreshVolume(kind: .volume, visible: true))
        #expect(!LevelHUD.canRefreshVolume(kind: .volume, visible: false))
        #expect(!LevelHUD.canRefreshVolume(kind: .brightness, visible: true))
        #expect(!LevelHUD.canRefreshVolume(kind: .keyboard, visible: true))
        #expect(!LevelHUD.canRefreshVolume(kind: .other, visible: true))
    }

    @Test func builtinBlackoutZoneWritesTrueZero() {
        #expect(DisplayBrightness.hardwareLevel(for: 0, builtin: true) == 0)
        #expect(DisplayBrightness.hardwareLevel(for: 0.005, builtin: true) == 0)
        #expect(DisplayBrightness.hardwareLevel(for: 0.0099, builtin: true) == 0)
        #expect(DisplayBrightness.hardwareLevel(for: 0.01, builtin: true) == 0.01)
        #expect(DisplayBrightness.hardwareLevel(for: 0.5, builtin: true) == 0.5)
        // External displays have no blackout cover; keep their requested level.
        #expect(DisplayBrightness.hardwareLevel(for: 0.005, builtin: false) == 0.005)
        #expect(DisplayBrightness.hardwareLevel(for: 1.5, builtin: false) == 1)
        // At/above the engage level the written level is exact, cover or not.
        #expect(DisplayBrightness.hardwareLevel(for: 0.015, builtin: true) == 0.015)
    }

    @Test func blackoutCoverReleasesAtEngageLevel() {
        // Single 1% threshold for engage and release: rising shows the
        // screen at 1% (no blank band). Tremor-proofing lives in the
        // cover's debounced engagement (BrightnessBlackout), not here.
        #expect(DisplayBrightness.shouldBlackout(for: 0.0, currentlyActive: false))
        #expect(DisplayBrightness.shouldBlackout(for: 0.009, currentlyActive: false))
        #expect(!DisplayBrightness.shouldBlackout(for: 0.015, currentlyActive: false))
        #expect(!DisplayBrightness.shouldBlackout(for: 0.015, currentlyActive: true))
        #expect(!DisplayBrightness.shouldBlackout(for: 0.02, currentlyActive: true))
        #expect(!DisplayBrightness.shouldBlackout(for: 0.5, currentlyActive: true))
        // While the cover is up, sub-threshold reads do not replace the
        // desired level; a read at/past the threshold releases and adopts.
        #expect(DisplayBrightness.adoptedBrightness(existing: 0.004, live: 0.005,
                                                     builtin: true, blackoutActive: true) == nil)
        #expect(DisplayBrightness.adoptedBrightness(existing: 0.004, live: 0.015,
                                                     builtin: true, blackoutActive: true) == 0.015)
    }

    @Test func hardwareRefreshGuardsBuiltinAndExternalReads() {
        #expect(HardwareRefreshPolicy.canReadBuiltin(screenLocked: false,
                                                     displayAsleep: false,
                                                     blackoutActive: false))
        #expect(!HardwareRefreshPolicy.canReadBuiltin(screenLocked: true,
                                                      displayAsleep: false,
                                                      blackoutActive: false))
        #expect(!HardwareRefreshPolicy.canReadBuiltin(screenLocked: false,
                                                      displayAsleep: true,
                                                      blackoutActive: false))
        #expect(!HardwareRefreshPolicy.canReadBuiltin(screenLocked: false,
                                                      displayAsleep: false,
                                                      blackoutActive: true))
        #expect(HardwareRefreshPolicy.shouldAdoptExternalReading(
            currentVersion: 4, readingVersion: 4, screenLocked: false, displayAsleep: false))
        #expect(!HardwareRefreshPolicy.shouldAdoptExternalReading(
            currentVersion: 5, readingVersion: 4, screenLocked: false, displayAsleep: false))
        // Poll readbacks are adopted only once EdgePilot's own recent
        // writes have aged out: with auto-brightness off, CoreBrightness
        // snaps sub-1/16 setpoints to 0.0625 within ~0.1-0.6 s, and
        // adopting that snap mid-gesture pulled the seed back to 6%.
        #expect(!HardwareRefreshPolicy.shouldAdoptPollReading(secondsSinceOwnWrite: 0.15))
        #expect(!HardwareRefreshPolicy.shouldAdoptPollReading(secondsSinceOwnWrite: 1.9))
        #expect(HardwareRefreshPolicy.shouldAdoptPollReading(secondsSinceOwnWrite: 2.0))
        #expect(!HardwareRefreshPolicy.shouldAdoptExternalReading(
            currentVersion: 4, readingVersion: 4, screenLocked: true, displayAsleep: false))
        #expect(!HardwareRefreshPolicy.shouldAdoptExternalReading(
            currentVersion: 4, readingVersion: 4, screenLocked: false, displayAsleep: true))
    }

    @Test func adoptedLiveReadsRespectDesiredSubOnePercentLevels() {
        // A deliberate sub-1% desired level survives a near-zero hardware read.
        #expect(DisplayBrightness.adoptedBrightness(existing: 0.005, live: 0,
                                                   builtin: true, blackoutActive: true) == nil)
        #expect(DisplayBrightness.adoptedBrightness(existing: 0.005, live: 0.002,
                                                   builtin: true, blackoutActive: false) == nil)
        // Real external changes are adopted, clamped, and ignorable deltas skipped.
        #expect(DisplayBrightness.adoptedBrightness(existing: 0.5, live: 0.2,
                                                   builtin: true, blackoutActive: false) == 0.2)
        #expect(DisplayBrightness.adoptedBrightness(existing: 0.5, live: 0.5005,
                                                   builtin: true, blackoutActive: false) == nil)
        #expect(DisplayBrightness.adoptedBrightness(existing: nil, live: 1.4,
                                                   builtin: false, blackoutActive: false) == 1)
        #expect(DisplayBrightness.adoptedBrightness(existing: nil, live: -0.2,
                                                   builtin: false, blackoutActive: false) == 0)
        #expect(DisplayBrightness.adoptedBrightness(existing: nil, live: .nan,
                                                   builtin: false, blackoutActive: false) == nil)
        #expect(KeyboardBrightness.adoptedLevel(existing: 0.005, live: 0) == nil)
        #expect(KeyboardBrightness.adoptedLevel(existing: 0.5, live: 0.1) == 0.1)
        #expect(KeyboardBrightness.adoptedLevel(existing: 0.5, live: 0.5005) == nil)
        #expect(KeyboardBrightness.adoptedLevel(existing: nil, live: 1.3) == 1)
        #expect(KeyboardBrightness.adoptedLevel(existing: nil, live: .infinity) == nil)
    }

    @Test func mediaPlaybackAndTimeUseLiveState() {
        // Pause when playing; toggle to start when stopped (Spotify ignores 0).
        #expect(MediaActions.playPauseCommand(isPlaying: true) == 1)
        #expect(MediaActions.playPauseCommand(isPlaying: false) == 2)
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        #expect(MediaActions.projectedPosition(position: 30, updatedAt: start,
                                               duration: 200,
                                               now: start.addingTimeInterval(15)) == 45)
        // Never runs past the track or backward on a clock jump.
        #expect(MediaActions.projectedPosition(position: 190, updatedAt: start,
                                               duration: 200,
                                               now: start.addingTimeInterval(30)) == 200)
        #expect(MediaActions.projectedPosition(position: 30, updatedAt: start,
                                               duration: 200,
                                               now: start.addingTimeInterval(-5)) == 30)
        #expect(MediaActions.projectedPosition(position: 30, updatedAt: start,
                                               duration: 0,
                                               now: start.addingTimeInterval(15)) == 30)
    }

    @Test @MainActor func hudRefreshOnlyTargetsVisibleCardsOfSameKind() {
        #expect(LevelHUD.canRefresh(kind: .brightness, currentKind: .brightness, visible: true))
        #expect(LevelHUD.canRefresh(kind: .keyboard, currentKind: .keyboard, visible: true))
        #expect(LevelHUD.canRefresh(kind: .media, currentKind: .media, visible: true))
        #expect(!LevelHUD.canRefresh(kind: .brightness, currentKind: .volume, visible: true))
        #expect(!LevelHUD.canRefresh(kind: .media, currentKind: .brightness, visible: true))
        #expect(!LevelHUD.canRefresh(kind: .keyboard, currentKind: .keyboard, visible: false))
    }

    @Test func hapticsDefaultToOnButRespectStoredChoice() {
        let suiteName = "EdgePilotTests.haptics.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(HapticPreference.isEnabled(defaults: defaults))
        defaults.set(false, forKey: HapticPreference.key)
        #expect(!HapticPreference.isEnabled(defaults: defaults))
        defaults.set(true, forKey: HapticPreference.key)
        #expect(HapticPreference.isEnabled(defaults: defaults))
    }

    @Test @MainActor func windowResizeUpdatesSettledSizeForPaletteRebuilds() {
        let app = AppDelegate()
        let resizedFrame = NSRect(x: 0, y: 0, width: 1100, height: 769)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 748),
                              styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered,
                              defer: false)
        window.setFrame(resizedFrame, display: false)
        app.window = window
        app.lastSettledWindowSize = CGSize(width: 1100, height: 748)

        app.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))

        #expect(app.lastSettledWindowSize == resizedFrame.size)
        let listed: [[String: Any]] = [[
            kCGWindowNumber as String: Int(window.windowNumber),
            kCGWindowBounds as String: [
                "Width": resizedFrame.width,
                "Height": resizedFrame.height
            ]
        ]]
        #expect(!app.missionControlPresenting(listed: listed))
    }

    @Test @MainActor func themePickerSendsActionSynchronously() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 168, height: 26),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let picker = ThemePicker(frame: NSRect(x: 0, y: 0, width: 168, height: 26))
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 168, height: 26))
        window.contentView?.addSubview(picker)
        picker.mode = .auto
        let recorder = ThemePickerActionRecorder()
        picker.target = recorder
        picker.action = #selector(ThemePickerActionRecorder.record(_:))

        let event = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: 84, y: 13),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )!

        picker.mouseDown(with: event)

        #expect(picker.mode == .light)
        #expect(recorder.modes == [.light])
        #expect(picker.previousMode == .auto)
        #expect(picker.heldMode == .auto)
    }

    @Test @MainActor func rebuiltThemePickerSlidesAfterHold() {
        let picker = ThemePicker(frame: NSRect(x: 0, y: 0, width: 168, height: 26))
        picker.mode = .light
        picker.holdHighlight(at: .auto)
        #expect(picker.heldMode == .auto)
        #expect(picker.mode == .light)

        picker.animateHighlight(from: .auto)
        #expect(picker.heldMode == nil)
        #expect(picker.mode == .light)
    }

    @Test func discreteActions() {
        for action in [EdgeAction.nextWindow, .previousWindow, .snippet, .emoji, .dictation, .undoRedo] {
            #expect(action.isDiscrete)
        }
        for action in [EdgeAction.brightness, .keyboard, .volume, .media, .appSwitcher, .off] {
            #expect(!action.isDiscrete)
        }
    }

    @Test func undoRedoIsAvailableOnlyOnHorizontalEdges() {
        #expect(EdgeAction.undoRedo.isAvailable(on: .top))
        #expect(EdgeAction.undoRedo.isAvailable(on: .bottom))
        #expect(!EdgeAction.undoRedo.isAvailable(on: .left))
        #expect(!EdgeAction.undoRedo.isAvailable(on: .right))
        #expect(!EdgeAction.undoRedo.isSecondaryOnly)
        #expect(EdgeAction.undoRedo.secondaryEquivalent == nil)
    }

    @Test @MainActor func undoRedoFirstSwipeFiresImmediately() {
        let app = AppDelegate()
        app.activationGate.mode = .always
        app.inputEnabled = true
        app.practiceModeEnabled = true
        app.assignments[.top] = .undoRedo
        app.inputStatus = NSTextField()
        // A single swipe: the first nonzero along-edge delta in the
        // negative (right-to-left) direction is Undo.
        app.applyInput(edge: .top, delta: -0.01)
        #expect(app.inputStatus.stringValue == "Practice: Undo")
    }

    @Test @MainActor func undoRedoTrackerResetsWhenEdgePresenceEnds() {
        let app = AppDelegate()
        app.activationGate.mode = .always
        app.inputEnabled = true
        app.practiceModeEnabled = true
        app.assignments[.top] = .undoRedo
        app.inputStatus = NSTextField()
        // The first swipe latches the tracker with its direction.
        app.applyInput(edge: .top, delta: -0.01)
        #expect(app.inputStatus.stringValue == "Practice: Undo")
        #expect(app.undoRedoTrackers[.top] != nil)
        // A short opposite move below the reversal threshold stays silent
        // while the same touch continues.
        app.applyInput(edge: .top, delta: 0.005)
        #expect(app.inputStatus.stringValue == "Practice: Undo")
        // The raw monitor's typing latch can drop an in-flight contact
        // without a lift callback; ending presence must still reset the
        // tracker so the next swipe fires in any direction.
        app.edgePresenceEnded(.top)
        #expect(app.undoRedoTrackers[.top] == nil)
        app.applyInput(edge: .top, delta: 0.005)
        #expect(app.inputStatus.stringValue == "Practice: Redo")
    }

    @Test @MainActor func undoRedoFreshGestureGapResetsTrackerUnderPointerFallback() {
        let app = AppDelegate()
        app.activationGate.mode = .always
        app.inputEnabled = true
        app.practiceModeEnabled = true
        app.usingPointerFallback = true
        app.assignments[.top] = .undoRedo
        app.inputStatus = NSTextField()
        // Within one pass the direction latches: a short opposite move
        // below the reversal threshold stays silent.
        app.applyInput(edge: .top, delta: -0.01)
        app.applyInput(edge: .top, delta: 0.005)
        #expect(app.inputStatus.stringValue == "Practice: Undo")
        // The pointer fallback has no lift callback; a gap between deltas
        // marks a fresh gesture, so the next delta starts a new tracker
        // instead of being swallowed by the previous pass's latch.
        app.undoRedoLastDeltaAt[.top] = .distantPast
        app.applyInput(edge: .top, delta: 0.005)
        #expect(app.inputStatus.stringValue == "Practice: Redo")
    }

    @Test @MainActor func undoRedoGapDoesNotResetTrackerOnRawPath() {
        let app = AppDelegate()
        app.activationGate.mode = .always
        app.inputEnabled = true
        app.practiceModeEnabled = true
        app.usingPointerFallback = false
        app.assignments[.top] = .undoRedo
        app.inputStatus = NSTextField()
        // On the raw path a mid-touch pause must not re-arm the command:
        // one direction fires once per touch, until lift or presence end.
        app.applyInput(edge: .top, delta: -0.01)
        app.undoRedoLastDeltaAt[.top] = .distantPast
        app.applyInput(edge: .top, delta: 0.005)
        #expect(app.inputStatus.stringValue == "Practice: Undo")
    }

    @Test func undoRedoSwipeDirectionMapsToShortcut() {
        #expect(UndoRedoCommand.command(forSwipeDelta: -0.4) == .undo)
        #expect(UndoRedoCommand.command(forSwipeDelta: 0.2) == .redo)
        #expect(UndoRedoCommand.command(forSwipeDelta: 0) == nil)
        #expect(UndoRedoCommand.undo.title == "Undo")
        #expect(UndoRedoCommand.redo.title == "Redo")
        // ⌘Z / ⇧⌘Z on the standard virtual key layout.
        #expect(UndoRedoCommand.undo.keyCode == 6)
        #expect(UndoRedoCommand.redo.keyCode == 6)
        #expect(UndoRedoCommand.undo.flags == .maskCommand)
        #expect(UndoRedoCommand.redo.flags == [.maskCommand, .maskShift])
    }

    @Test @MainActor func singleTapPolicyRequiresActivationKey() {
        #expect(!CornerTapPolicy.allowsSingleTap(activationMode: .always))
        #expect(CornerTapPolicy.allowsSingleTap(activationMode: .fn))
        #expect(CornerTapPolicy.allowsSingleTap(activationMode: .modifier))

        let counts: [TrackpadCorner: Int] = [.northWest: 1, .northEast: 2]
        #expect(CornerTapPolicy.normalizedTapCounts(counts, activationMode: .always)
                == [.northWest: 2, .northEast: 2])
        #expect(CornerTapPolicy.normalizedTapCounts(counts, activationMode: .fn) == counts)
    }

    @Test @MainActor func switchingActivationKeyToAlwaysDowngradesSingleTaps() {
        let defaults = UserDefaults.standard
        let savedKey = defaults.string(forKey: "edgePilotActivationKey")
        let savedModifier = defaults.string(forKey: "edgePilotActivationModifier")
        let savedCounts = defaults.dictionary(forKey: "edgePilotCornerTapCounts")
        let savedPending = defaults.stringArray(forKey: "edgePilotPendingSingleTapCorners")
        defer {
            if let savedKey { defaults.set(savedKey, forKey: "edgePilotActivationKey") }
            else { defaults.removeObject(forKey: "edgePilotActivationKey") }
            if let savedModifier { defaults.set(savedModifier, forKey: "edgePilotActivationModifier") }
            else { defaults.removeObject(forKey: "edgePilotActivationModifier") }
            if let savedCounts { defaults.set(savedCounts, forKey: "edgePilotCornerTapCounts") }
            else { defaults.removeObject(forKey: "edgePilotCornerTapCounts") }
            if let savedPending { defaults.set(savedPending, forKey: "edgePilotPendingSingleTapCorners") }
            else { defaults.removeObject(forKey: "edgePilotPendingSingleTapCorners") }
        }
        let app = AppDelegate()
        app.cornerTapCounts = [.northWest: 1, .northEast: 2]
        app.rawTouchMonitor.cornerRequiredTaps = app.cornerTapCounts
        app.activationGate.mode = .fn

        let always = NSButton()
        always.tag = 0
        app.changeActivationKey(always)

        #expect(app.activationGate.mode == .always)
        #expect(app.cornerTapCounts[.northWest] == 2)
        #expect(app.cornerTapCounts[.northEast] == 2)
        #expect(app.rawTouchMonitor.cornerRequiredTaps[.northWest] == 2)
    }

    @Test @MainActor func importedSingleTapsNormalizeWithoutActivationKey() {
        let defaults = UserDefaults.standard
        let savedCounts = defaults.dictionary(forKey: "edgePilotCornerTapCounts")
        let savedPending = defaults.stringArray(forKey: "edgePilotPendingSingleTapCorners")
        defer {
            if let savedCounts { defaults.set(savedCounts, forKey: "edgePilotCornerTapCounts") }
            else { defaults.removeObject(forKey: "edgePilotCornerTapCounts") }
            if let savedPending { defaults.set(savedPending, forKey: "edgePilotPendingSingleTapCorners") }
            else { defaults.removeObject(forKey: "edgePilotPendingSingleTapCorners") }
        }
        let app = AppDelegate()
        app.activationGate.mode = .always
        app.applyCornerTapCounts([.northWest: 1, .northEast: 2])
        #expect(app.cornerTapCounts[.northWest] == 2)
        #expect(app.rawTouchMonitor.cornerRequiredTaps[.northWest] == 2)

        app.activationGate.mode = .modifier
        app.applyCornerTapCounts([.northWest: 1])
        #expect(app.cornerTapCounts[.northWest] == 1)
        #expect(app.rawTouchMonitor.cornerRequiredTaps[.northWest] == 1)
    }

    @Test @MainActor func reenablingActivationKeyRestoresAutoDowngradedSingleTaps() {
        let defaults = UserDefaults.standard
        let savedKey = defaults.string(forKey: "edgePilotActivationKey")
        let savedModifier = defaults.string(forKey: "edgePilotActivationModifier")
        let savedCounts = defaults.dictionary(forKey: "edgePilotCornerTapCounts")
        let savedPending = defaults.stringArray(forKey: "edgePilotPendingSingleTapCorners")
        defer {
            if let savedKey { defaults.set(savedKey, forKey: "edgePilotActivationKey") }
            else { defaults.removeObject(forKey: "edgePilotActivationKey") }
            if let savedModifier { defaults.set(savedModifier, forKey: "edgePilotActivationModifier") }
            else { defaults.removeObject(forKey: "edgePilotActivationModifier") }
            if let savedCounts { defaults.set(savedCounts, forKey: "edgePilotCornerTapCounts") }
            else { defaults.removeObject(forKey: "edgePilotCornerTapCounts") }
            if let savedPending { defaults.set(savedPending, forKey: "edgePilotPendingSingleTapCorners") }
            else { defaults.removeObject(forKey: "edgePilotPendingSingleTapCorners") }
        }
        let app = AppDelegate()
        app.activationGate.mode = .fn
        app.applyCornerTapCounts([.northWest: 1, .northEast: 2])

        let always = NSButton()
        always.tag = 0
        app.changeActivationKey(always)
        #expect(app.cornerTapCounts[.northWest] == 2)
        #expect(app.cornerTapCounts[.northEast] == 2)

        let fn = NSButton()
        fn.tag = 1
        app.changeActivationKey(fn)

        #expect(app.activationGate.mode == .fn)
        #expect(app.cornerTapCounts[.northWest] == 1)
        #expect(app.cornerTapCounts[.northEast] == 2)
        #expect(app.rawTouchMonitor.cornerRequiredTaps[.northWest] == 1)
        #expect(app.rawTouchMonitor.cornerRequiredTaps[.northEast] == 2)
    }

    @Test @MainActor func explicitDoubleTapWhileAlwaysClearsPendingRestore() {
        let defaults = UserDefaults.standard
        let savedKey = defaults.string(forKey: "edgePilotActivationKey")
        let savedModifier = defaults.string(forKey: "edgePilotActivationModifier")
        let savedCounts = defaults.dictionary(forKey: "edgePilotCornerTapCounts")
        let savedPending = defaults.stringArray(forKey: "edgePilotPendingSingleTapCorners")
        defer {
            if let savedKey { defaults.set(savedKey, forKey: "edgePilotActivationKey") }
            else { defaults.removeObject(forKey: "edgePilotActivationKey") }
            if let savedModifier { defaults.set(savedModifier, forKey: "edgePilotActivationModifier") }
            else { defaults.removeObject(forKey: "edgePilotActivationModifier") }
            if let savedCounts { defaults.set(savedCounts, forKey: "edgePilotCornerTapCounts") }
            else { defaults.removeObject(forKey: "edgePilotCornerTapCounts") }
            if let savedPending { defaults.set(savedPending, forKey: "edgePilotPendingSingleTapCorners") }
            else { defaults.removeObject(forKey: "edgePilotPendingSingleTapCorners") }
        }
        let app = AppDelegate()
        app.activationGate.mode = .fn
        app.applyCornerTapCounts([.northWest: 1, .northEast: 2])

        let always = NSButton()
        always.tag = 0
        app.changeActivationKey(always)

        app.popoverCorner = .northWest
        let double = NSButton()
        double.tag = 2
        app.chooseCornerTapCount(double)

        let fn = NSButton()
        fn.tag = 1
        app.changeActivationKey(fn)

        #expect(app.cornerTapCounts[.northWest] == 2)
        #expect(app.rawTouchMonitor.cornerRequiredTaps[.northWest] == 2)
    }

    @Test @MainActor func pendingSingleTapsSurviveRestartAndRestore() {
        let defaults = UserDefaults.standard
        let savedKey = defaults.string(forKey: "edgePilotActivationKey")
        let savedModifier = defaults.string(forKey: "edgePilotActivationModifier")
        let savedCounts = defaults.dictionary(forKey: "edgePilotCornerTapCounts")
        let savedPending = defaults.stringArray(forKey: "edgePilotPendingSingleTapCorners")
        defer {
            if let savedKey { defaults.set(savedKey, forKey: "edgePilotActivationKey") }
            else { defaults.removeObject(forKey: "edgePilotActivationKey") }
            if let savedModifier { defaults.set(savedModifier, forKey: "edgePilotActivationModifier") }
            else { defaults.removeObject(forKey: "edgePilotActivationModifier") }
            if let savedCounts { defaults.set(savedCounts, forKey: "edgePilotCornerTapCounts") }
            else { defaults.removeObject(forKey: "edgePilotCornerTapCounts") }
            if let savedPending { defaults.set(savedPending, forKey: "edgePilotPendingSingleTapCorners") }
            else { defaults.removeObject(forKey: "edgePilotPendingSingleTapCorners") }
        }
        let first = AppDelegate()
        first.activationGate.mode = .fn
        first.applyCornerTapCounts([.northWest: 1, .northEast: 2])
        let always = NSButton()
        always.tag = 0
        first.changeActivationKey(always)
        #expect(first.cornerTapCounts[.northWest] == 2)

        // New launch: saved counts are the downgraded doubles, while the
        // remembered single tap lives in its own defaults key.
        let second = AppDelegate()
        second.activationGate.mode = .always
        second.applyCornerTapCounts([.northWest: 2, .northEast: 2])
        let fn = NSButton()
        fn.tag = 1
        second.changeActivationKey(fn)

        #expect(second.cornerTapCounts[.northWest] == 1)
        #expect(second.cornerTapCounts[.northEast] == 2)
        #expect(second.rawTouchMonitor.cornerRequiredTaps[.northWest] == 1)
    }

    @Test func cornerActionTitlesAndTrackSiblings() {
        #expect(CornerAction.volume.title == "Mute / Unmute")
        #expect(CornerAction.showDesktop.title == "Show Desktop")
        #expect(CornerAction.previousTrack.trackSibling == .nextTrack)
        #expect(CornerAction.nextTrack.trackSibling == .previousTrack)
        #expect(CornerAction.off.trackSibling == nil)
    }

    @Test func settingsArchiveRoundTrip() throws {
        let profile = AppProfile(
            bundleIdentifier: "com.example.app",
            applicationName: "Example",
            edgeAssignments: ["Left edge": "System volume"],
            cornerAssignments: ["Top Left": "Screenshot"],
            sensitivity: 1.25
        )
        let archive = SettingsArchive(
            edges: ["Left edge": "Screen brightness"],
            corners: ["Top Left": "Screenshot"],
            cornerApps: ["Top Right": "com.example.app"],
            sensitivity: 1.0,
            cornerTaps: true,
            typingGuard: false,
            theme: "auto",
            shortcut: "double:command",
            profiles: ["com.example.app": profile],
            startInputOn: false,
            practiceMode: false,
            autoOffMinutes: 15,
            edgeBand: 0.1,
            cornerZone: 0.1,
            activationTravel: 0.1,
            invertEdges: ["Left edge": true],
            edgeSensitivity: ["Left edge": 1.5],
            cornerTapCounts: ["Top Left": 2],
            gestureBlacklist: ["com.example.blocked"],
            edgeApplications: ["Left edge": "com.example.app"],
            edgeSnippets: ["Bottom edge": "hello"],
            edgeSecondaryAssignments: ["Left edge": "Mute / Unmute"],
            wallpapersPerSpace: true,
            followsWallpaper: false
        )

        let data = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(SettingsArchive.self, from: data)

        #expect(decoded.edges == archive.edges)
        #expect(decoded.corners == archive.corners)
        #expect(decoded.cornerApps == archive.cornerApps)
        #expect(decoded.sensitivity == archive.sensitivity)
        #expect(decoded.cornerTaps == archive.cornerTaps)
        #expect(decoded.typingGuard == archive.typingGuard)
        #expect(decoded.theme == archive.theme)
        #expect(decoded.shortcut == archive.shortcut)
        #expect(decoded.profiles?["com.example.app"]?.bundleIdentifier == "com.example.app")
        #expect(decoded.profiles?["com.example.app"]?.edgeAssignments == ["Left edge": "System volume"])
        #expect(decoded.startInputOn == archive.startInputOn)
        #expect(decoded.autoOffMinutes == archive.autoOffMinutes)
        #expect(decoded.edgeBand == archive.edgeBand)
        #expect(decoded.cornerZone == archive.cornerZone)
        #expect(decoded.activationTravel == archive.activationTravel)
        #expect(decoded.invertEdges == archive.invertEdges)
        #expect(decoded.edgeSensitivity == archive.edgeSensitivity)
        #expect(decoded.cornerTapCounts == archive.cornerTapCounts)
        #expect(decoded.gestureBlacklist == archive.gestureBlacklist)
        #expect(decoded.edgeApplications == archive.edgeApplications)
        #expect(decoded.edgeSnippets == archive.edgeSnippets)
        #expect(decoded.edgeSecondaryAssignments == archive.edgeSecondaryAssignments)
        #expect(decoded.wallpapersPerSpace == archive.wallpapersPerSpace)
        #expect(decoded.followsWallpaper == archive.followsWallpaper)
    }

    @Test func settingsArchiveDecodesOldPresetFields() throws {
        // Archives saved before presets were removed still decode: the
        // customPresets/builtInPresets keys are ignored.
        let json = """
        {
          "edges": {},
          "corners": {},
          "cornerApps": {},
          "sensitivity": 1.0,
          "cornerTaps": true,
          "typingGuard": false,
          "theme": "auto",
          "startInputOn": false,
          "practiceMode": false,
          "autoOffMinutes": 15,
          "edgeBand": 0.1,
          "cornerZone": 0.1,
          "activationTravel": 0.1,
          "customPresets": [],
          "builtInPresets": {}
        }
        """
        let decoded = try JSONDecoder().decode(SettingsArchive.self, from: Data(json.utf8))
        #expect(decoded.edges == [:])
        #expect(decoded.profiles == nil)
    }

    @Test func shortcutHintsAndCarbonModifiers() {
        #expect(Shortcut.doubleCommand.hint == "double-tap ⌘")
        let combo = Shortcut(kind: .combo(keyCode: 0, modifiers: 0), display: "⌘⇧K")
        #expect(combo.hint == "press ⌘⇧K")
        #expect(Shortcut.symbol(for: .command) == "⌘")
        #expect(Shortcut.symbol(for: .option) == "⌥")
        #expect(Shortcut.symbol(for: .control) == "⌃")
        #expect(Shortcut.symbol(for: .shift) == "⇧")
        #expect(
            Shortcut.carbonModifiers([.command, .shift]) == UInt32(cmdKey | shiftKey)
        )
    }
}

private func makeStroke(_ vertices: [(Double, Double)], samplesPerSegment: Int = 24,
                        closed: Bool = false) -> SymbolStroke {
    var vs = vertices
    if closed, let first = vs.first { vs.append(first) }
    var points: [SymbolPoint] = []
    for index in 0..<(vs.count - 1) {
        for step in 0..<samplesPerSegment {
            let t = Double(step) / Double(samplesPerSegment)
            points.append(SymbolPoint(
                x: vs[index].0 + (vs[index + 1].0 - vs[index].0) * t,
                y: vs[index].1 + (vs[index + 1].1 - vs[index].1) * t))
        }
    }
    if let last = vs.last { points.append(SymbolPoint(x: last.0, y: last.1)) }
    return SymbolStroke(points: points)
}

private func transform(_ stroke: SymbolStroke, scale: Double = 1, angle: Double = 0,
                       offset: (Double, Double) = (0, 0)) -> SymbolStroke {
    let radians = angle * .pi / 180
    let cosA = cos(radians)
    let sinA = sin(radians)
    return SymbolStroke(points: stroke.points.map { point in
        let x = point.x - 0.5
        let y = point.y - 0.5
        return SymbolPoint(x: 0.5 + (x * cosA - y * sinA) * scale + offset.0,
                           y: 0.5 + (x * sinA + y * cosA) * scale + offset.1)
    })
}

private let zShape = makeStroke([(0.25, 0.75), (0.75, 0.75), (0.25, 0.25), (0.75, 0.25)])
private let nShape = makeStroke([(0.25, 0.25), (0.25, 0.75), (0.75, 0.25), (0.75, 0.75)])

private func symbolNamed(_ name: String, _ action: SymbolActionKind = .undo,
                         samples: [SymbolStroke]) -> SavedSymbol {
    SavedSymbol(name: name, action: action, samples: samples)
}

@Suite("Undo / Redo reversal tracker")
struct UndoRedoReversalTests {
    @Test func firstDirectionFiresOnceAndContinuesIgnored() {
        var tracker = UndoRedoGestureTracker()
        #expect(tracker.consume(rawDelta: -0.01, inverted: false) == .undo)
        #expect(tracker.consume(rawDelta: -0.05, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: -0.2, inverted: false) == nil)
    }

    @Test func oppositeDirectionNeedsReversalTravel() {
        var tracker = UndoRedoGestureTracker()
        #expect(tracker.consume(rawDelta: -0.02, inverted: false) == .undo)
        #expect(tracker.consume(rawDelta: 0.005, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: 0.005, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: 0.005, inverted: false) == .redo)
        #expect(tracker.consume(rawDelta: 0.05, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: -0.01, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: -0.02, inverted: false) == .undo)
    }

    @Test func returningToActiveDirectionClearsAccumulation() {
        var tracker = UndoRedoGestureTracker()
        #expect(tracker.consume(rawDelta: -0.02, inverted: false) == .undo)
        #expect(tracker.consume(rawDelta: 0.01, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: -0.01, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: 0.01, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: 0.006, inverted: false) == .redo)
    }

    @Test func resetRestartsAndInvertedFlipsMapping() {
        var tracker = UndoRedoGestureTracker()
        #expect(tracker.consume(rawDelta: -0.02, inverted: false) == .undo)
        #expect(tracker.consume(rawDelta: -0.02, inverted: false) == nil)
        tracker.reset()
        #expect(tracker.consume(rawDelta: -0.02, inverted: false) == .undo)
        tracker.reset()
        #expect(tracker.consume(rawDelta: -0.02, inverted: true) == .redo)
        #expect(tracker.consume(rawDelta: 0.02, inverted: true) == .undo)
    }

    @Test func zeroDeltaIgnored() {
        var tracker = UndoRedoGestureTracker()
        #expect(tracker.consume(rawDelta: 0, inverted: false) == nil)
        #expect(tracker.consume(rawDelta: 0, inverted: true) == nil)
    }
}

@Suite("Trackpad symbols")
struct SymbolTests {
    @Test func symbolModelRoundTripAndValidation() throws {
        let symbol = SavedSymbol(name: "Zed", action: .typeText, actionText: "hello",
                                 samples: [zShape, zShape, zShape])
        let data = try JSONEncoder().encode([symbol])
        let decoded = try JSONDecoder().decode([SavedSymbol].self, from: data)
        #expect(decoded == [symbol])
        #expect(symbol.isValid)
        #expect(symbol.actionLabel == "Type Text · hello")
        #expect(!SavedSymbol(name: "Bad", action: .undo, samples: [zShape]).isValid)
        #expect(!SavedSymbol(name: "   ", action: .undo, samples: [zShape, zShape, zShape]).isValid)
        let app = SavedSymbol(name: "Safari", action: .openApp,
                              actionAppPath: "/Applications/Safari.app",
                              samples: [zShape, zShape, zShape])
        #expect(app.actionLabel == "Open App · Safari")
    }

    @Test func everyActionHasTitleSymbolAndGroup() {
        for action in SymbolActionKind.allCases {
            #expect(!action.title.isEmpty)
            #expect(!action.symbol.isEmpty)
            #expect(!action.group.rawValue.isEmpty)
        }
        #expect(SymbolActionKind.typeText.needsText)
        #expect(SymbolActionKind.openApp.needsAppPath)
        #expect(SymbolActionKind.volumeUp.isStep)
        #expect(!SymbolActionKind.undo.isStep)
    }

    @Test func stepMathClampsAndSnapsBelowOnePercent() {
        #expect(SymbolStep.adjusted(0.5, increase: true) == 0.6)
        #expect(SymbolStep.adjusted(0.95, increase: true) == 1)
        #expect(abs(SymbolStep.adjusted(0.1, increase: false)) < 1e-9)
        #expect(SymbolStep.adjusted(0.05, increase: false) == 0)
        #expect(SymbolStep.adjusted(0, increase: false) == 0)
        #expect(SymbolStep.percentText(0.6) == "60%")
        #expect(SymbolStep.percentText(1.2) == "100%")
        // Per-symbol step sizes use the same clamp/snap rules.
        #expect(SymbolStep.adjusted(0.5, increase: true, step: 0.2) == 0.7)
        #expect(SymbolStep.adjusted(0.1, increase: false, step: 0.2) == 0)
    }

    @Test func perSymbolStepDefaultsAndDecodesLegacySymbols() throws {
        // Symbols saved before stepPercent existed decode at the 10% default.
        let legacy = SavedSymbol(name: "Vol", action: .volumeUp,
                                 samples: [zShape, zShape, zShape])
        #expect(legacy.effectiveStep == 0.10)
        #expect(legacy.actionLabel == "Volume Up · +10%")

        let custom = SavedSymbol(name: "Vol20", action: .volumeUp, stepPercent: 0.20,
                                 samples: [zShape, zShape, zShape])
        #expect(custom.effectiveStep == 0.20)
        #expect(custom.actionLabel == "Volume Up · +20%")
        let decoded = try JSONDecoder().decode(
            SavedSymbol.self, from: JSONEncoder().encode(custom))
        #expect(decoded.effectiveStep == 0.20)

        let down = SavedSymbol(name: "Dim", action: .brightnessDown, stepPercent: 0.05,
                               samples: [zShape, zShape, zShape])
        #expect(down.actionLabel == "Brightness Down · -5%")
    }

    @Test func openURLActionLabelAndPayloadRules() {
        let page = SavedSymbol(name: "Docs", action: .openURL,
                               actionText: "https://example.com/guide",
                               samples: [zShape, zShape, zShape])
        #expect(page.actionLabel == "Open URL · example.com/guide")
        #expect(SymbolActionKind.openURL.needsText)
        #expect(!SymbolActionKind.openURL.needsAppPath)
        #expect(SymbolActionKind.openURL.group == .text)
    }

    @Test func regularizerSimplifiesShapesWhileKeepingEndpoints() {
        // Dense points along a Z: simplification keeps only its corners.
        func dense(_ corners: [(Double, Double)], step: Double = 0.05) -> [SymbolPoint] {
            var points: [SymbolPoint] = []
            for index in 1..<corners.count {
                let a = corners[index - 1]
                let b = corners[index]
                let length = hypot(b.0 - a.0, b.1 - a.1)
                let steps = max(1, Int(length / step))
                for s in 0..<steps {
                    let t = Double(s) / Double(steps)
                    points.append(SymbolPoint(x: a.0 + (b.0 - a.0) * t,
                                              y: a.1 + (b.1 - a.1) * t))
                }
            }
            points.append(SymbolPoint(x: corners[corners.count - 1].0,
                                      y: corners[corners.count - 1].1))
            return points
        }
        let zed = dense([(0.1, 0.9), (0.9, 0.9), (0.1, 0.1), (0.9, 0.1)])
        let simplified = StrokeRegularizer.simplified(zed, tolerance: 0.02)
        #expect(simplified.count <= 6)
        #expect(simplified.first == zed.first)
        #expect(simplified.last == zed.last)

        // Closed triangle: corners survive, wobble points do not.
        let triangle = dense([(0.5, 0.9), (0.9, 0.1), (0.1, 0.1), (0.5, 0.9)])
        let triSimplified = StrokeRegularizer.simplified(triangle, tolerance: 0.02)
        #expect(triSimplified.count <= 6)

        // Few-corner shapes stay straight (no Chaikin bowing/blunting):
        // regularized output is the simplified polyline itself.
        let regularized = StrokeRegularizer.regularized(zed)
        #expect(regularized == simplified)
        #expect(regularized.first == zed.first)
        #expect(regularized.last == zed.last)

        // Many-point curves (circle) get smoothed, not left polygonal.
        var circle: [SymbolPoint] = []
        for step in 0...64 {
            let angle = Double(step) / 64 * 2 * Double.pi
            circle.append(SymbolPoint(x: 0.5 + cos(angle) * 0.3,
                                      y: 0.5 + sin(angle) * 0.3))
        }
        let circleSimplified = StrokeRegularizer.simplified(circle, tolerance: 0.02 * 0.6)
        let circleRegularized = StrokeRegularizer.regularized(circle)
        #expect(circleSimplified.count > 6)
        #expect(circleRegularized.count > circleSimplified.count)

        // Closed-loop seam: smoothing wraps around, so no point (least of
        // all where the finger lifted, at the bottom) cusps inward — all
        // points stay at roughly the same radius from the centre.
        let radii = circleRegularized.map { hypot($0.x - 0.5, $0.y - 0.5) }
        guard let minRadius = radii.min(), let maxRadius = radii.max() else {
            Issue.record("regularized circle has no points")
            return
        }
        #expect(maxRadius / minRadius < 1.08)
    }

    @Test func presetShapesGenerateValidDistinctSamples() {
        #expect(SymbolPresets.all.count == 8)
        for preset in SymbolPresets.all {
            #expect(preset.samples.count == 3)
            for sample in preset.samples {
                #expect(StrokeRecognizer.prepare(sample.points) != nil)
            }
        }
        // Presets are mutually distinct under the training rule.
        var accumulated: [SavedSymbol] = []
        for preset in SymbolPresets.all {
            #expect(SymbolPresets.tooSimilarName(samples: preset.samples,
                                                  existing: accumulated) == nil)
            accumulated.append(SavedSymbol(name: preset.title, action: .undo,
                                           samples: preset.samples))
        }
        // A hand-drawn copy of the circle is caught as too similar.
        let circle = SymbolPresets.all[0]
        #expect(SymbolPresets.tooSimilarName(samples: circle.samples,
                                             existing: accumulated) == "Circle")
    }

    @Test func presetCircleMatchesEitherDrawingDirection() {
        let circle = SymbolPresets.all.first { $0.title == "Circle" }!
        // Physical proportions mapped into raw trackpad coordinates: a
        // round circle is narrower in x than in y (pad is ~1.52x wider
        // than tall), so it must not render as an oval after correction.
        let points = circle.samples[0].points
        let width = (points.map(\.x).max() ?? 0) - (points.map(\.x).min() ?? 0)
        let height = (points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0)
        #expect(width < height * 0.75)
        let saved = SavedSymbol(name: "Circle", action: .undo, samples: circle.samples)
        for sample in circle.samples {
            guard case .matched = StrokeRecognizer.recognize(sample, symbols: [saved]) else {
                Issue.record("preset circle sample should match itself")
                return
            }
        }
    }

    @Test func symbolStrokesMustStartWellInsideThePad() {
        // Just inside the 5.5% edge band is where mis-aimed edge swipes land.
        #expect(!SymbolInterior.contains(x: 0.08, y: 0.5, edgeBand: 0.055))
        #expect(!SymbolInterior.contains(x: 0.5, y: 0.92, edgeBand: 0.055))
        #expect(SymbolInterior.contains(x: 0.2, y: 0.5, edgeBand: 0.055))
        #expect(SymbolInterior.contains(x: 0.5, y: 0.5, edgeBand: 0.055))
        // A wider user edge band widens the exclusion zone with it.
        #expect(!SymbolInterior.contains(x: 0.12, y: 0.5, edgeBand: 0.10))
    }

    @Test func nearlyStraightStrokesAreDetected() {
        let line = SymbolStroke(points: [
            SymbolPoint(x: 0.2, y: 0.5), SymbolPoint(x: 0.5, y: 0.51), SymbolPoint(x: 0.8, y: 0.5)])
        #expect(line.isNearlyStraight)
        #expect(!zShape.isNearlyStraight)
        let tinyLine = SymbolStroke(points: [
            SymbolPoint(x: 0.5, y: 0.5), SymbolPoint(x: 0.53, y: 0.5)])
        #expect(!tinyLine.isNearlyStraight)
    }

    @Test func capturePolicyGating() {
        #expect(!SymbolCapturePolicy.allowsSavedSymbols(activationMode: .always))
        #expect(SymbolCapturePolicy.allowsSavedSymbols(activationMode: .fn))
        #expect(SymbolCapturePolicy.allowsSavedSymbols(activationMode: .modifier))
        #expect(!SymbolCapturePolicy.allowsTrainingCapture(activationMode: .always))
        #expect(SymbolCapturePolicy.allowsTrainingCapture(activationMode: .fn))
        #expect(SymbolCapturePolicy.allowsTrainingCapture(activationMode: .modifier))
        #expect(SymbolCapturePolicy.shouldArmRecognition(
            savedCount: 1, inputOn: true, practiceMode: false, activationMode: .fn,
            screenLocked: false, suspended: false))
        #expect(!SymbolCapturePolicy.shouldArmRecognition(
            savedCount: 1, inputOn: false, practiceMode: false, activationMode: .fn,
            screenLocked: false, suspended: false))
        #expect(!SymbolCapturePolicy.shouldArmRecognition(
            savedCount: 1, inputOn: true, practiceMode: false, activationMode: .always,
            screenLocked: false, suspended: false))
        // Practice previews stay key-free, even under Always.
        #expect(SymbolCapturePolicy.shouldArmRecognition(
            savedCount: 1, inputOn: false, practiceMode: true, activationMode: .always,
            screenLocked: false, suspended: false))
        #expect(!SymbolCapturePolicy.shouldArmRecognition(
            savedCount: 0, inputOn: true, practiceMode: true, activationMode: .fn,
            screenLocked: false, suspended: false))
        #expect(!SymbolCapturePolicy.shouldArmRecognition(
            savedCount: 1, inputOn: true, practiceMode: true, activationMode: .fn,
            screenLocked: true, suspended: false))
        #expect(SymbolCapturePolicy.shouldArmTrainingCapture(
            activationMode: .fn, screenLocked: false, suspended: false))
        #expect(!SymbolCapturePolicy.shouldArmTrainingCapture(
            activationMode: .always, screenLocked: false, suspended: false))
        #expect(SymbolCapturePolicy.requiresHeldKey(trainingCapture: true, practiceMode: true))
        #expect(SymbolCapturePolicy.requiresHeldKey(trainingCapture: true, practiceMode: false))
        #expect(!SymbolCapturePolicy.requiresHeldKey(trainingCapture: false, practiceMode: true))
    }

    @Test func storePersistsCapsAndFiltersInvalidSymbols() {
        let defaults = UserDefaults.standard
        let saved = defaults.data(forKey: SymbolsStore.key)
        defer {
            if let saved { defaults.set(saved, forKey: SymbolsStore.key) }
            else { defaults.removeObject(forKey: SymbolsStore.key) }
        }
        defaults.removeObject(forKey: SymbolsStore.key)
        #expect(SymbolsStore.load().isEmpty)

        let valid = SavedSymbol(name: "Z", action: .undo, samples: [zShape, zShape, zShape])
        let invalid = SavedSymbol(name: "No", action: .undo, samples: [zShape])
        SymbolsStore.save([valid, invalid], to: defaults)
        #expect(SymbolsStore.load(from: defaults).map(\.name) == ["Z"])

        let many = (0..<15).map { SavedSymbol(name: "S\($0)", action: .undo, samples: [zShape, zShape, zShape]) }
        SymbolsStore.save(many, to: defaults)
        let loaded = SymbolsStore.load(from: defaults)
        #expect(loaded.count == SymbolsStore.maximumCount)
        #expect(SymbolsStore.maximumCount == 12)
    }

    @Test func archiveKeepsBackwardCompatibilityAndSymbols() throws {
        let legacy = SettingsArchive(
            edges: [:], corners: [:], cornerApps: [:], sensitivity: 1,
            cornerTaps: true, typingGuard: true, theme: "dark", shortcut: nil,
            profiles: nil, startInputOn: false, practiceMode: false,
            autoOffMinutes: 0, edgeBand: 0.05, cornerZone: 0.16, activationTravel: 0.004)
        let legacyData = try JSONEncoder().encode(legacy)
        let legacyDecoded = try JSONDecoder().decode(SettingsArchive.self, from: legacyData)
        #expect(legacyDecoded.symbols == nil)

        let symbol = SavedSymbol(name: "Z", action: .undo, samples: [zShape, zShape, zShape])
        var withSymbols = legacy
        withSymbols.symbols = [symbol]
        let data = try JSONEncoder().encode(withSymbols)
        let decoded = try JSONDecoder().decode(SettingsArchive.self, from: data)
        #expect(decoded.symbols == [symbol])
    }

    @Test func preprocessingResamplesNormalizesAndRejectsShortStrokes() {
        let prepared = StrokeRecognizer.prepare(zShape.points)
        #expect(prepared != nil)
        #expect(prepared?.points.count == StrokeRecognizer.resampleCount)
        #expect(prepared?.closed == false)

        let moved = transform(zShape, scale: 0.5, offset: (0.15, -0.1))
        let preparedMoved = StrokeRecognizer.prepare(moved.points)
        #expect(preparedMoved != nil)
        if let prepared, let preparedMoved {
            let shapeDistance = StrokeRecognizer.distance(prepared, preparedMoved)
            #expect(shapeDistance < 1e-6)
        }

        #expect(StrokeRecognizer.prepare([SymbolPoint(x: 0, y: 0), SymbolPoint(x: 0.01, y: 0.01)]) == nil)
        let tiny = makeStroke([(0.5, 0.5), (0.51, 0.5)])
        #expect(StrokeRecognizer.prepare(tiny.points) == nil)
        let dots = Array(repeating: SymbolPoint(x: 0.5, y: 0.5), count: 20)
        #expect(StrokeRecognizer.prepare(dots) == nil)
    }

    @Test func recognizesZAndNDistinctly() {
        let symbols = [symbolNamed("Z", samples: [zShape, transform(zShape, scale: 0.9, angle: 3), zShape]),
                       symbolNamed("N", samples: [nShape, transform(nShape, scale: 0.9, angle: -3), nShape])]
        // Tuned: the two shapes must be more than the ambiguity margin apart,
        // otherwise they would report ambiguous instead of matched.
        #expect(StrokeRecognizer.recognize(zShape, symbols: symbols) == .matched(index: 0,
            distance: (StrokeRecognizer.recognize(zShape, symbols: symbols).matchedDistance ?? 1)))
        #expect(StrokeRecognizer.recognize(nShape, symbols: symbols) == .matched(index: 1,
            distance: (StrokeRecognizer.recognize(nShape, symbols: symbols).matchedDistance ?? 1)))
    }

    @Test func matchesTranslatedScaledAndTiltedShape() {
        let symbols = [symbolNamed("Z", samples: [zShape, zShape, zShape])]
        let moved = transform(zShape, scale: 0.65, offset: (-0.1, 0.12))
        #expect(recognizeIndex(moved, symbols) == 0)
        for angle in [-14.0, -7.0, 7.0, 14.0] {
            let tilted = transform(zShape, scale: 0.8, angle: angle)
            #expect(recognizeIndex(tilted, symbols) == 0, "tilt \(angle)")
        }
    }

    @Test func rejectsQuarterTurnReversedAndOpenShiftedStrokes() {
        let symbols = [symbolNamed("Z", samples: [zShape, zShape, zShape])]
        #expect(recognizeIndex(transform(zShape, angle: 90), symbols) == nil)
        #expect(recognizeIndex(SymbolStroke(points: zShape.points.reversed()), symbols) == nil)
        // Start the open stroke partway along its path: strict start/end order.
        let shifted = SymbolStroke(points: Array(zShape.points.dropFirst(20))
            + Array(zShape.points.prefix(20)))
        #expect(recognizeIndex(shifted, symbols) == nil)
        // A scratch far from Z is unrecognized.
        let scribble = makeStroke([(0.2, 0.2), (0.3, 0.8), (0.4, 0.3), (0.55, 0.75), (0.7, 0.25)])
        #expect(StrokeRecognizer.recognize(scribble, symbols: symbols) == .unrecognized)
    }

    @Test func closedTriangleMatchesFromAnotherVertexButNotReversed() {
        let triangle = makeStroke([(0.25, 0.25), (0.75, 0.25), (0.5, 0.75)], closed: true)
        let symbols = [symbolNamed("Tri", samples: [triangle, triangle, triangle])]
        let fromOtherVertex = makeStroke([(0.75, 0.25), (0.5, 0.75), (0.25, 0.25)], closed: true)
        let reversed = makeStroke([(0.25, 0.25), (0.5, 0.75), (0.75, 0.25)], closed: true)
        #expect(recognizeIndex(fromOtherVertex, symbols) == 0)
        #expect(recognizeIndex(reversed, symbols) == nil)
        // An open triangle (start != end) treats start order strictly.
        let openTriangle = makeStroke([(0.25, 0.25), (0.75, 0.25), (0.5, 0.75)])
        let openSymbols = [symbolNamed("OpenTri", samples: [openTriangle, openTriangle, openTriangle])]
        let openFromOther = makeStroke([(0.75, 0.25), (0.5, 0.75), (0.25, 0.25)])
        #expect(recognizeIndex(openFromOther, openSymbols) == nil)
    }

    @Test func ambiguityReturnsBothContenders() {
        // Two subtly different Z shapes that are distinct enough to save
        // (mutual distance above the duplicate threshold) but nearly equal
        // for a drawing halfway between them.
        let variant = makeStroke([(0.25, 0.75), (0.75, 0.75), (0.33, 0.33), (0.75, 0.25)])
        let symbols = [symbolNamed("Z", samples: [zShape, zShape, zShape]),
                       symbolNamed("Zed", samples: [variant, variant, variant])]
        let between = SymbolStroke(points: zip(zShape.points, variant.points).map {
            SymbolPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2)
        })
        if case .ambiguous(let first, let second) = StrokeRecognizer.recognize(between, symbols: symbols) {
            #expect(Set([first, second]) == Set([0, 1]))
        } else {
            Issue.record("Blend of two close Z shapes should be ambiguous")
        }
    }

    @Test func trainingValidationChecksConsistencyAndDuplicates() {
        let tri = makeStroke([(0.25, 0.25), (0.75, 0.25), (0.5, 0.75)], closed: true)
        #expect(StrokeRecognizer.validate(samples: [zShape, zShape, zShape], against: []) == .valid)
        #expect(StrokeRecognizer.validate(samples: [zShape, zShape], against: []) == .inconsistent)
        #expect(StrokeRecognizer.validate(samples: [zShape, nShape, zShape], against: []) == .inconsistent)
        let existing = [symbolNamed("Tri", samples: [tri, tri, tri])]
        let shiftedZ = transform(zShape, scale: 0.9, offset: (0.05, 0.05))
        #expect(StrokeRecognizer.validate(samples: [shiftedZ, shiftedZ, shiftedZ],
                                         against: existing) == .valid)
        #expect(StrokeRecognizer.validate(samples: [tri, tri, tri],
                                         against: existing) == .tooSimilar("Tri"))
    }
}

@Suite("Edge step gate")
struct EdgeStepGateTests {
    @Test func slowDragStillStepsAtMinimumStep() {
        var gate = EdgeStepGate()
        #expect(gate.add(0.001, minimumStep: 0.002) == nil)
        #expect(gate.add(0.001, minimumStep: 0.002) == 0.002)
    }

    @Test func stationaryJitterAtTrackpadEdgeDoesNotFlicker() {
        // Genuine move up emits, then the half-off finger's centroid
        // oscillates ±0.003 around a standstill: no step may escape,
        // or the level HUD flickers 50% <-> 51% forever.
        var gate = EdgeStepGate()
        #expect(gate.add(0.01, minimumStep: 0.002) == 0.01)
        for _ in 0..<20 {
            #expect(gate.add(-0.003, minimumStep: 0.002) == nil)
            #expect(gate.add(0.003, minimumStep: 0.002) == nil)
        }
    }

    @Test func genuineReversalEmitsOncePastDeadband() {
        var gate = EdgeStepGate()
        #expect(gate.add(0.01, minimumStep: 0.002) == 0.01)
        #expect(gate.add(-0.004, minimumStep: 0.002) == nil)
        #expect(gate.add(-0.007, minimumStep: 0.002) == -0.011)
        // After the reversal lands, small same-direction steps flow again.
        #expect(gate.add(-0.001, minimumStep: 0.002) == nil)
        #expect(gate.add(-0.001, minimumStep: 0.002) == -0.002)
    }
}

@Suite("Edge hold policy")
struct EdgeHoldPolicyTests {
    @Test func restingJitterBelowStepIsNotSignificantMovement() {
        // A held-still finger's centroid jitters by thousandths; that must
        // not keep resetting the hold timer (the old any-nonzero-delta rule
        // made a resting finger almost never reach 0.6 s of stillness).
        #expect(!EdgeHoldPolicy.isSignificantMove(delta: 0.0005, minimumStep: 0.001))
        #expect(!EdgeHoldPolicy.isSignificantMove(delta: -0.0009, minimumStep: 0.001))
        #expect(EdgeHoldPolicy.isSignificantMove(delta: 0.001, minimumStep: 0.001))
        #expect(EdgeHoldPolicy.isSignificantMove(delta: -0.005, minimumStep: 0.002))
    }

    @Test func holdFiresOnlyWithOptionHeldAndNotYetFired() {
        #expect(EdgeHoldPolicy.shouldFire(stillDuration: 0.6, optionHeld: true,
                                          alreadyFired: false, blocked: false))
        #expect(!EdgeHoldPolicy.shouldFire(stillDuration: 0.59, optionHeld: true,
                                           alreadyFired: false, blocked: false))
        // Option pressed after the rest has begun must still fire on a
        // later frame instead of being consumed by an ignored first fire.
        #expect(!EdgeHoldPolicy.shouldFire(stillDuration: 2.0, optionHeld: false,
                                           alreadyFired: false, blocked: false))
        #expect(!EdgeHoldPolicy.shouldFire(stillDuration: 2.0, optionHeld: true,
                                           alreadyFired: true, blocked: false))
        #expect(!EdgeHoldPolicy.shouldFire(stillDuration: 2.0, optionHeld: true,
                                           alreadyFired: false, blocked: true))
    }

    @Test func shortTapInEdgeBandFiresLikeHold() {
        // A short tap with fn+Option should fire the secondary just like a
        // hold does: left/right taps drift along-edge and trip the swipe
        // path, but top/bottom taps drift perpendicular and trip neither
        // path — they must be recognised on lift instead.
        #expect(EdgeHoldPolicy.shouldFireTap(duration: 0.15, travel: 0.001,
                                             optionHeld: true, alreadyFired: false,
                                             blocked: false))
        #expect(EdgeHoldPolicy.shouldFireTap(duration: 0.45, travel: 0.0,
                                             optionHeld: true, alreadyFired: false,
                                             blocked: false))
        // Too long is a hold's job (or a swipe), not a tap.
        #expect(!EdgeHoldPolicy.shouldFireTap(duration: 0.7, travel: 0.0,
                                              optionHeld: true, alreadyFired: false,
                                              blocked: false))
        // Real along-edge travel belonged to the swipe path / momentum.
        #expect(!EdgeHoldPolicy.shouldFireTap(duration: 0.15, travel: 0.03,
                                              optionHeld: true, alreadyFired: false,
                                              blocked: false))
        #expect(!EdgeHoldPolicy.shouldFireTap(duration: 0.15, travel: 0.0,
                                              optionHeld: false, alreadyFired: false,
                                              blocked: false))
        #expect(!EdgeHoldPolicy.shouldFireTap(duration: 0.15, travel: 0.0,
                                              optionHeld: true, alreadyFired: true,
                                              blocked: false))
        #expect(!EdgeHoldPolicy.shouldFireTap(duration: 0.15, travel: 0.0,
                                              optionHeld: true, alreadyFired: false,
                                              blocked: true))
    }
}

@Suite("Stroke accumulator")
struct StrokeAccumulatorTests {
    @Test func staysUnclaimedForTapAndClaimsOnceOnTravel() {
        var accumulator = StrokeAccumulator(start: SymbolPoint(x: 0.5, y: 0.5))
        #expect(!accumulator.claimed)
        // Sub-spacing jitter is ignored.
        let jitterClaimed = accumulator.append(SymbolPoint(x: 0.5001, y: 0.5))
        #expect(!jitterClaimed)
        #expect(accumulator.points.count == 1)
        // Movement below the claim distance appends but stays unclaimed.
        let firstMoveClaimed = accumulator.append(SymbolPoint(x: 0.51, y: 0.5))
        #expect(!firstMoveClaimed)
        #expect(!accumulator.claimed)
        #expect(accumulator.points.count == 2)
        // Crossing the claim distance reports the claim exactly once.
        let crossing = accumulator.append(SymbolPoint(x: 0.521, y: 0.5))
        #expect(crossing)
        #expect(accumulator.claimed)
        let later = accumulator.append(SymbolPoint(x: 0.54, y: 0.5))
        #expect(!later)
        #expect(accumulator.points.count == 4)
    }

    @Test func returningToStartStillClaimed() {
        var accumulator = StrokeAccumulator(start: SymbolPoint(x: 0.5, y: 0.5))
        let crossed = accumulator.append(SymbolPoint(x: 0.53, y: 0.5))
        #expect(crossed)
        #expect(accumulator.claimed)
        let back = accumulator.append(SymbolPoint(x: 0.5, y: 0.5))
        #expect(!back)
        #expect(accumulator.claimed)
        #expect(accumulator.points.count == 3)
    }
}

private extension RecognitionResult {
    var matchedDistance: Double? {
        if case .matched(_, let distance) = self { return distance }
        return nil
    }
}

private func recognizeIndex(_ stroke: SymbolStroke, _ symbols: [SavedSymbol]) -> Int? {
    if case .matched(let index, _) = StrokeRecognizer.recognize(stroke, symbols: symbols) {
        return index
    }
    return nil
}

@Suite("Lock-screen media policy")
struct LockScreenPolicyTests {
    @Test func lockScreenAllowsOnlyMediaTransport() {
        for corner in CornerAction.allCases {
            let allowed = corner == .playPause || corner == .previousTrack
                || corner == .nextTrack || corner == .volume
            #expect(LockScreenPolicy.allows(corner: corner) == allowed,
                    "\(corner) lock-screen allowance")
        }
        for secondary in SecondaryEdgeAction.allCases {
            let allowed = secondary == .playPause || secondary == .mute
                || secondary == .keyboardToggle
            #expect(LockScreenPolicy.allows(secondary: secondary) == allowed,
                    "\(secondary) lock-screen allowance")
        }
        for edge in EdgeAction.allCases {
            // Continuous actions stay off while locked: writes are
            // accepted by the system, but no HUD can be formed over the
            // lock screen, so there is no visual feedback (probe
            // 2027-01-02, corrected reading). Volume was briefly enabled
            // on a misread probe result and reverted at user's direction.
            #expect(!LockScreenPolicy.allows(edge: edge), "\(edge) should be blocked while locked")
        }
    }

    @Test func lockStateReadsSessionDictionary() {
        #expect(!LockScreenState.isLocked(session: nil))
        #expect(!LockScreenState.isLocked(session: [:]))
        #expect(!LockScreenState.isLocked(session: ["CGSSessionScreenIsLocked": false]))
        #expect(LockScreenState.isLocked(session: ["CGSSessionScreenIsLocked": true]))
    }

    @Test func lockScreenBrightnessIsClampedToAtLeastOnePercent() {
        #expect(LockScreenPolicy.minimumBrightness == 0.01)
        #expect(LockScreenPolicy.clampedBrightness(0) == 0.01)
        #expect(LockScreenPolicy.clampedBrightness(0.005) == 0.01)
        #expect(LockScreenPolicy.clampedBrightness(0.01) == 0.01)
        #expect(LockScreenPolicy.clampedBrightness(0.5) == 0.5)
        #expect(LockScreenPolicy.clampedBrightness(1) == 1)
        #expect(LockScreenPolicy.clampedBrightness(1.5) == 1)
    }

    @Test func fnGateUsesFlagFallbackOnlyOnLockScreen() {
        // `CGEventSource.keyState` for Fn reports released on the lock
        // screen, but the combined-session flags still carry Fn there.
        #expect(ActivationKeyState.fnHeld(keyState: true, flags: [], screenLocked: false))
        #expect(ActivationKeyState.fnHeld(keyState: false, flags: [.maskSecondaryFn], screenLocked: true))
        // Outside the lock screen function-key events can leave the Fn flag
        // set without Fn held, so it must not satisfy the gate.
        #expect(!ActivationKeyState.fnHeld(keyState: false, flags: [.maskSecondaryFn], screenLocked: false))
        #expect(!ActivationKeyState.fnHeld(keyState: false, flags: [.maskAlternate], screenLocked: true))
        #expect(!ActivationKeyState.fnHeld(keyState: false, flags: [], screenLocked: true))
    }
}
