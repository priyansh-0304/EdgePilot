import AppKit
import QuartzCore

extension AppDelegate {
    func showTrackpadPage() {
        clearContent()
        let title = label("Trackpad", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Click a side or corner to change its action.", size: 13, color: Ink.muted)
        let headerText = vertical([title, subtitle], spacing: 4)
        add(headerText, to: content, constraints: [
            headerText.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            headerText.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            headerText.topAnchor.constraint(equalTo: content.topAnchor, constant: 32)
        ])
        // A Save/Cancel session needs to say what it is writing to before the
        // person changes anything. The badge mirrors the bar under the
        // diagram, but sits at the top where the page identity is read.
        if let edit = currentEditBar() {
            let contextBadge = badge(edit.heading, tinted: true)
            contextBadge.setAccessibilityLabel(edit.heading)
            add(contextBadge, to: content, constraints: [
                contextBadge.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
                contextBadge.topAnchor.constraint(equalTo: headerText.topAnchor, constant: 5)
            ])
        }

        // The diagram is the editor. It stays centred and caps its width so
        // the trackpad reads as one object rather than a stretched panel.
        let map = makeTrackpadMap()
        // Fill the page when it is narrow, but stay at 700 pt on wide windows.
        // The fill priority must sit below NSLayoutPriorityWindowSizeStayPut
        // (500), otherwise the 700 pt cap below becomes a hard maximum window
        // width of 944 pt and full screen shows black bars on both sides.
        let mapWidth = map.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -68)
        mapWidth.priority = NSLayoutConstraint.Priority(499)
        add(map, to: content, constraints: [
            map.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            map.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 34),
            map.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -34),
            map.topAnchor.constraint(equalTo: headerText.bottomAnchor, constant: 12),
            map.heightAnchor.constraint(equalToConstant: 458),
            map.widthAnchor.constraint(lessThanOrEqualToConstant: 700),
            mapWidth
        ])

        // Status row right under the diagram, in the person's order:
        // current preset, practice toggle, loaded app controls. The preset
        // and app buttons are select-only popovers (no editing/creation
        // sessions start here); practice is never more than one click away.
        let practiceButton = pillButton(
            title: practiceModeEnabled ? "Exit practice mode" : "Practice mode",
            action: #selector(togglePracticeFromButton(_:)),
            accent: practiceModeEnabled)
        practiceButton.setAccessibilityLabel(practiceModeEnabled ? "Exit practice mode" : "Practice mode")
        let presetName = currentPresetName()
        let presetsButton = pillButton(title: "Preset: \(presetName)", action: #selector(showPresetMenu(_:)))
        presetsButton.setAccessibilityLabel("Preset \(presetName), choose preset")
        presetsButton.toolTip = "Choose a preset"
        trackpadPresetsButton = presetsButton
        // App choice on Trackpad is select-only (like Presets): it loads that
        // app's controls immediately. Creating/editing app controls starts
        // from the Apps page, which owns the Save/Cancel sessions.
        let sessionApp: (bundleIdentifier: String, name: String)? = switch editSession?.target {
        case .appProfile(let bundleIdentifier, let name, _): (bundleIdentifier, name)
        default: nil
        }
        let currentAppName = sessionApp?.name
            ?? activeProfileBundleIdentifier.flatMap { appProfiles[$0]?.applicationName } ?? "Default"
        let currentBundleIdentifier = sessionApp?.bundleIdentifier ?? activeProfileBundleIdentifier
        let appButton = pillButton(title: "App controls: \(currentAppName)", action: #selector(showAppPopover(_:)))
        appButton.setAccessibilityLabel("Choose app controls, \(currentAppName)")
        if let currentBundleIdentifier, gestureBlacklist.contains(currentBundleIdentifier) {
            appButton.toolTip = "Gestures are disabled in \(currentAppName) — these controls won't run while it's in front"
        } else {
            appButton.toolTip = "Choose which app's controls are loaded"
        }
        let practiceRow = horizontal([presetsButton, practiceButton, appButton], spacing: 8)
        // A gate is invisible until explained: say that practice is key-free
        // and that real swipes need the key, right under the diagram.
        let mapFooter: NSView
        if let key = activationKeyName {
            let note = label("Practice doesn't need the activation key (\(key)). Real swipes need it held.",
                             size: 11, color: Ink.faint)
            add(note, to: content, constraints: [
                note.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                note.topAnchor.constraint(equalTo: map.bottomAnchor, constant: 10)
            ])
            mapFooter = note
        } else {
            mapFooter = map
        }
        add(practiceRow, to: content, constraints: [
            practiceRow.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            practiceRow.topAnchor.constraint(equalTo: mapFooter.bottomAnchor, constant: 10)
        ])
        let belowMap: NSView
        if let edit = currentEditBar() {
            let saveButton = pillButton(title: edit.saveTitle, action: #selector(saveEditSession), accent: true)
            saveButton.setAccessibilityLabel(edit.saveTitle)
            let cancelButton = pillButton(title: "Cancel", action: #selector(cancelEditSession))
            cancelButton.setAccessibilityLabel("Cancel editing")
            let bar = horizontal([
                label(edit.heading, size: 11, color: Ink.muted, weight: .medium),
                saveButton, cancelButton
            ], spacing: 8)
            add(bar, to: content, constraints: [
                bar.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                bar.topAnchor.constraint(equalTo: practiceRow.bottomAnchor, constant: 12)
            ])
            belowMap = bar
        } else {
            belowMap = practiceRow
        }
        let belowMapSpacing: CGFloat = 10

        let toggles = makeToggleRow()
        add(toggles, to: content, constraints: [
            toggles.leadingAnchor.constraint(equalTo: map.leadingAnchor),
            toggles.trailingAnchor.constraint(equalTo: map.trailingAnchor),
            toggles.topAnchor.constraint(equalTo: belowMap.bottomAnchor, constant: belowMapSpacing),
            toggles.heightAnchor.constraint(equalToConstant: 70)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: toggles.bottomAnchor, constant: 20).isActive = true
    }

    /// One pad with all eight targets. Clicking a target opens its action list
    /// right at that spot, so the diagram is also the editor.
    func makeTrackpadMap() -> NSView {
        let panel = card(radius: 16)
        // Hover bubbles for diagram chips anchor to the surface inside
        // this panel and appear centred in the band under it, between
        // the surface border and this panel's bottom border.
        panel.identifier = NSUserInterfaceItemIdentifier("trackpadMapPanel")
        let cap = eyebrow("TRACKPAD")
        add(cap, to: panel, constraints: [
            cap.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18),
            cap.topAnchor.constraint(equalTo: panel.topAnchor, constant: 16)
        ])

        let surface = GradientSurface()
        surface.layer?.cornerRadius = 18
        surface.layer?.cornerCurve = .continuous
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = Ink.strokeStrong.cgColor
        add(surface, to: panel, constraints: [
            surface.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 28),
            surface.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -28),
            surface.topAnchor.constraint(equalTo: panel.topAnchor, constant: 46),
            // Bottom band inside the outer border, between the surface and
            // the panel edge: tall enough for a hover bubble to sit in.
            surface.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -58)
        ])

        // Live finger dots in practice mode; below the chips added next.
        let center = vertical([
            symbol("hand.tap.fill", color: Ink.faint, size: 18),
            label("Edges adjust · corners act", size: 10.5, color: Ink.faint, weight: .medium)
        ], spacing: 8)
        center.alignment = .centerX
        add(center, to: surface, constraints: [
            center.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            center.centerYAnchor.constraint(equalTo: surface.centerYAnchor)
        ])

        edgeButtons.removeAll()
        edgeWells.removeAll()
        edgePrimaryIcons.removeAll()
        edgePrimaryLabels.removeAll()
        edgeSecondaryIcons.removeAll()
        edgeSecondaryLabels.removeAll()
        edgeSecondaryIconSizes.removeAll()
        edgeRails.removeAll()
        cornerButtons.removeAll()
        cornerWells.removeAll()
        cornerIcons.removeAll()
        cornerIconSizes.removeAll()
        cornerLabels.removeAll()
        cornerTapLabels.removeAll()

        for edge in Edge.allCases {
            let button = mapChip()
            button.target = self
            button.action = #selector(editEdge(_:))
            button.identifier = NSUserInterfaceItemIdentifier(edge.rawValue)
            button.title = ""
            edgeButtons[edge] = button
            add(button, to: surface, constraints: [
                button.heightAnchor.constraint(equalToConstant: 72)
            ])

            // Three rows per chip, matching the corner tiles' language: an
            // accent icon well with the swipe action, a live rail, then the
            // Option/hold pairing behind a hairline. Everything stays visible,
            // so an edge reads without opening its popover.
            let well = NSView()
            well.wantsLayer = true
            well.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.14).cgColor
            well.layer?.cornerRadius = 6
            well.layer?.cornerCurve = .continuous
            well.translatesAutoresizingMaskIntoConstraints = false
            well.widthAnchor.constraint(equalToConstant: 20).isActive = true
            well.heightAnchor.constraint(equalToConstant: 20).isActive = true
            edgeWells[edge] = well

            let primaryIcon = NSImageView()
            primaryIcon.imageScaling = .scaleProportionallyDown
            primaryIcon.contentTintColor = Ink.accent
            primaryIcon.translatesAutoresizingMaskIntoConstraints = false
            primaryIcon.widthAnchor.constraint(equalToConstant: 12).isActive = true
            primaryIcon.heightAnchor.constraint(equalToConstant: 12).isActive = true
            edgePrimaryIcons[edge] = primaryIcon
            add(primaryIcon, to: well, constraints: [
                primaryIcon.centerXAnchor.constraint(equalTo: well.centerXAnchor),
                primaryIcon.centerYAnchor.constraint(equalTo: well.centerYAnchor)
            ])

            let primaryLabel = NSTextField(labelWithString: "")
            primaryLabel.font = Ink.type(12, .semibold)
            primaryLabel.textColor = Ink.primary
            primaryLabel.lineBreakMode = .byTruncatingTail
            edgePrimaryLabels[edge] = primaryLabel

            // The live rail: a level for continuous edges, steps for the app
            // switcher. It sits on the same baseline on every chip, so the
            // four edges line up even when one has nothing to fill.
            let rail = ChipRailView()
            rail.translatesAutoresizingMaskIntoConstraints = false
            edgeRails[edge] = rail

            let hairline = NSView()
            hairline.wantsLayer = true
            hairline.layer?.backgroundColor = Ink.stroke.withAlphaComponent(0.55).cgColor
            hairline.translatesAutoresizingMaskIntoConstraints = false

            // A one-character Option keycap replaces "Hold ·". The symbol
            // frees roughly 24 pt, enough for real names on the narrow side
            // chips without dropping the secondary action.
            let keycap = NSView()
            keycap.wantsLayer = true
            keycap.layer?.backgroundColor = Ink.inset.cgColor
            keycap.layer?.borderColor = Ink.stroke.cgColor
            keycap.layer?.borderWidth = 1
            keycap.layer?.cornerRadius = 4
            keycap.translatesAutoresizingMaskIntoConstraints = false
            keycap.widthAnchor.constraint(equalToConstant: 17).isActive = true
            keycap.heightAnchor.constraint(equalToConstant: 15).isActive = true
            let glyph = NSTextField(labelWithString: "⌥")
            glyph.font = Ink.type(9.5, .semibold)
            glyph.textColor = Ink.muted
            glyph.alignment = .center
            add(glyph, to: keycap, constraints: [
                glyph.centerXAnchor.constraint(equalTo: keycap.centerXAnchor),
                glyph.centerYAnchor.constraint(equalTo: keycap.centerYAnchor)
            ])

            let secondaryIcon = NSImageView()
            secondaryIcon.imageScaling = .scaleProportionallyDown
            secondaryIcon.contentTintColor = Ink.secondaryText
            secondaryIcon.translatesAutoresizingMaskIntoConstraints = false
            let secondaryWidth = secondaryIcon.widthAnchor.constraint(equalToConstant: 11)
            let secondaryHeight = secondaryIcon.heightAnchor.constraint(equalToConstant: 11)
            secondaryWidth.isActive = true
            secondaryHeight.isActive = true
            edgeSecondaryIcons[edge] = secondaryIcon
            edgeSecondaryIconSizes[edge] = (secondaryWidth, secondaryHeight)

            let secondaryLabel = NSTextField(labelWithString: "")
            secondaryLabel.font = Ink.type(10, .medium)
            secondaryLabel.textColor = Ink.secondaryText
            secondaryLabel.lineBreakMode = .byTruncatingTail
            edgeSecondaryLabels[edge] = secondaryLabel

            let foot = horizontal([keycap, secondaryIcon, secondaryLabel], spacing: 5)

            add(well, to: button, constraints: [
                well.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 10),
                well.topAnchor.constraint(equalTo: button.topAnchor, constant: 8)
            ])
            add(primaryLabel, to: button, constraints: [
                primaryLabel.leadingAnchor.constraint(equalTo: well.trailingAnchor, constant: 7),
                primaryLabel.centerYAnchor.constraint(equalTo: well.centerYAnchor),
                primaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: button.trailingAnchor, constant: -10)
            ])
            add(rail, to: button, constraints: [
                rail.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 10),
                rail.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -10),
                rail.topAnchor.constraint(equalTo: well.bottomAnchor, constant: 6),
                rail.heightAnchor.constraint(equalToConstant: 3)
            ])
            add(hairline, to: button, constraints: [
                hairline.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                hairline.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                hairline.topAnchor.constraint(equalTo: rail.bottomAnchor, constant: 6),
                hairline.heightAnchor.constraint(equalToConstant: 1)
            ])
            add(foot, to: button, constraints: [
                foot.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 10),
                foot.trailingAnchor.constraint(lessThanOrEqualTo: button.trailingAnchor, constant: -8),
                foot.topAnchor.constraint(equalTo: hairline.bottomAnchor, constant: 5)
            ])

            switch edge {
            case .top:
                NSLayoutConstraint.activate([
                    button.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
                    button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 12),
                    button.widthAnchor.constraint(equalToConstant: 210)
                ])
            case .bottom:
                NSLayoutConstraint.activate([
                    button.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
                    button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -12),
                    button.widthAnchor.constraint(equalToConstant: 210)
                ])
            case .left:
                // 168 pt (not 150) so full primary names like
                // "Screen brightness" fit instead of truncating.
                NSLayoutConstraint.activate([
                    button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12),
                    button.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
                    button.widthAnchor.constraint(equalToConstant: 168)
                ])
            case .right:
                NSLayoutConstraint.activate([
                    button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12),
                    button.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
                    button.widthAnchor.constraint(equalToConstant: 168)
                ])
            }
        }

        for corner in TrackpadCorner.allCases {
            let button = mapChip()
            button.target = self
            button.action = #selector(editCorner(_:))
            button.identifier = NSUserInterfaceItemIdentifier(corner.rawValue)
            button.title = ""
            cornerButtons[corner] = button
            // Same height as an edge chip so the top and bottom rows close on
            // the same lines; a little wider to give the label one line.
            add(button, to: surface, constraints: [
                button.widthAnchor.constraint(equalToConstant: 104),
                button.heightAnchor.constraint(equalToConstant: 72)
            ])

            // A plain image-above-title button re-centres its whole cell per
            // chip, so one- and two-line labels started at different heights.
            // Fixed icon and label rows keep every corner on the same grid,
            // and the accent well matches the edge chips' anatomy.
            let well = NSView()
            well.wantsLayer = true
            well.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.14).cgColor
            well.layer?.cornerRadius = 6
            well.layer?.cornerCurve = .continuous
            well.translatesAutoresizingMaskIntoConstraints = false
            well.widthAnchor.constraint(equalToConstant: 20).isActive = true
            well.heightAnchor.constraint(equalToConstant: 20).isActive = true
            cornerWells[corner] = well

            let icon = NSImageView()
            icon.imageScaling = .scaleProportionallyDown
            icon.contentTintColor = Ink.accent
            icon.translatesAutoresizingMaskIntoConstraints = false
            let iconWidth = icon.widthAnchor.constraint(equalToConstant: 12)
            let iconHeight = icon.heightAnchor.constraint(equalToConstant: 12)
            iconWidth.isActive = true
            iconHeight.isActive = true
            cornerIcons[corner] = icon
            cornerIconSizes[corner] = (iconWidth, iconHeight)
            add(icon, to: well, constraints: [
                icon.centerXAnchor.constraint(equalTo: well.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: well.centerYAnchor)
            ])

            // Two fixed rows under the well: the action name, then the tap
            // count in brackets as a quieter second line. Every corner is
            // exactly two lines, so the four chips share one rhythm and the
            // space under a one-word name is used instead of left empty.
            // A long app name truncates on its single line (the full name
            // stays in the tooltip) rather than wrapping to a third line.
            let title = NSTextField(labelWithString: "")
            title.font = Ink.type(12, .semibold)
            title.textColor = Ink.primary
            title.alignment = .center
            title.maximumNumberOfLines = 1
            title.lineBreakMode = .byTruncatingTail
            title.cell?.wraps = false
            title.cell?.usesSingleLineMode = true
            cornerLabels[corner] = title

            let taps = NSTextField(labelWithString: "")
            taps.font = Ink.type(10, .medium)
            taps.textColor = Ink.secondaryText
            taps.alignment = .center
            taps.maximumNumberOfLines = 1
            cornerTapLabels[corner] = taps

            add(well, to: button, constraints: [
                well.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                well.topAnchor.constraint(equalTo: button.topAnchor, constant: 8)
            ])
            add(title, to: button, constraints: [
                title.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                title.topAnchor.constraint(equalTo: well.bottomAnchor, constant: 6),
                title.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 6),
                title.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -6)
            ])
            add(taps, to: button, constraints: [
                taps.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                taps.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
                taps.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 6),
                taps.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -6)
            ])

            switch corner {
            case .northWest:
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12), button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 12)])
            case .northEast:
                NSLayoutConstraint.activate([button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12), button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 12)])
            case .southWest:
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12), button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -12)])
            case .southEast:
                NSLayoutConstraint.activate([button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12), button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -12)])
            }
        }
        // Live finger dots in practice mode, on top of the chips so edge
        // and corner positions stay visible where the chips sit.
        let overlay = ContactOverlayView()
        overlay.captionText = practiceCaptionText
        overlay.isHidden = !practiceModeEnabled || showingWelcome
        contactOverlay = overlay
        add(overlay, to: surface, constraints: [
            overlay.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: surface.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
        ])

        refreshTrackpad()
        return panel
    }

    func mapChip() -> NSButton {
        let button = HoverButton(title: "", target: nil, action: nil)
        button.firstClickActivatesOnly = true
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = Ink.chip.cgColor
        button.layer?.cornerRadius = 11
        button.layer?.cornerCurve = .continuous
        button.layer?.borderWidth = 1
        button.layer?.borderColor = Ink.stroke.cgColor
        button.contentTintColor = Ink.primary
        button.focusRingType = .exterior
        button.imageScaling = .scaleProportionallyDown
        return button
    }

    func refreshTrackpad() {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let smallConfig = NSImage.SymbolConfiguration(pointSize: 9, weight: .medium)
        for (edge, button) in edgeButtons {
            let action = assignments[edge] ?? .off
            let secondary = effectiveSecondary(for: edge)
            edgePrimaryIcons[edge]?.image = NSImage(systemSymbolName: action.symbol,
                                                   accessibilityDescription: action.rawValue)?
                .withSymbolConfiguration(config)
            edgePrimaryLabels[edge]?.stringValue = action.shortLabel
            edgePrimaryIcons[edge]?.contentTintColor = action == .off ? Ink.faint : Ink.accent
            edgeWells[edge]?.layer?.backgroundColor =
                (action == .off ? Ink.inset : Ink.accent.withAlphaComponent(0.14)).cgColor

            // Open App shows the chosen app's icon and name so the hold row
            // says which app will actually open.
            let appPath = edgeApplications[edge]
            let appName = appPath.map { Self.applicationName(for: $0) }
            let opensApp = secondary == .openApp && appName != nil
            if opensApp, let appPath {
                edgeSecondaryIcons[edge]?.image = NSWorkspace.shared.icon(forFile: appPath)
                edgeSecondaryIcons[edge]?.contentTintColor = nil
                // A real app icon carries its own artwork and reads smaller
                // than a monochrome glyph at the same size, so it gets a
                // little more room in the foot row.
                if let sizes = edgeSecondaryIconSizes[edge] {
                    sizes.0.constant = 16
                    sizes.1.constant = 16
                }
            } else {
                edgeSecondaryIcons[edge]?.image = NSImage(systemSymbolName: secondary.symbol,
                                                         accessibilityDescription: secondary.rawValue)?
                    .withSymbolConfiguration(smallConfig)
                edgeSecondaryIcons[edge]?.contentTintColor = Ink.secondaryText
                if let sizes = edgeSecondaryIconSizes[edge] {
                    sizes.0.constant = 11
                    sizes.1.constant = 11
                }
            }
            let holdName = opensApp ? (appName ?? "App") : secondary.shortLabel
            // The keycap already says "hold"; the row itself carries the
            // action name, so the secondary stays readable at a glance.
            edgeSecondaryLabels[edge]?.stringValue = holdName

            // The bubble spells the gesture out in full, symbol included,
            // so the secondary action is unambiguous without the diagram's
            // keycap row in view. An Off secondary has no hold action to
            // spell out, so the clause is dropped entirely.
            let holdSpoken = opensApp ? "Open \(appName ?? "app")" : secondary.rawValue
            button.toolTip = secondary == .off
                ? "\(edge.rawValue) — \(action.rawValue). Click to change."
                : "\(edge.rawValue) — \(action.rawValue). Hold ⌥ for \(holdSpoken). Click to change."
            button.setAccessibilityLabel("\(edge.rawValue), \(action.rawValue), hold for \(holdName)")
        }
        for (corner, button) in cornerButtons {
            let action = cornerAssignments[corner] ?? .off
            let appPath = cornerApplications[corner]
            let appName = appPath.map { Self.applicationName(for: $0) }
            let isApplication = action == .application && appName != nil
            if isApplication, let appPath {
                cornerIcons[corner]?.image = NSWorkspace.shared.icon(forFile: appPath)
                cornerIcons[corner]?.contentTintColor = nil
                // Fill the well and then some: app artwork already has its
                // own tile, and the glyph inside it is only part of the
                // tile, so it needs to overflow the well to read at a
                // comparable size to the symbol icons.
                if let sizes = cornerIconSizes[corner] {
                    sizes.0.constant = 26
                    sizes.1.constant = 26
                }
            } else {
                cornerIcons[corner]?.image = NSImage(systemSymbolName: action.symbol,
                                                     accessibilityDescription: action.title)?
                    .withSymbolConfiguration(config)
                cornerIcons[corner]?.contentTintColor = action == .off ? Ink.faint : Ink.accent
                if let sizes = cornerIconSizes[corner] {
                    sizes.0.constant = 12
                    sizes.1.constant = 12
                }
            }
            cornerWells[corner]?.layer?.backgroundColor =
                (action == .off ? Ink.inset : Ink.accent.withAlphaComponent(0.14)).cgColor
            let required = cornerTapCounts[corner] ?? 2
            let baseLabel = isApplication ? (appName ?? action.mapLabel) : action.mapLabel
            cornerLabels[corner]?.stringValue = baseLabel
            cornerTapLabels[corner]?.stringValue = "(×\(required))"
            let spoken = isApplication ? "Open \(appName ?? "app")" : action.title
            let tapText = required == 1 ? "Single tap" : "Double tap"
            // Every corner uses this one format; for an app corner the
            // subject is the app's full name, spelled out even when the
            // chip label truncates it.
            let subject = isApplication ? (appName ?? "App") : action.title
            button.toolTip = cornerTapsEnabled
                ? "\(subject) — \(corner.rawValue) corner, \(tapText.lowercased()). Click to change."
                : "\(subject) — \(corner.rawValue) corner. Corner taps are off; click to change."
            button.setAccessibilityLabel("\(corner.rawValue), \(spoken)")
            button.setAccessibilityHelp(cornerTapsEnabled ? "" : "Corner taps are off")
            // Dim the whole corner when taps are disabled, but keep it
            // clickable: the action can still be edited while it is off.
            button.alphaValue = cornerTapsEnabled ? 1 : 0.55
        }
        refreshChipMeters()
        // Keep the status-row preset label honest after manual chip edits:
        // it always names the last selected scheme, never "Custom".
        if let button = trackpadPresetsButton {
            let newTitle = "Preset: \(currentPresetName())"
            button.title = newTitle
            button.setAccessibilityLabel("Preset \(currentPresetName()), choose preset")
            for constraint in button.constraints where constraint.firstAttribute == .width {
                button.removeConstraint(constraint)
            }
            if let font = button.font {
                let textWidth = (newTitle as NSString).size(withAttributes: [.font: font]).width
                button.widthAnchor.constraint(equalToConstant: ceil(textWidth) + 24).isActive = true
            }
        }
    }

    /// Live levels for the chip rails. Assignment changes, swipes and app
    /// switcher steps all call this, so the rail under a chip never shows a
    /// stale value or a half-drawn bar.
    func refreshChipMeters() {
        for (edge, rail) in edgeRails {
            switch assignments[edge] ?? .off {
            case .brightness:
                // Practice mode previews levels without touching the hardware;
                // the chip must show what the rehearsal is doing.
                rail.style = .meter(previewBrightness ?? currentBrightness)
            case .volume:
                rail.style = .meter(previewVolume ?? currentVolume)
            case .keyboard:
                rail.style = .meter(previewKeyboard ?? currentKeyboard)
            case .appSwitcher:
                // Steps taken in this session light the pips from the left;
                // the rail resets on lift. It stops at seven pips, which is
                // only the rail's shape — the system switcher shows the real
                // selection, so the rail never claims a total.
                let steps = appSwitcher.isActive ? min(7, abs(appSwitcher.netSteps)) : 0
                rail.style = .steps(steps)
            case .media, .undoRedo, .nextWindow, .previousWindow, .snippet, .emoji, .dictation, .off:
                rail.style = .meter(0)
            }
        }
    }
}
