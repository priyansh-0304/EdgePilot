import AppKit
import CoreGraphics
import Darwin
import QuartzCore
import ServiceManagement
import UniformTypeIdentifiers

/// The control surface follows the person's choice instead of the system
/// appearance. The dark palette is green and lime; the light palette keeps the
/// original blue and white.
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

private enum Ink {
    static var background: NSColor { color(0x121916, light: 0xF4F6F9) }
    static var sidebar: NSColor { color(0x192622, light: 0xFFFFFF) }
    static var panel: NSColor { color(0x1C2721, light: 0xFFFFFF) }
    static var raised: NSColor { color(0x202C25, light: 0xF1F4F8) }
    static var selected: NSColor { color(0x26372C, light: 0xE7EEFB) }
    static var hover: NSColor {
        AppTheme.current.isDark ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.045)
    }
    static var stroke: NSColor { color(0x35433A, light: 0xE2E7ED) }
    static var strokeStrong: NSColor { color(0x46584C, light: 0xCBD3DD) }
    static var muted: NSColor { color(0xA5B1A8, light: 0x5D6B78) }
    static var faint: NSColor { color(0x7D8A80, light: 0x8A96A3) }
    /// Symbol and focus accent: green in the dark palette, blue in light.
    static var accent: NSColor { color(0x9ACA83, light: 0x2F6BE0) }
    /// Filled controls. Lime in the dark palette, blue in light.
    static var fill: NSColor { color(0xD8F86A, light: 0x2F6BE0) }
    static var onFill: NSColor { color(0x121916, light: 0xFFFFFF) }
    /// Primary text: warm white on dark, near-black on light.
    static var primary: NSColor { color(0xE5ECE7, light: 0x1B2228) }
    static var surfaceTop: NSColor { color(0x202C25, light: 0xFFFFFF) }
    static var surfaceBottom: NSColor { color(0x151E19, light: 0xF3F6FA) }
    static var hudCard: NSColor { color(0x1C2721, light: 0xFFFFFF) }
    static var hudText: NSColor { color(0xE5ECE7, light: 0x1B2228) }
    static var hudTrack: NSColor {
        AppTheme.current.isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.08)
    }
    static var hudStroke: NSColor {
        AppTheme.current.isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.10)
    }
    static var switchOff: NSColor { color(0x2A3830, light: 0xDCE2EA) }
    static var switchKnob: NSColor { color(0xE5ECE7, light: 0xFFFFFF) }
    /// Small inset surfaces: the sidebar status block and neutral badges.
    static var inset: NSColor {
        AppTheme.current.isDark ? NSColor(white: 1, alpha: 0.055) : NSColor(white: 0, alpha: 0.035)
    }
    static var badgeFill: NSColor {
        AppTheme.current.isDark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0, alpha: 0.05)
    }
    /// Clickable chips on the trackpad diagram.
    static var chip: NSColor { color(0x27352C, light: 0xF1F4F8) }
    /// Sidebar tint over the system material: the dark palette's green-black,
    /// or a white lift in light.
    static var sidebarTint: NSColor {
        AppTheme.current.isDark
            ? NSColor(srgbRed: 0x19 / 255, green: 0x26 / 255, blue: 0x22 / 255, alpha: 0.90)
            : NSColor(white: 1, alpha: 0.82)
    }

    static func type(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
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

/// Two-state palette picker. `NSSegmentedControl` draws its selected segment
/// with the system accent, which leaves it grey against the custom dark
/// palette, so both states are drawn from `Ink` here.
private final class ThemePicker: NSControl {
    private let container = CALayer()
    private let highlight = CALayer()
    private let lightLabel = NSTextField(labelWithString: "Light")
    private let darkLabel = NSTextField(labelWithString: "Dark")

    var isDark = false { didSet { restyle() } }

    override var intrinsicContentSize: NSSize { NSSize(width: 140, height: 26) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func setup() {
        wantsLayer = true
        layer?.addSublayer(container)
        layer?.addSublayer(highlight)
        for field in [lightLabel, darkLabel] {
            field.font = Ink.type(11, .medium)
            field.alignment = .center
            addSubview(field)
        }
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Theme")
        restyle()
    }

    override func layout() {
        super.layout()
        restyle()
    }

    /// The labels span each half and would otherwise consume the click before
    /// it reaches the control, so the picker is always its own hit target.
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

        let half = bounds.width / 2
        highlight.frame = CGRect(x: isDark ? half : 0, y: 0, width: half, height: bounds.height)
        highlight.cornerRadius = 7
        highlight.backgroundColor = Ink.accent.cgColor

        let labelHeight: CGFloat = 15
        let labelY = (bounds.height - labelHeight) / 2
        lightLabel.frame = CGRect(x: 0, y: labelY, width: half, height: labelHeight)
        darkLabel.frame = CGRect(x: half, y: labelY, width: half, height: labelHeight)
        lightLabel.textColor = isDark ? Ink.muted : Ink.onFill
        darkLabel.textColor = isDark ? Ink.onFill : Ink.muted
        setAccessibilityValue(isDark ? 1 : 0)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let dark = convert(event.locationInWindow, from: nil).x > bounds.midX
        guard dark != isDark else { return }
        isDark = dark
        sendAction(action, to: target)
    }
}

/// Sidebar row with a hover state. Borderless `NSButton` gives no feedback on
/// macOS otherwise, and the pointer needs somewhere to land before a click.
private final class SidebarButton: NSButton {
    var isSelected = false { didSet { restyle() } }
    private var hovered = false { didSet { restyle() } }
    private var trackingArea: NSTrackingArea?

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

    private func restyle() {
        contentTintColor = isSelected ? Ink.accent : (hovered ? Ink.primary : Ink.muted)
        layer?.backgroundColor = isSelected
            ? Ink.selected.cgColor
            : (hovered ? Ink.hover.cgColor : NSColor.clear.cgColor)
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
    case media = "Media scrub", skip = "Next / previous track", playPause = "Play / pause"
    case off = "Off"
    var symbol: String {
        switch self {
        case .brightness: "sun.max.fill"
        case .keyboard: "light.max"
        case .volume: "speaker.wave.2.fill"
        case .media: "waveform"
        case .skip: "backward.end.fill"
        case .playPause: "playpause.fill"
        case .off: "minus"
        }
    }
    var shortLabel: String {
        switch self {
        case .brightness: "Brightness"
        case .keyboard: "Keyboard"
        case .volume: "Volume"
        case .media: "Media"
        case .skip: "Skip"
        case .playPause: "Play"
        case .off: "Off"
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
    case playPause = "Play / pause"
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
        case .playPause: "playpause.fill"
        case .off: "minus"
        }
    }

    /// Stored values stay stable for saved settings and app profiles. Only the
    /// displayed name changes: this action toggles output mute.
    var title: String { self == .volume ? "Mute / Unmute" : rawValue }

    /// Compact two-line name for the diagram chip.
    var mapLabel: String {
        switch self {
        case .showDesktop: "Show\nDesktop"
        case .missionControl: "Mission\nControl"
        case .appExpose: "App\nExposé"
        case .lockScreen: "Lock\nScreen"
        case .screenshot: "Screenshot"
        case .sleepDisplay: "Sleep\ndisplay"
        case .micMute: "Mute\nmic"
        case .volume: "Mute /\nUnmute"
        case .playPause: "Play /\npause"
        case .calculator, .application, .off: title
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
        let previous = lastPoint
        lastPoint = point
        guard lastEdge == edge, let previous else {
            lastEdge = edge
            lastAlong = value
            return
        }
        let parallelDelta = (edge == .left || edge == .right) ? point.y - previous.y : point.x - previous.x
        guard abs(parallelDelta) >= 1.5, let previousAlong = lastAlong else { return }
        let delta = value - previousAlong
        guard abs(delta) >= 0.002 else { return }
        lastAlong = value
        onDelta?(edge, delta)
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
    }

    private func present(symbol: String, valueText: String, fill normalized: Double, position: Edge) {
        let wantsHorizontal = position == .top || position == .bottom
        if panel == nil || horizontal != wantsHorizontal {
            build(horizontal: wantsHorizontal)
        }
        guard let panel, let iconView, let valueField, let fillView else { return }

        generation += 1
        self.position = position
        panel.alphaValue = 1

        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        applyTheme()
        valueField.stringValue = valueText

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
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let margin: CGFloat = 14
            let size = panel.frame.size
            let origin: NSPoint
            switch position {
            case .left:
                origin = NSPoint(x: visible.minX + margin, y: visible.midY - size.height / 2)
            case .right:
                origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.midY - size.height / 2)
            case .top:
                origin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - margin)
            case .bottom:
                origin = NSPoint(x: visible.midX - size.width / 2, y: visible.minY + margin)
            }
            panel.setFrameOrigin(origin)
        }
        panel.contentView?.needsDisplay = true
        panel.displayIfNeeded()
        panel.orderFrontRegardless()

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
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
                icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                value.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
                value.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                value.widthAnchor.constraint(equalToConstant: 42),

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
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                icon.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                value.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                value.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 4),
                value.widthAnchor.constraint(equalToConstant: 54),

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

/// Small non-activating banner in the top-right corner that reports the input
/// state after the global shortcut toggles it.
@MainActor
private final class StatusBanner {
    private var panel: NSPanel?
    private var textField: NSTextField?
    private var detailField: NSTextField?
    private var iconPlate: NSView?
    private var iconView: NSImageView?
    private var rootView: NSView?
    private var hideTask: Task<Void, Never>?
    private var generation = 0

    private static let width: CGFloat = 292
    private static let height: CGFloat = 72

    func show(on: Bool) {
        buildIfNeeded()
        guard let panel, let textField, let detailField, let iconPlate, let iconView else { return }

        // The banner is part of the selected palette, not always dark.
        rootView?.layer?.backgroundColor = Ink.panel.withAlphaComponent(0.98).cgColor
        rootView?.layer?.borderColor = Ink.strokeStrong.cgColor
        textField.textColor = Ink.primary
        detailField.textColor = Ink.muted

        generation += 1
        let token = generation
        hideTask?.cancel()
        hideTask = nil
        textField.stringValue = on ? "EdgePilot is on" : "EdgePilot is off"
        detailField.stringValue = on ? "Trackpad gestures are active" : "Trackpad gestures are paused"
        iconView.image = NSImage(
            systemSymbolName: on ? "rectangle.split.2x2.fill" : "rectangle.split.2x2",
            accessibilityDescription: on ? "Trackpad controls on" : "Trackpad controls off"
        )
        iconView.contentTintColor = on ? Ink.accent : Ink.muted
        iconPlate.layer?.backgroundColor = (on ? Ink.accent.withAlphaComponent(0.12) : Ink.raised).cgColor
        iconPlate.layer?.borderColor = (on ? Ink.accent.withAlphaComponent(0.25) : Ink.strokeStrong).cgColor
        rootView?.layer?.borderColor = (on ? Ink.accent.withAlphaComponent(0.23) : Ink.strokeStrong).cgColor
        panel.alphaValue = 1

        var targetOrigin = panel.frame.origin
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let margin: CGFloat = 16
            targetOrigin = NSPoint(x: visible.maxX - panel.frame.width - margin,
                                   y: visible.maxY - panel.frame.height - 60)
        }

        let shouldFadeIn = !panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrameOrigin(targetOrigin)
        panel.alphaValue = shouldFadeIn ? 0 : 1
        panel.orderFrontRegardless()
        if shouldFadeIn {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.fadeOut(token: token)
        }
    }

    private func fadeOut(token: Int) {
        guard let panel, generation == token else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }

    private func buildIfNeeded() {
        guard panel == nil else { return }

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.panel.withAlphaComponent(0.98).cgColor
        root.layer?.cornerRadius = 16
        root.layer?.cornerCurve = .continuous
        root.layer?.borderWidth = 1
        root.layer?.borderColor = Ink.strokeStrong.cgColor
        panel.contentView = root

        let iconPlate = NSView()
        iconPlate.wantsLayer = true
        iconPlate.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.12).cgColor
        iconPlate.layer?.cornerRadius = 11
        iconPlate.layer?.cornerCurve = .continuous
        iconPlate.layer?.borderWidth = 1
        iconPlate.layer?.borderColor = Ink.accent.withAlphaComponent(0.25).cgColor
        iconPlate.widthAnchor.constraint(equalToConstant: 38).isActive = true
        iconPlate.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let icon = NSImageView(image: NSImage(
            systemSymbolName: "rectangle.split.2x2.fill",
            accessibilityDescription: "Trackpad controls on"
        ) ?? NSImage())
        icon.contentTintColor = Ink.accent
        icon.imageScaling = .scaleProportionallyDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        iconPlate.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: iconPlate.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconPlate.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20)
        ])

        let text = NSTextField(labelWithString: "EdgePilot is on")
        text.font = Ink.type(14, .semibold)
        text.textColor = Ink.primary

        let detail = NSTextField(labelWithString: "Trackpad gestures are active")
        detail.font = Ink.type(11, .regular)
        detail.textColor = Ink.muted

        let copy = NSStackView(views: [text, detail])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = 4
        copy.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [iconPlate, copy])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            row.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16)
        ])

        self.panel = panel
        textField = text
        detailField = detail
        self.iconPlate = iconPlate
        iconView = icon
        rootView = root
    }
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

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var window: NSWindow!
    private var statusItem: NSStatusItem?
    private var inputMenuItem: NSMenuItem?
    private var profileMenuItem: NSMenuItem?
    private var selectedPage = "Trackpad"
    private var assignments: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
    private var cornerAssignments: [TrackpadCorner: CornerAction] = [
        .northWest: .showDesktop, .northEast: .calculator, .southWest: .volume, .southEast: .off
    ]
    private var cornerApplications: [TrackpadCorner: String] = [:]
    private var edgeButtons: [Edge: NSButton] = [:]
    private var cornerButtons: [TrackpadCorner: NSButton] = [:]
    private var cornerIcons: [TrackpadCorner: NSImageView] = [:]
    private var cornerLabels: [TrackpadCorner: NSTextField] = [:]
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
    private var skipAccumulator = 0.0
    private var lastPlayPause = 0.0
    private var playPauseArmed: Set<Edge> = []
    private var volumeBeforeMute = 0.5
    private var sensitivity = 1.0
    private var sensitivityLabel: NSTextField?
    private var appProfiles: [String: AppProfile] = [:]
    private var activeProfileBundleIdentifier: String?
    private var profileList: NSView?
    private let profilesStorageKey = "edgePilotAppProfiles"
    private var lastActionFailure: String?
    private var inputEnabled = false
    private var inputStatus: NSTextField!
    private var inputSwitch: ThemedSwitch?
    private var inputStatusDot: NSView?
    private var shortcutButton: NSButton!
    private var shortcutState = HotkeyManager.Registration.registered
    private var cornerTapsEnabled = true
    private let hotkey = HotkeyManager()
    private let shortcutRecorder = ShortcutRecorder()
    private let levelHUD = LevelHUD()
    private let statusBanner = StatusBanner()
    private let keyboardBrightness = KeyboardBrightness()
    private let cursorGuard = CursorGuard()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: AppTheme.current.appearance)
        // Recover from a previous run that was killed mid-gesture and left
        // pointer association off. Doing this once at launch avoids racing a
        // freeze that may already be active when input is toggled on.
        CGAssociateMouseAndMouseCursorPosition(1)
        if let iconURL = Bundle.main.url(forResource: "EdgePilotMark", withExtension: "icns"),
           let appIcon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = appIcon
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgeAssignments") as? [String: String] {
            for edge in Edge.allCases {
                if let rawAction = saved[edge.rawValue], let action = EdgeAction(rawValue: rawAction) {
                    assignments[edge] = action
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
        if let data = UserDefaults.standard.data(forKey: profilesStorageKey),
           let savedProfiles = try? JSONDecoder().decode([String: AppProfile].self, from: data) {
            appProfiles = savedProfiles
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Log.lifecycle("Launched \(version) from \(Bundle.main.bundlePath); brightness \(currentBrightness), volume \(currentVolume)")
        Log.lifecycle("Accessibility \(AXIsProcessTrusted()); Screen Recording \(CGPreflightScreenCaptureAccess())")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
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
        // Stock controls follow the selected palette; the custom surfaces use
        // the same choice through Ink.
        window.appearance = NSAppearance(named: AppTheme.current.appearance)
        window.backgroundColor = Ink.background
        window.minSize = NSSize(width: 900, height: 640)
        buildWindow()
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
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
                } else {
                    self.cursorGuard.release()
                }
                switch edge {
                case "Left edge": self.levelHUD.setHeld(.left, held: active)
                case "Right edge": self.levelHUD.setHeld(.right, held: active)
                case "Top edge": self.levelHUD.setHeld(.top, held: active)
                case "Bottom edge": self.levelHUD.setHeld(.bottom, held: active)
                default: break
                }
                // One play/pause per gesture. A swipe can last longer than the
                // old cooldown, which toggled twice and looked like nothing
                // happened.
                if active, let parsed = Edge(rawValue: edge),
                   Date().timeIntervalSince1970 - self.lastPlayPause >= 0.9 {
                    self.playPauseArmed.insert(parsed)
                }
            }
        }
        rawTouchMonitor.onCornerTap = { [weak self] corner in
            DispatchQueue.main.async {
                guard let self, self.cornerTapsEnabled else { return }
                self.runCornerAction(corner)
            }
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Log.lifecycle("Main window shown")
        Log.lifecycle("Media keys available: \(MediaActions.canPostKeys), cursor guard available: \(CursorGuard.available)")
        hotkey.onTrigger = { [weak self] in self?.toggleInput() }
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
    }

    /// Closing the window must not quit: gestures and the menu bar item keep
    /// running in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        updateInputStatus()
    }

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = statusImage()
        let menu = NSMenu()
        let toggle = menu.addItem(withTitle: "Turn input on", action: #selector(toggleInputFromMenu), keyEquivalent: "")
        toggle.target = self
        inputMenuItem = toggle
        let profile = menu.addItem(withTitle: "Profile: Default", action: nil, keyEquivalent: "")
        profile.isEnabled = false
        profileMenuItem = profile
        menu.addItem(.separator())
        let open = menu.addItem(withTitle: "Open EdgePilot", action: #selector(openMainWindow), keyEquivalent: "")
        open.target = self
        let settings = menu.addItem(withTitle: "Settings…", action: #selector(showSettingsFromMenu), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit EdgePilot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        item.menu = menu
        statusItem = item
        updateStatusItem()
    }

    private func updateStatusItem() {
        statusItem?.button?.image = statusImage()
        statusItem?.button?.toolTip = inputEnabled ? "EdgePilot: input on" : "EdgePilot: input off"
        inputMenuItem?.title = inputEnabled ? "Turn input off" : "Turn input on"
        let name = activeProfileBundleIdentifier
            .flatMap { appProfiles[$0]?.applicationName } ?? "Default"
        profileMenuItem?.title = "Profile: \(name)"
    }

    private func statusImage() -> NSImage? {
        let name = inputEnabled ? "rectangle.split.2x2.fill" : "rectangle.split.2x2"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "EdgePilot")
        image?.isTemplate = true
        return image
    }

    @objc private func toggleInputFromMenu() {
        toggleInput()
    }

    @objc func showTrackpadFromMenu() { showPageFromMenu("Trackpad") }
    @objc func showAppsFromMenu() { showPageFromMenu("Apps") }
    @objc func showSettingsFromMenu() { showPageFromMenu("Settings") }

    private func showPageFromMenu(_ page: String) {
        openPage(page)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func showHelpFromMenu() {
        let alert = NSAlert()
        alert.messageText = "EdgePilot Help"
        alert.informativeText = """
        Press the input shortcut to turn edge controls on. Swipe along a trackpad edge to use its assigned action; double-tap a corner for its corner action.

        Choose which app's controls you are editing at the top of Trackpad. Assignments are saved automatically and switch when that app becomes active.

        Media and volume controls need Accessibility permission. The pointer fallback, used only when raw trackpad access is unavailable, also needs Input Monitoring.
        """
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    @objc private func openMainWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor)
        ])
        let viewportHeight = document.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor)
        viewportHeight.priority = .defaultLow
        viewportHeight.isActive = true
        openPage(selectedPage)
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
        for (name, icon, key) in [("Trackpad", "rectangle.split.2x2", "1"),
                                  ("Apps", "square.stack.3d.up", "2"),
                                  ("Settings", "gearshape", ",")] {
            let button = SidebarButton(title: "  \(name)", target: self, action: #selector(navigate(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(name)
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.alignment = .left
            button.isBordered = false
            button.font = Ink.type(13, .medium)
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

    private func showTrackpadPage() {
        clearContent()
        let title = label("Trackpad", size: 28, color: Ink.primary, weight: .bold)
        let subtitle = label("Click a side or corner to change its action.", size: 13, color: Ink.muted)
        let headerText = vertical([title, subtitle], spacing: 4)
        add(headerText, to: content, constraints: [
            headerText.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            headerText.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            headerText.topAnchor.constraint(equalTo: content.topAnchor, constant: 40)
        ])

        let appSelector = makeAppSelectionCard()
        add(appSelector, to: content, constraints: [
            appSelector.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appSelector.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appSelector.topAnchor.constraint(equalTo: headerText.bottomAnchor, constant: 14),
            appSelector.heightAnchor.constraint(equalToConstant: 54)
        ])

        // The diagram is the editor. It stays centred and caps its width so
        // the trackpad reads as one object rather than a stretched panel.
        let map = makeTrackpadMap()
        // Fill the page when it is narrow, but stay at 640 pt on wide windows.
        // The fill priority must sit below NSLayoutPriorityWindowSizeStayPut
        // (500), otherwise the 640 pt cap below becomes a hard maximum window
        // width of 944 pt and full screen shows black bars on both sides.
        let mapWidth = map.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -68)
        mapWidth.priority = NSLayoutConstraint.Priority(499)
        add(map, to: content, constraints: [
            map.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            map.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 34),
            map.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -34),
            map.topAnchor.constraint(equalTo: appSelector.bottomAnchor, constant: 16),
            map.heightAnchor.constraint(equalToConstant: 380),
            map.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            mapWidth
        ])

        let toggles = makeToggleRow()
        add(toggles, to: content, constraints: [
            toggles.leadingAnchor.constraint(equalTo: map.leadingAnchor),
            toggles.trailingAnchor.constraint(equalTo: map.trailingAnchor),
            toggles.topAnchor.constraint(equalTo: map.bottomAnchor, constant: 20),
            toggles.heightAnchor.constraint(equalToConstant: 70)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: toggles.bottomAnchor, constant: 28).isActive = true
    }

    /// One pad with all eight targets. Clicking a target opens its action list
    /// right at that spot, so the diagram is also the editor.
    private func makeTrackpadMap() -> NSView {
        let panel = card(radius: 16)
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
            surface.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 40),
            surface.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -40),
            surface.topAnchor.constraint(equalTo: panel.topAnchor, constant: 46),
            surface.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -22)
        ])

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
        cornerButtons.removeAll()
        cornerIcons.removeAll()
        cornerLabels.removeAll()

        for edge in Edge.allCases {
            let button = mapChip()
            button.target = self
            button.action = #selector(editEdge(_:))
            button.identifier = NSUserInterfaceItemIdentifier(edge.rawValue)
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.font = Ink.type(11.5, .medium)
            button.alignment = .center
            edgeButtons[edge] = button
            add(button, to: surface, constraints: [
                button.heightAnchor.constraint(equalToConstant: 34)
            ])
            switch edge {
            case .top:
                NSLayoutConstraint.activate([
                    button.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
                    button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 12),
                    button.widthAnchor.constraint(equalToConstant: 200)
                ])
            case .bottom:
                NSLayoutConstraint.activate([
                    button.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
                    button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -12),
                    button.widthAnchor.constraint(equalToConstant: 200)
                ])
            case .left:
                NSLayoutConstraint.activate([
                    button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12),
                    button.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
                    button.widthAnchor.constraint(equalToConstant: 122)
                ])
            case .right:
                NSLayoutConstraint.activate([
                    button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12),
                    button.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
                    button.widthAnchor.constraint(equalToConstant: 122)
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
            add(button, to: surface, constraints: [
                button.widthAnchor.constraint(equalToConstant: 92),
                button.heightAnchor.constraint(equalToConstant: 66)
            ])

            // A plain image-above-title button re-centres its whole cell per
            // chip, so one- and two-line labels started at different heights.
            // Fixed icon and label rows keep every corner on the same grid.
            let icon = NSImageView()
            icon.imageScaling = .scaleProportionallyDown
            icon.contentTintColor = Ink.primary
            cornerIcons[corner] = icon
            add(icon, to: button, constraints: [
                icon.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                icon.topAnchor.constraint(equalTo: button.topAnchor, constant: 12),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16)
            ])

            let title = NSTextField(labelWithString: "")
            title.font = Ink.type(10, .medium)
            title.textColor = Ink.primary
            title.alignment = .center
            title.maximumNumberOfLines = 2
            title.lineBreakMode = .byWordWrapping
            title.cell?.wraps = true
            title.cell?.usesSingleLineMode = false
            cornerLabels[corner] = title
            add(title, to: button, constraints: [
                title.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                title.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 6),
                title.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 8),
                title.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -8)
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
        refreshTrackpad()
        return panel
    }

    private func mapChip() -> NSButton {
        let button = NSButton(title: "", target: nil, action: nil)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = Ink.chip.cgColor
        button.layer?.cornerRadius = 10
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
        for (edge, button) in edgeButtons {
            let action = assignments[edge] ?? .off
            button.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.rawValue)?
                .withSymbolConfiguration(config)
            button.title = action.shortLabel
            button.toolTip = "\(edge.rawValue) — \(action.rawValue). Click to change."
            button.setAccessibilityLabel("\(edge.rawValue), \(action.rawValue)")
        }
        for (corner, button) in cornerButtons {
            let action = cornerAssignments[corner] ?? .off
            let appPath = cornerApplications[corner]
            let appName = appPath.map { Self.applicationName(for: $0) }
            let isApplication = action == .application && appName != nil
            if isApplication, let appPath {
                cornerIcons[corner]?.image = NSWorkspace.shared.icon(forFile: appPath)
                cornerIcons[corner]?.contentTintColor = nil
            } else {
                cornerIcons[corner]?.image = NSImage(systemSymbolName: action.symbol,
                                                     accessibilityDescription: action.title)?
                    .withSymbolConfiguration(config)
                cornerIcons[corner]?.contentTintColor = Ink.primary
            }
            cornerLabels[corner]?.stringValue = isApplication ? (appName ?? action.mapLabel) : action.mapLabel
            let spoken = isApplication ? "Open \(appName ?? "app")" : action.title
            button.toolTip = "\(corner.rawValue) — \(spoken). Click to change."
            button.setAccessibilityLabel("\(corner.rawValue), \(spoken)")
        }
    }

    @objc private func editEdge(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let edge = Edge(rawValue: raw) else { return }
        popoverCorner = nil
        popoverEdge = edge
        let rows = EdgeAction.allCases.enumerated().map { index, action in
            popoverRow(symbol: action.symbol,
                       title: action.rawValue,
                       selected: assignments[edge] == action,
                       action: #selector(chooseEdgeAction(_:)),
                       tag: index)
        }
        presentPopover(rows: rows, anchor: sender, preferredEdge: preferredPopoverEdge(for: edge))
    }

    @objc private func editCorner(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let corner = TrackpadCorner.allCases.first(where: { $0.rawValue == raw }) else { return }
        popoverEdge = nil
        popoverCorner = corner
        let rows = CornerAction.allCases.enumerated().map { index, action in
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
        }
        presentPopover(rows: rows, anchor: sender, preferredEdge: preferredPopoverEdge(for: corner))
    }

    /// Popover rows are plain, full-width click targets with the current
    /// assignment marked so the diagram never needs a separate list.
    private func popoverRow(symbol name: String, title: String, selected: Bool,
                            action: Selector, tag: Int) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 7
        row.layer?.cornerCurve = .continuous
        row.layer?.backgroundColor = selected
            ? Ink.accent.withAlphaComponent(0.13).cgColor
            : NSColor.clear.cgColor
        row.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let icon = symbol(name, color: selected ? Ink.accent : Ink.muted, size: 12)
        let titleField = label(title, size: 12,
                               color: selected ? Ink.accent : Ink.primary,
                               weight: selected ? .semibold : .regular)
        let check = symbol("checkmark", color: Ink.accent, size: 11)
        check.isHidden = !selected
        let line = horizontal([icon, titleField, spacer(), check], spacing: 9)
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

    private func presentPopover(rows: [NSView], anchor: NSView, preferredEdge: NSRectEdge) {
        activePopover?.performClose(nil)
        activePopover = nil
        highlightChip(nil)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.appearance = NSAppearance(named: AppTheme.current.appearance)
        popover.delegate = self
        popover.contentSize = NSSize(width: 246, height: CGFloat(rows.count) * 34 + 16)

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
        highlightChip(anchor)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: preferredEdge)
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
        assignments[edge] = EdgeAction.allCases[sender.tag]
        persistCurrentSettings()
        refreshTrackpad()
        activePopover?.performClose(nil)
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
        persistCurrentSettings()
        refreshTrackpad()
        activePopover?.performClose(nil)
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
        guard panel.runModal() == .OK, let url = panel.url else { return }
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
        highlightChip(nil)
    }

    private func persistCurrentSettings() {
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
                if let rawAction = saved[edge.rawValue], let action = EdgeAction(rawValue: rawAction) {
                    edges[edge] = action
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
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              application.bundleIdentifier != Bundle.main.bundleIdentifier else { return }

        let bundleIdentifier = application.bundleIdentifier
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
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Edges", "Corners": showTrackpadPage()
        case "Gestures", "Settings": showSettingsPage()
        case "Apps": showProfilesPage()
        default: showTrackpadPage()
        }
    }

    private func makeAppSelectionCard() -> NSView {
        let panel = card()
        let title = eyebrow("EDITING APP")

        let selectedName = activeProfileBundleIdentifier
            .flatMap { appProfiles[$0]?.applicationName } ?? "Default app controls"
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
        let chevron = symbol("chevron.up.chevron.down", color: Ink.muted, size: 9)
        let chipLine = horizontal([name, spacer(), chevron], spacing: 8)
        add(chipLine, to: chip, constraints: [
            chipLine.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 11),
            chipLine.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -10),
            chipLine.centerYAnchor.constraint(equalTo: chip.centerYAnchor)
        ])

        let picker = NSButton(title: "", target: self, action: #selector(showAppMenu(_:)))
        picker.isBordered = false
        picker.focusRingType = .exterior
        picker.toolTip = "Choose which app's controls are being edited"
        picker.setAccessibilityLabel("Editing app, \(selectedName)")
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
            let item = NSMenuItem(title: profile.applicationName,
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
            activeProfileBundleIdentifier = nil
            loadDefaultSettings()
            Log.lifecycle("Selected default app controls")
        } else if let profile = appProfiles[identifier] {
            activeProfileBundleIdentifier = identifier
            assignments = Self.edgeActions(from: profile.edgeAssignments)
            cornerAssignments = Self.cornerActions(from: profile.cornerAssignments)
            cornerApplications = Self.cornerApplications(from: profile.cornerApplications)
            sensitivity = profile.sensitivity
            Log.lifecycle("Selected app controls for \(profile.applicationName) (\(identifier))")
        } else {
            return
        }
        refreshForActiveProfile()
    }

    private static func edgeActions(from values: [String: String]) -> [Edge: EdgeAction] {
        var result: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
        for edge in Edge.allCases {
            if let rawAction = values[edge.rawValue], let action = EdgeAction(rawValue: rawAction) {
                result[edge] = action
            }
        }
        return result
    }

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
        case .playPause:
            if MediaActions.playPause() {
                inputStatus.stringValue = "Play / pause"
            } else {
                reportFailure("Allow Accessibility for media keys",
                              symbol: "playpause.fill", position: .right)
            }
        case .off:
            break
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
                              symbol: "speaker.wave.2.fill", position: position)
                return
            }
            currentVolume = target
            UserDefaults.standard.set(target, forKey: "edgePilotVolume")
            levelHUD.show(symbol: "speaker.wave.2.fill", value: target, position: position)
            inputStatus.stringValue = "Unmuted"
        }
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
            ("Typing guard", "Ignore gestures while typing", "keyboard", #selector(toggleTypingGuard(_:)), typingGuardEnabled)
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
        if inputEnabled {
            rawTouchMonitor.stop()
            pointerMonitor.stop()
            inputEnabled = false
            usingPointerFallback = false
            requiresInputMonitoring = false
            inputSettingsButton?.isHidden = false
            updateInputStatus()
            statusBanner.show(on: false)
            levelHUD.releaseAll()
            playPauseArmed.removeAll()
            cursorGuard.stop()
        } else {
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
            if inputEnabled {
                updateInputStatus()
                statusBanner.show(on: true)
            }
        }
        updateStatusItem()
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

    @objc private func editShortcut() {
        shortcutRecorder.begin(attachedTo: window) { [weak self] shortcut in
            guard let self, let shortcut else { return }
            let result = self.hotkey.apply(shortcut)
            self.shortcutState = result
            self.shortcutButton.title = "Change shortcut"
            self.shortcutButton.toolTip = "Change the input shortcut (currently \(self.hotkey.shortcut.hint))"
            self.updateInputStatus()
            if self.selectedPage == "Settings" {
                self.showSettingsPage()
            }
            switch result {
            case .registered:
                Log.input("Shortcut changed to \(shortcut.display)")
            case .conflict:
                self.presentShortcutFailure("That shortcut is already used by macOS or another app. Choose a different one.")
            case .failed:
                self.presentShortcutFailure("macOS rejected that shortcut. Choose a different one.")
            }
        }
    }

    private func presentShortcutFailure(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Shortcut not changed"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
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
        guard inputEnabled else {
            inputStatus.stringValue = "Off — \(hotkey.shortcut.hint) to start"
            return
        }
        if usingPointerFallback {
            inputStatus.stringValue = typingGuardEnabled ? "Pointer fallback; typing guard on" : "Pointer fallback active"
        } else {
            inputStatus.stringValue = typingGuardEnabled ? "Trackpad active; typing guard on" : "Raw trackpad contacts active"
        }
    }

    private func applyInput(edge: Edge, delta: Double) {
        guard inputEnabled, let action = assignments[edge] else { return }
        if typingRecently() { return }
        // Freeze on every applied delta as well as on edge presence, so a
        // missed presence transition cannot let the pointer drift mid-swipe.
        if inputEnabled && !usingPointerFallback { cursorGuard.freeze() }
        let scaled = delta * sensitivity

        switch action {
        case .volume:
            let level = min(1, max(0, currentVolume - scaled))
            if SystemActions.setVolume(level) {
                currentVolume = level
                lastActionFailure = nil
                UserDefaults.standard.set(level, forKey: "edgePilotVolume")
                levelHUD.show(symbol: "speaker.wave.2.fill", value: level, position: edge)
            } else {
                reportFailure("Output device has no scalar volume control",
                              symbol: "speaker.wave.2.fill", position: edge)
            }
        case .brightness:
            let level = min(1, max(0, currentBrightness - scaled))
            if SystemActions.setScreenBrightness(level) {
                currentBrightness = level
                lastActionFailure = nil
                UserDefaults.standard.set(level, forKey: "edgePilotBrightness")
                levelHUD.show(symbol: "sun.max.fill", value: level, position: edge)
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
            guard keyboardBrightness.set(level) else {
                reportFailure("Keyboard light is unavailable",
                              symbol: "light.max", position: edge)
                return
            }
            // Hardware may clamp to a nonzero floor; show the real level so
            // the bar never claims a darker keyboard than the device reports.
            let actual = keyboardBrightness.level() ?? level
            currentKeyboard = actual
            UserDefaults.standard.set(actual, forKey: "edgePilotKeyboard")
            levelHUD.show(symbol: "light.max", value: actual, position: edge)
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
            inputStatus.stringValue = forward ? "Scrubbing forward" : "Scrubbing backward"
        case .skip:
            skipAccumulator += scaled
            guard abs(skipAccumulator) >= 0.12 else { return }
            let forward = skipAccumulator > 0
            guard MediaActions.skip(forward: forward) else {
                reportFailure("Allow Accessibility for track keys",
                              symbol: "backward.end.fill", position: edge)
                return
            }
            skipAccumulator = 0
            inputStatus.stringValue = forward ? "Next track" : "Previous track"
        case .playPause:
            guard playPauseArmed.contains(edge) else { return }
            playPauseArmed.remove(edge)
            guard MediaActions.playPause() else {
                reportFailure("Allow Accessibility for media keys",
                              symbol: "playpause.fill", position: edge)
                return
            }
            lastPlayPause = Date().timeIntervalSince1970
            inputStatus.stringValue = "Play / pause"
        case .off: break
        }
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
        selectedPage = switch page {
        case "Edges", "Corners": "Trackpad"
        case "Gestures": "Settings"
        default: page
        }
        for (name, button) in navButtons {
            (button as? SidebarButton)?.isSelected = name == selectedPage
            if !(button is SidebarButton) {
                button.contentTintColor = name == selectedPage ? Ink.accent : Ink.muted
                button.layer?.backgroundColor = name == selectedPage ? Ink.raised.cgColor : NSColor.clear.cgColor
            }
        }
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Apps": showProfilesPage()
        case "Settings": showSettingsPage()
        default: showTrackpadPage()
        }
    }

    private func showProfilesPage() {
        clearContent()
        let title = label("App controls", size: 28, color: Ink.primary, weight: .bold)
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
        let addNote = label("New app controls start from the current settings.", size: 11, color: Ink.muted)
        let copy = vertical([addTitle, addNote], spacing: 2)
        let chooseButton = NSButton(title: "Choose app…", target: self, action: #selector(chooseAppProfile))
        chooseButton.isBordered = false
        chooseButton.font = Ink.type(11.5, .semibold)
        chooseButton.contentTintColor = Ink.onFill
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
                let identifier = label(profile.bundleIdentifier, size: 10, color: Ink.faint)
                let details = vertical([name, identifier], spacing: 2)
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
        content.bottomAnchor.constraint(greaterThanOrEqualTo: footer.bottomAnchor, constant: 28).isActive = true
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
        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleIdentifier = bundle.bundleIdentifier else { return }

        if let existing = appProfiles[bundleIdentifier] {
            activeProfileBundleIdentifier = bundleIdentifier
            assignments = Self.edgeActions(from: existing.edgeAssignments)
            cornerAssignments = Self.cornerActions(from: existing.cornerAssignments)
            cornerApplications = Self.cornerApplications(from: existing.cornerApplications)
            sensitivity = existing.sensitivity
            refreshForActiveProfile()
            return
        }

        let applicationName = (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle.infoDictionary?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        appProfiles[bundleIdentifier] = AppProfile(
            bundleIdentifier: bundleIdentifier,
            applicationName: applicationName,
            edgeAssignments: Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            cornerAssignments: Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            sensitivity: sensitivity,
            cornerApplications: Dictionary(uniqueKeysWithValues: cornerApplications.map { ($0.key.rawValue, $0.value) })
        )
        persistProfiles()
        activeProfileBundleIdentifier = bundleIdentifier
        showProfilesPage()
        Log.lifecycle("Created app profile \(applicationName) (\(bundleIdentifier))")
    }

    @objc private func removeAppProfile(_ sender: NSButton) {
        guard let bundleIdentifier = sender.identifier?.rawValue,
              let profile = appProfiles[bundleIdentifier] else { return }
        let alert = NSAlert()
        alert.messageText = "Remove \(profile.applicationName) controls?"
        alert.informativeText = "This deletes only this app's edge and corner assignments. Default settings and other apps are unaffected."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            self.deleteAppProfile(bundleIdentifier)
        }
    }

    private func deleteAppProfile(_ bundleIdentifier: String) {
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

    /// Palette changes rebuild the window because the custom surfaces draw
    /// from resolved colours rather than dynamic system ones. Rebuilding also
    /// keeps every card, chip, and the sidebar on the same palette.
    @objc private func changeTheme(_ sender: ThemePicker) {
        let theme: AppTheme = sender.isDark ? .dark : .light
        guard theme != AppTheme.current else { return }
        AppTheme.current = theme
        let appearance = NSAppearance(named: theme.appearance)
        NSApp.appearance = appearance
        window.appearance = appearance
        levelHUD.applyTheme()
        Log.lifecycle("Theme changed to \(theme.rawValue)")
        // Use the full window frame, not contentLayoutRect: the latter excludes
        // the titlebar, so restoring it shaved 28 pt off the bottom on every
        // switch.
        let frame = window.frame
        // Rebuilding the window replaces the page's scroll view, which would
        // otherwise jump back to the top. Keep the reader where they were.
        let scrollOrigin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.buildWindow()
            self.window.setFrame(frame, display: true)
            self.restoreScroll(scrollOrigin)
        }
    }

    private func restoreScroll(_ origin: NSPoint) {
        guard let scroll = content.enclosingScrollView else { return }
        window.layoutIfNeeded()
        let viewport = scroll.contentView.bounds.height
        let documentHeight = scroll.documentView?.frame.height ?? 0
        let y = min(max(0, origin.y), max(0, documentHeight - viewport))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func showSettingsPage() {
        clearContent()
        let title = label("Settings", size: 28, color: Ink.primary, weight: .bold)
        let subtitle = label("Gesture feel, permissions, and startup.", size: 13, color: Ink.muted)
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
        let appearanceHint = label("Choose the window palette", size: 11, color: Ink.faint)
        add(appearanceHint, to: appearanceCard, constraints: [
            appearanceHint.trailingAnchor.constraint(equalTo: appearanceCard.trailingAnchor, constant: -16),
            appearanceHint.centerYAnchor.constraint(equalTo: appearanceCap.centerYAnchor)
        ])
        let themeControl = ThemePicker()
        themeControl.isDark = AppTheme.current.isDark
        themeControl.target = self
        themeControl.action = #selector(changeTheme(_:))
        themeControl.toolTip = "Light keeps blue and white; Dark uses green and lime"
        themeControl.widthAnchor.constraint(equalToConstant: 140).isActive = true
        themeControl.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let appearanceRow = addSettingsRow(to: appearanceCard, after: appearanceCap,
                                           name: "Theme",
                                           detail: "Light is blue and white; Dark is green and lime",
                                           accessory: themeControl)
        add(appearanceCard, to: content, constraints: [
            appearanceCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appearanceCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appearanceCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            appearanceCard.bottomAnchor.constraint(equalTo: appearanceRow.bottomAnchor, constant: 14)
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
                                  detail: "Double-tap a corner to run its action",
                                  accessory: cornerSwitch)

        let typingSwitch = ThemedSwitch()
        typingSwitch.state = typingGuardEnabled ? .on : .off
        typingSwitch.controlSize = .small
        typingSwitch.setAccessibilityLabel("Typing guard")
        typingSwitch.target = self
        typingSwitch.action = #selector(toggleTypingGuard(_:))
        previous = addSettingsRow(to: feel, after: previous, name: "Typing guard",
                                  detail: "Ignore gestures briefly while typing",
                                  accessory: typingSwitch)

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
            feel.topAnchor.constraint(equalTo: appearanceCard.bottomAnchor, constant: 20),
            feel.bottomAnchor.constraint(equalTo: previous.bottomAnchor, constant: 14)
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
            permissions.topAnchor.constraint(equalTo: feel.bottomAnchor, constant: 20),
            permissions.bottomAnchor.constraint(equalTo: permissionPrevious.bottomAnchor, constant: 14)
        ])
        updateInputStatus()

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
        let loginPrevious = addSettingsRow(to: startup, after: startupCap, content: loginCopy, accessory: loginSwitch)
        add(startup, to: content, constraints: [
            startup.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            startup.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            startup.topAnchor.constraint(equalTo: permissions.bottomAnchor, constant: 20),
            startup.bottomAnchor.constraint(equalTo: loginPrevious.bottomAnchor, constant: 14)
        ])

        let note = label("Public macOS APIs expose pointer motion, not raw trackpad edge contacts.", size: 11, color: Ink.faint)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 35),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -35),
            note.topAnchor.constraint(equalTo: startup.bottomAnchor, constant: 16)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: note.bottomAnchor, constant: 28).isActive = true
    }

    /// One form row with a title and detail on the left and a control on the
    /// right. Returns the row so callers can stack the next one.
    @discardableResult
    private func addSettingsRow(to panel: NSView, after previous: NSView, name: String, detail: String, accessory: NSView) -> NSView {
        let copy = vertical([label(name, size: 12, color: Ink.primary, weight: .medium),
                             label(detail, size: 11, color: Ink.muted)], spacing: 2)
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
        cornerButtons.removeAll()
        cornerIcons.removeAll()
        cornerLabels.removeAll()
        profileList = nil
    }

    private func card(radius: CGFloat = 14) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = Ink.panel.cgColor
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.layer?.borderWidth = 1
        view.layer?.borderColor = Ink.stroke.cgColor
        return view
    }

    private func label(_ text: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = Ink.type(size, weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    /// Small uppercase section label above a group. Tracking and a 10 pt floor
    /// keep it legible; the old 8–9 pt versions fell below the macOS minimum.
    private func eyebrow(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: Ink.type(11, .semibold),
            .foregroundColor: Ink.faint,
            .kern: 0.9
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
