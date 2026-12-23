import AppKit

extension AppDelegate {
    func showProfilesPage() {
        clearContent()
        let title = label("App controls", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Use different edge and corner actions in different apps.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let appSelector = makeAppSelectionCard()
        add(appSelector, to: content, constraints: [
            appSelector.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appSelector.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appSelector.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            appSelector.heightAnchor.constraint(equalToConstant: 54)
        ])

        let addCard = card(radius: 14)
        let addIcon = symbol("plus.app", color: Ink.accent, size: 15)
        addIcon.imageAlignment = .alignCenter
        addIcon.wantsLayer = true
        addIcon.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.12).cgColor
        addIcon.layer?.cornerRadius = 8
        addIcon.widthAnchor.constraint(equalToConstant: 34).isActive = true
        addIcon.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let addTitle = label("Add app controls", size: 12, color: Ink.primary, weight: .semibold)
        let addNote = label("Starts from current settings; finish with Save or Cancel on Trackpad.", size: 11, color: Ink.muted)
        let copy = vertical([addTitle, addNote], spacing: 2)
        let chooseButton = NSButton(title: "Choose app…", target: self, action: #selector(chooseAppProfile))
        chooseButton.isBordered = false
        chooseButton.font = Ink.type(11.5, .semibold)
        chooseButton.contentTintColor = Ink.onAccent
        chooseButton.wantsLayer = true
        chooseButton.layer?.backgroundColor = Ink.fill.cgColor
        chooseButton.layer?.cornerRadius = 7
        chooseButton.layer?.cornerCurve = .continuous
        chooseButton.focusRingType = .exterior
        chooseButton.widthAnchor.constraint(equalToConstant: 118).isActive = true
        chooseButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let addLine = horizontal([addIcon, copy, spacer(), chooseButton], spacing: 12)
        add(addLine, to: addCard, constraints: [
            addLine.leadingAnchor.constraint(equalTo: addCard.leadingAnchor, constant: 16),
            addLine.trailingAnchor.constraint(equalTo: addCard.trailingAnchor, constant: -16),
            addLine.centerYAnchor.constraint(equalTo: addCard.centerYAnchor)
        ])
        add(addCard, to: content, constraints: [
            addCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            addCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            addCard.topAnchor.constraint(equalTo: appSelector.bottomAnchor, constant: 16),
            addCard.heightAnchor.constraint(equalToConstant: 68)
        ])

        let listTitle = eyebrow("SAVED APP CONTROLS")
        add(listTitle, to: content, constraints: [
            listTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            listTitle.topAnchor.constraint(equalTo: addCard.bottomAnchor, constant: 22)
        ])
        // A plain container with explicit row constraints keeps every row the
        // full content width; a stack view sizes rows to their intrinsic width.
        let list = NSView()
        profileList = list
        var lastRow: NSView?
        if appProfiles.isEmpty {
            let empty = card(radius: 12)
            let emptyIcon = symbol("square.stack.3d.up", color: Ink.faint, size: 16)
            let emptyText = label("No app controls yet. Add one to override the defaults for a specific app.", size: 11, color: Ink.muted)
            emptyText.maximumNumberOfLines = 2
            let emptyLine = horizontal([emptyIcon, emptyText], spacing: 10)
            add(emptyLine, to: empty, constraints: [
                emptyLine.leadingAnchor.constraint(equalTo: empty.leadingAnchor, constant: 16),
                emptyLine.trailingAnchor.constraint(equalTo: empty.trailingAnchor, constant: -16),
                emptyLine.centerYAnchor.constraint(equalTo: empty.centerYAnchor)
            ])
            add(empty, to: list, constraints: [
                empty.leadingAnchor.constraint(equalTo: list.leadingAnchor),
                empty.trailingAnchor.constraint(equalTo: list.trailingAnchor),
                empty.topAnchor.constraint(equalTo: list.topAnchor),
                empty.heightAnchor.constraint(equalToConstant: 54)
            ])
            lastRow = empty
        } else {
            for profile in appProfiles.values.sorted(by: { $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName) == .orderedAscending }) {
                let row = card(radius: 12)
                let icon = NSImageView()
                icon.image = appIcon(for: profile.bundleIdentifier)
                icon.imageScaling = .scaleProportionallyUpOrDown
                icon.widthAnchor.constraint(equalToConstant: 30).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 30).isActive = true
                let name = label(profile.applicationName, size: 12, color: Ink.primary, weight: .medium)
                let gesturesDisabled = gestureBlacklist.contains(profile.bundleIdentifier)
                if gesturesDisabled {
                    name.toolTip = "Gestures are disabled in \(profile.applicationName) — these controls won't run while it's in front"
                }
                let nameLine: NSView = gesturesDisabled
                    ? horizontal([name, symbol("exclamationmark.circle.fill", color: .systemOrange, size: 12)], spacing: 5)
                    : name
                let identifier = label(profile.bundleIdentifier, size: 10, color: Ink.faint)
                let details = vertical([nameLine, identifier], spacing: 2)
                let isActive = activeProfileBundleIdentifier == profile.bundleIdentifier
                let activeBadge = badge(isActive ? "Active" : "Auto", tinted: isActive)
                activeBadge.toolTip = isActive ? "These app controls are loaded in EdgePilot." : "These controls load when this app becomes active."
                let removeButton = NSButton(title: "Remove", target: self, action: #selector(removeAppProfile(_:)))
                removeButton.identifier = NSUserInterfaceItemIdentifier(profile.bundleIdentifier)
                removeButton.isBordered = false
                removeButton.font = Ink.type(11, .medium)
                removeButton.contentTintColor = .systemRed
                removeButton.toolTip = "Remove the app controls for \(profile.applicationName)"
                removeButton.setAccessibilityLabel("Remove \(profile.applicationName) controls")
                let rowLine = horizontal([icon, details, spacer(), activeBadge, removeButton], spacing: 12)
                add(rowLine, to: row, constraints: [
                    rowLine.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
                    rowLine.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
                    rowLine.centerYAnchor.constraint(equalTo: row.centerYAnchor)
                ])
                add(row, to: list, constraints: [
                    row.leadingAnchor.constraint(equalTo: list.leadingAnchor),
                    row.trailingAnchor.constraint(equalTo: list.trailingAnchor),
                    row.topAnchor.constraint(equalTo: lastRow?.bottomAnchor ?? list.topAnchor, constant: lastRow == nil ? 0 : 8),
                    row.heightAnchor.constraint(equalToConstant: 58)
                ])
                lastRow = row
            }
        }
        add(list, to: content, constraints: [
            list.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            list.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            list.topAnchor.constraint(equalTo: listTitle.bottomAnchor, constant: 12)
        ])
        if let lastRow {
            list.bottomAnchor.constraint(equalTo: lastRow.bottomAnchor).isActive = true
        } else {
            list.heightAnchor.constraint(equalToConstant: 0).isActive = true
        }
        let footer = label("App controls switch when their app becomes active. Edit them from Trackpad while EdgePilot is in front.", size: 11, color: Ink.faint)
        footer.maximumNumberOfLines = 2
        add(footer, to: content, constraints: [
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            footer.topAnchor.constraint(equalTo: list.bottomAnchor, constant: 16)
        ])

        let blockedTitle = eyebrow("GESTURES DISABLED IN")
        let addBlockedButton = NSButton(title: "Add app…", target: self, action: #selector(chooseBlockedApp))
        addBlockedButton.isBordered = false
        addBlockedButton.font = Ink.type(11.5, .semibold)
        addBlockedButton.contentTintColor = Ink.accent
        addBlockedButton.toolTip = "Stop all gestures while this app is in front"
        let blockedHeader = horizontal([blockedTitle, spacer(), addBlockedButton], spacing: 12)
        add(blockedHeader, to: content, constraints: [
            blockedHeader.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            blockedHeader.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            blockedHeader.topAnchor.constraint(equalTo: footer.bottomAnchor, constant: 24)
        ])

        let blockedList = NSView()
        var blockedLastRow: NSView?
        if gestureBlacklist.isEmpty {
            let empty = label("No apps blocked. Gestures work in every app.", size: 11, color: Ink.muted)
            add(empty, to: blockedList, constraints: [
                empty.leadingAnchor.constraint(equalTo: blockedList.leadingAnchor, constant: 2),
                empty.topAnchor.constraint(equalTo: blockedList.topAnchor),
                empty.bottomAnchor.constraint(equalTo: blockedList.bottomAnchor)
            ])
            blockedLastRow = empty
        } else {
            for bundleIdentifier in gestureBlacklist.sorted() {
                let row = card(radius: 12)
                let icon = NSImageView()
                icon.image = appIcon(for: bundleIdentifier)
                icon.imageScaling = .scaleProportionallyUpOrDown
                icon.widthAnchor.constraint(equalToConstant: 30).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 30).isActive = true
                let name = label(Self.applicationName(forBundleID: bundleIdentifier), size: 12, color: Ink.primary, weight: .medium)
                let identifier = label(bundleIdentifier, size: 10, color: Ink.faint)
                let details = vertical([name, identifier], spacing: 2)
                let removeButton = NSButton(title: "Remove", target: self, action: #selector(removeBlockedApp(_:)))
                removeButton.identifier = NSUserInterfaceItemIdentifier(bundleIdentifier)
                removeButton.isBordered = false
                removeButton.font = Ink.type(11, .medium)
                removeButton.contentTintColor = .systemRed
                removeButton.toolTip = "Re-enable gestures in this app"
                removeButton.setAccessibilityLabel("Remove \(bundleIdentifier) from the blocked list")
                let rowLine = horizontal([icon, details, spacer(), removeButton], spacing: 12)
                add(rowLine, to: row, constraints: [
                    rowLine.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
                    rowLine.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
                    rowLine.centerYAnchor.constraint(equalTo: row.centerYAnchor)
                ])
                add(row, to: blockedList, constraints: [
                    row.leadingAnchor.constraint(equalTo: blockedList.leadingAnchor),
                    row.trailingAnchor.constraint(equalTo: blockedList.trailingAnchor),
                    row.topAnchor.constraint(equalTo: blockedLastRow?.bottomAnchor ?? blockedList.topAnchor, constant: blockedLastRow == nil ? 0 : 8),
                    row.heightAnchor.constraint(equalToConstant: 58)
                ])
                blockedLastRow = row
            }
        }
        add(blockedList, to: content, constraints: [
            blockedList.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            blockedList.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            blockedList.topAnchor.constraint(equalTo: blockedHeader.bottomAnchor, constant: 12)
        ])
        if let blockedLastRow {
            blockedList.bottomAnchor.constraint(equalTo: blockedLastRow.bottomAnchor).isActive = true
        }
        content.bottomAnchor.constraint(greaterThanOrEqualTo: blockedList.bottomAnchor, constant: 28).isActive = true
    }

    func appIcon(for bundleIdentifier: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Small state pill used in the app list. Non-tinted pills read as neutral
    /// metadata; tinted pills mark the profile currently being edited.
    func badge(_ text: String, tinted: Bool) -> NSView {
        let wrap = NSView()
        wrap.wantsLayer = true
        wrap.layer?.cornerRadius = 6
        wrap.layer?.cornerCurve = .continuous
        wrap.layer?.backgroundColor = tinted
            ? Ink.accent.withAlphaComponent(0.16).cgColor
            : Ink.badgeFill.cgColor
        let field = NSTextField(labelWithString: text)
        field.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: Ink.type(10, .semibold),
            .foregroundColor: tinted ? Ink.accent : Ink.muted
        ])
        add(field, to: wrap, constraints: [
            field.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 7),
            field.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -7),
            field.centerYAnchor.constraint(equalTo: wrap.centerYAnchor)
        ])
        wrap.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return wrap
    }

    @objc func chooseBlockedApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsOtherFileTypes = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Disable Gestures"
        panel.message = "Gestures will be suspended while this app is in front."
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleIdentifier = bundle.bundleIdentifier else { return }
        gestureBlacklist.insert(bundleIdentifier)
        persistBlacklist()
        Log.lifecycle("Blocked gestures in \(Self.applicationName(for: url.path)) (\(bundleIdentifier))")
        updateBlacklistState(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        showProfilesPage()
    }

    @objc func removeBlockedApp(_ sender: NSButton) {
        guard let bundleIdentifier = sender.identifier?.rawValue else { return }
        gestureBlacklist.remove(bundleIdentifier)
        persistBlacklist()
        Log.lifecycle("Unblocked gestures in \(bundleIdentifier)")
        updateBlacklistState(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        showProfilesPage()
    }

    func persistBlacklist() {
        UserDefaults.standard.set(gestureBlacklist.sorted(), forKey: "edgePilotGestureBlacklist")
    }

    @objc func chooseAppProfile() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsOtherFileTypes = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose App"
        panel.message = "Choose an app from /Applications to create a profile."
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleIdentifier = bundle.bundleIdentifier else { return }

        if let existing = appProfiles[bundleIdentifier] {
            beginAppEdit(bundleIdentifier: bundleIdentifier,
                         name: existing.applicationName, isNew: false)
            return
        }

        let applicationName = (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle.infoDictionary?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        // Draft only: the profile is created on Save (Trackpad page) and
        // never reaches the store if the person cancels.
        beginAppEdit(bundleIdentifier: bundleIdentifier, name: applicationName, isNew: true)
    }

    @objc func removeAppProfile(_ sender: NSButton) {
        guard let bundleIdentifier = sender.identifier?.rawValue,
              let profile = appProfiles[bundleIdentifier] else { return }
        if confirmThemed(title: "Remove \(profile.applicationName) controls?",
                         message: "This deletes only this app's edge and corner assignments. Default settings and other apps are unaffected.",
                         confirmTitle: "Remove", icon: "trash", destructive: true) {
            deleteAppProfile(bundleIdentifier)
        }
    }

    func deleteAppProfile(_ bundleIdentifier: String) {
        if case .appProfile(let editedBundle, _, _) = editSession?.target,
           editedBundle == bundleIdentifier {
            editSession = nil
        }
        guard let removedProfile = appProfiles.removeValue(forKey: bundleIdentifier) else { return }
        persistProfiles()
        if activeProfileBundleIdentifier == bundleIdentifier {
            activeProfileBundleIdentifier = nil
            loadDefaultSettings()
            refreshForActiveProfile()
        } else {
            showProfilesPage()
        }
        Log.lifecycle("Removed app profile \(removedProfile.applicationName) (\(bundleIdentifier))")
    }
}
