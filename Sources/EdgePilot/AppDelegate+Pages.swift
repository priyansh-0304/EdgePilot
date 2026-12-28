import AppKit
import ServiceManagement
import QuartzCore

extension AppDelegate {
    func showHowToUsePage() {
        clearContent()
        let title = label("How to Use", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Edges, corners, secondary actions and presets — in plain language.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let howCard = card(radius: 14)
        let howCap = eyebrow("HOW TO USE")
        add(howCap, to: howCard, constraints: [
            howCap.leadingAnchor.constraint(equalTo: howCard.leadingAnchor, constant: 16),
            howCap.topAnchor.constraint(equalTo: howCard.topAnchor, constant: 15)
        ])
        var howPrevious: NSView = howCap
        let howTopics: [(icon: String, title: String, detail: String)] = [
            ("keyboard", "Turn gestures on or off",
             "Double-tap Command, click the switch in the menu bar dropdown, or use the Input switch in the sidebar. Input starts off unless you turn on “Start with input on” in Settings."),
            ("rectangle.split.2x2", "Edges: slide to adjust",
             "Slide a finger along a trackpad edge to run its action — brightness, volume, keyboard light or media scrub. App switcher is offered on the top and bottom edges only: while you slide, the macOS switcher follows your finger, and lifting opens the highlighted app immediately. Click an edge chip on Trackpad to change it."),
            ("bolt.fill", "Speed, Shift and Option",
             "Fast flicks move more and coast briefly after you lift. Hold Shift while sliding for fine steps. Hold Option while swiping — or while resting still on the edge — for that edge’s secondary action, chosen per edge under Secondary: mute, Dark Mode, play/pause, switch audio output and so on."),
            ("hand.tap.fill", "Corners: tap once or twice",
             "Touch a corner and lift to run its action. At the top of the corner’s dropdown choose Single tap (one quick touch) or Double tap (two quick touches); the chip badge shows ×1 or ×2."),
            ("display", "Displays and sound output",
             "Brightness follows the pointer: swipe a display’s edge and that display changes, including external monitors over DDC/CI, each remembering its own level. The volume popup shows a speaker symbol for the current output. The Devices page lists every display and output; choose Switch Audio Output as an Option-secondary on a volume edge to cycle outputs one swipe at a time."),
            ("fn", "Activation key and haptic ticks",
             "On the Gestures page, choose Always, Hold fn, or Hold key (then pick ⌃, ⌥, ⌘ or ⇧). With a hold option, edges and corners respond only while that key is down; with the key up the cursor stays free and nothing fires. Practice never needs the key. Haptic ticks are on by default; turn them off in Settings if you prefer no trackpad feedback while sliding."),
            ("eye", "Practice safely first",
             "Turn on Gesture preview on the Gestures page to see touches live — the pointer freezes only while an edge or corner action is engaged — or Practice mode on Trackpad for a dedicated rehearsal where it stays parked the whole time (press Esc to exit and free it). Nothing changes on your Mac either way."),
            ("paintpalette.fill", "Presets and app profiles",
             "The Trackpad Presets and App buttons only select. Edit presets on the Gestures page, and app gestures on Apps (Save or Cancel there). Auto colours the app from your wallpaper — the Spaces question in Settings controls how often it samples.")
        ]
        for topic in howTopics {
            let row = NSView()
            let icon = symbol(topic.icon, color: Ink.accent, size: 16)
            let detailLabel = label(topic.detail, size: 11, color: Ink.muted)
            detailLabel.maximumNumberOfLines = 0
            detailLabel.lineBreakMode = .byWordWrapping
            detailLabel.cell?.wraps = true
            detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let topicTitle = label(topic.title, size: 12, color: Ink.primary, weight: .semibold)
            let copy = vertical([topicTitle, detailLabel], spacing: 2)
            // Fill the row so wrapping follows the real card width rather
            // than the label's intrinsic width.
            NSLayoutConstraint.activate([
                topicTitle.widthAnchor.constraint(equalTo: copy.widthAnchor),
                detailLabel.widthAnchor.constraint(equalTo: copy.widthAnchor)
            ])
            // The row grows with its copy: a fixed height used to clip the
            // longer topics and centre the icon against the wrong baseline.
            add(icon, to: row, constraints: [
                icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
                icon.topAnchor.constraint(equalTo: row.topAnchor, constant: 1),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16)
            ])
            add(copy, to: row, constraints: [
                copy.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
                copy.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
                copy.topAnchor.constraint(equalTo: row.topAnchor),
                copy.bottomAnchor.constraint(equalTo: row.bottomAnchor)
            ])
            add(row, to: howCard, constraints: [
                row.leadingAnchor.constraint(equalTo: howCard.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: howCard.trailingAnchor),
                row.topAnchor.constraint(equalTo: howPrevious.bottomAnchor, constant: 16)
            ])
            howPrevious = row
        }
        add(howCard, to: content, constraints: [
            howCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            howCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            howCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            howCard.bottomAnchor.constraint(equalTo: howPrevious.bottomAnchor, constant: 18)
        ])
        // Welcome replay as a centred box at the end (was a Settings row).
        let welcomeBox = WelcomeBoxView()
        welcomeBox.wantsLayer = true
        welcomeBox.layer?.backgroundColor = Ink.inset.cgColor
        welcomeBox.layer?.cornerRadius = 12
        welcomeBox.layer?.cornerCurve = .continuous
        welcomeBox.layer?.borderWidth = 1
        welcomeBox.layer?.borderColor = Ink.stroke.cgColor
        welcomeBox.onClick = { [weak self] in self?.showWelcomeFromSettings() }
        let welcomeTitle = label("Show welcome screen", size: 13, color: Ink.primary, weight: .semibold)
        welcomeTitle.alignment = .center
        let welcomeDetail = label("Replay the first-launch demo", size: 11, color: Ink.muted)
        welcomeDetail.alignment = .center
        let welcomeStack = vertical([welcomeTitle, welcomeDetail], spacing: 3)
        add(welcomeStack, to: welcomeBox, constraints: [
            welcomeStack.centerXAnchor.constraint(equalTo: welcomeBox.centerXAnchor),
            welcomeStack.centerYAnchor.constraint(equalTo: welcomeBox.centerYAnchor),
            welcomeStack.leadingAnchor.constraint(greaterThanOrEqualTo: welcomeBox.leadingAnchor, constant: 16),
            welcomeStack.trailingAnchor.constraint(lessThanOrEqualTo: welcomeBox.trailingAnchor, constant: -16)
        ])
        add(welcomeBox, to: content, constraints: [
            welcomeBox.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            welcomeBox.widthAnchor.constraint(equalToConstant: 340),
            welcomeBox.heightAnchor.constraint(equalToConstant: 64),
            welcomeBox.topAnchor.constraint(equalTo: howCard.bottomAnchor, constant: 20)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: welcomeBox.bottomAnchor, constant: 28).isActive = true
    }

    func showGesturesPage() {
        clearContent()
        let title = label("Gestures", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("How swipes feel and respond.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let feel = card(radius: 14)
        let feelCap = eyebrow("GESTURE FEEL")
        add(feelCap, to: feel, constraints: [
            feelCap.leadingAnchor.constraint(equalTo: feel.leadingAnchor, constant: 16),
            feelCap.topAnchor.constraint(equalTo: feel.topAnchor, constant: 15)
        ])
        let feelHint = label("Tune how swipes respond", size: 11, color: Ink.faint)
        add(feelHint, to: feel, constraints: [
            feelHint.trailingAnchor.constraint(equalTo: feel.trailingAnchor, constant: -16),
            feelHint.centerYAnchor.constraint(equalTo: feelCap.centerYAnchor)
        ])

        let slider = NSSlider(value: sensitivity, minValue: 0.4, maxValue: 2.5, target: self, action: #selector(changeSensitivity(_:)))
        slider.isContinuous = true
        slider.controlSize = .small
        slider.trackFillColor = Ink.accent
        slider.setAccessibilityLabel("Swipe sensitivity")
        slider.widthAnchor.constraint(equalToConstant: 130).isActive = true
        let readout = label("\(Int(sensitivity * 100))%", size: 11, color: Ink.accent, weight: .medium)
        readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        readout.widthAnchor.constraint(equalToConstant: 40).isActive = true
        sensitivityLabel = readout
        var previous: NSView = feelCap
        previous = addSettingsRow(to: feel, after: previous, name: "Swipe sensitivity",
                                  detail: "How far to move for a full adjustment",
                                  accessory: horizontal([slider, readout], spacing: 10))

        let cornerSwitch = ThemedSwitch()
        cornerSwitch.state = cornerTapsEnabled ? .on : .off
        cornerSwitch.controlSize = .small
        cornerSwitch.setAccessibilityLabel("Corner taps")
        cornerSwitch.target = self
        cornerSwitch.action = #selector(toggleCornerTaps(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Corner taps",
                                  detail: "Tap a corner to run its action",
                                  accessory: cornerSwitch)

        let typingSwitch = ThemedSwitch()
        typingSwitch.state = typingGuardEnabled ? .on : .off
        typingSwitch.controlSize = .small
        typingSwitch.setAccessibilityLabel("Typing guard")
        typingSwitch.target = self
        typingSwitch.action = #selector(toggleTypingGuard(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Typing guard",
                                  detail: "Ignore edge swipes for 1 s after typing",
                                  accessory: typingSwitch)

        activationButtons = [("Always", 0), ("Hold fn", 1), ("Hold key", 2)].map { title, tag in
            let button = pillButton(title: title, action: #selector(changeActivationKey(_:)))
            button.tag = tag
            button.setAccessibilityLabel("Activation key: \(title)")
            return button
        }
        let clearActivation = pillButton(title: "×", action: #selector(clearActivationModifier))
        clearActivation.setAccessibilityLabel("Clear activation key and use Always")
        clearActivation.toolTip = "Clear the chosen key and use Always"
        activationKeyClearButton = clearActivation
        let detail = label(activationDetailText(), size: 11, color: Ink.muted)
        activationDetailLabel = detail
        previous = addSettingsRow(to: feel, after: previous, name: "Activation key",
                                  detail: "", accessory: horizontal(activationButtons + [clearActivation], spacing: 6),
                                  detailLabel: detail)
        refreshActivationButtons()

        let hapticsSwitch = ThemedSwitch()
        hapticsSwitch.state = hapticsEnabled ? .on : .off
        hapticsSwitch.controlSize = .small
        hapticsSwitch.setAccessibilityLabel("Haptic ticks")
        hapticsSwitch.target = self
        hapticsSwitch.action = #selector(toggleHaptics(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Haptic ticks",
                                  detail: "Small trackpad tick while sliding (off by default)",
                                  accessory: hapticsSwitch)

        let practiceSwitch = ThemedSwitch()
        practiceSwitch.state = practiceModeEnabled ? .on : .off
        practiceSwitch.controlSize = .small
        practiceSwitch.setAccessibilityLabel("Gesture preview")
        practiceSwitch.target = self
        practiceSwitch.action = #selector(togglePracticeMode(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Gesture preview",
                                  detail: "See touches and zones without applying actions",
                                  accessory: practiceSwitch)

        let autoOffChoices: [(String, Double)] = [("Off", 0), ("5 min", 5), ("15 min", 15), ("30 min", 30), ("60 min", 60)]
        // Themed pills instead of the system segmented bezel, which rendered
        // as a foreign gray box against the palettes.
        autoOffButtons = autoOffChoices.enumerated().map { index, choice in
            let button = pillButton(title: choice.0, action: #selector(changeAutoOffMinutes(_:)))
            button.tag = index
            button.setAccessibilityLabel("Auto-off after \(choice.0)")
            return button
        }
        refreshAutoOffButtons()
        previous = addSettingsRow(to: feel, after: previous, name: "Auto-off timer",
                                  detail: "Turn input off after inactivity",
                                  accessory: horizontal(autoOffButtons, spacing: 6))

        func presetButton(_ title: String, _ action: Selector) -> NSButton {
            pillButton(title: title, action: action)
        }
        let addPresetButton = pillButton(title: "+", action: #selector(addCustomPreset))
        addPresetButton.toolTip = "Create a preset on the Trackpad page"
        addPresetButton.setAccessibilityLabel("Add custom preset")
        let presets = horizontal([
            presetButton("Default", #selector(applyPresetDefault)),
            presetButton("Media", #selector(applyPresetMedia)),
            presetButton("Presentation", #selector(applyPresetPresentation)),
            addPresetButton
        ], spacing: 8)
        previous = addSettingsRow(to: feel, after: previous, name: "Presets",
                                  detail: "Open a scheme on Trackpad, then Save or Cancel",
                                  accessory: presets)

        if !customPresets.isEmpty {
            var customViews: [NSView] = []
            for (index, preset) in customPresets.enumerated() {
                let applyButton = presetButton(preset.name, #selector(applyCustomPreset(_:)))
                applyButton.tag = index
                applyButton.toolTip = "Edit the \(preset.name) preset on the Trackpad page"
                let deleteButton = NSButton(title: "×", target: self, action: #selector(deleteCustomPreset(_:)))
                deleteButton.isBordered = false
                deleteButton.font = Ink.type(15, .semibold)
                deleteButton.contentTintColor = .systemRed
                deleteButton.tag = index
                deleteButton.toolTip = "Delete the \(preset.name) preset"
                deleteButton.setAccessibilityLabel("Delete \(preset.name) preset")
                deleteButton.widthAnchor.constraint(equalToConstant: 18).isActive = true
                customViews.append(applyButton)
                customViews.append(deleteButton)
            }
            previous = addSettingsRow(to: feel, after: previous, name: "My presets",
                                      detail: "Your saved edge schemes",
                                      accessory: horizontal(customViews, spacing: 6))
        }

        let zoneConfigs: [(tag: Int, name: String, detail: String, min: Double, max: Double, value: Double)] = [
            (0, "Edge width", "How close to the edge a swipe must start", 0.03, 0.10, rawTouchMonitor.edgeBand),
            (1, "Corner size", "How large a corner double-tap target is", 0.10, 0.25, rawTouchMonitor.cornerZone),
            (2, "Activation distance", "Movement along the edge before a swipe counts", 0.002, 0.030, rawTouchMonitor.activationTravel)
        ]
        for config in zoneConfigs {
            let slider = NSSlider(value: config.value, minValue: config.min, maxValue: config.max,
                                  target: self, action: #selector(changeZone(_:)))
            slider.controlSize = .small
            slider.trackFillColor = Ink.accent
            slider.tag = config.tag
            slider.setAccessibilityLabel(config.name)
            slider.widthAnchor.constraint(equalToConstant: 130).isActive = true
            let readout = label(Self.zoneText(config.value), size: 11, color: Ink.accent, weight: .medium)
            readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            readout.widthAnchor.constraint(equalToConstant: 40).isActive = true
            zoneReadouts[config.tag] = readout
            previous = addSettingsRow(to: feel, after: previous, name: config.name,
                                      detail: config.detail,
                                      accessory: horizontal([slider, readout], spacing: 10))
        }

        // Collapsible: the header row alone is visible until its dropdown
        // pill is clicked, then the four per-edge rows open beneath it.
        let invertDetail = label(invertedEdges.isEmpty ? "No edges inverted" : "\(invertedEdges.count) of 4 inverted",
                                 size: 11, color: Ink.muted)
        invertDetailLabel = invertDetail
        let invertToggle = sectionChevronButton(expanded: invertExpanded,
                                                action: #selector(toggleInvertSection(_:)),
                                                label: "Show or hide edge inversion")
        previous = addSettingsRow(to: feel, after: previous, name: "Invert edges",
                                  detail: "Reverse one edge's swipe direction",
                                  accessory: invertToggle, detailLabel: invertDetail)

        if invertExpanded {
            for (index, edge) in Edge.allCases.enumerated() {
                let edgeSwitch = ThemedSwitch()
                edgeSwitch.controlSize = .small
                edgeSwitch.tag = index
                edgeSwitch.state = invertedEdges.contains(edge) ? .on : .off
                edgeSwitch.setAccessibilityLabel("Invert \(edge.rawValue)")
                edgeSwitch.target = self
                edgeSwitch.action = #selector(toggleInvertSwitch(_:))
                let stateLabel = label(invertedEdges.contains(edge) ? "Inverted" : "Normal",
                                       size: 11, color: Ink.muted, weight: .medium)
                stateLabel.widthAnchor.constraint(equalToConstant: 58).isActive = true
                invertStateLabels[edge] = stateLabel
                previous = addSettingsRow(to: feel, after: previous, name: edge.rawValue,
                                          detail: "Reverse this edge's swipe direction",
                                          accessory: horizontal([stateLabel, edgeSwitch], spacing: 10))
            }
        }

        let actionToggle = sectionChevronButton(expanded: actionSensExpanded,
                                                action: #selector(toggleActionSensSection(_:)),
                                                label: "Show or hide per-edge sensitivity")
        previous = addSettingsRow(to: feel, after: previous, name: "Action sensitivity",
                                  detail: "Per-edge speed on top of swipe sensitivity",
                                  accessory: actionToggle)

        if actionSensExpanded {
            for (index, edge) in Edge.allCases.enumerated() {
                let assigned = assignments[edge]?.rawValue ?? "Off"
                let value = edgeMultipliers[edge] ?? 1
                let slider = NSSlider(value: value, minValue: 0.25, maxValue: 2.0,
                                      target: self, action: #selector(changeEdgeSensitivity(_:)))
                slider.controlSize = .small
                slider.trackFillColor = Ink.accent
                slider.tag = index
                slider.setAccessibilityLabel("\(edge.rawValue) sensitivity")
                slider.widthAnchor.constraint(equalToConstant: 150).isActive = true
                let readout = label("\(Int((value * 100).rounded()))%",
                                    size: 11, color: Ink.accent, weight: .medium)
                readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                readout.widthAnchor.constraint(equalToConstant: 44).isActive = true
                edgeSensReadouts[edge] = readout
                let detail = label("\(assigned) · \(Int((value * 100).rounded()))% of swipe sensitivity",
                                   size: 11, color: Ink.muted)
                edgeSensDetails[edge] = detail
                previous = addSettingsRow(to: feel, after: previous, name: edge.rawValue,
                                          detail: "",
                                          accessory: horizontal([slider, readout], spacing: 12),
                                          detailLabel: detail)
            }
        }

        let shortcutHint = label(hotkey.shortcut.hint, size: 11, color: Ink.muted)
        let shortcutValue = NSButton(title: "Change…", target: self, action: #selector(editShortcut))
        shortcutValue.isBordered = false
        shortcutValue.font = Ink.type(11, .semibold)
        shortcutValue.contentTintColor = Ink.accent
        shortcutValue.toolTip = "Change the shortcut that turns edge controls on and off"
        previous = addSettingsRow(to: feel, after: previous, name: "Input shortcut",
                                  detail: "Turn edge controls on and off",
                                  accessory: horizontal([shortcutHint, shortcutValue], spacing: 12))
        add(feel, to: content, constraints: [
            feel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            feel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            feel.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            feel.bottomAnchor.constraint(equalTo: previous.bottomAnchor, constant: 14)
        ])

        content.bottomAnchor.constraint(greaterThanOrEqualTo: feel.bottomAnchor, constant: 28).isActive = true
    }

    func showDevicesPage() {
        clearContent()
        let title = label("Devices", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Displays and sound output around the edges.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let displaysCard = card(radius: 14)
        let displaysCap = eyebrow("DISPLAYS")
        add(displaysCap, to: displaysCard, constraints: [
            displaysCap.leadingAnchor.constraint(equalTo: displaysCard.leadingAnchor, constant: 16),
            displaysCap.topAnchor.constraint(equalTo: displaysCard.topAnchor, constant: 15)
        ])
        var previous: NSView = displaysCap
        let displays = DisplayBrightness.activeDisplays()
        if displays.isEmpty {
            previous = addSettingsRow(to: displaysCard, after: previous, name: "No displays found",
                                      detail: "EdgePilot could not list any active display",
                                      accessory: label("", size: 11, color: Ink.muted))
        }
        for info in displays {
            let supported = DisplayBrightness.canChange(info.id)
            let levelText: String
            if info.isBuiltin {
                levelText = "\(Int((currentBrightness * 100).rounded()))%"
            } else if let level = displayLevels[info.id] {
                levelText = "\(Int((level * 100).rounded()))%"
            } else {
                levelText = "—"
            }
            let kind = info.isBuiltin ? "Built-in" : "External"
            let detail = "\(kind) · \(supported ? "Brightness supported" : "Brightness unavailable") · \(levelText)"
            previous = addSettingsRow(to: displaysCard, after: previous, name: info.name,
                                      detail: detail,
                                      accessory: pillButton(title: "Refresh", action: #selector(refreshDevicesPage)))
        }
        add(displaysCard, to: content, constraints: [
            displaysCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            displaysCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            displaysCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            displaysCard.bottomAnchor.constraint(equalTo: previous.bottomAnchor, constant: 14)
        ])

        let audioCard = card(radius: 14)
        let audioCap = eyebrow("AUDIO OUTPUT")
        add(audioCap, to: audioCard, constraints: [
            audioCap.leadingAnchor.constraint(equalTo: audioCard.leadingAnchor, constant: 16),
            audioCap.topAnchor.constraint(equalTo: audioCard.topAnchor, constant: 15)
        ])
        var audioPrevious: NSView = audioCap
        refreshOutputDeviceInfo()
        let currentName = currentOutputName ?? "No output device"
        audioPrevious = addSettingsRow(to: audioCard, after: audioPrevious, name: "Current output",
                                       detail: currentName,
                                       accessory: pillButton(title: "Switch", action: #selector(switchAudioOutputFromDevices)))
        let devices = SystemActions.outputDevices()
        for (index, device) in devices.enumerated() {
            let isCurrent = device.id == SystemActions.currentOutputDevice()?.id
            let accessory: NSView
            if isCurrent {
                accessory = label("✓", size: 13, color: Ink.accent, weight: .semibold)
            } else {
                let useButton = pillButton(title: "Use", action: #selector(useAudioOutput(_:)))
                useButton.tag = index
                accessory = useButton
            }
            audioPrevious = addSettingsRow(to: audioCard, after: audioPrevious, name: device.name,
                                           detail: Self.audioTransportLabel(device.transportType),
                                           accessory: accessory)
        }
        if devices.isEmpty {
            audioPrevious = addSettingsRow(to: audioCard, after: audioPrevious, name: "No audio outputs found",
                                           detail: "CoreAudio reported no output-capable devices",
                                           accessory: label("", size: 11, color: Ink.muted))
        }
        add(audioCard, to: content, constraints: [
            audioCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            audioCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            audioCard.topAnchor.constraint(equalTo: displaysCard.bottomAnchor, constant: 20),
            audioCard.bottomAnchor.constraint(equalTo: audioPrevious.bottomAnchor, constant: 14)
        ])

        let note = label("Tip: make \u{201C}Switch Audio Output\u{201D} the Option-secondary on a volume edge to cycle outputs without opening this page.", size: 11, color: Ink.faint)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            note.topAnchor.constraint(equalTo: audioCard.bottomAnchor, constant: 16)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: note.bottomAnchor, constant: 28).isActive = true
    }

    func showSettingsPage() {
        clearContent()
        let title = label("Settings", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Appearance, permissions, and startup.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let appearanceCard = card(radius: 14)
        let appearanceCap = eyebrow("APPEARANCE")
        add(appearanceCap, to: appearanceCard, constraints: [
            appearanceCap.leadingAnchor.constraint(equalTo: appearanceCard.leadingAnchor, constant: 16),
            appearanceCap.topAnchor.constraint(equalTo: appearanceCard.topAnchor, constant: 15)
        ])
        let themeMode: ThemeMode = wallpaperThemeEnabled
            ? .auto : (AppTheme.current.isDark ? .dark : .light)
        let themeControl = ThemePicker()
        themeControl.mode = themeMode
        if let from = pendingThemePickerSlideFrom {
            themeControl.holdHighlight(at: from)
        }
        themePicker = themeControl
        themeControl.target = self
        themeControl.action = #selector(changeTheme(_:))
        themeControl.widthAnchor.constraint(equalToConstant: 168).isActive = true
        themeControl.heightAnchor.constraint(equalToConstant: 26).isActive = true
        // Auto is not instant: the sampling timer and the palette guard mean a
        // new wallpaper can take a few seconds to show up. Say so on demand
        // rather than cluttering the row.
        let themeInfo = NSButton()
        themeInfo.isBordered = false
        themeInfo.image = NSImage(systemSymbolName: "info.circle",
                                  accessibilityDescription: "About Auto theme timing")
        themeInfo.imagePosition = .imageOnly
        themeInfo.contentTintColor = Ink.faint
        themeInfo.target = self
        themeInfo.action = #selector(showThemeTimingInfo(_:))
        themeInfo.toolTip = themeTimingMessage
        themeInfo.setAccessibilityLabel("About Auto theme timing")
        themeInfo.widthAnchor.constraint(equalToConstant: 16).isActive = true
        themeInfo.heightAnchor.constraint(equalToConstant: 16).isActive = true
        let themeHeading = horizontal([label("Theme", size: 12, color: Ink.primary,
                                             weight: .medium), themeInfo], spacing: 6)
        let themeTitle = vertical([
            themeHeading,
            label(themeDescription(themeMode), size: 11, color: Ink.muted)
        ], spacing: 2)
        let appearanceRow = addSettingsRow(to: appearanceCard, after: appearanceCap,
                                           content: themeTitle,
                                           accessory: themeControl)
        // Asked directly because only the person knows: with a different
        // picture per Space, Auto must re-sample periodically (no system
        // notification exists); without one, sampling on launch, activation,
        // wake, and wallpaper change is enough and the periodic screenshots stop.
        multipleSpacesButtons = [("No", 0), ("Yes", 1)].map { title, tag in
            let button = pillButton(title: title, action: #selector(changeWallpapersPerSpace(_:)))
            button.tag = tag
            button.setAccessibilityLabel(title == "Yes"
                ? "Different wallpaper in each Space, Yes"
                : "Different wallpaper in each Space, No")
            return button
        }
        refreshMultipleSpacesButtons()
        let spacesRow = addSettingsRow(to: appearanceCard, after: appearanceRow,
                                       name: "Different wallpaper in each Space?",
                                       detail: "Yes: re-samples every 10s (per-Space/live backgrounds). No: event-only (launch, activation, wake, change)",
                                       accessory: horizontal(multipleSpacesButtons, spacing: 6))
        // Auto needs Screen Recording only when the picture sits inside
        // another app. Say so in place, because the system alert will not
        // reappear after a denial.
        let needsPermission = wallpaperPermissionNeeded()
        settingsWallpaperWarningShown = needsPermission
        let cardBottomRow: NSView
        if needsPermission {
            let warning = vertical([
                label("Screen Recording is off", size: 12, color: Ink.primary, weight: .medium),
                label("Turn on EdgePilot in System Settings, then reopen it.", size: 11, color: Ink.muted)
            ], spacing: 2)
            cardBottomRow = addSettingsRow(
                to: appearanceCard, after: spacesRow, content: warning,
                accessory: pillButton(title: "Open Settings", action: #selector(openWallpaperSettings)))
        } else {
            cardBottomRow = spacesRow
        }
        add(appearanceCard, to: content, constraints: [
            appearanceCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appearanceCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appearanceCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            appearanceCard.bottomAnchor.constraint(equalTo: cardBottomRow.bottomAnchor, constant: 14)
        ])

        // Build both cards before anchoring their visual order; in this
        // flipped scroll document the constraints below determine the order.
        let startup = card(radius: 14)
        let startupCap = eyebrow("STARTUP")
        add(startupCap, to: startup, constraints: [
            startupCap.leadingAnchor.constraint(equalTo: startup.leadingAnchor, constant: 16),
            startupCap.topAnchor.constraint(equalTo: startup.topAnchor, constant: 15)
        ])
        let loginTitle = label("Launch at login", size: 12, color: Ink.primary, weight: .medium)
        let loginDetail = label("Start EdgePilot when you sign in", size: 11, color: Ink.muted)
        let loginCopy = vertical([loginTitle, loginDetail], spacing: 2)
        let loginSwitch = ThemedSwitch()
        loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
        loginSwitch.controlSize = .small
        loginSwitch.setAccessibilityLabel("Launch at login")
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLaunchAtLogin(_:))
        launchAtLoginToggle = loginSwitch
        var startupPrevious = addSettingsRow(to: startup, after: startupCap, content: loginCopy, accessory: loginSwitch)

        let startTitle = label("Start with input on", size: 12, color: Ink.primary, weight: .medium)
        let startDetail = label("Turn input on automatically at launch", size: 11, color: Ink.muted)
        let startCopy = vertical([startTitle, startDetail], spacing: 2)
        let startSwitch = ThemedSwitch()
        startSwitch.state = startInputOn ? .on : .off
        startSwitch.controlSize = .small
        startSwitch.setAccessibilityLabel("Start with input on")
        startSwitch.target = self
        startSwitch.action = #selector(toggleStartInputOn(_:))
        startupPrevious = addSettingsRow(to: startup, after: startupPrevious, content: startCopy, accessory: startSwitch)

        let hideDockTitle = label("Hide from Dock", size: 12, color: Ink.primary, weight: .medium)
        let hideDockDetail = label("Menu-bar only, no Dock icon", size: 11, color: Ink.muted)
        let hideDockCopy = vertical([hideDockTitle, hideDockDetail], spacing: 2)
        let hideDockSwitch = ThemedSwitch()
        hideDockSwitch.state = hideFromDock ? .on : .off
        hideDockSwitch.controlSize = .small
        hideDockSwitch.setAccessibilityLabel("Hide from Dock")
        hideDockSwitch.target = self
        hideDockSwitch.action = #selector(toggleHideFromDock(_:))
        startupPrevious = addSettingsRow(to: startup, after: startupPrevious, content: hideDockCopy, accessory: hideDockSwitch)

        let exportButton = pillButton(title: "Export…", action: #selector(exportSettings))
        let importButton = pillButton(title: "Import…", action: #selector(importSettings))
        startupPrevious = addSettingsRow(to: startup, after: startupPrevious, name: "Settings file",
                                         detail: "Back up or restore all EdgePilot settings",
                                         accessory: horizontal([exportButton, importButton], spacing: 8))
        let permissions = card(radius: 14)
        let permissionsCap = eyebrow("PERMISSIONS")
        add(permissionsCap, to: permissions, constraints: [
            permissionsCap.leadingAnchor.constraint(equalTo: permissions.leadingAnchor, constant: 16),
            permissionsCap.topAnchor.constraint(equalTo: permissions.topAnchor, constant: 15)
        ])
        var permissionPrevious: NSView = permissionsCap

        let accessibilityTitle = label("Accessibility", size: 12, color: Ink.primary, weight: .medium)
        accessibilityStatus = label("", size: 11, color: Ink.muted)
        let accessibilityCopy = vertical([accessibilityTitle, accessibilityStatus!], spacing: 2)
        accessibilityButton = linkButton(title: "Open Settings", action: #selector(openAccessibilitySettings))
        permissionPrevious = addSettingsRow(to: permissions, after: permissionPrevious, content: accessibilityCopy,
                                            accessory: accessibilityButton)

        let inputTitle = label("Input Monitoring", size: 12, color: Ink.primary, weight: .medium)
        inputMonitoringStatus = label("", size: 11, color: Ink.muted)
        let inputCopy = vertical([inputTitle, inputMonitoringStatus!], spacing: 2)
        inputSettingsButton = linkButton(title: "Open Settings", action: #selector(openInputMonitoringSettings))
        permissionPrevious = addSettingsRow(to: permissions, after: permissionPrevious, content: inputCopy,
                                            accessory: inputSettingsButton)

        let automationTitle = label("Automation", size: 12, color: Ink.primary, weight: .medium)
        let automationDetail = label("Music and Spotify media gestures", size: 11, color: Ink.muted)
        let automationCopy = vertical([automationTitle, automationDetail], spacing: 2)
        let automationButton = linkButton(title: "How to enable", action: #selector(showAutomationHelp))
        permissionPrevious = addSettingsRow(to: permissions, after: permissionPrevious, content: automationCopy,
                                            accessory: automationButton)
        add(permissions, to: content, constraints: [
            permissions.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            permissions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            permissions.bottomAnchor.constraint(equalTo: permissionPrevious.bottomAnchor, constant: 14)
        ])
        add(startup, to: content, constraints: [
            startup.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            startup.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            startup.bottomAnchor.constraint(equalTo: startupPrevious.bottomAnchor, constant: 14)
        ])
        NSLayoutConstraint.activate([
            startup.topAnchor.constraint(equalTo: appearanceCard.bottomAnchor, constant: 20),
            permissions.topAnchor.constraint(equalTo: startup.bottomAnchor, constant: 20)
        ])
        updateInputStatus()

        let note = label("Public macOS APIs expose pointer motion, not raw trackpad edge contacts.", size: 11, color: Ink.faint)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            note.topAnchor.constraint(equalTo: permissions.bottomAnchor, constant: 16)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: note.bottomAnchor, constant: 28).isActive = true
    }

    func clearContent() {
        themePicker = nil
        activePopover?.performClose(nil)
        activePopover = nil
        activeChip = nil
        popoverEdge = nil
        popoverCorner = nil
        for view in content.subviews { view.removeFromSuperview() }
        edgeButtons.removeAll()
        edgePrimaryIcons.removeAll()
        edgePrimaryLabels.removeAll()
        edgeSecondaryIcons.removeAll()
        edgeSecondaryLabels.removeAll()
        cornerButtons.removeAll()
        cornerWells.removeAll()
        cornerIcons.removeAll()
        cornerIconSizes.removeAll()
        cornerLabels.removeAll()
        cornerTapLabels.removeAll()
        profileList = nil
        setPracticeCursorFrozen(false)
        contactOverlay = nil
        trackpadPresetsButton = nil
        demoTimer = nil
        demoOverlay = nil
    }

    @objc func navigate(_ sender: NSButton) {
        guard let page = sender.identifier?.rawValue else { return }
        openPage(page)
    }

    func openPage(_ page: String) {
        if showingWelcome {
            // Navigating away counts as dismissing the welcome.
            markWelcomeSeen()
            showingWelcome = false
        }
        let pageOrder = ["Trackpad", "Apps", "Gestures", "Devices", "Settings", "How to Use"]
        let previousIndex = pageOrder.firstIndex(of: selectedPage) ?? 0
        selectedPage = switch page {
        case "Edges", "Corners": "Trackpad"
        default: page
        }
        let nextIndex = pageOrder.firstIndex(of: selectedPage) ?? previousIndex
        let direction: CGFloat = nextIndex > previousIndex ? 1
            : (nextIndex < previousIndex ? -1 : 0)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animateNavigation = direction != 0 && !reduceMotion
        for (name, button) in navButtons {
            if let sidebarButton = button as? SidebarButton {
                sidebarButton.setSelected(name == selectedPage, animated: animateNavigation)
            } else {
                button.contentTintColor = name == selectedPage ? Ink.accent : Ink.muted
                button.layer?.backgroundColor = name == selectedPage ? Ink.raised.cgColor : NSColor.clear.cgColor
            }
        }
        if selectedPage == "Devices" {
            refreshHardwareState(reason: "Devices page", updateHUD: false)
            refreshAudioState(reason: "Devices page", updateHUD: false)
        }
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Apps": showProfilesPage()
        case "Gestures": showGesturesPage()
        case "Devices": showDevicesPage()
        case "Settings": showSettingsPage()
        case "How to Use": showHowToUsePage()
        default: showTrackpadPage()
        }
        // Slide + fade in the direction of travel instead of a hard cut.
        // Same-page rebuilds (for example a palette change, which fades on
        // its own) and Reduce Motion stay instant.
        // Animate the page's top-level subviews (header, cards, notes)
        // individually: the scroll document's own layer does not reliably
        // composite animations, whereas subview layers (the cards already
        // draw borders/shadows in theirs) present every frame.
        let timing = CAMediaTimingFunction(name: .easeOut)
        func pageFade() -> CABasicAnimation {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.3
            fade.timingFunction = timing
            return fade
        }
        func pageSlide() -> CABasicAnimation {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = direction * 16
            slide.toValue = 0
            slide.duration = 0.3
            slide.timingFunction = timing
            return slide
        }
        for subview in content.subviews {
            subview.wantsLayer = true
            guard let layer = subview.layer else { continue }
            if animateNavigation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
                layer.add(pageFade(), forKey: "edgePilotPageFade")
                layer.add(pageSlide(), forKey: "edgePilotPageSlide")
            } else {
                layer.removeAnimation(forKey: "edgePilotPageFade")
                layer.removeAnimation(forKey: "edgePilotPageSlide")
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
            }
        }
        // Let the new page settle, then undo any width the fitting pass added
        // without moving the left edge.
        DispatchQueue.main.async { [weak self] in self?.normalizeWindowWidth() }
    }
}
