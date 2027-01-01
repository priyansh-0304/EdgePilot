import AppKit
import QuartzCore

extension AppDelegate {
    @objc func changeActivationKey(_ sender: NSButton) {
        switch sender.tag {
        case 0:
            activationGate.mode = .always
        case 1:
            activationGate.mode = .fn
        case 2:
            // "Hold key" without a chosen modifier asks for one first.
            guard activationGate.modifier != nil else {
                presentActivationModifierMenu(from: sender)
                return
            }
            activationGate.mode = .modifier
        default:
            return
        }
        enforceCornerTapActivationPolicy()
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key \(activationGate.description)")
    }

    @objc func chooseActivationModifierFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        HoverButton.setTipsSuppressed(false)
        setActivationModifier(tag: sender.tag)
    }

    func setActivationModifier(tag: Int) {
        let flags: NSEvent.ModifierFlags
        switch tag {
        case 0: flags = .control
        case 1: flags = .option
        case 2: flags = .command
        case 3: flags = .shift
        default: return
        }
        activationGate.modifier = flags
        activationGate.mode = .modifier
        enforceCornerTapActivationPolicy()
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key hold \(Shortcut.symbol(for: flags))")
    }

    @objc func clearActivationModifier() {
        activationGate.modifier = nil
        activationGate.mode = .always
        enforceCornerTapActivationPolicy()
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key always")
    }

    func presentActivationModifierMenu(from button: NSButton) {
        // Same themed popover as the app pickers. A stock NSMenu here
        // read as a foreign, system-gray list inside the Ink settings card.
        let choices: [(title: String, symbol: String, flags: NSEvent.ModifierFlags)] = [
            ("Control", "control", .control),
            ("Option", "option", .option),
            ("Command", "command", .command),
            ("Shift", "shift", .shift)
        ]
        let rows = choices.enumerated().map { index, choice in
            popoverRow(symbol: choice.symbol, title: choice.title,
                       selected: activationGate.modifier == choice.flags,
                       action: #selector(chooseActivationModifierFromPopover(_:)),
                       tag: index)
        }
        presentPopover(rows: rows, anchor: button, preferredEdge: .minY,
                       highlightsAnchor: false)
    }

    func configureAppSwitcher() {
        appSwitcher.setStatus = { [weak self] text in self?.inputStatus.stringValue = text }
        appSwitcher.refreshChips = { [weak self] in self?.refreshChipMeters() }
        appSwitcher.haptic = { [weak self] in self?.hapticStep() }
        appSwitcher.suppressTyping = { [weak self] in
            self?.rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
        }
        appSwitcher.postKey = { [weak self] keyCode, flags in
            self?.postKeyCombo(keyCode: keyCode, flags: flags) ?? false
        }
        appSwitcher.presentMainWindow = { [weak self] in self?.presentMainWindow() }
    }

    func configureActivationGate() {
        activationGate.isPracticeMode = { [weak self] in self?.practiceModeEnabled ?? false }
        activationGate.isScreenLocked = { [weak self] in self?.screenIsLocked ?? false }
        activationGate.applyToMonitor = { [weak self] mode, modifier, practice in
            guard let self else { return }
            self.rawTouchMonitor.activationMode = mode.rawValue
            self.rawTouchMonitor.activationModifierFlags = modifier.map { $0.rawValue } ?? 0
            self.rawTouchMonitor.practiceMode = practice
        }
        activationGate.onRelease = { [weak self] in self?.releaseGatedGesture() }
    }

    func persistActivationSettings() {
        activationGate.persist()
    }

    func loadActivationSettings() {
        activationGate.load()
    }

    /// Keeps the contact-thread gate and the release watchdog in step with the
    /// chosen mode. Practice mode ignores the gate entirely.
    func syncActivationGate() {
        activationGate.sync()
    }

    func releaseGatedGesture() {
        liveStrokeHUD.hide()
        contactOverlay?.strokePoints = []
        contactOverlay?.needsDisplay = true
        appSwitcher.cancel()
        cursorGuard.suppressing = false
        cursorGuard.unfreeze()
        levelHUD.releaseAll()
        secondaryFiredEdges.removeAll()
        discreteFiredEdges.removeAll()
        undoRedoTrackers.removeAll()
        mediaScrubSeekedSeconds = nil
        mediaScrubSessionActive = false
        edgeVelocities.removeAll()
        edgeLastDeltaAt.removeAll()
        for edge in Edge.allCases { cancelMomentum(edge) }
        updateInputStatus()
    }

    func activationKeyHeld() -> Bool {
        activationGate.isHeld()
    }

    var activationGateText: String? { activationGate.gateText }

    var activationKeyName: String? { activationGate.keyName }

    var activationDescription: String { activationGate.description }

    func activationDetailText() -> String {
        activationGate.detailText()
    }

    func refreshActivationButtons() {
        let titles = ["Always", "Hold fn", activationGate.modifier.map { "Hold \(Shortcut.symbol(for: $0))" } ?? "Hold key"]
        for (index, button) in activationButtons.enumerated() {
            guard index < titles.count else { break }
            button.title = titles[index]
            button.setAccessibilityLabel("Activation key: \(titles[index])")
            let selected: Bool
            switch activationGate.mode {
            case .always: selected = index == 0
            case .fn: selected = index == 1
            case .modifier: selected = index == 2
            }
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
        activationKeyClearButton?.isHidden = activationGate.mode != .modifier
        let detail = activationDetailText()
        activationDetailLabel?.stringValue = detail
        activationDetailLabel?.toolTip = detail
        updateInputStatus()
        syncActivationGate()
        if symbolCapture != nil,
           !SymbolCapturePolicy.allowsTrainingCapture(activationMode: activationGate.mode) {
            cancelSymbolCapture()
            if selectedPage == "Symbols" { showSymbolsPage() }
        } else if symbolPresetPickerActive, selectedPage == "Symbols" {
            // Draw-your-own availability follows the activation mode.
            showSymbolsPage()
        }
        refreshSymbolArming()
    }
}
