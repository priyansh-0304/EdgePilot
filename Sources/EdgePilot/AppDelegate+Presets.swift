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

    @objc func addCustomPreset() {
        guard customPresets.count < 6 else {
            showThemedMessage(title: "Preset limit reached",
                              message: "Delete a preset first — up to six can be saved.",
                              icon: "exclamationmark.triangle")
            return
        }
        guard let typed = promptThemedText(title: "Name this preset",
                                           message: "You'll set it up on the Trackpad page, then tap Save preset. Cancelling discards it.",
                                           placeholder: "e.g. Editing") else { return }
        let name = String(typed.prefix(24))
        guard !name.isEmpty else { return }
        let taken = customPresets.contains { $0.name.lowercased() == name.lowercased() }
            || builtInPresets.values.contains { $0.name.lowercased() == name.lowercased() }
        guard !taken else {
            showThemedMessage(title: "That name is taken",
                              message: "A preset named “\(name)” already exists.",
                              icon: "exclamationmark.triangle")
            return
        }
        // Draft only: nothing is added to the preset list until Save on the
        // Trackpad page; Cancel leaves the list untouched.
        beginPresetEdit(name: name, edges: assignments, sensitivity: sensitivity,
                        target: .customDraft(name: name))
    }

    @objc func applyCustomPreset(_ sender: NSButton) {
        guard customPresets.indices.contains(sender.tag) else { return }
        let preset = customPresets[sender.tag]
        beginPresetEdit(name: preset.name, edges: Self.edgeActions(from: preset.edges),
                        sensitivity: preset.sensitivity, target: .custom(name: preset.name))
    }

    @objc func deleteCustomPreset(_ sender: NSButton) {
        guard customPresets.indices.contains(sender.tag) else { return }
        let removed = customPresets.remove(at: sender.tag)
        if case .custom(let editedName) = editSession?.target, editedName == removed.name {
            editSession = nil
        }
        persistCustomPresets()
        Log.lifecycle("Deleted custom preset \(removed.name)")
        rebuildSettingsPreservingScroll()
    }

    @objc func applyPresetDefault() { beginBuiltInPreset(id: "default") }

    @objc func applyPresetMedia() { beginBuiltInPreset(id: "media") }

    @objc func applyPresetPresentation() { beginBuiltInPreset(id: "presentation") }

    func beginBuiltInPreset(id: String) {
        let preset = builtInPresets[id] ?? Self.seedBuiltInPresets()[id]
        guard let preset else { return }
        beginPresetEdit(name: preset.name, edges: Self.edgeActions(from: preset.edges),
                        sensitivity: preset.sensitivity, target: .builtIn(id: id, name: preset.name))
    }

    /// Presets change edges and sensitivity only; corner actions are left as
    /// the person set them, and the scheme edits the slot currently loaded
    /// (the active profile, or Default). Applying a preset opens a Trackpad
    /// editing session: changes stay in memory until Save commits them to
    /// both the preset and the current slot, while Cancel restores the
    /// snapshot taken here.
    func beginPresetEdit(name: String, edges: [Edge: EdgeAction],
                                 sensitivity newSensitivity: Double, target: EditTarget) {
        discardActiveEditSession()
        editSession = EditSession(
            target: target, previousActiveProfile: activeProfileBundleIdentifier,
            assignments: assignments, cornerAssignments: cornerAssignments,
            cornerApplications: cornerApplications,
            edgeApplications: edgeApplications, edgeSnippets: edgeSnippets,
            secondaryAssignments: secondaryAssignments,
            sensitivity: sensitivity)
        assignments = edges
        sensitivity = newSensitivity
        sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
        Log.lifecycle("Editing \(name) preset")
        inputHUD.showMessage("Editing \(name)", symbolName: "rectangle.split.2x2.fill")
        openPage("Trackpad")
    }

    /// Same session shape for one app's controls: an existing profile loads
    /// its saved values, a new one seeds from the currently loaded settings.
    /// Nothing reaches the profile store until Save.
    func beginAppEdit(bundleIdentifier: String, name: String, isNew: Bool) {
        discardActiveEditSession()
        editSession = EditSession(
            target: .appProfile(bundleIdentifier: bundleIdentifier, name: name, isNew: isNew),
            previousActiveProfile: activeProfileBundleIdentifier,
            assignments: assignments, cornerAssignments: cornerAssignments,
            cornerApplications: cornerApplications,
            edgeApplications: edgeApplications, edgeSnippets: edgeSnippets,
            secondaryAssignments: secondaryAssignments,
            sensitivity: sensitivity)
        activeProfileBundleIdentifier = bundleIdentifier
        if let profile = appProfiles[bundleIdentifier] {
            assignments = Self.edgeActions(from: profile.edgeAssignments)
            cornerAssignments = Self.cornerActions(from: profile.cornerAssignments)
            cornerApplications = Self.cornerApplications(from: profile.cornerApplications)
            sensitivity = profile.sensitivity
            sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
        }
        Log.lifecycle(isNew ? "Creating app controls for \(name)" : "Editing app controls for \(name)")
        inputHUD.showMessage("Editing \(name)", symbolName: "square.stack.3d.up")
        openPage("Trackpad")
    }

    func restoreEditSnapshot(_ session: EditSession) {
        activeProfileBundleIdentifier = session.previousActiveProfile
        assignments = session.assignments
        cornerAssignments = session.cornerAssignments
        cornerApplications = session.cornerApplications
        edgeApplications = session.edgeApplications
        edgeSnippets = session.edgeSnippets
        secondaryAssignments = session.secondaryAssignments
        persistEdgeExtras()
        persistSecondaryAssignments()
        sensitivity = session.sensitivity
        sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
    }

    /// Drops any open session by restoring its snapshot (used when a new
    /// session starts or the person selects Default mid-edit).
    func discardActiveEditSession() {
        guard let session = editSession else { return }
        restoreEditSnapshot(session)
        editSession = nil
    }

    func currentEditBar() -> (heading: String, saveTitle: String)? {
        guard let session = editSession else { return nil }
        switch session.target {
        case .builtIn(_, let name), .custom(let name), .customDraft(let name):
            return ("Editing preset \(name)", "Save preset")
        case .appProfile(_, let name, _):
            return ("Editing \(name) controls", "Save controls")
        }
    }

    @objc func saveEditSession() {
        guard let session = editSession else { return }
        let edgeValues = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) })
        let cornerValues = Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) })
        let cornerAppValues = Dictionary(uniqueKeysWithValues: cornerApplications.map { ($0.key.rawValue, $0.value) })
        switch session.target {
        case .builtIn(let id, let name):
            builtInPresets[id] = CustomPreset(name: name, edges: edgeValues, sensitivity: sensitivity)
            persistBuiltInPresets()
            Log.lifecycle("Saved \(name) preset")
        case .custom(let name):
            if let index = customPresets.firstIndex(where: { $0.name == name }) {
                customPresets[index].edges = edgeValues
                customPresets[index].sensitivity = sensitivity
                persistCustomPresets()
            }
            Log.lifecycle("Saved \(name) preset")
        case .customDraft(let name):
            customPresets.append(CustomPreset(name: name, edges: edgeValues, sensitivity: sensitivity))
            persistCustomPresets()
            Log.lifecycle("Saved custom preset \(name)")
        case .appProfile(let bundleIdentifier, let name, _):
            var profile = appProfiles[bundleIdentifier] ?? AppProfile(
                bundleIdentifier: bundleIdentifier, applicationName: name,
                edgeAssignments: edgeValues, cornerAssignments: cornerValues,
                sensitivity: sensitivity, cornerApplications: cornerAppValues)
            profile.edgeAssignments = edgeValues
            profile.cornerAssignments = cornerValues
            profile.cornerApplications = cornerAppValues
            profile.sensitivity = sensitivity
            appProfiles[bundleIdentifier] = profile
            persistProfiles()
            Log.lifecycle("Saved app controls for \(name) (\(bundleIdentifier))")
        }
        switch session.target {
        case .builtIn(_, let name), .custom(let name), .customDraft(let name):
            rememberSelectedPreset(name)
        case .appProfile:
            break
        }
        editSession = nil
        // Commit the edited values to the loaded slot as well, exactly as
        // applying a preset/profile did before editing sessions existed.
        persistCurrentSettings()
        updateStatusItem()
        inputHUD.showMessage("Saved", symbolName: "checkmark.circle.fill")
        showTrackpadPage()
    }

    @objc func cancelEditSession() {
        guard let session = editSession else { return }
        restoreEditSnapshot(session)
        editSession = nil
        persistCurrentSettings()
        updateStatusItem()
        Log.lifecycle("Cancelled editing session")
        inputHUD.showMessage("Cancelled", symbolName: "xmark.circle.fill")
        showTrackpadPage()
    }

    func currentArchive() -> SettingsArchive {
        SettingsArchive(
            edges: Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            corners: Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            cornerApps: Dictionary(uniqueKeysWithValues: cornerApplications.map { ($0.key.rawValue, $0.value) }),
            sensitivity: sensitivity,
            cornerTaps: cornerTapsEnabled,
            typingGuard: typingGuardEnabled,
            theme: AppTheme.current.rawValue,
            shortcut: UserDefaults.standard.string(forKey: "edgePilotShortcut"),
            profiles: appProfiles.isEmpty ? nil : appProfiles,
            startInputOn: startInputOn,
            practiceMode: practiceModeEnabled,
            autoOffMinutes: autoOffMinutes,
            edgeBand: rawTouchMonitor.edgeBand,
            cornerZone: rawTouchMonitor.cornerZone,
            activationTravel: rawTouchMonitor.activationTravel,
            invertEdges: Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0.rawValue, invertedEdges.contains($0)) }),
            edgeSensitivity: Dictionary(uniqueKeysWithValues: edgeMultipliers.map { ($0.key.rawValue, $0.value) }),
            cornerTapCounts: Dictionary(uniqueKeysWithValues: cornerTapCounts.map { ($0.key.rawValue, $0.value) }),
            gestureBlacklist: gestureBlacklist.sorted(),
            customPresets: customPresets.isEmpty ? nil : customPresets,
            builtInPresets: builtInPresets.isEmpty ? nil : builtInPresets,
            edgeApplications: edgeApplications.isEmpty ? nil
                : Dictionary(uniqueKeysWithValues: edgeApplications.map { ($0.key.rawValue, $0.value) }),
            edgeSnippets: edgeSnippets.isEmpty ? nil
                : Dictionary(uniqueKeysWithValues: edgeSnippets.map { ($0.key.rawValue, $0.value) }),
            edgeSecondaryAssignments: secondaryAssignments.isEmpty ? nil
                : Dictionary(uniqueKeysWithValues: secondaryAssignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            wallpapersPerSpace: wallpapersPerSpace,
            followsWallpaper: wallpaperThemeEnabled,
            hideFromDock: hideFromDock
        )
    }

    @objc func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "EdgePilot-settings.json"
        panel.allowedContentTypes = [.json]
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(currentArchive()).write(to: url)
            Log.lifecycle("Settings exported to \(url.lastPathComponent)")
            inputStatus.stringValue = "Settings exported"
            showThemedMessage(title: "Settings exported",
                              message: "Saved to \(url.lastPathComponent). It contains your edge/corner assignments, presets, app profiles and preferences.",
                              icon: "checkmark.circle")
        } catch {
            Log.failure("Settings export failed: \(error.localizedDescription)")
            inputStatus.stringValue = "Export failed"
            showThemedMessage(title: "Export failed",
                              message: "The settings file could not be written. \(error.localizedDescription)",
                              icon: "xmark.octagon")
        }
    }

    @objc func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let archive = try? JSONDecoder().decode(SettingsArchive.self, from: data) else {
            Log.failure("Settings import failed: unreadable file")
            inputStatus.stringValue = "Import failed"
            showThemedMessage(title: "Import failed",
                              message: "That file isn't a readable EdgePilot settings file, so nothing was changed.",
                              icon: "xmark.octagon")
            return
        }
        let defaults = UserDefaults.standard
        // An imported snapshot replaces everything, including any unsaved
        // editing-session draft.
        editSession = nil
        defaults.set(archive.edges, forKey: "edgeAssignments")
        defaults.set(archive.corners, forKey: "edgePilotCornerActions")
        defaults.set(archive.cornerApps, forKey: "edgePilotCornerApps")
        defaults.set(archive.sensitivity, forKey: "edgePilotSensitivity")
        defaults.set(archive.cornerTaps, forKey: "edgePilotCornerTaps")
        defaults.set(archive.startInputOn, forKey: "edgePilotStartInputOn")
        if let hideFromDock = archive.hideFromDock {
            defaults.set(hideFromDock, forKey: "edgePilotHideFromDock")
        }
        defaults.set(archive.practiceMode, forKey: "edgePilotPracticeMode")
        defaults.set(archive.autoOffMinutes, forKey: "edgePilotAutoOffMinutes")
        defaults.set(archive.edgeBand, forKey: "edgePilotEdgeBand")
        defaults.set(archive.cornerZone, forKey: "edgePilotCornerZone")
        defaults.set(archive.activationTravel, forKey: "edgePilotActivationTravel")
        if let theme = AppTheme(rawValue: archive.theme) { AppTheme.current = theme }
        wallpaperThemeEnabled = archive.followsWallpaper ?? false
        if wallpaperThemeEnabled {
            pendingPalette = nil
            lastWallpaperSeed = WallpaperPaletteSeed.load()
            Ink.wallpaper = lastWallpaperSeed?.palette
            if let seed = lastWallpaperSeed {
                AppTheme.current = seed.isDark ? .dark : .light
            }
            startWallpaperThemeTracking()
        } else {
            pendingPalette = nil
            Ink.wallpaper = nil
            lastWallpaperSeed = nil
            stopWallpaperThemeTracking()
        }

        appProfiles = archive.profiles ?? [:]
        persistProfiles()
        activeProfileBundleIdentifier = nil
        loadDefaultSettings()
        persistCurrentSettings()

        cornerTapsEnabled = archive.cornerTaps
        typingGuardEnabled = archive.typingGuard
        startInputOn = archive.startInputOn
        practiceModeEnabled = archive.practiceMode
        setPracticeEscapeMonitorEnabled(practiceSessionActive)
        syncActivationGate()
        autoOffMinutes = archive.autoOffMinutes
        rawTouchMonitor.edgeBand = archive.edgeBand
        rawTouchMonitor.cornerZone = archive.cornerZone
        rawTouchMonitor.activationTravel = archive.activationTravel
        if let invert = archive.invertEdges {
            invertedEdges = Set(Edge.allCases.filter { invert[$0.rawValue] == true })
            defaults.set(invert, forKey: "edgePilotInvertEdges")
        }
        if let sens = archive.edgeSensitivity {
            edgeMultipliers = [:]
            for (raw, value) in sens {
                if let edge = Edge(rawValue: raw) { edgeMultipliers[edge] = value }
            }
            defaults.set(sens, forKey: "edgePilotEdgeSensitivity")
        }
        if let taps = archive.cornerTapCounts {
            cornerTapCounts = [:]
            for (raw, value) in taps {
                if let corner = TrackpadCorner(rawValue: raw) { cornerTapCounts[corner] = min(2, max(1, value)) }
            }
            rawTouchMonitor.cornerRequiredTaps = cornerTapCounts
            defaults.set(taps, forKey: "edgePilotCornerTapCounts")
        }
        if let blocked = archive.gestureBlacklist {
            gestureBlacklist = Set(blocked)
            defaults.set(blocked, forKey: "edgePilotGestureBlacklist")
            updateBlacklistState(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        }
        if let presets = archive.customPresets {
            customPresets = presets
            persistCustomPresets()
        }
        if let builtIns = archive.builtInPresets {
            builtInPresets = Self.seedBuiltInPresets()
            for (id, preset) in builtIns { builtInPresets[id] = preset }
            persistBuiltInPresets()
        }
        if let apps = archive.edgeApplications {
            edgeApplications = [:]
            for (raw, path) in apps {
                if let edge = Edge(rawValue: raw) { edgeApplications[edge] = path }
            }
        }
        if let snippets = archive.edgeSnippets {
            edgeSnippets = [:]
            for (raw, text) in snippets {
                if let edge = Edge(rawValue: raw) { edgeSnippets[edge] = text }
            }
        }
        persistEdgeExtras()
        if let secondaries = archive.edgeSecondaryAssignments {
            secondaryAssignments = [:]
            for (raw, value) in secondaries {
                if let edge = Edge(rawValue: raw), let secondary = SecondaryEdgeAction(rawValue: value) {
                    secondaryAssignments[edge] = secondary
                }
            }
            persistSecondaryAssignments()
        }
        if let perSpace = archive.wallpapersPerSpace {
            wallpapersPerSpace = perSpace
        }

        if let rawShortcut = archive.shortcut {
            defaults.set(rawShortcut, forKey: "edgePilotShortcut")
            shortcutState = hotkey.apply(Shortcut.load())
        }

        let appearance = NSAppearance(named: AppTheme.current.appearance)
        NSApp.appearance = appearance
        window.appearance = appearance
        levelHUD.applyTheme()
        let frame = window.frame
        let scrollOrigin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        buildWindow()
        window.setFrame(frame, display: true)
        restoreScroll(scrollOrigin)
        if let hideFromDock = archive.hideFromDock {
            self.hideFromDock = hideFromDock
            applyHideFromDockPolicy()
        }
        Log.lifecycle("Settings imported from \(url.lastPathComponent)")
        if wallpaperThemeEnabled { refreshWallpaperTheme(force: true) }
        showThemedMessage(title: "Settings imported",
                          message: "Loaded \(url.lastPathComponent). Edge/corner assignments, presets, app profiles and preferences now match the file.",
                          icon: "checkmark.circle")
    }

    func persistCustomPresets() {
        guard let data = try? JSONEncoder().encode(customPresets) else { return }
        UserDefaults.standard.set(data, forKey: "edgePilotCustomPresets")
    }

    /// Factory schemes for the three built-in presets. Bottom edges were
    /// Scroll before that action was removed, so Media/Presentation now end
    /// at Off.
    static func seedBuiltInPresets() -> [String: CustomPreset] {
        func scheme(_ name: String, _ edges: [Edge: EdgeAction], _ sensitivity: Double) -> CustomPreset {
            CustomPreset(name: name,
                         edges: Dictionary(uniqueKeysWithValues: edges.map { ($0.key.rawValue, $0.value.rawValue) }),
                         sensitivity: sensitivity)
        }
        return [
            "default": scheme("Default", [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media], 1.0),
            "media": scheme("Media", [.left: .volume, .top: .media, .right: .brightness, .bottom: .off], 1.0),
            "presentation": scheme("Presentation", [.left: .off, .top: .media, .right: .off, .bottom: .off], 0.8)
        ]
    }

    func persistBuiltInPresets() {
        guard let data = try? JSONEncoder().encode(builtInPresets) else { return }
        UserDefaults.standard.set(data, forKey: "edgePilotBuiltInPresets")
    }

    func persistEdgeExtras() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeApplications.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeApps")
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeSnippets.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeSnippets")
    }

    func persistSecondaryAssignments() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: secondaryAssignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            forKey: "edgePilotEdgeSecondary")
    }

    /// Explicit choice if set; otherwise the primary action's natural
    /// pairing (volume→mute, brightness→Dark Mode, keyboard→toggle,
    /// media→play/pause).
    func effectiveSecondary(for edge: Edge) -> SecondaryEdgeAction {
        if let stored = secondaryAssignments[edge] { return stored }
        switch assignments[edge] {
        case .volume: return .mute
        case .brightness: return .darkMode
        case .keyboard: return .keyboardToggle
        case .media: return .playPause
        default: return .off
        }
    }

    /// Name shown in the Trackpad “Preset:” button. Derived from the loaded
    /// edges + sensitivity so manual tweaks read as “Custom”; the last
    /// applied preset wins ties when two schemes are identical.
    func currentPresetName() -> String {
        let currentEdges = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) })
        func matches(_ preset: CustomPreset) -> Bool {
            preset.edges == currentEdges && abs(preset.sensitivity - sensitivity) < 0.001
        }
        let candidates = ["default", "media", "presentation"].compactMap { builtInPresets[$0] } + customPresets
        if let stored = UserDefaults.standard.string(forKey: "edgePilotSelectedPreset"),
           let preferred = candidates.first(where: { $0.name == stored }), matches(preferred) {
            return preferred.name
        }
        if let match = candidates.first(where: matches) { return match.name }
        // The chip names the last preset the person chose, even after a manual
        // tweak. "Custom" was misleading: it forgot which scheme was loaded.
        if let stored = UserDefaults.standard.string(forKey: "edgePilotSelectedPreset"),
           !stored.isEmpty {
            return stored
        }
        return "Default"
    }

    func rememberSelectedPreset(_ name: String) {
        UserDefaults.standard.set(name, forKey: "edgePilotSelectedPreset")
    }

    /// Shared builder for themed dialogs: Ink panel, radius, hairline
    /// border and shadow, so prompts match the app instead of system gray.
}
