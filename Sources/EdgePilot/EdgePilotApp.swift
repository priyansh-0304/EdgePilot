import AppKit
import CoreGraphics
import Darwin
import QuartzCore
import ServiceManagement
import UniformTypeIdentifiers

/// The control surface follows the person's choice instead of the system
/// appearance. The dark palette is green and lime; the light palette is
/// sage green on a pale green-grey base, so the two feel like siblings.
private enum AppTheme: String {
    case dark
    case light

    static var current: AppTheme {
        get { AppTheme(rawValue: UserDefaults.standard.string(forKey: "edgePilotTheme") ?? "") ?? .dark }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "edgePilotTheme") }
    }

    var appearance: NSAppearance.Name { self == .dark ? .darkAqua : .aqua }
    var isDark: Bool { self == .dark }
}

/// What the Theme picker is set to. Auto resolves to one of the two concrete
/// palettes from the desktop picture; the manual choices stay sticky.
private enum ThemeMode: String, CaseIterable {
    case auto
    case light
    case dark

    var title: String { rawValue.capitalized }
    var theme: AppTheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
enum Ink {
    /// Set while Auto is on and the desktop picture has been sampled. Every
    /// token below prefers it, so the whole control surface takes its colours
    /// from the wallpaper. Manual Light and Dark leave it nil and keep the
    /// fixed Sage palettes.
    static var wallpaper: WallpaperPalette?

    static var isDark: Bool { wallpaper?.isDark ?? AppTheme.current.isDark }

    static var background: NSColor { wallpaper?.background ?? color(0x121916, light: 0xE8EFE9) }
    static var sidebar: NSColor { wallpaper?.sidebar ?? color(0x192622, light: 0xF1F5EF) }
    static var panel: NSColor { wallpaper?.panel ?? color(0x1C2721, light: 0xFAFCF8) }
    static var raised: NSColor { wallpaper?.raised ?? color(0x202C25, light: 0xDFE9DF) }
    static var selected: NSColor { wallpaper?.selected ?? color(0x26372C, light: 0xD8E6D2) }
    static var hover: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.045)
    }
    static var stroke: NSColor { wallpaper?.stroke ?? color(0x35433A, light: 0xCBDDCB) }
    static var strokeStrong: NSColor { wallpaper?.strokeStrong ?? color(0x46584C, light: 0xA9C2A9) }
    static var muted: NSColor { wallpaper?.muted ?? color(0xA5B1A8, light: 0x5C6E60) }
    static var faint: NSColor { wallpaper?.faint ?? color(0x7D8A80, light: 0x8A9A8C) }
    /// Small secondary/tap text on chips: muted pulled halfway toward
    /// primary, so it stays readable on bright wallpapers where muted
    /// alone washes out (and gains the same contrast in dark mode).
    static var secondaryText: NSColor { muted.blended(withFraction: 0.5, of: primary) ?? muted }
    /// Symbol and focus accent: green in both fixed palettes.
    static var accent: NSColor { wallpaper?.accent ?? color(0x9ACA83, light: 0x3F7A4E) }
    /// Filled controls. Lime in the dark palette, sage green in light.
    static var fill: NSColor { wallpaper?.fill ?? color(0xD8F86A, light: 0x4C9459) }
    static var onFill: NSColor { wallpaper?.onFill ?? color(0x121916, light: 0x16240F) }
    /// Text on accent-filled selections: dark on the dark palette's sage,
    /// white on the light palette's deeper forest green.
    static var onAccent: NSColor { wallpaper?.onAccent ?? color(0x121916, light: 0xFFFFFF) }
    /// Primary text: warm white on dark, deep green-black on light.
    static var primary: NSColor { wallpaper?.primary ?? color(0xE5ECE7, light: 0x1E2B21) }
    static var surfaceTop: NSColor { wallpaper?.surfaceTop ?? color(0x202C25, light: 0xFCFEFA) }
    static var surfaceBottom: NSColor { wallpaper?.surfaceBottom ?? color(0x151E19, light: 0xDFE9DF) }
    static var hudCard: NSColor { wallpaper?.hudCard ?? color(0x1C2721, light: 0xFAFCF8) }
    static var hudText: NSColor { wallpaper?.hudText ?? color(0xE5ECE7, light: 0x1E2B21) }
    static var hudTrack: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.08)
    }
    static var hudStroke: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.10)
    }
    static var switchOff: NSColor { wallpaper?.switchOff ?? color(0x2A3830, light: 0xC9D6C6) }
    static var switchKnob: NSColor { wallpaper?.switchKnob ?? color(0xE5ECE7, light: 0xFFFFFF) }
    /// Small inset surfaces: the sidebar status block and neutral badges.
    static var inset: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.055) : NSColor(white: 0, alpha: 0.035)
    }
    static var badgeFill: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0, alpha: 0.05)
    }
    /// Clickable chips on the trackpad diagram.
    static var chip: NSColor { wallpaper?.chip ?? color(0x27352C, light: 0xD5E2D2) }
    /// Sidebar tint over the system material: the dark palette's green-black,
    /// or a pale sage lift in light.
    static var sidebarTint: NSColor {
        if let wallpaper { return wallpaper.sidebarTint }
        return isDark
            ? NSColor(srgbRed: 0x19 / 255, green: 0x26 / 255, blue: 0x22 / 255, alpha: 0.90)
            : NSColor(srgbRed: 0xF1 / 255, green: 0xF5 / 255, blue: 0xEF / 255, alpha: 0.80)
    }

    static func type(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        // Display sizes use semibold; label() adds tight tracking there.
        // UI/body sizes keep the requested weight.
        if size >= 24 { return .systemFont(ofSize: size, weight: .semibold) }
        return .systemFont(ofSize: size, weight: weight)
    }

    static func tracking(_ size: CGFloat) -> CGFloat {
        size < 11 ? 0.8 : 0.2
    }

    private static func color(_ dark: UInt32, light: UInt32) -> NSColor {
        let value = AppTheme.current.isDark ? dark : light
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255,
                       alpha: 1)
    }
}

/// Mission Control, App Exposé and Show Desktop are Dock commands. Asking the
/// Dock directly needs no Accessibility consent and keeps working after macOS
/// stopped launching the Mission Control app on its own.
private enum DockCommand {
    static func send(_ name: String) -> Bool {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW),
              let symbol = dlsym(handle, "CoreDockSendNotification") else { return false }
        typealias SendDockNotification = @convention(c) (CFString, Int32) -> Int32
        let send = unsafeBitCast(symbol, to: SendDockNotification.self)
        let result = send(name as CFString, 0)
        Log.input("Dock command \(name) returned \(result)")
        return result == 0
    }
}

private final class HUDCardView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        Ink.hudCard.setFill()
        card.fill()
        Ink.hudStroke.setStroke()
        card.lineWidth = 1
        card.stroke()
    }
}

/// Scroll-view documents are bottom-up unless flipped, which would open the
/// window at the end of a page.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Trackpad surface: a hairline-bordered plane with a slight top-to-bottom
/// falloff. It reads as a physical pad without imitating glass in the content
/// layer.
private final class GradientSurface: NSView {
    private let gradient = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.startPoint = CGPoint(x: 0.5, y: 1)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        applyTheme()
        layer?.addSublayer(gradient)
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func applyTheme() {
        gradient.colors = [Ink.surfaceTop.cgColor, Ink.surfaceBottom.cgColor]
    }

    override func layout() {
        super.layout()
        gradient.frame = bounds
        gradient.cornerRadius = layer?.cornerRadius ?? 0
    }
}

/// A switch drawn from the app palette. `NSSwitch` follows the Mac's system
/// accent, which would reintroduce blue in the green dark theme.
private final class ThemedSwitch: NSControl {
    private let trackLayer = CALayer()
    private let knobLayer = CALayer()

    var state: NSControl.StateValue = .off {
        didSet { restyle() }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: 38, height: 22) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func setup() {
        wantsLayer = true
        layer?.addSublayer(trackLayer)
        layer?.addSublayer(knobLayer)
        setAccessibilityRole(.checkBox)
        setAccessibilityValue(0)
        restyle()
    }

    override func layout() {
        super.layout()
        restyle()
    }

    private func restyle() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let on = state == .on
        let inset: CGFloat = 2
        let knobSize = bounds.height - inset * 2

        trackLayer.frame = bounds
        trackLayer.cornerRadius = bounds.height / 2
        trackLayer.backgroundColor = (on ? Ink.accent : Ink.switchOff).cgColor

        knobLayer.frame = CGRect(x: on ? bounds.width - knobSize - inset : inset,
                                 y: inset, width: knobSize, height: knobSize)
        knobLayer.cornerRadius = knobSize / 2
        knobLayer.backgroundColor = Ink.switchKnob.cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.18
        knobLayer.shadowRadius = 1.5
        knobLayer.shadowOffset = CGSize(width: 0, height: 0.5)
        setAccessibilityValue(on ? 1 : 0)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        state = state == .on ? .off : .on
        sendAction(action, to: target)
    }
}

/// Three-way palette picker: Auto, Light, Dark. `NSSegmentedControl` draws
/// its selected segment with the system accent, which leaves it grey against
/// the custom dark palette, so every state is drawn from `Ink` here.
private final class ThemePicker: NSControl {
    private let container = CALayer()
    private let highlight = CALayer()
    private var labels: [ThemeMode: NSTextField] = [:]

    var mode: ThemeMode = .dark { didSet { restyle() } }

    override var intrinsicContentSize: NSSize { NSSize(width: 168, height: 26) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func setup() {
        wantsLayer = true
        layer?.addSublayer(container)
        layer?.addSublayer(highlight)
        for mode in ThemeMode.allCases {
            let field = NSTextField(labelWithString: mode.title)
            field.font = Ink.type(11, .medium)
            field.alignment = .center
            // Frames are assigned in restyle(), after the picker has bounds.
            // Hiding until then keeps the labels from flashing at the origin
            // when the window is rebuilt during a theme switch.
            field.isHidden = true
            addSubview(field)
            labels[mode] = field
        }
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Theme")
        restyle()
    }

    override func layout() {
        super.layout()
        restyle()
    }

    /// The labels would otherwise consume the click before it reaches the
    /// control, so the picker is always its own hit target.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        return bounds.contains(local) ? self : nil
    }

    private func restyle() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        container.frame = bounds
        container.cornerRadius = 7
        container.backgroundColor = Ink.raised.cgColor
        container.borderWidth = 1
        container.borderColor = Ink.stroke.cgColor

        let count = CGFloat(ThemeMode.allCases.count)
        let segment = bounds.width / count
        if let index = ThemeMode.allCases.firstIndex(of: mode) {
            highlight.frame = CGRect(x: CGFloat(index) * segment, y: 0,
                                     width: segment, height: bounds.height)
        }
        highlight.cornerRadius = 7
        highlight.backgroundColor = Ink.accent.cgColor

        let labelHeight: CGFloat = 15
        let labelY = (bounds.height - labelHeight) / 2
        for (index, item) in ThemeMode.allCases.enumerated() {
            guard let field = labels[item] else { continue }
            field.frame = CGRect(x: CGFloat(index) * segment, y: labelY,
                                 width: segment, height: labelHeight)
            field.isHidden = false
            field.textColor = item == mode ? Ink.onAccent : Ink.muted
        }
        setAccessibilityValue(mode.rawValue)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let x = convert(event.locationInWindow, from: nil).x
        let segment = bounds.width / CGFloat(ThemeMode.allCases.count)
        let index = min(ThemeMode.allCases.count - 1,
                        max(0, Int(floor(x / max(1, segment)))))
        let picked = ThemeMode.allCases[index]
        guard picked != mode else { return }
        mode = picked
        sendAction(action, to: target)
    }
}

/// Sidebar row with a hover state. Borderless `NSButton` gives no feedback on
/// macOS otherwise, and the pointer needs somewhere to land before a click.
private final class SidebarButton: NSButton {
    var isSelected = false { didSet { if !suppressRestyle { restyle() } } }
    private var suppressRestyle = false
    private var hovered = false { didSet { restyle() } }
    private var trackingArea: NSTrackingArea?
    private var iconView: NSImageView?
    private var titleField: NSTextField?

    /// Icon + label laid out explicitly so every row's symbol sits in the
    /// same column instead of hugging the pill's edge (cell layout).
    func configure(symbolIcon: String, name: String) {
        let icon = NSImageView(image: NSImage(
            systemSymbolName: symbolIcon, accessibilityDescription: name) ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown
        icon.contentTintColor = Ink.muted
        addSubview(icon)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20)
        ])
        let title = NSTextField(labelWithString: name)
        title.font = Ink.type(13, .medium)
        title.textColor = Ink.muted
        title.translatesAutoresizingMaskIntoConstraints = false
        addSubview(title)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            title.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        iconView = icon
        titleField = title
        setAccessibilityLabel(name)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    /// Selection changes from navigation crossfade the pill instead of
    /// snapping; direct state changes (initial layout, hover) stay instant.
    func setSelected(_ selected: Bool, animated: Bool) {
        guard isSelected != selected else { return }
        suppressRestyle = true
        isSelected = selected
        suppressRestyle = false
        restyle(animated: animated)
    }

    private func restyle(animated: Bool = false) {
        let tint = isSelected ? Ink.accent : (hovered ? Ink.primary : Ink.muted)
        let background = isSelected
            ? Ink.selected.cgColor
            : (hovered ? Ink.hover.cgColor : NSColor.clear.cgColor)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion {
            let oldBackground = layer?.backgroundColor
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().contentTintColor = tint
                iconView?.animator().contentTintColor = tint
                titleField?.animator().textColor = tint
                layer?.backgroundColor = background
            })
            // Explicit presentation animation for the pill itself; the group
            // above handles the tint and label colours.
            if let oldBackground {
                let backgroundAnimation = CABasicAnimation(keyPath: "backgroundColor")
                backgroundAnimation.fromValue = oldBackground
                backgroundAnimation.toValue = background
                backgroundAnimation.duration = 0.3
                backgroundAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer?.add(backgroundAnimation, forKey: "edgePilotSelection")
            }
        } else {
            contentTintColor = tint
            iconView?.contentTintColor = tint
            titleField?.textColor = tint
            layer?.backgroundColor = background
        }
    }
}

/// Header of the menu bar dropdown: the app name, a live line saying whether
/// edges are on (and which profile is active), and the input switch itself.
/// Custom views let the status menu feel like part of the app instead of a
/// plain list of commands; the menu's own system material supplies the
/// background and semantic label colours keep it native in both appearances.
private final class StatusMenuTitleView: NSView {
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
private final class StatusMenuTile: NSView {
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
private final class StatusMenuTilesView: NSView {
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
private final class StatusMenuRow: NSView {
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
private final class StatusDropdownView: NSView {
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
private final class StatusDropdownPanel: NSPanel {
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
private final class StatusDropdownMaterial: NSVisualEffectView {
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
private final class WelcomeBoxView: NSView {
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

private enum Edge: String, CaseIterable {
    case left = "Left edge", top = "Top edge", right = "Right edge", bottom = "Bottom edge"
    var symbol: String {
        switch self {
        case .left: "sun.max.fill"
        case .top: "light.max"
        case .right: "speaker.wave.2.fill"
        case .bottom: "waveform"
        }
    }
}

private enum EdgeAction: String, CaseIterable {
    case brightness = "Screen brightness", keyboard = "Keyboard light", volume = "System volume"
    case media = "Media scrub"
    case nextWindow = "Next Window"
    case previousWindow = "Previous Window"
    case snippet = "Paste Snippet"
    case emoji = "Emoji Picker"
    case dictation = "Dictation"
    case appSwitcher = "App switcher"
    case off = "Off"

    /// Some actions only make sense with a horizontal swipe; app switching
    /// is offered on the top and bottom edges only. The one-shot actions
    /// below are secondary-only: with no continuous adjustment to slide,
    /// they belong to Option/hold input, not the primary slot.
    func isAvailable(on edge: Edge) -> Bool {
        guard !isSecondaryOnly else { return false }
        return self != .appSwitcher || edge == .top || edge == .bottom
    }

    /// One-shot actions fired once per touch; offered only as secondary
    /// (Option/hold) actions. Cases stay in the enum so saved presets and
    /// assignments still decode; load-time migration moves them over.
    var isSecondaryOnly: Bool {
        switch self {
        case .nextWindow, .previousWindow, .snippet, .emoji, .dictation:
            true
        default:
            false
        }
    }

    /// The secondary action this primary maps to during load migration.
    var secondaryEquivalent: SecondaryEdgeAction? {
        switch self {
        case .nextWindow: .nextWindow
        case .previousWindow: .previousWindow
        case .snippet: .pasteSnippet
        case .emoji: .emojiPicker
        case .dictation: .dictation
        default: nil
        }
    }

    /// One-shot actions fire once when the swipe claims the edge, then stay
    /// latched until the finger lifts (a swipe would otherwise re-trigger
    /// on every delta frame).
    var isDiscrete: Bool {
        switch self {
        case .nextWindow, .previousWindow,
             .snippet, .emoji, .dictation:
            true
        case .brightness, .keyboard, .volume, .media, .appSwitcher, .off:
            false
        }
    }
    var symbol: String {
        switch self {
        case .brightness: "sun.max.fill"
        case .keyboard: "light.max"
        case .volume: "speaker.wave.2.fill"
        case .media: "waveform"
        case .nextWindow: "arrow.right.square.fill"
        case .previousWindow: "arrow.left.square.fill"
        case .snippet: "doc.on.clipboard.fill"
        case .emoji: "face.smiling.fill"
        case .dictation: "mic.fill"
        case .appSwitcher: "rectangle.2.swap"
        case .off: "minus"
        }
    }
    /// Chips show the full action name — abbreviations like "Next Win"
    /// read as unclear; the label truncates itself if the chip is narrow.
    var shortLabel: String { rawValue }
}

/// What Option-held (or held-still) edge input does instead of the primary
/// continuous action. Chosen per edge from the edge popover's Secondary
/// section; unset edges fall back to the primary action's natural pairing.
private enum SecondaryEdgeAction: String, CaseIterable {
    case off = "Off"
    case mute = "Mute / Unmute"
    case darkMode = "Toggle Dark Mode"
    case keyboardToggle = "Keyboard Light On/Off"
    case playPause = "Play / Pause"
    case switchOutput = "Switch Audio Output"
    case openApp = "Open App"
    case snapLeft = "Snap Window Left"
    case snapRight = "Snap Window Right"
    case nextWindow = "Next Window"
    case previousWindow = "Previous Window"
    case pasteSnippet = "Paste Snippet"
    case emojiPicker = "Emoji Picker"
    case dictation = "Dictation"

    var symbol: String {
        switch self {
        case .off: "minus"
        case .mute: "speaker.slash.fill"
        case .darkMode: "moon.fill"
        case .keyboardToggle: "light.max"
        case .playPause: "playpause.fill"
        case .switchOutput: "speaker.wave.3.fill"
        case .openApp: "app"
        case .snapLeft: "rectangle.lefthalf.inset.filled"
        case .snapRight: "rectangle.righthalf.inset.filled"
        case .nextWindow: "arrow.right.square.fill"
        case .previousWindow: "arrow.left.square.fill"
        case .pasteSnippet: "doc.on.clipboard.fill"
        case .emojiPicker: "face.smiling.fill"
        case .dictation: "mic.fill"
        }
    }

    /// Compact name for the trackpad chip's hold row.
    var shortLabel: String {
        switch self {
        case .off: "Off"
        case .mute: "Mute"
        case .darkMode: "Dark Mode"
        case .keyboardToggle: "Key Light"
        case .playPause: "Play/Pause"
        case .switchOutput: "Audio Out"
        case .openApp: "Open App"
        case .snapLeft: "Snap Left"
        case .snapRight: "Snap Right"
        // Full names on the chip's hold row, matching the primary labels.
        case .nextWindow: "Next Window"
        case .previousWindow: "Previous Window"
        case .pasteSnippet: "Paste Snippet"
        case .emojiPicker: "Emoji Picker"
        case .dictation: "Dictation"
        }
    }
}

private enum CornerAction: String, CaseIterable {
    case showDesktop = "Show Desktop"
    case calculator = "Calculator"
    case application = "Open app"
    case missionControl = "Mission Control"
    case appExpose = "App Exposé"
    case lockScreen = "Lock Screen"
    case screenshot = "Screenshot"
    case sleepDisplay = "Sleep display"
    case micMute = "Mute microphone"
    case volume = "Volume"
    case previousTrack = "Previous track"
    case nextTrack = "Next track"
    case playPause = "Play / pause"
    case tileLeft = "Tile Left"
    case tileRight = "Tile Right"
    case maximize = "Maximize"
    case restoreWindow = "Restore Window"
    case off = "Off"

    var symbol: String {
        switch self {
        case .showDesktop: "desktopcomputer"
        case .calculator: "plus.forwardslash.minus"
        case .application: "app"
        case .missionControl: "rectangle.3.group"
        case .appExpose: "rectangle.on.rectangle"
        case .lockScreen: "lock.fill"
        case .screenshot: "camera.viewfinder"
        case .sleepDisplay: "moon.zzz.fill"
        case .micMute: "mic.slash.fill"
        case .volume: "speaker.slash.fill"
        case .previousTrack: "backward.end.fill"
        case .nextTrack: "forward.end.fill"
        case .playPause: "playpause.fill"
        case .tileLeft: "rectangle.lefthalf.inset.filled"
        case .tileRight: "rectangle.righthalf.inset.filled"
        case .maximize: "arrow.up.left.and.arrow.down.right"
        case .restoreWindow: "arrow.down.right.and.arrow.up.left"
        case .off: "minus"
        }
    }

    /// Stored values stay stable for saved settings and app profiles. Only the
    /// displayed name changes: this action toggles output mute.
    var title: String { self == .volume ? "Mute / Unmute" : rawValue }

    /// Compact two-line name for the diagram chip.
    /// One line: the tap count gets its own line underneath on the chip, so
    /// names are written whole rather than broken across two lines.
    var mapLabel: String {
        switch self {
        case .showDesktop: "Show Desktop"
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .lockScreen: "Lock Screen"
        case .screenshot: "Screenshot"
        case .sleepDisplay: "Sleep display"
        case .micMute: "Mute mic"
        case .volume: "Mute / Unmute"
        case .previousTrack: "Previous track"
        case .nextTrack: "Next track"
        case .playPause: "Play / pause"
        case .tileLeft: "Tile Left"
        case .tileRight: "Tile Right"
        case .maximize: "Maximize"
        case .restoreWindow: "Restore"
        case .calculator, .application, .off: title
        }
    }

    /// The other half of the Next/Previous pair, when this is one of them.
    var trackSibling: CornerAction? {
        switch self {
        case .previousTrack: .nextTrack
        case .nextTrack: .previousTrack
        default: nil
        }
    }
}

/// Public-API fallback: watches pointer motion near display edges. This does not
/// read raw trackpad contacts, so it is intentionally opt-in and labeled clearly.
private final class PointerEdgeMonitor {
    var onDelta: ((Edge, Double) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var lastPoint: CGPoint?
    private var lastEdge: Edge?
    private var lastAlong: Double?

    static var hasListenEventAccess: Bool { CGPreflightListenEventAccess() }

    private static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<PointerEdgeMonitor>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = monitor.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged {
            monitor.handle(NSEvent.mouseLocation)
        }
        return Unmanaged.passUnretained(event)
    }

    func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
        guard let newTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                             options: .listenOnly, eventsOfInterest: CGEventMask(mask),
                                             callback: Self.callback,
                                             userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = newTap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: newTap, enable: true)
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil; source = nil; lastPoint = nil; lastEdge = nil; lastAlong = nil
    }

    private func handle(_ quartzPoint: CGPoint) {
        let point = quartzPoint
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -3, dy: -3).contains(point) }) else {
            lastPoint = nil; lastEdge = nil; return
        }
        let frame = screen.frame
        let distances: [(Edge, CGFloat)] = [(.left, point.x - frame.minX), (.right, frame.maxX - point.x),
                                            (.bottom, point.y - frame.minY), (.top, frame.maxY - point.y)]
        guard let nearest = distances.min(by: { $0.1 < $1.1 }), nearest.1 <= 24 else {
            lastPoint = nil; lastEdge = nil; return
        }
        let edge = nearest.0
        // Vertical edges are measured from the bottom so this matches the raw
        // touch path, which reports along = 1 - y. Without the inversion the
        // fallback adjusts volume and brightness the opposite way to a real swipe.
        let along = (edge == .left || edge == .right)
            ? 1 - (point.y - frame.minY) / max(frame.height, 1)
            : (point.x - frame.minX) / max(frame.width, 1)
        let value = min(1, max(0, Double(along)))
        lastPoint = point
        guard lastEdge == edge, let previousAlong = lastAlong else {
            lastEdge = edge
            lastAlong = value
            return
        }
        // Measure from the last applied point, not the last frame, so a very
        // slow drag adds up instead of being dropped below the step size.
        let delta = value - previousAlong
        guard abs(delta) >= 0.002 else { return }
        lastAlong = value
        onDelta?(edge, delta)
    }
}

/// Practice-mode contact dots over the trackpad diagram. Points are
/// normalized trackpad coordinates (0 at left/bottom, 1 at right/top),
/// matching NSView's bottom-up drawing directly. The system pointer is
/// deliberately left visible: it is the screen cursor, the dots are the
/// pad, and hiding it over the diagram made its position unknowable.
private final class ContactOverlayView: NSView {
    var points: [CGPoint] = []
    /// Set by the app delegate to echo the surface that enabled practice;
    /// the Esc hint appears only in a Practice mode session.
    var captionText = "Practice mode · live touch · Esc to exit" {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        if isHidden == false {
            let caption = captionText
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: Ink.muted
            ]
            let size = caption.size(withAttributes: attrs)
            // Just below the centred "Edges adjust · corners act" stack, so
            // the caption shares its centre line instead of colliding with
            // the top edge chip.
            caption.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: bounds.height / 2 - 40),
                         withAttributes: attrs)
        }
        for point in points {
            let center = CGPoint(x: point.x * bounds.width, y: point.y * bounds.height)
            let rect = CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)
            let path = NSBezierPath(ovalIn: rect)
            Ink.accent.withAlphaComponent(0.85).setFill()
            path.fill()
            NSColor.white.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }
}

/// Animated demo dot for the welcome hero: travels the trackpad surface
/// perimeter, pulsing at corners and edge midpoints as it passes.
private final class DemoOverlayView: NSView {
    var progress: Double = 0 {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func perimeterPoint(in rect: NSRect, at fraction: Double) -> CGPoint {
        // Clockwise from the top-left corner (draw coordinates are y-up).
        let perimeter = 2 * (rect.width + rect.height)
        var distance = (fraction.truncatingRemainder(dividingBy: 1) + 1)
            .truncatingRemainder(dividingBy: 1) * perimeter
        if distance < rect.width {
            return CGPoint(x: rect.minX + distance, y: rect.maxY)
        }
        distance -= rect.width
        if distance < rect.height {
            return CGPoint(x: rect.maxX, y: rect.maxY - distance)
        }
        distance -= rect.height
        if distance < rect.width {
            return CGPoint(x: rect.maxX - distance, y: rect.minY)
        }
        distance -= rect.width
        return CGPoint(x: rect.minX, y: rect.minY + distance)
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 30, dy: 30)
        let perimeter = 2 * (inset.width + inset.height)
        let cornerFraction = inset.width / perimeter
        let anchors = [0.0, cornerFraction, 0.5, 0.5 + cornerFraction]
        for anchor in anchors {
            let travelled = progress - anchor
            let wrapped = travelled - floor(travelled)
            guard wrapped < 0.06 else { continue }
            let center = perimeterPoint(in: inset, at: anchor)
            let phase = wrapped / 0.06
            let radius = 10 + phase * 30
            let ring = NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                   width: radius * 2, height: radius * 2))
            Ink.accent.withAlphaComponent(Double(1 - phase) * 0.7).setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
        let dot = perimeterPoint(in: inset, at: progress)
        let shadow = NSShadow()
        shadow.shadowColor = Ink.accent
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = .zero
        shadow.set()
        Ink.accent.setFill()
        let dotPath = NSBezierPath(ovalIn: CGRect(x: dot.x - 9, y: dot.y - 9, width: 18, height: 18))
        dotPath.fill()
        shadow.set()
        Ink.accent.setFill()
        NSColor.white.setStroke()
        dotPath.lineWidth = 2
        dotPath.stroke()
    }
}

/// The thin rail under an edge chip's primary row. Continuous actions fill it
/// like a level meter; App Switch fills evenly spaced steps from the left, so
/// a relative action never pretends to have an absolute position. Every step
/// keeps the same height and rhythm, which is what stops the row from reading
/// as a dashed/broken bar.
private final class ChipRailView: NSView {
    enum Style {
        case meter(Double)
        case steps(Int)
    }

    var style: Style = .meter(0) {
        didSet { needsDisplay = true }
    }

    private static let stepCount = 7

    /// The empty part of the rail needs to stay visible against the chip, so
    /// it is a touch stronger than the global inset fill.
    private var trackColor: NSColor {
        Ink.isDark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.08)
    }

    override func draw(_ dirtyRect: NSRect) {
        switch style {
        case .meter(let value):
            let track = NSBezierPath(roundedRect: bounds, xRadius: 1.5, yRadius: 1.5)
            trackColor.setFill()
            track.fill()
            let fraction = min(1, max(0, value))
            guard fraction > 0.004 else { return }
            let width = max(bounds.height, bounds.width * fraction)
            Ink.fill.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: bounds.height),
                         xRadius: 1.5, yRadius: 1.5).fill()
        case .steps(let lit):
            // Seven equal pips, always visible: at rest they read as a step
            // rail (not a level), and a live switcher session fills them from
            // the left one step at a time.
            let count = CGFloat(Self.stepCount)
            let gap: CGFloat = 3
            let width = max(1, (bounds.width - gap * (count - 1)) / count)
            let clamped = min(Self.stepCount, max(0, lit))
            for index in 0..<Self.stepCount {
                let rect = NSRect(x: CGFloat(index) * (width + gap), y: 0,
                                  width: width, height: bounds.height)
                (index < clamped ? Ink.fill : trackColor).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }
}

/// Borderless pill/chip button with a soft accent glow on hover.
private final class HoverButton: NSButton {
    // Shared hover bubble. The system tooltip never appeared on these
    // buttons even with the tracking-area order fixed, so the bubble is
    // drawn manually: one panel for every chip and pill, shown after a
    // short hover delay and hidden on exit or click.
    //
    // The system tooltip is suppressed outright: with a real mouse it
    // timed in alongside the manual bubble, and over the bottom chips
    // both one-line descriptions landed in the same band under the
    // trackpad and overlapped. The manual panel is now the only tooltip.
    //
    // Suppressing via the setter alone was not enough (still overlapped):
    // AppKit installs its tooltip tracking area by reading the `toolTip`
    // getter, so returning the bubble text there re-enabled the system
    // tooltip. The getter now returns nil; assignments are stored in
    // `bubbleText`, which `scheduleTip` reads directly.
    private var bubbleText: String?

    override var toolTip: String? {
        get { nil }
        set {
            bubbleText = newValue
            super.toolTip = nil
        }
    }

    /// Diagram chips set this: a click while EdgePilot is inactive only
    /// brings the window forward — it must not open the action popover
    /// (the next click, with the window already front, works normally).
    var firstClickActivatesOnly = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        firstClickActivatesOnly ? false : super.acceptsFirstMouse(for: event)
    }

    // Activation-landing suppression: when the window becomes key with
    // the cursor already over a chip, AppKit synthesizes mouseEntered
    // for that chip. That landing must not raise the description pill
    // either — only the first entered after activation is suppressed;
    // leaving and re-entering (or entering later) behaves normally.
    private static var landingSuppressionArmed = false
    private var enteredDuringLanding = false

    static func beginLandingSuppression() { landingSuppressionArmed = true }
    static func endLandingSuppression() { landingSuppressionArmed = false }

    private static var tipPanel: NSPanel?
    private static var tipLabel: NSTextField?
    private static var tipGeneration = 0

    private static func hideTipPanel() {
        tipGeneration += 1
        tipPanel?.orderOut(nil)
    }

    private func scheduleTip() {
        guard let text = bubbleText, !text.isEmpty, window != nil else { return }
        Self.tipGeneration += 1
        let token = Self.tipGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, Self.tipGeneration == token,
                  self.window != nil, self.bubbleText == text else { return }
            Self.showTipPanel(text, for: self)
        }
    }

    private static func showTipPanel(_ text: String, for button: HoverButton) {
        guard let window = button.window,
              let screen = window.screen ?? NSScreen.main else { return }
        if tipPanel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 36),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            // Above the main window's overlay lift (up to statusBar level),
            // so hover tips still draw over the main window on a Desktop
            // with a live-wallpaper overlay.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            let root = HUDCardView(frame: NSRect(x: 0, y: 0, width: 200, height: 36))
            root.autoresizingMask = [.width, .height]
            panel.contentView = root
            let label = NSTextField(labelWithString: "")
            label.font = Ink.type(15, .semibold)
            label.alignment = .center
            label.lineBreakMode = .byWordWrapping
            label.cell?.wraps = true
            label.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
                label.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
                label.centerYAnchor.constraint(equalTo: root.centerYAnchor)
            ])
            tipPanel = panel
            tipLabel = label
        }
        guard let tipPanel, let tipLabel else { return }
        tipLabel.stringValue = text
        tipLabel.font = Ink.type(15, .semibold)
        tipLabel.textColor = Ink.hudText
        tipPanel.contentView?.needsDisplay = true
        let attributes: [NSAttributedString.Key: Any] = [.font: Ink.type(15, .semibold)]
        let singleLine = (text as NSString).size(withAttributes: attributes)
        // Uniform minimum width: an edge whose secondary is Off has the
        // shortest bubble text (no hold clause), and its pill must not
        // come out narrower than the corner/edge bubbles around it. The
        // height stays single-line, so every bubble keeps the same
        // height and fits inside the bottom band.
        let size = NSSize(width: max(430, ceil(singleLine.width) + 24),
                          height: ceil(singleLine.height) + 16)
        // convert(to: nil) yields window coordinates, not screen ones;
        // convertToScreen puts the bubble directly under the chip instead
        // of offset by the window's origin.
        let buttonRect = window.convertToScreen(button.convert(button.bounds, to: nil))
        // Diagram chips bubble just under the inner surface, centred in
        // the band between the surface's bottom border and the outer
        // panel border. Other buttons (the pills below the panel) keep
        // the bubble under themselves.
        var surfaceRect: NSRect?
        var panelRect: NSRect?
        var ancestor: NSView? = button
        while let view = ancestor {
            if surfaceRect == nil, view is GradientSurface {
                surfaceRect = window.convertToScreen(view.convert(view.bounds, to: nil))
            }
            if view.identifier?.rawValue == "trackpadMapPanel" {
                panelRect = window.convertToScreen(view.convert(view.bounds, to: nil))
                break
            }
            ancestor = view.superview
        }
        let anchorRect = surfaceRect ?? panelRect ?? buttonRect
        let visible = screen.visibleFrame
        // Centre on the anchor using the panel's actual frame: AppKit can
        // grow/shrink it past the requested size (content minimums), which
        // shifts the bubble off-centre if the origin is computed from a
        // stale height. Freeze the size and recentre until the frame is
        // stable, so the final origin is computed from the final height.
        tipPanel.contentMinSize = size
        tipPanel.contentMaxSize = size
        tipPanel.setFrame(NSRect(origin: .zero, size: size), display: true)
        for _ in 0..<6 {
            var frame = tipPanel.frame
            frame.origin.x = min(max(anchorRect.midX - frame.width / 2, visible.minX + 6),
                                 max(visible.minX + 6, visible.maxX - frame.width - 6))
            // Diagram bubbles sit centred in the band between the inner
            // surface border and the outer panel border, equidistant from
            // both. The +0.5 centres between the drawn border lines (each
            // inset 0.5 pt inside its bounds), not the bounds edges.
            // Other buttons keep the bubble just under themselves.
            if let surfaceRect, let panelRect {
                frame.origin.y = (surfaceRect.minY + panelRect.minY) / 2 + 0.5 - frame.height / 2
            } else {
                var y = anchorRect.minY - frame.height - 7
                if y < visible.minY + 6 { y = anchorRect.maxY + 8 }
                frame.origin.y = y
            }
            tipPanel.setFrame(frame, display: true)
            if tipPanel.frame.size == frame.size, tipPanel.frame.origin == frame.origin { break }
        }
        tipPanel.orderFrontRegardless()
    }

    override func removeFromSuperview() {
        Self.hideTipPanel()
        super.removeFromSuperview()
    }

    override func mouseDown(with event: NSEvent) {
        Self.hideTipPanel()
        super.mouseDown(with: event)
    }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
        // Super runs last: it installs the tooltip (and cursor) tracking
        // areas. Clearing after it, as before, removed the tooltip's area
        // along with everything else, so chip tooltips never appeared.
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        if let layer {
            layer.borderColor = Ink.accent.cgColor
            layer.shadowColor = Ink.accent.cgColor
            layer.shadowOpacity = 0.35
            layer.shadowRadius = 10
            layer.shadowOffset = .zero
        }
        if Self.landingSuppressionArmed {
            Self.landingSuppressionArmed = false
            enteredDuringLanding = true
            return
        }
        scheduleTip()
    }

    override func mouseExited(with event: NSEvent) {
        enteredDuringLanding = false
        Self.hideTipPanel()
        guard let layer else { return }
        layer.shadowOpacity = 0
        layer.borderColor = (layer.borderWidth ?? 0) > 1.4 ? Ink.accent.cgColor : Ink.stroke.cgColor
    }
}

@MainActor
private final class LevelHUD {
    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var valueField: NSTextField?
    private var fillView: NSView?
    private var trackView: NSView?
    private var fillConstraint: NSLayoutConstraint?
    private var valueWidthConstraint: NSLayoutConstraint?
    private var hideTask: Task<Void, Never>?
    private var position: Edge = .left
    private var generation = 0
    private var heldEdges: Set<Edge> = []
    private var horizontal = false

    private static let verticalSize = NSSize(width: 66, height: 220)
    private static let horizontalSize = NSSize(width: 220, height: 66)

    func show(symbol: String, value: Double, position: Edge) {
        let normalized = min(1, max(0, value))
        present(symbol: symbol,
                valueText: "\(Int((normalized * 100).rounded()))%",
                fill: normalized, position: position)
    }

    // MARK: Symbol-only badge

    private var badgePanel: NSPanel?
    private var badgeIconView: NSImageView?
    private var badgeHideTask: Task<Void, Never>?
    private var badgeGeneration = 0

    /// Compact icon-only card for one-shot toggles (Dark Mode): a lone moon
    /// or sun confirms the flip without inventing a percentage.
    func showSymbol(_ symbol: String, position: Edge) {
        if badgePanel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 56, height: 56),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            let root = HUDCardView(frame: NSRect(origin: .zero, size: NSSize(width: 56, height: 56)))
            root.autoresizingMask = [.width, .height]
            root.wantsLayer = true
            panel.contentView = root
            let icon = NSImageView()
            icon.imageScaling = .scaleProportionallyDown
            icon.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 26),
                icon.heightAnchor.constraint(equalToConstant: 26)
            ])
            badgePanel = panel
            badgeIconView = icon
        }
        guard let badgePanel, let badgeIconView else { return }
        badgeGeneration += 1
        let token = badgeGeneration
        badgeIconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        badgeIconView.contentTintColor = Ink.accent
        let wasVisible = badgePanel.isVisible
        if let screen = Self.screenForCursor() {
            badgePanel.setFrameOrigin(Self.edgeOrigin(for: badgePanel.frame.size,
                                                     position: position, on: screen))
        }
        badgePanel.alphaValue = 1
        badgePanel.orderFrontRegardless()
        // Slide in from the edge with a soft spring + fade on fresh shows.
        // A repeat while the badge is still up (rapid re-toggles, e.g.
        // Dark Mode every half second) only swaps the icon in place:
        // restarting the spring re-offsets the badge every time, so the
        // second reaction visibly jumps out of its space.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
           let layer = badgePanel.contentView?.layer {
            layer.removeAnimation(forKey: "hudInTransform")
            layer.removeAnimation(forKey: "hudInOpacity")
            if wasVisible {
                // Repeat while visible: animations removed above, none
                // re-added — the badge stays exactly where it is.
            } else {
            let offsetX: CGFloat
            let offsetY: CGFloat
            switch position {
            case .left: offsetX = -8; offsetY = 0
            case .right: offsetX = 8; offsetY = 0
            case .top: offsetX = 0; offsetY = 8
            case .bottom: offsetX = 0; offsetY = -8
            }
            let spring = CASpringAnimation(keyPath: "transform")
            spring.fromValue = CATransform3DMakeTranslation(offsetX, offsetY, 0)
            spring.toValue = CATransform3DIdentity
            spring.damping = 28 // ≈0.8 damping ratio at stiffness 300, mass 1
            spring.stiffness = 300
            spring.mass = 1
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.18
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(spring, forKey: "hudInTransform")
            layer.add(fade, forKey: "hudInOpacity")
            }
        }
        badgeHideTask?.cancel()
        badgeHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, self.badgeGeneration == token, let badgePanel = self.badgePanel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                badgePanel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.badgeGeneration == token else { return }
                    self.badgePanel?.orderOut(nil)
                    self.badgePanel?.alphaValue = 1
                }
            })
        }
    }

    /// Same card with caller-supplied text, e.g. media position as time.
    func showText(symbol: String, valueText: String, fill: Double, position: Edge) {
        present(symbol: symbol, valueText: valueText,
                fill: min(1, max(0, fill)), position: position)
    }

    /// Where an edge card sits on a screen: centred on the edge it came from.
    private static func edgeOrigin(for size: NSSize, position: Edge, on screen: NSScreen) -> NSPoint {
        let visible = screen.visibleFrame
        let margin: CGFloat = 14
        switch position {
        case .left:
            return NSPoint(x: visible.minX + margin, y: visible.midY - size.height / 2)
        case .right:
            return NSPoint(x: visible.maxX - size.width - margin, y: visible.midY - size.height / 2)
        case .top:
            return NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - margin)
        case .bottom:
            return NSPoint(x: visible.midX - size.width / 2, y: visible.minY + margin)
        }
    }

    /// Scrub HUD with the target app's icon in place of the waveform symbol,
    /// so the meter says whose playback is moving (Spotify, Brave, …).
    func showScrub(valueText: String, fill: Double, position: Edge) {
        present(symbol: "waveform", valueText: valueText,
                fill: min(1, max(0, fill)), position: position,
                iconImage: MediaActions.scrubTargetIcon)
    }

    /// The screen the cursor is on, so the meter follows multi-monitor setups.
    private static func screenForCursor() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Shown when the system rejects the change, so a failed adjustment is not
    /// indistinguishable from no gesture at all.
    func showUnavailable(symbol: String, position: Edge) {
        present(symbol: symbol, valueText: "n/a", fill: 0, position: position)
    }

    func applyTheme() {
        iconView?.contentTintColor = Ink.accent
        valueField?.textColor = Ink.hudText
        fillView?.layer?.backgroundColor = Ink.fill.cgColor
        trackView?.layer?.backgroundColor = Ink.hudTrack.cgColor
        panel?.contentView?.needsDisplay = true
        badgeIconView?.contentTintColor = Ink.accent
    }

    private func present(symbol: String, valueText: String, fill normalized: Double, position: Edge, iconImage: NSImage? = nil) {
        let wantsHorizontal = position == .top || position == .bottom
        if panel == nil || horizontal != wantsHorizontal {
            build(horizontal: wantsHorizontal)
        }
        guard let panel, let iconView, let valueField, let fillView else { return }

        generation += 1
        self.position = position
        panel.alphaValue = 1

        iconView.image = iconImage
            ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        applyTheme()

        // Time text ("12:34 / 48:10") is far wider than a percentage. Size
        // the label to the text instead of truncating it; on the narrow
        // vertical card, stack position over duration on two lines.
        var displayText = valueText
        if !wantsHorizontal, valueText.contains(":") {
            let parts = valueText.components(separatedBy: " / ")
            if parts.count == 2 { displayText = parts[0] + "\n" + parts[1] }
        }
        valueField.stringValue = displayText
        valueField.maximumNumberOfLines = wantsHorizontal ? 1 : 2
        valueField.lineBreakMode = wantsHorizontal ? .byTruncatingTail : .byWordWrapping
        let font = valueField.font ?? .systemFont(ofSize: 15, weight: .semibold)
        let longestLine = displayText.components(separatedBy: "\n")
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let minimumWidth: CGFloat = wantsHorizontal ? 42 : 54
        let maximumWidth: CGFloat = wantsHorizontal ? 150 : 56
        valueWidthConstraint?.constant = min(maximumWidth, max(minimumWidth, longestLine + 6))

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fillConstraint?.isActive = false
        let constraint: NSLayoutConstraint
        if wantsHorizontal {
            constraint = fillView.widthAnchor.constraint(equalTo: fillView.superview!.widthAnchor,
                                                         multiplier: normalized)
        } else {
            constraint = fillView.heightAnchor.constraint(equalTo: fillView.superview!.heightAnchor,
                                                          multiplier: normalized)
        }
        constraint.isActive = true
        fillConstraint = constraint

        // The meter follows the edge it came from: sides sit at the vertical
        // centre of their screen edge, top and bottom sit at the horizontal
        // centre of theirs.
        if let screen = Self.screenForCursor() {
            panel.setFrameOrigin(Self.edgeOrigin(for: panel.frame.size,
                                                 position: position, on: screen))
        }
        panel.contentView?.needsDisplay = true
        // Fresh show: grow/fade in from 0.96. Repeat shows: the fill tweens
        // from its current presentation value (animator layout), so rapid
        // further swipes retarget smoothly instead of snapping.
        let wasVisible = panel.isVisible
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.contentView?.animator().layoutSubtreeIfNeeded()
        })
        if !wasVisible, !reduceMotion, let layer = panel.contentView?.layer {
            layer.removeAnimation(forKey: "hudIn")
            layer.removeAnimation(forKey: "hudInScale")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.12
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let scale = CABasicAnimation(keyPath: "transform")
            scale.fromValue = CATransform3DMakeScale(0.96, 0.96, 1)
            scale.toValue = CATransform3DIdentity
            scale.duration = 0.12
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "hudIn")
            layer.add(scale, forKey: "hudInScale")
        }

        if heldEdges.isEmpty {
            scheduleHide()
        } else {
            hideTask?.cancel()
            hideTask = nil
        }
    }

    /// A contact resting on an edge keeps its meter up. The hide countdown
    /// starts only after every held edge is released.
    func setHeld(_ edge: Edge, held: Bool) {
        if held { heldEdges.insert(edge) } else { heldEdges.remove(edge) }
        if held {
            hideTask?.cancel()
            hideTask = nil
        } else if heldEdges.isEmpty {
            scheduleHide()
        }
    }

    func releaseAll() {
        heldEdges.removeAll()
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            self.fadeOut(generation: self.generation)
        }
    }

    /// Slides the card off its own screen edge while fading, instead of
    /// vanishing between frames.
    private func fadeOut(generation token: Int) {
        guard let panel else { return }
        let distance = (horizontal ? panel.frame.height : panel.frame.width) + 24
        var target = panel.frame.origin
        switch position {
        case .left: target.x -= distance
        case .right: target.x += distance
        case .top: target.y += distance
        case .bottom: target.y -= distance
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(target)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }

    private func build(horizontal: Bool) {
        panel?.orderOut(nil)
        panel = nil
        iconView = nil
        valueField = nil
        fillView = nil
        trackView = nil
        fillConstraint = nil
        valueWidthConstraint = nil
        hideTask?.cancel()
        hideTask = nil

        let size = horizontal ? Self.horizontalSize : Self.verticalSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let root = HUDCardView(frame: NSRect(origin: .zero, size: size))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        panel.contentView = root

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)
        icon.contentTintColor = Ink.accent
        icon.imageScaling = .scaleProportionallyDown

        let value = NSTextField(labelWithString: "0%")
        value.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        value.textColor = Ink.hudText
        value.alignment = .center

        let track = NSView()
        track.wantsLayer = true
        track.layer?.backgroundColor = Ink.hudTrack.cgColor
        track.layer?.cornerRadius = 4

        let fill = NSView()
        fill.wantsLayer = true
        fill.layer?.backgroundColor = Ink.fill.cgColor
        fill.layer?.cornerRadius = 4

        for view in [icon, value, track] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)

        if horizontal {
            let valueWidth = value.widthAnchor.constraint(equalToConstant: 42)
            valueWidthConstraint = valueWidth
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
                icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                value.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
                value.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                valueWidth,

                track.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
                track.trailingAnchor.constraint(equalTo: value.leadingAnchor, constant: -12),
                track.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                track.heightAnchor.constraint(equalToConstant: 8),

                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fill.topAnchor.constraint(equalTo: track.topAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor)
            ])
            fillConstraint = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: 0)
        } else {
            let valueWidth = value.widthAnchor.constraint(equalToConstant: 54)
            valueWidthConstraint = valueWidth
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                icon.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                value.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                value.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 4),
                valueWidth,

                track.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                track.topAnchor.constraint(equalTo: value.bottomAnchor, constant: 8),
                track.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
                track.widthAnchor.constraint(equalToConstant: 8),

                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fill.trailingAnchor.constraint(equalTo: track.trailingAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor)
            ])
            fillConstraint = fill.heightAnchor.constraint(equalTo: track.heightAnchor, multiplier: 0)
        }
        fillConstraint?.isActive = true

        self.panel = panel
        iconView = icon
        valueField = value
        fillView = fill
        trackView = track
        self.horizontal = horizontal
    }
}

/// Covers only the built-in panel with black while its brightness is at zero.
/// DisplayServices cannot go below the panel's ~8-nit hardware floor, so a
/// borderless click-through window supplies the actual black. It is removed by
/// any brightness increase, the input toggle, or app termination; because it
/// belongs to the process, a crash takes it down too.
@MainActor
private final class BrightnessBlackout {
    private var windows: [NSWindow] = []
    private var keyMonitor: Any?
    private var localKeyMonitor: Any?
    private var poll: Timer?
    private var builtinDisplayIDs: [CGDirectDisplayID] = []

    func setActive(_ active: Bool) {
        if active { show() } else { dismiss() }
    }

    func dismiss() {
        poll?.invalidate()
        poll = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        localKeyMonitor = nil
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        builtinDisplayIDs.removeAll()
    }

    private func show() {
        guard windows.isEmpty else { return }
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0 else { continue }
            let displayID = CGDirectDisplayID(number.uint32Value)
            let window = NSWindow(contentRect: screen.frame,
                                  styleMask: [.borderless],
                                  backing: .buffered,
                                  defer: false,
                                  screen: screen)
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            window.level = .mainMenu
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.ignoresMouseEvents = true
            // Feedback, not content for a screen recording.
            window.sharingType = .none
            window.orderFrontRegardless()
            windows.append(window)
            builtinDisplayIDs.append(displayID)
        }
        guard !windows.isEmpty else { return }
        // The hardware brightness keys are handled by the system, not by
        // EdgePilot, so watch the panel itself: raising brightness any way at
        // all has to remove the cover, or the screen would look stuck black.
        poll = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let lifted = self.builtinDisplayIDs.contains {
                    (DisplayBrightness.builtinLevel($0) ?? 0) > 0.002
                }
                if lifted { self.dismiss() }
            }
        }
        // Common modes so the watch keeps running during menu tracking too.
        RunLoop.main.add(poll!, forMode: .common)
        // Any key press is an escape hatch when gestures are the only way out.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
            DispatchQueue.main.async { self?.dismiss() }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.dismiss()
            return event
        }
    }
}

/// Small transient confirmation used only when the menu bar is out of reach
/// (a full-screen app is in front), so the hotkey still reports its state.
/// Practice-mode and preset feedback reuse it as a general message pill.
@MainActor
private final class InputHUD {
    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var textField: NSTextField?
    private var hideTask: Task<Void, Never>?
    private var generation = 0

    private static let size = NSSize(width: 176, height: 46)

    func show(on: Bool) {
        display(symbolName: on ? "rectangle.split.2x2.fill" : "rectangle.split.2x2",
                highlighted: on,
                text: on ? "Input on" : "Input off")
    }

    /// Transient message for practice-mode and preset feedback, where the
    /// sidebar status line alone is too easy to miss.
    func showMessage(_ message: String, symbolName: String) {
        display(symbolName: symbolName, highlighted: true, text: message)
    }

    private func display(symbolName: String, highlighted: Bool, text: String) {
        buildIfNeeded()
        guard let panel, let iconView, let textField else { return }

        generation += 1
        let token = generation
        hideTask?.cancel()
        hideTask = nil

        iconView.image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: text
        )
        iconView.contentTintColor = highlighted ? Ink.accent : Ink.muted
        textField.stringValue = text
        textField.textColor = Ink.primary
        // Follow EdgePilot's palette even when a full-screen app is in front;
        // without an explicit appearance the borderless panel inherits the
        // system look and flips black/white under the active app.
        applyTheme()

        let cursorScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        var origin: NSPoint?
        if let screen = cursorScreen ?? NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let margin: CGFloat = 16
            origin = NSPoint(
                x: visible.maxX - panel.frame.width - margin,
                y: visible.maxY - panel.frame.height - 60
            )
        }
        let wasVisible = panel.isVisible
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let origin {
            if reduceMotion {
                panel.setFrameOrigin(origin)
                panel.alphaValue = 1
            } else if wasVisible {
                // Re-show mid-entrance (e.g. toggling input back off
                // within the 220 ms slide-in): retarget from the current
                // presentation position instead of snapping to the
                // resting origin, which read as a sudden downward jump.
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.15
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1
                    panel.animator().setFrameOrigin(origin)
                })
            } else {
                // Slide down 8 pt from above the top edge while fading in.
                panel.setFrameOrigin(NSPoint(x: origin.x, y: origin.y + 8))
                panel.alphaValue = 0
            }
        } else {
            panel.alphaValue = 1
        }
        panel.orderFrontRegardless()
        if !wasVisible, !reduceMotion, let origin {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrameOrigin(origin)
            })
        }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.fadeOut(token: token)
        }
    }

    /// Re-pins the panel to the current palette. Called on every show and
    /// whenever the app's appearance is refreshed (e.g. returning from a
    /// full-screen Space) so the banner never falls back to system grey.
    func applyTheme() {
        guard let panel else { return }
        panel.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        panel.contentView?.layer?.backgroundColor = Ink.panel.withAlphaComponent(0.98).cgColor
        panel.contentView?.layer?.borderColor = Ink.strokeStrong.cgColor
    }

    private func fadeOut(token: Int) {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.panel?.orderOut(nil)
                self.panel?.alphaValue = 1
            }
        })
    }

    private func buildIfNeeded() {
        guard panel == nil else { return }

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        // Transient feedback, not part of the screen the person is capturing.
        panel.sharingType = .none

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.panel.withAlphaComponent(0.98).cgColor
        root.layer?.cornerRadius = 12
        root.layer?.cornerCurve = .continuous
        root.layer?.borderWidth = 1
        root.layer?.borderColor = Ink.strokeStrong.cgColor
        panel.contentView = root

        let icon = NSImageView()
        icon.contentTintColor = Ink.accent
        icon.imageScaling = .scaleProportionallyDown
        icon.translatesAutoresizingMaskIntoConstraints = false

        let text = NSTextField(labelWithString: "Input on")
        text.font = Ink.type(12, .semibold)
        text.textColor = Ink.primary
        text.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(icon)
        root.addSubview(text)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 17),
            icon.heightAnchor.constraint(equalToConstant: 17),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 9),
            text.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -14),
            text.centerYAnchor.constraint(equalTo: root.centerYAnchor)
        ])

        self.panel = panel
        iconView = icon
        textField = text
    }
}

/// A user-saved edge scheme: current edge actions + sensitivity, by name.
private struct CustomPreset: Codable {
    var name: String
    var edges: [String: String]
    var sensitivity: Double
}

/// What a Trackpad Save/Cancel editing session is writing to. Preset targets
/// store edges + sensitivity; app targets store the full profile.
private enum EditTarget {
    case builtIn(id: String, name: String)
    case custom(name: String)
    case customDraft(name: String)
    case appProfile(bundleIdentifier: String, name: String, isNew: Bool)
}

/// State captured when an editing session begins, restored verbatim on
/// Cancel (or when a second session replaces the first).
private struct EditSession {
    var target: EditTarget
    var previousActiveProfile: String?
    var assignments: [Edge: EdgeAction]
    var cornerAssignments: [TrackpadCorner: CornerAction]
    var cornerApplications: [TrackpadCorner: String]
    var edgeApplications: [Edge: String]
    var edgeSnippets: [Edge: String]
    var secondaryAssignments: [Edge: SecondaryEdgeAction]
    var sensitivity: Double
}

/// Portable snapshot of every persisted EdgePilot setting, for export/import.
private struct SettingsArchive: Codable {
    var edges: [String: String]
    var corners: [String: String]
    var cornerApps: [String: String]
    var sensitivity: Double
    var cornerTaps: Bool
    var typingGuard: Bool
    var theme: String
    var shortcut: String?
    var profiles: [String: AppProfile]?
    var startInputOn: Bool
    var hideFromDock: Bool?
    var practiceMode: Bool
    var autoOffMinutes: Double
    var edgeBand: Double
    var cornerZone: Double
    var activationTravel: Double
    var invertEdges: [String: Bool]?
    var edgeSensitivity: [String: Double]?
    var cornerTapCounts: [String: Int]?
    var gestureBlacklist: [String]?
    var customPresets: [CustomPreset]?
    var builtInPresets: [String: CustomPreset]?
    var edgeApplications: [String: String]?
    var edgeSnippets: [String: String]?
    var edgeSecondaryAssignments: [String: String]?
    var wallpapersPerSpace: Bool?
    var followsWallpaper: Bool?
}

private struct AppProfile: Codable {
    var bundleIdentifier: String
    var applicationName: String
    var edgeAssignments: [String: String]
    var cornerAssignments: [String: String]
    var sensitivity: Double
    /// Optional so profiles saved before custom corner apps still decode.
    var cornerApplications: [String: String]? = nil
}



/// Borderless panels cannot become key by default, which would leave
/// dialog text fields unfocusable; themed dialogs need key status.
private final class ThemedDialogPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate, NSTextFieldDelegate {
    private var window: NSWindow!
    private var statusItem: NSStatusItem?
    private var statusMenuTitleView: StatusMenuTitleView?
    private var statusMenuTilesView: StatusMenuTilesView?
    private var statusDropdown: StatusDropdownPanel?
    private var statusDropdownMaterial: StatusDropdownMaterial?
    /// Wrapper layer carrying the dropdown's shaped shadow.
    private var statusDropdownShadowLayer: CALayer?
    /// Accent tint overlay between the menu glass and its content.
    private var statusDropdownTintView: NSView?
    private var statusDropdownOpen = false
    private var practiceRow: StatusMenuRow?
    private var dropdownGlobalMonitor: Any?
    private var dropdownLocalMonitor: Any?
    private var selectedPage = "Trackpad"
    /// Whether the Settings Appearance card is showing the Screen Recording
    /// warning for an unreadable wallpaper; used to refresh the row when the
    /// permission changes while the app is in the background.
    private var settingsWallpaperWarningShown = false
    private var assignments: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
    private var cornerAssignments: [TrackpadCorner: CornerAction] = [
        .northWest: .showDesktop, .northEast: .calculator, .southWest: .volume, .southEast: .off
    ]
    private var cornerApplications: [TrackpadCorner: String] = [:]
    private var edgeButtons: [Edge: NSButton] = [:]
    private var edgeWells: [Edge: NSView] = [:]
    private var edgePrimaryIcons: [Edge: NSImageView] = [:]
    private var edgePrimaryLabels: [Edge: NSTextField] = [:]
    private var edgeSecondaryIcons: [Edge: NSImageView] = [:]
    private var edgeSecondaryLabels: [Edge: NSTextField] = [:]
    private var edgeSecondaryIconSizes: [Edge: (NSLayoutConstraint, NSLayoutConstraint)] = [:]
    private var edgeRails: [Edge: ChipRailView] = [:]
    private var cornerButtons: [TrackpadCorner: NSButton] = [:]
    private var cornerWells: [TrackpadCorner: NSView] = [:]
    private var cornerIcons: [TrackpadCorner: NSImageView] = [:]
    private var cornerIconSizes: [TrackpadCorner: (NSLayoutConstraint, NSLayoutConstraint)] = [:]
    private var cornerLabels: [TrackpadCorner: NSTextField] = [:]
    private var cornerTapLabels: [TrackpadCorner: NSTextField] = [:]
    private var activePopover: NSPopover?
    private var activeChip: NSView?
    private var popoverEdge: Edge?
    private var popoverCorner: TrackpadCorner?
    private var pendingApplicationCorner: TrackpadCorner?
    private var content: NSView!
    private var navButtons: [String: NSButton] = [:]
    private let pointerMonitor = PointerEdgeMonitor()
    private let rawTouchMonitor = RawTouchMonitor()
    private var usingPointerFallback = false
    private var typingGuardEnabled = true
    private var requiresInputMonitoring = false
    private var inputSettingsButton: NSButton!
    private var accessibilityButton: NSButton!
    private var accessibilityStatus: NSTextField?
    private var inputMonitoringStatus: NSTextField?
    private var launchAtLoginToggle: NSControl?
    private var currentBrightness = 0.5
    private var currentVolume = 0.5
    private var currentKeyboard = 0.5
    private var mediaAccumulator = 0.0
    private var volumeBeforeMute = 0.5
    private var sensitivity = 1.0
    private var sensitivityLabel: NSTextField?
    private var practiceModeEnabled = false
    // Accumulated practice levels, seeded from the real levels on first use
    // after toggling practice mode, so a preview swipe sweeps the full
    // range exactly like a real one (for judging sensitivity).
    private var previewBrightness: Double?
    private var previewVolume: Double?
    private var previewKeyboard: Double?
    private var previewPosition: Double?
    private var previewMediaAccumulator = 0.0
    private var invertedEdges: Set<Edge> = []
    private var cornerTapCounts: [TrackpadCorner: Int] = [:]
    private var gestureBlacklist: Set<String> = []
    private var customPresets: [CustomPreset] = []
    private var builtInPresets: [String: CustomPreset] = [:]
    private var editSession: EditSession?
    private var inputSuspendedForBlacklist = false
    private var edgeMultipliers: [Edge: Double] = [:]
    private var edgeSensReadouts: [Edge: NSTextField] = [:]
    private var edgeSensDetails: [Edge: NSTextField] = [:]
    private var invertStateLabels: [Edge: NSTextField] = [:]
    private var invertExpanded = false
    private var actionSensExpanded = false
    private var invertDetailLabel: NSTextField?
    private var startInputOn = false
    private var hideFromDock = false
    private var hideFromDockPolicyTransition = false
    private var lastKeySpaceID: UInt64?
    private var autoOffMinutes: Double = 0
    private var lastGestureAt = Date()
    private var autoOffTimer: Timer?
    private var autoOffButtons: [NSButton] = []
    private var zoneReadouts: [Int: NSTextField] = [:]
    private var contactOverlay: ContactOverlayView?
    /// True while the real pointer is parked for a practice gesture.
    private var practiceCursorFrozen = false
    /// Name of the surface that last toggled practice ("Practice mode" on
    /// Trackpad/menu, "Gesture preview" on the Gestures page), so feedback
    /// echoes the control that was used. The state itself is one flag.
    private var practiceSourceName = "Practice mode"
    private var practiceEscapeMonitor: Any?
    /// True only in a Practice mode session (Trackpad pill / menu bar):
    /// the whole-session parking and Esc exit belong to that surface.
    /// Gesture preview (Gestures-page switch) freezes per action only.
    private var practiceSessionActive: Bool {
        practiceModeEnabled && practiceSourceName == "Practice mode"
    }

    /// Gesture preview rehearsing with real input off: per-action freeze
    /// only (edge presence / corner zone), never session parking.
    private var gesturePreviewOnlyActive: Bool {
        practiceModeEnabled && practiceSourceName == "Gesture preview"
            && !inputEnabled && !usingPointerFallback
    }

    private var practiceCaptionText: String {
        practiceSessionActive
            ? "Practice mode · live touch · Esc to exit"
            : "\(practiceSourceName) · live touch"
    }

    private var trackpadPresetsButton: NSButton?
    private var cornerTapSingleButton: NSButton?
    private var cornerTapDoubleButton: NSButton?
    /// Per-edge configured payloads for the Open app / Paste Snippet actions.
    /// Global (like corner tap counts), not part of app profiles.
    private var edgeApplications: [Edge: String] = [:]
    private var edgeSnippets: [Edge: String] = [:]
    private var secondaryAssignments: [Edge: SecondaryEdgeAction] = [:]
    private var multipleSpacesButtons: [NSButton] = []
    private var activationButtons: [NSButton] = []
    private var pendingApplicationEdge: Edge?
    /// Smoothed along-edge swipe velocity per edge, for fast-flick boost.
    private var edgeVelocities: [Edge: Double] = [:]
    private var edgeLastDeltaAt: [Edge: Date] = [:]
    /// One-shot actions and Option-secondary already fired for this touch.
    private var discreteFiredEdges: Set<Edge> = []
    private var secondaryFiredEdges: Set<Edge> = []
    private var momentumVelocity: [Edge: Double] = [:]
    private var momentumTimers: [Edge: Timer] = [:]
    /// Live macOS app-switcher session: Command is held while the finger
    /// moves, Tab/Shift-Tab step the selection, and lifting releases
    /// Command to open the highlighted app.
    private var appSwitcherActive = false
    private var appSwitcherEdge: Edge?
    private var appSwitcherAccumulator: Double = 0
    private var appSwitcherOpened = false
    /// Frontmost app when the session began, plus the net signed steps
    /// posted. Used after commit to detect the one case macOS drops: with
    /// no windows open, releasing Command on Finder does not activate it.
    private var appSwitcherStartBundleID: String?
    private var appSwitcherNetSteps = 0
    private var appSwitcherWatchdog: Timer?
    /// Bundle IDs in recently-used order plus the order captured when a
    /// switcher session began, used to spot a commit macOS silently dropped.
    private var mruBundleIDs: [String] = []
    private var appSwitcherStartOrder: [String] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    /// Haptic ticks stay off until the user turns them on (default off).
    private var hapticsEnabled = false
    private var lastHapticLevels: [EdgeAction: Double] = [:]
    private var lastHapticAt: [EdgeAction: TimeInterval] = [:]
    /// How edges and corners are gated: always, while fn is held, or while a
    /// chosen modifier is held. fn is chosen over Option because Option
    /// already means "fire the secondary action" here; other modifiers are
    /// allowed with a warning.
    private enum ActivationMode: String {
        case always
        case fn
        case modifier
    }
    private var activationMode: ActivationMode = .always
    private var activationModifier: NSEvent.ModifierFlags?
    private var activationDetailLabel: NSTextField?
    private var activationKeyClearButton: NSButton?
    private var activationGateTimer: Timer?
    private var activationGateWasHeld = true
    private var currentOutputName: String?
    private var currentOutputSymbol = "speaker.wave.2.fill"
    /// Per-display brightness accumulators/persistence (external monitors).
    private var displayLevels: [CGDirectDisplayID: Double] = [:]
    private var welcomeSeen = false
    private var showingWelcome = false
    private var demoOverlay: DemoOverlayView?
    private var demoTimer: Timer?
    private var demoProgress: Double = 0
    private var preZoomFrame: NSRect?
    private var zoomedFrame: NSRect?
    private var themedDialogPanel: NSPanel?
    private var themedDialogResult = false
    /// Breathing room around dialog content. Kept tall so prompts feel like
    /// panels rather than thin system strips.
    private let themedDialogInset: CGFloat = 30
    private var wallpaperThemeTimer: Timer?
    private var wallpaperThemeCheckInFlight = false
    private var lastWallpaperThemeCheck = Date.distantPast
    private var wallpaperIdentityTimer: Timer?
    /// Incremented per refresh; stale follow-up re-checks compare against it.
    private var wallpaperRefreshGeneration = 0
    /// Picture-file identity last sampled per Space (Space ID → file
    /// identity). The file URL alone is Space-invariant, so keying by Space
    /// is what keeps the palette matched to the picture actually showing.
    private var lastSampleFileBySpace: [UInt64: String] = [:]
    /// Palette seed last sampled for each Space. Returning to a Space whose
    /// picture is unchanged reapplies this instead of capturing again, so
    /// back-and-forth switches settle instantly. Memory only: a relaunch
    /// samples afresh.
    private var wallpaperSeedBySpace: [UInt64: WallpaperPaletteSeed] = [:]
    /// Space seen by the last identity-watcher tick. A Space switch shows a
    /// static picture, so it can skip the crossfade settle wait that an
    /// in-place picture edit needs.
    private var lastWallpaperIdentitySpace: UInt64?
    /// The seed behind `Ink.wallpaper`, kept so a repeated sample does not
    /// rebuild the window for an invisible jitter.
    private var lastWallpaperSeed: WallpaperPaletteSeed?
    /// Palette changed while EdgePilot was not the active app (or its window
    /// was on another Space). Rebuilding then made the window jump forward
    /// during a Space swipe, so the rebuild waits for activation.
    private var windowPaletteStale = false
    /// Coalesces rapid palette rebuilds; only the latest may cross-dissolve.
    private var paletteGeneration = 0
    private var paletteSnapshotView: NSImageView?
    /// When the current Space was entered. A palette applied just after a
    /// switch is snapped in rather than faded: the window has only just
    /// appeared, so a fade reads as the window vanishing for half a second.
    private var lastSpaceChange = Date.distantPast
    /// Picture identity behind the stored palette, so a launch with an
    /// unchanged wallpaper can reuse it without capturing the screen (the
    /// capture is what shows the purple Screen Recording dot at startup).
    private static let wallpaperSampleIdentityKey = "edgePilotWallpaperSampleIdentity"
    /// Screen Recording state at the last sample. Granting it while Auto is
    /// on changes what a sample can read, so it must not be treated as an
    /// unchanged picture.
    private var lastWallpaperSamplePermission: Bool?

    /// The persisted Auto choice. The concrete palette stays in `AppTheme`
    /// so launch, export and import keep working unchanged.
    private var wallpaperThemeEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "edgePilotThemeFollowsWallpaper") }
        set { UserDefaults.standard.set(newValue, forKey: "edgePilotThemeFollowsWallpaper") }
    }

    /// Whether the desktop picture differs per Space. Only then does Auto
    /// need its 10 s sampling timer (macOS posts no per-Space wallpaper
    /// notification here); with one picture everywhere, sampling on launch,
    /// activation, wake, and wallpaper change is enough and the periodic
    /// screenshots stop. Unset defaults to true (previous behaviour).
    private var wallpapersPerSpace: Bool {
        get { (UserDefaults.standard.object(forKey: "edgePilotWallpapersPerSpace") as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "edgePilotWallpapersPerSpace") }
    }
    private var appProfiles: [String: AppProfile] = [:]
    private var activeProfileBundleIdentifier: String?
    private var profileList: NSView?
    private let profilesStorageKey = "edgePilotAppProfiles"
    private var lastActionFailure: String?
    private var inputEnabled = false
    /// Practice can run its own monitoring while the user's input switch stays
    /// off, so rehearsing never turns real gestures on.
    private var practiceMonitoring = false
    private var inputStatus: NSTextField!
    private var inputSwitch: ThemedSwitch?
    private var inputStatusDot: NSView?
    private var shortcutButton: NSButton!
    private var shortcutState = HotkeyManager.Registration.registered
    private var cornerTapsEnabled = true
    private let hotkey = HotkeyManager()
    private let shortcutRecorder = ShortcutRecorder()
    private let levelHUD = LevelHUD()
    private let inputHUD = InputHUD()
    private let brightnessBlackout = BrightnessBlackout()
    private let keyboardBrightness = KeyboardBrightness()
    private let cursorGuard = CursorGuard()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide-from-Dock is applied before the window exists so a hidden
        // launch never flashes a Dock icon. Accessory keeps the menu-bar
        // item and a normal (activatable) window; only the Dock tile
        // and app menu disappear.
        hideFromDock = UserDefaults.standard.bool(forKey: "edgePilotHideFromDock")
        NSApp.setActivationPolicy(hideFromDock ? .accessory : .regular)
        // Repaint the first frame with the last generated wallpaper palette;
        // a fresh sample replaces it a moment later.
        if wallpaperThemeEnabled, let seed = WallpaperPaletteSeed.load() {
            Ink.wallpaper = seed.palette
            lastWallpaperSeed = seed
            AppTheme.current = seed.isDark ? .dark : .light
        }
        NSApp.appearance = NSAppearance(named: AppTheme.current.appearance)
        // Recover from a previous run that was killed mid-gesture and left
        // pointer association off. Doing this once at launch avoids racing a
        // freeze that may already be active when input is toggled on.
        CGAssociateMouseAndMouseCursorPosition(1)
        // The Dock icon is drawn from the active palette; the bundled .icns
        // is what Finder and Spotlight show.
        AppIcon.apply()
        if let saved = UserDefaults.standard.dictionary(forKey: "edgeAssignments") as? [String: String] {
            for edge in Edge.allCases {
                guard let rawAction = saved[edge.rawValue] else { continue }
                if let action = EdgeAction(rawValue: rawAction) {
                    assignments[edge] = action
                } else if Self.retiredEdgeActions.contains(rawAction) {
                    assignments[edge] = .off
                }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotCornerActions") as? [String: String] {
            for corner in TrackpadCorner.allCases {
                if let rawAction = saved[corner.rawValue] ?? saved[corner.legacyName],
                   let action = CornerAction(rawValue: rawAction) {
                    cornerAssignments[corner] = action
                }
            }
        }
        cornerApplications = Self.cornerApplications(
            from: UserDefaults.standard.dictionary(forKey: "edgePilotCornerApps") as? [String: String])
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeApps") as? [String: String] {
            for (raw, path) in saved {
                if let edge = Edge(rawValue: raw) { edgeApplications[edge] = path }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeSnippets") as? [String: String] {
            for (raw, text) in saved {
                if let edge = Edge(rawValue: raw) { edgeSnippets[edge] = text }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeSecondary") as? [String: String] {
            for (raw, value) in saved {
                if let edge = Edge(rawValue: raw), let secondary = SecondaryEdgeAction(rawValue: value) {
                    secondaryAssignments[edge] = secondary
                }
            }
        }
        // One-shot actions (Next/Previous Window, Snippet, Emoji, Dictation)
        // are secondary-only now: an edge still carrying one as primary
        // moves it to Secondary (unless the edge already has an explicit
        // secondary) and falls back to the edge's default primary.
        let defaultPrimary: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
        for edge in Edge.allCases {
            guard let primary = assignments[edge], primary.isSecondaryOnly else { continue }
            if secondaryAssignments[edge] == nil, let secondary = primary.secondaryEquivalent {
                secondaryAssignments[edge] = secondary
            }
            assignments[edge] = defaultPrimary[edge] ?? .off
            Log.lifecycle("Edge \(edge.rawValue): \(primary.rawValue) moved to Secondary (one-shot actions are secondary-only)")
        }
        persistSecondaryAssignments()
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgeAssignments")
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgePilotCornerActions")
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: cornerApplications.map { ($0.key.rawValue, $0.value) }), forKey: "edgePilotCornerApps")
        currentBrightness = (UserDefaults.standard.object(forKey: "edgePilotBrightness") as? Double) ?? 0.5
        // Volume has a public getter; brightness does not, so it keeps the last
        // value this app wrote. Keyboard light reads its real level below.
        currentVolume = SystemActions.currentVolume()
            ?? (UserDefaults.standard.object(forKey: "edgePilotVolume") as? Double)
            ?? 0.5
        keyboardBrightness.start()
        currentKeyboard = keyboardBrightness.level()
            ?? (UserDefaults.standard.object(forKey: "edgePilotKeyboard") as? Double)
            ?? 0.5
        Log.lifecycle("Keyboard light available: \(keyboardBrightness.level() != nil), level \(currentKeyboard)")
        sensitivity = (UserDefaults.standard.object(forKey: "edgePilotSensitivity") as? Double) ?? 1.0
        cornerTapsEnabled = (UserDefaults.standard.object(forKey: "edgePilotCornerTaps") as? Bool) ?? true
        practiceModeEnabled = UserDefaults.standard.bool(forKey: "edgePilotPracticeMode")
        startInputOn = UserDefaults.standard.bool(forKey: "edgePilotStartInputOn")
        hideFromDock = UserDefaults.standard.bool(forKey: "edgePilotHideFromDock")
        autoOffMinutes = UserDefaults.standard.double(forKey: "edgePilotAutoOffMinutes")
        welcomeSeen = UserDefaults.standard.bool(forKey: "edgePilotSeenWelcome")
        hapticsEnabled = UserDefaults.standard.bool(forKey: "edgePilotHaptics")
        loadActivationSettings()
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotDisplayBrightness") as? [String: Double] {
            for (raw, level) in saved {
                if let id = UInt32(raw) { displayLevels[id] = level }
            }
        }
        refreshOutputDeviceInfo()
        SystemActions.onDefaultOutputDeviceChanged = { [weak self] in
            self?.refreshOutputDeviceInfo()
        }
        SystemActions.installDefaultOutputListener()
        installWorkspaceMRUObservers()
        Log.lifecycle("Displays: \(DisplayBrightness.activeDisplays().map { "\($0.name) builtin=\($0.isBuiltin) canChange=\(DisplayBrightness.canChange($0.id))" }.joined(separator: "; "))")
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotInvertEdges") as? [String: Bool] {
            invertedEdges = Set(Edge.allCases.filter { saved[$0.rawValue] == true })
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeSensitivity") as? [String: Double] {
            for (raw, value) in saved {
                if let edge = Edge(rawValue: raw) { edgeMultipliers[edge] = value }
            }
        } else if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotActionSensitivity") as? [String: Double] {
            // Migrate the earlier per-action values onto the edges that
            // currently run those actions.
            for (raw, value) in saved {
                guard let action = EdgeAction(rawValue: raw) else { continue }
                for edge in Edge.allCases where assignments[edge] == action {
                    edgeMultipliers[edge] = value
                }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotCornerTapCounts") as? [String: Int] {
            for (raw, value) in saved {
                if let corner = TrackpadCorner(rawValue: raw) { cornerTapCounts[corner] = min(2, max(1, value)) }
            }
        }
        rawTouchMonitor.cornerRequiredTaps = cornerTapCounts
        gestureBlacklist = Set(UserDefaults.standard.stringArray(forKey: "edgePilotGestureBlacklist") ?? [])
        if let data = UserDefaults.standard.data(forKey: "edgePilotCustomPresets"),
           let saved = try? JSONDecoder().decode([CustomPreset].self, from: data) {
            customPresets = saved
        }
        builtInPresets = Self.seedBuiltInPresets()
        if let data = UserDefaults.standard.data(forKey: "edgePilotBuiltInPresets"),
           let saved = try? JSONDecoder().decode([String: CustomPreset].self, from: data) {
            for (id, preset) in saved { builtInPresets[id] = preset }
        }
        if let data = UserDefaults.standard.data(forKey: profilesStorageKey),
           let savedProfiles = try? JSONDecoder().decode([String: AppProfile].self, from: data) {
            appProfiles = savedProfiles
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Log.lifecycle("Launched \(version) from \(Bundle.main.bundlePath); brightness \(currentBrightness), volume \(currentVolume)")
        Log.lifecycle("Accessibility \(AXIsProcessTrusted()); Screen Recording \(CGPreflightScreenCaptureAccess())")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 748),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        // The window is reused when the user reopens the app from the Dock
        // after closing it. Keep AppKit from releasing it on close.
        window.isReleasedWhenClosed = false
        window.title = "EdgePilot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        // Like System Settings, the green button is a vertical zoom, not a
        // full-screen button. Wide full screen left the 700 pt trackpad map
        // stranded in empty space, so the window stays at the user's width.
        // moveToActiveSpace: opening from the menu bar on another Desktop
        // (e.g. the second Space) must present the window on that Space.
        window.collectionBehavior.insert(.fullScreenNone)
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.delegate = self
        // Stock controls follow the selected palette; the custom surfaces use
        // the same choice through Ink.
        window.appearance = NSAppearance(named: AppTheme.current.appearance)
        window.backgroundColor = Ink.background
        window.minSize = NSSize(width: 1100, height: 640)
        // Width is locked at the default: no horizontal resizing at all
        // (min == max), so neither dragging nor opening a page (whose
        // fitting width once stretched the window) can widen the app.
        // Vertical resizing stays free.
        window.maxSize = NSSize(width: 1100, height: 10000)
        buildWindow()
        lastSettledWindowSize = currentCGWindowSize() ?? window.frame.size
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        // Wallpaper changes do not have a public NSWorkspace notification;
        // this distributed notification is what the system has posted for
        // years when a desktop picture changes.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemWallpaperChanged(_:)),
            name: Notification.Name("com.apple.desktop"),
            object: "BackgroundChanged"
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake(_:)),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        // Each Space can show its own desktop picture, and switching Space
        // does not post the wallpaper notification.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemSpaceChanged(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        // Occlusion-visible fires at transition start, well before the
        // Space notification, so the demote poll can start there.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowOcclusionChanged(_:)),
            name: NSWindow.didChangeOcclusionStateNotification,
            object: window
        )
        rawTouchMonitor.onDelta = { [weak self] edgeName, delta in
            DispatchQueue.main.async {
                guard let self, let edge = Edge(rawValue: edgeName) else { return }
                self.applyInput(edge: edge, delta: delta)
            }
        }
        pointerMonitor.onDelta = { [weak self] edge, delta in self?.applyInput(edge: edge, delta: delta) }
        let guardRef = cursorGuard
        rawTouchMonitor.onEdgePresence = { [weak self] edge, active in
            // Freeze on the raw contact thread. Waiting for the main queue lets
            // the pointer move first, and the freeze point then drifts a little
            // on every swipe.
            if active { guardRef.freeze() }
            Task { @MainActor in
                guard let self else { return }
                self.cursorGuard.suppressing = active && !self.usingPointerFallback
                if active && !self.usingPointerFallback {
                    self.cursorGuard.freeze()
                } else if self.practiceSessionActive && !self.usingPointerFallback {
                    // Whole-session Practice parking owns the freeze; the
                    // edge-lift release would hand the pointer back mid-session.
                    // (Gesture preview releases here: per-action freeze only.)
                } else {
                    self.cursorGuard.release()
                }
                if active { self.lastHapticLevels.removeAll() }
                switch edge {
                case "Left edge": self.levelHUD.setHeld(.left, held: active)
                case "Right edge": self.levelHUD.setHeld(.right, held: active)
                case "Top edge": self.levelHUD.setHeld(.top, held: active)
                case "Bottom edge": self.levelHUD.setHeld(.bottom, held: active)
                default: break
                }
            }
        }
        rawTouchMonitor.onEdgeHold = { [weak self] edgeName in
            DispatchQueue.main.async {
                // Holding still after a swipe is only a secondary trigger
                // when Option is actually held — without it, resting a
                // finger on the edge after adjusting must not fire anything.
                guard let self, let edge = Edge(rawValue: edgeName),
                      !self.inputSuspendedForBlacklist,
                      !self.appSwitcherActive,
                      !self.secondaryFiredEdges.contains(edge),
                      CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate),
                      self.activationKeyHeld() else { return }
                self.secondaryFiredEdges.insert(edge)
                self.runSecondaryAction(edge: edge)
            }
        }
        rawTouchMonitor.onEdgeLift = { [weak self] edgeName, velocity in
            DispatchQueue.main.async {
                guard let self, let edge = Edge(rawValue: edgeName) else { return }
                let wasSecondary = self.secondaryFiredEdges.contains(edge)
                self.secondaryFiredEdges.remove(edge)
                self.discreteFiredEdges.remove(edge)
                self.edgeVelocities.removeValue(forKey: edge)
                self.edgeLastDeltaAt.removeValue(forKey: edge)
                // Lifting the finger releases Command, which commits the
                // system switcher and opens the highlighted app.
                if self.appSwitcherActive, self.appSwitcherEdge == edge {
                    self.finishAppSwitcher()
                    return
                }
                guard !wasSecondary,
                      self.inputEnabled || self.practiceModeEnabled,
                      !self.inputSuspendedForBlacklist else { return }
                self.startMomentum(edge: edge, velocity: velocity)
            }
        }
        rawTouchMonitor.onCornerTap = { [weak self] corner in
            DispatchQueue.main.async {
                guard let self, self.cornerTapsEnabled,
                      !self.inputSuspendedForBlacklist,
                      self.activationKeyHeld() else { return }
                self.runCornerAction(corner)
            }
        }
        rawTouchMonitor.onActivationGateClosed = { [weak self] in
            DispatchQueue.main.async { self?.releaseGatedGesture() }
        }
        rawTouchMonitor.onContactFrame = { [weak self] points in
            DispatchQueue.main.async {
                guard let self else { return }
                // A second finger cancels the swipe without an edge lift.
                // Zero contacts is the normal finger lift: RawTouchMonitor
                // publishes this frame before onEdgeLift, so cancelling here
                // would dismiss the switcher instead of committing it.
                if self.appSwitcherActive, points.count > 1 {
                    self.cancelAppSwitcher()
                }
                // The hero shows only its demo dot; practice dots appear
                // only on the Trackpad page, and only for a single finger —
                // gestures are single-finger, so multi-touch shows nothing.
                let practiceVisible = self.practiceModeEnabled && !self.showingWelcome
                    && self.window.isKeyWindow
                if self.practiceModeEnabled, !self.showingWelcome,
                   let overlay = self.contactOverlay {
                    overlay.points = points.count == 1
                        ? points.map { CGPoint(x: $0.x, y: $0.y) }
                        : []
                    overlay.needsDisplay = true
                }
                self.updatePracticeCursor(points: points, active: practiceVisible)
            }
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Log.lifecycle("Main window shown")
        Log.lifecycle("Media keys available: \(MediaActions.canPostKeys), cursor guard available: \(CursorGuard.available)")
        hotkey.onTrigger = { [weak self] in self?.toggleInput(showFeedback: true) }
        switch hotkey.start() {
        case .registered:
            Log.lifecycle("Shortcut \(hotkey.shortcut.display) registered")
        case .conflict:
            shortcutState = .conflict
            Log.failure("Shortcut \(hotkey.shortcut.display) is already used by another app")
        case .failed:
            shortcutState = .failed
            Log.failure("Shortcut \(hotkey.shortcut.display) could not be registered")
        }
        updateInputStatus()
        makeStatusItem()
        let autoOff = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkAutoOff()
        }
        RunLoop.main.add(autoOff, forMode: .common)
        autoOffTimer = autoOff
        if !welcomeSeen {
            showingWelcome = true
            showWelcomePage()
        }
        if wallpaperThemeEnabled {
            startWallpaperThemeTracking()
            // Resolving needs an async screen sample: the stored palette
            // paints the first frame, then Auto corrects it if needed. With
            // one picture everywhere and an unchanged picture, skip the
            // launch capture entirely: it would flash the Screen Recording
            // indicator for a palette that is already on screen.
            if !showingWelcome {
                let identity = WallpaperTheme.fileIdentity()
                let storedIdentity = UserDefaults.standard.string(
                    forKey: Self.wallpaperSampleIdentityKey)
                if !wallpapersPerSpace, let identity,
                   WallpaperPaletteSeed.load() != nil,
                   WallpaperTheme.identityMatches(identity, storedIdentity) {
                    lastSampleFileBySpace[WallpaperTheme.activeSpaceID()] = identity
                    lastWallpaperSamplePermission = CGPreflightScreenCaptureAccess()
                    Log.lifecycle("Wallpaper theme: launch sample skipped (picture unchanged)")
                } else {
                    refreshWallpaperTheme(force: true)
                }
            }
        }
        if startInputOn {
            toggleInput()
        } else if practiceModeEnabled {
            // Practice is a rehearsal and never needs the input switch, so
            // restore its monitor even when input starts off.
            startPracticeMonitoring()
        }
        // Practice restored from defaults never went through a toggle, so
        // arm its Escape exit and park the pointer here.
        setPracticeEscapeMonitorEnabled(practiceSessionActive)
        freezePracticeCursorIfNeeded()
    }

    /// Turns input off after the configured idle interval. Any applied
    /// gesture resets the clock.
    private func checkAutoOff() {
        guard inputEnabled, autoOffMinutes > 0,
              Date().timeIntervalSince(lastGestureAt) >= autoOffMinutes * 60 else { return }
        Log.lifecycle("Input auto-off after \(Int(autoOffMinutes)) min idle")
        toggleInput()
    }

    /// Closing the window must not quit: gestures and the menu bar item keep
    /// running in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if hideFromDock {
            // LaunchServices can promote a running accessory app back to
            // Foreground on reopen, restoring the Dock tile; re-hide it.
            applyHideFromDockPolicy()
            if !flag { presentMainWindow() }
        } else if !flag {
            presentMainWindow()
        }
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        restoreTransitionWindow()
        refreshAppearanceNow()
        // The cursor may already sit over a chip: that synthesized entry
        // must not raise its description pill (see HoverButton).
        if (notification.object as? NSWindow) === window {
            HoverButton.beginLandingSuppression()
            lastKeySpaceID = WallpaperTheme.activeSpaceID()
            // Live wallpaper apps (e.g. VinylPod) draw a full-display
            // overlay above normal windows on their Desktop; lift this
            // window just above it while key so Open EdgePilot is visible
            // there, and drop back to normal on resign key.
            raiseAboveDesktopOverlayIfNeeded()
            freezePracticeCursorIfNeeded()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Losing the key window (another app, dialog, popover) hands the
        // pointer back; the next practice touch parks it again.
        setPracticeCursorFrozen(false)
        if (notification.object as? NSWindow) === window {
            HoverButton.endLandingSuppression()
            // Keep the overlay lift for our own panels/popovers (app still
            // active); drop it only when another app takes over.
            if !NSApp.isActive, !hideFromDockPolicyTransition { window.level = .normal }
        }
    }

    /// Raises the main window to the level of any other app's full-display
    /// overlay on the active Space (live wallpaper windows sit above normal
    /// windows), or keeps it at normal level when none is present. Matching
    /// the overlay level and ordering the key window front puts it above the
    /// overlay while staying level with EdgePilot's own HUD/dropdown panels.
    private func raiseAboveDesktopOverlayIfNeeded() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard count > 0, CGGetActiveDisplayList(count, &displayIDs, &count) == .success else {
            window.level = .normal
            return
        }
        let displayFrames = displayIDs.prefix(Int(count)).map { CGDisplayBounds($0) }
        var overlayLayer = Int(NSWindow.Level.normal.rawValue)
        for info in windowListSnapshot() {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer > overlayLayer,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? CGFloat, let y = bounds["Y"] as? CGFloat,
                  let width = bounds["Width"] as? CGFloat, let height = bounds["Height"] as? CGFloat
            else { continue }
            let frame = CGRect(x: x, y: y, width: width, height: height)
            let coversDisplay = displayFrames.contains { display in
                frame.minX <= display.minX + 2 && frame.maxX >= display.maxX - 2
                    && frame.minY <= display.minY + 2 && frame.maxY >= display.maxY - 2
            }
            if coversDisplay { overlayLayer = layer }
        }
        if overlayLayer > Int(NSWindow.Level.normal.rawValue) {
            window.level = NSWindow.Level(rawValue: overlayLayer + 1)
            window.orderFrontRegardless()
        } else {
            window.level = .normal
        }
    }

    /// Applies the current palette to every long-lived surface. Cheap enough
    /// to call on focus changes; it does not rebuild the window.
    private func refreshAppearanceNow() {
        let appearance = NSAppearance(named: AppTheme.current.appearance)
        // Assigning an equal appearance still invalidates every window, and
        // this runs on every Space change; only write when it differs.
        if NSApp.appearance?.name != appearance?.name { NSApp.appearance = appearance }
        if window?.appearance?.name != appearance?.name { window?.appearance = appearance }
        levelHUD.applyTheme()
        inputHUD.applyTheme()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        restoreTransitionWindow()
        // Leaving a full-screen app (or waking) can make AppKit re-read the
        // system appearance before the wallpaper sample resolves. Re-pin the
        // palette first, so the window and HUD never flash black/white.
        refreshAppearanceNow()
        // A palette change that arrived while another app was frontmost was
        // held back to avoid a window flash; apply it now that we're active.
        if windowPaletteStale {
            rebuildWindowForPalette(note: "Wallpaper palette applied on activation")
        }
        updateInputStatus()
        // Returning from the Screen Recording prompt (or from changing the
        // wallpaper in System Settings) is the usual moment Auto can resolve.
        // With one picture everywhere the picture cannot change between
        // Spaces, so compare the file identity first: a capture on every
        // activation also flashed the Screen Recording indicator. A changed
        // permission is the exception: the sample can now read more than it
        // could before, so take one fresh look.
        let permission = CGPreflightScreenCaptureAccess()
        let permissionChanged = lastWallpaperSamplePermission != nil
            && lastWallpaperSamplePermission != permission
        refreshWallpaperTheme(force: permissionChanged,
                              onlyIfChanged: !wallpapersPerSpace && !permissionChanged)
        // Granting or revoking Screen Recording while Settings is open
        // changes whether the Appearance card offers the warning row.
        if selectedPage == "Settings",
           settingsWallpaperWarningShown != wallpaperPermissionNeeded() {
            rebuildSettingsPreservingScroll()
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        setPracticeCursorFrozen(false)
    }

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = statusImage()
        // The status item opens our own dropdown panel instead of a system
        // menu; see StatusDropdownPanel for why.
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        statusItem = item

        // Title + switch, then the page tiles. Both are custom views so the
        // dropdown reads as EdgePilot's own surface rather than a bare list.
        let titleView = StatusMenuTitleView(width: StatusDropdownView.preferredWidth)
        titleView.onToggle = { [weak self] on in self?.setInputFromMenu(on) }
        statusMenuTitleView = titleView

        let tilesView = StatusMenuTilesView(width: StatusDropdownView.preferredWidth)
        tilesView.onSelect = { [weak self] page in
            self?.hideStatusDropdown()
            self?.showPageFromMenu(page)
        }
        statusMenuTilesView = tilesView

        let dropdown = StatusDropdownView(titleView: titleView, tilesView: tilesView)
        dropdown.onTogglePractice = { [weak self] in
            self?.hideStatusDropdown()
            self?.togglePracticeFromMenu()
        }
        dropdown.onOpen = { [weak self] in
            self?.hideStatusDropdown()
            self?.openMainWindow()
        }
        dropdown.onAbout = { [weak self] in
            self?.hideStatusDropdown()
            NSApp.orderFrontStandardAboutPanel(nil)
        }
        dropdown.onQuit = { [weak self] in
            self?.hideStatusDropdown()
            NSApp.terminate(nil)
        }
        practiceRow = dropdown.practiceRow

        let cardSize = NSSize(width: dropdown.bounds.width,
                              height: dropdown.bounds.height + StatusDropdownMaterial.beakHeight)
        let margins = StatusDropdownMaterial.shadowMargin
        let panelSize = NSSize(width: cardSize.width + margins.left + margins.right,
                               height: cardSize.height + margins.top + margins.bottom)
        let panel = StatusDropdownPanel(contentRect: NSRect(origin: .zero, size: panelSize))
        let material = StatusDropdownMaterial(frame: NSRect(
            x: margins.left, y: margins.bottom, width: cardSize.width, height: cardSize.height))
        material.material = .menu
        // Sample the material's own appearance rather than the backdrop:
        // behindWindow glass turns dark when a dark app is behind the panel,
        // while the palette-pinned labels stay dark, so the dropdown became
        // unreadable over a full-screen video. withinWindow keeps the glass
        // consistent with the appearance the text resolves against.
        material.blendingMode = .withinWindow
        material.state = .active
        dropdown.frame = NSRect(x: margins.left, y: margins.bottom,
                                width: cardSize.width,
                                height: dropdown.bounds.height)
        // Palette tint between glass and content. It lives in the wrapper
        // (above the material, below the dropdown) with its own card mask:
        // inside the material hierarchy the tint rides the vibrancy
        // emphasis and visibly strengthens only when the app activates
        // (e.g. after clicking a row), which read as "tint appears late".
        let tintView = NSView(frame: NSRect(x: margins.left, y: margins.bottom,
                                            width: cardSize.width, height: cardSize.height))
        tintView.wantsLayer = true
        let tintMask = CAShapeLayer()
        tintMask.fillColor = NSColor.black.cgColor
        tintMask.frame = tintView.bounds
        tintView.layer?.mask = tintMask
        statusDropdownTintView = tintView
        // The shadow lives on a plain wrapper's layer (path = card+beak):
        // the material's own layer is masked, and a mask would clip the
        // shadow with it. The wrapper also avoids the contentView frame
        // reset entirely — it fills the panel, the material stays inset.
        let wrapper = NSView(frame: NSRect(origin: .zero, size: panelSize))
        wrapper.wantsLayer = true
        wrapper.layer?.shadowColor = NSColor.black.cgColor
        wrapper.layer?.shadowOpacity = 0.32
        wrapper.layer?.shadowRadius = 14
        wrapper.layer?.shadowOffset = CGSize(width: 0, height: -3)
        wrapper.addSubview(material)
        wrapper.addSubview(tintView)
        wrapper.addSubview(dropdown)
        panel.contentView = wrapper
        statusDropdown = panel
        statusDropdownMaterial = material
        statusDropdownShadowLayer = wrapper.layer
        updateDropdownTint()

        updateStatusItem()
    }

    @objc private func statusItemClicked() {
        if statusDropdownOpen {
            hideStatusDropdown()
        } else {
            showStatusDropdown()
        }
    }

    private func showStatusDropdown() {
        guard let panel = statusDropdown,
              let material = statusDropdownMaterial,
              let button = statusItem?.button,
              let buttonWindow = button.window else { return }
        // Refresh first so the practice row and the switch match live state.
        updateStatusItem()
        statusMenuTilesView?.setSelectedPage("")
        let onScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let margins = StatusDropdownMaterial.shadowMargin
        var frame = panel.frame
        // Centred on the icon, like the edge/corner popovers. The left and
        // right margins are equal, so centring the panel centres the card;
        // vertically the card's top (beak tip) sits 6 pt below the icon.
        frame.origin = NSPoint(x: onScreen.midX - frame.width / 2,
                               y: onScreen.minY - 6 - frame.height + margins.top)
        if let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame {
            let margin: CGFloat = 6
            frame.origin.x = min(max(frame.origin.x, visible.minX + margin),
                                 visible.maxX - frame.width - margin)
            frame.origin.y = max(frame.origin.y, visible.minY + margin)
        }
        // The beak points at the icon even after the panel is nudged inward
        // to stay on screen; the material keeps it clear of the corners.
        material.beakCenterX = onScreen.midX - frame.origin.x - margins.left
        material.layoutSubtreeIfNeeded()
        // Point the shaped shadow and tint mask at the card's current
        // beak position.
        if let shadowLayer = statusDropdownShadowLayer {
            var offset = CGAffineTransform(translationX: margins.left, y: margins.bottom)
            shadowLayer.shadowPath = material.cardPath().copy(using: &offset)
        }
        if let tintMask = statusDropdownTintView?.layer?.mask as? CAShapeLayer {
            tintMask.path = material.cardPath()
        }
        // Re-apply the tint on every open so it always reflects the current
        // palette (creation/first-open can precede the first palette sample).
        updateDropdownTint()
        panel.setFrame(frame, display: true)
        // A live-wallpaper overlay can place the main window one level above
        // the status-bar panels. Keep the menu dropdown above that lift.
        panel.level = NSWindow.Level(rawValue: max(
            NSWindow.Level.statusBar.rawValue, window.level.rawValue + 1))
        // A close may still be fading out; put it back to full opacity
        // immediately rather than letting the old fade win.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()
        statusDropdownOpen = true
        animateStatusDropdownIn()
        beginDropdownMonitors()
    }

    private func hideStatusDropdown() {
        endDropdownMonitors()
        guard let panel = statusDropdown, panel.isVisible else { return }
        statusDropdownOpen = false
        statusDropdownMaterial?.layer?.removeAnimation(forKey: "dropIn")
        statusDropdownShadowLayer?.removeAnimation(forKey: "dropIn")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        // Fade the window, not just its content layer. The layer fade left the
        // window shadow at full strength and then cut it off at `orderOut`,
        // which is the pop at the end of the close; window alpha takes the
        // shadow with it.
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.13
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.statusDropdownOpen else { return }
            self.statusDropdown?.orderOut(nil)
            self.statusDropdown?.alphaValue = 1
        })
    }

    /// Grows out of the beak and fades in, the same motion an NSPopover uses
    /// for the edge/corner popovers.
    private func animateStatusDropdownIn() {
        guard let material = statusDropdownMaterial,
              let layer = material.layer else { return }
        layer.removeAnimation(forKey: "dropOut")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let beak = material.beakOrigin
        // CALayer applies `transform` around the anchor point, so express the
        // beak in that space before composing translate/scale/translate.
        let anchor = CGPoint(x: material.bounds.width * layer.anchorPoint.x,
                             y: material.bounds.height * layer.anchorPoint.y)
        let offset = CGPoint(x: beak.x - anchor.x, y: beak.y - anchor.y)
        var transform = CATransform3DMakeTranslation(offset.x, offset.y, 0)
        transform = CATransform3DScale(transform, 0.96, 0.96, 1)
        transform = CATransform3DTranslate(transform, -offset.x, -offset.y, 0)
        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = NSValue(caTransform3D: transform)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.16
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "dropIn")
        // The shaped shadow lives on the wrapper layer; fade it in sync so
        // it never appears ahead of the card.
        if let shadowLayer = statusDropdownShadowLayer {
            let shadowFade = CABasicAnimation(keyPath: "opacity")
            shadowFade.fromValue = 0
            shadowFade.duration = 0.16
            shadowFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shadowLayer.add(shadowFade, forKey: "dropIn")
        }
    }

    private func beginDropdownMonitors() {
        endDropdownMonitors()
        // A click in any other app dismisses, like a real menu — except on
        // the status icon itself, which toggles in `statusItemClicked`.
        // The global monitor runs before the item's action, so hiding there
        // would flip the open flag and turn a close-click into a re-open.
        dropdownGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return }
                if let button = self.statusItem?.button, let buttonWindow = button.window {
                    let frame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
                    let location = NSEvent.mouseLocation
                    if frame.contains(location) { return }
                    // With the menu bar auto-hidden (full screen), the
                    // button's window slides off-screen and its converted
                    // frame no longer covers the click. Menu-bar clicks
                    // are always in the top strip of that screen, so widen
                    // the exemption to the strip at the button's x-range.
                    if let screen = buttonWindow.screen ?? NSScreen.main,
                       location.x >= frame.minX - 4, location.x <= frame.maxX + 4,
                       location.y >= screen.frame.maxY - 44 { return }
                }
                DispatchQueue.main.async { self.hideStatusDropdown() }
            }
        dropdownLocalMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
                guard let self, let panel = self.statusDropdown, panel.isVisible else {
                    return event
                }
                if event.type == .keyDown {
                    if event.keyCode == 53 { self.hideStatusDropdown(); return nil }
                    return event
                }
                if event.window === panel { return event }
                // The icon toggles the dropdown itself in `statusItemClicked`.
                if event.window === self.statusItem?.button?.window { return event }
                self.hideStatusDropdown()
                return event
            }
    }

    private func endDropdownMonitors() {
        if let dropdownGlobalMonitor { NSEvent.removeMonitor(dropdownGlobalMonitor) }
        dropdownGlobalMonitor = nil
        if let dropdownLocalMonitor { NSEvent.removeMonitor(dropdownLocalMonitor) }
        dropdownLocalMonitor = nil
    }

    /// Tints the dropdown glass with the current palette accent. The tint
    /// sits under the content, so text contrast is unchanged; alpha is a
    /// touch stronger in dark mode. (The menu-bar icon itself is untinted.)
    private func updateDropdownTint() {
        let alpha: CGFloat = AppTheme.current.isDark ? 0.12 : 0.10
        statusDropdownTintView?.layer?.backgroundColor =
            Ink.accent.withAlphaComponent(alpha).cgColor
    }

    private func updateStatusItem() {
        statusItem?.button?.image = statusImage()
        statusItem?.button?.toolTip = {
            if inputEnabled {
                return practiceModeEnabled ? "EdgePilot: input on (practice)" : "EdgePilot: input on"
            }
            return practiceModeEnabled ? "EdgePilot: input off (practice)" : "EdgePilot: input off"
        }()
        practiceRow?.title = practiceModeEnabled ? "Exit practice mode" : "Practice mode"
        let name = activeProfileBundleIdentifier
            .flatMap { appProfiles[$0]?.applicationName } ?? "Default"
        statusMenuTitleView?.update(active: inputEnabled,
                                    practice: practiceModeEnabled,
                                    profile: "Profile: \(name)")
        // Do not preselect a tile: the dropdown is a launcher, not a state
        // display, and a tinted Trackpad tile read as if it had been clicked.
    }

    private func setInputFromMenu(_ on: Bool) {
        guard on != inputEnabled else { return }
        toggleInput()
    }

    private func statusImage() -> NSImage? {
        // The original split mark: practice keeps its hand glyph so the
        // always-visible icon says "you're rehearsing, nothing is being
        // applied" at a glance.
        let name = practiceModeEnabled
            ? "hand.tap.fill"
            : (inputEnabled ? "rectangle.split.2x2.fill" : "rectangle.split.2x2")
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "EdgePilot")
        image?.isTemplate = true
        return image
    }

    @objc private func togglePracticeFromMenu() {
        setPracticeMode(!practiceModeEnabled)
        updateStatusItem()
    }

    @objc func showTrackpadFromMenu() { showPageFromMenu("Trackpad") }
    @objc func showAppsFromMenu() { showPageFromMenu("Apps") }
    @objc func showSettingsFromMenu() { showPageFromMenu("Settings") }

    private func showPageFromMenu(_ page: String) {
        statusMenuTilesView?.setSelectedPage(page)
        openPage(page)
        presentMainWindow()
    }

    @objc func showHelpFromMenu() {
        showThemedMessage(title: "EdgePilot Help", message: """
        Press the input shortcut to turn edge controls on. Swipe along a trackpad edge to use its assigned action; double-tap a corner for its corner action.

        Choose which app's controls you are editing at the top of Trackpad. Assignments are saved automatically and switch when that app becomes active.

        Media and volume controls need Accessibility permission. The pointer fallback, used only when raw trackpad access is unavailable, also needs Input Monitoring.
        """)
    }

    @objc private func openMainWindow() {
        presentMainWindow()
    }

    /// Width is locked (min == max == default), but fitting-size growth
    /// from long page content (How to Use labels) can still resize the
    /// window programmatically; clamp every resize to the same width.
    /// Height stays free-form.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: 1100, height: frameSize.height)
    }

    /// Zoom keeps the window's width and grows it to the screen's full visible
    /// height, preserving the top edge. This is the vertical "plus" behaviour
    /// used by System Settings now that full screen is disabled.
    /// A page whose fitting width overshoots can still grow the window
    /// programmatically, bypassing both min/max and the resize delegate.
    /// Pull the width back to the locked 1100 while keeping the left edge
    /// fixed, so the window never jumps to the right.
    private func normalizeWindowWidth() {
        guard window != nil else { return }
        let frame = window.frame
        guard abs(frame.width - 1100) > 0.5 else { return }
        var normalized = frame
        normalized.size.width = 1100
        window.setFrame(normalized, display: true)
        Log.lifecycle("Normalised window width \(Int(frame.width)) → 1100")
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        // Explicit toggle: remember the frame from before zooming so a
        // second click on the green button restores exactly that size and
        // position, instead of AppKit guessing from frame equality.
        let current = window.frame
        func sameFrame(_ a: NSRect, _ b: NSRect) -> Bool {
            abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1
                && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
        }
        if let zoomed = zoomedFrame, sameFrame(current, zoomed), let saved = preZoomFrame {
            zoomedFrame = nil
            preZoomFrame = nil
            Log.lifecycle("Unzoom to saved frame \(saved)")
            return saved
        }
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? newFrame
        var frame = current
        let top = frame.maxY
        frame.size.height = visible.height
        frame.origin.y = top - frame.height
        if frame.origin.y < visible.minY { frame.origin.y = visible.minY }
        if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        preZoomFrame = current
        zoomedFrame = frame
        Log.lifecycle("Zoom to standard frame \(frame) (saved \(current))")
        return frame
    }

    private func buildWindow() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.background.cgColor
        window.contentView = root

        let side = makeSidebar()
        root.addSubview(side)
        side.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            side.leadingAnchor.constraint(equalTo: root.leadingAnchor), side.topAnchor.constraint(equalTo: root.topAnchor),
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor), side.widthAnchor.constraint(equalToConstant: 236)
        ])

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .allowed
        scroll.borderType = .noBorder
        scroll.contentView.drawsBackground = false
        root.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: side.trailingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        // Pages are laid out top-down from the document view. A flipped
        // document keeps the page at the top, and the low-priority height
        // match keeps short pages centred in the viewport without clipping
        // long ones.
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        content = document
        // Cap the page column at 1100 pt and centre it, so very wide (or
        // full-screen) windows don't stretch cards edge-to-edge; the
        // near-required width match yields to the cap when the viewport
        // is wider than it.
        let widthMatch = document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        widthMatch.priority = NSLayoutConstraint.Priority(rawValue: 999)
        NSLayoutConstraint.activate([
            document.centerXAnchor.constraint(equalTo: scroll.contentView.centerXAnchor),
            document.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(lessThanOrEqualTo: scroll.contentView.trailingAnchor),
            document.widthAnchor.constraint(lessThanOrEqualToConstant: 1100),
            widthMatch,
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor)
        ])
        let viewportHeight = document.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor)
        viewportHeight.priority = .defaultLow
        viewportHeight.isActive = true
        openPage(selectedPage)
        // The page rebuild replaces the sidebar status fields; repaint them so
        // a palette change cannot leave practice or input state stale.
        updateInputStatus()
    }

    private func makeSidebar() -> NSView {
        // The sidebar is the functional layer, so it gets the real system
        // material. Content below stays opaque.
        let side = NSVisualEffectView()
        side.material = .sidebar
        // Blend inside the window rather than sampling the desktop, so the
        // sidebar stays consistent over any wallpaper.
        side.blendingMode = .withinWindow
        side.state = .followsWindowActiveState
        side.appearance = NSAppearance(named: AppTheme.current.appearance)

        // A translucent tint brings the system material to the selected
        // palette: deep green-black in dark, near-white in light.
        let tint = NSView()
        tint.wantsLayer = true
        tint.layer?.backgroundColor = Ink.sidebarTint.cgColor
        add(tint, to: side, constraints: [
            tint.leadingAnchor.constraint(equalTo: side.leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            tint.topAnchor.constraint(equalTo: side.topAnchor),
            tint.bottomAnchor.constraint(equalTo: side.bottomAnchor)
        ])

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = Ink.stroke.cgColor
        add(divider, to: side, constraints: [
            divider.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            divider.topAnchor.constraint(equalTo: side.topAnchor),
            divider.bottomAnchor.constraint(equalTo: side.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1)
        ])

        let brandIcon = NSImageView()
        brandIcon.image = NSApp.applicationIconImage
            ?? NSImage(systemSymbolName: "rectangle.split.2x2.fill", accessibilityDescription: "EdgePilot")
        brandIcon.imageScaling = .scaleProportionallyUpOrDown
        brandIcon.widthAnchor.constraint(equalToConstant: 30).isActive = true
        brandIcon.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let brandName = label("EdgePilot", size: 15, color: Ink.primary, weight: .semibold)
        let brandCaption = NSTextField(labelWithString: "TRACKPAD CONTROLS")
        brandCaption.attributedStringValue = NSAttributedString(
            string: "TRACKPAD CONTROLS",
            attributes: [.font: Ink.type(10, .medium), .foregroundColor: Ink.faint, .kern: 1.1]
        )
        let brandText = vertical([brandName, brandCaption], spacing: 1)
        let brand = horizontal([brandIcon, brandText], spacing: 10)
        add(brand, to: side, constraints: [
            brand.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 20),
            brand.trailingAnchor.constraint(lessThanOrEqualTo: side.trailingAnchor, constant: -14),
            brand.topAnchor.constraint(equalTo: side.topAnchor, constant: 52),
            brand.heightAnchor.constraint(equalToConstant: 34)
        ])

        let nav = vertical([], spacing: 4)
        let sections: [(String, [(String, String, String)])] = [
            ("CONTROLS", [("Trackpad", "rectangle.split.2x2", "1"),
                          ("Apps", "square.stack.3d.up", "2")]),
            ("GESTURES", [("Gestures", "hand.tap", "3"),
                          ("Devices", "display", "4")]),
            ("PREFERENCES", [("Settings", "gearshape", ","),
                             ("How to Use", "questionmark.circle", "5")])
        ]
        for (sectionIndex, (section, items)) in sections.enumerated() {
            if sectionIndex > 0 {
                let spacerView = NSView()
                spacerView.heightAnchor.constraint(equalToConstant: 8).isActive = true
                nav.addArrangedSubview(spacerView)
            }
            let header = eyebrow(section)
            nav.addArrangedSubview(header)
            for (name, icon, key) in items {
                let button = SidebarButton(title: "", target: self, action: #selector(navigate(_:)))
                button.identifier = NSUserInterfaceItemIdentifier(name)
                button.configure(symbolIcon: icon, name: name)
                button.isBordered = false
                button.wantsLayer = true
                button.layer?.cornerRadius = 9
                button.layer?.cornerCurve = .continuous
                button.focusRingType = .exterior
                button.toolTip = "\(name) (⌘\(key))"
                button.heightAnchor.constraint(equalToConstant: 36).isActive = true
                button.isSelected = name == selectedPage
                navButtons[name] = button
                nav.addArrangedSubview(button)
                button.widthAnchor.constraint(equalTo: nav.widthAnchor).isActive = true
            }
        }
        add(nav, to: side, constraints: [
            nav.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            nav.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            nav.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 32)
        ])

        let statusWrap = NSView()
        statusWrap.wantsLayer = true
        statusWrap.layer?.backgroundColor = Ink.inset.cgColor
        statusWrap.layer?.cornerRadius = 12
        statusWrap.layer?.cornerCurve = .continuous
        statusWrap.layer?.borderWidth = 1
        statusWrap.layer?.borderColor = Ink.stroke.cgColor

        let statusTitle = label("Input", size: 12, color: Ink.primary, weight: .semibold)
        let toggle = ThemedSwitch()
        toggle.state = inputEnabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleInputFromSwitch(_:))
        toggle.controlSize = .small
        toggle.setAccessibilityLabel("Edge controls")
        inputSwitch = toggle
        let switchRow = horizontal([statusTitle, spacer(), toggle], spacing: 8)
        add(switchRow, to: statusWrap, constraints: [
            switchRow.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 13),
            switchRow.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -11),
            switchRow.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 11)
        ])

        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.backgroundColor = Ink.faint.cgColor
        statusDot.layer?.cornerRadius = 3
        statusDot.widthAnchor.constraint(equalToConstant: 6).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 6).isActive = true
        inputStatusDot = statusDot
        inputStatus = label("Off — \(hotkey.shortcut.hint) to start", size: 11, color: Ink.muted)
        inputStatus.lineBreakMode = .byWordWrapping
        inputStatus.maximumNumberOfLines = 2
        add(statusDot, to: statusWrap, constraints: [
            statusDot.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 14),
            statusDot.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 41)
        ])
        add(inputStatus, to: statusWrap, constraints: [
            inputStatus.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 7),
            inputStatus.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -12),
            inputStatus.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 36)
        ])

        shortcutButton = NSButton(title: "Change shortcut", target: self, action: #selector(editShortcut))
        shortcutButton.isBordered = false
        shortcutButton.font = Ink.type(11, .semibold)
        shortcutButton.contentTintColor = Ink.accent
        shortcutButton.focusRingType = .exterior
        shortcutButton.toolTip = "Change the input shortcut (currently \(hotkey.shortcut.hint))"
        add(shortcutButton, to: statusWrap, constraints: [
            shortcutButton.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 12),
            shortcutButton.bottomAnchor.constraint(equalTo: statusWrap.bottomAnchor, constant: -9)
        ])

        add(statusWrap, to: side, constraints: [
            statusWrap.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            statusWrap.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            statusWrap.bottomAnchor.constraint(equalTo: side.bottomAnchor, constant: -14),
            statusWrap.heightAnchor.constraint(equalToConstant: 104)
        ])
        return side
    }

    /// First-launch hero: the live diagram with an animated demo loop, so
    /// the very first thing a new user does is play with the trackpad map.
    private func showWelcomePage() {
        clearContent()
        let eyebrowLabel = eyebrow("EDGEPILOT")
        let titleLine1 = label("Your trackpad,", size: 40, color: Ink.primary, weight: .bold)
        let titleLine2 = label("upgraded.", size: 40, color: Ink.accent, weight: .bold)
        let tagline = label("Swipe the edges. Tap the corners. Everything happens under your fingers.",
                            size: 15, color: Ink.muted)
        let header = vertical([eyebrowLabel, titleLine1, titleLine2, tagline], spacing: 10)
        header.alignment = .centerX
        add(header, to: content, constraints: [
            header.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            header.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 34),
            header.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 44)
        ])

        let diagram = makeTrackpadMap()
        let diagramWidth = diagram.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -68)
        diagramWidth.priority = NSLayoutConstraint.Priority(499)
        add(diagram, to: content, constraints: [
            diagram.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            diagram.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 34),
            diagram.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -34),
            diagram.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 26),
            diagram.heightAnchor.constraint(equalToConstant: 458),
            diagram.widthAnchor.constraint(lessThanOrEqualToConstant: 700),
            diagramWidth
        ])

        if let surface = diagram.subviews.first(where: { $0 is GradientSurface }) {
            let demo = DemoOverlayView()
            demoOverlay = demo
            add(demo, to: surface, constraints: [
                demo.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
                demo.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
                demo.topAnchor.constraint(equalTo: surface.topAnchor),
                demo.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
            ])
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                demo.progress = 0.12
            } else {
                let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                    guard let self, let demo = self.demoOverlay else { return }
                    self.demoProgress = (self.demoProgress + (1.0 / 30) / 8)
                        .truncatingRemainder(dividingBy: 1)
                    demo.progress = self.demoProgress
                }
                RunLoop.main.add(timer, forMode: .common)
                demoTimer = timer
            }
        }

        let tryButton = pillButton(title: "Try practice mode", action: #selector(welcomeTryPractice), accent: true)
        let exploreButton = pillButton(title: "Start exploring", action: #selector(welcomeDismiss))
        let buttons = horizontal([tryButton, exploreButton], spacing: 12)
        buttons.alignment = .centerY
        add(buttons, to: content, constraints: [
            buttons.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            buttons.topAnchor.constraint(equalTo: diagram.bottomAnchor, constant: 26)
        ])

        let hint = label("Double-tap ⌘ turns gestures on or off · Practice mode changes nothing on your Mac",
                         size: 12, color: Ink.faint)
        add(hint, to: content, constraints: [
            hint.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            hint.topAnchor.constraint(equalTo: buttons.bottomAnchor, constant: 14)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: hint.bottomAnchor, constant: 36).isActive = true
    }

    private func markWelcomeSeen() {
        welcomeSeen = true
        UserDefaults.standard.set(true, forKey: "edgePilotSeenWelcome")
    }

    @objc private func welcomeTryPractice() {
        markWelcomeSeen()
        showingWelcome = false
        setPracticeMode(true)
        openPage("Trackpad")
        if wallpaperThemeEnabled { refreshWallpaperTheme(force: true) }
    }

    @objc private func welcomeDismiss() {
        markWelcomeSeen()
        showingWelcome = false
        openPage("Trackpad")
        if wallpaperThemeEnabled { refreshWallpaperTheme(force: true) }
    }

    @objc private func showWelcomeFromSettings() {
        showingWelcome = true
        showWelcomePage()
    }

    private func showTrackpadPage() {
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
    private func makeTrackpadMap() -> NSView {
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

    private func mapChip() -> NSButton {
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

    private func refreshTrackpad() {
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
            button.toolTip = "\(subject) — \(corner.rawValue) corner, \(tapText.lowercased()). Click to change."
            button.setAccessibilityLabel("\(corner.rawValue), \(spoken)")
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
    private func refreshChipMeters() {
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
                let steps = appSwitcherActive ? min(7, abs(appSwitcherNetSteps)) : 0
                rail.style = .steps(steps)
            case .media, .nextWindow, .previousWindow, .snippet, .emoji, .dictation, .off:
                rail.style = .meter(0)
            }
        }
    }

    @objc private func editEdge(_ sender: NSButton) {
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

    @objc private func editCorner(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let corner = TrackpadCorner.allCases.first(where: { $0.rawValue == raw }) else { return }
        popoverEdge = nil
        popoverCorner = corner
        // Tap count first, as a segmented choice: it decides how this corner
        // fires at all (one quick touch vs two), so it sits above the
        // action list it applies to.
        let requiredTaps = cornerTapCounts[corner] ?? 2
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
        var rows: [NSView] = [tapHeader, segmentRow, actionsHeader]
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
    private func popoverRow(symbol name: String, title: String, selected: Bool,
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

    private func presentPopover(rows: [NSView], anchor: NSView, preferredEdge: NSRectEdge,
                                highlightsAnchor: Bool = true) {
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.appearance = NSAppearance(named: AppTheme.current.appearance)
        popover.delegate = self
        // 30 pt rows: at 34 the 9-row edge list anchored below the top
        // chip spilled past the panel's bottom border over the
        // activation-key note underneath.
        popover.contentSize = NSSize(width: 246, height: CGFloat(rows.count) * 30 + 16)

        let container = NSView(frame: NSRect(origin: .zero, size: popover.contentSize))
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

    /// Small callout behind the ⓘ next to the Theme picker. Auto is
    /// deliberately lazy (sampling timer plus the palette guard), so the
    /// delay is worth stating plainly instead of leaving it a mystery.
    /// Bubble copy follows the Spaces answer: periodic sampling (Yes) can
    /// lag by seconds; event-only sampling (No) updates on the events below.
    private var themeTimingMessage: String {
        wallpapersPerSpace
            ? "The Auto theme can take 5–10 seconds to apply."
            : "One picture everywhere: Auto updates within seconds of a wallpaper change, and on launch or activation."
    }

    @objc private func showThemeTimingInfo(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil

        let message = themeTimingMessage
        let width: CGFloat = 212
        let inset: CGFloat = 12
        let textWidth = width - inset * 2
        let font = Ink.type(11.5)
        let attributed = NSAttributedString(
            string: message,
            attributes: [.font: font, .foregroundColor: Ink.primary])
        let measured = attributed.boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        // Tight to the measured glyphs: the earlier +16/+24 padding left a
        // visible empty band under the second line.
        let textHeight = ceil(measured.height) + 2
        let height = textHeight + 20

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let text = NSTextField(frame: NSRect(x: inset, y: 10, width: textWidth, height: textHeight))
        text.isEditable = false
        text.isSelectable = false
        text.isBordered = false
        text.drawsBackground = false
        text.attributedStringValue = attributed
        text.lineBreakMode = .byWordWrapping
        text.maximumNumberOfLines = 0
        container.addSubview(text)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.appearance = NSAppearance(named: AppTheme.current.appearance)
        popover.delegate = self
        popover.contentSize = NSSize(width: width, height: height)
        let controller = NSViewController()
        controller.view = container
        popover.contentViewController = controller

        activePopover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    private func highlightChip(_ chip: NSView?) {
        activeChip?.layer?.backgroundColor = Ink.chip.cgColor
        activeChip?.layer?.borderColor = Ink.stroke.cgColor
        activeChip?.layer?.borderWidth = 1
        chip?.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.13).cgColor
        chip?.layer?.borderColor = Ink.accent.cgColor
        chip?.layer?.borderWidth = 1.5
        activeChip = chip
    }

    private func preferredPopoverEdge(for edge: Edge) -> NSRectEdge {
        switch edge {
        case .top: .maxY
        case .bottom: .minY
        case .left: .maxX
        case .right: .minX
        }
    }

    private func preferredPopoverEdge(for corner: TrackpadCorner) -> NSRectEdge {
        switch corner {
        case .northWest, .northEast: .minY
        case .southWest, .southEast: .maxY
        }
    }

    @objc private func chooseEdgeAction(_ sender: NSButton) {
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

    @objc private func showSecondaryPopover(_ sender: NSButton) {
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

    @objc private func goBackToEdgeActions(_ sender: NSButton) {
        guard let edge = popoverEdge, let chip = edgeButtons[edge] else { return }
        editEdge(chip)
    }

    @objc private func chooseSecondaryAction(_ sender: NSButton) {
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

    private func showEdgeApplicationMenu(for edge: Edge) {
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

    @objc private func chooseEdgeApplication(_ sender: NSMenuItem) {
        guard let edge = pendingApplicationEdge,
              let path = sender.representedObject as? String else { return }
        pendingApplicationEdge = nil
        assignEdgeApplication(path, to: edge)
    }

    @objc private func chooseEdgeApplicationOther(_ sender: NSMenuItem) {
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

    private func assignEdgeApplication(_ path: String, to edge: Edge) {
        edgeApplications[edge] = path
        secondaryAssignments[edge] = .openApp
        persistEdgeExtras()
        persistSecondaryAssignments()
        refreshTrackpad()
        Log.lifecycle("Edge \(edge.rawValue) secondary opens \(path)")
    }

    @objc private func chooseCornerAction(_ sender: NSButton) {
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

    @objc private func chooseCornerTapCount(_ sender: NSButton) {
        guard let corner = popoverCorner else { return }
        cornerTapCounts[corner] = sender.tag
        rawTouchMonitor.cornerRequiredTaps = cornerTapCounts
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: cornerTapCounts.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotCornerTapCounts")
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
    private func separateTrackActions(assigned action: CornerAction, to corner: TrackpadCorner) {
        guard let sibling = action.trackSibling,
              let siblingCorner = cornerAssignments.first(where: { $0.value == sibling })?.key,
              siblingCorner.isLeft == corner.isLeft else { return }
        let destination = siblingCorner.mirrored
        let displaced = cornerAssignments[destination] ?? .off
        cornerAssignments[destination] = sibling
        cornerAssignments[siblingCorner] = displaced
        inputStatus.stringValue = "Moved \(sibling.title) to \(destination.rawValue.lowercased())"
    }

    private func showApplicationMenu(for corner: TrackpadCorner) {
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

    @objc private func chooseCornerApplication(_ sender: NSMenuItem) {
        guard let corner = pendingApplicationCorner,
              let path = sender.representedObject as? String else { return }
        pendingApplicationCorner = nil
        assignApplication(path, to: corner)
    }

    @objc private func chooseCornerApplicationOther(_ sender: NSMenuItem) {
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

    private func assignApplication(_ path: String, to corner: TrackpadCorner) {
        cornerApplications[corner] = path
        cornerAssignments[corner] = .application
        persistCurrentSettings()
        refreshTrackpad()
        Log.lifecycle("Corner \(corner.rawValue) opens \(path)")
    }

    /// Every top-level app bundle in the usual application folders, with
    /// duplicate bundle identifiers collapsed so menus do not list two copies.
    private func installedApplications() -> [(name: String, url: URL)] {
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

    private static func applicationName(forBundleID bundleIdentifier: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return applicationName(for: url.path)
        }
        return bundleIdentifier
    }

    private static func applicationName(for path: String) -> String {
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
    }

    private func persistCurrentSettings() {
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

    private func persistProfiles() {
        guard let data = try? JSONEncoder().encode(appProfiles) else { return }
        UserDefaults.standard.set(data, forKey: profilesStorageKey)
    }

    private func loadDefaultSettings() {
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
            .northWest: .showDesktop, .northEast: .calculator, .southWest: .volume, .southEast: .off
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

    @objc private func activeApplicationChanged(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        // Coming back to EdgePilot itself also resumes (it is never blocked).
        guard application.bundleIdentifier != Bundle.main.bundleIdentifier else {
            updateBlacklistState(for: nil)
            return
        }

        // Retain the last Space where EdgePilot was in front when the user
        // switches Spaces, but not when they choose another app on that same
        // Space. Ignore the temporary focus change from our policy toggle.
        if hideFromDock, !hideFromDockPolicyTransition,
           lastKeySpaceID == WallpaperTheme.activeSpaceID() {
            lastKeySpaceID = nil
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

    private func refreshForActiveProfile() {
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

    private func makeAppSelectionCard() -> NSView {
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
    @objc private func showPresetMenu(_ sender: NSButton) {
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
    @objc private func selectPresetFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)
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

    private func applyBuiltInPreset(id: String) {
        let preset = builtInPresets[id] ?? Self.seedBuiltInPresets()[id]
        guard let preset else { return }
        applyPresetNow(name: preset.name, edges: Self.edgeActions(from: preset.edges),
                       sensitivity: preset.sensitivity)
    }

    private func applyPresetNow(name: String, edges: [Edge: EdgeAction], sensitivity newSensitivity: Double) {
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
    @objc private func showAppPopover(_ sender: NSButton) {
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

    @objc private func selectAppFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)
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

    @objc private func showAppMenu(_ sender: NSButton) {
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

    @objc private func selectAppFromMenu(_ sender: NSMenuItem) {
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

    private static func edgeActions(from values: [String: String]) -> [Edge: EdgeAction] {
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
    private static let retiredEdgeActions: Set<String> = [
        "Next / previous track", "Play / pause", "Scroll",
        // Snapping and Open App now live in the Option/hold secondary list.
        "Snap Window Left", "Snap Window Right", "Open app"
    ]

    private static func cornerActions(from values: [String: String]) -> [TrackpadCorner: CornerAction] {
        var result: [TrackpadCorner: CornerAction] = [
            .northWest: .showDesktop, .northEast: .calculator, .southWest: .volume, .southEast: .off
        ]
        for corner in TrackpadCorner.allCases {
            if let rawAction = values[corner.rawValue], let action = CornerAction(rawValue: rawAction) {
                result[corner] = action
            }
        }
        return result
    }

    private static func cornerApplications(from values: [String: String]?) -> [TrackpadCorner: String] {
        guard let values else { return [:] }
        var result: [TrackpadCorner: String] = [:]
        for corner in TrackpadCorner.allCases {
            if let path = values[corner.rawValue] ?? values[corner.legacyName] {
                result[corner] = path
            }
        }
        return result
    }

    private func runCornerAction(_ corner: TrackpadCorner) {
        guard let action = cornerAssignments[corner] else { return }
        lastGestureAt = Date()
        if practiceModeEnabled {
            inputStatus.stringValue = "Practice: \(action.title)"
            inputHUD.showMessage(action.title, symbolName: action.symbol)
            return
        }
        switch action {
        case .showDesktop:
            inputStatus.stringValue = postShowDesktopShortcut() ? "Show Desktop" : "Could not trigger Show Desktop"
        case .calculator:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calculator.app"))
            inputStatus.stringValue = "Calculator"
        case .application:
            guard let path = cornerApplications[corner] else {
                inputStatus.stringValue = "Choose an app for this corner"
                return
            }
            let name = Self.applicationName(for: path)
            if !FileManager.default.fileExists(atPath: path) {
                inputStatus.stringValue = "\(name) could not be found"
            } else if NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
                inputStatus.stringValue = "Opened \(name)"
            } else {
                inputStatus.stringValue = "Could not open \(name)"
            }
        case .missionControl:
            if DockCommand.send("com.apple.expose.awake") {
                inputStatus.stringValue = "Mission Control"
            } else {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"),
                    configuration: NSWorkspace.OpenConfiguration())
                inputStatus.stringValue = "Mission Control"
            }
        case .appExpose:
            inputStatus.stringValue = postApplicationWindows() ? "App Exposé" : "Allow Accessibility for App Exposé"
        case .lockScreen:
            lockScreen()
            inputStatus.stringValue = "Locked"
        case .screenshot:
            inputStatus.stringValue = takeScreenshot() ?? "Allow Accessibility for screenshots"
        case .sleepDisplay:
            sleepDisplay()
            inputStatus.stringValue = "Display sleeping"
        case .micMute:
            if let muted = SystemActions.toggleInputMute() {
                inputStatus.stringValue = muted ? "Microphone muted" : "Microphone on"
            } else {
                inputStatus.stringValue = "No microphone volume control"
            }
        case .volume:
            toggleMute(position: volumeControlEdge)
        case .previousTrack:
            if MediaActions.skip(forward: false) {
                inputStatus.stringValue = "Previous track"
            } else {
                reportFailure("Allow Accessibility for track keys",
                              symbol: "backward.end.fill", position: .right)
            }
        case .nextTrack:
            if MediaActions.skip(forward: true) {
                inputStatus.stringValue = "Next track"
            } else {
                reportFailure("Allow Accessibility for track keys",
                              symbol: "forward.end.fill", position: .right)
            }
        case .playPause:
            if MediaActions.playPause() {
                inputStatus.stringValue = "Play / pause"
            } else {
                reportFailure("Allow Accessibility for media keys",
                              symbol: "playpause.fill", position: .right)
            }
        case .tileLeft:
            runTiling(.leftHalf, success: "Tiled left", symbol: action.symbol)
        case .tileRight:
            runTiling(.rightHalf, success: "Tiled right", symbol: action.symbol)
        case .maximize:
            runTiling(.maximize, success: "Maximized", symbol: action.symbol)
        case .restoreWindow:
            runTiling(.restore, success: "Window restored", symbol: action.symbol)
        case .off:
            break
        }
    }

    /// Window tiling needs Accessibility and a non-full-screen window; the
    /// failure HUD names whichever is missing.
    private func runTiling(_ target: WindowTiler.Target, success: String, symbol: String) {
        // Tiling EdgePilot itself must keep the green button useful: the
        // frame from before the tile becomes the zoom restore point, so one
        // click returns exactly there instead of zooming from the half frame.
        let tilesOwnWindow = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            == Bundle.main.bundleIdentifier
        let previousFrame = tilesOwnWindow ? window.frame : nil
        if WindowTiler.apply(target) {
            if tilesOwnWindow {
                if target == .restore {
                    preZoomFrame = nil
                    zoomedFrame = nil
                } else if let previousFrame {
                    preZoomFrame = previousFrame
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.zoomedFrame = self.window.frame
                    }
                }
            }
            inputStatus.stringValue = success
        } else {
            reportFailure("Allow Accessibility for window tiling",
                          symbol: symbol, position: .right)
        }
    }

    /// App Exposé is a Dock command; the Control-Down key equivalent only
    /// works with Accessibility consent and is kept as a fallback.
    private func postApplicationWindows() -> Bool {
        if DockCommand.send("com.apple.expose.front.awake") { return true }
        guard AXIsProcessTrusted(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 125, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 125, keyDown: false) else { return false }
        down.flags = .maskControl
        up.flags = .maskControl
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func lockScreen() {
        typealias Lock = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
           let symbol = dlsym(handle, "SACLockScreenImmediate") {
            _ = unsafeBitCast(symbol, to: Lock.self)()
            return
        }
        sleepDisplay()
    }

    /// Post the system screenshot shortcut rather than running
    /// `screencapture`: it follows the person's Screenshot settings (file or
    /// clipboard), display choice, and filename scheme. The capture tool
    /// silently writes nothing when the app lacks Screen Recording permission,
    /// so success is reported only when the shortcut can actually be posted.
    private func takeScreenshot() -> String? {
        guard AXIsProcessTrusted(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 20, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 20, keyDown: false) else {
            Log.failure("Screenshot unavailable: Accessibility not granted")
            return nil
        }
        down.flags = [.maskCommand, .maskShift]
        up.flags = [.maskCommand, .maskShift]
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        let target = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "target")
        Log.input("Screenshot shortcut posted, target \(target ?? "file")")
        return target == "clipboard" ? "Screenshot copied" : "Screenshot saved"
    }

    private func sleepDisplay() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do {
            try process.run()
        } catch {
            Log.failure("Sleep display failed: \(error.localizedDescription)")
        }
    }

    private var volumeControlEdge: Edge {
        Edge.allCases.first(where: { assignments[$0] == .volume }) ?? .right
    }

    private func toggleMute(position: Edge) {
        if currentVolume > 0.001 {
            volumeBeforeMute = currentVolume
            guard SystemActions.setVolume(0) else {
                reportFailure("Output device has no scalar volume control",
                              symbol: "speaker.slash.fill", position: position)
                return
            }
            currentVolume = 0
            UserDefaults.standard.set(0.0, forKey: "edgePilotVolume")
            levelHUD.show(symbol: "speaker.slash.fill", value: 0, position: position)
            inputStatus.stringValue = "Muted"
        } else {
            let target = max(0.05, volumeBeforeMute)
            guard SystemActions.setVolume(target) else {
                reportFailure("Output device has no scalar volume control",
                              symbol: currentOutputSymbol, position: position)
                return
            }
            currentVolume = target
            UserDefaults.standard.set(target, forKey: "edgePilotVolume")
            levelHUD.show(symbol: currentOutputSymbol, value: target, position: position)
            inputStatus.stringValue = "Unmuted"
        }
        refreshChipMeters()
    }

    // MARK: Audio output device

    private func refreshOutputDeviceInfo() {
        if let device = SystemActions.currentOutputDevice() {
            currentOutputName = device.name
            currentOutputSymbol = Self.outputSymbol(for: device)
        }
        if let volume = SystemActions.currentVolume() {
            currentVolume = volume
        }
    }

    private static func outputSymbol(for device: SystemActions.OutputDevice) -> String {
        let name = device.name.lowercased()
        if name.contains("airpod") { return "airpods" }
        if name.contains("headphone") || name.contains("earphone") { return "headphones" }
        if name.contains("display") || name.contains("hdmi") || name.contains("tv") { return "tv" }
        // Bluetooth transport ('blue') with no better hint: headphones icon
        // reads better than a speaker for wireless audio gear.
        if device.transportType == 0x626c7565 { return "headphones" }
        return "speaker.wave.2.fill"
    }

    /// Brightness glyph: a filled sun for the built-in panel, a monitor for
    /// external displays. The symbol alone says which kind of screen is
    /// changing; no display name is needed because the cursor is already
    /// on that screen.
    private static func brightnessSymbol(for id: CGDirectDisplayID) -> String {
        CGDisplayIsBuiltin(id) != 0 ? "sun.max.fill" : "display"
    }

    /// Option-secondary on a volume edge: step to the next output device and
    /// make it the system default, one device per swipe.
    private func switchAudioOutput(position: Edge) {
        let devices = SystemActions.outputDevices()
        guard devices.count > 1 else {
            reportFailure("Only one audio output is available",
                          symbol: currentOutputSymbol, position: position)
            return
        }
        let currentID = SystemActions.currentOutputDevice()?.id
        let index = devices.firstIndex(where: { $0.id == currentID }) ?? -1
        let next = devices[(index + 1) % devices.count]
        guard SystemActions.setDefaultOutputDevice(next.id) else {
            reportFailure("Could not switch audio output", symbol: "speaker.wave.3.fill",
                          position: position)
            return
        }
        refreshOutputDeviceInfo()
        currentVolume = SystemActions.currentVolume() ?? currentVolume
        levelHUD.show(symbol: currentOutputSymbol, value: currentVolume, position: position)
        refreshChipMeters()
        hapticGeneric()
        Log.lifecycle("Switched audio output to \(next.name)")
    }

    // MARK: Haptics

    private func hapticTick(action: EdgeAction, level: Double) {
        // Practice uses the same ticks so sensitivity can be judged by feel;
        // they still respect the Haptics switch.
        guard hapticsEnabled else { return }
        // 1% detents: 5% meant a very slow move changed the level but never
        // crossed a detent, so low volume/brightness swipes felt silent.
        let quantized = (level * 100).rounded() / 100
        guard lastHapticLevels[action] != quantized else { return }
        // A fast swipe changes more than 1% per frame; without a rate cap the
        // trackpad buzzes continuously and the ticks feel much stronger than
        // the old AppKit feedback. Slow drags still tick at every 1% step.
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastHapticAt[action], now - last < 0.03 { return }
        lastHapticAt[action] = now
        lastHapticLevels[action] = quantized
        let atEdge = level <= 0.001 || level >= 0.999
        // Pattern 1 is the lightest actuator click; use it for ordinary steps
        // and reserve 2 for the ends of the range. MTActuator works from a
        // background app, where the public performer was silent.
        let pattern: Int32 = atEdge ? 2 : 1
        guard !rawTouchMonitor.actuateHaptic(pattern) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(
            atEdge ? .generic : .levelChange, performanceTime: .now)
    }

    private func hapticStep() {
        guard hapticsEnabled, !practiceModeEnabled else { return }
        guard !rawTouchMonitor.actuateHaptic(1) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func hapticGeneric() {
        guard hapticsEnabled, !practiceModeEnabled else { return }
        guard !rawTouchMonitor.actuateHaptic(2) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    // MARK: Recently-used app order for the switcher correction

    private func installWorkspaceMRUObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let bundleID = app.bundleIdentifier else { return }
                if name == NSWorkspace.didTerminateApplicationNotification {
                    self.mruBundleIDs.removeAll { $0 == bundleID }
                } else {
                    self.noteFrontmost(bundleID)
                }
            }
            workspaceObservers.append(token)
        }
        if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            noteFrontmost(frontmost)
        }
    }

    private func noteFrontmost(_ bundleID: String) {
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        mruBundleIDs.removeAll { $0 == bundleID }
        mruBundleIDs.insert(bundleID, at: 0)
    }

    /// Regular running apps, most-recently-used first.
    private func orderedBundleIDs() -> [String] {
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
        var ordered = mruBundleIDs.filter { bundleID in
            running.contains { $0.bundleIdentifier == bundleID }
        }
        for app in running {
            guard let bundleID = app.bundleIdentifier else { continue }
            if !ordered.contains(bundleID) { ordered.append(bundleID) }
        }
        // The system switcher puts the current app first; mirror that so the
        // net-step correction maps to the same icon row. EdgePilot itself is
        // included (but not added to the MRU list by noteFrontmost).
        if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           let index = ordered.firstIndex(of: frontmost), index != 0 {
            ordered.remove(at: index)
            ordered.insert(frontmost, at: 0)
        }
        return ordered
    }

    private func postShowDesktopShortcut() -> Bool {
        // Use Dock's Show Desktop command directly. The keyboard shortcut can
        // be disabled in Mission Control settings and posting key events also
        // depends on Accessibility consent, so it is only a fallback.
        if DockCommand.send("com.apple.showdesktop.awake") { return true }

        guard MediaActions.canPostKeys else {
            Log.input("Show Desktop unavailable: Dock command missing and Accessibility not granted")
            return false
        }

        let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys")
        guard let shortcut = hotKeys?["36"] as? [String: Any],
              (shortcut["enabled"] as? NSNumber)?.boolValue == true,
              let value = shortcut["value"] as? [String: Any],
              let parameters = value["parameters"] as? [NSNumber],
              parameters.count >= 3,
              parameters[1].uint32Value <= 127 else {
            Log.input("Show Desktop unavailable: no enabled system shortcut and Dock command missing")
            return false
        }

        let keyCode = CGKeyCode(parameters[1].uint32Value)
        var flags = CGEventFlags(rawValue: UInt64(parameters[2].uintValue))

        // On keyboards that use the top row for hardware controls, F11 needs
        // the Fn modifier to reach the system shortcut.
        if keyCode == 103 && !UserDefaults.standard.bool(forKey: "com.apple.keyboard.fnState") {
            flags.insert(.maskSecondaryFn)
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        Log.input("Posted Show Desktop shortcut, keycode \(keyCode), flags \(flags.rawValue)")
        return true
    }

    private func makeToggleRow() -> NSView {
        let row = horizontal([], spacing: 12)
        row.distribution = .fillEqually
        let items: [(String, String, String, Selector, Bool)] = [
            ("Corner taps", "Tap a corner for a quick action", "hand.tap", #selector(toggleCornerTaps(_:)), cornerTapsEnabled),
            ("Typing guard", "Ignore edge swipes for 1 s after typing", "keyboard", #selector(toggleTypingGuard(_:)), typingGuardEnabled)
        ]
        for (name, detail, icon, action, on) in items {
            let tile = card(radius: 12)
            let iconField = symbol(icon, color: Ink.accent, size: 12)
            iconField.imageAlignment = .alignCenter
            iconField.wantsLayer = true
            iconField.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.12).cgColor
            iconField.layer?.cornerRadius = 7
            let copy = vertical([label(name, size: 12, color: Ink.primary, weight: .semibold),
                                 label(detail, size: 11, color: Ink.muted)], spacing: 2)
            let toggle = ThemedSwitch()
            toggle.state = on ? .on : .off
            toggle.controlSize = .small
            toggle.setAccessibilityLabel(name)
            toggle.target = self
            toggle.action = action
            let line = horizontal([iconField, copy, spacer(), toggle], spacing: 10)
            add(line, to: tile, constraints: [
                line.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 13),
                line.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -12),
                line.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
            ])
            row.addArrangedSubview(tile)
        }
        return row
    }

    @objc private func toggleInput() {
        toggleInput(showFeedback: false)
    }

    /// Starts whichever monitor is available. Shared by the input toggle
    /// and by blacklist resume, so both paths behave identically.
    private func startInputMonitoring() {
        // Real-input mode manages the freeze per gesture; drop any
        // whole-session practice parking first unless Practice mode owns it.
        if !practiceSessionActive { setPracticeCursorFrozen(false) }
        do {
            try rawTouchMonitor.start()
            inputEnabled = true
            usingPointerFallback = false
            Log.input("Raw trackpad monitoring started")
            Log.input(cursorGuard.start() ? "Cursor guard started" : "Cursor guard unavailable (Accessibility required)")
            configureAuxiliaryMonitor()
        } catch {
            Log.input("Raw trackpad monitoring unavailable (\(error)); trying pointer fallback")
            cursorGuard.stop()
            usingPointerFallback = true
            if configureAuxiliaryMonitor() {
                inputEnabled = true
                Log.input("Pointer fallback started")
            } else {
                usingPointerFallback = false
                inputEnabled = false
                requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess
                Log.failure("Pointer fallback failed to start; input monitoring granted: \(!requiresInputMonitoring)")
                inputStatus.stringValue = requiresInputMonitoring
                    ? "Allow Input Monitoring for fallback"
                    : "Pointer fallback could not start"
                inputSettingsButton?.isHidden = false
            }
        }
    }

    /// Monitoring for rehearsal only. Practice calls this when the user's
    /// input switch is off, so the previews show up without arming real
    /// gestures; stopping practice or turning input on takes over cleanly.
    private func startPracticeMonitoring() {
        guard !inputEnabled, !practiceMonitoring else { return }
        do {
            try rawTouchMonitor.start()
            practiceMonitoring = true
            usingPointerFallback = false
            Log.input("Practice monitoring started with input off")
            Log.input(cursorGuard.start() ? "Cursor guard started" : "Cursor guard unavailable (Accessibility required)")
            configureAuxiliaryMonitor()
        } catch {
            Log.input("Practice monitoring unavailable (\(error)); trying pointer fallback")
            usingPointerFallback = true
            if configureAuxiliaryMonitor() {
                practiceMonitoring = true
                Log.input("Practice pointer fallback started")
            } else {
                usingPointerFallback = false
                practiceMonitoring = false
                requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess
                Log.failure("Practice fallback failed to start")
            }
        }
        updateInputStatus()
        updateStatusItem()
    }

    private func stopPracticeMonitoring() {
        guard practiceMonitoring, !inputEnabled else { return }
        rawTouchMonitor.stop()
        pointerMonitor.stop()
        practiceMonitoring = false
        usingPointerFallback = false
        requiresInputMonitoring = false
        setPracticeCursorFrozen(false)
        cursorGuard.stop()
        Log.input("Practice monitoring stopped")
        updateInputStatus()
        updateStatusItem()
    }

    /// Parks the pointer immediately for a Practice session, which also
    /// covers started-with-input-on and restored-from-defaults launches.
    private func freezePracticeCursorIfNeeded() {
        guard practiceSessionActive, !showingWelcome,
              window.isKeyWindow, !usingPointerFallback,
              inputEnabled || practiceMonitoring else { return }
        setPracticeCursorFrozen(true)
    }

    /// Practice draws the finger on the pad while the same finger drives
    /// the screen pointer, and the pointer stays visible throughout so it
    /// is never an unknown cursor. Practice mode parks it for the whole
    /// session (Esc exits to hand it back). Gesture preview freezes it
    /// only while an action is engaged: edges freeze via edge presence
    /// (the same path as real gestures), corners freeze here while the
    /// single touch sits in a corner zone, since corners have no presence
    /// signal. Everywhere else the pointer is free. With real input on,
    /// the gesture path already freezes per swipe, so this stays away.
    private func updatePracticeCursor(points: [RawTouchMonitor.ContactPoint], active: Bool) {
        guard active, !usingPointerFallback else {
            setPracticeCursorFrozen(false)
            return
        }
        if practiceSessionActive {
            setPracticeCursorFrozen(true)
            return
        }
        if gesturePreviewOnlyActive {
            let corner = rawTouchMonitor.cornerZone
            let inCorner = points.count == 1 && points.contains { point in
                (point.x <= corner || point.x >= 1 - corner)
                    && (point.y <= corner || point.y >= 1 - corner)
            }
            setPracticeCursorFrozen(inCorner)
            return
        }
        setPracticeCursorFrozen(false)
    }

    private func setPracticeCursorFrozen(_ frozen: Bool) {
        guard practiceCursorFrozen != frozen else { return }
        practiceCursorFrozen = frozen
        if frozen {
            cursorGuard.freeze()
        } else {
            cursorGuard.release()
        }
    }

    /// Escape is the way out while the pointer is parked for a whole
    /// Practice session: the Exit button is unreachable by mouse, so the
    /// keyboard has to release it. Installed only in a Practice mode
    /// session (Gesture preview never freezes, so it needs no exit),
    /// and never steals Escape from dialogs, popovers or the dropdown,
    /// which have their own Escape handling (the key-window guard also
    /// excludes sheets/panels, where the main window is not key).
    private func setPracticeEscapeMonitorEnabled(_ enabled: Bool) {
        if enabled {
            guard practiceEscapeMonitor == nil else { return }
            practiceEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.keyCode == 53, self.practiceModeEnabled,
                      self.window.isKeyWindow, !self.statusDropdownOpen,
                      self.activePopover == nil, self.themedDialogPanel == nil,
                      self.editSession == nil else { return event }
                self.setPracticeMode(false, name: self.practiceSourceName)
                return nil
            }
        } else if let monitor = practiceEscapeMonitor {
            NSEvent.removeMonitor(monitor)
            practiceEscapeMonitor = nil
        }
    }

    /// Blacklisted apps suspend monitoring entirely (no actions, no cursor
    /// freeze); leaving the app resumes it when input is on. The input
    /// toggle itself is untouched, so the menu bar state stays truthful.
    private func updateBlacklistState(for bundleIdentifier: String?) {
        let blocked = bundleIdentifier.map { gestureBlacklist.contains($0) } ?? false
        guard blocked != inputSuspendedForBlacklist else { return }
        inputSuspendedForBlacklist = blocked
        if blocked {
            if inputEnabled {
                rawTouchMonitor.stop()
                pointerMonitor.stop()
                levelHUD.releaseAll()
                cursorGuard.stop()
            } else if practiceMonitoring {
                rawTouchMonitor.stop()
                pointerMonitor.stop()
                practiceMonitoring = false
                practiceCursorFrozen = false
                cursorGuard.stop()
            }
            Log.lifecycle("Gestures suspended in \(bundleIdentifier ?? "app") (blocked app)")
        } else {
            if inputEnabled {
                startInputMonitoring()
            } else if practiceModeEnabled {
                startPracticeMonitoring()
            }
            Log.lifecycle("Gestures resumed after blocked app")
        }
        updateInputStatus()
    }

    /// The global shortcut passes `showFeedback` so a full-screen app, where
    /// the menu bar icon is hidden, still gets a brief state confirmation.
    private func toggleInput(showFeedback: Bool) {
        if inputEnabled {
            cancelAppSwitcher()
            rawTouchMonitor.stop()
            pointerMonitor.stop()
            // A black screen with gestures off would have no gesture exit.
            brightnessBlackout.dismiss()
            inputEnabled = false
            practiceMonitoring = false
            usingPointerFallback = false
            requiresInputMonitoring = false
            inputSettingsButton?.isHidden = false
            updateInputStatus()
            if showFeedback { showInputState(on: false) }
            levelHUD.releaseAll()
            cursorGuard.stop()
            for edge in Edge.allCases { cancelMomentum(edge) }
            // Turning input off should not end an active rehearsal.
            if practiceModeEnabled { startPracticeMonitoring() }
        } else {
            startInputMonitoring()
            if inputEnabled {
                practiceMonitoring = false
                updateInputStatus()
                lastGestureAt = Date()
                if showFeedback { showInputState(on: true) }
            }
        }
        updateStatusItem()
    }

    private func showInputState(on: Bool) {
        guard frontmostWindowIsFullScreen() else { return }
        inputHUD.show(on: on)
    }

    /// The menu bar, and with it the status item, is hidden while another app
    /// is full screen. Accessibility is already used elsewhere; when it is not
    /// granted, prefer showing the confirmation over staying silent.
    private func frontmostWindowIsFullScreen() -> Bool {
        guard AXIsProcessTrusted() else { return true }
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let axApp = AXUIElementCreateApplication(front.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, "AXFullScreen" as CFString, &value) == .success,
              let isFullScreen = value as? Bool else { return false }
        return isFullScreen
    }

    @objc private func toggleHaptics(_ sender: ThemedSwitch) {
        hapticsEnabled = sender.state == .on
        lastHapticLevels.removeAll()
        UserDefaults.standard.set(hapticsEnabled, forKey: "edgePilotHaptics")
        Log.lifecycle("Haptic ticks \(hapticsEnabled ? "enabled" : "disabled")")
    }

    @objc private func changeActivationKey(_ sender: NSButton) {
        switch sender.tag {
        case 0:
            activationMode = .always
        case 1:
            activationMode = .fn
        case 2:
            // "Hold key" without a chosen modifier asks for one first.
            guard activationModifier != nil else {
                presentActivationModifierMenu(from: sender)
                return
            }
            activationMode = .modifier
        default:
            return
        }
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key \(activationDescription)")
    }

    @objc private func chooseActivationModifierFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        setActivationModifier(tag: sender.tag)
    }

    private func setActivationModifier(tag: Int) {
        let flags: NSEvent.ModifierFlags
        switch tag {
        case 0: flags = .control
        case 1: flags = .option
        case 2: flags = .command
        case 3: flags = .shift
        default: return
        }
        activationModifier = flags
        activationMode = .modifier
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key hold \(Shortcut.symbol(for: flags))")
    }

    @objc private func clearActivationModifier() {
        activationModifier = nil
        activationMode = .always
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key always")
    }

    private func presentActivationModifierMenu(from button: NSButton) {
        // Same themed popover as the preset/app pickers. A stock NSMenu here
        // read as a foreign, system-gray list inside the Ink settings card.
        let choices: [(title: String, symbol: String, flags: NSEvent.ModifierFlags)] = [
            ("Control", "control", .control),
            ("Option", "option", .option),
            ("Command", "command", .command),
            ("Shift", "shift", .shift)
        ]
        let rows = choices.enumerated().map { index, choice in
            popoverRow(symbol: choice.symbol, title: choice.title,
                       selected: activationModifier == choice.flags,
                       action: #selector(chooseActivationModifierFromPopover(_:)),
                       tag: index)
        }
        presentPopover(rows: rows, anchor: button, preferredEdge: .minY,
                       highlightsAnchor: false)
    }

    private func persistActivationSettings() {
        UserDefaults.standard.set(activationMode.rawValue, forKey: "edgePilotActivationKey")
        if let modifier = activationModifier {
            UserDefaults.standard.set(Self.modifierName(modifier), forKey: "edgePilotActivationModifier")
        } else {
            UserDefaults.standard.removeObject(forKey: "edgePilotActivationModifier")
        }
        syncActivationGate()
    }

    private func loadActivationSettings() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "edgePilotActivationKey") == "fn" {
            activationMode = .fn
        } else if defaults.string(forKey: "edgePilotActivationKey") == "modifier",
                  let modifier = Self.modifier(named: defaults.string(forKey: "edgePilotActivationModifier")) {
            activationMode = .modifier
            activationModifier = modifier
        } else {
            activationMode = .always
        }
        syncActivationGate()
    }

    /// Keeps the contact-thread gate and the release watchdog in step with the
    /// chosen mode. Practice mode ignores the gate entirely.
    private func syncActivationGate() {
        rawTouchMonitor.activationMode = activationMode.rawValue
        rawTouchMonitor.activationModifierFlags = activationModifier.map { $0.rawValue } ?? 0
        rawTouchMonitor.practiceMode = practiceModeEnabled
        refreshActivationGateTimer()
    }

    private func refreshActivationGateTimer() {
        guard activationMode != .always, !practiceModeEnabled else {
            activationGateTimer?.invalidate()
            activationGateTimer = nil
            activationGateWasHeld = true
            return
        }
        activationGateWasHeld = activationKeyHeld()
        guard activationGateTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.pollActivationGate()
        }
        RunLoop.main.add(timer, forMode: .common)
        activationGateTimer = timer
    }

    /// Releasing the key has to free the pointer even if no further contact
    /// frame arrives, so this watchdog mirrors the raw monitor's own check.
    private func pollActivationGate() {
        let held = activationKeyHeld()
        if activationGateWasHeld && !held { releaseGatedGesture() }
        activationGateWasHeld = held
    }

    private func releaseGatedGesture() {
        if appSwitcherActive { cancelAppSwitcher() }
        cursorGuard.suppressing = false
        cursorGuard.unfreeze()
        levelHUD.releaseAll()
        secondaryFiredEdges.removeAll()
        discreteFiredEdges.removeAll()
        edgeVelocities.removeAll()
        edgeLastDeltaAt.removeAll()
        for edge in Edge.allCases { cancelMomentum(edge) }
        updateInputStatus()
    }

    private func activationKeyHeld() -> Bool {
        switch activationMode {
        case .always:
            return true
        case .fn:
            return CGEventSource.keyState(.combinedSessionState, key: 63)
        case .modifier:
            guard let modifier = activationModifier else { return true }
            return UInt(CGEventSource.flagsState(.combinedSessionState).rawValue)
                & modifier.rawValue != 0
        }
    }

    private var activationGateText: String? {
        switch activationMode {
        case .always: return nil
        case .fn: return "hold fn"
        case .modifier: return activationModifier.map { "hold \(Shortcut.symbol(for: $0))" }
        }
    }

    private var activationKeyName: String? {
        switch activationMode {
        case .always: return nil
        case .fn: return "fn"
        case .modifier: return activationModifier.map { Shortcut.symbol(for: $0) }
        }
    }

    private var activationDescription: String {
        switch activationMode {
        case .always: return "always"
        case .fn: return "hold fn"
        case .modifier: return "hold \(activationModifier.map { Shortcut.symbol(for: $0) } ?? "key")"
        }
    }

    private func activationDetailText() -> String {
        switch activationMode {
        case .always:
            return "Edges and corners always respond"
        case .fn:
            return "Edges and corners work only while fn is held"
        case .modifier:
            guard let modifier = activationModifier else { return "Choose a key to hold" }
            let symbol = Shortcut.symbol(for: modifier)
            if modifier == .option {
                return "Hold \(symbol) for edges · ⌥ also fires secondary actions"
            }
            if modifier == .shift {
                return "Hold \(symbol) for edges · ⇧ also makes quarter steps"
            }
            return "Edges and corners work only while \(symbol) is held"
        }
    }

    private static func modifierName(_ flag: NSEvent.ModifierFlags) -> String {
        switch flag {
        case .command: "command"
        case .option: "option"
        case .control: "control"
        case .shift: "shift"
        default: "command"
        }
    }

    private static func modifier(named name: String?) -> NSEvent.ModifierFlags? {
        switch name {
        case "command": .command
        case "option": .option
        case "control": .control
        case "shift": .shift
        default: nil
        }
    }

    private func refreshActivationButtons() {
        let titles = ["Always", "Hold fn", activationModifier.map { "Hold \(Shortcut.symbol(for: $0))" } ?? "Hold key"]
        for (index, button) in activationButtons.enumerated() {
            guard index < titles.count else { break }
            button.title = titles[index]
            button.setAccessibilityLabel("Activation key: \(titles[index])")
            let selected: Bool
            switch activationMode {
            case .always: selected = index == 0
            case .fn: selected = index == 1
            case .modifier: selected = index == 2
            }
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
        activationKeyClearButton?.isHidden = activationMode != .modifier
        let detail = activationDetailText()
        activationDetailLabel?.stringValue = detail
        activationDetailLabel?.toolTip = detail
        updateInputStatus()
        syncActivationGate()
    }

    @objc private func refreshDevicesPage() {
        rebuildSettingsPreservingScroll()
    }

    @objc private func switchAudioOutputFromDevices() {
        switchAudioOutput(position: volumeControlEdge)
        rebuildSettingsPreservingScroll()
    }

    @objc private func useAudioOutput(_ sender: NSButton) {
        let devices = SystemActions.outputDevices()
        guard devices.indices.contains(sender.tag) else { return }
        let device = devices[sender.tag]
        guard SystemActions.setDefaultOutputDevice(device.id) else {
            reportFailure("Could not switch audio output", symbol: currentOutputSymbol, position: volumeControlEdge)
            return
        }
        refreshOutputDeviceInfo()
        levelHUD.show(symbol: currentOutputSymbol, value: currentVolume, position: volumeControlEdge)
        rebuildSettingsPreservingScroll()
        Log.lifecycle("Switched audio output to \(device.name)")
    }

    private static func audioTransportLabel(_ transport: UInt32) -> String {
        switch transport {
        case 0x626c7565: return "Bluetooth"
        case 0x62626c74: return "Built-in"
        case 0x75736220: return "USB"
        case 0x68646d69: return "HDMI"
        case 0x61697270: return "AirPlay"
        case 0x76697274: return "Virtual"
        default: return "Audio output"
        }
    }

    @objc private func toggleTypingGuard(_ sender: ThemedSwitch) {
        typingGuardEnabled = sender.state == .on
        updateInputStatus()
    }

    @objc private func toggleInputFromSwitch(_ sender: ThemedSwitch) {
        toggleInput()
        sender.state = inputEnabled ? .on : .off
    }

    @objc private func toggleCornerTaps(_ sender: ThemedSwitch) {
        cornerTapsEnabled = sender.state == .on
        UserDefaults.standard.set(cornerTapsEnabled, forKey: "edgePilotCornerTaps")
        Log.lifecycle("Corner taps \(cornerTapsEnabled ? "enabled" : "disabled")")
    }

    @objc private func openAccessibilitySettings() {
        MediaActions.requestAccess()
    }

    @objc private func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    @objc private func toggleLaunchAtLogin(_ sender: ThemedSwitch) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                sender.state = .off
                Log.lifecycle("Launch at login disabled")
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    sender.state = .off
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    Log.lifecycle("Launch at login needs approval in System Settings")
                } else {
                    sender.state = .on
                    Log.lifecycle("Launch at login enabled")
                }
            }
        } catch {
            sender.state = service.status == .enabled ? .on : .off
            Log.failure("Launch at login change failed: \(error.localizedDescription)")
        }
    }

    @objc private func togglePracticeMode(_ sender: ThemedSwitch) {
        setPracticeMode(sender.state == .on, name: "Gesture preview")
    }

    private func setPracticeMode(_ enabled: Bool, name: String = "Practice mode") {
        practiceModeEnabled = enabled
        practiceSourceName = name
        // Only a Practice mode session parks the pointer, so only it
        // needs (and gets) the Esc exit. Gesture preview never freezes.
        setPracticeEscapeMonitorEnabled(enabled && name == "Practice mode")
        // Practice previews are key-free; tell the contact-thread gate.
        syncActivationGate()
        // Reseed preview levels from the real ones next time practice runs.
        previewBrightness = nil
        previewVolume = nil
        previewKeyboard = nil
        previewPosition = nil
        previewMediaAccumulator = 0
        refreshChipMeters()
        UserDefaults.standard.set(practiceModeEnabled, forKey: "edgePilotPracticeMode")
        Log.lifecycle("\(name) \(enabled ? "enabled" : "disabled")")
        if practiceModeEnabled {
            // Rehearsal gets its own monitor so the input switch can stay off.
            if !inputEnabled { startPracticeMonitoring() }
            // Park immediately for a Practice session (also when real input
            // is on: the rehearsal must not drag the pointer). Esc frees it.
            freezePracticeCursorIfNeeded()
        } else {
            stopPracticeMonitoring()
        }
        contactOverlay?.captionText = practiceCaptionText
        contactOverlay?.isHidden = !practiceModeEnabled || showingWelcome
        if !practiceModeEnabled {
            contactOverlay?.points = []
            contactOverlay?.needsDisplay = true
            setPracticeCursorFrozen(false)
        }
        updateStatusItem()
        inputHUD.showMessage(enabled ? "\(name) on" : "\(name) off",
                             symbolName: "hand.tap.fill")
        // Keep the visible page in sync (exit button on Trackpad, switch
        // state on Settings) whichever way practice was toggled.
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Settings", "Gestures", "Devices": rebuildSettingsPreservingScroll()
        default: break
        }
    }

    @objc private func togglePracticeFromButton(_ sender: NSButton) {
        setPracticeMode(!practiceModeEnabled)
    }

    @objc private func toggleStartInputOn(_ sender: ThemedSwitch) {
        startInputOn = sender.state == .on
        UserDefaults.standard.set(startInputOn, forKey: "edgePilotStartInputOn")
        Log.lifecycle("Start with input on \(startInputOn ? "enabled" : "disabled")")
    }

    /// .accessory drops the Dock icon (and app menu) while keeping the
    /// menu-bar item and a normally activatable window. Takes effect
    /// immediately; persisted so launches honour it from the first frame.
    @objc private func toggleHideFromDock(_ sender: ThemedSwitch) {
        hideFromDock = sender.state == .on
        UserDefaults.standard.set(hideFromDock, forKey: "edgePilotHideFromDock")
        applyHideFromDockPolicy()
        Log.lifecycle("Hide from Dock \(hideFromDock ? "enabled" : "disabled")")
    }

    /// Changing activation policy deactivates the app and drops the window
    /// behind others. Re-activate and re-order it so toggling never moves it
    /// to the back; the key-window overlay lift keeps it above full-display
    /// wallpaper overlays on this Desktop.
    private func applyHideFromDockPolicy() {
        hideFromDockPolicyTransition = true
        if window != nil, window.isVisible {
            // setActivationPolicy can deactivate EdgePilot and expose the
            // next window. Keep this window above ordinary app windows while
            // AppKit applies the policy; presentation below restores its
            // normal (or wallpaper-overlay) level after reactivation.
            raiseAboveDesktopOverlayIfNeeded()
            window.level = NSWindow.Level(rawValue: max(
                window.level.rawValue, NSWindow.Level.floating.rawValue))
            window.orderFrontRegardless()
        }
        NSApp.setActivationPolicy(hideFromDock ? .accessory : .regular)
        guard window != nil, window.isVisible else {
            hideFromDockPolicyTransition = false
            return
        }
        // Wait for the policy transition to settle before making EdgePilot
        // active again. The temporary level prevents a visible window swap.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            guard self.window.isVisible else {
                self.hideFromDockPolicyTransition = false
                return
            }
            self.presentMainWindow()
            self.hideFromDockPolicyTransition = false
        }
    }

    /// Explicit Open/reopen actions can race the Space move requested by
    /// `.moveToActiveSpace`, especially when the app is an accessory. Start
    /// the move, then finish only after AppKit reports the window on the
    /// active Space rather than guessing with fixed delays.
    private func presentMainWindow() {
        guard let window, window.isVisible else { return }
        restoreTransitionWindow()
        window.collectionBehavior.insert(.moveToActiveSpace)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        finishMainWindowPresentation(attempt: 0)
    }

    private func finishMainWindowPresentation(attempt: Int) {
        guard window.isVisible, NSApp.isActive else { return }
        // AppKit can drop the first ordering request while moving an
        // accessory window between Spaces. Retry the order, not just the
        // isOnActiveSpace check.
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if window.isOnActiveSpace {
            restoreTransitionWindow()
            raiseAboveDesktopOverlayIfNeeded()
            lastKeySpaceID = WallpaperTheme.activeSpaceID()
            Log.lifecycle("Open EdgePilot presented on active Space \(lastKeySpaceID ?? 0)")
            return
        }
        guard attempt < 40 else {
            Log.lifecycle("Open EdgePilot: window did not reach the active Desktop")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.finishMainWindowPresentation(attempt: attempt + 1)
        }
    }

    @objc private func changeAutoOffMinutes(_ sender: NSButton) {
        let values: [Double] = [0, 5, 15, 30, 60]
        guard values.indices.contains(sender.tag) else { return }
        autoOffMinutes = values[sender.tag]
        refreshAutoOffButtons()
        UserDefaults.standard.set(autoOffMinutes, forKey: "edgePilotAutoOffMinutes")
        lastGestureAt = Date()
        Log.lifecycle("Auto-off timer \(Int(autoOffMinutes)) min")
    }

    private func refreshAutoOffButtons() {
        let values: [Double] = [0, 5, 15, 30, 60]
        for (index, button) in autoOffButtons.enumerated() where values.indices.contains(index) {
            let selected = values[index] == autoOffMinutes.rounded()
            // Selected pills use the same accent as the theme picker rather
            // than the brighter fill, so every selected control in Settings
            // reads as one shade.
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
    }

    /// Tag 0 = No (one picture everywhere: no periodic sampling), 1 = Yes.
    @objc private func changeWallpapersPerSpace(_ sender: NSButton) {
        wallpapersPerSpace = sender.tag == 1
        refreshMultipleSpacesButtons()
        if wallpaperThemeEnabled {
            if wallpapersPerSpace {
                startWallpaperThemeTracking()
            } else {
                // Keep the identity watcher: it is stat-only (no capture)
                // and is what makes genuine changes appear within seconds.
                stopWallpaperCaptureTimer()
            }
        }
        Log.lifecycle("Per-Space wallpapers \(wallpapersPerSpace ? "enabled (10 s sampling)" : "disabled (event-only sampling)")")
    }

    private func refreshMultipleSpacesButtons() {
        for (index, button) in multipleSpacesButtons.enumerated() {
            let selected = (index == 1) == wallpapersPerSpace
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
    }

    private static func zoneText(_ value: Double) -> String {
        // Activation distance is sub-percent at its low end; show a decimal
        // there instead of a misleading 0%.
        if value < 0.01 { return String(format: "%.1f%%", value * 100) }
        return "\(Int((value * 100).rounded()))%"
    }

    @objc private func changeZone(_ sender: NSSlider) {
        switch sender.tag {
        case 0: rawTouchMonitor.edgeBand = sender.doubleValue
        case 1: rawTouchMonitor.cornerZone = sender.doubleValue
        default: rawTouchMonitor.activationTravel = sender.doubleValue
        }
        UserDefaults.standard.set(rawTouchMonitor.edgeBand, forKey: "edgePilotEdgeBand")
        UserDefaults.standard.set(rawTouchMonitor.cornerZone, forKey: "edgePilotCornerZone")
        UserDefaults.standard.set(rawTouchMonitor.activationTravel, forKey: "edgePilotActivationTravel")
        zoneReadouts[sender.tag]?.stringValue = Self.zoneText(sender.doubleValue)
    }

    @objc private func toggleInvertSection(_ sender: NSButton) {
        invertExpanded.toggle()
        rebuildSettingsPreservingScroll()
    }

    @objc private func toggleActionSensSection(_ sender: NSButton) {
        actionSensExpanded.toggle()
        rebuildSettingsPreservingScroll()
    }

    /// Collapsing/expanding rebuilds the Settings page; keep the reader's
    /// scroll position so the section they tapped stays on screen.
    private func rebuildSettingsPreservingScroll() {
        let origin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        switch selectedPage {
        case "Gestures": showGesturesPage()
        case "Devices": showDevicesPage()
        default: showSettingsPage()
        }
        restoreScroll(origin)
    }

    @objc private func toggleInvertSwitch(_ sender: ThemedSwitch) {
        guard Edge.allCases.indices.contains(sender.tag) else { return }
        let edge = Edge.allCases[sender.tag]
        if sender.state == .on {
            invertedEdges.insert(edge)
        } else {
            invertedEdges.remove(edge)
        }
        invertStateLabels[edge]?.stringValue = sender.state == .on ? "Inverted" : "Normal"
        invertDetailLabel?.stringValue = invertedEdges.isEmpty
            ? "No edges inverted" : "\(invertedEdges.count) of 4 inverted"
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0.rawValue, invertedEdges.contains($0)) }),
            forKey: "edgePilotInvertEdges")
        Log.lifecycle("Invert \(edge.rawValue.lowercased()) edge: \(invertedEdges.contains(edge))")
    }

    @objc private func changeEdgeSensitivity(_ sender: NSSlider) {
        guard Edge.allCases.indices.contains(sender.tag) else { return }
        let edge = Edge.allCases[sender.tag]
        edgeMultipliers[edge] = sender.doubleValue
        let percent = Int((sender.doubleValue * 100).rounded())
        edgeSensReadouts[edge]?.stringValue = "\(percent)%"
        let assigned = assignments[edge]?.rawValue ?? "Off"
        edgeSensDetails[edge]?.stringValue = "\(assigned) · \(percent)% of swipe sensitivity"
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeMultipliers.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeSensitivity")
    }

    private func persistCustomPresets() {
        guard let data = try? JSONEncoder().encode(customPresets) else { return }
        UserDefaults.standard.set(data, forKey: "edgePilotCustomPresets")
    }

    /// Factory schemes for the three built-in presets. Bottom edges were
    /// Scroll before that action was removed, so Media/Presentation now end
    /// at Off.
    private static func seedBuiltInPresets() -> [String: CustomPreset] {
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

    private func persistBuiltInPresets() {
        guard let data = try? JSONEncoder().encode(builtInPresets) else { return }
        UserDefaults.standard.set(data, forKey: "edgePilotBuiltInPresets")
    }

    private func persistEdgeExtras() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeApplications.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeApps")
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeSnippets.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeSnippets")
    }

    private func persistSecondaryAssignments() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: secondaryAssignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            forKey: "edgePilotEdgeSecondary")
    }

    /// Explicit choice if set; otherwise the primary action's natural
    /// pairing (volume→mute, brightness→Dark Mode, keyboard→toggle,
    /// media→play/pause).
    private func effectiveSecondary(for edge: Edge) -> SecondaryEdgeAction {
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
    private func currentPresetName() -> String {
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

    private func rememberSelectedPreset(_ name: String) {
        UserDefaults.standard.set(name, forKey: "edgePilotSelectedPreset")
    }

    /// Shared builder for themed dialogs: Ink panel, radius, hairline
    /// border and shadow, so prompts match the app instead of system gray.
    private func makeThemedDialog(title: String, message: String) -> (panel: NSPanel, stack: NSStackView) {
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

    private func fitThemedDialog(_ panel: NSPanel, stack: NSStackView) {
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

    @objc private func themedDialogButton(_ sender: NSButton) {
        themedDialogResult = sender.tag == 1
        NSApp.stopModal(withCode: .cancel)
    }

    private func runThemedDialog(_ panel: NSPanel) -> Bool {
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
    private func dialogAccentButton(title: String, action: Selector) -> NSButton {
        let button = pillButton(title: title, action: action)
        button.layer?.backgroundColor = Ink.accent.cgColor
        button.contentTintColor = Ink.onAccent
        return button
    }

    private func showThemedMessage(title: String, message: String) {
        let (panel, stack) = makeThemedDialog(title: title, message: message)
        let ok = dialogAccentButton(title: "OK", action: #selector(themedDialogButton(_:)))
        ok.tag = 1
        let buttons = horizontal([spacer(), ok], spacing: 8)
        stack.addArrangedSubview(buttons)
        fitThemedDialog(panel, stack: stack)
        _ = runThemedDialog(panel)
    }

    private func confirmThemed(title: String, message: String, confirmTitle: String) -> Bool {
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

    private func promptThemedText(title: String, message: String, placeholder: String) -> String? {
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

    @objc private func addCustomPreset() {
        guard customPresets.count < 6 else {
            showThemedMessage(title: "Preset limit reached",
                              message: "Delete a preset first — up to six can be saved.")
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
                              message: "A preset named “\(name)” already exists.")
            return
        }
        // Draft only: nothing is added to the preset list until Save on the
        // Trackpad page; Cancel leaves the list untouched.
        beginPresetEdit(name: name, edges: assignments, sensitivity: sensitivity,
                        target: .customDraft(name: name))
    }

    @objc private func applyCustomPreset(_ sender: NSButton) {
        guard customPresets.indices.contains(sender.tag) else { return }
        let preset = customPresets[sender.tag]
        beginPresetEdit(name: preset.name, edges: Self.edgeActions(from: preset.edges),
                        sensitivity: preset.sensitivity, target: .custom(name: preset.name))
    }

    @objc private func deleteCustomPreset(_ sender: NSButton) {
        guard customPresets.indices.contains(sender.tag) else { return }
        let removed = customPresets.remove(at: sender.tag)
        if case .custom(let editedName) = editSession?.target, editedName == removed.name {
            editSession = nil
        }
        persistCustomPresets()
        Log.lifecycle("Deleted custom preset \(removed.name)")
        rebuildSettingsPreservingScroll()
    }

    @objc private func applyPresetDefault() { beginBuiltInPreset(id: "default") }

    @objc private func applyPresetMedia() { beginBuiltInPreset(id: "media") }

    @objc private func applyPresetPresentation() { beginBuiltInPreset(id: "presentation") }

    private func beginBuiltInPreset(id: String) {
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
    private func beginPresetEdit(name: String, edges: [Edge: EdgeAction],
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
    private func beginAppEdit(bundleIdentifier: String, name: String, isNew: Bool) {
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

    private func restoreEditSnapshot(_ session: EditSession) {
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
    private func discardActiveEditSession() {
        guard let session = editSession else { return }
        restoreEditSnapshot(session)
        editSession = nil
    }

    private func currentEditBar() -> (heading: String, saveTitle: String)? {
        guard let session = editSession else { return nil }
        switch session.target {
        case .builtIn(_, let name), .custom(let name), .customDraft(let name):
            return ("Editing preset \(name)", "Save preset")
        case .appProfile(_, let name, _):
            return ("Editing \(name) controls", "Save controls")
        }
    }

    @objc private func saveEditSession() {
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

    @objc private func cancelEditSession() {
        guard let session = editSession else { return }
        restoreEditSnapshot(session)
        editSession = nil
        persistCurrentSettings()
        updateStatusItem()
        Log.lifecycle("Cancelled editing session")
        inputHUD.showMessage("Cancelled", symbolName: "xmark.circle.fill")
        showTrackpadPage()
    }

    private func currentArchive() -> SettingsArchive {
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
            hideFromDock: hideFromDock,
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
            followsWallpaper: wallpaperThemeEnabled
        )
    }

    @objc private func exportSettings() {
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
                              message: "Saved to \(url.lastPathComponent). It contains your edge/corner assignments, presets, app profiles and preferences.")
        } catch {
            Log.failure("Settings export failed: \(error.localizedDescription)")
            inputStatus.stringValue = "Export failed"
            showThemedMessage(title: "Export failed",
                              message: "The settings file could not be written. \(error.localizedDescription)")
        }
    }

    @objc private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard NSApp.runModal(for: panel) == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let archive = try? JSONDecoder().decode(SettingsArchive.self, from: data) else {
            Log.failure("Settings import failed: unreadable file")
            inputStatus.stringValue = "Import failed"
            showThemedMessage(title: "Import failed",
                              message: "That file isn't a readable EdgePilot settings file, so nothing was changed.")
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
            lastWallpaperSeed = WallpaperPaletteSeed.load()
            Ink.wallpaper = lastWallpaperSeed?.palette
            if let seed = lastWallpaperSeed {
                AppTheme.current = seed.isDark ? .dark : .light
            }
            startWallpaperThemeTracking()
        } else {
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
        if let importedHide = archive.hideFromDock {
            hideFromDock = importedHide
            applyHideFromDockPolicy()
        }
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
        Log.lifecycle("Settings imported from \(url.lastPathComponent)")
        if wallpaperThemeEnabled { refreshWallpaperTheme(force: true) }
        showThemedMessage(title: "Settings imported",
                          message: "Loaded \(url.lastPathComponent). Edge/corner assignments, presets, app profiles and preferences now match the file.")
    }

    @objc private func editShortcut() {
        shortcutRecorder.begin(
            attachedTo: window,
            current: hotkey.shortcut,
            validate: { [weak self] shortcut in
                guard let self else { return "EdgePilot is closing." }
                let result = self.hotkey.apply(shortcut)
                self.shortcutState = result
                switch result {
                case .registered: return nil
                case .conflict: return "That shortcut is already used by macOS or another app."
                case .failed: return "macOS rejected that shortcut. Try another."
                }
            },
            completion: { [weak self] shortcut in
                guard let self, let shortcut else { return }
                self.shortcutButton.title = "Change shortcut"
                self.shortcutButton.toolTip = "Change the input shortcut (currently \(self.hotkey.shortcut.hint))"
                self.updateInputStatus()
                if self.selectedPage == "Settings" {
                    self.showSettingsPage()
                } else if self.selectedPage == "Gestures" {
                    self.showGesturesPage()
                }
                Log.input("Shortcut changed to \(shortcut.display)")
            })
    }

    @objc private func openInputMonitoringSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    /// Starts the pointer event tap used by the fallback. Raw trackpad mode
    /// needs no tap at all: the typing guard reads the session key timestamp
    /// directly, so it never depends on Input Monitoring.
    @discardableResult
    private func configureAuxiliaryMonitor() -> Bool {
        pointerMonitor.stop()
        requiresInputMonitoring = false
        guard usingPointerFallback else { return true }
        let started = pointerMonitor.start()
        if !started { requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess }
        return started
    }

    private func updateInputStatus() {
        // didBecomeActive can fire during the crash-restore prompt, before
        // the sidebar (and its status label) has been built.
        guard inputStatus != nil else { return }
        inputSettingsButton?.isHidden = false
        accessibilityStatus?.stringValue = MediaActions.canPostKeys
            ? "Granted — media keys and cursor control"
            : "Not granted — media keys and cursor control unavailable"
        if usingPointerFallback {
            inputMonitoringStatus?.stringValue = requiresInputMonitoring
                ? "Required — permission not granted"
                : "Allowed for pointer fallback"
        } else {
            inputMonitoringStatus?.stringValue = PointerEdgeMonitor.hasListenEventAccess
                ? "Granted — used only by pointer fallback"
                : "Not needed for raw trackpad mode"
        }
        inputSwitch?.state = inputEnabled ? .on : .off
        inputStatusDot?.layer?.backgroundColor = (shortcutState != .registered
            ? NSColor.systemOrange
            : (inputEnabled ? Ink.accent : Ink.faint)).cgColor
        if shortcutState != .registered {
            inputStatus.stringValue = "Shortcut unavailable — choose another"
            return
        }
        if practiceModeEnabled && !inputEnabled {
            inputStatus.stringValue = usingPointerFallback
                ? "Practice; pointer fallback"
                : "Practice; input off"
            return
        }
        guard inputEnabled else {
            inputStatus.stringValue = "Off — \(hotkey.shortcut.hint) to start"
            return
        }
        if let gate = activationGateText {
            inputStatus.stringValue = "On — \(gate) for edges & corners"
            if inputSuspendedForBlacklist {
                inputStatus.stringValue += " · paused in this app"
            }
            return
        }
        if usingPointerFallback {
            inputStatus.stringValue = typingGuardEnabled ? "Pointer fallback; typing guard on" : "Pointer fallback active"
        } else {
            inputStatus.stringValue = typingGuardEnabled ? "Trackpad active; typing guard on" : "Raw trackpad contacts active"
        }
        if inputSuspendedForBlacklist {
            inputStatus.stringValue += " · paused in this app"
        }
    }

    private func applyInput(edge: Edge, delta: Double, isMomentum: Bool = false) {
        // Practice previews run on their own monitor with input switched off.
        guard inputEnabled || practiceModeEnabled,
              !inputSuspendedForBlacklist, let action = assignments[edge] else { return }
        // Second gate (the raw monitor already refuses gated contacts, and
        // the pointer fallback needs its own check). Practice previews stay
        // ungated so the gesture can be tried without holding a key.
        if !practiceModeEnabled, !activationKeyHeld() { return }
        // The app switcher's own synthetic Tabs count as typing; ignore the
        // guard while its suppression window is active (see RawTouchMonitor).
        if typingRecently(), Date() > rawTouchMonitor.suppressTypingUntil { return }
        lastGestureAt = Date()
        // Freeze on every applied delta as well as on edge presence, so a
        // missed presence transition cannot let the pointer drift mid-swipe.
        // Momentum is synthetic and runs after the finger lifts; freezing for
        // it re-arms the guard after the presence release, leaving the cursor
        // stuck until the watchdog (the 2–4 s freeze reported after flicks).
        if !isMomentum, inputEnabled, !usingPointerFallback { cursorGuard.freeze() }
        if !isMomentum { cancelMomentum(edge) }
        let modifierFlags = CGEventSource.flagsState(.combinedSessionState)
        // Option + swipe fires the edge's secondary action once per touch
        // instead of the continuous adjustment.
        if !isMomentum, modifierFlags.contains(.maskAlternate) {
            guard !secondaryFiredEdges.contains(edge) else { return }
            secondaryFiredEdges.insert(edge)
            runSecondaryAction(edge: edge)
            return
        }
        // App switcher is a live session rather than a one-shot: Command is
        // held while the finger moves, so Tab steps update the system
        // switcher in place and releasing on lift opens the highlighted app.
        if action == .appSwitcher {
            if practiceModeEnabled {
                guard !discreteFiredEdges.contains(edge) else { return }
                discreteFiredEdges.insert(edge)
                previewInput(action: action, edge: edge, scaled: delta)
            } else {
                stepAppSwitcher(edge: edge, delta: delta)
            }
            return
        }
        var scaled = delta * sensitivity * (edgeMultipliers[edge] ?? 1)
        if !isMomentum { scaled *= velocityBoost(edge: edge, delta: delta) }
        // Shift + swipe is the fine adjustment (quarter steps).
        if modifierFlags.contains(.maskShift) { scaled *= 0.25 }
        if invertedEdges.contains(edge) { scaled = -scaled }

        // One-shot actions latch until the finger lifts.
        if action.isDiscrete {
            guard !discreteFiredEdges.contains(edge) else { return }
            discreteFiredEdges.insert(edge)
            if practiceModeEnabled {
                previewInput(action: action, edge: edge, scaled: scaled)
            } else {
                runDiscreteEdgeAction(action, edge: edge)
            }
            return
        }

        if practiceModeEnabled {
            previewInput(action: action, edge: edge, scaled: scaled)
            return
        }

        switch action {
        case .volume:
            let level = min(1, max(0, currentVolume - scaled))
            if SystemActions.setVolume(level) {
                currentVolume = level
                lastActionFailure = nil
                UserDefaults.standard.set(level, forKey: "edgePilotVolume")
                levelHUD.show(symbol: currentOutputSymbol, value: level, position: edge)
                hapticTick(action: .volume, level: level)
            } else {
                reportFailure("Output device has no scalar volume control",
                              symbol: currentOutputSymbol, position: edge)
            }
        case .brightness:
            if let displayID = DisplayBrightness.displayUnderCursor() {
                let seed = displayLevels[displayID]
                    ?? DisplayBrightness.level(displayID)
                    ?? currentBrightness
                displayLevels[displayID] = seed
                let level = min(1, max(0, seed - scaled))
                if DisplayBrightness.set(displayID, level) {
                    displayLevels[displayID] = level
                    if CGDisplayIsBuiltin(displayID) != 0 {
                        currentBrightness = level
                        // The panel's own floor is still ~8 nits at 0. A
                        // click-through black cover gives the true "off"
                        // the brightness scale promises, and disappears with
                        // the process if anything goes wrong.
                        brightnessBlackout.setActive(level <= 0.001)
                    }
                    lastActionFailure = nil
                    UserDefaults.standard.set(level, forKey: "edgePilotBrightness")
                    UserDefaults.standard.set(
                        Dictionary(uniqueKeysWithValues: displayLevels.map { (String($0.key), $0.value) }),
                        forKey: "edgePilotDisplayBrightness")
                    levelHUD.show(symbol: Self.brightnessSymbol(for: displayID), value: level, position: edge)
                    hapticTick(action: .brightness, level: level)
                } else {
                    reportFailure("Display brightness control is unavailable",
                                  symbol: Self.brightnessSymbol(for: displayID), position: edge)
                }
            } else {
                reportFailure("Display brightness control is unavailable",
                              symbol: "sun.max.fill", position: edge)
            }
        case .keyboard:
            // Top-edge swipes run opposite to the horizontal edges so a
            // rightward swipe raises the keyboard light. Left and right edges
            // are swiped vertically, so their direction is reversed to keep a
            // downward swipe as "darker".
            let direction = (edge == .left || edge == .right) ? -scaled : scaled
            let level = min(1, max(0, currentKeyboard + direction))
            // Step the backlight immediately (fadeSpeed 0) like the secondary
            // keyboard toggle: the default fade ramps slowly from off, which
            // made the first upward swipe feel like it took a moment to light.
            var applied = keyboardBrightness.setWithFade(level, speed: 0)
            if !applied { applied = keyboardBrightness.set(level) }
            guard applied else {
                reportFailure("Keyboard light is unavailable",
                              symbol: "light.max", position: edge)
                return
            }
            // Hardware may clamp to a nonzero floor; show the real level so
            // the bar never claims a darker keyboard than the device reports.
            // Keep the *desired* level for accumulation though: below 1% the
            // hardware is sent exact 0 (off), and readback there would pin
            // the desired level at 0 so a slow swipe up could never relight.
            let actual = keyboardBrightness.level() ?? level
            currentKeyboard = level
            UserDefaults.standard.set(level, forKey: "edgePilotKeyboard")
            levelHUD.show(symbol: "light.max", value: actual, position: edge)
            hapticTick(action: .keyboard, level: actual)
        case .media:
            mediaAccumulator += scaled
            guard abs(mediaAccumulator) >= 0.05 else { return }
            let forward = mediaAccumulator > 0
            let steps = min(3, max(1, Int(abs(mediaAccumulator) / 0.05)))
            for _ in 0..<steps {
                guard MediaActions.scrub(forward: forward) else {
                    reportFailure("Allow Accessibility for browser media or Automation for Music and Spotify",
                                  symbol: "waveform", position: edge)
                    return
                }
            }
            mediaAccumulator = 0
            if let timeText = MediaActions.cachedTimeText, let fraction = MediaActions.cachedFraction {
                levelHUD.showScrub(valueText: timeText, fill: fraction, position: edge)
            } else {
                // Browsers report no position; the target icon plus the
                // scrub direction is the feedback available.
                levelHUD.showScrub(valueText: forward ? "»" : "«", fill: 0, position: edge)
            }
            inputStatus.stringValue = forward ? "Scrubbing forward" : "Scrubbing backward"
        case .nextWindow, .previousWindow,
             .snippet, .emoji, .dictation, .appSwitcher:
            break // handled above (discrete latch or live switcher)
        case .off: break
        }
        refreshChipMeters()
    }

    /// Fast flicks amplify: smoothed along-edge speed (fraction/sec) above
    /// the threshold boosts up to 3x. Slow drags stay at 1x.
    private func velocityBoost(edge: Edge, delta: Double) -> Double {
        let now = Date()
        defer { edgeLastDeltaAt[edge] = now }
        guard let last = edgeLastDeltaAt[edge] else { return 1 }
        let interval = now.timeIntervalSince(last)
        guard interval > 0.001, interval < 1 else { return 1 }
        let smoothed = (edgeVelocities[edge] ?? 0) * 0.65 + (delta / interval) * 0.35
        edgeVelocities[edge] = smoothed
        let speed = abs(smoothed)
        return speed > 1.4 ? min(3, 1 + (speed - 1.4) * 0.9) : 1
    }

    private func cancelMomentum(_ edge: Edge) {
        momentumTimers[edge]?.invalidate()
        momentumTimers.removeValue(forKey: edge)
        momentumVelocity.removeValue(forKey: edge)
    }

    /// After a flick lifts, keep applying the release velocity with decay
    /// (~0.4 s) like page-scroll momentum. Synthetic deltas skip the
    /// velocity boost and Option-secondary handling in `applyInput`.
    private func startMomentum(edge: Edge, velocity: Double) {
        cancelMomentum(edge)
        guard abs(velocity) > 1.2 else { return }
        momentumVelocity[edge] = velocity
        let timer = Timer(timeInterval: 0.033, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, var current = self.momentumVelocity[edge] else { return }
                self.applyInput(edge: edge, delta: current * 0.033, isMomentum: true)
                current *= 0.80
                self.momentumVelocity[edge] = current
                if abs(current) < 0.3 { self.cancelMomentum(edge) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        momentumTimers[edge] = timer
    }

    /// Option-held swipe (or edge hold) runs this edge's chosen secondary
    /// action instead of the primary continuous adjustment.
    private func runSecondaryAction(edge: Edge) {
        let secondary = effectiveSecondary(for: edge)
        Log.lifecycle("Secondary \(secondary.rawValue) on \(edge.rawValue) (practice \(practiceModeEnabled))")
        lastGestureAt = Date()
        if practiceModeEnabled {
            inputStatus.stringValue = secondary == .off
                ? "Practice: No secondary action" : "Practice: \(secondary.rawValue)"
            inputHUD.showMessage(secondary.rawValue, symbolName: secondary.symbol)
            return
        }
        switch secondary {
        case .off:
            break
        case .mute:
            toggleMute(position: edge)
        case .darkMode:
            toggleDarkMode(edge: edge)
        case .keyboardToggle:
            // Trust the hardware, not the last value this app wrote. The
            // system brightness keys, the keyboard's idle timeout and
            // sleep/wake all change the backlight behind our back; a stale
            // cached level made the first hold ask for the state the keyboard
            // was already in, which read as "takes a few tries".
            let actual = keyboardBrightness.level() ?? currentKeyboard
            let target: Double = actual > 0.05 ? 0 : 1
            // Step the backlight instead of fading it (fadeSpeed 0), and
            // confirm immediately: HUD + haptic go out right after the
            // first set, so the toggle feels instant even while the
            // hardware catches up. The readback/retry below only guards
            // against a refused set.
            var applied = keyboardBrightness.setWithFade(target, speed: 0)
            if !applied { applied = keyboardBrightness.set(target) }
            currentKeyboard = target
            UserDefaults.standard.set(target, forKey: "edgePilotKeyboard")
            levelHUD.show(symbol: "light.max", value: target, position: edge)
            hapticGeneric()
            // confirmed from these logs.
            var readback = keyboardBrightness.level() ?? target
            // CoreBrightness can refuse a set that races the previous fade.
            // Verify and retry once before reporting a failure.
            if !applied || (target == 1 ? readback < 0.05 : readback > 0.05) {
                Thread.sleep(forTimeInterval: 0.02)
                applied = keyboardBrightness.setWithFade(target, speed: 0) || keyboardBrightness.set(target)
                readback = keyboardBrightness.level() ?? target
            }
            let reached = target == 1 ? readback > 0.05 : readback <= 0.05
            guard applied || reached else {
                reportFailure("Keyboard light is unavailable", symbol: "light.max", position: edge)
                return
            }
            inputStatus.stringValue = target > 0 ? "Keyboard light on" : "Keyboard light off"
            refreshChipMeters()
            Log.input("Keyboard light \(target > 0 ? "on" : "off") from \(String(format: "%.2f", actual)), readback \(String(format: "%.2f", readback))")
        case .playPause:
            if MediaActions.playPause() {
                inputStatus.stringValue = "Play / pause"
            } else {
                reportFailure("Allow Accessibility for media keys", symbol: "playpause.fill", position: edge)
            }
        case .switchOutput:
            switchAudioOutput(position: edge)
        case .openApp:
            openEdgeApplication(edge)
        case .snapLeft:
            runTiling(.leftHalf, success: "Window snapped left", symbol: secondary.symbol)
        case .snapRight:
            runTiling(.rightHalf, success: "Window snapped right", symbol: secondary.symbol)
        case .nextWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: .maskCommand)
                ? "Next window" : "Allow Accessibility for window shortcuts"
        case .previousWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: [.maskCommand, .maskShift])
                ? "Previous window" : "Allow Accessibility for window shortcuts"
        case .pasteSnippet:
            pasteEdgeSnippet(edge)
        case .emojiPicker:
            inputStatus.stringValue = postKeyCombo(keyCode: 49, flags: [.maskCommand, .maskControl])
                ? "Emoji picker" : "Allow Accessibility for the Emoji picker"
        case .dictation:
            toggleDictation()
        }
    }

    /// Toggles the *system* appearance via System Events, asynchronously:
    /// the synchronous NSAppleScript version ran two round-trips on the
    /// main thread and visibly froze the cursor (which the gesture guard
    /// had frozen) for seconds on first use. EdgePilot's own window keeps
    /// its chosen palette either way, because its appearance is forced.
    /// Falls back to the defaults write if the script fails (e.g.
    /// Automation consent denied).
    ///
    /// Toggles are serialized: two processes launched ~0.5 s apart can
    /// both read "not dark" and both set dark, losing one toggle (and
    /// showing the wrong badge twice). One in flight at a time; a
    /// request during flight queues as a single pending toggle.
    private var darkModeToggleInFlight = false
    private var pendingDarkModeToggle: Edge?

    private func finishDarkModeToggle() {
        darkModeToggleInFlight = false
        if let pending = pendingDarkModeToggle {
            pendingDarkModeToggle = nil
            toggleDarkMode(edge: pending)
        }
    }

    private func toggleDarkMode(edge: Edge) {
        if darkModeToggleInFlight {
            pendingDarkModeToggle = edge
            return
        }
        darkModeToggleInFlight = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to (not dark mode)",
            "-e", "tell application \"System Events\" to tell appearance preferences to return dark mode"
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] running in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                guard let self else { return }
                if running.terminationStatus == 0, let output, output == "true" || output == "false" {
                    let dark = output == "true"
                    Log.lifecycle("Dark Mode toggled to \(dark ? "Dark" : "Light") (async script)")
                    self.inputStatus.stringValue = dark ? "Dark Mode" : "Light Mode"
                    self.levelHUD.showSymbol(dark ? "moon.fill" : "sun.max.fill", position: edge)
                    self.hapticGeneric()
                    self.finishDarkModeToggle()
                } else {
                    Log.failure("Dark Mode script failed (status \(running.terminationStatus)); falling back to defaults")
                    self.toggleDarkModeFallback(edge: edge)
                }
            }
        }
        do {
            try process.run()
        } catch {
            toggleDarkModeFallback(edge: edge)
        }
    }

    private func toggleDarkModeFallback(edge: Edge) {
        let currentlyDark = (CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String) == "Dark"
        let dark = !currentlyDark
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = dark
            ? ["write", "-g", "AppleInterfaceStyle", "Dark"]
            : ["delete", "-g", "AppleInterfaceStyle"]
        process.terminationHandler = { [weak self] _ in
            CFNotificationCenterPostNotification(
                CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName("AppleInterfaceStyleChangedNotification" as CFString),
                nil, nil, true)
            DispatchQueue.main.async {
                guard let self else { return }
                Log.lifecycle("Dark Mode toggled to \(dark ? "Dark" : "Light") (defaults fallback)")
                self.inputStatus.stringValue = dark ? "Dark Mode" : "Light Mode"
                self.levelHUD.showSymbol(dark ? "moon.fill" : "sun.max.fill", position: edge)
                self.hapticGeneric()
                self.finishDarkModeToggle()
            }
        }
        do {
            try process.run()
        } catch {
            reportFailure("Could not toggle Dark Mode", symbol: "moon.fill", position: edge)
            finishDarkModeToggle()
        }
    }

    private func postKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) -> Bool {
        guard MediaActions.canPostKeys,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    /// Live app switcher: 4% of the edge's length moves the selection one app.
    private static let appSwitcherStep = 0.04

    private func stepAppSwitcher(edge: Edge, delta: Double) {
        guard MediaActions.canPostKeys else {
            inputStatus.stringValue = "Allow Accessibility for app switching"
            return
        }
        if !appSwitcherActive {
            appSwitcherActive = true
            appSwitcherEdge = edge
            appSwitcherAccumulator = 0
            appSwitcherOpened = false
            appSwitcherStartBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            appSwitcherStartOrder = orderedBundleIDs()
            appSwitcherNetSteps = 0
            postCommandKey(down: true)
            scheduleAppSwitcherWatchdog()
            refreshChipMeters()
        }
        guard appSwitcherEdge == edge else { return }
        // Reverse immediately when the finger changes direction instead of
        // spending the leftover travel from the previous direction first.
        if appSwitcherAccumulator * delta < 0 { appSwitcherAccumulator = 0 }
        appSwitcherAccumulator += delta
        let threshold = Self.appSwitcherStep
        let direction = appSwitcherAccumulator >= 0 ? 1.0 : -1.0
        let steps = min(3, Int(abs(appSwitcherAccumulator) / threshold))
        if steps > 0 {
            // The macOS switcher walks the icon row left-to-right: Tab moves
            // the selection right, Shift-Tab moves it left. Map those to the
            // finger's direction along the edge.
            let flags: CGEventFlags = direction > 0
                ? .maskCommand : [.maskCommand, .maskShift]
            for _ in 0..<steps {
                guard postKeyCombo(keyCode: 48, flags: flags) else { break }
                appSwitcherNetSteps += direction > 0 ? 1 : -1
            }
            // Our own Tabs must not trip the typing guard mid-swipe.
            rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
            appSwitcherOpened = true
            hapticStep()
            appSwitcherAccumulator -= Double(steps) * direction * threshold
            inputStatus.stringValue = direction > 0 ? "App switcher →" : "App switcher ←"
            refreshChipMeters()
            Log.input("App switcher \(direction > 0 ? "right" : "left"), delta \(String(format: "%.3f", delta))")
        }
    }

    /// Command must be posted as a modifier transition (`flagsChanged`), not
    /// as a key event: the system switcher ignores a synthetic ⌘ key-down, so
    /// it never opened, and a key-up likewise cannot commit it. Posted this
    /// way the real switcher opens, steps and commits on release.
    private func postCommandKey(down: Bool) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: down) else { return }
        event.type = .flagsChanged
        event.flags = down ? .maskCommand : []
        event.post(tap: .cghidEventTap)
    }

    /// Safety net for a missed lift or a cancelled multi-touch gesture:
    /// never leave Command logically held.
    private func scheduleAppSwitcherWatchdog() {
        appSwitcherWatchdog?.invalidate()
        let timer = Timer(timeInterval: 10, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.cancelAppSwitcher() }
        }
        RunLoop.main.add(timer, forMode: .common)
        appSwitcherWatchdog = timer
    }

    /// Releasing Command is what commits the system switcher and opens the
    /// highlighted app; no Enter or click is needed.
    private func finishAppSwitcher() {
        endAppSwitcher(cancel: false)
    }

    /// A second finger, input-off or termination should not switch apps:
    /// Escape dismisses the overlay before Command is released.
    private func cancelAppSwitcher() {
        endAppSwitcher(cancel: true)
    }

    private func endAppSwitcher(cancel: Bool) {
        guard appSwitcherActive else { return }
        appSwitcherActive = false
        appSwitcherEdge = nil
        appSwitcherAccumulator = 0
        appSwitcherWatchdog?.invalidate()
        appSwitcherWatchdog = nil
        let opened = appSwitcherOpened
        let startBundleID = appSwitcherStartBundleID
        let netSteps = appSwitcherNetSteps
        let startOrder = appSwitcherStartOrder
        appSwitcherStartBundleID = nil
        appSwitcherStartOrder = []
        appSwitcherNetSteps = 0
        if cancel, opened {
            rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
            _ = postKeyCombo(keyCode: 53, flags: [])
        }
        appSwitcherOpened = false
        Log.input("App switcher \(cancel ? "cancelled" : "committed"), opened \(opened)")
        postCommandKey(down: false)
        inputStatus.stringValue = "App switcher"
        refreshChipMeters()
        // Conservative correction: macOS drops some commits — releasing
        // Command on a hidden app, or one with no windows open (Finder is
        // the classic case), leaves the previous app in front. Only when
        // the frontmost app is still the one we started on despite net
        // steps away from it do we step in, and then we activate the app
        // the steps pointed at (from the order captured at session start)
        // directly. A commit that already worked is never overridden.
        guard !cancel, opened, netSteps != 0,
              let startBundleID,
              let startIndex = startOrder.firstIndex(of: startBundleID) else { return }
        let targetIndex = min(startOrder.count - 1, max(0, startIndex + netSteps))
        guard targetIndex != startIndex, startOrder.indices.contains(targetIndex) else { return }
        let targetBundleID = startOrder[targetIndex]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self,
                  let target = NSWorkspace.shared.runningApplications.first(where: {
                      $0.bundleIdentifier == targetBundleID
                  }) else { return }
            let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let noWindows = !self.hasVisibleWindows(target)
            // A hidden app (Finder is the usual one) can become "frontmost"
            // while staying hidden, so the old start-app-only test missed it.
            // Closing the last window (red X) keeps the app running with no
            // windows: on that path a plain activation only shows the menu
            // bar, so treat it as dropped too and reopen one.
            let dropped = frontmostID == startBundleID
                || (frontmostID == targetBundleID && (target.isHidden || noWindows))
            guard dropped else { return }
            target.unhide()
            target.activate(options: [.activateAllWindows])
            // Ask the app element to become frontmost; this also surfaces an
            // app that had every window closed.
            let element = AXUIElementCreateApplication(target.processIdentifier)
            AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            if noWindows { self.reopenTargetWithoutWindows(target) }
            Log.input("App switcher correction activated \(targetBundleID)")
            self.inputStatus.stringValue = "App switcher · \(target.localizedName ?? targetBundleID)"
            self.noteFrontmost(targetBundleID)
        }
    }

    /// True when the app exposes at least one window to Accessibility. Finder
    /// with every window closed reports none.
    private func hasVisibleWindows(_ app: NSRunningApplication) -> Bool {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        return !windows.isEmpty
    }

    /// A committed switch to an app with no windows should still produce
    /// something to use. Finder opens the home folder; EdgePilot re-shows its
    /// own window; other apps get a normal reopen event so they can decide.
    private func reopenTargetWithoutWindows(_ target: NSRunningApplication) {
        if target.bundleIdentifier == Bundle.main.bundleIdentifier {
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        if target.bundleIdentifier == "com.apple.finder" {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()))
            return
        }
        guard let url = target.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private func runDiscreteEdgeAction(_ action: EdgeAction, edge: Edge) {
        switch action {
        case .nextWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: .maskCommand)
                ? "Next window" : "Allow Accessibility for window shortcuts"
        case .previousWindow:
            inputStatus.stringValue = postKeyCombo(keyCode: 50, flags: [.maskCommand, .maskShift])
                ? "Previous window" : "Allow Accessibility for window shortcuts"
        case .emoji:
            inputStatus.stringValue = postKeyCombo(keyCode: 49, flags: [.maskCommand, .maskControl])
                ? "Emoji picker" : "Allow Accessibility for the Emoji picker"
        case .dictation:
            toggleDictation()
        case .snippet:
            pasteEdgeSnippet(edge)
        default:
            break
        }
    }

    /// Posting the Fn key toggles Dictation when it is enabled in Keyboard
    /// settings; without that system setting it does nothing, so the status
    /// line says so rather than claiming success.
    private func toggleDictation() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 63, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 63, keyDown: false) else {
            inputStatus.stringValue = "Dictation unavailable"
            return
        }
        down.flags = .maskSecondaryFn
        up.flags = .maskSecondaryFn
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        inputStatus.stringValue = "Dictation toggled (if enabled in Keyboard settings)"
    }

    private func openEdgeApplication(_ edge: Edge) {
        guard let path = edgeApplications[edge] else {
            inputStatus.stringValue = "Choose an app for this edge"
            return
        }
        let name = Self.applicationName(for: path)
        if !FileManager.default.fileExists(atPath: path) {
            inputStatus.stringValue = "\(name) could not be found"
        } else if NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
            inputStatus.stringValue = "Opened \(name)"
        } else {
            inputStatus.stringValue = "Could not open \(name)"
        }
    }

    private func pasteEdgeSnippet(_ edge: Edge) {
        guard let text = edgeSnippets[edge], !text.isEmpty else {
            inputStatus.stringValue = "Set a snippet for this edge"
            return
        }
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        guard postKeyCombo(keyCode: 9, flags: .maskCommand) else {
            if let previous {
                pasteboard.clearContents()
                pasteboard.setString(previous, forType: .string)
            }
            inputStatus.stringValue = "Allow Accessibility to paste snippets"
            return
        }
        inputStatus.stringValue = "Pasted snippet"
        if let previous {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                pasteboard.clearContents()
                pasteboard.setString(previous, forType: .string)
            }
        }
    }

    /// Practice mode: run the same level maths and HUD so a gesture can be
    /// calibrated, but never touch the device, player, or scroll position.
    private func previewInput(action: EdgeAction, edge: Edge, scaled: Double) {
        switch action {
        case .volume:
            let level = min(1, max(0, (previewVolume ?? currentVolume) - scaled))
            previewVolume = level
            levelHUD.show(symbol: currentOutputSymbol, value: level, position: edge)
            hapticTick(action: .volume, level: level)
        case .brightness:
            let level = min(1, max(0, (previewBrightness ?? currentBrightness) - scaled))
            previewBrightness = level
            let symbol = DisplayBrightness.displayUnderCursor()
                .map { Self.brightnessSymbol(for: $0) } ?? "sun.max.fill"
            levelHUD.show(symbol: symbol, value: level, position: edge)
            hapticTick(action: .brightness, level: level)
        case .keyboard:
            let direction = (edge == .left || edge == .right) ? -scaled : scaled
            let level = min(1, max(0, (previewKeyboard ?? currentKeyboard) + direction))
            previewKeyboard = level
            levelHUD.show(symbol: "light.max", value: level, position: edge)
            hapticTick(action: .keyboard, level: level)
        case .media:
            // Practice scrubbing runs against a fixed five-minute demo
            // timeline, starting at 0:00, using the same accumulator
            // thresholds as real scrubbing so the bar and timer move
            // exactly as they would for a real track. Nothing is sought.
            if previewPosition == nil { previewPosition = 0 }
            previewMediaAccumulator += scaled
            if abs(previewMediaAccumulator) >= 0.05 {
                let steps = min(3, max(1, Int(abs(previewMediaAccumulator) / 0.05)))
                if var position = previewPosition {
                    position += (previewMediaAccumulator > 0 ? 15.0 : -15.0) * Double(steps)
                    previewPosition = min(300, max(0, position))
                }
                previewMediaAccumulator = 0
            }
            let position = previewPosition ?? 0
            let demoText = "\(MediaActions.formatTime(position)) / \(MediaActions.formatTime(300))"
            levelHUD.showText(symbol: "waveform", valueText: demoText,
                              fill: position / 300, position: edge)
            inputStatus.stringValue = scaled > 0 ? "Practice: scrub forward" : "Practice: scrub backward"
        case .nextWindow, .previousWindow,
             .snippet, .emoji, .dictation, .appSwitcher:
            levelHUD.showText(symbol: action.symbol, valueText: "Practice", fill: 1, position: edge)
            inputStatus.stringValue = "Practice: \(action.rawValue)"
        case .off:
            break
        }
        refreshChipMeters()
    }

    @objc private func changeSensitivity(_ sender: NSSlider) {
        sensitivity = sender.doubleValue
        persistCurrentSettings()
        sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
    }

    /// Session-wide timestamp of the last key-down. This is a public API that
    /// needs no event tap and no Input Monitoring grant, so the guard keeps
    /// working after every rebuild (the tap version silently stopped when the
    /// ad-hoc signature changed).
    private func typingRecently() -> Bool {
        guard typingGuardEnabled else { return false }
        let since = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        return since >= 0 && since < 1.0
    }

    /// A rejected system write used to be invisible: no HUD, only a sidebar
    /// line. Surface it in the same place a successful adjustment appears.
    private func reportFailure(_ message: String, symbol: String, position: Edge) {
        inputStatus.stringValue = message
        levelHUD.showUnavailable(symbol: symbol, position: position)
        guard lastActionFailure != message else { return }
        lastActionFailure = message
        Log.failure(message)
    }

    @objc private func navigate(_ sender: NSButton) {
        guard let page = sender.identifier?.rawValue else { return }
        openPage(page)
    }

    private func openPage(_ page: String) {
        if showingWelcome {
            // Navigating away counts as dismissing the welcome.
            markWelcomeSeen()
            showingWelcome = false
        }
        let pageOrder = ["Trackpad", "Apps", "Gestures", "Devices", "Settings", "How to Use"]
        let previousIndex = pageOrder.firstIndex(of: selectedPage) ?? 0
        selectedPage = switch page {
        case "Edges", "Corners": "Trackpad"
        default: page
        }
        let nextIndex = pageOrder.firstIndex(of: selectedPage) ?? previousIndex
        let direction: CGFloat = nextIndex > previousIndex ? 1
            : (nextIndex < previousIndex ? -1 : 0)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animateNavigation = direction != 0 && !reduceMotion
        for (name, button) in navButtons {
            if let sidebarButton = button as? SidebarButton {
                sidebarButton.setSelected(name == selectedPage, animated: animateNavigation)
            } else {
                button.contentTintColor = name == selectedPage ? Ink.accent : Ink.muted
                button.layer?.backgroundColor = name == selectedPage ? Ink.raised.cgColor : NSColor.clear.cgColor
            }
        }
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Apps": showProfilesPage()
        case "Gestures": showGesturesPage()
        case "Devices": showDevicesPage()
        case "Settings": showSettingsPage()
        case "How to Use": showHowToUsePage()
        default: showTrackpadPage()
        }
        // Slide + fade in the direction of travel instead of a hard cut.
        // Same-page rebuilds (for example a palette change, which fades on
        // its own) and Reduce Motion stay instant.
        // Animate the page's top-level subviews (header, cards, notes)
        // individually: the scroll document's own layer does not reliably
        // composite animations, whereas subview layers (the cards already
        // draw borders/shadows in theirs) present every frame.
        let timing = CAMediaTimingFunction(name: .easeOut)
        func pageFade() -> CABasicAnimation {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.3
            fade.timingFunction = timing
            return fade
        }
        func pageSlide() -> CABasicAnimation {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = direction * 16
            slide.toValue = 0
            slide.duration = 0.3
            slide.timingFunction = timing
            return slide
        }
        for subview in content.subviews {
            subview.wantsLayer = true
            guard let layer = subview.layer else { continue }
            if animateNavigation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
                layer.add(pageFade(), forKey: "edgePilotPageFade")
                layer.add(pageSlide(), forKey: "edgePilotPageSlide")
            } else {
                layer.removeAnimation(forKey: "edgePilotPageFade")
                layer.removeAnimation(forKey: "edgePilotPageSlide")
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
            }
        }
        // Let the new page settle, then undo any width the fitting pass added
        // without moving the left edge.
        DispatchQueue.main.async { [weak self] in self?.normalizeWindowWidth() }
    }

    private func showProfilesPage() {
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

    private func appIcon(for bundleIdentifier: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Small state pill used in the app list. Non-tinted pills read as neutral
    /// metadata; tinted pills mark the profile currently being edited.
    private func badge(_ text: String, tinted: Bool) -> NSView {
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

    @objc private func chooseBlockedApp() {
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

    @objc private func removeBlockedApp(_ sender: NSButton) {
        guard let bundleIdentifier = sender.identifier?.rawValue else { return }
        gestureBlacklist.remove(bundleIdentifier)
        persistBlacklist()
        Log.lifecycle("Unblocked gestures in \(bundleIdentifier)")
        updateBlacklistState(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        showProfilesPage()
    }

    private func persistBlacklist() {
        UserDefaults.standard.set(gestureBlacklist.sorted(), forKey: "edgePilotGestureBlacklist")
    }

    @objc private func chooseAppProfile() {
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

    @objc private func removeAppProfile(_ sender: NSButton) {
        guard let bundleIdentifier = sender.identifier?.rawValue,
              let profile = appProfiles[bundleIdentifier] else { return }
        if confirmThemed(title: "Remove \(profile.applicationName) controls?",
                         message: "This deletes only this app's edge and corner assignments. Default settings and other apps are unaffected.",
                         confirmTitle: "Remove") {
            deleteAppProfile(bundleIdentifier)
        }
    }

    private func deleteAppProfile(_ bundleIdentifier: String) {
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

    /// One-line description under the Theme picker for the selected mode.
    private func themeDescription(_ mode: ThemeMode) -> String {
        switch mode {
        case .auto: return "Auto — uses the colours of your Mac's wallpaper"
        case .light: return "Light — pale sage surfaces with deep green accents"
        case .dark: return "Dark — deep green surfaces with lime accents"
        }
    }

    /// Palette changes rebuild the window because the custom surfaces draw
    /// from resolved colours rather than dynamic system ones. Rebuilding also
    /// keeps every card, chip, and the sidebar on the same palette.
    @objc private func changeTheme(_ sender: ThemePicker) {
        switch sender.mode {
        case .auto:
            enableWallpaperTheme()
        case .light, .dark:
            wallpaperThemeEnabled = false
            stopWallpaperThemeTracking()
            if let theme = sender.mode.theme {
                applyTheme(theme, reason: "theme picker")
            }
        }
    }

    /// Turns Auto on. Ordinary wallpaper files can be measured without any
    /// permission; a picture inside another app's container (wallpaper apps)
    /// cannot be opened, so that case asks for Screen Recording once.
    private func enableWallpaperTheme() {
        if let seed = WallpaperTheme.readableSeed() {
            wallpaperThemeEnabled = true
            startWallpaperThemeTracking()
            applyWallpaperPalette(seed, reason: "wallpaper file")
            return
        }
        guard #available(macOS 14.0, *) else {
            showThemedMessage(
                title: "This wallpaper can't be sampled",
                message: "The picture lives inside another app, and this version of macOS can't measure it. Choose Light or Dark instead.")
            rebuildSettingsPreservingScroll()
            return
        }
        guard !CGPreflightScreenCaptureAccess() else {
            wallpaperThemeEnabled = true
            startWallpaperThemeTracking()
            refreshWallpaperTheme(force: true)
            return
        }
        let accepted = confirmThemed(
            title: "Match your wallpaper?",
            message: "This wallpaper lives inside another app, so EdgePilot needs a small, low-resolution sample of the desktop picture to colour the app to match it. macOS asks for Screen Recording permission for that. The sample is only measured on this Mac. If the permission is off, EdgePilot opens the setting — turn on EdgePilot, then quit and reopen it.",
            confirmTitle: "Continue")
        guard accepted else {
            // Put the picker back on the palette that is actually in use.
            rebuildSettingsPreservingScroll()
            return
        }
        wallpaperThemeEnabled = true
        startWallpaperThemeTracking()
        // The system alert's affirmative button opens System Settings instead
        // of granting here, and after a denial the alert does not appear
        // again. Open the exact pane so Auto always has a way forward; the
        // sample resolves after the grant and a relaunch.
        if CGRequestScreenCaptureAccess() {
            refreshWallpaperTheme(force: true)
        } else {
            Log.lifecycle("Screen Recording off; opening the Screen Recording pane")
            openScreenRecordingSettings()
        }
    }

    /// The Appearance card's warning row and the Auto flow share this check:
    /// Auto is on, the picture lives inside another app, and Screen Recording
    /// has not been granted yet.
    private func wallpaperPermissionNeeded() -> Bool {
        guard wallpaperThemeEnabled else { return false }
        if #available(macOS 14.0, *) {
            return !CGPreflightScreenCaptureAccess() && !WallpaperTheme.hasReadableFile()
        }
        return false
    }

    @objc private func openWallpaperSettings() {
        openScreenRecordingSettings()
    }

    private func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        else { return }
        NSWorkspace.shared.open(url)
    }

    private func applyTheme(_ theme: AppTheme, reason: String) {
        guard theme != AppTheme.current || Ink.wallpaper != nil else { return }
        // Manual Light or Dark restores the fixed Sage palette.
        Ink.wallpaper = nil
        lastWallpaperSeed = nil
        AppTheme.current = theme
        rebuildWindowForPalette(
            note: "Theme changed to \(theme.rawValue) (\(reason))")
    }

    /// Generates and applies the full palette from the sampled wallpaper.
    private func applyWallpaperPalette(_ seed: WallpaperPaletteSeed, reason: String) {
        if inkWallpaperMatches(seed) && !windowPaletteStale { return }
        lastWallpaperSeed = seed
        Ink.wallpaper = seed.palette
        // Remember the seed so the first frame after a relaunch is already
        // wallpaper-coloured, even before the picture is sampled again.
        seed.save()
        AppTheme.current = seed.isDark ? .dark : .light
        rebuildWindowForPalette(
            note: "Wallpaper palette h \(String(format: "%.2f/%.2f", seed.surfaceHue, seed.accentHue)) "
                + "s \(String(format: "%.2f/%.2f", seed.surfaceSaturation, seed.accentSaturation)) "
                + "\(seed.isDark ? "dark" : "light") (\(reason))")
    }

    private func inkWallpaperMatches(_ seed: WallpaperPaletteSeed) -> Bool {
        Ink.wallpaper != nil
            && lastWallpaperSeed?.matches(seed) == true
            && AppTheme.current.isDark == seed.isDark
    }

    private func rebuildWindowForPalette(note: String) {
        // Activation can arrive (inside the crash-restore prompt) before
        // applicationDidFinishLaunching has built the window; the launch
        // path applies the palette again once the window exists.
        guard window != nil, content != nil else { return }
        // While Mission Control is presenting, rebuilding replaces the
        // content view and WindowServer snaps the fresh surface straight
        // to its final thumbnail slot instead of interpolating like every
        // other window. Defer via the stale flag (applied on activation).
        if missionControlPresenting() {
            windowPaletteStale = true
            return
        }
        let appearance = NSAppearance(named: AppTheme.current.appearance)
        if NSApp.appearance?.name != appearance?.name { NSApp.appearance = appearance }
        if window.appearance?.name != appearance?.name { window.appearance = appearance }
        levelHUD.applyTheme()
        inputHUD.applyTheme()
        AppIcon.apply()
        updateDropdownTint()
        Log.lifecycle(note)
        // A window on another Space is not on screen; defer until its Space
        // is active again. A window on the active Space keeps tracking the
        // wallpaper even when another app is frontmost, so the theme is
        // already right when the user looks at it.
        guard window.isOnActiveSpace else {
            windowPaletteStale = true
            return
        }
        windowPaletteStale = false
        // Use the full window frame, not contentLayoutRect: the latter excludes
        // the titlebar, so restoring it shaved 28 pt off the bottom on every
        // switch.
        let frame = window.frame
        // Rebuilding the window replaces the page's scroll view, which would
        // otherwise jump back to the top. Keep the reader where they were.
        let scrollOrigin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        // Snapshot cross-dissolve instead of fading through blank: capture
        // the old content, rebuild underneath it, fade the snapshot out.
        // Right after a Space switch the window has only just appeared, so
        // cross-fading there looks like the window disappearing; snap in
        // that case instead (and always under Reduce Motion).
        let justSwitchedSpace = Date().timeIntervalSince(lastSpaceChange) < 0.8
        let wasKey = window.isKeyWindow
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || justSwitchedSpace
        paletteGeneration += 1
        let generation = paletteGeneration
        paletteSnapshotView?.removeFromSuperview()
        paletteSnapshotView = nil
        var snapshotImage: NSImage?
        if !reduceMotion,
           let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: rep)
            let image = NSImage(size: rep.size)
            image.addRepresentation(rep)
            snapshotImage = image
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.buildWindow()
            // Replacing the content view can drop key status, which on an
            // active app hands the front slot to another window. The window
            // was frontmost before the rebuild; keep it there.
            if wasKey, NSApp.isActive, !self.window.isKeyWindow {
                self.window.makeKeyAndOrderFront(nil)
            }
            // Restoring the same frame is enough; only resize when the
            // rebuild actually changed it. Touching the frame of a window
            // that is behind another app can raise it mid-swipe.
            if self.window.frame != frame {
                self.window.setFrame(frame, display: true)
            }
            self.restoreScroll(scrollOrigin)
            if !reduceMotion, let snapshotImage {
                let overlay = NSImageView(image: snapshotImage)
                overlay.imageScaling = .scaleNone
                overlay.wantsLayer = true
                overlay.frame = self.content.bounds
                overlay.autoresizingMask = [.width, .height]
                self.content.addSubview(overlay)
                self.paletteSnapshotView = overlay
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.26
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    overlay.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    guard let self, self.paletteGeneration == generation else { return }
                    self.paletteSnapshotView?.removeFromSuperview()
                    self.paletteSnapshotView = nil
                })
            }
        }
    }

    /// Samples the desktop picture and applies the generated palette. Called
    /// on launch, on wallpaper changes, after wake, and when EdgePilot becomes
    /// active (which is also how the app picks up a Screen Recording grant).
    private func refreshWallpaperTheme(force: Bool = false, onlyIfChanged: Bool = false, settleConfirm: Bool = false) {
        guard wallpaperThemeEnabled, !showingWelcome, themedDialogPanel == nil else { return }
        guard !wallpaperThemeCheckInFlight else { return }
        // A full-screen app's Space has no wallpaper window for ScreenCaptureKit
        // to see, so it returns the app itself. That is what repainted the UI
        // black/white 1–2 s after the Input banner appeared (and after leaving
        // full screen). Keep the last desktop palette and sample again when a
        // normal desktop Space is active.
        guard !WallpaperTheme.activeSpaceIsNotDesktop() else { return }
        // Capturing/rebuilding during Mission Control stalls this window's
        // thumbnail surface; defer (the stale path applies it afterwards).
        guard !missionControlPresenting() else {
            windowPaletteStale = true
            return
        }
        // Event-only mode (one picture everywhere): activation/wake checks
        // first compare this Space's sampled file identity, so bringing
        // EdgePilot forward does not capture again for the same picture.
        let sampleSpaceID = WallpaperTheme.activeSpaceID()
        let sampleFileIdentity = WallpaperTheme.fileIdentity()
        if onlyIfChanged, WallpaperTheme.identityMatches(
            lastSampleFileBySpace[sampleSpaceID], sampleFileIdentity) {
            return
        }
        let now = Date()
        // The per-Space sampler fires every 10 s; a 12 s throttle skipped
        // every other tick, so "re-samples every 10 s" actually took 20 s.
        if !force, now.timeIntervalSince(lastWallpaperThemeCheck) < 8 { return }
        lastWallpaperThemeCheck = now
        wallpaperThemeCheckInFlight = true
        wallpaperRefreshGeneration += 1
        let generation = wallpaperRefreshGeneration
        Task { @MainActor [weak self] in
            guard let self else { return }
            var seed = await WallpaperTheme.sample()
            // A picture change crossfades over ~1 s: a sample taken in the
            // first moments blends old and new pictures (verified: a blend
            // seed then stuck via identity gating). When the trigger knows
            // the picture just changed, wait for it to settle and re-sample.
            if settleConfirm {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                // The guards were checked at entry, but a Space switch or
                // Mission Control can begin during the wait; sampling
                // then captures the transition (own window included).
                // Abort instead: no identity is stored, so the watcher
                // or next activation re-samples from a settled desktop.
                if WallpaperTheme.activeSpaceIsNotDesktop() || self.missionControlPresenting() {
                    seed = nil
                } else if let confirmed = await WallpaperTheme.sample() {
                    seed = confirmed
                }
            } else if force, let sample = seed,
               sample.luminance < 0.08
                   || ((lastWallpaperSeed?.surfaceSaturation ?? 0) > 0.10
                       && sample.surfaceSaturation <= 0.06) {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if !WallpaperTheme.activeSpaceIsNotDesktop(), !self.missionControlPresenting() {
                    seed = await WallpaperTheme.sample()
                }
            }
            self.wallpaperThemeCheckInFlight = false
            guard self.wallpaperThemeEnabled,
                  self.themedDialogPanel == nil, !self.showingWelcome else { return }
            guard let seed else {
                if force {
                    let permission = CGPreflightScreenCaptureAccess() ? "on" : "off"
                    Log.lifecycle("Wallpaper theme: no sample (Screen Recording \(permission))")
                }
                return
            }
            // A sample matching the palette already on screen is either
            // the same picture re-sampled or EdgePilot's own window
            // leaking into the capture mid-transition (its colours are
            // by definition the current palette). Discard it: keep the
            // current palette and saved seed, but remember the picture
            // identity in memory so triggers do not capture in a loop.
            // A genuine new picture with colours this close looks the
            // same either way.
            if let current = lastWallpaperSeed, seed.matches(current) {
                if let sampleFileIdentity {
                    lastSampleFileBySpace[sampleSpaceID] = sampleFileIdentity
                }
                Log.lifecycle("Wallpaper theme: sample matches current palette, kept")
                return
            }
            if let sampleFileIdentity {
                lastSampleFileBySpace[sampleSpaceID] = sampleFileIdentity
                UserDefaults.standard.set(sampleFileIdentity,
                                          forKey: Self.wallpaperSampleIdentityKey)
            }
            wallpaperSeedBySpace[sampleSpaceID] = seed
            lastWallpaperSamplePermission = CGPreflightScreenCaptureAccess()
            // A failed sample keeps the last generated palette on screen.
            self.applyWallpaperPalette(seed, reason: "wallpaper")
            if settleConfirm {
                // A change noticed while Mission Control is open samples
                // the overview (blurred desktop, window thumbnails), not
                // the picture itself — and storing that identity would
                // block correction until the next change. Re-check once
                // more shortly after, unless a newer sample superseded us.
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                    guard let self, self.wallpaperRefreshGeneration == generation else { return }
                    self.refreshWallpaperTheme(force: true)
                }
            }
        }
    }

    private func startWallpaperThemeTracking() {
        // Change detection is separate from sampling: a stat-only watcher
        // (no capture, no Screen Recording dot) notices a new picture file
        // within seconds and triggers one sample. The distributed
        // notification above is not delivered on this macOS (verified by
        // changing the picture and seeing no callback), so the watcher is
        // what makes changes appear promptly in event-only mode.
        startWallpaperIdentityWatcher()
        // Single-picture setups sample only on events (launch, activation,
        // wake, wallpaper change); the capture timer exists solely to catch
        // per-Space wallpapers, which post no notification.
        guard wallpapersPerSpace, wallpaperThemeTimer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshWallpaperTheme() }
        }
        RunLoop.main.add(timer, forMode: .common)
        wallpaperThemeTimer = timer
    }

    private func stopWallpaperThemeTracking() {
        stopWallpaperCaptureTimer()
        wallpaperIdentityTimer?.invalidate()
        wallpaperIdentityTimer = nil
    }

    /// Stops only the periodic capture timer; the stat-only identity
    /// watcher keeps running so genuine changes still appear promptly.
    private func stopWallpaperCaptureTimer() {
        wallpaperThemeTimer?.invalidate()
        wallpaperThemeTimer = nil
    }

    private func startWallpaperIdentityWatcher() {
        guard wallpaperIdentityTimer == nil else { return }
        let timer = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkWallpaperIdentityChanged() }
        }
        RunLoop.main.add(timer, forMode: .common)
        wallpaperIdentityTimer = timer
    }

    private func checkWallpaperIdentityChanged() {
        // A sample already in flight will store this Space's identity; a
        // second capture here would only race it.
        guard wallpaperThemeEnabled, !wallpaperThemeCheckInFlight,
              let fileIdentity = WallpaperTheme.fileIdentity() else { return }
        let spaceID = WallpaperTheme.activeSpaceID()
        // A Space switch presents a static picture, so only an in-place
        // picture edit (same Space across ticks) needs the settle wait that
        // avoids sampling a crossfade blend.
        let spaceChanged = lastWallpaperIdentitySpace != spaceID
        lastWallpaperIdentitySpace = spaceID
        guard !WallpaperTheme.identityMatches(lastSampleFileBySpace[spaceID], fileIdentity) else {
            return
        }
        refreshWallpaperTheme(force: true, settleConfirm: !spaceChanged)
    }

    @objc private func windowOcclusionChanged(_ notification: Notification) {
        guard window.occlusionState.contains(.visible) else {
            // Covered (full-screen app, Mission Control shield, leaving):
            // stop polling and undo any transition hide — the window is not
            // being presented as itself, and ordering/alpha churn here
            // stalls Mission Control thumbnails.
            restoreTransitionWindow()
            demotePollGeneration += 1
            return
        }
        guard !NSApp.isActive else { return }
        // Commit the window surface now: after full-screen occlusion the
        // backing store can be stale/purged, and Mission Control snapshots
        // windows at expose entry — a late commit makes this thumbnail
        // arrive after the animation started and snap into place instead
        // of scaling with the others. Force a redraw (displayIfNeeded
        // alone is a no-op when nothing is marked dirty, which is exactly
        // the purged-after-occlusion case).
        window.contentView?.needsDisplay = true
        window.displayIfNeeded()
        // A palette deferred during Mission Control applies as soon as the
        // window is presented outside it again (otherwise it would wait
        // for the next activation while showing the wrong Space's theme).
        if windowPaletteStale {
            windowPaletteStale = false
            refreshWallpaperTheme(force: true)
        }
        // Start the poll 300 ms later, revalidated. Entering Mission
        // Control from a full-screen Space fires this same occlusion
        // signal; polling (a window-list query every 10 ms) during expose
        // entry starves this window's surface commits, so its thumbnail
        // froze mid-animation and teleported when the poll cancelled.
        // Real Space raises land ~450 ms after occlusion-visible, so a
        // 300 ms delayed start still covers them. No window-list query is
        // made in the meantime, keeping WindowServer free to snapshot
        // this window for the expose animation.
        let token = demotePollGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            guard let self, self.demotePollGeneration == token,
                  !NSApp.isActive,
                  self.window.occlusionState.contains(.visible),
                  !self.missionControlPresenting() else { return }
            // Multi-Space window not on the active Space here means
            // Mission Control/transition (its CG bounds stay unscaled
            // in the window list, so the presenting check above can
            // miss it): polling or alpha-hiding now churns its
            // thumbnails for the first frames of expose.
            if self.windowIsOnMultipleSpaces(), !self.window.isOnActiveSpace { return }
            self.beginDemotePoll()
            // Arriving from another Space: hide until ordering settles —
            // only 300 ms in, revalidated (see above).
            if !self.window.isOnActiveSpace {
                self.hideWindowForTransition()
            }
        }
    }

    /// Mission Control also presents this window resized to a thumbnail
    /// frame — sometimes before its expose shield window appears in the
    /// window list (notably when entered from a full-screen Space). Either
    /// signal means: restore alpha and stop polling immediately. The size
    /// check uses CG bounds: WindowManager scales the surface server-side,
    /// so the in-app `window.frame` never changes.
    private var lastSettledWindowSize: CGSize?

    private func currentCGWindowSize() -> CGSize? {
        let listed = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]]) ?? []
        guard let entry = listed.first(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }),
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? CGFloat,
              let height = bounds["Height"] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    private func missionControlPresenting() -> Bool {
        missionControlPresenting(listed: windowListSnapshot())
    }

    private func missionControlPresenting(listed: [[String: Any]]) -> Bool {
        if listed.contains(where: {
            ($0[kCGWindowOwnerName as String] as? String) == "WindowManager"
                && ($0[kCGWindowName as String] as? String) == "ExposeShieldWindow"
        }) { return true }
        guard let settled = lastSettledWindowSize,
              let entry = listed.first(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }),
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? CGFloat,
              let height = bounds["Height"] as? CGFloat else { return false }
        return CGSize(width: width, height: height) != settled
    }

    /// While a transition is settling and EdgePilot is in the background,
    /// the window can be presented above the frontmost app for the final
    /// animation frames before any ordering fix can land. Hide it for that
    /// window (~0.5 s) and restore it once the demote poll confirms it sits
    /// below the frontmost app — or immediately if EdgePilot becomes active.
    private var transitionHiddenWindow = false

    private func hideWindowForTransition() {
        // Accessory mode must not alpha-hide the EdgePilot window during a
        // Space arrival: that exposes the unrelated app window underneath
        // for the duration of the demote poll.
        guard !hideFromDock, !transitionHiddenWindow, !NSApp.isActive, window.isVisible,
              !window.isMiniaturized else { return }
        transitionHiddenWindow = true
        window.alphaValue = 0
    }

    private func restoreTransitionWindow() {
        guard transitionHiddenWindow else { return }
        transitionHiddenWindow = false
        window.alphaValue = 1
    }

    /// Returning to this window's Space can briefly raise the window above
    /// the frontmost app's windows (the Window Server restores the Space's
    /// windows frontmost-first, then re-applies the active app a frame
    /// later). When EdgePilot is not the active app, put the window back
    /// below the topmost real window beneath it right away instead of
    /// letting that stale ordering show. No `isOnActiveSpace` requirement:
    /// the raise begins during the final frames of the transition, before
    /// the Space notification fires, and the poll below runs from the
    /// earlier occlusion-visible signal.
    private var demotePollGeneration = 0

    /// Returns true when the window is settled (not above the frontmost
    /// app's topmost real window), false while still transitioning.
    private func demoteWindowIfRaisedBehindActiveApp() -> Bool {
        demoteWindowIfRaisedBehindActiveApp(listed: windowListSnapshot())
    }

    private func windowListSnapshot() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                    kCGNullWindowID) as? [[String: Any]]) ?? []
    }

    private func demoteWindowIfRaisedBehindActiveApp(listed: [[String: Any]]) -> Bool {
        guard !NSApp.isActive, window.isVisible, !window.isMiniaturized,
              let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.bundleIdentifier != Bundle.main.bundleIdentifier,
              let frontmostName = frontmost.localizedName else { return true }
        let layer0 = listed.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        guard let ours = layer0.firstIndex(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }) else { return false }
        func isReal(_ candidate: [String: Any]) -> Bool {
            guard let alpha = candidate[kCGWindowAlpha as String] as? Double, alpha > 0.5,
                  let bounds = candidate[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? CGFloat,
                  let height = bounds["Height"] as? CGFloat,
                  width * height > 5_000 else { return false }
            return true
        }
        // Demote when we sit above the frontmost app's topmost real window
        // (the raise can put us there while full-screen strips still cover
        // the merged list), or when we are topmost outright — below the
        // first real window beneath us, skipping alpha-0 offscreen stubs
        // (e.g. TypeWhisper's 1×1 window parked at −9999).
        let target: [String: Any]?
        if let frontIndex = layer0.firstIndex(where: {
            isReal($0) && ($0[kCGWindowOwnerName as String] as? String) == frontmostName
        }), ours < frontIndex {
            target = layer0[frontIndex]
        } else if ours == 0 {
            target = layer0.dropFirst().first { isReal($0) }
        } else {
            target = nil
        }
        guard let below = target,
              let belowNumber = below[kCGWindowNumber as String] as? Int else { return true }
        window.order(.below, relativeTo: belowNumber)
        return true
    }

    /// Polls the demote check every 10 ms for ~1.2 s, one window-list
    /// snapshot per step (Mission Control check first, from the same
    /// snapshot). A new poll (new transition) supersedes the previous one
    /// via the generation counter. Restores a transition-hidden window as
    /// soon as ordering settles (or EdgePilot activates), and always at
    /// the end of the poll.
    /// True when the main window lives on more than one Space (Mission
    /// Control assignment or canJoinAllSpaces). Such a window is on the
    /// active Space everywhere, and WindowManager does not scale its
    /// single CG window-list entry during expose — both facts break
    /// the transition machinery's assumptions (see call sites).
    private func windowIsOnMultipleSpaces() -> Bool {
        window.collectionBehavior.contains(.canJoinAllSpaces)
            || WallpaperTheme.windowIsOnMultipleSpaces(window.windowNumber)
    }

    private func beginDemotePoll() {
        demotePollGeneration += 1
        let generation = demotePollGeneration
        let multiSpace = windowIsOnMultipleSpaces()
        for step in 0..<120 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.01) { [weak self] in
                guard let self, self.demotePollGeneration == generation else { return }
                let listed = self.windowListSnapshot()
                if self.missionControlPresenting(listed: listed) {
                    self.restoreTransitionWindow()
                    self.demotePollGeneration += 1
                    return
                }
                if multiSpace, !self.window.isOnActiveSpace {
                    self.restoreTransitionWindow()
                    self.demotePollGeneration += 1
                    return
                }
                let settled = self.demoteWindowIfRaisedBehindActiveApp(listed: listed)
                guard self.transitionHiddenWindow else { return }
                if NSApp.isActive || step == 119 || (settled && self.window.isOnActiveSpace) {
                    if settled && self.window.isOnActiveSpace,
                       let entry = listed.first(where: {
                           ($0[kCGWindowNumber as String] as? Int) == self.window.windowNumber
                       }),
                       let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                       let width = bounds["Width"] as? CGFloat,
                       let height = bounds["Height"] as? CGFloat {
                        self.lastSettledWindowSize = CGSize(width: width, height: height)
                    }
                    self.restoreTransitionWindow()
                    self.demotePollGeneration += 1
                }
            }
        }
    }

    @objc private func systemWallpaperChanged(_ notification: Notification) {
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperTheme(force: true, settleConfirm: true)
    }

    @objc private func systemDidWake(_ notification: Notification) {
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperTheme(force: true, onlyIfChanged: !wallpapersPerSpace)
    }

    @objc private func systemSpaceChanged(_ notification: Notification) {
        lastSpaceChange = Date()
        // A dropdown left open belongs to the Space it was opened on.
        hideStatusDropdown()
        // Mission Control posts a Space change for its second phase. Palette
        // work (rebuild, capture, even ordering queries) then would replace
        // the content view or stall surface commits mid-animation and snap
        // this window's thumbnail. Defer everything until occlusion/
        // activation outside Mission Control. Occlusion is checked first:
        // while the expose shield covers the screen the window is occluded,
        // so this path needs no window-list query at the shield moment.
        if !window.occlusionState.contains(.visible) || missionControlPresenting() {
            windowPaletteStale = true
            demotePollGeneration += 1
            restoreTransitionWindow()
            return
        }
        let returningToFrontSpace = hideFromDock
            && lastKeySpaceID == WallpaperTheme.activeSpaceID()
        if returningToFrontSpace {
            // The user left this Space with EdgePilot in front. Restore it
            // here instead of demoting it behind the window from the other
            // Desktop.
            presentMainWindow()
        } else {
            // Belt and braces: if occlusion missed this transition, hide now
            // (before the settled frames present) and let the poll restore.
            // Arrival only — on departure the window is leaving anyway, and
            // hiding it would blank its Mission Control thumbnail. A
            // multi-Space window is "arriving" on every switch (it never
            // left), so alpha-hiding it just flickers its thumbnails.
            if window.isOnActiveSpace, !windowIsOnMultipleSpaces() { hideWindowForTransition() }
            demoteWindowIfRaisedBehindActiveApp()
            // The raise can begin before this notification (final transition
            // frames); poll briefly to catch it whenever it lands.
            beginDemotePoll()
        }
        // Re-pin before anything asynchronous: leaving a full-screen Space
        // can otherwise show the window in the system appearance for a beat.
        refreshAppearanceNow()
        if NSApp.isActive, window.isKeyWindow {
            // The wallpaper app's overlay may appear just after the Space
            // notification; re-check after the destination Space settles.
            raiseAboveDesktopOverlayIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, NSApp.isActive, self.window.isKeyWindow else { return }
                self.raiseAboveDesktopOverlayIfNeeded()
            }
        }
        guard wallpaperThemeEnabled else { return }
        lastWallpaperThemeCheck = .distantPast
        // Detect the picture change here, even in event-only mode ("No"),
        // instead of waiting for the 4 s identity watcher: the check is a
        // file stat, so the palette update starts on the switch. When this
        // Space's picture is unchanged, its cached palette is reapplied
        // without any capture at all.
        let spaceID = WallpaperTheme.activeSpaceID()
        let identity = WallpaperTheme.fileIdentity()
        lastWallpaperIdentitySpace = spaceID
        if let cached = wallpaperSeedBySpace[spaceID],
           identity == nil || WallpaperTheme.identityMatches(lastSampleFileBySpace[spaceID], identity) {
            applyWallpaperPalette(cached, reason: "Space palette")
            return
        }
        // A Space's picture is static, not crossfading, so no settle wait.
        refreshWallpaperTheme(force: true)
    }

    private func restoreScroll(_ origin: NSPoint) {
        guard let scroll = content.enclosingScrollView else { return }
        window.layoutIfNeeded()
        scroll.layoutSubtreeIfNeeded()
        scroll.documentView?.layoutSubtreeIfNeeded()
        let viewport = scroll.contentView.bounds.height
        let documentHeight = max(scroll.documentView?.frame.height ?? 0,
                                 scroll.documentView?.fittingSize.height ?? 0)
        let y = min(max(0, origin.y), max(0, documentHeight - viewport))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Plain-language guide as its own sidebar page (moved out of Settings
    /// on request), especially for the secondary-action idea (Option/hold
    /// per edge) which is invisible until explained.
    private func showHowToUsePage() {
        clearContent()
        let title = label("How to Use", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Edges, corners, secondary actions and presets — in plain language.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let howCard = card(radius: 14)
        let howCap = eyebrow("HOW TO USE")
        add(howCap, to: howCard, constraints: [
            howCap.leadingAnchor.constraint(equalTo: howCard.leadingAnchor, constant: 16),
            howCap.topAnchor.constraint(equalTo: howCard.topAnchor, constant: 15)
        ])
        var howPrevious: NSView = howCap
        let howTopics: [(icon: String, title: String, detail: String)] = [
            ("keyboard", "Turn gestures on or off",
             "Double-tap Command, click the switch in the menu bar dropdown, or use the Input switch in the sidebar. Input starts off unless you turn on “Start with input on” in Settings."),
            ("rectangle.split.2x2", "Edges: slide to adjust",
             "Slide a finger along a trackpad edge to run its action — brightness, volume, keyboard light or media scrub. App switcher is offered on the top and bottom edges only: while you slide, the macOS switcher follows your finger, and lifting opens the highlighted app immediately. Click an edge chip on Trackpad to change it."),
            ("bolt.fill", "Speed, Shift and Option",
             "Fast flicks move more and coast briefly after you lift. Hold Shift while sliding for fine steps. Hold Option while swiping — or while resting still on the edge — for that edge’s secondary action, chosen per edge under Secondary: mute, Dark Mode, play/pause, switch audio output and so on."),
            ("hand.tap.fill", "Corners: tap once or twice",
             "Touch a corner and lift to run its action. At the top of the corner’s dropdown choose Single tap (one quick touch) or Double tap (two quick touches); the chip badge shows ×1 or ×2."),
            ("display", "Displays and sound output",
             "Brightness follows the pointer: swipe a display’s edge and that display changes, including external monitors over DDC/CI, each remembering its own level. The volume popup shows a speaker symbol for the current output. The Devices page lists every display and output; choose Switch Audio Output as an Option-secondary on a volume edge to cycle outputs one swipe at a time."),
            ("fn", "Activation key and haptic ticks",
             "On the Gestures page, choose Always, Hold fn, or Hold key (then pick ⌃, ⌥, ⌘ or ⇧). With a hold option, edges and corners respond only while that key is down; with the key up the cursor stays free and nothing fires. Practice never needs the key. Haptic ticks are off by default; turn them on for a small trackpad tick at each step while sliding."),
            ("eye", "Practice safely first",
             "Turn on Gesture preview on the Gestures page to see touches live — the pointer freezes only while an edge or corner action is engaged — or Practice mode on Trackpad for a dedicated rehearsal where it stays parked the whole time (press Esc to exit and free it). Nothing changes on your Mac either way."),
            ("paintpalette.fill", "Presets and app profiles",
             "The Trackpad Presets and App buttons only select. Edit presets on the Gestures page, and app gestures on Apps (Save or Cancel there). Auto colours the app from your wallpaper — the Spaces question in Settings controls how often it samples.")
        ]
        for topic in howTopics {
            let row = NSView()
            let icon = symbol(topic.icon, color: Ink.accent, size: 16)
            let detailLabel = label(topic.detail, size: 11, color: Ink.muted)
            detailLabel.maximumNumberOfLines = 0
            detailLabel.lineBreakMode = .byWordWrapping
            detailLabel.cell?.wraps = true
            detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let topicTitle = label(topic.title, size: 12, color: Ink.primary, weight: .semibold)
            let copy = vertical([topicTitle, detailLabel], spacing: 2)
            // Fill the row so wrapping follows the real card width rather
            // than the label's intrinsic width.
            NSLayoutConstraint.activate([
                topicTitle.widthAnchor.constraint(equalTo: copy.widthAnchor),
                detailLabel.widthAnchor.constraint(equalTo: copy.widthAnchor)
            ])
            // The row grows with its copy: a fixed height used to clip the
            // longer topics and centre the icon against the wrong baseline.
            add(icon, to: row, constraints: [
                icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
                icon.topAnchor.constraint(equalTo: row.topAnchor, constant: 1),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16)
            ])
            add(copy, to: row, constraints: [
                copy.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
                copy.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
                copy.topAnchor.constraint(equalTo: row.topAnchor),
                copy.bottomAnchor.constraint(equalTo: row.bottomAnchor)
            ])
            add(row, to: howCard, constraints: [
                row.leadingAnchor.constraint(equalTo: howCard.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: howCard.trailingAnchor),
                row.topAnchor.constraint(equalTo: howPrevious.bottomAnchor, constant: 16)
            ])
            howPrevious = row
        }
        add(howCard, to: content, constraints: [
            howCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            howCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            howCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            howCard.bottomAnchor.constraint(equalTo: howPrevious.bottomAnchor, constant: 18)
        ])
        // Welcome replay as a centred box at the end (was a Settings row).
        let welcomeBox = WelcomeBoxView()
        welcomeBox.wantsLayer = true
        welcomeBox.layer?.backgroundColor = Ink.inset.cgColor
        welcomeBox.layer?.cornerRadius = 12
        welcomeBox.layer?.cornerCurve = .continuous
        welcomeBox.layer?.borderWidth = 1
        welcomeBox.layer?.borderColor = Ink.stroke.cgColor
        welcomeBox.onClick = { [weak self] in self?.showWelcomeFromSettings() }
        let welcomeTitle = label("Show welcome screen", size: 13, color: Ink.primary, weight: .semibold)
        welcomeTitle.alignment = .center
        let welcomeDetail = label("Replay the first-launch demo", size: 11, color: Ink.muted)
        welcomeDetail.alignment = .center
        let welcomeStack = vertical([welcomeTitle, welcomeDetail], spacing: 3)
        add(welcomeStack, to: welcomeBox, constraints: [
            welcomeStack.centerXAnchor.constraint(equalTo: welcomeBox.centerXAnchor),
            welcomeStack.centerYAnchor.constraint(equalTo: welcomeBox.centerYAnchor),
            welcomeStack.leadingAnchor.constraint(greaterThanOrEqualTo: welcomeBox.leadingAnchor, constant: 16),
            welcomeStack.trailingAnchor.constraint(lessThanOrEqualTo: welcomeBox.trailingAnchor, constant: -16)
        ])
        add(welcomeBox, to: content, constraints: [
            welcomeBox.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            welcomeBox.widthAnchor.constraint(equalToConstant: 340),
            welcomeBox.heightAnchor.constraint(equalToConstant: 64),
            welcomeBox.topAnchor.constraint(equalTo: howCard.bottomAnchor, constant: 20)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: welcomeBox.bottomAnchor, constant: 28).isActive = true
    }

    private func showGesturesPage() {
        clearContent()
        let title = label("Gestures", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("How swipes feel and respond.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let feel = card(radius: 14)
        let feelCap = eyebrow("GESTURE FEEL")
        add(feelCap, to: feel, constraints: [
            feelCap.leadingAnchor.constraint(equalTo: feel.leadingAnchor, constant: 16),
            feelCap.topAnchor.constraint(equalTo: feel.topAnchor, constant: 15)
        ])
        let feelHint = label("Tune how swipes respond", size: 11, color: Ink.faint)
        add(feelHint, to: feel, constraints: [
            feelHint.trailingAnchor.constraint(equalTo: feel.trailingAnchor, constant: -16),
            feelHint.centerYAnchor.constraint(equalTo: feelCap.centerYAnchor)
        ])

        let slider = NSSlider(value: sensitivity, minValue: 0.4, maxValue: 2.5, target: self, action: #selector(changeSensitivity(_:)))
        slider.isContinuous = true
        slider.controlSize = .small
        slider.trackFillColor = Ink.accent
        slider.setAccessibilityLabel("Swipe sensitivity")
        slider.widthAnchor.constraint(equalToConstant: 130).isActive = true
        let readout = label("\(Int(sensitivity * 100))%", size: 11, color: Ink.accent, weight: .medium)
        readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        readout.widthAnchor.constraint(equalToConstant: 40).isActive = true
        sensitivityLabel = readout
        var previous: NSView = feelCap
        previous = addSettingsRow(to: feel, after: previous, name: "Swipe sensitivity",
                                  detail: "How far to move for a full adjustment",
                                  accessory: horizontal([slider, readout], spacing: 10))

        let cornerSwitch = ThemedSwitch()
        cornerSwitch.state = cornerTapsEnabled ? .on : .off
        cornerSwitch.controlSize = .small
        cornerSwitch.setAccessibilityLabel("Corner taps")
        cornerSwitch.target = self
        cornerSwitch.action = #selector(toggleCornerTaps(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Corner taps",
                                  detail: "Tap a corner to run its action",
                                  accessory: cornerSwitch)

        let typingSwitch = ThemedSwitch()
        typingSwitch.state = typingGuardEnabled ? .on : .off
        typingSwitch.controlSize = .small
        typingSwitch.setAccessibilityLabel("Typing guard")
        typingSwitch.target = self
        typingSwitch.action = #selector(toggleTypingGuard(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Typing guard",
                                  detail: "Ignore edge swipes for 1 s after typing",
                                  accessory: typingSwitch)

        activationButtons = [("Always", 0), ("Hold fn", 1), ("Hold key", 2)].map { title, tag in
            let button = pillButton(title: title, action: #selector(changeActivationKey(_:)))
            button.tag = tag
            button.setAccessibilityLabel("Activation key: \(title)")
            return button
        }
        let clearActivation = pillButton(title: "×", action: #selector(clearActivationModifier))
        clearActivation.setAccessibilityLabel("Clear activation key and use Always")
        clearActivation.toolTip = "Clear the chosen key and use Always"
        activationKeyClearButton = clearActivation
        let detail = label(activationDetailText(), size: 11, color: Ink.muted)
        activationDetailLabel = detail
        previous = addSettingsRow(to: feel, after: previous, name: "Activation key",
                                  detail: "", accessory: horizontal(activationButtons + [clearActivation], spacing: 6),
                                  detailLabel: detail)
        refreshActivationButtons()

        let hapticsSwitch = ThemedSwitch()
        hapticsSwitch.state = hapticsEnabled ? .on : .off
        hapticsSwitch.controlSize = .small
        hapticsSwitch.setAccessibilityLabel("Haptic ticks")
        hapticsSwitch.target = self
        hapticsSwitch.action = #selector(toggleHaptics(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Haptic ticks",
                                  detail: "Small trackpad tick while sliding (off by default)",
                                  accessory: hapticsSwitch)

        let practiceSwitch = ThemedSwitch()
        practiceSwitch.state = practiceModeEnabled ? .on : .off
        practiceSwitch.controlSize = .small
        practiceSwitch.setAccessibilityLabel("Gesture preview")
        practiceSwitch.target = self
        practiceSwitch.action = #selector(togglePracticeMode(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Gesture preview",
                                  detail: "See touches and zones without applying actions",
                                  accessory: practiceSwitch)

        let autoOffChoices: [(String, Double)] = [("Off", 0), ("5 min", 5), ("15 min", 15), ("30 min", 30), ("60 min", 60)]
        // Themed pills instead of the system segmented bezel, which rendered
        // as a foreign gray box against the palettes.
        autoOffButtons = autoOffChoices.enumerated().map { index, choice in
            let button = pillButton(title: choice.0, action: #selector(changeAutoOffMinutes(_:)))
            button.tag = index
            button.setAccessibilityLabel("Auto-off after \(choice.0)")
            return button
        }
        refreshAutoOffButtons()
        previous = addSettingsRow(to: feel, after: previous, name: "Auto-off timer",
                                  detail: "Turn input off after inactivity",
                                  accessory: horizontal(autoOffButtons, spacing: 6))

        func presetButton(_ title: String, _ action: Selector) -> NSButton {
            pillButton(title: title, action: action)
        }
        let addPresetButton = pillButton(title: "+", action: #selector(addCustomPreset))
        addPresetButton.toolTip = "Create a preset on the Trackpad page"
        addPresetButton.setAccessibilityLabel("Add custom preset")
        let presets = horizontal([
            presetButton("Default", #selector(applyPresetDefault)),
            presetButton("Media", #selector(applyPresetMedia)),
            presetButton("Presentation", #selector(applyPresetPresentation)),
            addPresetButton
        ], spacing: 8)
        previous = addSettingsRow(to: feel, after: previous, name: "Presets",
                                  detail: "Open a scheme on Trackpad, then Save or Cancel",
                                  accessory: presets)

        if !customPresets.isEmpty {
            var customViews: [NSView] = []
            for (index, preset) in customPresets.enumerated() {
                let applyButton = presetButton(preset.name, #selector(applyCustomPreset(_:)))
                applyButton.tag = index
                applyButton.toolTip = "Edit the \(preset.name) preset on the Trackpad page"
                let deleteButton = NSButton(title: "×", target: self, action: #selector(deleteCustomPreset(_:)))
                deleteButton.isBordered = false
                deleteButton.font = Ink.type(15, .semibold)
                deleteButton.contentTintColor = .systemRed
                deleteButton.tag = index
                deleteButton.toolTip = "Delete the \(preset.name) preset"
                deleteButton.setAccessibilityLabel("Delete \(preset.name) preset")
                deleteButton.widthAnchor.constraint(equalToConstant: 18).isActive = true
                customViews.append(applyButton)
                customViews.append(deleteButton)
            }
            previous = addSettingsRow(to: feel, after: previous, name: "My presets",
                                      detail: "Your saved edge schemes",
                                      accessory: horizontal(customViews, spacing: 6))
        }

        let zoneConfigs: [(tag: Int, name: String, detail: String, min: Double, max: Double, value: Double)] = [
            (0, "Edge width", "How close to the edge a swipe must start", 0.03, 0.10, rawTouchMonitor.edgeBand),
            (1, "Corner size", "How large a corner double-tap target is", 0.10, 0.25, rawTouchMonitor.cornerZone),
            (2, "Activation distance", "Movement along the edge before a swipe counts", 0.002, 0.030, rawTouchMonitor.activationTravel)
        ]
        for config in zoneConfigs {
            let slider = NSSlider(value: config.value, minValue: config.min, maxValue: config.max,
                                  target: self, action: #selector(changeZone(_:)))
            slider.controlSize = .small
            slider.trackFillColor = Ink.accent
            slider.tag = config.tag
            slider.setAccessibilityLabel(config.name)
            slider.widthAnchor.constraint(equalToConstant: 130).isActive = true
            let readout = label(Self.zoneText(config.value), size: 11, color: Ink.accent, weight: .medium)
            readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            readout.widthAnchor.constraint(equalToConstant: 40).isActive = true
            zoneReadouts[config.tag] = readout
            previous = addSettingsRow(to: feel, after: previous, name: config.name,
                                      detail: config.detail,
                                      accessory: horizontal([slider, readout], spacing: 10))
        }

        // Collapsible: the header row alone is visible until its dropdown
        // pill is clicked, then the four per-edge rows open beneath it.
        let invertDetail = label(invertedEdges.isEmpty ? "No edges inverted" : "\(invertedEdges.count) of 4 inverted",
                                 size: 11, color: Ink.muted)
        invertDetailLabel = invertDetail
        let invertToggle = sectionChevronButton(expanded: invertExpanded,
                                                action: #selector(toggleInvertSection(_:)),
                                                label: "Show or hide edge inversion")
        previous = addSettingsRow(to: feel, after: previous, name: "Invert edges",
                                  detail: "Reverse one edge's swipe direction",
                                  accessory: invertToggle, detailLabel: invertDetail)

        if invertExpanded {
            for (index, edge) in Edge.allCases.enumerated() {
                let edgeSwitch = ThemedSwitch()
                edgeSwitch.controlSize = .small
                edgeSwitch.tag = index
                edgeSwitch.state = invertedEdges.contains(edge) ? .on : .off
                edgeSwitch.setAccessibilityLabel("Invert \(edge.rawValue)")
                edgeSwitch.target = self
                edgeSwitch.action = #selector(toggleInvertSwitch(_:))
                let stateLabel = label(invertedEdges.contains(edge) ? "Inverted" : "Normal",
                                       size: 11, color: Ink.muted, weight: .medium)
                stateLabel.widthAnchor.constraint(equalToConstant: 58).isActive = true
                invertStateLabels[edge] = stateLabel
                previous = addSettingsRow(to: feel, after: previous, name: edge.rawValue,
                                          detail: "Reverse this edge's swipe direction",
                                          accessory: horizontal([stateLabel, edgeSwitch], spacing: 10))
            }
        }

        let actionToggle = sectionChevronButton(expanded: actionSensExpanded,
                                                action: #selector(toggleActionSensSection(_:)),
                                                label: "Show or hide per-edge sensitivity")
        previous = addSettingsRow(to: feel, after: previous, name: "Action sensitivity",
                                  detail: "Per-edge speed on top of swipe sensitivity",
                                  accessory: actionToggle)

        if actionSensExpanded {
            for (index, edge) in Edge.allCases.enumerated() {
                let assigned = assignments[edge]?.rawValue ?? "Off"
                let value = edgeMultipliers[edge] ?? 1
                let slider = NSSlider(value: value, minValue: 0.25, maxValue: 2.0,
                                      target: self, action: #selector(changeEdgeSensitivity(_:)))
                slider.controlSize = .small
                slider.trackFillColor = Ink.accent
                slider.tag = index
                slider.setAccessibilityLabel("\(edge.rawValue) sensitivity")
                slider.widthAnchor.constraint(equalToConstant: 150).isActive = true
                let readout = label("\(Int((value * 100).rounded()))%",
                                    size: 11, color: Ink.accent, weight: .medium)
                readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                readout.widthAnchor.constraint(equalToConstant: 44).isActive = true
                edgeSensReadouts[edge] = readout
                let detail = label("\(assigned) · \(Int((value * 100).rounded()))% of swipe sensitivity",
                                   size: 11, color: Ink.muted)
                edgeSensDetails[edge] = detail
                previous = addSettingsRow(to: feel, after: previous, name: edge.rawValue,
                                          detail: "",
                                          accessory: horizontal([slider, readout], spacing: 12),
                                          detailLabel: detail)
            }
        }

        let shortcutHint = label(hotkey.shortcut.hint, size: 11, color: Ink.muted)
        let shortcutValue = NSButton(title: "Change…", target: self, action: #selector(editShortcut))
        shortcutValue.isBordered = false
        shortcutValue.font = Ink.type(11, .semibold)
        shortcutValue.contentTintColor = Ink.accent
        shortcutValue.toolTip = "Change the shortcut that turns edge controls on and off"
        previous = addSettingsRow(to: feel, after: previous, name: "Input shortcut",
                                  detail: "Turn edge controls on and off",
                                  accessory: horizontal([shortcutHint, shortcutValue], spacing: 12))
        add(feel, to: content, constraints: [
            feel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            feel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            feel.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            feel.bottomAnchor.constraint(equalTo: previous.bottomAnchor, constant: 14)
        ])

        content.bottomAnchor.constraint(greaterThanOrEqualTo: feel.bottomAnchor, constant: 28).isActive = true
    }

    private func showDevicesPage() {
        clearContent()
        let title = label("Devices", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Displays and sound output around the edges.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let displaysCard = card(radius: 14)
        let displaysCap = eyebrow("DISPLAYS")
        add(displaysCap, to: displaysCard, constraints: [
            displaysCap.leadingAnchor.constraint(equalTo: displaysCard.leadingAnchor, constant: 16),
            displaysCap.topAnchor.constraint(equalTo: displaysCard.topAnchor, constant: 15)
        ])
        var previous: NSView = displaysCap
        let displays = DisplayBrightness.activeDisplays()
        if displays.isEmpty {
            previous = addSettingsRow(to: displaysCard, after: previous, name: "No displays found",
                                      detail: "EdgePilot could not list any active display",
                                      accessory: label("", size: 11, color: Ink.muted))
        }
        for info in displays {
            let supported = DisplayBrightness.canChange(info.id)
            let levelText: String
            if info.isBuiltin {
                levelText = "\(Int((currentBrightness * 100).rounded()))%"
            } else if let level = displayLevels[info.id] {
                levelText = "\(Int((level * 100).rounded()))%"
            } else {
                levelText = "—"
            }
            let kind = info.isBuiltin ? "Built-in" : "External"
            let detail = "\(kind) · \(supported ? "Brightness supported" : "Brightness unavailable") · \(levelText)"
            previous = addSettingsRow(to: displaysCard, after: previous, name: info.name,
                                      detail: detail,
                                      accessory: pillButton(title: "Refresh", action: #selector(refreshDevicesPage)))
        }
        add(displaysCard, to: content, constraints: [
            displaysCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            displaysCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            displaysCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            displaysCard.bottomAnchor.constraint(equalTo: previous.bottomAnchor, constant: 14)
        ])

        let audioCard = card(radius: 14)
        let audioCap = eyebrow("AUDIO OUTPUT")
        add(audioCap, to: audioCard, constraints: [
            audioCap.leadingAnchor.constraint(equalTo: audioCard.leadingAnchor, constant: 16),
            audioCap.topAnchor.constraint(equalTo: audioCard.topAnchor, constant: 15)
        ])
        var audioPrevious: NSView = audioCap
        refreshOutputDeviceInfo()
        let currentName = currentOutputName ?? "No output device"
        audioPrevious = addSettingsRow(to: audioCard, after: audioPrevious, name: "Current output",
                                       detail: currentName,
                                       accessory: pillButton(title: "Switch", action: #selector(switchAudioOutputFromDevices)))
        let devices = SystemActions.outputDevices()
        for (index, device) in devices.enumerated() {
            let isCurrent = device.id == SystemActions.currentOutputDevice()?.id
            let accessory: NSView
            if isCurrent {
                accessory = label("✓", size: 13, color: Ink.accent, weight: .semibold)
            } else {
                let useButton = pillButton(title: "Use", action: #selector(useAudioOutput(_:)))
                useButton.tag = index
                accessory = useButton
            }
            audioPrevious = addSettingsRow(to: audioCard, after: audioPrevious, name: device.name,
                                           detail: Self.audioTransportLabel(device.transportType),
                                           accessory: accessory)
        }
        if devices.isEmpty {
            audioPrevious = addSettingsRow(to: audioCard, after: audioPrevious, name: "No audio outputs found",
                                           detail: "CoreAudio reported no output-capable devices",
                                           accessory: label("", size: 11, color: Ink.muted))
        }
        add(audioCard, to: content, constraints: [
            audioCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            audioCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            audioCard.topAnchor.constraint(equalTo: displaysCard.bottomAnchor, constant: 20),
            audioCard.bottomAnchor.constraint(equalTo: audioPrevious.bottomAnchor, constant: 14)
        ])

        let note = label("Tip: make \u{201C}Switch Audio Output\u{201D} the Option-secondary on a volume edge to cycle outputs without opening this page.", size: 11, color: Ink.faint)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            note.topAnchor.constraint(equalTo: audioCard.bottomAnchor, constant: 16)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: note.bottomAnchor, constant: 28).isActive = true
    }

    private func showSettingsPage() {
        clearContent()
        let title = label("Settings", size: 32, color: Ink.primary, weight: .bold)
        let subtitle = label("Appearance, permissions, and startup.", size: 13, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let appearanceCard = card(radius: 14)
        let appearanceCap = eyebrow("APPEARANCE")
        add(appearanceCap, to: appearanceCard, constraints: [
            appearanceCap.leadingAnchor.constraint(equalTo: appearanceCard.leadingAnchor, constant: 16),
            appearanceCap.topAnchor.constraint(equalTo: appearanceCard.topAnchor, constant: 15)
        ])
        let themeMode: ThemeMode = wallpaperThemeEnabled
            ? .auto : (AppTheme.current.isDark ? .dark : .light)
        let themeControl = ThemePicker()
        themeControl.mode = themeMode
        themeControl.target = self
        themeControl.action = #selector(changeTheme(_:))
        themeControl.widthAnchor.constraint(equalToConstant: 168).isActive = true
        themeControl.heightAnchor.constraint(equalToConstant: 26).isActive = true
        // Auto is not instant: the sampling timer and the palette guard mean a
        // new wallpaper can take a few seconds to show up. Say so on demand
        // rather than cluttering the row.
        let themeInfo = NSButton()
        themeInfo.isBordered = false
        themeInfo.image = NSImage(systemSymbolName: "info.circle",
                                  accessibilityDescription: "About Auto theme timing")
        themeInfo.imagePosition = .imageOnly
        themeInfo.contentTintColor = Ink.faint
        themeInfo.target = self
        themeInfo.action = #selector(showThemeTimingInfo(_:))
        themeInfo.toolTip = themeTimingMessage
        themeInfo.setAccessibilityLabel("About Auto theme timing")
        themeInfo.widthAnchor.constraint(equalToConstant: 16).isActive = true
        themeInfo.heightAnchor.constraint(equalToConstant: 16).isActive = true
        let themeHeading = horizontal([label("Theme", size: 12, color: Ink.primary,
                                             weight: .medium), themeInfo], spacing: 6)
        let themeTitle = vertical([
            themeHeading,
            label(themeDescription(themeMode), size: 11, color: Ink.muted)
        ], spacing: 2)
        let appearanceRow = addSettingsRow(to: appearanceCard, after: appearanceCap,
                                           content: themeTitle,
                                           accessory: themeControl)
        // Asked directly because only the person knows: with a different
        // picture per Space, Auto must re-sample periodically (no system
        // notification exists); without one, sampling on launch, activation,
        // wake, and wallpaper change is enough and the periodic screenshots stop.
        multipleSpacesButtons = [("No", 0), ("Yes", 1)].map { title, tag in
            let button = pillButton(title: title, action: #selector(changeWallpapersPerSpace(_:)))
            button.tag = tag
            button.setAccessibilityLabel(title == "Yes"
                ? "Different wallpaper in each Space, Yes"
                : "Different wallpaper in each Space, No")
            return button
        }
        refreshMultipleSpacesButtons()
        let spacesRow = addSettingsRow(to: appearanceCard, after: appearanceRow,
                                       name: "Different wallpaper in each Space?",
                                       detail: "Yes: re-samples every 10s (per-Space/live backgrounds). No: event-only (launch, activation, wake, change)",
                                       accessory: horizontal(multipleSpacesButtons, spacing: 6))
        // Auto needs Screen Recording only when the picture sits inside
        // another app. Say so in place, because the system alert will not
        // reappear after a denial.
        let needsPermission = wallpaperPermissionNeeded()
        settingsWallpaperWarningShown = needsPermission
        let cardBottomRow: NSView
        if needsPermission {
            let warning = vertical([
                label("Screen Recording is off", size: 12, color: Ink.primary, weight: .medium),
                label("Turn on EdgePilot in System Settings, then reopen it.", size: 11, color: Ink.muted)
            ], spacing: 2)
            cardBottomRow = addSettingsRow(
                to: appearanceCard, after: spacesRow, content: warning,
                accessory: pillButton(title: "Open Settings", action: #selector(openWallpaperSettings)))
        } else {
            cardBottomRow = spacesRow
        }
        add(appearanceCard, to: content, constraints: [
            appearanceCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appearanceCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appearanceCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            appearanceCard.bottomAnchor.constraint(equalTo: cardBottomRow.bottomAnchor, constant: 14)
        ])

        // Startup is built before Permissions so its rows exist before the
        // Permissions card anchors below it (display order: Startup first).
        let startup = card(radius: 14)
        let startupCap = eyebrow("STARTUP")
        add(startupCap, to: startup, constraints: [
            startupCap.leadingAnchor.constraint(equalTo: startup.leadingAnchor, constant: 16),
            startupCap.topAnchor.constraint(equalTo: startup.topAnchor, constant: 15)
        ])
        let loginTitle = label("Launch at login", size: 12, color: Ink.primary, weight: .medium)
        let loginDetail = label("Start EdgePilot when you sign in", size: 11, color: Ink.muted)
        let loginCopy = vertical([loginTitle, loginDetail], spacing: 2)
        let loginSwitch = ThemedSwitch()
        loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
        loginSwitch.controlSize = .small
        loginSwitch.setAccessibilityLabel("Launch at login")
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLaunchAtLogin(_:))
        launchAtLoginToggle = loginSwitch
        var startupPrevious = addSettingsRow(to: startup, after: startupCap, content: loginCopy, accessory: loginSwitch)

        let startTitle = label("Start with input on", size: 12, color: Ink.primary, weight: .medium)
        let startDetail = label("Turn input on automatically at launch", size: 11, color: Ink.muted)
        let startCopy = vertical([startTitle, startDetail], spacing: 2)
        let startSwitch = ThemedSwitch()
        startSwitch.state = startInputOn ? .on : .off
        startSwitch.controlSize = .small
        startSwitch.setAccessibilityLabel("Start with input on")
        startSwitch.target = self
        startSwitch.action = #selector(toggleStartInputOn(_:))
        startupPrevious = addSettingsRow(to: startup, after: startupPrevious, content: startCopy, accessory: startSwitch)

        let dockTitle = label("Hide from Dock", size: 12, color: Ink.primary, weight: .medium)
        let dockDetail = label("Menu-bar only — no Dock icon", size: 11, color: Ink.muted)
        let dockCopy = vertical([dockTitle, dockDetail], spacing: 2)
        let dockSwitch = ThemedSwitch()
        dockSwitch.state = hideFromDock ? .on : .off
        dockSwitch.controlSize = .small
        dockSwitch.setAccessibilityLabel("Hide from Dock")
        dockSwitch.target = self
        dockSwitch.action = #selector(toggleHideFromDock(_:))
        startupPrevious = addSettingsRow(to: startup, after: startupPrevious, content: dockCopy, accessory: dockSwitch)

        let exportButton = pillButton(title: "Export…", action: #selector(exportSettings))
        let importButton = pillButton(title: "Import…", action: #selector(importSettings))
        startupPrevious = addSettingsRow(to: startup, after: startupPrevious, name: "Settings file",
                                         detail: "Back up or restore all EdgePilot settings",
                                         accessory: horizontal([exportButton, importButton], spacing: 8))
        add(startup, to: content, constraints: [
            startup.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            startup.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            startup.topAnchor.constraint(equalTo: appearanceCard.bottomAnchor, constant: 20),
            startup.bottomAnchor.constraint(equalTo: startupPrevious.bottomAnchor, constant: 14)
        ])

        let permissions = card(radius: 14)
        let permissionsCap = eyebrow("PERMISSIONS")
        add(permissionsCap, to: permissions, constraints: [
            permissionsCap.leadingAnchor.constraint(equalTo: permissions.leadingAnchor, constant: 16),
            permissionsCap.topAnchor.constraint(equalTo: permissions.topAnchor, constant: 15)
        ])
        var permissionPrevious: NSView = permissionsCap

        let accessibilityTitle = label("Accessibility", size: 12, color: Ink.primary, weight: .medium)
        accessibilityStatus = label("", size: 11, color: Ink.muted)
        let accessibilityCopy = vertical([accessibilityTitle, accessibilityStatus!], spacing: 2)
        accessibilityButton = NSButton(title: "Open Settings", target: self, action: #selector(openAccessibilitySettings))
        accessibilityButton.isBordered = false
        accessibilityButton.font = Ink.type(11, .semibold)
        accessibilityButton.contentTintColor = Ink.accent
        permissionPrevious = addSettingsRow(to: permissions, after: permissionPrevious, content: accessibilityCopy,
                                            accessory: accessibilityButton)

        let inputTitle = label("Input Monitoring", size: 12, color: Ink.primary, weight: .medium)
        inputMonitoringStatus = label("", size: 11, color: Ink.muted)
        let inputCopy = vertical([inputTitle, inputMonitoringStatus!], spacing: 2)
        inputSettingsButton = NSButton(title: "Open Settings", target: self, action: #selector(openInputMonitoringSettings))
        inputSettingsButton.isBordered = false
        inputSettingsButton.font = Ink.type(11, .semibold)
        inputSettingsButton.contentTintColor = Ink.accent
        permissionPrevious = addSettingsRow(to: permissions, after: permissionPrevious, content: inputCopy,
                                            accessory: inputSettingsButton)

        let automationTitle = label("Automation", size: 12, color: Ink.primary, weight: .medium)
        let automationDetail = label("Music and Spotify media gestures", size: 11, color: Ink.muted)
        let automationCopy = vertical([automationTitle, automationDetail], spacing: 2)
        let automationButton = NSButton(title: "Open Settings", target: self, action: #selector(openAutomationSettings))
        automationButton.isBordered = false
        automationButton.font = Ink.type(11, .semibold)
        automationButton.contentTintColor = Ink.accent
        permissionPrevious = addSettingsRow(to: permissions, after: permissionPrevious, content: automationCopy,
                                            accessory: automationButton)
        add(permissions, to: content, constraints: [
            permissions.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            permissions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            permissions.topAnchor.constraint(equalTo: startup.bottomAnchor, constant: 20),
            permissions.bottomAnchor.constraint(equalTo: permissionPrevious.bottomAnchor, constant: 14)
        ])
        updateInputStatus()

        let note = label("Public macOS APIs expose pointer motion, not raw trackpad edge contacts.", size: 11, color: Ink.faint)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            note.topAnchor.constraint(equalTo: permissions.bottomAnchor, constant: 16)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: note.bottomAnchor, constant: 28).isActive = true
    }

    // Palette-styled pill controls replacing default gray bezels: same
    // sizing and menu behaviour as the system controls, drawn from Ink so
    // they sit inside the cards instead of on top of them.
    private func pillButton(title: String, action: Selector, accent: Bool = false) -> NSButton {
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
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let textWidth = (title as NSString).size(withAttributes: [.font: button.font!]).width
        button.widthAnchor.constraint(equalToConstant: ceil(textWidth) + 24).isActive = true
        return button
    }

    private func menuPillButton(title: String, width: CGFloat, action: Selector) -> NSButton {
        let button = HoverButton(title: title, target: self, action: action)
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
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        button.widthAnchor.constraint(equalToConstant: width).isActive = true
        return button
    }

    /// Borderless chevron-only disclosure button for collapsible Settings
    /// sections: no pill, no title — just the arrow at the row's right end.
    private func sectionChevronButton(expanded: Bool, action: Selector, label: String) -> NSButton {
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
    private func addSettingsRow(to panel: NSView, after previous: NSView, name: String, detail: String, accessory: NSView, detailLabel: NSTextField? = nil) -> NSView {
        let copy = vertical([label(name, size: 12, color: Ink.primary, weight: .semibold),
                             detailLabel ?? label(detail, size: 11, color: Ink.muted)], spacing: 2)
        return addSettingsRow(to: panel, after: previous, content: copy, accessory: accessory)
    }

    @discardableResult
    private func addSettingsRow(to panel: NSView, after previous: NSView, content: NSView, accessory: NSView) -> NSView {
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

    private func clearContent() {
        activePopover?.performClose(nil)
        activePopover = nil
        activeChip = nil
        popoverEdge = nil
        popoverCorner = nil
        for view in content.subviews { view.removeFromSuperview() }
        edgeButtons.removeAll()
        edgePrimaryIcons.removeAll()
        edgePrimaryLabels.removeAll()
        edgeSecondaryIcons.removeAll()
        edgeSecondaryLabels.removeAll()
        cornerButtons.removeAll()
        cornerWells.removeAll()
        cornerIcons.removeAll()
        cornerIconSizes.removeAll()
        cornerLabels.removeAll()
        cornerTapLabels.removeAll()
        profileList = nil
        setPracticeCursorFrozen(false)
        contactOverlay = nil
        trackpadPresetsButton = nil
        demoTimer = nil
        demoOverlay = nil
    }

    private func card(radius: CGFloat = 14) -> NSView {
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

    private func label(_ text: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) -> NSTextField {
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
    private func eyebrow(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: Ink.type(11, .semibold),
            .foregroundColor: Ink.faint,
            .kern: 1.15
        ])
        return field
    }

    private func symbol(_ name: String, color: NSColor, size: CGFloat) -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        view.image?.size = NSSize(width: size, height: size); view.contentTintColor = color; view.imageScaling = .scaleProportionallyDown
        view.widthAnchor.constraint(equalToConstant: max(18, size + 4)).isActive = true
        view.heightAnchor.constraint(equalToConstant: max(18, size + 4)).isActive = true
        return view
    }

    private func vertical(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing; stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func horizontal(_ views: [NSView], spacing: CGFloat = 0) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = spacing; stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func spacer() -> NSView { let view = NSView(); view.setContentHuggingPriority(.defaultLow, for: .horizontal); return view }

    private func add(_ view: NSView, to parent: NSView, constraints: [NSLayoutConstraint]) {
        parent.addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate(constraints)
    }
}

extension AppDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        brightnessBlackout.dismiss()
        cancelAppSwitcher()
        rawTouchMonitor.stop()
        pointerMonitor.stop()
        keyboardBrightness.stop()
        cursorGuard.stop()
        hotkey.stop()
    }
}

@main
private enum EdgePilotMain {
    @MainActor
    static func main() {
        // Each instance registers its own trackpad callback, so a second copy
        // would apply every gesture twice. Activate the existing one instead.
        if let bundleID = Bundle.main.bundleIdentifier,
           let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
               .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            Log.lifecycle("Second instance refused; activating pid \(existing.processIdentifier)")
            existing.activate(options: [.activateAllWindows])
            return
        }

        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let menuBar = makeMainMenu()
        application.mainMenu = menuBar
        application.windowsMenu = menuBar.item(withTitle: "Window")?.submenu
        application.helpMenu = menuBar.item(withTitle: "Help")?.submenu

        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    /// Full menu bar: standard app, edit, and window commands plus page
    /// navigation. Menu actions target nil so they resolve through the
    /// responder chain to `AppDelegate`.
    private static func makeMainMenu() -> NSMenu {
        let menuBar = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "EdgePilot")
        appItem.submenu = appMenu
        appMenu.addItem(NSMenuItem(title: "About EdgePilot",
                                   action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Settings…",
                                   action: #selector(AppDelegate.showSettingsFromMenu),
                                   keyEquivalent: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide EdgePilot",
                                   action: #selector(NSApplication.hide(_:)),
                                   keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "Hide Others",
                                    action: #selector(NSApplication.hideOtherApplications(_:)),
                                    keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: "Show All",
                                   action: #selector(NSApplication.unhideAllApplications(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit EdgePilot",
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        menuBar.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: NSSelectorFromString("cut:"), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Delete", action: NSSelectorFromString("delete:"), keyEquivalent: ""))
        editMenu.addItem(NSMenuItem(title: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a"))
        menuBar.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewItem.submenu = viewMenu
        viewMenu.addItem(NSMenuItem(title: "Trackpad",
                                    action: #selector(AppDelegate.showTrackpadFromMenu),
                                    keyEquivalent: "1"))
        viewMenu.addItem(NSMenuItem(title: "Apps",
                                    action: #selector(AppDelegate.showAppsFromMenu),
                                    keyEquivalent: "2"))
        menuBar.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(NSMenuItem(title: "Minimize",
                                      action: #selector(NSWindow.performMiniaturize(_:)),
                                      keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom",
                                      action: #selector(NSWindow.performZoom(_:)),
                                      keyEquivalent: ""))
        windowMenu.addItem(.separator())
        windowMenu.addItem(NSMenuItem(title: "Bring All to Front",
                                      action: #selector(NSApplication.arrangeInFront(_:)),
                                      keyEquivalent: ""))
        menuBar.addItem(windowItem)

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        helpItem.submenu = helpMenu
        helpMenu.addItem(NSMenuItem(title: "EdgePilot Help",
                                    action: #selector(AppDelegate.showHelpFromMenu),
                                    keyEquivalent: "?"))
        menuBar.addItem(helpItem)

        return menuBar
    }
}
