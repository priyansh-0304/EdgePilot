import AppKit

extension AppDelegate {
    func persistCurrentSettings() {
        // While a preset/app editing session is open, edits live only in
        // memory until Save commits them (or Cancel restores the snapshot).
        guard editSession == nil else { return }
        let edgeValues = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) })
        let cornerValues = Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) })
        let cornerAppValues = Dictionary(uniqueKeysWithValues: cornerApplications.map { ($0.key.rawValue, $0.value) })
        if let bundleIdentifier = activeProfileBundleIdentifier,
           var profile = appProfiles[bundleIdentifier] {
            profile.edgeAssignments = edgeValues
            profile.cornerAssignments = cornerValues
            profile.cornerApplications = cornerAppValues
            profile.sensitivity = sensitivity
            appProfiles[bundleIdentifier] = profile
            persistProfiles()
        } else {
            UserDefaults.standard.set(edgeValues, forKey: "edgeAssignments")
            UserDefaults.standard.set(cornerValues, forKey: "edgePilotCornerActions")
            UserDefaults.standard.set(cornerAppValues, forKey: "edgePilotCornerApps")
            UserDefaults.standard.set(sensitivity, forKey: "edgePilotSensitivity")
        }
    }

    func persistProfiles() {
        guard let data = try? JSONEncoder().encode(appProfiles) else { return }
        UserDefaults.standard.set(data, forKey: profilesStorageKey)
    }

    func loadDefaultSettings() {
        var edges: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
        if let saved = UserDefaults.standard.dictionary(forKey: "edgeAssignments") as? [String: String] {
            for edge in Edge.allCases {
                guard let rawAction = saved[edge.rawValue] else { continue }
                if let action = EdgeAction(rawValue: rawAction) {
                    edges[edge] = action
                } else if Self.retiredEdgeActions.contains(rawAction) {
                    // Next/previous and play/pause moved to the corners.
                    edges[edge] = .off
                }
            }
        }
        assignments = edges

        var corners: [TrackpadCorner: CornerAction] = [
            .northWest: .showDesktop, .northEast: .off, .southWest: .volume, .southEast: .off
        ]
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotCornerActions") as? [String: String] {
            for corner in TrackpadCorner.allCases {
                if let rawAction = saved[corner.rawValue] ?? saved[corner.legacyName],
                   let action = CornerAction(rawValue: rawAction) {
                    corners[corner] = action
                }
            }
        }
        cornerAssignments = corners
        cornerApplications = Self.cornerApplications(
            from: UserDefaults.standard.dictionary(forKey: "edgePilotCornerApps") as? [String: String])
        sensitivity = (UserDefaults.standard.object(forKey: "edgePilotSensitivity") as? Double) ?? 1.0
    }

    @objc func activeApplicationChanged(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        // Coming back to EdgePilot itself also resumes (it is never blocked).
        guard application.bundleIdentifier != Bundle.main.bundleIdentifier else {
            updateBlacklistState(for: nil)
            return
        }

        let bundleIdentifier = application.bundleIdentifier
        // Blacklist first: apps without a profile must suspend too, even
        // though the profile-swap guard below would return early for them.
        updateBlacklistState(for: bundleIdentifier)
        // An open Save/Cancel editing session owns the loaded values;
        // switching apps must not swap profiles underneath the draft.
        guard editSession == nil else { return }
        let nextProfile = bundleIdentifier.flatMap { appProfiles[$0] }
        let nextBundleIdentifier = nextProfile?.bundleIdentifier
        guard nextBundleIdentifier != activeProfileBundleIdentifier else { return }

        activeProfileBundleIdentifier = nextBundleIdentifier
        if let nextProfile {
            assignments = Self.edgeActions(from: nextProfile.edgeAssignments)
            cornerAssignments = Self.cornerActions(from: nextProfile.cornerAssignments)
            cornerApplications = Self.cornerApplications(from: nextProfile.cornerApplications)
            sensitivity = nextProfile.sensitivity
            Log.lifecycle("Activated profile \(nextProfile.applicationName) (\(nextProfile.bundleIdentifier))")
        } else {
            loadDefaultSettings()
            Log.lifecycle("Activated default profile for \(application.localizedName ?? "application")")
        }
        refreshForActiveProfile()
    }

    func refreshForActiveProfile() {
        updateStatusItem()
        let origin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Edges", "Corners": showTrackpadPage()
        case "Gestures": showGesturesPage(); restoreScroll(origin)
        case "Devices": showDevicesPage(); restoreScroll(origin)
        case "Settings": showSettingsPage(); restoreScroll(origin)
        case "Apps": showProfilesPage()
        case "How to Use": showHowToUsePage()
        default: showTrackpadPage()
        }
    }

    func makeAppSelectionCard() -> NSView {
        let panel = card()
        let title = eyebrow("EDITING APP")

        // A brand-new app draft is not in the profile store yet, so fall
        // back to the session's app name for its chip.
        let sessionApp: (bundleIdentifier: String, name: String)? = switch editSession?.target {
        case .appProfile(let bundleIdentifier, let name, _): (bundleIdentifier, name)
        default: nil
        }
        let selectedName = sessionApp?.name
            ?? activeProfileBundleIdentifier
                .flatMap { appProfiles[$0]?.applicationName } ?? "Default app controls"
        let selectedBundleIdentifier = sessionApp?.bundleIdentifier ?? activeProfileBundleIdentifier
        // A saved profile for a blocked app is stored but inert: gestures
        // are suspended while that app is in front. Flag it on the chip.
        let selectedGesturesDisabled = selectedBundleIdentifier
            .map { gestureBlacklist.contains($0) } ?? false
        let chip = NSView()
        chip.wantsLayer = true
        chip.layer?.backgroundColor = Ink.chip.cgColor
        chip.layer?.cornerRadius = 8
        chip.layer?.cornerCurve = .continuous
        chip.layer?.borderWidth = 1
        chip.layer?.borderColor = Ink.stroke.cgColor
        chip.widthAnchor.constraint(equalToConstant: 260).isActive = true
        chip.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let name = label(selectedName, size: 11.5, color: Ink.primary, weight: .medium)
        name.toolTip = selectedGesturesDisabled
            ? "Gestures are disabled in \(selectedName) — these controls won't run while it's in front"
            : nil
        let chevron = symbol("chevron.up.chevron.down", color: Ink.muted, size: 9)
        var chipViews: [NSView] = [name]
        if selectedGesturesDisabled {
            chipViews.append(symbol("exclamationmark.circle.fill", color: .systemOrange, size: 12))
        }
        chipViews.append(contentsOf: [spacer(), chevron])
        let chipLine = horizontal(chipViews, spacing: 8)
        add(chipLine, to: chip, constraints: [
            chipLine.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 11),
            chipLine.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -10),
            chipLine.centerYAnchor.constraint(equalTo: chip.centerYAnchor)
        ])

        let picker = NSButton(title: "", target: self, action: #selector(showAppMenu(_:)))
        picker.isBordered = false
        picker.focusRingType = .exterior
        picker.toolTip = selectedGesturesDisabled
            ? "Gestures are disabled in \(selectedName) — these controls won't run while it's in front"
            : "Choose which app's controls are being edited"
        picker.setAccessibilityLabel(selectedGesturesDisabled
            ? "Editing app, \(selectedName), gestures disabled"
            : "Editing app, \(selectedName)")
        add(picker, to: chip, constraints: [
            picker.leadingAnchor.constraint(equalTo: chip.leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: chip.trailingAnchor),
            picker.topAnchor.constraint(equalTo: chip.topAnchor),
            picker.bottomAnchor.constraint(equalTo: chip.bottomAnchor)
        ])

        let row = horizontal([title, spacer(), chip], spacing: 12)
        add(row, to: panel, constraints: [
            row.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            row.centerYAnchor.constraint(equalTo: panel.centerYAnchor)
        ])
        return panel
    }

    /// Themed popover (not a system menu) so the preset choice matches the
    /// edge/corner pickers: Ink panel, accent rows, standard animated
    /// presentation unless Reduce Motion is on. Choosing one applies it
    /// immediately; editing/creating presets lives in Settings. Tags encode
    /// the choice: 0/1/2 built-ins, 3+index customs.
    @objc func showPresetMenu(_ sender: NSButton) {
        var rows: [NSView] = [
            popoverRow(symbol: "rectangle.split.2x2.fill", title: "Default",
                       selected: false, action: #selector(selectPresetFromPopover(_:)), tag: 0),
            popoverRow(symbol: "play.circle.fill", title: "Media",
                       selected: false, action: #selector(selectPresetFromPopover(_:)), tag: 1),
            popoverRow(symbol: "tv.fill", title: "Presentation",
                       selected: false, action: #selector(selectPresetFromPopover(_:)), tag: 2)
        ]
        for (index, preset) in customPresets.enumerated() {
            rows.append(popoverRow(symbol: "bookmark.fill", title: preset.name,
                                   selected: false, action: #selector(selectPresetFromPopover(_:)),
                                   tag: 3 + index))
        }
        presentPopover(rows: rows, anchor: sender, preferredEdge: .minY)
    }

    /// Trackpad preset choices apply immediately — no editing session.
    /// Editing and creating presets stay in Settings, whose buttons open
    /// the Trackpad Save/Cancel session.
    @objc func selectPresetFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)
        HoverButton.setTipsSuppressed(false)
        switch sender.tag {
        case 0: applyBuiltInPreset(id: "default")
        case 1: applyBuiltInPreset(id: "media")
        case 2: applyBuiltInPreset(id: "presentation")
        default:
            let index = sender.tag - 3
            guard customPresets.indices.contains(index) else { return }
            let preset = customPresets[index]
            applyPresetNow(name: preset.name, edges: Self.edgeActions(from: preset.edges),
                           sensitivity: preset.sensitivity)
        }
    }

    func applyBuiltInPreset(id: String) {
        let preset = builtInPresets[id] ?? Self.seedBuiltInPresets()[id]
        guard let preset else { return }
        applyPresetNow(name: preset.name, edges: Self.edgeActions(from: preset.edges),
                       sensitivity: preset.sensitivity)
    }

    func applyPresetNow(name: String, edges: [Edge: EdgeAction], sensitivity newSensitivity: Double) {
        discardActiveEditSession()
        rememberSelectedPreset(name)
        assignments = edges
        sensitivity = newSensitivity
        persistCurrentSettings()
        sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
        Log.lifecycle("Applied \(name) preset")
        inputHUD.showMessage("\(name) preset", symbolName: "rectangle.split.2x2.fill")
        refreshTrackpad()
    }

    /// Select-only app picker for the Trackpad page (themed popover like
    /// Presets): choosing loads that app's controls immediately, with no
    /// editing session. Creating/editing app controls starts from Apps.
    /// Tags: 0 = Default, 1+index = saved profiles sorted by name.
    @objc func showAppPopover(_ sender: NSButton) {
        let profiles = appProfiles.values.sorted {
            $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName) == .orderedAscending
        }
        var rows: [NSView] = [
            popoverRow(symbol: "square.stack.3d.up", title: "Default app controls",
                       selected: activeProfileBundleIdentifier == nil,
                       action: #selector(selectAppFromPopover(_:)), tag: 0)
        ]
        for (index, profile) in profiles.enumerated() {
            let title = gestureBlacklist.contains(profile.bundleIdentifier)
                ? "\(profile.applicationName) — gestures disabled"
                : profile.applicationName
            rows.append(popoverRow(symbol: "app.fill", title: title,
                                   selected: activeProfileBundleIdentifier == profile.bundleIdentifier,
                                   action: #selector(selectAppFromPopover(_:)), tag: 1 + index))
        }
        presentPopover(rows: rows, anchor: sender, preferredEdge: .minY)
    }

    @objc func selectAppFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)
        HoverButton.setTipsSuppressed(false)
        discardActiveEditSession()
        if sender.tag == 0 {
            activeProfileBundleIdentifier = nil
            loadDefaultSettings()
            Log.lifecycle("Selected default app controls")
            inputHUD.showMessage("Default app controls", symbolName: "square.stack.3d.up")
        } else {
            let profiles = appProfiles.values.sorted {
                $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName) == .orderedAscending
            }
            let index = sender.tag - 1
            guard profiles.indices.contains(index) else { return }
            let profile = profiles[index]
            activeProfileBundleIdentifier = profile.bundleIdentifier
            assignments = Self.edgeActions(from: profile.edgeAssignments)
            cornerAssignments = Self.cornerActions(from: profile.cornerAssignments)
            cornerApplications = Self.cornerApplications(from: profile.cornerApplications)
            sensitivity = profile.sensitivity
            sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
            Log.lifecycle("Selected app controls for \(profile.applicationName) (\(profile.bundleIdentifier))")
            inputHUD.showMessage(profile.applicationName, symbolName: "square.stack.3d.up")
        }
        updateStatusItem()
        showTrackpadPage()
    }

    @objc func showAppMenu(_ sender: NSButton) {
        let menu = NSMenu()
        let selectedIdentifier = activeProfileBundleIdentifier ?? ""
        let defaultItem = NSMenuItem(title: "Default app controls",
                                     action: #selector(selectAppFromMenu(_:)),
                                     keyEquivalent: "")
        defaultItem.target = self
        defaultItem.representedObject = ""
        defaultItem.state = selectedIdentifier.isEmpty ? .on : .off
        menu.addItem(defaultItem)

        let profiles = appProfiles.values.sorted {
            $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName) == .orderedAscending
        }
        if !profiles.isEmpty { menu.addItem(.separator()) }
        for profile in profiles {
            let itemTitle = gestureBlacklist.contains(profile.bundleIdentifier)
                ? "\(profile.applicationName) — gestures disabled"
                : profile.applicationName
            let item = NSMenuItem(title: itemTitle,
                                  action: #selector(selectAppFromMenu(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = profile.bundleIdentifier
            item.state = profile.bundleIdentifier == selectedIdentifier ? .on : .off
            menu.addItem(item)
        }
        guard let anchor = sender.superview else { return }
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 0, y: anchor.bounds.height + 6),
                   in: anchor)
    }

    @objc func selectAppFromMenu(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String else { return }
        if identifier.isEmpty {
            discardActiveEditSession()
            activeProfileBundleIdentifier = nil
            loadDefaultSettings()
            Log.lifecycle("Selected default app controls")
            refreshForActiveProfile()
        } else if let profile = appProfiles[identifier] {
            beginAppEdit(bundleIdentifier: identifier, name: profile.applicationName, isNew: false)
        }
    }

    static func edgeActions(from values: [String: String]) -> [Edge: EdgeAction] {
        var result: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
        for edge in Edge.allCases {
            guard let rawAction = values[edge.rawValue] else { continue }
            if let action = EdgeAction(rawValue: rawAction) {
                result[edge] = action
            } else if retiredEdgeActions.contains(rawAction) {
                // Next/previous and play/pause moved to the corners.
                result[edge] = .off
            }
        }
        return result
    }

    /// Edge actions that were removed when those controls moved to the corners.
    static let retiredEdgeActions: Set<String> = [
        "Next / previous track", "Play / pause", "Scroll",
        // Snapping and Open App now live in the Option/hold secondary list.
        "Snap Window Left", "Snap Window Right", "Open app"
    ]

    static func cornerActions(from values: [String: String]) -> [TrackpadCorner: CornerAction] {
        var result: [TrackpadCorner: CornerAction] = [
            .northWest: .showDesktop, .northEast: .off, .southWest: .volume, .southEast: .off
        ]
        for corner in TrackpadCorner.allCases {
            if let rawAction = values[corner.rawValue], let action = CornerAction(rawValue: rawAction) {
                result[corner] = action
            }
        }
        return result
    }

    static func cornerApplications(from values: [String: String]?) -> [TrackpadCorner: String] {
        guard let values else { return [:] }
        var result: [TrackpadCorner: String] = [:]
        for corner in TrackpadCorner.allCases {
            if let path = values[corner.rawValue] ?? values[corner.legacyName] {
                result[corner] = path
            }
        }
        return result
    }
}
