import AppKit
import QuartzCore

extension AppDelegate {
    func makeThemedDialog(title: String, message: String) -> (panel: NSPanel, stack: NSStackView) {
        let width: CGFloat = 360
        let inset = themedDialogInset
        let panel = ThemedDialogPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 120),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.panel.cgColor
        root.layer?.cornerRadius = 16
        root.layer?.cornerCurve = .continuous
        // No outline: the dark card and its shadow are the whole frame, the
        // same way the shortcut sheet sits on the window.
        root.layer?.borderWidth = 0
        panel.contentView = root

        let titleLabel = label(title, size: 15, color: Ink.primary, weight: .semibold)
        let messageLabel = NSTextField(labelWithString: message)
        messageLabel.font = Ink.type(12.5)
        messageLabel.textColor = Ink.muted
        messageLabel.lineBreakMode = .byWordWrapping
        messageLabel.maximumNumberOfLines = 0
        messageLabel.preferredMaxLayoutWidth = width - inset * 2

        let stack = NSStackView(views: [titleLabel, messageLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset)
        ])
        return (panel, stack)
    }

    func fitThemedDialog(_ panel: NSPanel, stack: NSStackView) {
        panel.contentView?.layoutSubtreeIfNeeded()
        let height = max(130, stack.fittingSize.height + themedDialogInset * 2)
        // Centre on the visible page column, not the whole window: the
        // sidebar is not part of what the warning is about, and window-centre
        // left every dialog about half a sidebar too far left.
        let center: NSPoint
        if let page = content?.enclosingScrollView?.contentView {
            let mid = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
            center = window.convertPoint(toScreen: mid)
        } else {
            center = NSPoint(x: window.frame.midX, y: window.frame.midY)
        }
        panel.setFrame(NSRect(x: center.x - panel.frame.width / 2,
                              y: center.y - height / 2,
                              width: panel.frame.width, height: height), display: true)
    }

    @objc func themedDialogButton(_ sender: NSButton) {
        themedDialogResult = sender.tag == 1
        NSApp.stopModal(withCode: .cancel)
    }

    func runThemedDialog(_ panel: NSPanel) -> Bool {
        themedDialogResult = false
        themedDialogPanel = panel
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 36 || event.keyCode == 76 {
                self.themedDialogResult = true
                NSApp.stopModal(withCode: .cancel)
                return nil
            }
            if event.keyCode == 53 {
                self.themedDialogResult = false
                NSApp.stopModal(withCode: .cancel)
                return nil
            }
            return event
        }
        NSApp.runModal(for: panel)
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let parent = panel.sheetParent {
            parent.endSheet(panel)
        } else {
            panel.orderOut(nil)
        }
        themedDialogPanel = nil
        // A wallpaper change that arrived while the prompt was up was held
        // back so the dialog could keep one palette; catch up now.
        if wallpaperThemeEnabled {
            lastWallpaperThemeCheck = .distantPast
            refreshWallpaperTheme(force: true)
        }
        return themedDialogResult
    }

    /// Accent action inside themed dialogs. Uses the theme's accent (the same
    /// sage/forest as the Dark/Light picker) instead of the brighter fill,
    /// which read too luminous against the dark panel.
    func dialogAccentButton(title: String, action: Selector) -> NSButton {
        let button = pillButton(title: title, action: action)
        button.layer?.backgroundColor = Ink.accent.cgColor
        button.contentTintColor = Ink.onAccent
        return button
    }

    func showThemedMessage(title: String, message: String) {
        let (panel, stack) = makeThemedDialog(title: title, message: message)
        let ok = dialogAccentButton(title: "OK", action: #selector(themedDialogButton(_:)))
        ok.tag = 1
        let buttons = horizontal([spacer(), ok], spacing: 8)
        stack.addArrangedSubview(buttons)
        fitThemedDialog(panel, stack: stack)
        _ = runThemedDialog(panel)
    }

    func confirmThemed(title: String, message: String, confirmTitle: String) -> Bool {
        let (panel, stack) = makeThemedDialog(title: title, message: message)
        let cancel = pillButton(title: "Cancel", action: #selector(themedDialogButton(_:)))
        cancel.tag = 0
        let confirm = dialogAccentButton(title: confirmTitle, action: #selector(themedDialogButton(_:)))
        confirm.tag = 1
        let buttons = horizontal([spacer(), cancel, confirm], spacing: 8)
        stack.addArrangedSubview(buttons)
        fitThemedDialog(panel, stack: stack)
        return runThemedDialog(panel)
    }

    func promptThemedText(title: String, message: String, placeholder: String) -> String? {
        // Same sheet language as the shortcut recorder: a titled sheet with
        // its title bar hidden, a dark card, one inset field card, and the
        // actions along the bottom. No outline around the window.
        let width: CGFloat = 420
        let inset: CGFloat = 24
        let panel = ThemedDialogPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 220),
                                      styleMask: [.titled, .fullSizeContentView],
                                      backing: .buffered, defer: false)
        panel.title = title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = Ink.panel
        panel.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.panel.cgColor
        panel.contentView = root

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = Ink.type(17, .semibold)
        titleLabel.textColor = Ink.primary
        let hint = NSTextField(labelWithString: message)
        hint.font = Ink.type(11.5)
        hint.textColor = Ink.muted
        hint.lineBreakMode = .byWordWrapping
        hint.maximumNumberOfLines = 0
        hint.preferredMaxLayoutWidth = width - inset * 2

        // One inset card holds the field, like the Current/New card in the
        // shortcut sheet. The field itself is borderless and short enough for
        // the field editor to centre its text.
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = Ink.inset.cgColor
        card.layer?.cornerRadius = 10
        card.layer?.cornerCurve = .continuous
        card.layer?.borderWidth = 1
        card.layer?.borderColor = Ink.stroke.cgColor

        let field = NSTextField(frame: .zero)
        field.stringValue = ""
        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = Ink.type(13)
        field.textColor = Ink.primary
        field.focusRingType = .none
        field.isBezeled = false
        field.drawsBackground = false
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.font: Ink.type(13), .foregroundColor: Ink.faint])
        // Return inside the field submits via the field's own action; the
        // modal monitor covers Esc and buttons elsewhere.
        field.delegate = self
        field.target = self
        field.action = #selector(themedDialogButton(_:))
        field.tag = 1
        card.addSubview(field)
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 44),
            field.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            field.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            field.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ])

        let cancel = pillButton(title: "Cancel", action: #selector(themedDialogButton(_:)))
        cancel.tag = 0
        let save = dialogAccentButton(title: "Save", action: #selector(themedDialogButton(_:)))
        save.tag = 1
        let buttons = horizontal([spacer(), cancel, save], spacing: 8)

        let stack = NSStackView(views: [titleLabel, hint, card, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(4, after: titleLabel)
        stack.setCustomSpacing(14, after: hint)
        stack.setCustomSpacing(14, after: card)
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -20),
            card.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        root.layoutSubtreeIfNeeded()
        panel.setContentSize(NSSize(width: width,
                                    height: max(190, stack.fittingSize.height + 48)))

        window.beginSheet(panel)
        // Defer focus into the modal loop: becoming first responder before
        // runModal starts gets reset when the modal session begins.
        DispatchQueue.main.async { field.becomeFirstResponder() }
        let accepted = runThemedDialog(panel)
        guard accepted else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespaces)
    }

    // Accent border only while the prompt field is being edited; the
    // delegate callbacks carry the field itself (unlike the editing
    // notifications, whose object is the shared field editor).
    func controlTextDidBeginEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        field.superview?.layer?.borderColor = Ink.accent.cgColor
        field.superview?.layer?.borderWidth = 1.5
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        field.superview?.layer?.borderColor = Ink.strokeStrong.cgColor
        field.superview?.layer?.borderWidth = 1
    }
}
