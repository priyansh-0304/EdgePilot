import AppKit
import CoreGraphics

/// Outcome of running a symbol action. `percent` is set for the 10% step
/// controls so the confirmation can show the resulting level.
enum SymbolActionOutcome {
    case success(percent: Double?)
    case failure(String)
}

/// An armed training capture: strokes go to the draft instead of recognition.
struct SymbolCaptureState {
    enum Mode {
        case add
        case retrain(UUID)
    }

    var mode: Mode
    var samples: [SymbolStroke] = []
    /// True when capture started the raw monitor itself (input and practice
    /// monitoring were both off); ending capture stops it again.
    var startedMonitorTemporarily = false
}

extension AppDelegate {
    // MARK: Persistence and arming

    func persistSymbols() {
        SymbolsStore.save(symbols)
        refreshSymbolArming()
    }

    /// Single source for the monitor's symbol flags: recognition armed per
    /// `SymbolCapturePolicy`, training capture while a capture is active.
    func refreshSymbolArming() {
        rawTouchMonitor.symbolsArmed = symbolCapture != nil
            || SymbolCapturePolicy.shouldArmRecognition(
                savedCount: symbols.count,
                inputOn: inputEnabled,
                practiceMode: practiceModeEnabled,
                activationMode: activationGate.mode,
                screenLocked: screenIsLocked,
                suspended: inputSuspendedForBlacklist)
        rawTouchMonitor.trainingCapture = symbolCapture != nil
    }

    /// Synthetic key posts from symbol actions must not look like human
    /// typing and latch the drawing finger out as a palm (same window the
    /// app switcher and Undo / Redo use).
    func suppressSyntheticTyping() {
        rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
    }

    // MARK: Stroke callbacks (wired in EdgePilotApp)

    func handleStrokeMoved(_ points: [SymbolPoint]) {
        if symbolCapture != nil {
            symbolLivePreview?.strokePoints = points
            return
        }
        if practiceModeEnabled, contactOverlay != nil {
            contactOverlay?.strokePoints = points.map { CGPoint(x: $0.x, y: $0.y) }
        } else if practiceModeEnabled {
            liveStrokeHUD.show(points: points)
        }
        // Normal use draws silently: no live stroke card at the bottom.
    }

    func handleStrokeCancelled() {
        liveStrokeHUD.hide()
        contactOverlay?.strokePoints = []
        contactOverlay?.needsDisplay = true
        symbolLivePreview?.strokePoints = []
    }

    func handleStrokeFinished(_ points: [SymbolPoint]) {
        liveStrokeHUD.hide()
        contactOverlay?.strokePoints = []
        contactOverlay?.needsDisplay = true
        // A claimed stroke too short to recognize is discarded silently:
        // the cursor was frozen for it, but no "Not recognized" noise.
        guard StrokeRecognizer.prepare(points) != nil else {
            symbolLivePreview?.strokePoints = []
            if symbolCapture != nil {
                symbolCaptureStatusLabel?.stringValue =
                    "That drawing was too short — draw it again."
                symbolCaptureStatusLabel?.textColor = .systemOrange
            }
            return
        }
        if symbolCapture != nil {
            finishSymbolCapture(stroke: SymbolStroke(points: points))
            return
        }
        recognizeSymbolStroke(SymbolStroke(points: points))
    }

    // MARK: Recognition feedback

    func recognizeSymbolStroke(_ stroke: SymbolStroke) {
        guard !screenIsLocked, !inputSuspendedForBlacklist,
              practiceModeEnabled || inputEnabled else { return }
        lastGestureAt = Date()
        let result = StrokeRecognizer.recognize(stroke, symbols: symbols)
        // A near-straight stroke that didn't match is almost certainly a
        // mis-aimed edge/corner swipe, not a symbol attempt: stay silent
        // instead of flashing "Not recognized". Deliberate drawings
        // (curved/angled) still get the banner.
        if stroke.isNearlyStraight {
            if case .matched = result {
                // A drawn line matching a trained line symbol still runs.
            } else {
                return
            }
        }
        switch result {
        case .matched(let index, _):
            let symbol = symbols[index]
            if practiceModeEnabled {
                let percent = previewSymbolPercent(symbol.action, step: symbol.effectiveStep)
                showSymbolConfirmation(symbol, percent: percent, practice: true)
                return
            }
            switch runSymbolAction(symbol.action, text: symbol.actionText,
                                   appPath: symbol.actionAppPath, step: symbol.effectiveStep) {
            case .success(let percent):
                lastActionFailure = nil
                // Success pill at the bottom as before (no live drawing
                // while drawing). Dark Mode is the exception: its async
                // toggle shows its own badge in the same spot.
                if symbol.action != .darkMode {
                    showSymbolConfirmation(symbol, percent: percent, practice: false)
                }
                hapticGeneric()
            case .failure(let message):
                reportSymbolFailure(message, symbol: symbol.action.symbol)
            }
        case .ambiguous(let first, let second):
            let text = "Too close to \(symbols[first].name) and \(symbols[second].name)"
            showSymbolMessage(text, symbol: "questionmark.circle")
        case .unrecognized:
            showSymbolMessage("Not recognized", symbol: "questionmark.diamond")
        }
        refreshChipMeters()
    }

    /// Practice preview for step actions: same 10% maths against the
    /// practice levels, touching no hardware.
    func previewSymbolPercent(_ action: SymbolActionKind, step: Double) -> Double? {
        switch action {
        case .volumeUp, .volumeDown:
            let level = SymbolStep.adjusted(previewVolume ?? currentVolume,
                                            increase: action == .volumeUp, step: step)
            previewVolume = level
            return level
        case .brightnessUp, .brightnessDown:
            let level = SymbolStep.adjusted(previewBrightness ?? currentBrightness,
                                            increase: action == .brightnessUp, step: step)
            previewBrightness = level
            return level
        case .keyboardLightUp, .keyboardLightDown:
            let level = SymbolStep.adjusted(previewKeyboard ?? currentKeyboard,
                                            increase: action == .keyboardLightUp, step: step)
            previewKeyboard = level
            return level
        default:
            return nil
        }
    }

    func showSymbolConfirmation(_ symbol: SavedSymbol, percent: Double?, practice: Bool) {
        var text = "\(symbol.name) · \(symbol.action.title)"
        if let percent { text += " · \(SymbolStep.percentText(percent))" }
        if practice { text = "Practice: \(text)" }
        inputStatus?.stringValue = text
        levelHUD.showConfirmation(symbol: symbol.action.symbol, valueText: text,
                                  position: .bottom)
    }

    func showSymbolMessage(_ text: String, symbol: String) {
        let display = practiceModeEnabled ? "Practice: \(text)" : text
        inputStatus?.stringValue = display
        levelHUD.showConfirmation(symbol: symbol, valueText: display, position: .bottom)
    }

    func reportSymbolFailure(_ message: String, symbol: String) {
        inputStatus?.stringValue = message
        levelHUD.showUnavailable(symbol: symbol, position: .bottom)
        guard lastActionFailure != message else { return }
        lastActionFailure = message
        Log.failure(message)
    }

    // MARK: Action execution

    /// Runs one symbol action against the same persisted/runtime state the
    /// edge actions use. The caller shows the success pill at `.bottom`.
    func runSymbolAction(_ action: SymbolActionKind, text: String?, appPath: String?,
                         step: Double = SymbolStep.step) -> SymbolActionOutcome {
        switch action {
        case .typeText:
            guard let text, !text.isEmpty else { return .failure("Set text for this symbol") }
            return pasteText(text) ? .success(percent: nil)
                : .failure("Allow Accessibility to paste text")
        case .openSearch:
            guard postKeyCombo(keyCode: 49, flags: .maskCommand) else {
                return .failure("Allow Accessibility for Open Search")
            }
            suppressSyntheticTyping()
            return .success(percent: nil)
        case .openURL:
            return runSymbolOpenURL(text: text, browserPath: appPath)
        case .undo, .redo:
            let command: UndoRedoCommand = action == .undo ? .undo : .redo
            guard postKeyCombo(keyCode: command.keyCode, flags: command.flags) else {
                return .failure("Allow Accessibility for Undo / Redo")
            }
            suppressSyntheticTyping()
            return .success(percent: nil)
        case .nextWindow:
            guard postKeyCombo(keyCode: 50, flags: .maskCommand) else {
                return .failure("Allow Accessibility for window shortcuts")
            }
            suppressSyntheticTyping()
            return .success(percent: nil)
        case .previousWindow:
            guard postKeyCombo(keyCode: 50, flags: [.maskCommand, .maskShift]) else {
                return .failure("Allow Accessibility for window shortcuts")
            }
            suppressSyntheticTyping()
            return .success(percent: nil)
        case .previousApp:
            return postPreviousApp() ? .success(percent: nil)
                : .failure("Allow Accessibility for app switching")
        case .openApp:
            guard let appPath, !appPath.isEmpty else {
                return .failure("Choose an app for this symbol")
            }
            let name = Self.applicationName(for: appPath)
            guard FileManager.default.fileExists(atPath: appPath) else {
                return .failure("\(name) could not be found")
            }
            return NSWorkspace.shared.open(URL(fileURLWithPath: appPath))
                ? .success(percent: nil) : .failure("Could not open \(name)")
        case .showDesktop:
            return postShowDesktopShortcut() ? .success(percent: nil)
                : .failure("Could not trigger Show Desktop")
        case .missionControl:
            if !DockCommand.send("com.apple.expose.awake") {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"),
                    configuration: NSWorkspace.OpenConfiguration())
            }
            return .success(percent: nil)
        case .appExpose:
            return postApplicationWindows() ? .success(percent: nil)
                : .failure("Allow Accessibility for App Exposé")
        case .snapLeft:
            return applySymbolTiling(.leftHalf)
        case .snapRight:
            return applySymbolTiling(.rightHalf)
        case .maximize:
            return applySymbolTiling(.maximize)
        case .restoreWindow:
            return applySymbolTiling(.restore)
        case .playPause:
            return MediaActions.playPause(lockSafe: false)
                ? .success(percent: nil) : .failure("Allow Accessibility for media keys")
        case .nextTrack:
            return MediaActions.skip(forward: true, lockSafe: false)
                ? .success(percent: nil) : .failure("Allow Accessibility for track keys")
        case .previousTrack:
            return MediaActions.skip(forward: false, lockSafe: false)
                ? .success(percent: nil) : .failure("Allow Accessibility for track keys")
        case .darkMode:
            toggleDarkMode(edge: .bottom)
            return .success(percent: nil)
        case .lockScreen:
            lockScreen()
            return .success(percent: nil)
        case .screenshot:
            return takeScreenshot() != nil ? .success(percent: nil)
                : .failure("Allow Accessibility for screenshots")
        case .sleepDisplay:
            sleepDisplay()
            return .success(percent: nil)
        case .muteMic:
            if let muted = SystemActions.toggleInputMute() {
                inputStatus?.stringValue = muted ? "Microphone muted" : "Microphone on"
                return .success(percent: nil)
            }
            return .failure("No microphone volume control")
        case .emojiPicker:
            guard postKeyCombo(keyCode: 49, flags: [.maskCommand, .maskControl]) else {
                return .failure("Allow Accessibility for the Emoji picker")
            }
            suppressSyntheticTyping()
            return .success(percent: nil)
        case .dictation:
            toggleDictation()
            suppressSyntheticTyping()
            return .success(percent: nil)
        case .switchAudioOutput:
            return runSymbolSwitchAudioOutput()
        case .muteToggle:
            return runSymbolMuteToggle()
        case .keyboardLightToggle:
            return runSymbolKeyboardToggle()
        case .volumeUp, .volumeDown:
            return runSymbolVolumeStep(increase: action == .volumeUp, step: step)
        case .brightnessUp, .brightnessDown:
            return runSymbolBrightnessStep(increase: action == .brightnessUp, step: step)
        case .keyboardLightUp, .keyboardLightDown:
            return runSymbolKeyboardStep(increase: action == .keyboardLightUp, step: step)
        }
    }

    /// One-shot ⌘Tab: Command goes down as a `flagsChanged` transition (the
    /// only form the system switcher honours), one Tab steps back, and
    /// releasing Command commits.
    func postPreviousApp() -> Bool {
        guard MediaActions.canPostKeys else { return false }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: false) else { return false }
        down.type = .flagsChanged
        down.flags = .maskCommand
        up.type = .flagsChanged
        up.flags = []
        down.post(tap: .cghidEventTap)
        let posted = postKeyCombo(keyCode: 48, flags: .maskCommand)
        up.post(tap: .cghidEventTap)
        if posted { suppressSyntheticTyping() }
        return posted
    }

    /// Opens the symbol's URL in the chosen browser, or the default
    /// browser when none was picked. A bare domain gets an https scheme.
    func runSymbolOpenURL(text: String?, browserPath: String?) -> SymbolActionOutcome {
        let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty else { return .failure("Set a URL for this symbol") }
        let withScheme = raw.contains("://") ? raw : "https://" + raw
        guard let url = URL(string: withScheme), url.host != nil else {
            return .failure("That URL doesn't look valid")
        }
        if let browserPath, !browserPath.isEmpty {
            guard FileManager.default.fileExists(atPath: browserPath) else {
                return .failure("\(Self.applicationName(for: browserPath)) could not be found")
            }
            NSWorkspace.shared.open([url],
                                    withApplicationAt: URL(fileURLWithPath: browserPath),
                                    configuration: NSWorkspace.OpenConfiguration(),
                                    completionHandler: nil)
            return .success(percent: nil)
        }
        return NSWorkspace.shared.open(url) ? .success(percent: nil)
            : .failure("Could not open URL")
    }

    /// Same own-window bookkeeping as `runTiling`, without its HUD/status so
    /// the symbol confirmation at `.bottom` is the only feedback.
    func applySymbolTiling(_ target: WindowTiler.Target) -> SymbolActionOutcome {
        let tilesOwnWindow = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            == Bundle.main.bundleIdentifier
        let previousFrame = tilesOwnWindow ? window.frame : nil
        guard WindowTiler.apply(target) else {
            return .failure("Allow Accessibility for window tiling")
        }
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
        return .success(percent: nil)
    }

    func runSymbolVolumeStep(increase: Bool, step: Double) -> SymbolActionOutcome {
        let current = SystemActions.currentVolume() ?? currentVolume
        let level = SymbolStep.adjusted(current, increase: increase, step: step)
        if level > 0 { _ = SystemActions.setOutputMuted(false) }
        guard SystemActions.setVolume(level) else {
            return .failure("Output device has no scalar volume control")
        }
        currentVolume = level
        UserDefaults.standard.set(level, forKey: "edgePilotVolume")
        refreshChipMeters()
        // If an edge-action meter for volume is currently on screen,
        // refresh it in place (no-op when hidden or showing another kind).
        levelHUD.refreshVolume(symbol: level <= 0.001 ? "speaker.slash.fill" : currentOutputSymbol,
                               value: level)
        return .success(percent: level)
    }

    func runSymbolBrightnessStep(increase: Bool, step: Double) -> SymbolActionOutcome {
        guard let displayID = DisplayBrightness.displayUnderCursor() else {
            return .failure("Display brightness control is unavailable")
        }
        let seed = displayLevels[displayID] ?? DisplayBrightness.level(displayID) ?? currentBrightness
        displayLevels[displayID] = seed
        let level = SymbolStep.adjusted(seed, increase: increase, step: step)
        let hardwareLevel = DisplayBrightness.hardwareLevel(
            for: level, builtin: CGDisplayIsBuiltin(displayID) != 0)
        guard DisplayBrightness.set(displayID, hardwareLevel) else {
            return .failure("Display brightness control is unavailable")
        }
        displayLevels[displayID] = level
        if CGDisplayIsBuiltin(displayID) != 0 {
            currentBrightness = level
            lastBrightnessWriteAt = Date()
            brightnessBlackout.setActive(DisplayBrightness.shouldBlackout(
                for: level, currentlyActive: brightnessBlackout.isActive))
        }
        UserDefaults.standard.set(level, forKey: "edgePilotBrightness")
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: displayLevels.map { (String($0.key), $0.value) }),
            forKey: "edgePilotDisplayBrightness")
        refreshChipMeters()
        levelHUD.refreshLevel(symbol: Self.brightnessSymbol(for: displayID),
                              value: level, kind: .brightness)
        return .success(percent: level)
    }

    func runSymbolKeyboardStep(increase: Bool, step: Double) -> SymbolActionOutcome {
        let seed = keyboardBrightness.level() ?? currentKeyboard
        let level = SymbolStep.adjusted(seed, increase: increase, step: step)
        var applied = keyboardBrightness.setWithFade(level, speed: 0)
        if !applied { applied = keyboardBrightness.set(level) }
        guard applied else { return .failure("Keyboard light is unavailable") }
        let actual = keyboardBrightness.level() ?? level
        currentKeyboard = level
        UserDefaults.standard.set(level, forKey: "edgePilotKeyboard")
        refreshChipMeters()
        levelHUD.refreshLevel(symbol: "light.max", value: actual, kind: .keyboard)
        return .success(percent: actual)
    }

    func runSymbolMuteToggle() -> SymbolActionOutcome {
        guard let level = SystemActions.currentOutputLevel() else {
            return .failure("Output device has no scalar volume control")
        }
        switch SystemActions.muteToggle(volume: level.volume, isMuted: level.muted,
                                        rememberedVolume: volumeBeforeMute) {
        case .mute(let previous):
            volumeBeforeMute = previous
            if !SystemActions.setOutputMuted(true) {
                guard SystemActions.setVolume(0) else {
                    return .failure("Output device has no scalar volume control")
                }
            }
            currentVolume = 0
            UserDefaults.standard.set(0.0, forKey: "edgePilotVolume")
        case .unmute(let target):
            guard SystemActions.setVolume(target) else {
                return .failure("Output device has no scalar volume control")
            }
            currentVolume = target
            UserDefaults.standard.set(target, forKey: "edgePilotVolume")
        }
        refreshChipMeters()
        levelHUD.refreshVolume(symbol: currentVolume <= 0.001 ? "speaker.slash.fill" : currentOutputSymbol,
                               value: currentVolume)
        return .success(percent: nil)
    }

    func runSymbolSwitchAudioOutput() -> SymbolActionOutcome {
        let devices = SystemActions.outputDevices()
        guard devices.count > 1 else {
            return .failure("Only one audio output is available")
        }
        let currentID = SystemActions.currentOutputDevice()?.id
        let index = devices.firstIndex(where: { $0.id == currentID }) ?? -1
        let next = devices[(index + 1) % devices.count]
        guard SystemActions.setDefaultOutputDevice(next.id) else {
            return .failure("Could not switch audio output")
        }
        refreshOutputDeviceInfo()
        currentVolume = SystemActions.currentVolume() ?? currentVolume
        refreshChipMeters()
        levelHUD.refreshVolume(symbol: currentVolume <= 0.001 ? "speaker.slash.fill" : currentOutputSymbol,
                               value: currentVolume)
        Log.lifecycle("Switched audio output to \(next.name) (symbol)")
        return .success(percent: nil)
    }

    func runSymbolKeyboardToggle() -> SymbolActionOutcome {
        let actual = keyboardBrightness.level() ?? currentKeyboard
        let target: Double = actual > 0.05 ? 0 : 1
        var applied = keyboardBrightness.setWithFade(target, speed: 0)
        if !applied { applied = keyboardBrightness.set(target) }
        var readback = keyboardBrightness.level() ?? target
        if !applied || (target == 1 ? readback < 0.05 : readback > 0.05) {
            Thread.sleep(forTimeInterval: 0.02)
            applied = keyboardBrightness.setWithFade(target, speed: 0) || keyboardBrightness.set(target)
            readback = keyboardBrightness.level() ?? target
        }
        let reached = target == 1 ? readback > 0.05 : readback <= 0.05
        guard applied || reached else {
            return .failure("Keyboard light is unavailable")
        }
        currentKeyboard = target
        UserDefaults.standard.set(target, forKey: "edgePilotKeyboard")
        refreshChipMeters()
        levelHUD.refreshLevel(symbol: "light.max", value: target, kind: .keyboard)
        return .success(percent: nil)
    }

    // MARK: Training capture

    @discardableResult
    func startSymbolCapture(mode: SymbolCaptureState.Mode) -> Bool {
        guard SymbolCapturePolicy.shouldArmTrainingCapture(
            activationMode: activationGate.mode,
            screenLocked: screenIsLocked,
            suspended: inputSuspendedForBlacklist) else {
            inputStatus?.stringValue = SymbolCapturePolicy.alwaysNote
            return false
        }
        symbolCapture = SymbolCaptureState(mode: mode)
        symbolDraftSamples = []
        symbolDraftEditID = nil
        symbolDraftSuggestedName = nil
        symbolDraftStep = SymbolStep.step
        symbolDraftActionChosen = false
        if !inputEnabled, !practiceMonitoring {
            do {
                try rawTouchMonitor.start()
                _ = cursorGuard.start()
                symbolCapture?.startedMonitorTemporarily = true
                Log.input("Symbol capture started the trackpad monitor temporarily")
            } catch {
                symbolCapture = nil
                Log.failure("Symbol capture could not start monitoring: \(error)")
                inputStatus?.stringValue = "Trackpad monitoring unavailable for capture"
                return false
            }
        }
        refreshSymbolArming()
        setSymbolEscapeMonitorEnabled(true)
        return true
    }

    /// Ends capture and restores the monitoring state from before it: a
    /// monitor started only for capture stops again, resuming practice
    /// monitoring when practice mode is still on.
    func cancelSymbolCapture(restoreTemporaryMonitor: Bool = true) {
        let temporary = symbolCapture?.startedMonitorTemporarily ?? false
        symbolCapture = nil
        setSymbolEscapeMonitorEnabled(false)
        liveStrokeHUD.hide()
        symbolLivePreview?.strokePoints = []
        rawTouchMonitor.trainingCapture = false
        if temporary, restoreTemporaryMonitor {
            rawTouchMonitor.stop()
            cursorGuard.stop()
            if practiceModeEnabled, !inputEnabled {
                startPracticeMonitoring()
            }
        } else if temporary {
            rawTouchMonitor.stop()
        }
        refreshSymbolArming()
    }

    func finishSymbolCapture(stroke: SymbolStroke) {
        guard var capture = symbolCapture else { return }
        capture.samples.append(stroke)
        symbolCapture = capture
        symbolLivePreview?.strokePoints = []
        let slot = capture.samples.count - 1
        if symbolSlotPreviews.indices.contains(slot) {
            symbolSlotPreviews[slot].strokePoints = stroke.points
        }
        guard capture.samples.count == 3 else {
            symbolCaptureStatusLabel?.stringValue =
                "Draw it 3 times (\(capture.samples.count) of 3)"
            symbolCaptureStatusLabel?.textColor = Ink.muted
            return
        }
        let retrainID: UUID? = switch capture.mode {
        case .add: nil
        case .retrain(let id): id
        }
        let existing = symbols.filter { $0.id != retrainID }
        switch StrokeRecognizer.validate(samples: capture.samples, against: existing) {
        case .valid:
            switch capture.mode {
            case .add:
                symbolDraftSamples = capture.samples
                symbolDraftEditID = nil
                symbolDraftAction = .volumeUp
                symbolDraftActionChosen = false
                symbolDraftText = nil
                symbolDraftAppPath = nil
                symbolDraftStep = SymbolStep.step
                cancelSymbolCapture()
                showSymbolsPage()
            case .retrain(let id):
                // Retrain replaces drawings only; name/action stay as they
                // were (use Edit to change those, no redraw needed).
                cancelSymbolCapture()
                guard let index = symbols.firstIndex(where: { $0.id == id }) else {
                    showSymbolsPage()
                    return
                }
                symbols[index].samples = capture.samples
                let name = symbols[index].name
                persistSymbols()
                inputHUD.showMessage("Retrained \(name)", symbolName: "checkmark.circle.fill")
                Log.lifecycle("Retrained symbol \(name)")
                showSymbolsPage()
            }
        case .inconsistent:
            rejectSymbolCaptureSamples("Those drawings differ too much — draw it three times again")
        case .tooSimilar(let name):
            let hint = SymbolPresets.titles.contains(name)
                ? "Too similar to \(name) — try a different shape, or cancel and use the \(name) preset"
                : "Too similar to \(name) — try a different shape"
            rejectSymbolCaptureSamples(hint)
        }
    }

    func rejectSymbolCaptureSamples(_ message: String) {
        symbolCapture?.samples = []
        for preview in symbolSlotPreviews { preview.strokePoints = [] }
        symbolLivePreview?.strokePoints = []
        symbolCaptureStatusLabel?.stringValue = message
        symbolCaptureStatusLabel?.textColor = .systemOrange
    }

    func setSymbolEscapeMonitorEnabled(_ enabled: Bool) {
        if enabled {
            guard symbolEscapeMonitor == nil else { return }
            symbolEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.keyCode == 53, self.symbolCapture != nil,
                      self.selectedPage == "Symbols" else { return event }
                self.cancelSymbolCapture()
                self.showSymbolsPage()
                return nil
            }
        } else if let monitor = symbolEscapeMonitor {
            NSEvent.removeMonitor(monitor)
            symbolEscapeMonitor = nil
        }
    }
}
