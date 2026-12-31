import AppKit
import UniformTypeIdentifiers

extension AppDelegate {
    // MARK: Page

    func showSymbolsPage() {
        clearContent()
        let title = label("Symbols", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Draw a shape in the middle of the trackpad to run an action.",
                             size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let trainingAllowed = SymbolCapturePolicy.allowsTrainingCapture(
            activationMode: activationGate.mode)
        let atCap = symbols.count >= SymbolsStore.maximumCount

        let card = card(radius: 14)
        let cap = eyebrow("SYMBOLS")
        add(cap, to: card, constraints: [
            cap.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cap.topAnchor.constraint(equalTo: card.topAnchor, constant: 15)
        ])
        var previous: NSView = cap

        if !trainingAllowed {
            let note = label(SymbolCapturePolicy.alwaysNote, size: 11, color: Ink.muted)
            note.maximumNumberOfLines = 0
            note.lineBreakMode = .byWordWrapping
            add(note, to: card, constraints: [
                note.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                note.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
                note.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 10)
            ])
            previous = note
        } else if symbols.isEmpty, symbolCapture == nil, symbolDraftSamples.isEmpty {
            let note = label("No symbols yet. Add one, then hold \(activationKeyName ?? "your activation key") and draw it three times.",
                             size: 11, color: Ink.muted)
            note.maximumNumberOfLines = 0
            note.lineBreakMode = .byWordWrapping
            add(note, to: card, constraints: [
                note.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                note.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
                note.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 10)
            ])
            previous = note
        }

        for (index, saved) in symbols.enumerated() {
            let row = symbolListRow(saved, index: index, trainingAllowed: trainingAllowed)
            add(row, to: card, constraints: [
                row.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                row.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 10),
                row.heightAnchor.constraint(equalToConstant: 52)
            ])
            previous = row
        }

        let addButton = pillButton(title: "Add symbol", action: #selector(startAddSymbol(_:)),
                                   accent: true)
        addButton.setAccessibilityLabel("Add symbol")
        addButton.isEnabled = trainingAllowed && !atCap && symbolCapture == nil
            && symbolDraftSamples.isEmpty
        addButton.alphaValue = addButton.isEnabled ? 1 : 0.45
        if atCap {
            addButton.toolTip = "You can save up to \(SymbolsStore.maximumCount) symbols"
        }
        let addRow = horizontal([addButton, spacer()], spacing: 8)
        add(addRow, to: card, constraints: [
            addRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            addRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            addRow.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 12)
        ])
        previous = addRow
        if atCap {
            let capNote = label("You can save up to \(SymbolsStore.maximumCount) symbols — delete one to add another.",
                                size: 11, color: Ink.faint)
            add(capNote, to: card, constraints: [
                capNote.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                capNote.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
                capNote.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 6)
            ])
            previous = capNote
        }

        // Capture and draft-config cards follow the list card; they replace
        // each other (capture first, then name/action after validation).
        let captureCard = symbolCapture != nil ? makeSymbolCaptureCard() : nil
        let draftCard = (symbolCapture == nil && !symbolDraftSamples.isEmpty)
            ? makeSymbolDraftCard() : nil

        add(card, to: content, constraints: [
            card.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            card.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            card.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            card.bottomAnchor.constraint(equalTo: previous.bottomAnchor, constant: 16)
        ])

        var anchor = card
        if let captureCard {
            add(captureCard, to: content, constraints: [
                captureCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
                captureCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
                captureCard.topAnchor.constraint(equalTo: anchor.bottomAnchor, constant: 20)
            ])
            anchor = captureCard
        }
        if let draftCard {
            add(draftCard, to: content, constraints: [
                draftCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
                draftCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
                draftCard.topAnchor.constraint(equalTo: anchor.bottomAnchor, constant: 20)
            ])
            anchor = draftCard
        }
        content.bottomAnchor.constraint(greaterThanOrEqualTo: anchor.bottomAnchor, constant: 28).isActive = true
    }

    func symbolListRow(_ saved: SavedSymbol, index: Int, trainingAllowed: Bool) -> NSView {
        let row = NSView()
        let preview = StrokePreviewView()
        preview.strokePoints = saved.samples.first?.points ?? []
        preview.wantsLayer = true
        preview.layer?.backgroundColor = Ink.inset.cgColor
        preview.layer?.cornerRadius = 8
        preview.layer?.cornerCurve = .continuous
        preview.layer?.borderWidth = 1
        preview.layer?.borderColor = Ink.stroke.cgColor
        preview.setAccessibilityLabel("\(saved.name) drawing")
        let name = label(saved.name, size: 12, color: Ink.primary, weight: .semibold)
        let detail = label(saved.actionLabel, size: 11, color: Ink.muted)
        let copy = vertical([name, detail], spacing: 2)
        let retrain = pillButton(title: "Retrain", action: #selector(startRetrainSymbol(_:)))
        retrain.tag = index
        retrain.isEnabled = trainingAllowed && symbolCapture == nil
        retrain.alphaValue = retrain.isEnabled ? 1 : 0.45
        retrain.toolTip = trainingAllowed ? "Draw this symbol three times again"
            : SymbolCapturePolicy.alwaysNote
        retrain.setAccessibilityLabel("Retrain \(saved.name)")
        let delete = pillButton(title: "Delete", action: #selector(deleteSymbol(_:)))
        delete.tag = index
        delete.setAccessibilityLabel("Delete \(saved.name)")
        let line = horizontal([preview, copy, spacer(), retrain, delete], spacing: 12)
        add(line, to: row, constraints: [
            line.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            line.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
        preview.widthAnchor.constraint(equalToConstant: 48).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return row
    }

    func makeSymbolCaptureCard() -> NSView {
        let card = card(radius: 14)
        let cap = eyebrow("TRAINING")
        add(cap, to: card, constraints: [
            cap.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cap.topAnchor.constraint(equalTo: card.topAnchor, constant: 15)
        ])
        let count = symbolCapture?.samples.count ?? 0
        let status = label("Draw it 3 times (\(count) of 3)", size: 12,
                           color: Ink.muted, weight: .medium)
        symbolCaptureStatusLabel = status
        add(status, to: card, constraints: [
            status.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            status.topAnchor.constraint(equalTo: cap.bottomAnchor, constant: 10)
        ])
        let hint = label("Hold \(activationKeyName ?? "your activation key") and draw once in the middle of the trackpad. Lift to record.",
                         size: 11, color: Ink.faint)
        hint.maximumNumberOfLines = 0
        hint.lineBreakMode = .byWordWrapping
        add(hint, to: card, constraints: [
            hint.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            hint.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
            hint.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 4)
        ])

        // A trackpad-sized surface (same GradientSurface as the Trackpad
        // page diagram) with the stroke drawn in true trackpad coordinates,
        // plus the three attempt slots as smaller trackpads beneath it.
        let trackpadSurface = GradientSurface()
        trackpadSurface.layer?.cornerRadius = 18
        trackpadSurface.layer?.cornerCurve = .continuous
        trackpadSurface.layer?.borderWidth = 1
        trackpadSurface.layer?.borderColor = Ink.strokeStrong.cgColor
        let live = StrokePreviewView()
        live.useRawCoordinates = true
        live.setAccessibilityLabel("Live drawing")
        symbolLivePreview = live
        add(live, to: trackpadSurface, constraints: [
            live.leadingAnchor.constraint(equalTo: trackpadSurface.leadingAnchor, constant: 4),
            live.trailingAnchor.constraint(equalTo: trackpadSurface.trailingAnchor, constant: -4),
            live.topAnchor.constraint(equalTo: trackpadSurface.topAnchor, constant: 4),
            live.bottomAnchor.constraint(equalTo: trackpadSurface.bottomAnchor, constant: -4)
        ])
        var slots: [StrokePreviewView] = []
        let slotStack = horizontal([], spacing: 10)
        for slot in 0..<3 {
            let surface = GradientSurface()
            surface.layer?.cornerRadius = 12
            surface.layer?.cornerCurve = .continuous
            surface.layer?.borderWidth = 1
            surface.layer?.borderColor = Ink.strokeStrong.cgColor
            surface.widthAnchor.constraint(equalToConstant: 168).isActive = true
            surface.heightAnchor.constraint(equalToConstant: 96).isActive = true
            let preview = StrokePreviewView()
            preview.useRawCoordinates = true
            preview.setAccessibilityLabel("Attempt \(slot + 1)")
            if let samples = symbolCapture?.samples, samples.indices.contains(slot) {
                preview.strokePoints = samples[slot].points
            }
            add(preview, to: surface, constraints: [
                preview.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3),
                preview.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
                preview.topAnchor.constraint(equalTo: surface.topAnchor, constant: 3),
                preview.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -3)
            ])
            slots.append(preview)
            slotStack.addArrangedSubview(surface)
        }
        symbolSlotPreviews = slots
        let previewStack = vertical([trackpadSurface, slotStack], spacing: 12)
        add(previewStack, to: card, constraints: [
            previewStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            previewStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            previewStack.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 12),
            trackpadSurface.heightAnchor.constraint(equalToConstant: 240)
        ])

        let cancel = pillButton(title: "Cancel", action: #selector(cancelSymbolCaptureFromPage(_:)))
        cancel.setAccessibilityLabel("Cancel training")
        add(cancel, to: card, constraints: [
            cancel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cancel.topAnchor.constraint(equalTo: previewStack.bottomAnchor, constant: 12),
            cancel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        let escHint = label("Esc cancels", size: 11, color: Ink.faint)
        add(escHint, to: card, constraints: [
            escHint.leadingAnchor.constraint(equalTo: cancel.trailingAnchor, constant: 10),
            escHint.centerYAnchor.constraint(equalTo: cancel.centerYAnchor)
        ])
        return card
    }

    func makeSymbolDraftCard() -> NSView {
        let card = card(radius: 14)
        let cap = eyebrow(symbolDraftRetrainID == nil ? "NAME & ACTION" : "RETRAINED — NAME & ACTION")
        add(cap, to: card, constraints: [
            cap.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cap.topAnchor.constraint(equalTo: card.topAnchor, constant: 15)
        ])

        var previous: NSView = cap
        previous = addSettingsRow(to: card, after: previous, name: "Name",
                                  detail: "Shown when this symbol runs",
                                  accessory: symbolNameField())
        previous = addSettingsRow(to: card, after: previous, name: "Action",
                                  detail: "",
                                  accessory: symbolActionButton())
        if symbolDraftAction.needsText {
            let textTitle = (symbolDraftText?.isEmpty == false) ? "Text set" : "Text…"
            let textButton = pillButton(title: textTitle,
                                        action: #selector(promptSymbolText(_:)))
            textButton.setAccessibilityLabel("Set text this symbol types")
            previous = addSettingsRow(to: card, after: previous, name: "Text to type",
                                      detail: symbolDraftText ?? "No text yet",
                                      accessory: textButton)
        }
        if symbolDraftAction.needsAppPath {
            let appTitle = symbolDraftAppPath.map { Self.applicationName(for: $0) } ?? "Choose App…"
            let appButton = pillButton(title: appTitle,
                                       action: #selector(showSymbolAppMenu(_:)))
            appButton.setAccessibilityLabel("Choose app this symbol opens")
            previous = addSettingsRow(to: card, after: previous, name: "App",
                                      detail: symbolDraftAppPath ?? "No app chosen",
                                      accessory: appButton)
        }
        let save = pillButton(title: "Save symbol", action: #selector(saveSymbolDraft(_:)),
                              accent: true)
        save.setAccessibilityLabel("Save symbol")
        let cancel = pillButton(title: "Cancel", action: #selector(cancelSymbolDraft(_:)))
        cancel.setAccessibilityLabel("Discard this symbol")
        previous = addSettingsRow(to: card, after: previous, name: "",
                                  detail: "",
                                  accessory: horizontal([save, cancel], spacing: 8))
        previous.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8).isActive = true
        return card
    }

    func symbolNameField() -> NSTextField {
        let field = NSTextField(string: "")
        if let retrainID = symbolDraftRetrainID,
           let original = symbols.first(where: { $0.id == retrainID }) {
            field.stringValue = original.name
        } else {
            field.stringValue = "Symbol \(symbols.count + 1)"
        }
        field.font = Ink.type(12.5)
        field.textColor = Ink.primary
        field.widthAnchor.constraint(equalToConstant: 220).isActive = true
        field.setAccessibilityLabel("Symbol name")
        symbolNameFieldRef = field
        return field
    }

    func symbolActionButton() -> NSButton {
        let button = menuPillButton(title: symbolDraftAction.title, width: 200,
                                    action: #selector(showSymbolActionPicker(_:)))
        button.setAccessibilityLabel("Action: \(symbolDraftAction.title)")
        symbolDraftActionButton = button
        return button
    }

    // MARK: Add / retrain / delete

    @objc func startAddSymbol(_ sender: NSButton) {
        guard startSymbolCapture(mode: .add) else { return }
        showSymbolsPage()
    }

    @objc func startRetrainSymbol(_ sender: NSButton) {
        guard symbols.indices.contains(sender.tag) else { return }
        guard startSymbolCapture(mode: .retrain(symbols[sender.tag].id)) else { return }
        showSymbolsPage()
    }

    @objc func deleteSymbol(_ sender: NSButton) {
        guard symbols.indices.contains(sender.tag) else { return }
        let saved = symbols[sender.tag]
        guard confirmThemed(title: "Delete \(saved.name)?",
                            message: "This symbol will stop running its action. Your other symbols are not affected.",
                            confirmTitle: "Delete", icon: "trash", destructive: true) else { return }
        symbols.remove(at: sender.tag)
        persistSymbols()
        Log.lifecycle("Deleted symbol \(saved.name)")
        showSymbolsPage()
    }

    @objc func cancelSymbolCaptureFromPage(_ sender: NSButton) {
        cancelSymbolCapture()
        showSymbolsPage()
    }

    // MARK: Draft configuration

    @objc func saveSymbolDraft(_ sender: NSButton) {
        let name = symbolNameFieldRef?.stringValue
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else {
            inputStatus?.stringValue = "Give this symbol a name"
            return
        }
        if symbolDraftAction.needsText,
           (symbolDraftText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            inputStatus?.stringValue = "Set the text for this symbol first"
            return
        }
        if symbolDraftAction.needsAppPath, symbolDraftAppPath == nil {
            inputStatus?.stringValue = "Choose an app for this symbol first"
            return
        }
        if let retrainID = symbolDraftRetrainID,
           let index = symbols.firstIndex(where: { $0.id == retrainID }) {
            symbols[index].name = name
            symbols[index].action = symbolDraftAction
            symbols[index].actionText = symbolDraftAction.needsText ? symbolDraftText : nil
            symbols[index].actionAppPath = symbolDraftAction.needsAppPath ? symbolDraftAppPath : nil
            symbols[index].samples = symbolDraftSamples
            Log.lifecycle("Retrained symbol \(name)")
        } else {
            let saved = SavedSymbol(name: name, action: symbolDraftAction,
                                    actionText: symbolDraftAction.needsText ? symbolDraftText : nil,
                                    actionAppPath: symbolDraftAction.needsAppPath ? symbolDraftAppPath : nil,
                                    samples: symbolDraftSamples)
            guard saved.isValid, symbols.count < SymbolsStore.maximumCount else { return }
            symbols.append(saved)
            Log.lifecycle("Saved symbol \(name) (\(symbolDraftAction.rawValue))")
        }
        persistSymbols()
        symbolDraftSamples = []
        symbolDraftRetrainID = nil
        symbolNameFieldRef = nil
        inputHUD.showMessage("Saved \(name)", symbolName: "checkmark.circle.fill")
        showSymbolsPage()
    }

    @objc func cancelSymbolDraft(_ sender: NSButton) {
        symbolDraftSamples = []
        symbolDraftRetrainID = nil
        symbolNameFieldRef = nil
        refreshSymbolArming()
        showSymbolsPage()
    }

    @objc func promptSymbolText(_ sender: NSButton) {
        guard let typed = promptThemedText(title: "Text to type",
                                           message: "This symbol pastes this text wherever the cursor is.",
                                           placeholder: "Text to paste"),
              !typed.isEmpty else { return }
        symbolDraftText = typed
        showSymbolsPage()
    }

    // MARK: Action picker (grouped, scrollable popover)

    @objc func showSymbolActionPicker(_ sender: NSButton) {
        HoverButton.setTipsSuppressed(true)
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)

        var rows: [NSView] = []
        for group in SymbolActionGroup.allCases {
            let header = NSView()
            header.heightAnchor.constraint(equalToConstant: 30).isActive = true
            let caption = eyebrow(group.rawValue)
            add(caption, to: header, constraints: [
                caption.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
                caption.centerYAnchor.constraint(equalTo: header.centerYAnchor)
            ])
            rows.append(header)
            for action in SymbolActionKind.allCases where action.group == group {
                let tag = SymbolActionKind.allCases.firstIndex(of: action) ?? 0
                rows.append(popoverRow(symbol: action.symbol, title: action.title,
                                       selected: action == symbolDraftAction,
                                       action: #selector(chooseSymbolAction(_:)), tag: tag))
            }
        }
        let rowHeight: CGFloat = 32
        let contentHeight = CGFloat(rows.count) * (rowHeight + 2) + 16
        let popoverHeight = min(420, contentHeight)
        let width: CGFloat = 260

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        popover.delegate = self
        popover.contentSize = NSSize(width: width, height: popoverHeight)

        let container = NSView(frame: NSRect(origin: .zero, size: popover.contentSize))
        container.wantsLayer = true
        container.layer?.backgroundColor = Ink.panel.cgColor
        let scroll = NSScrollView(frame: container.bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.verticalScroller = QuietScroller(frame: .zero)
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        container.addSubview(scroll)
        scroll.autoresizingMask = [.width, .height]
        let document = FlippedView(frame: NSRect(x: 0, y: 0, width: width - 16, height: contentHeight))
        scroll.documentView = document
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.frame = document.bounds
        document.addSubview(stack)
        for row in rows {
            row.widthAnchor.constraint(equalToConstant: width - 16).isActive = true
        }
        let controller = NSViewController()
        controller.view = container
        popover.contentViewController = controller

        activePopover = popover
        highlightChip(sender)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }

    @objc func chooseSymbolAction(_ sender: NSButton) {
        guard SymbolActionKind.allCases.indices.contains(sender.tag) else { return }
        let action = SymbolActionKind.allCases[sender.tag]
        activePopover?.performClose(nil)
        activePopover = nil
        HoverButton.setTipsSuppressed(false)
        highlightChip(nil)
        if action.needsText {
            guard let typed = promptThemedText(title: "Text to type",
                                               message: "This symbol pastes this text wherever the cursor is.",
                                               placeholder: "Text to paste"),
                  !typed.isEmpty else { return }
            symbolDraftText = typed
        }
        if action.needsAppPath, symbolDraftAppPath == nil {
            symbolDraftAction = action
            // The popover row is gone now; anchor to the picker button that
            // stays on the page (same reason the edge submenu uses its chip).
            showSymbolAppMenu(symbolDraftActionButton ?? sender)
            return
        }
        symbolDraftAction = action
        showSymbolsPage()
    }

    // MARK: App payload picker

    @objc func showSymbolAppMenu(_ sender: NSButton) {
        let selected = symbolDraftAppPath.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for app in installedApplications() {
            let item = NSMenuItem(title: app.name,
                                  action: #selector(chooseSymbolApplication(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = app.url.path
            item.image = NSWorkspace.shared.icon(forFile: app.url.path)
            item.state = URL(fileURLWithPath: app.url.path).standardizedFileURL.path == selected ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let other = NSMenuItem(title: "Choose Other…",
                               action: #selector(chooseSymbolApplicationOther(_:)),
                               keyEquivalent: "")
        other.target = self
        menu.addItem(other)

        activePopover?.performClose(nil)
        guard let anchor = sender.superview else { return }
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 8, y: anchor.bounds.height + 6),
                   in: anchor)
    }

    @objc func chooseSymbolApplication(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        symbolDraftAppPath = path
        showSymbolsPage()
    }

    @objc func chooseSymbolApplicationOther(_ sender: NSMenuItem) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsOtherFileTypes = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose App"
        panel.message = "Choose the app this symbol should open."
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url else { return }
        symbolDraftAppPath = url.path
        Log.lifecycle("Symbol opens \(url.path)")
        showSymbolsPage()
    }
}
