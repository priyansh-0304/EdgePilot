import AppKit
import QuartzCore

extension AppDelegate {
    // Palette-styled pill controls replacing default gray bezels: same
    // sizing and menu behaviour as the system controls, drawn from Ink so
    // they sit inside the cards instead of on top of them.
    func pillButton(title: String, action: Selector, accent: Bool = false) -> NSButton {
        let button = HoverButton(title: title, target: self, action: action)
        button.isBordered = false
        button.wantsLayer = true
        button.font = Ink.type(11.5, .semibold)
        button.contentTintColor = accent ? Ink.onAccent : Ink.primary
        button.alignment = .center
        button.layer?.backgroundColor = (accent ? Ink.fill : Ink.raised).cgColor
        button.layer?.cornerRadius = 8
        button.layer?.cornerCurve = .continuous
        button.layer?.borderWidth = 1
        button.layer?.borderColor = Ink.stroke.cgColor
        // 28 pt is the macOS default control height; 26 was below it.
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let textWidth = (title as NSString).size(withAttributes: [.font: button.font!]).width
        button.widthAnchor.constraint(equalToConstant: ceil(textWidth) + 24).isActive = true
        return button
    }

    /// Borderless text action with a real hit region: the label alone was a
    /// few points tall, well under the 28 pt macOS control size.
    func linkButton(title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.font = Ink.type(11.5, .semibold)
        button.contentTintColor = Ink.accent
        button.focusRingType = .exterior
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let textWidth = (title as NSString).size(withAttributes: [.font: button.font!]).width
        button.widthAnchor.constraint(equalToConstant: ceil(textWidth) + 20).isActive = true
        return button
    }

    func menuPillButton(title: String, width: CGFloat, action: Selector) -> NSButton {
        // Two trailing spaces keep a moderate gap before the chevron when
        // it hugs the title (neither touching nor at the pill's far edge).
        let button = HoverButton(title: title + "  ", target: self, action: action)
        button.isBordered = false
        button.wantsLayer = true
        button.font = Ink.type(11.5, .semibold)
        button.contentTintColor = Ink.primary
        button.alignment = .center
        button.layer?.backgroundColor = Ink.raised.cgColor
        button.layer?.cornerRadius = 8
        button.layer?.cornerCurve = .continuous
        button.layer?.borderWidth = 1
        button.layer?.borderColor = Ink.stroke.cgColor
        button.imagePosition = .imageTrailing
        button.imageHugsTitle = true
        button.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        button.widthAnchor.constraint(equalToConstant: width).isActive = true
        return button
    }

    /// Borderless chevron-only disclosure button for collapsible Settings
    /// sections: no pill, no title — just the arrow at the row's right end.
    func sectionChevronButton(expanded: Bool, action: Selector, label: String) -> NSButton {
        let button = NSButton(title: "", target: self, action: action)
        button.isBordered = false
        button.contentTintColor = Ink.muted
        button.image = NSImage(systemSymbolName: expanded ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    /// One form row with a title and detail on the left and a control on the
    /// right. Returns the row so callers can stack the next one.
    @discardableResult
    func addSettingsRow(to panel: NSView, after previous: NSView, name: String, detail: String, accessory: NSView, detailLabel: NSTextField? = nil) -> NSView {
        let copy = vertical([label(name, size: 12, color: Ink.primary, weight: .semibold),
                             detailLabel ?? label(detail, size: 11, color: Ink.muted)], spacing: 2)
        return addSettingsRow(to: panel, after: previous, content: copy, accessory: accessory)
    }

    @discardableResult
    func addSettingsRow(to panel: NSView, after previous: NSView, content: NSView, accessory: NSView) -> NSView {
        let row = NSView()
        let line = horizontal([content, spacer(), accessory], spacing: 14)
        add(line, to: row, constraints: [
            line.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            line.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
        add(row, to: panel, constraints: [
            row.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            row.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 10),
            row.heightAnchor.constraint(equalToConstant: 38)
        ])
        return row
    }

    func card(radius: CGFloat = 14) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = Ink.panel.cgColor
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.layer?.borderWidth = 1
        view.layer?.borderColor = Ink.stroke.cgColor
        // A little depth so cards sit on the page instead of blending in.
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = AppTheme.current.isDark ? 0.28 : 0.10
        view.layer?.shadowRadius = 7
        view.layer?.shadowOffset = CGSize(width: 0, height: 2)
        return view
    }

    func label(_ text: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = Ink.type(size, weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        // Tight tracking at display sizes is what makes headings read as
        // designed type rather than default UI text.
        if size >= 17, let font = field.font {
            field.attributedStringValue = NSAttributedString(
                string: text,
                attributes: [.font: font, .foregroundColor: color,
                             .kern: size >= 24 ? -0.8 : -0.3])
        }
        return field
    }

    /// Small uppercase section label above a group. Tracking and a 10 pt floor
    /// keep it legible; the old 8–9 pt versions fell below the macOS minimum.
    func eyebrow(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: Ink.type(11, .semibold),
            .foregroundColor: Ink.faint,
            .kern: 1.15
        ])
        return field
    }

    func symbol(_ name: String, color: NSColor, size: CGFloat) -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        view.image?.size = NSSize(width: size, height: size); view.contentTintColor = color; view.imageScaling = .scaleProportionallyDown
        view.widthAnchor.constraint(equalToConstant: max(18, size + 4)).isActive = true
        view.heightAnchor.constraint(equalToConstant: max(18, size + 4)).isActive = true
        return view
    }

    func vertical(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing; stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    func horizontal(_ views: [NSView], spacing: CGFloat = 0) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = spacing; stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    func spacer() -> NSView { let view = NSView(); view.setContentHuggingPriority(.defaultLow, for: .horizontal); return view }

    func add(_ view: NSView, to parent: NSView, constraints: [NSLayoutConstraint]) {
        parent.addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate(constraints)
    }
}
