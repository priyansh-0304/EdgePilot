import AppKit
import ServiceManagement
import QuartzCore

extension AppDelegate {
    func makeToggleRow() -> NSView {
        let row = horizontal([], spacing: 12)
        row.distribution = .fillEqually
        let items: [(String, String, String, Selector, Bool)] = [
            ("Corner taps", "Tap a corner for a quick action", "hand.tap", #selector(toggleCornerTaps(_:)), cornerTapsEnabled),
            ("Typing guard", "Ignore edge swipes for 1 s after typing", "keyboard", #selector(toggleTypingGuard(_:)), typingGuardEnabled)
        ]
        for (name, detail, icon, action, on) in items {
            let tile = card(radius: 12)
            let iconField = symbol(icon, color: Ink.accent, size: 12)
            iconField.imageAlignment = .alignCenter
            iconField.wantsLayer = true
            iconField.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.12).cgColor
            iconField.layer?.cornerRadius = 7
            let copy = vertical([label(name, size: 12, color: Ink.primary, weight: .semibold),
                                 label(detail, size: 11, color: Ink.muted)], spacing: 2)
            let toggle = ThemedSwitch()
            toggle.state = on ? .on : .off
            toggle.controlSize = .small
            toggle.setAccessibilityLabel(name)
            toggle.target = self
            toggle.action = action
            let line = horizontal([iconField, copy, spacer(), toggle], spacing: 10)
            add(line, to: tile, constraints: [
                line.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 13),
                line.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -12),
                line.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
            ])
            row.addArrangedSubview(tile)
        }
        return row
    }

    @objc func toggleInput() {
        toggleInput(showFeedback: false)
    }

    /// Starts whichever monitor is available. Shared by the input toggle
    /// and by blacklist resume, so both paths behave identically.
    func startInputMonitoring() {
        // Real-input mode manages the freeze per gesture; drop any
        // whole-session practice parking first unless Practice mode owns it.
        if !practiceSessionActive { setPracticeCursorFrozen(false) }
        do {
            try rawTouchMonitor.start()
            inputEnabled = true
            usingPointerFallback = false
            Log.input("Raw trackpad monitoring started")
            Log.input(cursorGuard.start() ? "Cursor guard started" : "Cursor guard unavailable (Accessibility required)")
            configureAuxiliaryMonitor()
        } catch {
            Log.input("Raw trackpad monitoring unavailable (\(error)); trying pointer fallback")
            cursorGuard.stop()
            usingPointerFallback = true
            if configureAuxiliaryMonitor() {
                inputEnabled = true
                Log.input("Pointer fallback started")
            } else {
                usingPointerFallback = false
                inputEnabled = false
                requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess
                Log.failure("Pointer fallback failed to start; input monitoring granted: \(!requiresInputMonitoring)")
                inputStatus.stringValue = requiresInputMonitoring
                    ? "Allow Input Monitoring for fallback"
                    : "Pointer fallback could not start"
                inputSettingsButton?.isHidden = false
            }
        }
        refreshSymbolArming()
    }

    /// Monitoring for rehearsal only. Practice calls this when the user's
    /// input switch is off, so the previews show up without arming real
    /// gestures; stopping practice or turning input on takes over cleanly.
    func startPracticeMonitoring() {
        guard !inputEnabled, !practiceMonitoring else { return }
        do {
            try rawTouchMonitor.start()
            practiceMonitoring = true
            usingPointerFallback = false
            Log.input("Practice monitoring started with input off")
            Log.input(cursorGuard.start() ? "Cursor guard started" : "Cursor guard unavailable (Accessibility required)")
            configureAuxiliaryMonitor()
        } catch {
            Log.input("Practice monitoring unavailable (\(error)); trying pointer fallback")
            usingPointerFallback = true
            if configureAuxiliaryMonitor() {
                practiceMonitoring = true
                Log.input("Practice pointer fallback started")
            } else {
                usingPointerFallback = false
                practiceMonitoring = false
                requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess
                Log.failure("Practice fallback failed to start")
            }
        }
        updateInputStatus()
        updateStatusItem()
        refreshSymbolArming()
    }

    func stopPracticeMonitoring() {
        // Stopping the rehearsal monitor also ends any capture riding it;
        // a capture on the real input monitor survives practice toggling.
        if symbolCapture != nil, !inputEnabled {
            cancelSymbolCapture(restoreTemporaryMonitor: false)
        }
        guard practiceMonitoring, !inputEnabled else {
            refreshSymbolArming()
            return
        }
        rawTouchMonitor.stop()
        pointerMonitor.stop()
        practiceMonitoring = false
        usingPointerFallback = false
        requiresInputMonitoring = false
        setPracticeCursorFrozen(false)
        cursorGuard.stop()
        Log.input("Practice monitoring stopped")
        updateInputStatus()
        updateStatusItem()
        refreshSymbolArming()
    }

    /// Parks the pointer immediately for a Practice session, which also
    /// covers started-with-input-on and restored-from-defaults launches.
    func freezePracticeCursorIfNeeded() {
        guard practiceSessionActive, !showingWelcome,
              window.isKeyWindow, !usingPointerFallback,
              inputEnabled || practiceMonitoring else { return }
        setPracticeCursorFrozen(true)
    }

    /// Practice draws the finger on the pad while the same finger drives
    /// the screen pointer, and the pointer stays visible throughout so it
    /// is never an unknown cursor. Practice mode parks it for the whole
    /// session (Esc exits to hand it back). Gesture preview freezes it
    /// only while an action is engaged: edges freeze via edge presence
    /// (the same path as real gestures), corners freeze here while the
    /// single touch sits in a corner zone, since corners have no presence
    /// signal. Everywhere else the pointer is free. With real input on,
    /// the gesture path already freezes per swipe, so this stays away.
    func updatePracticeCursor(points: [RawTouchMonitor.ContactPoint], active: Bool) {
        guard active, !usingPointerFallback else {
            setPracticeCursorFrozen(false)
            return
        }
        if practiceSessionActive {
            setPracticeCursorFrozen(true)
            return
        }
        if gesturePreviewOnlyActive {
            let corner = rawTouchMonitor.cornerZone
            let inCorner = points.count == 1 && points.contains { point in
                (point.x <= corner || point.x >= 1 - corner)
                    && (point.y <= corner || point.y >= 1 - corner)
            }
            setPracticeCursorFrozen(inCorner)
            return
        }
        setPracticeCursorFrozen(false)
    }

    func setPracticeCursorFrozen(_ frozen: Bool) {
        guard practiceCursorFrozen != frozen else { return }
        practiceCursorFrozen = frozen
        if frozen {
            cursorGuard.freeze()
        } else {
            cursorGuard.release()
        }
    }

    /// Escape is the way out while the pointer is parked for a whole
    /// Practice session: the Exit button is unreachable by mouse, so the
    /// keyboard has to release it. Installed only in a Practice mode
    /// session (Gesture preview never freezes, so it needs no exit),
    /// and never steals Escape from dialogs, popovers or the dropdown,
    /// which have their own Escape handling (the key-window guard also
    /// excludes sheets/panels, where the main window is not key).
    func setPracticeEscapeMonitorEnabled(_ enabled: Bool) {
        if enabled {
            guard practiceEscapeMonitor == nil else { return }
            practiceEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.keyCode == 53, self.practiceModeEnabled,
                      self.symbolCapture == nil,
                      self.window.isKeyWindow, !self.statusDropdownOpen,
                      self.activePopover == nil, self.themedDialogPanel == nil,
                      self.editSession == nil else { return event }
                self.setPracticeMode(false, name: self.practiceSourceName)
                return nil
            }
        } else if let monitor = practiceEscapeMonitor {
            NSEvent.removeMonitor(monitor)
            practiceEscapeMonitor = nil
        }
    }

    /// Blacklisted apps suspend monitoring entirely (no actions, no cursor
    /// freeze); leaving the app resumes it when input is on. The input
    /// toggle itself is untouched, so the menu bar state stays truthful.
    func updateBlacklistState(for bundleIdentifier: String?) {
        let blocked = bundleIdentifier.map { gestureBlacklist.contains($0) } ?? false
        guard blocked != inputSuspendedForBlacklist else { return }
        inputSuspendedForBlacklist = blocked
        if blocked, symbolCapture != nil {
            cancelSymbolCapture(restoreTemporaryMonitor: false)
        }
        if blocked {
            if inputEnabled {
                rawTouchMonitor.stop()
                pointerMonitor.stop()
                levelHUD.releaseAll()
                cursorGuard.stop()
            } else if practiceMonitoring {
                rawTouchMonitor.stop()
                pointerMonitor.stop()
                practiceMonitoring = false
                practiceCursorFrozen = false
                cursorGuard.stop()
            }
            Log.lifecycle("Gestures suspended in \(bundleIdentifier ?? "app") (blocked app)")
        } else {
            if inputEnabled {
                startInputMonitoring()
            } else if practiceModeEnabled {
                startPracticeMonitoring()
            }
            Log.lifecycle("Gestures resumed after blocked app")
        }
        updateInputStatus()
        refreshSymbolArming()
    }

    /// The global shortcut passes `showFeedback` so a full-screen app, where
    /// the menu bar icon is hidden, still gets a brief state confirmation.
    func toggleInput(showFeedback: Bool) {
        if inputEnabled {
            appSwitcher.cancel()
            rawTouchMonitor.stop()
            pointerMonitor.stop()
            // A black screen with gestures off would have no gesture exit.
            brightnessBlackout.dismiss()
            inputEnabled = false
            practiceMonitoring = false
            usingPointerFallback = false
            requiresInputMonitoring = false
            if symbolCapture != nil {
                cancelSymbolCapture(restoreTemporaryMonitor: false)
            }
            inputSettingsButton?.isHidden = false
            updateInputStatus()
            if showFeedback { showInputState(on: false) }
            levelHUD.releaseAll()
            cursorGuard.stop()
            for edge in Edge.allCases {
                cancelMomentum(edge)
                undoRedoTrackers.removeValue(forKey: edge)
            }
            // Turning input off should not end an active rehearsal.
            if practiceModeEnabled { startPracticeMonitoring() }
        } else {
            startInputMonitoring()
            if inputEnabled {
                practiceMonitoring = false
                updateInputStatus()
                lastGestureAt = Date()
                if showFeedback { showInputState(on: true) }
            }
        }
        refreshSymbolArming()
        updateStatusItem()
    }

    func showInputState(on: Bool) {
        guard frontmostWindowIsFullScreen() else { return }
        inputHUD.show(on: on)
    }

    /// The menu bar, and with it the status item, is hidden while another app
    /// is full screen. Accessibility is already used elsewhere; when it is not
    /// granted, prefer showing the confirmation over staying silent.
    func frontmostWindowIsFullScreen() -> Bool {
        guard AXIsProcessTrusted() else { return true }
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let axApp = AXUIElementCreateApplication(front.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, "AXFullScreen" as CFString, &value) == .success,
              let isFullScreen = value as? Bool else { return false }
        return isFullScreen
    }

    @objc func toggleTypingGuard(_ sender: ThemedSwitch) {
        typingGuardEnabled = sender.state == .on
        updateInputStatus()
    }

    @objc func toggleInputFromSwitch(_ sender: ThemedSwitch) {
        toggleInput()
        sender.state = inputEnabled ? .on : .off
    }

    @objc func toggleCornerTaps(_ sender: ThemedSwitch) {
        cornerTapsEnabled = sender.state == .on
        UserDefaults.standard.set(cornerTapsEnabled, forKey: "edgePilotCornerTaps")
        Log.lifecycle("Corner taps \(cornerTapsEnabled ? "enabled" : "disabled")")
        if selectedPage == "Trackpad" { refreshTrackpad() }
    }

    @objc func openAccessibilitySettings() {
        MediaActions.requestAccess()
    }

    @objc func showAutomationHelp() {
        showThemedMessage(title: "Automation Access", message: """
        macOS adds EdgePilot to Privacy & Security → Automation only after it asks to control a player.

        Open Music or Spotify so it is the active app, then use an EdgePilot media gesture (such as play/pause or skip) and approve the macOS permission prompt. Each player needs its own approval.

        If you previously denied the request, enable EdgePilot for that player in Privacy & Security → Automation.
        """)
    }

    @objc func toggleLaunchAtLogin(_ sender: ThemedSwitch) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                sender.state = .off
                Log.lifecycle("Launch at login disabled")
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    sender.state = .off
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    Log.lifecycle("Launch at login needs approval in System Settings")
                } else {
                    sender.state = .on
                    Log.lifecycle("Launch at login enabled")
                }
            }
        } catch {
            sender.state = service.status == .enabled ? .on : .off
            Log.failure("Launch at login change failed: \(error.localizedDescription)")
        }
    }

    @objc func togglePracticeMode(_ sender: ThemedSwitch) {
        setPracticeMode(sender.state == .on, name: "Gesture preview")
    }

    func setPracticeMode(_ enabled: Bool, name: String = "Practice mode") {
        practiceModeEnabled = enabled
        practiceSourceName = name
        // Only a Practice mode session parks the pointer, so only it
        // needs (and gets) the Esc exit. Gesture preview never freezes.
        setPracticeEscapeMonitorEnabled(enabled && name == "Practice mode")
        // Practice previews are key-free; tell the contact-thread gate.
        syncActivationGate()
        refreshSymbolArming()
        // Reseed preview levels from the real ones next time practice runs.
        previewBrightness = nil
        previewVolume = nil
        previewKeyboard = nil
        previewPosition = nil
        previewMediaAccumulator = 0
        refreshChipMeters()
        UserDefaults.standard.set(practiceModeEnabled, forKey: "edgePilotPracticeMode")
        Log.lifecycle("\(name) \(enabled ? "enabled" : "disabled")")
        if practiceModeEnabled {
            // Rehearsal gets its own monitor so the input switch can stay off.
            if !inputEnabled { startPracticeMonitoring() }
            // Park immediately for a Practice session (also when real input
            // is on: the rehearsal must not drag the pointer). Esc frees it.
            freezePracticeCursorIfNeeded()
        } else {
            stopPracticeMonitoring()
        }
        contactOverlay?.captionText = practiceCaptionText
        contactOverlay?.isHidden = !practiceModeEnabled || showingWelcome
        if !practiceModeEnabled {
            contactOverlay?.points = []
            contactOverlay?.needsDisplay = true
            setPracticeCursorFrozen(false)
        }
        updateStatusItem()
        inputHUD.showMessage(enabled ? "\(name) on" : "\(name) off",
                             symbolName: "hand.tap.fill")
        // Keep the visible page in sync (exit button on Trackpad, switch
        // state on Settings) whichever way practice was toggled.
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Settings", "Gestures", "Devices": rebuildSettingsPreservingScroll()
        default: break
        }
    }

    @objc func togglePracticeFromButton(_ sender: NSButton) {
        setPracticeMode(!practiceModeEnabled)
    }

    @objc func toggleStartInputOn(_ sender: ThemedSwitch) {
        startInputOn = sender.state == .on
        UserDefaults.standard.set(startInputOn, forKey: "edgePilotStartInputOn")
        Log.lifecycle("Start with input on \(startInputOn ? "enabled" : "disabled")")
    }

    /// Explicit Open/reopen actions bring the main window forward on its
    /// assigned Desktop.

    @objc func editShortcut() {
        shortcutRecorder.begin(
            attachedTo: window,
            current: hotkey.shortcut,
            validate: { [weak self] shortcut in
                guard let self else { return "EdgePilot is closing." }
                let result = self.hotkey.apply(shortcut)
                self.shortcutState = result
                switch result {
                case .registered: return nil
                case .conflict: return "That shortcut is already used by macOS or another app."
                case .failed: return "macOS rejected that shortcut. Try another."
                }
            },
            completion: { [weak self] shortcut in
                guard let self, let shortcut else { return }
                self.shortcutButton.title = "Change shortcut"
                self.shortcutButton.toolTip = "Change the input shortcut (currently \(self.hotkey.shortcut.hint))"
                self.updateInputStatus()
                if self.selectedPage == "Settings" {
                    self.showSettingsPage()
                } else if self.selectedPage == "Gestures" {
                    self.showGesturesPage()
                }
                Log.input("Shortcut changed to \(shortcut.display)")
            })
    }

    @objc func openInputMonitoringSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    /// Starts the pointer event tap used by the fallback. Raw trackpad mode
    /// needs no tap at all: the typing guard reads the session key timestamp
    /// directly, so it never depends on Input Monitoring.
    @discardableResult
    func configureAuxiliaryMonitor() -> Bool {
        pointerMonitor.stop()
        requiresInputMonitoring = false
        guard usingPointerFallback else { return true }
        let started = pointerMonitor.start()
        if !started { requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess }
        return started
    }

    func updateInputStatus() {
        // didBecomeActive can fire during the crash-restore prompt, before
        // the sidebar (and its status label) has been built.
        guard inputStatus != nil else { return }
        inputSettingsButton?.isHidden = false
        accessibilityStatus?.stringValue = MediaActions.canPostKeys
            ? "Granted — media keys and cursor control"
            : "Not granted — media keys and cursor control unavailable"
        if usingPointerFallback {
            inputMonitoringStatus?.stringValue = requiresInputMonitoring
                ? "Required — permission not granted"
                : "Allowed for pointer fallback"
        } else {
            inputMonitoringStatus?.stringValue = PointerEdgeMonitor.hasListenEventAccess
                ? "Granted — used only by pointer fallback"
                : "Not needed for raw trackpad mode"
        }
        inputSwitch?.state = inputEnabled ? .on : .off
        inputStatusDot?.layer?.backgroundColor = (shortcutState != .registered
            ? NSColor.systemOrange
            : (inputEnabled ? Ink.accent : Ink.faint)).cgColor
        if shortcutState != .registered {
            inputStatus.stringValue = "Shortcut unavailable — choose another"
            return
        }
        if practiceModeEnabled && !inputEnabled {
            inputStatus.stringValue = usingPointerFallback
                ? "Practice; pointer fallback"
                : "Practice; input off"
            return
        }
        guard inputEnabled else {
            inputStatus.stringValue = "Off — \(hotkey.shortcut.hint) to start"
            return
        }
        if let gate = activationGateText {
            inputStatus.stringValue = "On — \(gate) for edges & corners"
            if inputSuspendedForBlacklist {
                inputStatus.stringValue += " · paused in this app"
            }
            return
        }
        if usingPointerFallback {
            inputStatus.stringValue = typingGuardEnabled ? "Pointer fallback; typing guard on" : "Pointer fallback active"
        } else {
            inputStatus.stringValue = typingGuardEnabled ? "Trackpad active; typing guard on" : "Raw trackpad contacts active"
        }
        if inputSuspendedForBlacklist {
            inputStatus.stringValue += " · paused in this app"
        }
    }
}
