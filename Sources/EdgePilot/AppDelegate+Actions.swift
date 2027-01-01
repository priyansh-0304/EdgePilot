import AppKit
import CoreGraphics

extension AppDelegate {
    func runCornerAction(_ corner: TrackpadCorner) {
        guard let action = cornerAssignments[corner] else { return }
        if screenIsLocked, !LockScreenPolicy.allows(corner: action) {
            Log.input("Blocked corner action \(action.rawValue) on the lock screen")
            return
        }
        lastGestureAt = Date()
        if practiceModeEnabled {
            inputStatus.stringValue = "Practice: \(action.title)"
            inputHUD.showMessage(action.title, symbolName: action.symbol)
            return
        }
        switch action {
        case .showDesktop:
            inputStatus.stringValue = postShowDesktopShortcut() ? "Show Desktop" : "Could not trigger Show Desktop"
        case .application:
            guard let path = cornerApplications[corner] else {
                inputStatus.stringValue = "Choose an app for this corner"
                return
            }
            let name = Self.applicationName(for: path)
            if !FileManager.default.fileExists(atPath: path) {
                inputStatus.stringValue = "\(name) could not be found"
            } else if NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
                inputStatus.stringValue = "Opened \(name)"
            } else {
                inputStatus.stringValue = "Could not open \(name)"
            }
        case .missionControl:
            if DockCommand.send("com.apple.expose.awake") {
                inputStatus.stringValue = "Mission Control"
            } else {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"),
                    configuration: NSWorkspace.OpenConfiguration())
                inputStatus.stringValue = "Mission Control"
            }
        case .appExpose:
            inputStatus.stringValue = postApplicationWindows() ? "App Exposé" : "Allow Accessibility for App Exposé"
        case .lockScreen:
            lockScreen()
            inputStatus.stringValue = "Locked"
        case .screenshot:
            inputStatus.stringValue = takeScreenshot() ?? "Allow Accessibility for screenshots"
        case .sleepDisplay:
            sleepDisplay()
            inputStatus.stringValue = "Display sleeping"
        case .micMute:
            if let muted = SystemActions.toggleInputMute() {
                inputStatus.stringValue = muted ? "Microphone muted" : "Microphone on"
            } else {
                inputStatus.stringValue = "No microphone volume control"
            }
        case .volume:
            toggleMute(position: volumeControlEdge)
        case .previousTrack:
            if MediaActions.skip(forward: false, lockSafe: screenIsLocked) {
                inputStatus.stringValue = "Previous track"
            } else {
                reportFailure("Allow Accessibility for track keys",
                              lockedMessage: "Previous track unavailable on the lock screen",
                              symbol: "backward.end.fill", position: .right)
            }
        case .nextTrack:
            if MediaActions.skip(forward: true, lockSafe: screenIsLocked) {
                inputStatus.stringValue = "Next track"
            } else {
                reportFailure("Allow Accessibility for track keys",
                              lockedMessage: "Next track unavailable on the lock screen",
                              symbol: "forward.end.fill", position: .right)
            }
        case .playPause:
            if MediaActions.playPause(lockSafe: screenIsLocked) {
                inputStatus.stringValue = "Play / pause"
            } else {
                reportFailure("Allow Accessibility for media keys",
                              lockedMessage: "Play/pause unavailable on the lock screen",
                              symbol: "playpause.fill", position: .right)
            }
        case .tileLeft:
            runTiling(.leftHalf, success: "Tiled left", symbol: action.symbol)
        case .tileRight:
            runTiling(.rightHalf, success: "Tiled right", symbol: action.symbol)
        case .maximize:
            runTiling(.maximize, success: "Maximized", symbol: action.symbol)
        case .restoreWindow:
            runTiling(.restore, success: "Window restored", symbol: action.symbol)
        case .off:
            break
        }
    }

    /// Window tiling needs Accessibility and a non-full-screen window; the
    /// failure HUD names whichever is missing.
    @discardableResult
    func runTiling(_ target: WindowTiler.Target, success: String, symbol: String) -> Bool {
        // Tiling EdgePilot itself must keep the green button useful: the
        // frame from before the tile becomes the zoom restore point, so one
        // click returns exactly there instead of zooming from the half frame.
        let tilesOwnWindow = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            == Bundle.main.bundleIdentifier
        let previousFrame = tilesOwnWindow ? window.frame : nil
        if WindowTiler.apply(target) {
            if tilesOwnWindow {
                if target == .restore {
                    preZoomFrame = nil
                    zoomedFrame = nil
                } else if let previousFrame {
                    preZoomFrame = previousFrame
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.zoomedFrame = self.window.frame
                    }
                }
            }
            inputStatus.stringValue = success
            return true
        } else {
            reportFailure("Allow Accessibility for window tiling",
                          symbol: symbol, position: .right)
            return false
        }
    }

    /// App Exposé is a Dock command; the Control-Down key equivalent only
    /// works with Accessibility consent and is kept as a fallback.
    func postApplicationWindows() -> Bool {
        if DockCommand.send("com.apple.expose.front.awake") { return true }
        guard AXIsProcessTrusted(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 125, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 125, keyDown: false) else { return false }
        down.flags = .maskControl
        up.flags = .maskControl
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    func lockScreen() {
        typealias Lock = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
           let symbol = dlsym(handle, "SACLockScreenImmediate") {
            _ = unsafeBitCast(symbol, to: Lock.self)()
            return
        }
        sleepDisplay()
    }

    /// Post the system screenshot shortcut rather than running
    /// `screencapture`: it follows the person's Screenshot settings (file or
    /// clipboard), display choice, and filename scheme. The capture tool
    /// silently writes nothing when the app lacks Screen Recording permission,
    /// so success is reported only when the shortcut can actually be posted.
    func takeScreenshot() -> String? {
        guard AXIsProcessTrusted(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 20, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 20, keyDown: false) else {
            Log.failure("Screenshot unavailable: Accessibility not granted")
            return nil
        }
        down.flags = [.maskCommand, .maskShift]
        up.flags = [.maskCommand, .maskShift]
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        let target = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "target")
        Log.input("Screenshot shortcut posted, target \(target ?? "file")")
        return target == "clipboard" ? "Screenshot copied" : "Screenshot saved"
    }

    func sleepDisplay() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do {
            try process.run()
        } catch {
            Log.failure("Sleep display failed: \(error.localizedDescription)")
        }
    }

    var volumeControlEdge: Edge {
        Edge.allCases.first(where: { assignments[$0] == .volume }) ?? .right
    }

    func toggleMute(position: Edge) {
        guard let level = SystemActions.currentOutputLevel() else {
            reportFailure("Output device has no scalar volume control",
                          lockedMessage: "Mute/unmute unavailable on the lock screen",
                          symbol: "speaker.slash.fill", position: position)
            return
        }
        switch SystemActions.muteToggle(volume: level.volume,
                                        isMuted: level.muted,
                                        rememberedVolume: volumeBeforeMute) {
        case .mute(let previous):
            volumeBeforeMute = previous
            // Use the hardware mute flag so the Mac's own volume keys can
            // unmute and adjust the level normally. Zeroing only the scalar
            // left the keys unable to bring sound back; fall back to that
            // only for devices without a settable mute property.
            if !SystemActions.setOutputMuted(true) {
                guard SystemActions.setVolume(0) else {
                    reportFailure("Output device has no scalar volume control",
                                  lockedMessage: "Mute/unmute unavailable on the lock screen",
                                  symbol: "speaker.slash.fill", position: position)
                    return
                }
            }
            currentVolume = 0
            UserDefaults.standard.set(0.0, forKey: "edgePilotVolume")
            if !screenIsLocked {
                levelHUD.show(symbol: "speaker.slash.fill", value: 0, position: position, kind: .volume)
            }
            inputStatus.stringValue = "Muted"
        case .unmute(let target):
            guard SystemActions.setVolume(target) else {
                reportFailure("Output device has no scalar volume control",
                              lockedMessage: "Mute/unmute unavailable on the lock screen",
                              symbol: currentOutputSymbol, position: position)
                return
            }
            currentVolume = target
            UserDefaults.standard.set(target, forKey: "edgePilotVolume")
            if !screenIsLocked {
                levelHUD.show(symbol: currentOutputSymbol, value: target, position: position, kind: .volume)
            }
            inputStatus.stringValue = "Unmuted"
        }
        refreshChipMeters()
    }

    // MARK: Audio output device

    static func outputSymbol(for device: SystemActions.OutputDevice) -> String {
        let name = device.name.lowercased()
        if name.contains("airpod") { return "airpods" }
        if name.contains("headphone") || name.contains("earphone") { return "headphones" }
        if name.contains("display") || name.contains("hdmi") || name.contains("tv") { return "tv" }
        // Bluetooth transport ('blue') with no better hint: headphones icon
        // reads better than a speaker for wireless audio gear.
        if device.transportType == 0x626c7565 { return "headphones" }
        return "speaker.wave.2.fill"
    }

    /// Brightness glyph: a filled sun for the built-in panel, a monitor for
    /// external displays. The symbol alone says which kind of screen is
    /// changing; no display name is needed because the cursor is already
    /// on that screen.
    static func brightnessSymbol(for id: CGDirectDisplayID) -> String {
        CGDisplayIsBuiltin(id) != 0 ? "sun.max.fill" : "display"
    }

    /// Option-secondary on a volume edge: step to the next output device and
    /// make it the system default, one device per swipe.
    func switchAudioOutput(position: Edge) {
        let devices = SystemActions.outputDevices()
        guard devices.count > 1 else {
            reportFailure("Only one audio output is available",
                          symbol: currentOutputSymbol, position: position)
            return
        }
        let currentID = SystemActions.currentOutputDevice()?.id
        let index = devices.firstIndex(where: { $0.id == currentID }) ?? -1
        let next = devices[(index + 1) % devices.count]
        guard SystemActions.setDefaultOutputDevice(next.id) else {
            reportFailure("Could not switch audio output", symbol: "speaker.wave.3.fill",
                          position: position)
            return
        }
        refreshOutputDeviceInfo()
        currentVolume = SystemActions.currentVolume() ?? currentVolume
        levelHUD.show(symbol: currentOutputSymbol, value: currentVolume, position: position, kind: .volume)
        refreshChipMeters()
        hapticGeneric()
        Log.lifecycle("Switched audio output to \(next.name)")
    }

    // MARK: Haptics

    func hapticTick(action: EdgeAction, level: Double) {
        // Practice uses the same ticks so sensitivity can be judged by feel;
        // they still respect the Haptics switch.
        guard hapticsEnabled else { return }
        // Below 1% there is no tick; reaching 1% is the last step that does.
        // Record the sub-1% state so climbing back to 1% still ticks.
        if level < 0.01 {
            lastHapticLevels[action] = 0
            return
        }
        // 1% detents: 5% meant a very slow move changed the level but never
        // crossed a detent, so low volume/brightness swipes felt silent.
        let quantized = (level * 100).rounded() / 100
        guard lastHapticLevels[action] != quantized else { return }
        // A fast swipe changes more than 1% per frame; without a rate cap the
        // trackpad buzzes continuously and the ticks feel much stronger than
        // the old AppKit feedback. Slow drags still tick at every 1% step.
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastHapticAt[action], now - last < 0.03 { return }
        lastHapticAt[action] = now
        lastHapticLevels[action] = quantized
        let atEdge = level >= 0.999
        // Pattern 1 is the lightest actuator click; use it for ordinary steps
        // and reserve 2 for the ends of the range. MTActuator works from a
        // background app, where the public performer was silent.
        let pattern: Int32 = atEdge ? 2 : 1
        guard !rawTouchMonitor.actuateHaptic(pattern) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(
            atEdge ? .generic : .levelChange, performanceTime: .now)
    }

    func hapticStep() {
        guard hapticsEnabled, !practiceModeEnabled else { return }
        guard !rawTouchMonitor.actuateHaptic(1) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Media scrubs are batched like level changes; tick each visible step,
    /// capped so a fast flick does not turn into a continuous buzz. Practice
    /// previews use the same tick.
    func hapticScrub() {
        guard hapticsEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastHapticAt[.media], now - last < 0.03 { return }
        lastHapticAt[.media] = now
        guard !rawTouchMonitor.actuateHaptic(1) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    func hapticGeneric() {
        guard hapticsEnabled, !practiceModeEnabled else { return }
        guard !rawTouchMonitor.actuateHaptic(2) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    // MARK: Recently-used app order for the switcher correction

    func postShowDesktopShortcut() -> Bool {
        // Use Dock's Show Desktop command directly. The keyboard shortcut can
        // be disabled in Mission Control settings and posting key events also
        // depends on Accessibility consent, so it is only a fallback.
        if DockCommand.send("com.apple.showdesktop.awake") { return true }

        guard MediaActions.canPostKeys else {
            Log.input("Show Desktop unavailable: Dock command missing and Accessibility not granted")
            return false
        }

        let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys")
        guard let shortcut = hotKeys?["36"] as? [String: Any],
              (shortcut["enabled"] as? NSNumber)?.boolValue == true,
              let value = shortcut["value"] as? [String: Any],
              let parameters = value["parameters"] as? [NSNumber],
              parameters.count >= 3,
              parameters[1].uint32Value <= 127 else {
            Log.input("Show Desktop unavailable: no enabled system shortcut and Dock command missing")
            return false
        }

        let keyCode = CGKeyCode(parameters[1].uint32Value)
        var flags = CGEventFlags(rawValue: UInt64(parameters[2].uintValue))

        // On keyboards that use the top row for hardware controls, F11 needs
        // the Fn modifier to reach the system shortcut.
        if keyCode == 103 && !UserDefaults.standard.bool(forKey: "com.apple.keyboard.fnState") {
            flags.insert(.maskSecondaryFn)
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        Log.input("Posted Show Desktop shortcut, keycode \(keyCode), flags \(flags.rawValue)")
        return true
    }

    func applyInput(edge: Edge, delta: Double, isMomentum: Bool = false) {
        // Practice previews run on their own monitor with input switched off.
        guard inputEnabled || practiceModeEnabled,
              !inputSuspendedForBlacklist, let action = assignments[edge] else { return }
        // Second gate (the raw monitor already refuses gated contacts, and
        // the pointer fallback needs its own check). Practice previews stay
        // ungated so the gesture can be tried without holding a key.
        if !practiceModeEnabled, !activationKeyHeld() { return }
        // The app switcher's own synthetic Tabs count as typing; ignore the
        // guard while its suppression window is active (see RawTouchMonitor).
        if typingRecently(), Date() > rawTouchMonitor.suppressTypingUntil { return }
        let modifierFlags = CGEventSource.flagsState(.combinedSessionState)
        // While locked, only the lock-safe secondary may run. Continuous
        // gestures stay off: writes are accepted by the system, but no HUD
        // can be formed over the lock screen (probe 2027-01-02, corrected:
        // the .statusBar panel seen was displayed mostly before the lock
        // took effect; fully-locked panels are not visible), so there is
        // no visual feedback for a continuous change.
        if screenIsLocked {
            guard !isMomentum, !practiceModeEnabled,
                  modifierFlags.contains(.maskAlternate),
                  LockScreenPolicy.allows(secondary: effectiveSecondary(for: edge)),
                  !secondaryFiredEdges.contains(edge) else { return }
            secondaryFiredEdges.insert(edge)
            lastGestureAt = Date()
            runSecondaryAction(edge: edge)
            return
        }
        lastGestureAt = Date()
        // Freeze on every applied delta as well as on edge presence, so a
        // missed presence transition cannot let the pointer drift mid-swipe.
        // Momentum is synthetic and runs after the finger lifts; freezing for
        // it re-arms the guard after the presence release, leaving the cursor
        // stuck until the watchdog (the 2–4 s freeze reported after flicks).
        if !isMomentum, inputEnabled, !usingPointerFallback { cursorGuard.freeze() }
        if !isMomentum { cancelMomentum(edge) }
        // Option + swipe fires the edge's secondary action once per touch
        // instead of the continuous adjustment.
        if !isMomentum, modifierFlags.contains(.maskAlternate) {
            guard !secondaryFiredEdges.contains(edge) else { return }
            secondaryFiredEdges.insert(edge)
            runSecondaryAction(edge: edge)
            return
        }
        // App switcher is a live session rather than a one-shot: Command is
        // held while the finger moves, so Tab steps update the system
        // switcher in place and releasing on lift opens the highlighted app.
        if action == .appSwitcher {
            if practiceModeEnabled {
                guard !discreteFiredEdges.contains(edge) else { return }
                discreteFiredEdges.insert(edge)
                previewInput(action: action, edge: edge, scaled: delta)
            } else {
                appSwitcher.step(edge: edge, delta: delta)
            }
            return
        }
        var scaled = delta * sensitivity * (edgeMultipliers[edge] ?? 1)
        if !isMomentum { scaled *= velocityBoost(edge: edge, delta: delta) }
        // Shift + swipe is the fine adjustment (quarter steps).
        if modifierFlags.contains(.maskShift) { scaled *= 0.25 }
        if invertedEdges.contains(edge) { scaled = -scaled }

        // Undo / Redo tracks direction for the whole touch so reversing in
        // place fires the opposite command instead of latching until lift.
        if action == .undoRedo {
            guard !isMomentum else { return }
            if !practiceModeEnabled, !MediaActions.canPostKeys {
                reportFailure("Allow Accessibility for Undo / Redo",
                              symbol: UndoRedoCommand.undo.symbol, position: edge)
                return
            }
            // The pointer fallback has no lift or presence callback; there a
            // gap between deltas marks a fresh gesture (as it already does
            // for the continuous actions below), so a tracker latched by the
            // previous pass cannot swallow same-direction swipes. The raw
            // path resets on lift and presence end instead, keeping one
            // command per direction per touch.
            if usingPointerFallback {
                let now = Date()
                if now.timeIntervalSince(undoRedoLastDeltaAt[edge] ?? .distantPast) > 0.3 {
                    undoRedoTrackers.removeValue(forKey: edge)
                }
                undoRedoLastDeltaAt[edge] = now
            }
            var tracker = undoRedoTrackers[edge] ?? UndoRedoGestureTracker()
            guard let command = tracker.consume(rawDelta: delta,
                                                inverted: invertedEdges.contains(edge)) else {
                undoRedoTrackers[edge] = tracker
                return
            }
            undoRedoTrackers[edge] = tracker
            if practiceModeEnabled {
                levelHUD.showConfirmation(symbol: command.symbol, valueText: command.title,
                                          position: edge)
                inputStatus.stringValue = "Practice: \(command.title)"
                return
            }
            guard postKeyCombo(keyCode: command.keyCode, flags: command.flags) else {
                undoRedoTrackers[edge] = UndoRedoGestureTracker()
                reportFailure("Allow Accessibility for Undo / Redo",
                              symbol: command.symbol, position: edge)
                return
            }
            // The posted shortcut must not look like human typing and latch
            // this same finger out as a palm before the next delta arrives.
            rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
            lastActionFailure = nil
            inputStatus.stringValue = command.title
            levelHUD.showConfirmation(symbol: command.symbol, valueText: command.title,
                                      position: edge)
            hapticGeneric()
            return
        }

        // One-shot actions latch until the finger lifts.
        if action.isDiscrete {
            guard !isMomentum, !discreteFiredEdges.contains(edge) else { return }
            discreteFiredEdges.insert(edge)
            if practiceModeEnabled {
                previewInput(action: action, edge: edge, scaled: scaled)
            } else {
                runDiscreteEdgeAction(action, edge: edge, scaled: scaled)
            }
            return
        }

        if practiceModeEnabled {
            previewInput(action: action, edge: edge, scaled: scaled)
            return
        }

        if !isMomentum {
            let now = Date()
            // The pointer fallback has no lift callback; a gap between deltas
            // marks a fresh gesture there, while the raw path clears the set
            // on lift so every touch refreshes even when it follows quickly.
            let idle = now.timeIntervalSince(hardwareGestureLastAt[edge] ?? .distantPast)
            hardwareGestureLastAt[edge] = now
            if hardwareRefreshedEdges.insert(edge).inserted || idle > 0.3 {
                switch action {
                case .volume:
                    refreshAudioState(reason: "gesture start", updateHUD: false)
                case .brightness:
                    if let displayID = DisplayBrightness.displayUnderCursor() {
                        if CGDisplayIsBuiltin(displayID) != 0 {
                            refreshBuiltinBrightness(reason: "gesture start", updateHUD: false)
                        } else {
                            refreshBrightnessTargetForGestureStart(displayID)
                        }
                    }
                case .keyboard:
                    refreshKeyboardFromHardware(reason: "gesture start", updateHUD: false)
                case .media:
                    mediaScrubPreview.reset(actual: MediaActions.cachedFraction)
                    // Stack seeks across touches while the activation key
                    // stays held; reset only on its release (or, in Always
                    // mode where no release fires, after a 3 s idle gap).
                    if !mediaScrubSessionActive
                        || (activationGate.mode == .always
                            && Date().timeIntervalSince(mediaScrubLastDeltaAt) > 3) {
                        mediaScrubSeekedSeconds = nil
                    }
                    mediaScrubSessionActive = true
                case .off, .undoRedo, .nextWindow, .previousWindow, .snippet, .emoji, .dictation, .appSwitcher:
                    break
                }
            }
        }

        switch action {
        case .volume:
            // Below 1% is the mute step, mirroring the brightness
            // blackout zone: 1% is the quietest audible level and
            // anything under it is silence.
            let rawLevel = min(1, max(0, currentVolume - scaled))
            let level = rawLevel < 0.01 ? 0 : rawLevel
            if SystemActions.setVolume(level) {
                currentVolume = level
                lastActionFailure = nil
                UserDefaults.standard.set(level, forKey: "edgePilotVolume")
                levelHUD.show(symbol: currentOutputSymbol, value: level, position: edge, kind: .volume)
                hapticTick(action: .volume, level: level)
            } else {
                reportFailure("Output device has no scalar volume control",
                              symbol: currentOutputSymbol, position: edge)
            }
        case .brightness:
            if let displayID = DisplayBrightness.displayUnderCursor() {
                let seed = displayLevels[displayID]
                    ?? DisplayBrightness.level(displayID)
                    ?? currentBrightness
                displayLevels[displayID] = seed
                let level = min(1, max(0, seed - scaled))
                let hardwareLevel = DisplayBrightness.hardwareLevel(
                    for: level, builtin: CGDisplayIsBuiltin(displayID) != 0)
                if DisplayBrightness.set(displayID, hardwareLevel) {
                    displayLevels[displayID] = level
                    if CGDisplayIsBuiltin(displayID) != 0 {
                        currentBrightness = level
                        lastBrightnessWriteAt = Date()
                        // The panel's own floor is still ~8 nits at 0. A
                        // click-through black cover gives the true "off"
                        // the brightness scale promises — engaged as soon
                        // as the level drops below 1% — and disappears
                        // with the process if anything goes wrong.
                        brightnessBlackout.setActive(DisplayBrightness.shouldBlackout(
                            for: level, currentlyActive: brightnessBlackout.isActive))
                    }
                    lastActionFailure = nil
                    UserDefaults.standard.set(level, forKey: "edgePilotBrightness")
                    UserDefaults.standard.set(
                        Dictionary(uniqueKeysWithValues: displayLevels.map { (String($0.key), $0.value) }),
                        forKey: "edgePilotDisplayBrightness")
                    levelHUD.show(symbol: Self.brightnessSymbol(for: displayID), value: level, position: edge, kind: .brightness)
                    hapticTick(action: .brightness, level: level)
                } else {
                    reportFailure("Display brightness control is unavailable",
                                  symbol: Self.brightnessSymbol(for: displayID), position: edge)
                }
            } else {
                reportFailure("Display brightness control is unavailable",
                              symbol: "sun.max.fill", position: edge)
            }
        case .keyboard:
            // Top-edge swipes run opposite to the horizontal edges so a
            // rightward swipe raises the keyboard light. Left and right edges
            // are swiped vertically, so their direction is reversed to keep a
            // downward swipe as "darker".
            let direction = (edge == .left || edge == .right) ? -scaled : scaled
            let level = min(1, max(0, currentKeyboard + direction))
            // Step the backlight immediately (fadeSpeed 0) like the secondary
            // keyboard toggle: the default fade ramps slowly from off, which
            // made the first upward swipe feel like it took a moment to light.
            var applied = keyboardBrightness.setWithFade(level, speed: 0)
            if !applied { applied = keyboardBrightness.set(level) }
            guard applied else {
                reportFailure("Keyboard light is unavailable",
                              symbol: "light.max", position: edge)
                return
            }
            // Hardware may clamp to a nonzero floor; show the real level so
            // the bar never claims a darker keyboard than the device reports.
            // Keep the *desired* level for accumulation though: below 1% the
            // hardware is sent exact 0 (off), and readback there would pin
            // the desired level at 0 so a slow swipe up could never relight.
            let actual = keyboardBrightness.level() ?? level
            currentKeyboard = level
            UserDefaults.standard.set(level, forKey: "edgePilotKeyboard")
            levelHUD.show(symbol: "light.max", value: actual, position: edge, kind: .keyboard)
            hapticTick(action: .keyboard, level: actual)
        case .media:
            mediaScrubLastDeltaAt = Date()
            _ = mediaScrubPreview.move(by: scaled)
            if let seekDelta = mediaScrubPreview.takeSeekDelta() {
                guard let applied = MediaActions.scrub(byFraction: seekDelta) else {
                    reportFailure("Allow Accessibility for browser media or Automation for Music and Spotify",
                                  symbol: "waveform", position: edge)
                    return
                }
                mediaScrubPreview.commitSeek(applied: applied)
                if let seconds = MediaActions.lastScrubSeconds {
                    mediaScrubSeekedSeconds = (mediaScrubSeekedSeconds ?? 0) + seconds
                }
                hapticScrub()
            }
            let fraction = mediaScrubPreview.fraction
            if let duration = MediaActions.displayedDuration {
                let position = fraction * duration
                levelHUD.showScrub(
                    valueText: "\(MediaActions.formatTime(position)) / \(MediaActions.formatTime(duration))",
                    fill: fraction, position: edge)
            } else {
                // No known duration: a progress bar would be fiction (the
                // preview fraction starts at an arbitrary mid-track). Show
                // the seconds actually seeked this swipe with an empty
                // track instead; arrows only until the first measurable
                // seek lands. The position query may still land mid-swipe,
                // switching the card to real times, which is fine.
                let valueText = mediaScrubSeekedSeconds.map { MediaActions.signedSeekText($0) }
                    ?? (scaled >= 0 ? "»" : "«")
                levelHUD.showScrub(valueText: valueText, fill: 0, position: edge, showsBar: false)
            }
            inputStatus.stringValue = scaled >= 0 ? "Scrubbing forward" : "Scrubbing backward"
        case .nextWindow, .previousWindow,
             .snippet, .emoji, .dictation, .undoRedo, .appSwitcher:
            break // handled above (discrete latch or live switcher)
        case .off: break
        }
        refreshChipMeters()
    }

    /// Fast flicks amplify: smoothed along-edge speed (fraction/sec) above
    /// the threshold boosts up to 3x. Slow drags stay at 1x.
    func velocityBoost(edge: Edge, delta: Double) -> Double {
        let now = Date()
        defer { edgeLastDeltaAt[edge] = now }
        guard let last = edgeLastDeltaAt[edge] else { return 1 }
        let interval = now.timeIntervalSince(last)
        guard interval > 0.001, interval < 1 else { return 1 }
        let smoothed = (edgeVelocities[edge] ?? 0) * 0.65 + (delta / interval) * 0.35
        edgeVelocities[edge] = smoothed
        let speed = abs(smoothed)
        return speed > 1.4 ? min(3, 1 + (speed - 1.4) * 0.9) : 1
    }

    func cancelMomentum(_ edge: Edge) {
        momentumTimers[edge]?.invalidate()
        momentumTimers.removeValue(forKey: edge)
        momentumVelocity.removeValue(forKey: edge)
    }

    /// After a flick lifts, keep applying the release velocity with decay
    /// (~0.4 s) like page-scroll momentum. Synthetic deltas skip the
    /// velocity boost and Option-secondary handling in `applyInput`.
    func startMomentum(edge: Edge, velocity: Double) {
        cancelMomentum(edge)
        guard abs(velocity) > 1.2 else { return }
        momentumVelocity[edge] = velocity
        let timer = Timer(timeInterval: 0.033, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, var current = self.momentumVelocity[edge] else { return }
                self.applyInput(edge: edge, delta: current * 0.033, isMomentum: true)
                current *= 0.80
                self.momentumVelocity[edge] = current
                if abs(current) < 0.3 { self.cancelMomentum(edge) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        momentumTimers[edge] = timer
    }

    /// Option-held swipe (or edge hold) runs this edge's chosen secondary
    /// action instead of the primary continuous adjustment.
    func runSecondaryAction(edge: Edge) {
        let secondary = effectiveSecondary(for: edge)
        if screenIsLocked, !LockScreenPolicy.allows(secondary: secondary) {
            Log.input("Blocked secondary action \(secondary.rawValue) on the lock screen")
            return
        }
        Log.lifecycle("Secondary \(secondary.rawValue) on \(edge.rawValue) (practice \(practiceModeEnabled))")
        lastGestureAt = Date()
        if practiceModeEnabled {
            inputStatus.stringValue = secondary == .off
                ? "Practice: No secondary action" : "Practice: \(secondary.rawValue)"
            inputHUD.showMessage(secondary.rawValue, symbolName: secondary.symbol)
            return
        }
        switch secondary {
        case .off:
            break
        case .mute:
            toggleMute(position: edge)
        case .darkMode:
            toggleDarkMode(edge: edge)
        case .keyboardToggle:
            // Trust the hardware, not the last value this app wrote. The
            // system brightness keys, the keyboard's idle timeout and
            // sleep/wake all change the backlight behind our back; a stale
            // cached level made the first hold ask for the state the keyboard
            // was already in, which read as "takes a few tries".
            let actual = keyboardBrightness.level() ?? currentKeyboard
            let target: Double = actual > 0.05 ? 0 : 1
            // Step the backlight instead of fading it (fadeSpeed 0), and
            // confirm immediately: HUD + haptic go out right after the
            // first set, so the toggle feels instant even while the
            // hardware catches up. The readback/retry below only guards
            // against a refused set.
            var applied = keyboardBrightness.setWithFade(target, speed: 0)
            if !applied { applied = keyboardBrightness.set(target) }
            currentKeyboard = target
            UserDefaults.standard.set(target, forKey: "edgePilotKeyboard")
            if !screenIsLocked {
                levelHUD.show(symbol: "light.max", value: target, position: edge, kind: .keyboard)
                hapticGeneric()
            }
            var readback = keyboardBrightness.level() ?? target
            // CoreBrightness can refuse a set that races the previous fade.
            // Verify and retry once before reporting a failure.
            if !applied || (target == 1 ? readback < 0.05 : readback > 0.05) {
                Thread.sleep(forTimeInterval: 0.02)
                applied = keyboardBrightness.setWithFade(target, speed: 0) || keyboardBrightness.set(target)
                readback = keyboardBrightness.level() ?? target
            }
            let reached = target == 1 ? readback > 0.05 : readback <= 0.05
            guard applied || reached else {
                reportFailure("Keyboard light is unavailable",
                              lockedMessage: "Keyboard light unavailable on the lock screen",
                              symbol: "light.max", position: edge)
                return
            }
            inputStatus.stringValue = target > 0 ? "Keyboard light on" : "Keyboard light off"
            refreshChipMeters()
            Log.input("Keyboard light \(target > 0 ? "on" : "off") from \(String(format: "%.2f", actual)), readback \(String(format: "%.2f", readback))")
        case .playPause:
            if MediaActions.playPause(lockSafe: screenIsLocked) {
                inputStatus.stringValue = "Play / pause"
            } else {
                reportFailure("Allow Accessibility for media keys",
                              lockedMessage: "Play/pause unavailable on the lock screen",
                              symbol: "playpause.fill", position: edge)
            }
        case .switchOutput:
            switchAudioOutput(position: edge)
        case .openApp:
            openEdgeApplication(edge)
        case .snapLeft:
            runTiling(.leftHalf, success: "Window snapped left", symbol: secondary.symbol)
        case .snapRight:
            runTiling(.rightHalf, success: "Window snapped right", symbol: secondary.symbol)
        case .nextWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: .maskCommand)
                ? "Next window" : "Allow Accessibility for window shortcuts"
        case .previousWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: [.maskCommand, .maskShift])
                ? "Previous window" : "Allow Accessibility for window shortcuts"
        case .pasteSnippet:
            pasteEdgeSnippet(edge)
        case .emojiPicker:
            inputStatus.stringValue = postKeyCombo(keyCode: 49, flags: [.maskCommand, .maskControl])
                ? "Emoji picker" : "Allow Accessibility for the Emoji picker"
        case .dictation:
            toggleDictation()
        }
    }

    /// Toggles the *system* appearance via System Events, asynchronously:
    /// the synchronous NSAppleScript version ran two round-trips on the
    /// main thread and visibly froze the cursor (which the gesture guard
    /// had frozen) for seconds on first use. EdgePilot's own window keeps
    /// its chosen palette either way, because its appearance is forced.
    /// Falls back to the defaults write if the script fails (e.g.
    /// Automation consent denied).
    ///

    func finishDarkModeToggle() {
        darkModeToggleInFlight = false
        if let pending = pendingDarkModeToggle {
            pendingDarkModeToggle = nil
            toggleDarkMode(edge: pending)
        }
    }

    func toggleDarkMode(edge: Edge) {
        if darkModeToggleInFlight {
            pendingDarkModeToggle = edge
            return
        }
        darkModeToggleInFlight = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to (not dark mode)",
            "-e", "tell application \"System Events\" to tell appearance preferences to return dark mode"
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] running in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                guard let self else { return }
                if running.terminationStatus == 0, let output, output == "true" || output == "false" {
                    let dark = output == "true"
                    Log.lifecycle("Dark Mode toggled to \(dark ? "Dark" : "Light") (async script)")
                    self.inputStatus.stringValue = dark ? "Dark Mode" : "Light Mode"
                    self.levelHUD.showSymbol(dark ? "moon.fill" : "sun.max.fill", position: edge)
                    self.hapticGeneric()
                    self.finishDarkModeToggle()
                } else {
                    Log.failure("Dark Mode script failed (status \(running.terminationStatus)); falling back to defaults")
                    self.toggleDarkModeFallback(edge: edge)
                }
            }
        }
        do {
            try process.run()
        } catch {
            toggleDarkModeFallback(edge: edge)
        }
    }

    func toggleDarkModeFallback(edge: Edge) {
        let currentlyDark = (CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String) == "Dark"
        let dark = !currentlyDark
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = dark
            ? ["write", "-g", "AppleInterfaceStyle", "Dark"]
            : ["delete", "-g", "AppleInterfaceStyle"]
        process.terminationHandler = { [weak self] _ in
            CFNotificationCenterPostNotification(
                CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName("AppleInterfaceStyleChangedNotification" as CFString),
                nil, nil, true)
            DispatchQueue.main.async {
                guard let self else { return }
                Log.lifecycle("Dark Mode toggled to \(dark ? "Dark" : "Light") (defaults fallback)")
                self.inputStatus.stringValue = dark ? "Dark Mode" : "Light Mode"
                self.levelHUD.showSymbol(dark ? "moon.fill" : "sun.max.fill", position: edge)
                self.hapticGeneric()
                self.finishDarkModeToggle()
            }
        }
        do {
            try process.run()
        } catch {
            reportFailure("Could not toggle Dark Mode", symbol: "moon.fill", position: edge)
            finishDarkModeToggle()
        }
    }

    /// Ends the per-touch state for an edge whose accepted contact went
    /// away. The raw monitor's typing latch can drop an in-flight swipe
    /// without a lift callback (typing while the finger is still down
    /// latches it out as a palm), so presence end — not only lift — must
    /// reset the Undo / Redo tracker; otherwise a stale latch silently
    /// swallows same-direction swipes until the user reverses direction.
    func edgePresenceEnded(_ edge: Edge) {
        undoRedoTrackers.removeValue(forKey: edge)
        undoRedoLastDeltaAt.removeValue(forKey: edge)
    }

    func postKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) -> Bool {
        guard MediaActions.canPostKeys,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    func runDiscreteEdgeAction(_ action: EdgeAction, edge: Edge, scaled: Double = 0) {
        switch action {
        case .undoRedo:
            guard let command = UndoRedoCommand.command(forSwipeDelta: scaled) else { return }
            guard postKeyCombo(keyCode: command.keyCode, flags: command.flags) else {
                reportFailure("Allow Accessibility for Undo / Redo",
                              symbol: command.symbol, position: edge)
                return
            }
            rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
            lastActionFailure = nil
            inputStatus.stringValue = command.title
            levelHUD.showConfirmation(symbol: command.symbol, valueText: command.title,
                                      position: edge)
            hapticGeneric()
        case .nextWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: .maskCommand)
                ? "Next window" : "Allow Accessibility for window shortcuts"
        case .previousWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: [.maskCommand, .maskShift])
                ? "Previous window" : "Allow Accessibility for window shortcuts"
        case .emoji:
            inputStatus.stringValue = postKeyCombo(keyCode: 49, flags: [.maskCommand, .maskControl])
                ? "Emoji picker" : "Allow Accessibility for the Emoji picker"
        case .dictation:
            toggleDictation()
        case .snippet:
            pasteEdgeSnippet(edge)
        default:
            break
        }
    }

    /// Posting the Fn key toggles Dictation when it is enabled in Keyboard
    /// settings; without that system setting it does nothing, so the status
    /// line says so rather than claiming success.
    func toggleDictation() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 63, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 63, keyDown: false) else {
            inputStatus.stringValue = "Dictation unavailable"
            return
        }
        down.flags = .maskSecondaryFn
        up.flags = .maskSecondaryFn
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        inputStatus.stringValue = "Dictation toggled (if enabled in Keyboard settings)"
    }

    func openEdgeApplication(_ edge: Edge) {
        guard let path = edgeApplications[edge] else {
            inputStatus.stringValue = "Choose an app for this edge"
            return
        }
        let name = Self.applicationName(for: path)
        if !FileManager.default.fileExists(atPath: path) {
            inputStatus.stringValue = "\(name) could not be found"
        } else if NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
            inputStatus.stringValue = "Opened \(name)"
        } else {
            inputStatus.stringValue = "Could not open \(name)"
        }
    }

    func pasteEdgeSnippet(_ edge: Edge) {
        guard let text = edgeSnippets[edge], !text.isEmpty else {
            inputStatus.stringValue = "Set a snippet for this edge"
            return
        }
        inputStatus.stringValue = pasteText(text) ? "Pasted snippet" : "Allow Accessibility to paste snippets"
    }

    /// Clipboard-safe paste: save the current contents, write `text`, post
    /// ⌘V, and restore the previous clipboard after a short delay. Shared by
    /// edge snippets and the symbol Type Text action. Returns false when the
    /// ⌘V post was rejected (Accessibility), restoring immediately.
    @discardableResult
    func pasteText(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        guard postKeyCombo(keyCode: 9, flags: .maskCommand) else {
            if let previous {
                pasteboard.clearContents()
                pasteboard.setString(previous, forType: .string)
            }
            return false
        }
        // Our own ⌘V is a synthetic key-down; keep it from tripping the
        // typing guard and latching the drawing finger out as a palm.
        rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
        if let previous {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                pasteboard.clearContents()
                pasteboard.setString(previous, forType: .string)
            }
        }
        return true
    }

    /// Practice mode: run the same level maths and HUD so a gesture can be
    /// calibrated, but never touch the device, player, or scroll position.
    func previewInput(action: EdgeAction, edge: Edge, scaled: Double) {
        switch action {
        case .volume:
            let level = min(1, max(0, (previewVolume ?? currentVolume) - scaled))
            previewVolume = level
            levelHUD.show(symbol: currentOutputSymbol, value: level, position: edge, kind: .volume)
            hapticTick(action: .volume, level: level)
        case .brightness:
            let level = min(1, max(0, (previewBrightness ?? currentBrightness) - scaled))
            previewBrightness = level
            let symbol = DisplayBrightness.displayUnderCursor()
                .map { Self.brightnessSymbol(for: $0) } ?? "sun.max.fill"
            levelHUD.show(symbol: symbol, value: level, position: edge, kind: .brightness)
            hapticTick(action: .brightness, level: level)
        case .keyboard:
            let direction = (edge == .left || edge == .right) ? -scaled : scaled
            let level = min(1, max(0, (previewKeyboard ?? currentKeyboard) + direction))
            previewKeyboard = level
            levelHUD.show(symbol: "light.max", value: level, position: edge, kind: .keyboard)
            hapticTick(action: .keyboard, level: level)
        case .media:
            // Practice scrubbing runs against a fixed five-minute demo
            // timeline, starting at 0:00. Swipe distance maps to a fraction
            // of the demo track like the real scrub, so fast swipes and
            // momentum move the slider the same way. Nothing is sought.
            let previous = previewPosition ?? 0
            let position = min(300, max(0, previous + scaled * 300))
            previewPosition = position
            previewMediaAccumulator += (position - previous) / 300
            var stepped = false
            if abs(previewMediaAccumulator) >= 0.05 {
                previewMediaAccumulator = 0
                stepped = true
            }
            let demoText = "\(MediaActions.formatTime(position)) / \(MediaActions.formatTime(300))"
            levelHUD.showScrub(valueText: demoText, fill: position / 300, position: edge)
            if stepped { hapticScrub() }
            inputStatus.stringValue = scaled > 0 ? "Practice: scrub forward" : "Practice: scrub backward"
        case .undoRedo:
            guard let command = UndoRedoCommand.command(forSwipeDelta: scaled) else { break }
            levelHUD.showConfirmation(symbol: command.symbol, valueText: command.title,
                                      position: edge)
            inputStatus.stringValue = "Practice: \(command.title)"
        case .nextWindow, .previousWindow,
             .snippet, .emoji, .dictation, .appSwitcher:
            levelHUD.showText(symbol: action.symbol, valueText: "Practice", fill: 1, position: edge)
            inputStatus.stringValue = "Practice: \(action.rawValue)"
        case .off:
            break
        }
        refreshChipMeters()
    }

    func typingRecently() -> Bool {
        guard typingGuardEnabled else { return false }
        let since = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        return since >= 0 && since < 1.0
    }

    /// A rejected system write used to be invisible: no HUD, only a sidebar
    /// line. Surface it in the same place a successful adjustment appears.
    func reportFailure(_ message: String, symbol: String, position: Edge) {
        inputStatus.stringValue = message
        levelHUD.showUnavailable(symbol: symbol, position: position)
        guard lastActionFailure != message else { return }
        lastActionFailure = message
        Log.failure(message)
    }
}
