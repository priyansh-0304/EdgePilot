import AppKit
import CoreGraphics
import QuartzCore

/// Header of the menu bar dropdown: the app name, a live line saying whether
/// edges are on (and which profile is active), and the input switch itself.
/// Custom views let the status menu feel like part of the app instead of a
/// plain list of commands; the menu's own system material supplies the
/// background and semantic label colours keep it native in both appearances.
final class StatusMenuTitleView: NSView {
    private let titleField = NSTextField(labelWithString: "EdgePilot")
    private let subtitleField = NSTextField(labelWithString: "")
    private let toggle = NSSwitch()
    var onToggle: ((Bool) -> Void)?

    /// Flipped so layout is written top-down, like the rest of the app.
    override var isFlipped: Bool { true }

    init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 58))
        titleField.font = .systemFont(ofSize: 15, weight: .semibold)
        // The dropdown is a system menu surface: its material can be light or
        // dark independently of the wallpaper palette, so use dynamic system
        // colours that follow the menu's actual appearance.
        titleField.textColor = .labelColor
        titleField.frame = NSRect(x: 14, y: 9, width: width - 76, height: 19)
        addSubview(titleField)

        subtitleField.font = .systemFont(ofSize: 11)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.frame = NSRect(x: 14, y: 29, width: width - 76, height: 15)
        addSubview(subtitleField)

        toggle.controlSize = .small
        toggle.setAccessibilityLabel("Turn edges on or off")
        toggle.target = self
        toggle.action = #selector(toggleChanged)
        toggle.frame = NSRect(x: width - 14 - 38, y: 14, width: 38, height: 22)
        addSubview(toggle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(active: Bool, practice: Bool, profile: String) {
        toggle.state = active ? .on : .off
        let state = practice ? "Practice" : (active ? "Edges on" : "Edges off")
        subtitleField.stringValue = "\(state) · \(profile)"
        subtitleField.textColor = practice ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func toggleChanged() {
        onToggle?(toggle.state == .on)
    }
}

/// One page shortcut in the status menu: a symbol above its name, with a
/// hover fill and an accent fill while that page is open.
final class StatusMenuTile: NSView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let page: String
    var onClick: (() -> Void)?
    var isOn = false { didSet { restyle() } }
    private var hovered = false { didSet { restyle() } }
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(page: String, symbol: String, width: CGFloat) {
        self.page = page
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 56))
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: page)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.frame = NSRect(x: (width - 18) / 2, y: 10, width: 18, height: 18)
        addSubview(iconView)

        nameField.stringValue = page
        nameField.font = .systemFont(ofSize: 10.5, weight: .medium)
        nameField.alignment = .center
        nameField.lineBreakMode = .byTruncatingTail
        nameField.frame = NSRect(x: 3, y: 33, width: width - 6, height: 14)
        addSubview(nameField)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(page)
        restyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClick?()
        enclosingMenuItem?.menu?.cancelTracking()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isOn || hovered else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                xRadius: 7, yRadius: 7)
        // Themed highlight (palette accent), stronger for the current page.
        Ink.accent.withAlphaComponent(isOn ? 0.28 : 0.18).setFill()
        path.fill()
    }

    private func restyle() {
        // Symbol and name share the accent tint when active or hovered;
        // otherwise the semantic label colours keep them legible on either
        // menu material.
        let highlighted = isOn || hovered
        iconView.contentTintColor = highlighted ? Ink.accent : .secondaryLabelColor
        nameField.textColor = highlighted ? Ink.accent : .labelColor
        needsDisplay = true
    }
}

/// The six page shortcuts, in two rows of three.
final class StatusMenuTilesView: NSView {
    var onSelect: ((String) -> Void)?
    private var tiles: [String: StatusMenuTile] = [:]

    override var isFlipped: Bool { true }

    init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 124))
        let specs: [(String, String)] = [
            ("Trackpad", "rectangle.split.2x2"),
            ("Apps", "square.stack.3d.up"),
            ("Gestures", "hand.tap"),
            ("Devices", "display"),
            ("Settings", "gearshape"),
            ("How to Use", "questionmark.circle")
        ]
        let side: CGFloat = 12
        let gap: CGFloat = 8
        let tileWidth = (width - side * 2 - gap * 2) / 3
        for (index, spec) in specs.enumerated() {
            let tile = StatusMenuTile(page: spec.0, symbol: spec.1, width: tileWidth)
            tile.frame = NSRect(x: side + CGFloat(index % 3) * (tileWidth + gap),
                                y: 4 + CGFloat(index / 3) * (56 + gap),
                                width: tileWidth, height: 56)
            tile.onClick = { [weak self] in self?.onSelect?(spec.0) }
            addSubview(tile)
            tiles[spec.0] = tile
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setSelectedPage(_ page: String) {
        for (name, tile) in tiles { tile.isOn = name == page }
    }
}

/// One text command in the status dropdown. These used to be system menu
/// items; the dropdown draws its own rows so the whole surface stays under
/// EdgePilot's control.
final class StatusMenuRow: NSView {
    private let titleField = NSTextField(labelWithString: "")
    private let shortcutField = NSTextField(labelWithString: "")
    private var hovered = false { didSet { needsDisplay = true } }
    private var trackingArea: NSTrackingArea?
    var onClick: (() -> Void)?

    var title: String {
        get { titleField.stringValue }
        set {
            titleField.stringValue = newValue
            setAccessibilityLabel(newValue)
        }
    }

    override var isFlipped: Bool { true }

    init(title: String, shortcut: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 288, height: 26))
        titleField.stringValue = title
        titleField.font = .systemFont(ofSize: 13)
        titleField.textColor = .labelColor
        titleField.frame = NSRect(x: 14, y: 5, width: 200, height: 16)
        addSubview(titleField)

        shortcutField.stringValue = shortcut
        shortcutField.font = .systemFont(ofSize: 13)
        shortcutField.textColor = .secondaryLabelColor
        shortcutField.alignment = .right
        shortcutField.frame = NSRect(x: 218, y: 5, width: 56, height: 16)
        addSubview(shortcutField)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard hovered else { return }
        Ink.accent.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1),
                     xRadius: 6, yRadius: 6).fill()
    }
}

/// Contents of the status dropdown: the same header and page tiles the
/// system menu used to host, plus text rows for the commands.
final class StatusDropdownView: NSView {
    let titleView: StatusMenuTitleView
    let tilesView: StatusMenuTilesView
    let practiceRow: StatusMenuRow
    var onTogglePractice: (() -> Void)?
    var onOpen: (() -> Void)?
    var onAbout: (() -> Void)?
    var onQuit: (() -> Void)?

    static let preferredWidth: CGFloat = 288

    override var isFlipped: Bool { true }

    init(titleView: StatusMenuTitleView, tilesView: StatusMenuTilesView) {
        self.titleView = titleView
        self.tilesView = tilesView
        practiceRow = StatusMenuRow(title: "Practice mode", shortcut: "")
        super.init(frame: NSRect(x: 0, y: 0, width: Self.preferredWidth, height: 319))

        let width = Self.preferredWidth
        titleView.frame = NSRect(x: 0, y: 0, width: width, height: 58)
        addSubview(titleView)
        addSeparator(at: 58)

        tilesView.frame = NSRect(x: 0, y: 67, width: width, height: 124)
        addSubview(tilesView)
        addSeparator(at: 191)

        let open = StatusMenuRow(title: "Open EdgePilot", shortcut: "")
        let about = StatusMenuRow(title: "About EdgePilot", shortcut: "")
        let quit = StatusMenuRow(title: "Quit EdgePilot", shortcut: "⌘Q")
        for (index, row) in [practiceRow, open, about].enumerated() {
            row.frame = NSRect(x: 0, y: 200 + CGFloat(index) * 26,
                               width: width, height: 26)
            addSubview(row)
        }
        addSeparator(at: 278)
        quit.frame = NSRect(x: 0, y: 287, width: width, height: 26)
        addSubview(quit)

        practiceRow.onClick = { [weak self] in self?.onTogglePractice?() }
        open.onClick = { [weak self] in self?.onOpen?() }
        about.onClick = { [weak self] in self?.onAbout?() }
        quit.onClick = { [weak self] in self?.onQuit?() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func addSeparator(at y: CGFloat) {
        let line = NSBox(frame: NSRect(x: 12, y: y, width: Self.preferredWidth - 24, height: 9))
        line.boxType = .separator
        addSubview(line)
    }
}

/// Borderless dropdown that stands in for the status menu. macOS 26 builds a
/// system menu's glass backdrop on the Space of the app's own window, so with
/// EdgePilot's window on another Space — which is what a full-screen app
/// means — the menu opened invisibly. A panel that joins all spaces, like the
/// HUDs, always draws on the Space the user is looking at.
final class StatusDropdownPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        // The dropdown draws its own shaped layer shadow (see the wrapper
        // in `makeStatusDropdown`); the system window shadow clips at the
        // frame edges within these margins and reads as a hard outline.
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The dropdown's material: the menu blur shaped as a rounded card with a
/// small beak on its top edge, so it reads like the edge/corner popovers.
final class StatusDropdownMaterial: NSVisualEffectView {
    static let beakHeight: CGFloat = 9
    static let beakHalfWidth: CGFloat = 7
    /// Transparent frame around the card, sized for the custom layer
    /// shadow's blur (the system window shadow clipped at the frame edges
    /// and read as square corners / a hard offset outline).
    static let shadowMargin = NSEdgeInsets(top: 24, left: 36, bottom: 36, right: 36)
    private let maskLayer = CAShapeLayer()

    /// Horizontal centre of the beak, in this view's coordinates. The show
    /// code sets it to the menu-bar icon so the beak points at the icon.
    var beakCenterX: CGFloat = 144 { didSet { needsLayout = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        maskLayer.fillColor = NSColor.black.cgColor
        layer?.mask = maskLayer
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Point the beak is drawn at, used as the transform origin so the panel
    /// grows out of the icon like an NSPopover.
    var beakOrigin: CGPoint { CGPoint(x: beakCenterX, y: bounds.height) }

    /// The card+beak shape in this view's coordinates. Used for the mask
    /// and for the wrapper layer's shadow path.
    func cardPath() -> CGPath {
        let radius: CGFloat = 12
        let bodyHeight = bounds.height - Self.beakHeight
        let half = Self.beakHalfWidth
        // Keep the beak clear of the rounded top corners.
        let x = min(max(beakCenterX, radius + half), bounds.width - radius - half)
        let path = CGMutablePath()
        path.addRoundedRect(in: CGRect(x: 0, y: 0, width: bounds.width, height: bodyHeight),
                            cornerWidth: radius, cornerHeight: radius)
        // The system popover's beak is a narrow spike with concave sides that
        // flow into the top edge and a rounded tip, not a plain triangle.
        path.move(to: CGPoint(x: x - half, y: bodyHeight))
        path.addCurve(to: CGPoint(x: x, y: bounds.height),
                      control1: CGPoint(x: x - half * 0.55, y: bodyHeight + Self.beakHeight * 0.15),
                      control2: CGPoint(x: x - half * 0.30, y: bounds.height))
        path.addCurve(to: CGPoint(x: x + half, y: bodyHeight),
                      control1: CGPoint(x: x + half * 0.30, y: bounds.height),
                      control2: CGPoint(x: x + half * 0.55, y: bodyHeight + Self.beakHeight * 0.15))
        path.closeSubpath()
        return path
    }

    override func layout() {
        super.layout()
        maskLayer.frame = bounds
        maskLayer.path = cardPath()
    }
}

/// Centred welcome-replay box at the foot of How to Use: highlights with
/// the palette accent on hover (tracking active in inactive apps too).
final class WelcomeBoxView: NSView {
    var onClick: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = Ink.accent.withAlphaComponent(0.18).cgColor
        layer?.borderColor = Ink.accent.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = Ink.inset.cgColor
        layer?.borderColor = Ink.stroke.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClick?()
    }
}
