import AppKit
import CoreGraphics
import QuartzCore

/// A switch drawn from the app palette. `NSSwitch` follows the Mac's system
/// accent, which would reintroduce blue in the green dark theme.
final class ThemedSwitch: NSControl {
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
final class ThemePicker: NSControl {
    private let container = CALayer()
    private let highlight = CALayer()
    /// Mirrors `highlight` and masks accent-coloured copies of the labels, so
    /// the text colour follows the sliding pill instead of popping at the
    /// start of the slide.
    private let pillMask = CALayer()
    private let accentOverlay = NSView()
    private var labels: [ThemeMode: NSTextField] = [:]
    private var accentLabels: [ThemeMode: NSTextField] = [:]

    /// Segment the highlight is still drawn on while the palette crossfade
    /// runs. The rebuilt picker starts here and slides to `mode` afterwards.
    private(set) var heldMode: ThemeMode?
    /// Selection before the current click, consumed by the palette rebuild so
    /// the rebuilt picker can slide from it.
    private(set) var previousMode: ThemeMode?

    var mode: ThemeMode = .dark { didSet { restyle() } }

    override var intrinsicContentSize: NSSize { NSSize(width: 168, height: 26) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func setup() {
        wantsLayer = true
        container.zPosition = 0
        highlight.zPosition = 2
        layer?.addSublayer(container)
        layer?.addSublayer(highlight)
        for mode in ThemeMode.allCases {
            let field = NSTextField(labelWithString: mode.title)
            field.font = Ink.type(11, .medium)
            field.alignment = .center
            field.textColor = Ink.muted
            field.wantsLayer = true
            field.layer?.zPosition = 1
            // Frames are assigned in restyle(), after the picker has bounds.
            // Hiding until then keeps the labels from flashing at the origin
            // when the window is rebuilt during a theme switch.
            field.isHidden = true
            addSubview(field)
            labels[mode] = field
        }

        accentOverlay.wantsLayer = true
        accentOverlay.frame = bounds
        accentOverlay.autoresizingMask = [.width, .height]
        accentOverlay.layer?.zPosition = 3
        pillMask.cornerRadius = 7
        pillMask.backgroundColor = NSColor.black.cgColor
        accentOverlay.layer?.mask = pillMask
        addSubview(accentOverlay)
        for mode in ThemeMode.allCases {
            let field = NSTextField(labelWithString: mode.title)
            field.font = Ink.type(11, .medium)
            field.alignment = .center
            field.textColor = Ink.onAccent
            field.isHidden = true
            accentOverlay.addSubview(field)
            accentLabels[mode] = field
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
        let shown = heldMode ?? mode
        let count = CGFloat(ThemeMode.allCases.count)
        let segment = bounds.width / count
        let targetIndex = ThemeMode.allCases.firstIndex(of: shown) ?? 0
        let targetFrame = CGRect(x: CGFloat(targetIndex) * segment, y: 0,
                                 width: segment, height: bounds.height)
        accentOverlay.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.frame = targetFrame
        pillMask.frame = targetFrame
        container.frame = bounds
        container.cornerRadius = 7
        container.backgroundColor = Ink.raised.cgColor
        container.borderWidth = 1
        container.borderColor = Ink.stroke.cgColor
        highlight.cornerRadius = 7
        highlight.backgroundColor = Ink.accent.cgColor
        pillMask.cornerRadius = 7
        CATransaction.commit()

        let labelHeight: CGFloat = 15
        let labelY = (bounds.height - labelHeight) / 2
        for (index, item) in ThemeMode.allCases.enumerated() {
            let frame = CGRect(x: CGFloat(index) * segment, y: labelY,
                               width: segment, height: labelHeight)
            if let field = labels[item] {
                field.frame = frame
                field.isHidden = false
            }
            if let field = accentLabels[item] {
                field.frame = frame
                field.isHidden = false
            }
        }
        setAccessibilityValue(mode.rawValue)
    }

    /// Reads and clears the selection before the current click. A palette
    /// rebuild takes it once so only that rebuild animates the slide.
    func consumePreviousMode() -> ThemeMode? {
        defer { previousMode = nil }
        return previousMode
    }

    /// Draws the highlight on the previous choice until the crossfade ends,
    /// so a rebuilt picker continues from the snapshot's exact state.
    func holdHighlight(at oldMode: ThemeMode) {
        heldMode = oldMode
        restyle()
    }

    /// Slides the highlight from the previous choice to `mode` once the
    /// crossfade overlay is gone. Reduce Motion snaps instead.
    func animateHighlight(from oldMode: ThemeMode) {
        heldMode = nil
        guard oldMode != mode,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              bounds.width > 0, bounds.height > 0,
              let oldIndex = ThemeMode.allCases.firstIndex(of: oldMode),
              let newIndex = ThemeMode.allCases.firstIndex(of: mode)
        else {
            restyle()
            return
        }
        restyle()
        let segment = bounds.width / CGFloat(ThemeMode.allCases.count)
        let oldCenter = CGPoint(x: (CGFloat(oldIndex) + 0.5) * segment,
                                y: bounds.height / 2)
        let newCenter = CGPoint(x: (CGFloat(newIndex) + 0.5) * segment,
                                y: bounds.height / 2)
        // The pill and its text mask must travel together on every frame.
        for layer in [highlight, pillMask] {
            let slide = CABasicAnimation(keyPath: "position")
            slide.fromValue = NSValue(point: oldCenter)
            slide.toValue = NSValue(point: newCenter)
            slide.duration = 0.28
            slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(slide, forKey: "edgePilotThemeHighlight")
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let x = convert(event.locationInWindow, from: nil).x
        let segment = bounds.width / CGFloat(ThemeMode.allCases.count)
        let index = min(ThemeMode.allCases.count - 1,
                        max(0, Int(floor(x / max(1, segment)))))
        let picked = ThemeMode.allCases[index]
        // Slide from what is actually on screen: a rapid second click during
        // a hold must not jump the highlight.
        let previous = heldMode ?? mode
        guard picked != previous else { return }
        previousMode = previous
        heldMode = previous
        mode = picked
        // Dispatch immediately so the crossfade starts without the old
        // artificial delay; the snapshot still shows the previous selection
        // because the hold keeps this picker's drawing unchanged.
        sendAction(action, to: target)
        // If the action did not rebuild the page (e.g. Auto is still
        // sampling), settle this picker's highlight instead of leaving it
        // held on the old choice.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, self.heldMode != nil else { return }
            let from = self.previousMode
            self.previousMode = nil
            if let from {
                self.animateHighlight(from: from)
            } else {
                self.heldMode = nil
                self.restyle()
            }
        }
    }
}

/// Sidebar row with a hover state. Borderless `NSButton` gives no feedback on
/// macOS otherwise, and the pointer needs somewhere to land before a click.
final class SidebarButton: NSButton {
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

/// Borderless pill/chip button with a soft accent glow on hover.
final class HoverButton: NSButton {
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
    // either. Name the one button under the cursor at activation instead
    // of arming a global gate: a gate swallowed the first real hover after
    // activation whenever the cursor had been elsewhere on the window
    // (e.g. after bringing EdgePilot forward from behind another app).
    private static weak var landingSuppressedButton: HoverButton?
    private static var landingSuppressedAt = Date.distantPast
    private var enteredDuringLanding = false

    static func beginLandingSuppression(in window: NSWindow) {
        landingSuppressedButton = nil
        landingSuppressedAt = .distantPast
        guard let root = window.contentView else { return }
        let point = root.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        var hit = root.hitTest(point)
        while let view = hit {
            if let button = view as? HoverButton {
                landingSuppressedButton = button
                landingSuppressedAt = Date()
                return
            }
            hit = view.superview
        }
    }
    static func endLandingSuppression() {
        landingSuppressedButton = nil
        landingSuppressedAt = .distantPast
    }

    private static var tipPanel: NSPanel?
    private static var tipLabel: NSTextField?
    private static var tipGeneration = 0
    private static var tipsSuppressed = false

    static func setTipsSuppressed(_ suppressed: Bool) {
        tipsSuppressed = suppressed
        if suppressed { hideTipPanel() }
    }

    private static func hideTipPanel() {
        tipGeneration += 1
        tipPanel?.orderOut(nil)
    }

    private func scheduleTip() {
        guard !Self.tipsSuppressed, let text = bubbleText, !text.isEmpty, window != nil else { return }
        Self.tipGeneration += 1
        let token = Self.tipGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, !Self.tipsSuppressed, Self.tipGeneration == token,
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
        if Self.landingSuppressedButton === self {
            let atLanding = Date().timeIntervalSince(Self.landingSuppressedAt) < 0.5
            Self.landingSuppressedButton = nil
            Self.landingSuppressedAt = .distantPast
            if atLanding {
                enteredDuringLanding = true
                return
            }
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

/// Borderless panels cannot become key by default, which would leave
/// dialog text fields unfocusable; themed dialogs need key status.
final class ThemedDialogPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
