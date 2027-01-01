import AppKit
import CoreGraphics
import Foundation

enum HardwareRefreshPolicy {
    /// DisplayServices' brightness getter is only safe while the session is
    /// unlocked and a display is awake, and while the 0% blackout cover owns
    /// the built-in panel it must not be read back over the desired sub-1%
    /// level.
    static func canReadBuiltin(screenLocked: Bool, displayAsleep: Bool,
                               blackoutActive: Bool) -> Bool {
        !screenLocked && !displayAsleep && !blackoutActive
    }

    /// A background DDC read is only still valid if no write happened since
    /// it started and the screen has not locked or slept while it ran.
    static func shouldAdoptExternalReading(currentVersion: UInt64, readingVersion: UInt64,
                                           screenLocked: Bool, displayAsleep: Bool) -> Bool {
        currentVersion == readingVersion && !screenLocked && !displayAsleep
    }

    /// Poll ("hardware keys") readbacks are adopted only once EdgePilot's
    /// own brightness writes have aged out. With auto-brightness off,
    /// CoreBrightness snaps sub-1/16 setpoints up to 0.0625 within
    /// ~0.1-0.6 s of a write (probed live); adopting that snap during or
    /// just after a lowering gesture pulled the seed back to 6% and made
    /// the level jump up while the user was lowering it.
    static let pollAdoptionGrace: TimeInterval = 2.0

    static func shouldAdoptPollReading(secondsSinceOwnWrite: TimeInterval) -> Bool {
        secondsSinceOwnWrite >= pollAdoptionGrace
    }
}

extension AppDelegate {
    func persistDisplayLevels() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: displayLevels.map { (String($0.key), $0.value) }),
            forKey: "edgePilotDisplayBrightness")
    }

    /// Event-driven refresh of the values macOS can change behind EdgePilot's
    /// back: Mac brightness/keyboard keys, Control Center, lock/wake, and
    /// switching back from another app or the Devices page.
    func refreshHardwareState(reason: String, updateHUD: Bool = true) {
        guard !screenIsLocked, !WallpaperTheme.displayIsAsleep() else { return }
        refreshKeyboardFromHardware(reason: reason, updateHUD: updateHUD)
        refreshBuiltinBrightness(reason: reason, updateHUD: updateHUD)
        refreshExternalBrightness(reason: reason, updateHUD: updateHUD)
    }

    /// Hardware, audio, and the visible Devices page. Used for unlock, wake,
    /// activation, display/audio device changes, and the Devices refresh.
    func refreshSystemState(reason: String, updateHUD: Bool = true) {
        refreshHardwareState(reason: reason, updateHUD: updateHUD)
        refreshAudioState(reason: reason, updateHUD: updateHUD)
        scheduleDevicesPageRefresh()
    }

    func scheduleSystemRefresh(reason: String, delay: TimeInterval = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.refreshSystemState(reason: reason)
        }
    }

    func refreshAudioState(reason: String, updateHUD: Bool) {
        let previousVolume = currentVolume
        let previousSymbol = currentOutputSymbol
        // A queued EdgePilot write (still draining to CoreAudio) is newer
        // than a live scalar read, so keep the cached desired volume then.
        let writePending = SystemActions.volumeWritePending
        refreshOutputDeviceInfo(includeVolume: false)
        let live = writePending ? currentVolume : (SystemActions.currentVolume() ?? currentVolume)
        let volume = min(1, max(0, live))
        let changed = abs(volume - previousVolume) > 0.001
        currentVolume = volume
        if changed {
            UserDefaults.standard.set(volume, forKey: "edgePilotVolume")
            Log.lifecycle("Synced output volume \(String(format: "%.3f", volume)) (\(reason))")
        }
        refreshChipMeters()
        if updateHUD, !screenIsLocked {
            let symbol = volume <= 0.001 ? "speaker.slash.fill" : currentOutputSymbol
            levelHUD.refreshVolume(symbol: symbol, value: volume)
        }
        if changed || previousSymbol != currentOutputSymbol {
            Log.lifecycle("Synced audio output \(currentOutputName ?? "unknown") (\(reason))")
        }
    }

    func refreshKeyboardFromHardware(reason: String, updateHUD: Bool) {
        guard let live = keyboardBrightness.level(),
              let adopted = KeyboardBrightness.adoptedLevel(existing: currentKeyboard, live: live)
        else { return }
        currentKeyboard = adopted
        UserDefaults.standard.set(adopted, forKey: "edgePilotKeyboard")
        refreshChipMeters()
        if updateHUD, !screenIsLocked {
            levelHUD.refreshLevel(symbol: "light.max", value: adopted, kind: .keyboard)
        }
        Log.lifecycle("Synced keyboard brightness \(String(format: "%.3f", adopted)) (\(reason))")
    }

    func refreshBuiltinBrightness(reason: String, updateHUD: Bool) {
        guard let builtin = DisplayBrightness.activeDisplays().first(where: \.isBuiltin) else { return }
        guard HardwareRefreshPolicy.canReadBuiltin(
            screenLocked: screenIsLocked,
            displayAsleep: WallpaperTheme.displayIsAsleep(),
            blackoutActive: brightnessBlackout.isActive) else { return }
        guard let live = DisplayBrightness.builtinLevel(builtin.id) else { return }
        adoptLiveBrightness(displayID: builtin.id, live: Double(live),
                            reason: reason, updateHUD: updateHUD)
    }

    /// Applies one live reading through the guarded adoption policy. Returns
    /// true only when the cached desired level actually changed.
    @discardableResult
    func adoptLiveBrightness(displayID: CGDirectDisplayID, live: Double,
                             reason: String, updateHUD: Bool) -> Bool {
        // Poll readbacks right after our own writes are snap artifacts
        // (sub-1/16 setpoints snapped to 0.0625 with auto-brightness off);
        // adopting them would jump the seed back to 6% mid-lowering.
        if reason == "hardware keys",
           !HardwareRefreshPolicy.shouldAdoptPollReading(
               secondsSinceOwnWrite: Date().timeIntervalSince(lastBrightnessWriteAt)) {
            return false
        }
        let builtin = CGDisplayIsBuiltin(displayID) != 0
        let existing = builtin ? currentBrightness : displayLevels[displayID]
        guard let adopted = DisplayBrightness.adoptedBrightness(
            existing: existing,
            live: live,
            builtin: builtin,
            blackoutActive: builtin && brightnessBlackout.isActive) else { return false }
        if builtin {
            if brightnessBlackout.isActive, adopted >= DisplayBrightness.blackoutReleaseLevel {
                brightnessBlackout.dismiss()
            }
            currentBrightness = adopted
            UserDefaults.standard.set(adopted, forKey: "edgePilotBrightness")
        }
        displayLevels[displayID] = adopted
        persistDisplayLevels()
        refreshChipMeters()
        if updateHUD, !screenIsLocked {
            levelHUD.refreshLevel(symbol: Self.brightnessSymbol(for: displayID),
                                  value: adopted, kind: .brightness)
        }
        Log.lifecycle("Synced brightness \(String(format: "%.3f", adopted)) for display \(displayID) (\(reason))")
        return true
    }

    /// Sync read for the display a brightness swipe is aimed at. External
    /// monitors use a DDC round trip, so this happens once at gesture start
    /// (cursor already frozen) rather than on every frame.
    func refreshBrightnessTargetForGestureStart(_ displayID: CGDirectDisplayID) {
        let builtin = CGDisplayIsBuiltin(displayID) != 0
        if builtin {
            guard HardwareRefreshPolicy.canReadBuiltin(
                screenLocked: screenIsLocked,
                displayAsleep: WallpaperTheme.displayIsAsleep(),
                blackoutActive: brightnessBlackout.isActive) else { return }
        }
        guard let live = DisplayBrightness.liveLevel(displayID) else { return }
        adoptLiveBrightness(displayID: displayID, live: live,
                            reason: "gesture start", updateHUD: false)
    }

    func refreshExternalBrightness(reason: String, updateHUD: Bool = true) {
        if externalBrightnessRefreshInFlight {
            externalBrightnessRefreshRequested = true
            return
        }
        let ids = DisplayBrightness.activeDisplays().filter { !$0.isBuiltin }.map(\.id)
        guard !ids.isEmpty else { return }
        externalBrightnessRefreshInFlight = true
        DisplayBrightness.refreshExternalLevels(ids) { [weak self] readings in
            guard let self else { return }
            self.externalBrightnessRefreshInFlight = false
            let asleep = WallpaperTheme.displayIsAsleep()
            var changed = false
            for reading in readings {
                guard HardwareRefreshPolicy.shouldAdoptExternalReading(
                    currentVersion: DisplayBrightness.version(of: reading.id),
                    readingVersion: reading.version,
                    screenLocked: self.screenIsLocked,
                    displayAsleep: asleep) else { continue }
                if self.adoptLiveBrightness(displayID: reading.id, live: reading.level,
                                            reason: reason, updateHUD: updateHUD) {
                    changed = true
                }
            }
            if changed {
                self.scheduleDevicesPageRefresh()
            }
            if self.externalBrightnessRefreshRequested {
                self.externalBrightnessRefreshRequested = false
                self.refreshExternalBrightness(reason: reason, updateHUD: updateHUD)
            }
        }
    }

    func scheduleDevicesPageRefresh() {
        guard selectedPage == "Devices", content != nil,
              window?.isVisible == true, !showingWelcome else { return }
        guard !devicesPageRefreshScheduled else { return }
        devicesPageRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.devicesPageRefreshScheduled = false
            guard self.selectedPage == "Devices", self.content != nil,
                  self.window?.isVisible == true, !self.showingWelcome else { return }
            self.rebuildSettingsPreservingScroll()
        }
    }

    func refreshVisibleMediaHUD() {
        guard !screenIsLocked, !practiceModeEnabled,
              Date().timeIntervalSince(mediaScrubLastDeltaAt) > 0.4,
              let timeText = MediaActions.cachedTimeText,
              let fraction = MediaActions.cachedFraction else { return }
        levelHUD.refreshScrub(valueText: timeText, fill: fraction)
    }

    // MARK: Mac brightness/keyboard key HUD sync

    /// Watches the built-in display and keyboard light only while the HUD is
    /// showing that kind of level. Mac brightness/keyboard keys change the
    /// hardware without a public notification, so compare against live values
    /// on this short-lived timer instead of polling at startup or forever.
    func updateVisibleHardwareHUDPolling() {
        guard !practiceModeEnabled,
              let kind = levelHUD.visibleKind,
              kind == .brightness || kind == .keyboard else {
            stopVisibleHardwareHUDPolling()
            return
        }
        guard hardwareHUDPollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pollVisibleHardwareHUD() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hardwareHUDPollTimer = timer
    }

    func stopVisibleHardwareHUDPolling() {
        hardwareHUDPollTimer?.invalidate()
        hardwareHUDPollTimer = nil
    }

    /// While EdgePilot's own sub-1/16 brightness is on screen, re-write it
    /// at poll cadence so CoreBrightness cannot snap the setpoint up to
    /// 0.0625 between gesture writes (auto-brightness off; probed live).
    /// Returns true when a pin write happened and the poll readback should
    /// be skipped this tick.
    @discardableResult
    func pinSubStepBrightnessIfNeeded() -> Bool {
        guard !brightnessBlackout.isActive,
              currentBrightness >= DisplayBrightness.blackoutEngageLevel,
              currentBrightness < 0.0625,
              Date().timeIntervalSince(lastBrightnessWriteAt)
                  < HardwareRefreshPolicy.pollAdoptionGrace,
              let builtin = DisplayBrightness.activeDisplays().first(where: \.isBuiltin),
              DisplayBrightness.set(builtin.id,
                                    DisplayBrightness.hardwareLevel(for: currentBrightness,
                                                                    builtin: true))
        else { return false }
        lastBrightnessWriteAt = Date()
        return true
    }

    func pollVisibleHardwareHUD() {
        guard hasCompletedLaunch, !screenIsLocked, !practiceModeEnabled,
              !WallpaperTheme.displayIsAsleep(),
              let kind = levelHUD.visibleKind else { return }
        switch kind {
        case .brightness:
            if !pinSubStepBrightnessIfNeeded() {
                refreshBuiltinBrightness(reason: "hardware keys", updateHUD: true)
            }
        case .keyboard:
            refreshKeyboardFromHardware(reason: "hardware keys", updateHUD: true)
        default:
            stopVisibleHardwareHUDPolling()
        }
    }

    @objc func screenParametersChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.refreshSystemState(reason: "display configuration changed")
        }
    }
}
