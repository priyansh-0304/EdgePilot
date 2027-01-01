import AppKit
import UniformTypeIdentifiers

extension AppDelegate {
    // MARK: Page

    func showSymbolsPage() {
        clearContent()
        let title = label("Symbols", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Draw a shape in the middle of the trackpad to run an action.",
                             size: 13, color: Ink.muted)
        let trainingAllowed = SymbolCapturePolicy.allowsTrainingCapture(
            activationMode: activationGate.mode)
        let atCap = symbols.count >= SymbolsStore.maximumCount
        let headerText = vertical([title, subtitle], spacing: 4)
        let addButton = pillButton(title: "Add symbol", action: #selector(startAddSymbol(_:)),
                                   accent: true)
        addButton.setAccessibilityLabel("Add symbol")
        addButton.isEnabled = trainingAllowed && !atCap && symbolCapture == nil
            && !symbolConfigActive && !symbolPresetPickerActive
        addButton.alphaValue = addButton.isEnabled ? 1 : 0.45
        if atCap {
            addButton.toolTip = "You can save up to \(SymbolsStore.maximumCount) symbols"
        } else if !trainingAllowed {
            addButton.toolTip = SymbolCapturePolicy.alwaysNote
        }
        let headerRow = horizontal([headerText, spacer(), addButton], spacing: 12)
        add(headerRow, to: content, constraints: [
            headerRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            headerRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            headerRow.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        // Exactly one state fills the page below the header: the training
        // trackpad while capturing, the name/action config while adding or
        // editing, otherwise the gallery.
        let mainView: NSView
        if symbolCapture != nil {
            mainView = makeSymbolCaptureCard()
        } else if symbolConfigActive {
            mainView = makeSymbolDraftCard()
        } else if symbolPresetPickerActive {
            mainView = makeSymbolPresetPicker(trainingAllowed: trainingAllowed)
        } else {
            mainView = makeSymbolGallery(trainingAllowed: trainingAllowed, atCap: atCap)
        }
        add(mainView, to: content, constraints: [
            mainView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            mainView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            mainView.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 24)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: mainView.bottomAnchor, constant: 28).isActive = true
    }

    /// The most central training sample (least total distance to its
    /// siblings) plus the others as faint ghosts, for preview drawing.
    func symbolPreviewStrokes(_ samples: [SymbolStroke]) -> (main: [SymbolPoint], ghosts: [[SymbolPoint]]) {
        guard !samples.isEmpty else { return ([], []) }
        let prepared = samples.map { StrokeRecognizer.prepare($0.points) }
        var best = 0
        var bestCost = Double.infinity
        for i in samples.indices {
            var cost = 0.0
            for j in samples.indices where i != j {
                if let a = prepared[i], let b = prepared[j] {
                    cost += StrokeRecognizer.distance(a, b)
                }
            }
            if cost < bestCost {
                bestCost = cost
                best = i
            }
        }
        let ghosts = samples.enumerated().filter { $0.offset != best }.map { $0.element.points }
        return (samples[best].points, ghosts)
    }

    /// Gallery state: toolbar line plus two-column tiles (or the empty
    /// invitation card when nothing is saved yet).
    func makeSymbolGallery(trainingAllowed: Bool, atCap: Bool) -> NSView {
        if symbols.isEmpty {
            let empty = card(radius: 14)
            let icon = symbol("scribble.variable", color: Ink.accent, size: 26)
            let title = label("No symbols yet", size: 15, color: Ink.primary, weight: .semibold)
            let detail = label("Add one, then hold \(activationKeyName ?? "your activation key") and draw it three times on the trackpad.",
                               size: 11.5, color: Ink.muted)
            detail.maximumNumberOfLines = 0
            detail.lineBreakMode = .byWordWrapping
            let copy = vertical([title, detail], spacing: 4)
            let line = horizontal([icon, copy], spacing: 14)
            add(line, to: empty, constraints: [
                line.leadingAnchor.constraint(equalTo: empty.leadingAnchor, constant: 18),
                line.trailingAnchor.constraint(equalTo: empty.trailingAnchor, constant: -18),
                line.topAnchor.constraint(equalTo: empty.topAnchor, constant: 18),
                line.bottomAnchor.constraint(equalTo: empty.bottomAnchor, constant: -18)
            ])
            return empty
        }

        let container = NSView()
        let toolbarText: String
        if !trainingAllowed {
            toolbarText = SymbolCapturePolicy.alwaysNote
        } else if atCap {
            toolbarText = "\(symbols.count) of \(SymbolsStore.maximumCount) · delete one to add another"
        } else {
            toolbarText = "\(symbols.count) of \(SymbolsStore.maximumCount) · hold \(activationKeyName ?? "your activation key") to draw"
        }
        let toolbar = label(toolbarText, size: 11.5, color: Ink.faint)
        add(toolbar, to: container, constraints: [
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 2),
            toolbar.topAnchor.constraint(equalTo: container.topAnchor)
        ])

        var previous: NSView = toolbar
        for pairStart in stride(from: 0, to: symbols.count, by: 2) {
            let tiles: [NSView] = (pairStart..<min(pairStart + 2, symbols.count)).map { index in
                symbolTile(symbols[index], index: index, trainingAllowed: trainingAllowed)
            }
            let row = horizontal(tiles + (tiles.count == 1 ? [spacer()] : []), spacing: 16)
            row.distribution = .fillEqually
            add(row, to: container, constraints: [
                row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                row.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 14)
            ])
            previous = row
        }
        previous.bottomAnchor.constraint(equalTo: container.bottomAnchor).isActive = true
        return container
    }

    func symbolTile(_ saved: SavedSymbol, index: Int, trainingAllowed: Bool) -> NSView {
        let tile = card(radius: 14)

        // Flat inset box filling the tile width (no gradient: a square
        // "trackpad" gradient looked odd; this reads as a clean box).
        let surface = NSView()
        surface.wantsLayer = true
        surface.layer?.backgroundColor = Ink.inset.cgColor
        surface.layer?.cornerRadius = 12
        surface.layer?.cornerCurve = .continuous
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = Ink.strokeStrong.cgColor
        surface.layer?.masksToBounds = true
        let preview = StrokePreviewView()
        let previewStrokes = symbolPreviewStrokes(saved.samples)
        preview.strokePoints = previewStrokes.main
        preview.setAccessibilityLabel("\(saved.name) drawing")
        add(preview, to: surface, constraints: [
            preview.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 6),
            preview.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -6),
            preview.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6),
            preview.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -6)
        ])
        add(surface, to: tile, constraints: [
            surface.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 10),
            surface.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -10),
            surface.topAnchor.constraint(equalTo: tile.topAnchor, constant: 10),
            surface.heightAnchor.constraint(equalToConstant: 150)
        ])

        let name = label(saved.name, size: 14, color: Ink.primary, weight: .semibold)
        name.toolTip = saved.name
        let action = label(saved.actionLabel, size: 11.5, color: Ink.muted)
        action.toolTip = saved.actionLabel
        action.setAccessibilityLabel(saved.actionLabel)
        let copy = vertical([name, action], spacing: 2)
        add(copy, to: tile, constraints: [
            copy.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 16),
            copy.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -16),
            copy.topAnchor.constraint(equalTo: surface.bottomAnchor, constant: 10)
        ])

        let edit = NSButton(image: NSImage(systemSymbolName: "pencil",
                                           accessibilityDescription: "Edit \(saved.name)") ?? NSImage(),
                            target: self, action: #selector(editSymbol(_:)))
        edit.tag = index
        edit.isBordered = false
        edit.focusRingType = .exterior
        // Same highlighted pill surface as Retrain/Delete, pencil glyph kept.
        edit.wantsLayer = true
        edit.layer?.backgroundColor = Ink.raised.cgColor
        edit.layer?.cornerRadius = 8
        edit.layer?.cornerCurve = .continuous
        edit.layer?.borderWidth = 1
        edit.layer?.borderColor = Ink.stroke.cgColor
        edit.contentTintColor = Ink.primary
        edit.widthAnchor.constraint(equalToConstant: 36).isActive = true
        edit.heightAnchor.constraint(equalToConstant: 28).isActive = true
        edit.toolTip = "Change name or action — no need to redraw"
        edit.setAccessibilityLabel("Edit \(saved.name), change name or action")

        let retrain = pillButton(title: "Retrain", action: #selector(startRetrainSymbol(_:)))
        retrain.tag = index
        retrain.isEnabled = trainingAllowed
        retrain.alphaValue = retrain.isEnabled ? 1 : 0.45
        retrain.toolTip = trainingAllowed ? "Draw this symbol three times again"
            : SymbolCapturePolicy.alwaysNote
        retrain.setAccessibilityLabel("Retrain \(saved.name)")

        let delete = pillButton(title: "Delete", action: #selector(deleteSymbol(_:)))
        delete.tag = index
        // Same highlighted pill styling as Retrain, red label only.
        delete.contentTintColor = .systemRed
        delete.setAccessibilityLabel("Delete \(saved.name)")

        let buttons = horizontal([edit, spacer(), retrain, delete], spacing: 8)
        add(buttons, to: tile, constraints: [
            buttons.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 12),
            buttons.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -12),
            buttons.topAnchor.constraint(equalTo: copy.bottomAnchor, constant: 8),
            buttons.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -12)
        ])
        return tile
    }

    /// Add chooser: perfect preset shapes on top, Draw your own below.
    /// Presets need no capture, so they stay available under Always;
    /// Draw your own keeps the held-key training rules.
    func makeSymbolPresetPicker(trainingAllowed: Bool) -> NSView {
        let container = NSView()

        let shapesCard = card(radius: 14)
        let cap = eyebrow("START FROM A SHAPE")
        add(cap, to: shapesCard, constraints: [
            cap.leadingAnchor.constraint(equalTo: shapesCard.leadingAnchor, constant: 16),
            cap.topAnchor.constraint(equalTo: shapesCard.topAnchor, constant: 15)
        ])
        var previous: NSView = cap
        let presets = SymbolPresets.all
        for rowStart in stride(from: 0, to: presets.count, by: 4) {
            let tiles: [NSView] = (rowStart..<min(rowStart + 4, presets.count)).map { index in
                symbolPresetTile(presets[index], index: index)
            }
            let row = horizontal(tiles + (tiles.count < 4
                ? (0..<(4 - tiles.count)).map { _ in spacer() } : []), spacing: 12)
            row.distribution = .fillEqually
            add(row, to: shapesCard, constraints: [
                row.leadingAnchor.constraint(equalTo: shapesCard.leadingAnchor, constant: 16),
                row.trailingAnchor.constraint(equalTo: shapesCard.trailingAnchor, constant: -16),
                row.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 12)
            ])
            previous = row
        }
        let note = label("Perfect shapes — draw one the same way to trigger it. Lines and closed shapes work drawn in either direction.",
                         size: 11, color: Ink.faint)
        note.maximumNumberOfLines = 0
        note.lineBreakMode = .byWordWrapping
        symbolPresetNoteLabel = note
        add(note, to: shapesCard, constraints: [
            note.leadingAnchor.constraint(equalTo: shapesCard.leadingAnchor, constant: 16),
            note.trailingAnchor.constraint(lessThanOrEqualTo: shapesCard.trailingAnchor, constant: -16),
            note.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 12)
        ])
        previous = note
        let cancel = pillButton(title: "Cancel", action: #selector(cancelSymbolPresetPicker(_:)))
        cancel.setAccessibilityLabel("Cancel adding a symbol")
        add(cancel, to: shapesCard, constraints: [
            cancel.leadingAnchor.constraint(equalTo: shapesCard.leadingAnchor, constant: 16),
            cancel.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 12),
            cancel.bottomAnchor.constraint(equalTo: shapesCard.bottomAnchor, constant: -14)
        ])

        let customCard = card(radius: 14)
        let icon = symbol("scribble.variable", color: Ink.accent, size: 22)
        let customTitle = label("Draw your own", size: 14, color: Ink.primary, weight: .semibold)
        let customDetail = label("Hold \(activationKeyName ?? "your activation key"), draw any shape three times on the trackpad, then name it and pick an action.",
                                 size: 11.5, color: Ink.muted)
        customDetail.maximumNumberOfLines = 0
        customDetail.lineBreakMode = .byWordWrapping
        let customCopy = vertical([customTitle, customDetail], spacing: 3)
        let drawButton = pillButton(title: "Draw your own",
                                    action: #selector(drawYourOwnSymbol(_:)), accent: true)
        drawButton.isEnabled = trainingAllowed
        drawButton.alphaValue = drawButton.isEnabled ? 1 : 0.45
        drawButton.toolTip = trainingAllowed ? "Draw a shape three times to teach it"
            : SymbolCapturePolicy.alwaysNote
        drawButton.setAccessibilityLabel("Draw your own symbol")
        let customLine = horizontal([icon, customCopy, spacer(), drawButton], spacing: 14)
        add(customLine, to: customCard, constraints: [
            customLine.leadingAnchor.constraint(equalTo: customCard.leadingAnchor, constant: 16),
            customLine.trailingAnchor.constraint(equalTo: customCard.trailingAnchor, constant: -16),
            customLine.topAnchor.constraint(equalTo: customCard.topAnchor, constant: 16),
            customLine.bottomAnchor.constraint(equalTo: customCard.bottomAnchor, constant: -16)
        ])

        add(shapesCard, to: container, constraints: [
            shapesCard.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            shapesCard.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            shapesCard.topAnchor.constraint(equalTo: container.topAnchor)
        ])
        add(customCard, to: container, constraints: [
            customCard.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            customCard.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            customCard.topAnchor.constraint(equalTo: shapesCard.bottomAnchor, constant: 16),
            customCard.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    func symbolPresetTile(_ preset: SymbolPresets.Preset, index: Int) -> NSView {
        let tile = card(radius: 12)
        let surface = NSView()
        surface.wantsLayer = true
        surface.layer?.backgroundColor = Ink.inset.cgColor
        surface.layer?.cornerRadius = 10
        surface.layer?.cornerCurve = .continuous
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = Ink.strokeStrong.cgColor
        surface.layer?.masksToBounds = true
        let preview = StrokePreviewView()
        preview.strokePoints = preset.samples.first?.points ?? []
        preview.setAccessibilityLabel("\(preset.title) shape")
        add(preview, to: surface, constraints: [
            preview.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 6),
            preview.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -6),
            preview.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6),
            preview.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -6)
        ])
        add(surface, to: tile, constraints: [
            surface.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 10),
            surface.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -10),
            surface.topAnchor.constraint(equalTo: tile.topAnchor, constant: 10),
            surface.heightAnchor.constraint(equalToConstant: 96)
        ])
        let name = label(preset.title, size: 12.5, color: Ink.primary, weight: .semibold)
        name.alignment = .center
        name.toolTip = preset.title
        add(name, to: tile, constraints: [
            name.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 8),
            name.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -8),
            name.topAnchor.constraint(equalTo: surface.bottomAnchor, constant: 8),
            name.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -10)
        ])
        let button = NSButton(title: "", target: self, action: #selector(chooseSymbolPreset(_:)))
        button.tag = index
        button.isBordered = false
        button.focusRingType = .exterior
        button.setAccessibilityLabel("Use preset shape \(preset.title)")
        add(button, to: tile, constraints: [
            button.leadingAnchor.constraint(equalTo: tile.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: tile.trailingAnchor),
            button.topAnchor.constraint(equalTo: tile.topAnchor),
            button.bottomAnchor.constraint(equalTo: tile.bottomAnchor)
        ])
        return tile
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
            surface.widthAnchor.constraint(equalToConstant: 132).isActive = true
            surface.heightAnchor.constraint(equalToConstant: 132).isActive = true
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
        // Centre the attempt-slot row under the wide live pad; the pad
        // itself stays full-width via the explicit width constraint.
        previewStack.alignment = .centerX
        trackpadSurface.widthAnchor.constraint(equalTo: previewStack.widthAnchor).isActive = true
        add(previewStack, to: card, constraints: [
            previewStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            previewStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            previewStack.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 12),
            trackpadSurface.heightAnchor.constraint(equalToConstant: 320)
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
        let editing = symbolDraftEditID != nil
        let cap = eyebrow(editing ? "EDIT SYMBOL" : "NAME & ACTION")
        add(cap, to: card, constraints: [
            cap.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cap.topAnchor.constraint(equalTo: card.topAnchor, constant: 15)
        ])

        // The drawing this config belongs to, so name/action edits keep the
        // shape in view (add mode: the just-drawn samples).
        let previewSamples: [SymbolStroke]
        if let editID = symbolDraftEditID,
           let original = symbols.first(where: { $0.id == editID }) {
            previewSamples = original.samples
        } else {
            previewSamples = symbolDraftSamples
        }
        let previewStrokes = symbolPreviewStrokes(previewSamples)
        let preview = StrokePreviewView()
        preview.strokePoints = previewStrokes.main
        preview.wantsLayer = true
        preview.layer?.backgroundColor = Ink.inset.cgColor
        preview.layer?.cornerRadius = 8
        preview.layer?.cornerCurve = .continuous
        preview.layer?.borderWidth = 1
        preview.layer?.borderColor = Ink.stroke.cgColor
        preview.setAccessibilityLabel("Symbol drawing")
        preview.widthAnchor.constraint(equalToConstant: 92).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 92).isActive = true
        add(preview, to: card, constraints: [
            preview.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            preview.topAnchor.constraint(equalTo: cap.bottomAnchor, constant: 12)
        ])

        var previous: NSView = preview
        previous = addSettingsRow(to: card, after: previous, name: "Name",
                                  detail: "Shown when this symbol runs",
                                  accessory: symbolNameField())
        previous = addSettingsRow(to: card, after: previous, name: "Action",
                                  detail: "",
                                  accessory: symbolActionButton())
        if symbolDraftActionChosen, symbolDraftAction.isStep {
            let stepButtons: [NSButton] = SymbolStep.choices.enumerated().map { index, choice in
                let button = pillButton(title: "\(Int((choice * 100).rounded()))%",
                                        action: #selector(chooseSymbolStep(_:)))
                button.tag = index
                let selected = abs(symbolDraftStep - choice) < 0.001
                button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
                button.contentTintColor = selected ? Ink.onAccent : Ink.primary
                button.setAccessibilityLabel("Step \(Int((choice * 100).rounded())) percent")
                return button
            }
            previous = addSettingsRow(to: card, after: previous, name: "Step",
                                      detail: "How much each draw adjusts",
                                      accessory: horizontal(stepButtons, spacing: 6))
        }
        if symbolDraftActionChosen, symbolDraftAction.needsText {
            let isURL = symbolDraftAction == .openURL
            let textTitle: String
            if isURL {
                textTitle = (symbolDraftText?.isEmpty == false) ? "Change URL" : "Set URL…"
            } else {
                textTitle = (symbolDraftText?.isEmpty == false) ? "Text set" : "Text…"
            }
            let textButton = pillButton(title: textTitle,
                                        action: #selector(promptSymbolText(_:)))
            textButton.setAccessibilityLabel(isURL ? "Set URL this symbol opens"
                : "Set text this symbol types")
            previous = addSettingsRow(to: card, after: previous,
                                      name: isURL ? "URL" : "Text to type",
                                      detail: symbolDraftText
                                        ?? (isURL ? "No URL yet" : "No text yet"),
                                      accessory: textButton)
        }
        if symbolDraftActionChosen,
           symbolDraftAction.needsAppPath || symbolDraftAction == .openURL {
            let isURL = symbolDraftAction == .openURL
            let chosenName = symbolDraftAppPath.map { Self.applicationName(for: $0) }
            let appTitle = chosenName
                ?? (isURL ? "Default Browser" : "Choose App…")
            let appButton = pillButton(title: appTitle,
                                       action: #selector(showSymbolAppMenu(_:)))
            appButton.setAccessibilityLabel(isURL
                ? "Browser this symbol opens links in"
                : "Choose app this symbol opens")
            previous = addSettingsRow(to: card, after: previous,
                                      name: isURL ? "Browser" : "App",
                                      detail: symbolDraftAppPath
                                        ?? (isURL ? "Default browser" : "No app chosen"),
                                      accessory: appButton)
        }
        let save = pillButton(title: editing ? "Save changes" : "Save symbol",
                              action: #selector(saveSymbolDraft(_:)), accent: true)
        save.setAccessibilityLabel(editing ? "Save changes" : "Save symbol")
        let cancel = pillButton(title: "Cancel", action: #selector(cancelSymbolDraft(_:)))
        cancel.setAccessibilityLabel(editing ? "Discard changes" : "Discard this symbol")
        previous = addSettingsRow(to: card, after: previous, name: "",
                                  detail: "",
                                  accessory: horizontal([save, cancel], spacing: 8))
        previous.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8).isActive = true
        return card
    }

    func symbolNameField() -> NSView {
        // A borderless text field inside a container styled exactly like
        // the pill buttons (raised fill, stroke border, 8pt radius, 28pt
        // height), so the Name row matches the Action row pixel-for-pixel.
        // Styling the NSTextField itself (bezel/layer) fought its cell
        // drawing and produced the mismatched look.
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = Ink.raised.cgColor
        container.layer?.cornerRadius = 8
        container.layer?.cornerCurve = .continuous
        container.layer?.borderWidth = 1
        container.layer?.borderColor = Ink.stroke.cgColor
        container.layer?.masksToBounds = true
        container.widthAnchor.constraint(equalToConstant: 220).isActive = true
        container.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let field = NSTextField(frame: .zero)
        if let editID = symbolDraftEditID,
           let original = symbols.first(where: { $0.id == editID }) {
            field.stringValue = original.name
        } else {
            field.stringValue = symbolDraftSuggestedName ?? "Symbol \(symbols.count + 1)"
        }
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.textColor = Ink.primary
        field.alignment = .center
        field.font = Ink.type(12.5)
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel("Symbol name")
        symbolNameFieldRef = field

        add(field, to: container, constraints: [
            field.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            field.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            field.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    func symbolActionButton() -> NSButton {
        let title = symbolDraftActionChosen ? symbolDraftAction.title : "Choose Action…"
        let button = menuPillButton(title: title, width: 200,
                                    action: #selector(showSymbolActionPicker(_:)))
        button.setAccessibilityLabel("Action: \(title)")
        symbolDraftActionButton = button
        return button
    }

    // MARK: Add / retrain / delete

    @objc func startAddSymbol(_ sender: NSButton) {
        guard symbolCapture == nil, !symbolConfigActive else { return }
        symbolPresetPickerActive = true
        showSymbolsPage()
    }

    @objc func drawYourOwnSymbol(_ sender: NSButton) {
        symbolPresetPickerActive = false
        guard startSymbolCapture(mode: .add) else {
            showSymbolsPage()
            return
        }
        showSymbolsPage()
    }

    @objc func cancelSymbolPresetPicker(_ sender: NSButton) {
        symbolPresetPickerActive = false
        showSymbolsPage()
    }

    /// Picking a preset fills the config draft with generated perfect
    /// samples — no drawing, no capture. Rejected when too similar to a
    /// symbol that already exists (same rule as custom training).
    @objc func chooseSymbolPreset(_ sender: NSButton) {
        guard SymbolPresets.all.indices.contains(sender.tag) else { return }
        let preset = SymbolPresets.all[sender.tag]
        if let similar = SymbolPresets.tooSimilarName(samples: preset.samples, existing: symbols) {
            symbolPresetNoteLabel?.stringValue =
                "Too similar to \(similar) — that shape is already saved."
            symbolPresetNoteLabel?.textColor = .systemOrange
            Log.lifecycle("Preset \(preset.title) rejected: too similar to \(similar)")
            return
        }
        symbolPresetPickerActive = false
        symbolDraftSamples = preset.samples
        symbolDraftEditID = nil
        symbolDraftSuggestedName = preset.title
        symbolDraftAction = .volumeUp
        symbolDraftActionChosen = false
        symbolDraftStep = SymbolStep.step
        symbolDraftText = nil
        symbolDraftAppPath = nil
        showSymbolsPage()
    }

    @objc func startRetrainSymbol(_ sender: NSButton) {
        guard symbols.indices.contains(sender.tag) else { return }
        guard startSymbolCapture(mode: .retrain(symbols[sender.tag].id)) else { return }
        showSymbolsPage()
    }

    /// Opens the config card in edit mode: name/action/payload can change
    /// with no redraw. No capture is started, so this also works when the
    /// activation key is Always.
    @objc func editSymbol(_ sender: NSButton) {
        guard symbols.indices.contains(sender.tag), symbolCapture == nil else { return }
        let saved = symbols[sender.tag]
        symbolDraftEditID = saved.id
        symbolDraftSamples = []
        symbolDraftAction = saved.action
        symbolDraftActionChosen = true
        symbolDraftText = saved.actionText
        symbolDraftAppPath = saved.actionAppPath
        symbolDraftStep = saved.effectiveStep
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
        guard symbolDraftActionChosen else {
            inputStatus?.stringValue = "Choose an action for this symbol"
            return
        }
        if symbolDraftAction.needsText,
           (symbolDraftText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            inputStatus?.stringValue = symbolDraftAction == .openURL
                ? "Set a URL for this symbol first" : "Set the text for this symbol first"
            return
        }
        if symbolDraftAction.needsAppPath, symbolDraftAppPath == nil {
            inputStatus?.stringValue = "Choose an app for this symbol first"
            return
        }
        if let retrainID = symbolDraftEditID,
           let index = symbols.firstIndex(where: { $0.id == retrainID }) {
            symbols[index].name = name
            symbols[index].action = symbolDraftAction
            symbols[index].actionText = symbolDraftAction.needsText ? symbolDraftText : nil
            symbols[index].actionAppPath = (symbolDraftAction.needsAppPath
                || symbolDraftAction == .openURL) ? symbolDraftAppPath : nil
            symbols[index].stepPercent = symbolDraftAction.isStep ? symbolDraftStep : nil
            // Edit mode: samples stay exactly as they were — only the
            // name/action metadata above changed.
            Log.lifecycle("Edited symbol \(name) (\(symbolDraftAction.rawValue))")
        } else {
            let saved = SavedSymbol(name: name, action: symbolDraftAction,
                                    actionText: symbolDraftAction.needsText ? symbolDraftText : nil,
                                    actionAppPath: (symbolDraftAction.needsAppPath
                                        || symbolDraftAction == .openURL) ? symbolDraftAppPath : nil,
                                    stepPercent: symbolDraftAction.isStep ? symbolDraftStep : nil,
                                    samples: symbolDraftSamples)
            guard saved.isValid, symbols.count < SymbolsStore.maximumCount else { return }
            symbols.append(saved)
            Log.lifecycle("Saved symbol \(name) (\(symbolDraftAction.rawValue))")
        }
        persistSymbols()
        symbolDraftActionChosen = false
        symbolDraftSuggestedName = nil
        symbolDraftSamples = []
        symbolDraftEditID = nil
        symbolNameFieldRef = nil
        inputHUD.showMessage("Saved \(name)", symbolName: "checkmark.circle.fill")
        showSymbolsPage()
    }

    @objc func cancelSymbolDraft(_ sender: NSButton) {
        symbolDraftActionChosen = false
        symbolDraftSuggestedName = nil
        symbolDraftSamples = []
        symbolDraftEditID = nil
        symbolNameFieldRef = nil
        refreshSymbolArming()
        showSymbolsPage()
    }

    @objc func chooseSymbolStep(_ sender: NSButton) {
        guard SymbolStep.choices.indices.contains(sender.tag) else { return }
        symbolDraftStep = SymbolStep.choices[sender.tag]
        showSymbolsPage()
    }

    @objc func promptSymbolText(_ sender: NSButton) {
        let isURL = symbolDraftAction == .openURL
        guard let typed = promptThemedText(
            title: isURL ? "URL to Open" : "Text to type",
            message: isURL ? "This symbol opens this link in your browser."
                : "This symbol pastes this text wherever the cursor is.",
            placeholder: isURL ? "https://…" : "Text to paste"),
              !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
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
                                       selected: symbolDraftActionChosen && action == symbolDraftAction,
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
            let isURL = action == .openURL
            guard let typed = promptThemedText(
                title: isURL ? "URL to Open" : "Text to type",
                message: isURL ? "This symbol opens this link in your browser."
                    : "This symbol pastes this text wherever the cursor is.",
                placeholder: isURL ? "https://…" : "Text to paste"),
                  !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            symbolDraftText = typed
        }
        if action.needsAppPath, symbolDraftAppPath == nil {
            // Straight to the file panel; the action is only committed if
            // an app is actually chosen (see chooseSymbolApplicationOther).
            showSymbolAppMenu(symbolDraftActionButton ?? sender)
            return
        }
        symbolDraftAction = action
        symbolDraftActionChosen = true
        showSymbolsPage()
    }

    // MARK: App payload picker

    /// No dropdown: picking Open App goes straight to the file panel
    /// (the same panel "Choose Other…" opened), which is the single,
    /// familiar way to choose the app.
    @objc func showSymbolAppMenu(_ sender: NSButton) {
        chooseSymbolApplicationOther(sender)
    }

    @objc func chooseSymbolApplicationOther(_ sender: NSButton) {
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
        // Browser pick for Open URL keeps that action; app pick means Open App.
        symbolDraftAction = symbolDraftAction == .openURL ? .openURL : .openApp
        symbolDraftActionChosen = true
        symbolDraftAppPath = url.path
        Log.lifecycle("Symbol opens \(url.path)")
        showSymbolsPage()
    }
}
