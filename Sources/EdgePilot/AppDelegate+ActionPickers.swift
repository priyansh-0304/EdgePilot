import AppKit
import QuartzCore

extension AppDelegate {
    @objc func editEdge(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let edge = Edge(rawValue: raw) else { return }
        popoverCorner = nil
        popoverEdge = edge
        let rows = EdgeAction.allCases.enumerated().compactMap { index, action -> NSView? in
            guard action.isAvailable(on: edge) else { return nil }
            let title: String
            if action == .snippet, let text = edgeSnippets[edge], !text.isEmpty {
                let preview = String(text.prefix(18))
                title = "Snippet · \(preview)\(text.count > 18 ? "…" : "")"
            } else if action == .snippet {
                title = "Paste Snippet…"
            } else {
                title = action.rawValue
            }
            return popoverRow(symbol: action.symbol,
                              title: title,
                              selected: assignments[edge] == action,
                              action: #selector(chooseEdgeAction(_:)),
                              tag: index)
        }
        // Primary section heading, matching the secondary one below so both
        // halves of the edge popover read as labelled sections.
        let primaryHeader = NSView()
        primaryHeader.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let primaryCaption = eyebrow("PRIMARY")
        add(primaryCaption, to: primaryHeader, constraints: [
            primaryCaption.leadingAnchor.constraint(equalTo: primaryHeader.leadingAnchor, constant: 10),
            primaryCaption.centerYAnchor.constraint(equalTo: primaryHeader.centerYAnchor)
        ])
        // Secondary section: Option-held (or held-still) input on this edge
        // runs the chosen secondary instead of the primary adjustment.
        var rowsWithSecondary: [NSView] = [primaryHeader]
        rowsWithSecondary.append(contentsOf: rows)
        let secondaryHeader = NSView()
        secondaryHeader.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let secondaryCaption = eyebrow("SECONDARY (OPTION / HOLD)")
        add(secondaryCaption, to: secondaryHeader, constraints: [
            secondaryCaption.leadingAnchor.constraint(equalTo: secondaryHeader.leadingAnchor, constant: 10),
            secondaryCaption.centerYAnchor.constraint(equalTo: secondaryHeader.centerYAnchor)
        ])
        rowsWithSecondary.append(secondaryHeader)
        rowsWithSecondary.append(popoverRow(
            symbol: "keyboard",
            title: "Secondary: \(effectiveSecondary(for: edge).rawValue) ›",
            selected: false,
            action: #selector(showSecondaryPopover(_:)), tag: 0))
        presentPopover(rows: rowsWithSecondary, anchor: sender, preferredEdge: preferredPopoverEdge(for: edge))
    }

    @objc func editCorner(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let corner = TrackpadCorner.allCases.first(where: { $0.rawValue == raw }) else { return }
        popoverEdge = nil
        popoverCorner = corner
        // Tap count first, as a segmented choice: it decides how this corner
        // fires at all (one quick touch vs two), so it sits above the
        // action list it applies to.
        let requiredTaps = cornerTapCounts[corner] ?? 2
        let allowsSingleTap = CornerTapPolicy.allowsSingleTap(activationMode: activationGate.mode)
        let tapHeader = NSView()
        tapHeader.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let tapCaption = eyebrow("TAPS REQUIRED")
        add(tapCaption, to: tapHeader, constraints: [
            tapCaption.leadingAnchor.constraint(equalTo: tapHeader.leadingAnchor, constant: 10),
            tapCaption.centerYAnchor.constraint(equalTo: tapHeader.centerYAnchor)
        ])
        func tapSegment(title: String, tag: Int, selected: Bool) -> NSButton {
            let button = NSButton(title: title, target: self, action: #selector(chooseCornerTapCount(_:)))
            button.tag = tag
            button.isBordered = false
            button.focusRingType = .exterior
            button.wantsLayer = true
            button.layer?.cornerRadius = 7
            button.layer?.cornerCurve = .continuous
            button.layer?.borderWidth = 1
            button.layer?.borderColor = Ink.stroke.cgColor
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.font = Ink.type(11.5, .medium)
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
            button.setAccessibilityLabel(title)
            return button
        }
        let segmentRow = NSView()
        segmentRow.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let singleTapButton = tapSegment(title: "Single tap", tag: 1, selected: requiredTaps == 1)
        let doubleTapButton = tapSegment(title: "Double tap", tag: 2, selected: requiredTaps == 2)
        singleTapButton.isEnabled = allowsSingleTap
        singleTapButton.alphaValue = allowsSingleTap ? 1 : 0.42
        if !allowsSingleTap {
            singleTapButton.toolTip = CornerTapPolicy.singleTapHint
            singleTapButton.setAccessibilityHelp(CornerTapPolicy.singleTapHint)
        }
        cornerTapSingleButton = singleTapButton
        cornerTapDoubleButton = doubleTapButton
        add(singleTapButton, to: segmentRow, constraints: [
            singleTapButton.leadingAnchor.constraint(equalTo: segmentRow.leadingAnchor, constant: 10),
            singleTapButton.topAnchor.constraint(equalTo: segmentRow.topAnchor, constant: 2),
            singleTapButton.bottomAnchor.constraint(equalTo: segmentRow.bottomAnchor, constant: -2)
        ])
        add(doubleTapButton, to: segmentRow, constraints: [
            doubleTapButton.trailingAnchor.constraint(equalTo: segmentRow.trailingAnchor, constant: -10),
            doubleTapButton.topAnchor.constraint(equalTo: segmentRow.topAnchor, constant: 2),
            doubleTapButton.bottomAnchor.constraint(equalTo: segmentRow.bottomAnchor, constant: -2),
            doubleTapButton.widthAnchor.constraint(equalTo: singleTapButton.widthAnchor),
            doubleTapButton.leadingAnchor.constraint(equalTo: singleTapButton.trailingAnchor, constant: 8)
        ])
        // Actions heading under the tap-count choice, in the same style as
        // TAPS REQUIRED above it, so the list that follows is labelled.
        let actionsHeader = NSView()
        actionsHeader.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let actionsCaption = eyebrow("ACTIONS")
        add(actionsCaption, to: actionsHeader, constraints: [
            actionsCaption.leadingAnchor.constraint(equalTo: actionsHeader.leadingAnchor, constant: 10),
            actionsCaption.centerYAnchor.constraint(equalTo: actionsHeader.centerYAnchor)
        ])
        var rows: [NSView] = [tapHeader, segmentRow]
        if !allowsSingleTap {
            let noteRow = NSView()
            noteRow.heightAnchor.constraint(equalToConstant: 30).isActive = true
            let note = label(CornerTapPolicy.singleTapHint, size: 10.5, color: Ink.muted)
            add(note, to: noteRow, constraints: [
                note.leadingAnchor.constraint(equalTo: noteRow.leadingAnchor, constant: 10),
                note.trailingAnchor.constraint(lessThanOrEqualTo: noteRow.trailingAnchor, constant: -10),
                note.centerYAnchor.constraint(equalTo: noteRow.centerYAnchor)
            ])
            rows.append(noteRow)
        }
        rows.append(actionsHeader)
        rows.append(contentsOf: CornerAction.allCases.enumerated().map { index, action in
            let title: String
            if action == .application, let path = cornerApplications[corner] {
                title = "Open app · \(Self.applicationName(for: path))"
            } else if action == .application {
                title = "Open app…"
            } else {
                title = action.title
            }
            return popoverRow(symbol: action.symbol,
                              title: title,
                              selected: cornerAssignments[corner] == action,
                              action: #selector(chooseCornerAction(_:)),
                              tag: index)
        })
        presentPopover(rows: rows, anchor: sender, preferredEdge: preferredPopoverEdge(for: corner))
    }

    /// Popover rows are plain, full-width click targets with the current
    /// assignment marked so the diagram never needs a separate list.
    func popoverRow(symbol name: String, title: String, selected: Bool,
                            icon: NSImage? = nil, action: Selector, tag: Int) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 7
        row.layer?.cornerCurve = .continuous
        row.layer?.backgroundColor = selected
            ? Ink.accent.withAlphaComponent(0.13).cgColor
            : NSColor.clear.cgColor
        row.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let iconView: NSImageView
        if let icon {
            let view = NSImageView(image: icon)
            view.imageScaling = .scaleProportionallyDown
            // App icons are multicolour; tinting would flatten them.
            view.contentTintColor = nil
            view.widthAnchor.constraint(equalToConstant: 18).isActive = true
            view.heightAnchor.constraint(equalToConstant: 18).isActive = true
            iconView = view
        } else {
            iconView = symbol(name, color: selected ? Ink.accent : Ink.muted, size: 12)
        }
        let titleField = label(title, size: 12,
                               color: selected ? Ink.accent : Ink.primary,
                               weight: selected ? .semibold : .regular)
        let check = symbol("checkmark", color: Ink.accent, size: 11)
        check.isHidden = !selected
        let line = horizontal([iconView, titleField, spacer(), check], spacing: 9)
        add(line, to: row, constraints: [
            line.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
            line.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        let button = NSButton(title: "", target: self, action: action)
        button.tag = tag
        button.isBordered = false
        button.focusRingType = .exterior
        button.toolTip = title
        button.setAccessibilityLabel(title)
        add(button, to: row, constraints: [
            button.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            button.topAnchor.constraint(equalTo: row.topAnchor),
            button.bottomAnchor.constraint(equalTo: row.bottomAnchor)
        ])
        return row
    }

    func presentPopover(rows: [NSView], anchor: NSView, preferredEdge: NSRectEdge,
                                highlightsAnchor: Bool = true) {
        HoverButton.setTipsSuppressed(true)
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // Follow the palette the window is actually showing, not the saved
        // theme: Auto can resolve to the opposite appearance.
        popover.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        popover.delegate = self
        // 30 pt rows: at 34 the 9-row edge list anchored below the top
        // chip spilled past the panel's bottom border over the
        // activation-key note underneath.
        popover.contentSize = NSSize(width: 246, height: CGFloat(rows.count) * 30 + 16)

        let container = NSView(frame: NSRect(origin: .zero, size: popover.contentSize))
        // NSPopover's stock material is a neutral grey; paint the app's card
        // colour over it so the popover belongs to the same surface family
        // as the window and dialogs.
        container.wantsLayer = true
        container.layer?.backgroundColor = Ink.panel.cgColor
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        add(stack, to: container, constraints: [
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8)
        ])
        for row in rows {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        let controller = NSViewController()
        controller.view = container
        popover.contentViewController = controller

        activePopover = popover
        if highlightsAnchor { highlightChip(anchor) }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: preferredEdge)
    }

    func highlightChip(_ chip: NSView?) {
        activeChip?.layer?.backgroundColor = Ink.chip.cgColor
        activeChip?.layer?.borderColor = Ink.stroke.cgColor
        activeChip?.layer?.borderWidth = 1
        chip?.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.13).cgColor
        chip?.layer?.borderColor = Ink.accent.cgColor
        chip?.layer?.borderWidth = 1.5
        activeChip = chip
    }

    func preferredPopoverEdge(for edge: Edge) -> NSRectEdge {
        switch edge {
        case .top: .maxY
        case .bottom: .minY
        case .left: .maxX
        case .right: .minX
        }
    }

    func preferredPopoverEdge(for corner: TrackpadCorner) -> NSRectEdge {
        switch corner {
        case .northWest, .northEast: .minY
        case .southWest, .southEast: .maxY
        }
    }

    @objc func chooseEdgeAction(_ sender: NSButton) {
        guard let edge = popoverEdge, EdgeAction.allCases.indices.contains(sender.tag) else { return }
        let action = EdgeAction.allCases[sender.tag]
        if action == .snippet {
            guard let typed = promptThemedText(title: "Snippet for \(edge.rawValue)",
                                               message: "Text this edge pastes when swiped.",
                                               placeholder: "Text to paste"),
                  !typed.isEmpty else { return }
            edgeSnippets[edge] = typed
            assignments[edge] = .snippet
            persistEdgeExtras()
            persistCurrentSettings()
            refreshTrackpad()
            activePopover?.performClose(nil)
            return
        }
        assignments[edge] = action
        persistCurrentSettings()
        refreshTrackpad()
        activePopover?.performClose(nil)
    }

    @objc func showSecondaryPopover(_ sender: NSButton) {
        guard let edge = popoverEdge else { return }
        let current = effectiveSecondary(for: edge)
        var rows: [NSView] = [
            popoverRow(symbol: "arrow.left", title: "Back to edge actions",
                       selected: false, action: #selector(goBackToEdgeActions(_:)), tag: 1000)
        ]
        rows.append(contentsOf: SecondaryEdgeAction.allCases.enumerated().map { index, action in
            let title: String
            var icon: NSImage?
            if action == .openApp, let path = edgeApplications[edge] {
                title = "Open App · \(Self.applicationName(for: path))"
                // Match the corner tiles: show the chosen app's own icon.
                icon = NSWorkspace.shared.icon(forFile: path)
            } else if action == .openApp {
                title = "Open App…"
            } else if action == .pasteSnippet, let text = edgeSnippets[edge], !text.isEmpty {
                let preview = String(text.prefix(18))
                title = "Snippet · \(preview)\(text.count > 18 ? "…" : "")"
            } else if action == .pasteSnippet {
                title = "Paste Snippet…"
            } else {
                title = action.rawValue
            }
            return popoverRow(symbol: action.symbol, title: title,
                              selected: action == current, icon: icon,
                              action: #selector(chooseSecondaryAction(_:)), tag: index)
        })
        // Anchor to the edge chip, not the tapped row: presenting closes the
        // main popover (and its rows) before the submenu appears.
        guard let chip = edgeButtons[edge] else { return }
        presentPopover(rows: rows, anchor: chip, preferredEdge: preferredPopoverEdge(for: edge))
    }

    @objc func goBackToEdgeActions(_ sender: NSButton) {
        guard let edge = popoverEdge, let chip = edgeButtons[edge] else { return }
        editEdge(chip)
    }

    @objc func chooseSecondaryAction(_ sender: NSButton) {
        guard let edge = popoverEdge,
              SecondaryEdgeAction.allCases.indices.contains(sender.tag) else { return }
        let action = SecondaryEdgeAction.allCases[sender.tag]
        // Choosing an app is a two-step action, like the corners: pick
        // "Open App", then pick the app. Keeping the old choice if the menu
        // is dismissed avoids a half-configured edge.
        if action == .openApp {
            showEdgeApplicationMenu(for: edge)
            return
        }
        // Paste Snippet is two-step like Open App: prompt for the text,
        // then store it as this edge's secondary.
        if action == .pasteSnippet {
            guard let typed = promptThemedText(title: "Snippet for \(edge.rawValue)",
                                               message: "Text this edge pastes when Option is held during the swipe, or while held still on the edge.",
                                               placeholder: "Text to paste"),
                  !typed.isEmpty else { return }
            edgeSnippets[edge] = typed
            secondaryAssignments[edge] = .pasteSnippet
            persistEdgeExtras()
            persistSecondaryAssignments()
            refreshTrackpad()
            activePopover?.performClose(nil)
            return
        }
        secondaryAssignments[edge] = action
        persistSecondaryAssignments()
        refreshTrackpad()
        activePopover?.performClose(nil)
    }

    func showEdgeApplicationMenu(for edge: Edge) {
        pendingApplicationEdge = edge
        let selected = edgeApplications[edge].map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for app in installedApplications() {
            let item = NSMenuItem(title: app.name,
                                  action: #selector(chooseEdgeApplication(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = app.url.path
            item.image = NSWorkspace.shared.icon(forFile: app.url.path)
            item.state = URL(fileURLWithPath: app.url.path).standardizedFileURL.path == selected ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let other = NSMenuItem(title: "Choose Other…",
                               action: #selector(chooseEdgeApplicationOther(_:)),
                               keyEquivalent: "")
        other.target = self
        menu.addItem(other)

        activePopover?.performClose(nil)
        guard let anchor = edgeButtons[edge] else { return }
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 8, y: anchor.bounds.height + 6),
                   in: anchor)
    }

    @objc func chooseEdgeApplication(_ sender: NSMenuItem) {
        guard let edge = pendingApplicationEdge,
              let path = sender.representedObject as? String else { return }
        pendingApplicationEdge = nil
        assignEdgeApplication(path, to: edge)
    }

    @objc func chooseEdgeApplicationOther(_ sender: NSMenuItem) {
        guard let edge = pendingApplicationEdge else { return }
        pendingApplicationEdge = nil
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsOtherFileTypes = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose App"
        panel.message = "Choose the app this edge should open."
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url else { return }
        assignEdgeApplication(url.path, to: edge)
    }

    func assignEdgeApplication(_ path: String, to edge: Edge) {
        edgeApplications[edge] = path
        secondaryAssignments[edge] = .openApp
        persistEdgeExtras()
        persistSecondaryAssignments()
        refreshTrackpad()
        Log.lifecycle("Edge \(edge.rawValue) secondary opens \(path)")
    }

    @objc func chooseCornerAction(_ sender: NSButton) {
        guard let corner = popoverCorner, CornerAction.allCases.indices.contains(sender.tag) else { return }
        let action = CornerAction.allCases[sender.tag]
        // Choosing an app is a two-step action: pick "Open app", then pick the
        // app from a menu. Keep the previous action when the menu is dismissed.
        if action == .application {
            showApplicationMenu(for: corner)
            return
        }
        cornerAssignments[corner] = action
        separateTrackActions(assigned: action, to: corner)
        persistCurrentSettings()
        refreshTrackpad()
        activePopover?.performClose(nil)
    }

    /// Stores normalized corner tap counts for the current activation mode
    /// and mirrors them into the raw touch monitor.
    func applyCornerTapCounts(_ counts: [TrackpadCorner: Int]) {
        cornerTapCounts = CornerTapPolicy.normalizedTapCounts(
            counts, activationMode: activationGate.mode)
        persistCornerTapCounts()
    }

    func persistCornerTapCounts() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: cornerTapCounts.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotCornerTapCounts")
        rawTouchMonitor.cornerRequiredTaps = cornerTapCounts
    }

    func loadPendingSingleTapCorners() -> Set<TrackpadCorner> {
        let raw = UserDefaults.standard.stringArray(forKey: CornerTapPolicy.pendingDefaultsKey) ?? []
        return Set(raw.compactMap(TrackpadCorner.init(rawValue:)))
    }

    func persistPendingSingleTapCorners(_ corners: Set<TrackpadCorner>) {
        if corners.isEmpty {
            UserDefaults.standard.removeObject(forKey: CornerTapPolicy.pendingDefaultsKey)
        } else {
            UserDefaults.standard.set(
                corners.map(\.rawValue).sorted(),
                forKey: CornerTapPolicy.pendingDefaultsKey)
        }
    }

    func clearPendingSingleTapCorners() {
        UserDefaults.standard.removeObject(forKey: CornerTapPolicy.pendingDefaultsKey)
    }

    /// Switching the activation key back to Always must not leave an ungated
    /// single-tap corner armed: downgrade those corners to double tap and
    /// remember them so re-enabling the key restores them.
    func enforceCornerTapActivationPolicy(refresh: Bool = true) {
        if CornerTapPolicy.allowsSingleTap(activationMode: activationGate.mode) {
            let pending = loadPendingSingleTapCorners()
            guard !pending.isEmpty else { return }
            for corner in pending { cornerTapCounts[corner] = 1 }
            persistPendingSingleTapCorners([])
            persistCornerTapCounts()
            let restored = pending.map(\.rawValue).sorted().joined(separator: ", ")
            Log.lifecycle("Activation key restored single-tap corners (\(restored))")
            if refresh { refreshTrackpad() }
            return
        }
        let normalized = CornerTapPolicy.normalizedTapCounts(
            cornerTapCounts, activationMode: activationGate.mode)
        guard normalized != cornerTapCounts else { return }
        let downgraded = normalized.keys
            .filter { cornerTapCounts[$0] == 1 && normalized[$0] == 2 }
        var pending = loadPendingSingleTapCorners()
        pending.formUnion(downgraded)
        persistPendingSingleTapCorners(pending)
        let downgradedNames = downgraded.map(\.rawValue).sorted().joined(separator: ", ")
        cornerTapCounts = normalized
        persistCornerTapCounts()
        Log.lifecycle("Activation key set to Always; single-tap corners downgraded to double tap (\(downgradedNames))")
        if refresh { refreshTrackpad() }
    }

    @objc func chooseCornerTapCount(_ sender: NSButton) {
        guard let corner = popoverCorner else { return }
        if sender.tag == 1, !CornerTapPolicy.allowsSingleTap(activationMode: activationGate.mode) {
            inputStatus?.stringValue = CornerTapPolicy.singleTapHint
            return
        }
        var pending = loadPendingSingleTapCorners()
        pending.remove(corner)
        persistPendingSingleTapCorners(pending)
        cornerTapCounts[corner] = min(2, max(1, sender.tag))
        persistCornerTapCounts()
        Log.lifecycle("\(corner.rawValue) corner fires on \(sender.tag) tap(s)")
        // Keep the popover open: tap count is a modifier for the action
        // chosen next, not a final selection. Restyle the segments and the
        // diagram badge in place so the change is visible immediately.
        if let single = cornerTapSingleButton {
            let selected = sender.tag == 1
            single.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            single.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
        if let double = cornerTapDoubleButton {
            let selected = sender.tag == 2
            double.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            double.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
        refreshTrackpad()
    }

    /// Next and Previous must sit on opposite sides of the trackpad. When the
    /// newly assigned track action lands on the same side as its sibling, move
    /// the sibling to the mirrored corner and swap with anything already there.
    func separateTrackActions(assigned action: CornerAction, to corner: TrackpadCorner) {
        guard let sibling = action.trackSibling,
              let siblingCorner = cornerAssignments.first(where: { $0.value == sibling })?.key,
              siblingCorner.isLeft == corner.isLeft else { return }
        let destination = siblingCorner.mirrored
        let displaced = cornerAssignments[destination] ?? .off
        cornerAssignments[destination] = sibling
        cornerAssignments[siblingCorner] = displaced
        inputStatus.stringValue = "Moved \(sibling.title) to \(destination.rawValue.lowercased())"
    }

    func showApplicationMenu(for corner: TrackpadCorner) {
        pendingApplicationCorner = corner
        let selected = cornerApplications[corner].map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for app in installedApplications() {
            let item = NSMenuItem(title: app.name,
                                  action: #selector(chooseCornerApplication(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = app.url.path
            item.image = NSWorkspace.shared.icon(forFile: app.url.path)
            item.state = URL(fileURLWithPath: app.url.path).standardizedFileURL.path == selected ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let other = NSMenuItem(title: "Choose Other…",
                               action: #selector(chooseCornerApplicationOther(_:)),
                               keyEquivalent: "")
        other.target = self
        menu.addItem(other)

        activePopover?.performClose(nil)
        guard let anchor = cornerButtons[corner] else { return }
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 8, y: anchor.bounds.height + 6),
                   in: anchor)
    }

    @objc func chooseCornerApplication(_ sender: NSMenuItem) {
        guard let corner = pendingApplicationCorner,
              let path = sender.representedObject as? String else { return }
        pendingApplicationCorner = nil
        assignApplication(path, to: corner)
    }

    @objc func chooseCornerApplicationOther(_ sender: NSMenuItem) {
        guard let corner = pendingApplicationCorner else { return }
        pendingApplicationCorner = nil
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsOtherFileTypes = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose App"
        panel.message = "Choose the app this corner should open."
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url else { return }
        assignApplication(url.path, to: corner)
    }

    func assignApplication(_ path: String, to corner: TrackpadCorner) {
        cornerApplications[corner] = path
        cornerAssignments[corner] = .application
        persistCurrentSettings()
        refreshTrackpad()
        Log.lifecycle("Corner \(corner.rawValue) opens \(path)")
    }

    /// Every top-level app bundle in the usual application folders, with
    /// duplicate bundle identifiers collapsed so menus do not list two copies.
    func installedApplications() -> [(name: String, url: URL)] {
        let folders = [
            "/Applications",
            "/Applications/Utilities",
            "/System/Applications",
            "/System/Applications/Utilities",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        ]
        var seen = Set<String>()
        var apps: [(name: String, url: URL)] = []
        for folder in folders {
            let directory = URL(fileURLWithPath: folder, isDirectory: true)
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for url in contents where url.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                let bundleIdentifier = Bundle(url: url)?.bundleIdentifier
                let key = bundleIdentifier ?? url.standardizedFileURL.path
                guard seen.insert(key).inserted else { continue }
                apps.append((Self.applicationName(for: url.path), url))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func applicationName(forBundleID bundleIdentifier: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return applicationName(for: url.path)
        }
        return bundleIdentifier
    }

    static func applicationName(for path: String) -> String {
        let url = URL(fileURLWithPath: path)
        if let bundle = Bundle(url: url) {
            return (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle.localizedInfoDictionary?["CFBundleName"] as? String)
                ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle.infoDictionary?["CFBundleName"] as? String)
                ?? url.deletingPathExtension().lastPathComponent
        }
        return url.deletingPathExtension().lastPathComponent
    }

    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover, popover === activePopover else { return }
        activePopover = nil
        cornerTapSingleButton = nil
        cornerTapDoubleButton = nil
        highlightChip(nil)
        HoverButton.setTipsSuppressed(false)
    }
}
