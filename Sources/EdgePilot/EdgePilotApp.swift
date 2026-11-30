import AppKit
import CoreGraphics
import QuartzCore

private enum Ink {
    static let background = NSColor(calibratedRed: 0.025, green: 0.03, blue: 0.04, alpha: 1)
    static let sidebar = NSColor(calibratedRed: 0.045, green: 0.052, blue: 0.07, alpha: 1)
    static let panel = NSColor(calibratedRed: 0.075, green: 0.085, blue: 0.11, alpha: 1)
    static let raised = NSColor(calibratedRed: 0.12, green: 0.135, blue: 0.17, alpha: 1)
    static let muted = NSColor(calibratedRed: 0.57, green: 0.62, blue: 0.69, alpha: 1)
    static let blue = NSColor(calibratedRed: 0.20, green: 0.48, blue: 1.0, alpha: 1)
    static let white = NSColor(calibratedWhite: 0.94, alpha: 1)
}

private enum HUDSide { case left, right }

private final class HUDCardView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        NSColor(calibratedWhite: 0.99, alpha: 0.97).setFill()
        card.fill()
        NSColor(calibratedWhite: 0, alpha: 0.10).setStroke()
        card.lineWidth = 1
        card.stroke()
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
    case media = "Media scrub", skip = "Next / previous track", off = "Off"
    var symbol: String {
        switch self {
        case .brightness: "sun.max.fill"
        case .keyboard: "light.max"
        case .volume: "speaker.wave.2.fill"
        case .media: "waveform"
        case .skip: "backward.end.fill"
        case .off: "minus"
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
    private var titleField: NSTextField?
    private var valueField: NSTextField?
    private var fillView: NSView?
    private var fillHeightConstraint: NSLayoutConstraint?
    private var hideTask: Task<Void, Never>?
    private var side: HUDSide = .left
    private var generation = 0
    private var heldSides: Set<HUDSide> = []

    private static let width: CGFloat = 78
    private static let height: CGFloat = 250

    func show(title: String, symbol: String, value: Double, side: HUDSide) {
        let normalized = min(1, max(0, value))
        present(title: title, symbol: symbol,
                valueText: "\(Int((normalized * 100).rounded()))%",
                fill: normalized, side: side)
    }

    /// Shown when the system rejects the change, so a failed adjustment is not
    /// indistinguishable from no gesture at all.
    func showUnavailable(title: String, symbol: String, side: HUDSide) {
        present(title: title, symbol: symbol, valueText: "n/a", fill: 0, side: side)
    }

    private func present(title: String, symbol: String, valueText: String, fill normalized: Double, side: HUDSide) {
        buildIfNeeded()
        guard let panel, let iconView, let titleField, let valueField, let fillView else { return }

        generation += 1
        self.side = side
        panel.alphaValue = 1

        titleField.stringValue = title
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        valueField.stringValue = valueText

        fillHeightConstraint?.isActive = false
        let height = fillView.heightAnchor.constraint(equalTo: fillView.superview!.heightAnchor, multiplier: normalized)
        height.isActive = true
        fillHeightConstraint = height

        // Inset from the screen edge and centred on the vertical axis so the
        // card never collides with the menu bar, the Dock, or a rounded corner.
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let margin: CGFloat = 14
            let x = side == .left
                ? visible.minX + margin
                : visible.maxX - panel.frame.width - margin
            panel.setFrameOrigin(NSPoint(x: x, y: visible.midY - panel.frame.height / 2))
        }
        panel.contentView?.needsDisplay = true
        panel.displayIfNeeded()
        panel.orderFrontRegardless()

        if heldSides.isEmpty {
            scheduleHide()
        } else {
            hideTask?.cancel()
            hideTask = nil
        }
    }

    /// A contact resting on an edge keeps its meter up. The hide countdown
    /// starts only after every held edge is released.
    func setHeld(_ side: HUDSide, held: Bool) {
        if held { heldSides.insert(side) } else { heldSides.remove(side) }
        if held {
            hideTask?.cancel()
            hideTask = nil
        } else if heldSides.isEmpty {
            scheduleHide()
        }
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
        let distance = panel.frame.width + 24
        let targetX = side == .left
            ? panel.frame.origin.x - distance
            : panel.frame.origin.x + distance
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(NSPoint(x: targetX, y: panel.frame.origin.y))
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

        let root = HUDCardView(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height))
        root.autoresizingMask = [.width, .height]
        panel.contentView = root

        let ink = NSColor(calibratedWhite: 0.12, alpha: 1)

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)
        icon.contentTintColor = Ink.blue
        icon.imageScaling = .scaleProportionallyDown
        icon.widthAnchor.constraint(equalToConstant: 15).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 15).isActive = true

        let title = NSTextField(labelWithString: "Brightness")
        title.font = .systemFont(ofSize: 10, weight: .semibold)
        title.textColor = ink.withAlphaComponent(0.6)
        title.alignment = .center
        title.lineBreakMode = .byTruncatingTail

        let value = NSTextField(labelWithString: "0%")
        value.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        value.textColor = ink
        value.alignment = .center

        let track = NSView()
        track.wantsLayer = true
        track.layer?.backgroundColor = NSColor(calibratedWhite: 0, alpha: 0.10).cgColor
        track.layer?.cornerRadius = 4

        let fill = NSView()
        fill.wantsLayer = true
        fill.layer?.backgroundColor = Ink.blue.cgColor
        fill.layer?.cornerRadius = 4

        for view in [icon, title, value, track] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)

        // Everything shares one vertical axis, so the icon, label, percentage
        // and meter all line up instead of the meter hugging the screen edge.
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            icon.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),

            title.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            title.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 7),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 8),
            title.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),

            value.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            value.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),

            track.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            track.topAnchor.constraint(equalTo: value.bottomAnchor, constant: 12),
            track.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            track.widthAnchor.constraint(equalToConstant: 8),

            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.trailingAnchor.constraint(equalTo: track.trailingAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor)
        ])

        self.panel = panel
        iconView = icon
        titleField = title
        valueField = value
        fillView = fill
        fillHeightConstraint = fill.heightAnchor.constraint(equalTo: track.heightAnchor, multiplier: 0)
        fillHeightConstraint?.isActive = true
    }
}

/// Small non-activating banner in the top-right corner that reports the input
/// state after the global shortcut toggles it.
@MainActor
private final class StatusBanner {
    private var panel: NSPanel?
    private var textField: NSTextField?
    private var dot: NSView?
    private var hideTask: Task<Void, Never>?
    private var generation = 0

    private static let width: CGFloat = 240
    private static let height: CGFloat = 50

    func show(on: Bool) {
        buildIfNeeded()
        guard let panel, let textField else { return }

        generation += 1
        let token = generation
        hideTask?.cancel()
        hideTask = nil
        textField.stringValue = on ? "EdgePilot: On" : "EdgePilot: Off"
        dot?.layer?.backgroundColor = (on ? Ink.blue : Ink.muted).cgColor
        panel.alphaValue = 1

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let margin: CGFloat = 14
            panel.setFrameOrigin(NSPoint(x: visible.maxX - panel.frame.width - margin,
                                         y: visible.maxY - panel.frame.height - 60))
        }
        panel.orderFrontRegardless()

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.fadeOut(token: token)
        }
    }

    private func fadeOut(token: Int) {
        guard let panel, generation == token else { return }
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
        root.layer?.backgroundColor = NSColor(calibratedWhite: 0.04, alpha: 0.96).cgColor
        root.layer?.cornerRadius = 14
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.12).cgColor
        panel.contentView = root

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4.5
        dot.layer?.backgroundColor = Ink.blue.cgColor
        dot.widthAnchor.constraint(equalToConstant: 9).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 9).isActive = true

        let text = NSTextField(labelWithString: "EdgePilot: Off")
        text.font = .systemFont(ofSize: 15, weight: .semibold)
        text.textColor = NSColor(calibratedWhite: 0.95, alpha: 1)

        let row = NSStackView(views: [dot, text])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 9
        row.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            row.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 18),
            row.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -18)
        ])

        self.panel = panel
        textField = text
        self.dot = dot
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var selectedEdge: Edge = .right
    private var selectedPage = "Edges"
    private var assignments: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
    private var edgeButtons: [Edge: NSButton] = [:]
    private var edgeIcon: NSImageView!
    private var edgeTitle: NSTextField!
    private var actionPicker: NSPopUpButton!
    private var previewSlider: NSSlider!
    private var previewValue: NSTextField!
    private var previewButton: NSButton!
    private var previewing = false
    private var content: NSView!
    private var navButtons: [String: NSButton] = [:]
    private let pointerMonitor = PointerEdgeMonitor()
    private let rawTouchMonitor = RawTouchMonitor()
    private var usingPointerFallback = false
    private var typingGuardEnabled = true
    private var requiresInputMonitoring = false
    private var inputSettingsButton: NSButton!
    private var accessibilityButton: NSButton!
    private var currentBrightness = 0.5
    private var currentVolume = 0.5
    private var currentKeyboard = 0.5
    private var mediaAccumulator = 0.0
    private var skipAccumulator = 0.0
    private var sensitivity = 1.0
    private var sensitivityLabel: NSTextField?
    private var previewTask: Task<Void, Never>?
    private var lastActionFailure: String?
    private var inputEnabled = false
    private var inputStatus: NSTextField!
    private var shortcutButton: NSButton!
    private var shortcutState = HotkeyManager.Registration.registered
    private let hotkey = HotkeyManager()
    private let shortcutRecorder = ShortcutRecorder()
    private let levelHUD = LevelHUD()
    private let statusBanner = StatusBanner()
    private let keyboardBrightness = KeyboardBrightness()
    private let cursorGuard = CursorGuard()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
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
        assignments[.left] = .brightness
        assignments[.right] = .volume
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgeAssignments")
        currentBrightness = (UserDefaults.standard.object(forKey: "edgePilotBrightness") as? Double) ?? 0.5
        currentVolume = (UserDefaults.standard.object(forKey: "edgePilotVolume") as? Double) ?? 0.5
        keyboardBrightness.start()
        currentKeyboard = keyboardBrightness.level()
            ?? (UserDefaults.standard.object(forKey: "edgePilotKeyboard") as? Double)
            ?? 0.5
        Log.lifecycle("Keyboard light available: \(keyboardBrightness.level() != nil), level \(currentKeyboard)")
        sensitivity = (UserDefaults.standard.object(forKey: "edgePilotSensitivity") as? Double) ?? 1.0
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Log.lifecycle("Launched \(version) from \(Bundle.main.bundlePath); brightness \(currentBrightness), volume \(currentVolume)")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "EdgePilot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Ink.background
        window.minSize = NSSize(width: 880, height: 620)
        buildWindow()
        rawTouchMonitor.onDelta = { [weak self] edgeName, delta in
            DispatchQueue.main.async {
                guard let self, let edge = Edge(rawValue: edgeName) else { return }
                self.applyInput(edge: edge, delta: delta)
            }
        }
        pointerMonitor.onDelta = { [weak self] edge, delta in self?.applyInput(edge: edge, delta: delta) }
        rawTouchMonitor.onEdgePresence = { [weak self] edge, active in
            Task { @MainActor in
                guard let self else { return }
                self.cursorGuard.suppressing = active && !self.usingPointerFallback
                if active && !self.usingPointerFallback {
                    self.cursorGuard.freeze()
                } else {
                    self.cursorGuard.unfreeze()
                }
                switch edge {
                case "Left edge": self.levelHUD.setHeld(.left, held: active)
                case "Right edge": self.levelHUD.setHeld(.right, held: active)
                default: break
                }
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
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor), side.widthAnchor.constraint(equalToConstant: 240)
        ])

        content = NSView()
        root.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: side.trailingAnchor), content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.topAnchor.constraint(equalTo: root.topAnchor), content.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        showEdgesPage()
    }

    private func makeSidebar() -> NSView {
        let side = NSView(); side.wantsLayer = true; side.layer?.backgroundColor = Ink.sidebar.cgColor
        let brandIcon = symbol("rectangle.split.2x2.fill", color: Ink.blue, size: 15)
        brandIcon.imageAlignment = .alignCenter; brandIcon.wantsLayer = true; brandIcon.layer?.backgroundColor = Ink.blue.withAlphaComponent(0.16).cgColor
        brandIcon.layer?.cornerRadius = 8
        let brandName = label("EdgePilot", size: 14, color: Ink.white, weight: .semibold)
        let brandCaption = label("TRACKPAD CONTROLS", size: 9, color: Ink.muted, weight: .medium)
        brandCaption.stringValue = "TRACKPAD CONTROLS"
        let brandText = vertical([brandName, brandCaption], spacing: 2)
        let brand = horizontal([brandIcon, brandText], spacing: 10)
        add(brand, to: side, constraints: [
            brand.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 19), brand.trailingAnchor.constraint(lessThanOrEqualTo: side.trailingAnchor, constant: -12),
            brand.topAnchor.constraint(equalTo: side.topAnchor, constant: 54), brand.heightAnchor.constraint(equalToConstant: 38)
        ])

        let nav = vertical([], spacing: 5)
        for (name, icon) in [("Edges", "rectangle.split.2x2"), ("Gestures", "hand.draw"), ("Profiles", "square.stack.3d.up")] {
            let button = NSButton(title: "  \(name)", target: self, action: #selector(navigate(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(name)
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.alignment = .left
            button.isBordered = false
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.contentTintColor = name == selectedPage ? Ink.white : Ink.muted
            button.wantsLayer = true; button.layer?.cornerRadius = 7
            button.layer?.backgroundColor = name == selectedPage ? Ink.raised.cgColor : NSColor.clear.cgColor
            button.heightAnchor.constraint(equalToConstant: 36).isActive = true
            navButtons[name] = button
            nav.addArrangedSubview(button)
        }
        add(nav, to: side, constraints: [
            nav.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12), nav.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            nav.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 36)
        ])

        let statusDot = NSView(); statusDot.wantsLayer = true; statusDot.layer?.backgroundColor = Ink.blue.cgColor; statusDot.layer?.cornerRadius = 3
        statusDot.widthAnchor.constraint(equalToConstant: 6).isActive = true; statusDot.heightAnchor.constraint(equalToConstant: 6).isActive = true
        let statusTitle = label("Trackpad edges", size: 11, color: Ink.white, weight: .medium)
        inputStatus = label("Input is off", size: 9, color: Ink.muted)
        inputStatus.lineBreakMode = .byWordWrapping
        inputStatus.maximumNumberOfLines = 2
        shortcutButton = NSButton(title: "Shortcut \(hotkey.shortcut.display)", target: self, action: #selector(editShortcut))
        shortcutButton.isBordered = false; shortcutButton.font = .systemFont(ofSize: 10, weight: .semibold); shortcutButton.contentTintColor = Ink.blue
        inputSettingsButton = NSButton(title: "Settings", target: self, action: #selector(openInputMonitoringSettings))
        inputSettingsButton.isBordered = false; inputSettingsButton.font = .systemFont(ofSize: 10, weight: .semibold); inputSettingsButton.contentTintColor = Ink.blue
        inputSettingsButton.isHidden = true
        accessibilityButton = NSButton(title: "Media keys", target: self, action: #selector(openAccessibilitySettings))
        accessibilityButton.isBordered = false; accessibilityButton.font = .systemFont(ofSize: 10, weight: .semibold); accessibilityButton.contentTintColor = Ink.blue
        accessibilityButton.isHidden = true
        let buttonRow = horizontal([inputSettingsButton, accessibilityButton, shortcutButton], spacing: 10)
        let statusWrap = NSView(); statusWrap.wantsLayer = true; statusWrap.layer?.backgroundColor = Ink.panel.cgColor; statusWrap.layer?.cornerRadius = 8
        // Pinned on both sides so the status wraps to a second line instead of
        // being squeezed out of view by the buttons.
        add(statusDot, to: statusWrap, constraints: [
            statusDot.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 12),
            statusDot.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 15)
        ])
        add(statusTitle, to: statusWrap, constraints: [
            statusTitle.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 7),
            statusTitle.trailingAnchor.constraint(lessThanOrEqualTo: statusWrap.trailingAnchor, constant: -11),
            statusTitle.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 11)
        ])
        add(inputStatus, to: statusWrap, constraints: [
            inputStatus.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 12),
            inputStatus.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -11),
            inputStatus.topAnchor.constraint(equalTo: statusTitle.bottomAnchor, constant: 4)
        ])
        add(buttonRow, to: statusWrap, constraints: [
            buttonRow.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -11),
            buttonRow.bottomAnchor.constraint(equalTo: statusWrap.bottomAnchor, constant: -10),
            buttonRow.leadingAnchor.constraint(greaterThanOrEqualTo: statusWrap.leadingAnchor, constant: 11)
        ])
        add(statusWrap, to: side, constraints: [
            statusWrap.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 13), statusWrap.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -13),
            statusWrap.bottomAnchor.constraint(equalTo: side.bottomAnchor, constant: -14), statusWrap.heightAnchor.constraint(equalToConstant: 84)
        ])
        return side
    }

    private func showEdgesPage() {
        clearContent()
        let title = label("Edge controls", size: 21, color: Ink.white, weight: .semibold)
        let subtitle = label("Choose what each side of your trackpad adjusts.", size: 11, color: Ink.muted)
        let headerText = vertical([title, subtitle], spacing: 4)
        previewButton = NSButton(title: "  Preview gestures", target: self, action: #selector(togglePreview))
        previewButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        previewButton.imagePosition = .imageLeading; previewButton.bezelStyle = .rounded; previewButton.contentTintColor = .white
        previewButton.wantsLayer = true; previewButton.layer?.backgroundColor = Ink.blue.cgColor
        let header = horizontal([headerText, spacer(), previewButton], spacing: 12)
        add(header, to: content, constraints: [header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), header.topAnchor.constraint(equalTo: content.topAnchor, constant: 38), header.heightAnchor.constraint(equalToConstant: 46)])

        let map = makeTrackpadMap()
        let editor = makeAssignmentPanel()
        let top = horizontal([map, editor], spacing: 18)
        add(top, to: content, constraints: [top.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), top.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), top.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24), top.heightAnchor.constraint(equalToConstant: 236)])
        map.widthAnchor.constraint(equalTo: top.widthAnchor, multiplier: 0.53).isActive = true

        let preview = makePreviewPanel()
        add(preview, to: content, constraints: [preview.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), preview.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), preview.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 20), preview.heightAnchor.constraint(equalToConstant: 112)])

        let toggles = makeToggleRow()
        add(toggles, to: content, constraints: [toggles.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), toggles.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), toggles.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 18), toggles.heightAnchor.constraint(equalToConstant: 68)])
        updateAssignment()
    }

    private func makeTrackpadMap() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 12
        let cap = label("TRACKPAD MAP", size: 8, color: Ink.muted, weight: .semibold)
        let foot = label("Select an edge to edit", size: 9, color: Ink.muted)
        add(cap, to: panel, constraints: [cap.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14), cap.topAnchor.constraint(equalTo: panel.topAnchor, constant: 13)])
        add(foot, to: panel, constraints: [foot.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14), foot.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12)])

        let surface = NSView(); surface.wantsLayer = true; surface.layer?.backgroundColor = Ink.background.cgColor; surface.layer?.cornerRadius = 10
        surface.layer?.borderWidth = 1; surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.1).cgColor
        add(surface, to: panel, constraints: [surface.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 47), surface.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -47), surface.topAnchor.constraint(equalTo: panel.topAnchor, constant: 33), surface.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -32)])
        let center = vertical([symbol("hand.point.up.left.fill", color: Ink.muted, size: 18), label("SWIPE ALONG EDGE", size: 8, color: Ink.muted, weight: .medium)], spacing: 8)
        center.alignment = .centerX
        add(center, to: surface, constraints: [center.centerXAnchor.constraint(equalTo: surface.centerXAnchor), center.centerYAnchor.constraint(equalTo: surface.centerYAnchor)])

        for edge in Edge.allCases {
            let button = NSButton(title: "", target: self, action: #selector(selectEdge(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(edge.rawValue)
            button.image = NSImage(systemSymbolName: assignments[edge]?.symbol ?? "minus", accessibilityDescription: edge.rawValue)
            button.imagePosition = .imageOnly; button.isBordered = false; button.wantsLayer = true; button.layer?.cornerRadius = 6
            button.contentTintColor = edge == selectedEdge ? .white : Ink.muted
            edgeButtons[edge] = button; surface.addSubview(button); button.translatesAutoresizingMaskIntoConstraints = false
            let edgeConstraint: NSLayoutConstraint
            switch edge {
            case .top:
                edgeConstraint = button.heightAnchor.constraint(equalToConstant: 27)
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 7), button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -7), button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 7), edgeConstraint])
            case .bottom:
                edgeConstraint = button.heightAnchor.constraint(equalToConstant: 27)
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 7), button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -7), button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -7), edgeConstraint])
            case .left:
                edgeConstraint = button.widthAnchor.constraint(equalToConstant: 30)
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 7), button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 40), button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -40), edgeConstraint])
            case .right:
                edgeConstraint = button.widthAnchor.constraint(equalToConstant: 30)
                NSLayoutConstraint.activate([button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -7), button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 40), button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -40), edgeConstraint])
            }
        }
        return panel
    }

    private func makeAssignmentPanel() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 12
        let eyebrow = label("ASSIGNMENT", size: 8, color: Ink.muted, weight: .semibold)
        edgeIcon = symbol(selectedEdge.symbol, color: Ink.blue, size: 14); edgeIcon.imageAlignment = .alignCenter; edgeIcon.wantsLayer = true; edgeIcon.layer?.backgroundColor = Ink.blue.withAlphaComponent(0.15).cgColor; edgeIcon.layer?.cornerRadius = 7
        edgeTitle = label(selectedEdge.rawValue, size: 14, color: Ink.white, weight: .semibold)
        actionPicker = NSPopUpButton(frame: .zero, pullsDown: false)
        actionPicker.addItems(withTitles: EdgeAction.allCases.map(\.rawValue))
        actionPicker.target = self; actionPicker.action = #selector(changeAction(_:)); actionPicker.font = .systemFont(ofSize: 11)
        let hint = label("Slide along this edge to adjust the selected control.", size: 10, color: Ink.muted)
        let heading = horizontal([edgeIcon, edgeTitle], spacing: 9)
        add(eyebrow, to: panel, constraints: [eyebrow.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16), eyebrow.topAnchor.constraint(equalTo: panel.topAnchor, constant: 17)])
        add(heading, to: panel, constraints: [heading.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16), heading.topAnchor.constraint(equalTo: eyebrow.bottomAnchor, constant: 14), heading.heightAnchor.constraint(equalToConstant: 31)])
        add(actionPicker, to: panel, constraints: [actionPicker.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16), actionPicker.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16), actionPicker.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 12), actionPicker.heightAnchor.constraint(equalToConstant: 31)])
        add(hint, to: panel, constraints: [hint.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16), hint.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16), hint.topAnchor.constraint(equalTo: actionPicker.bottomAnchor, constant: 12)])
        return panel
    }

    private func makePreviewPanel() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 11
        let heading = horizontal([symbol("waveform.path", color: Ink.blue, size: 12), label("Gesture preview", size: 12, color: Ink.white, weight: .semibold), spacer(), label("READY", size: 8, color: Ink.muted, weight: .bold)])
        let icon = symbol(assignments[selectedEdge]?.symbol ?? "minus", color: Ink.blue, size: 13)
        previewSlider = NSSlider(value: 0.42, minValue: 0, maxValue: 1, target: self, action: #selector(updatePreviewValue(_:)))
        previewSlider.isContinuous = true; previewSlider.controlSize = .small
        previewValue = label("42%", size: 10, color: Ink.muted, weight: .medium)
        let sliderRow = horizontal([icon, previewSlider, previewValue], spacing: 11)
        let note = label("Preview the selected edge by dragging the slider.", size: 9, color: Ink.muted)
        add(heading, to: panel, constraints: [heading.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 15), heading.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -15), heading.topAnchor.constraint(equalTo: panel.topAnchor, constant: 12), heading.heightAnchor.constraint(equalToConstant: 22)])
        add(sliderRow, to: panel, constraints: [sliderRow.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 15), sliderRow.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -15), sliderRow.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 12), sliderRow.heightAnchor.constraint(equalToConstant: 19)])
        add(note, to: panel, constraints: [note.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 15), note.topAnchor.constraint(equalTo: sliderRow.bottomAnchor, constant: 7)])
        previewSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
        previewValue.widthAnchor.constraint(equalToConstant: 34).isActive = true
        return panel
    }

    private func makeToggleRow() -> NSView {
        let row = horizontal([], spacing: 12)
        for (name, detail, icon) in [("Corner taps", "Tap a corner for a quick action", "hand.tap"), ("Typing guard", "Ignore gestures while typing", "keyboard")] {
            let tile = card(); tile.layer?.cornerRadius = 9
            let iconField = symbol(icon, color: Ink.muted, size: 12); iconField.imageAlignment = .alignCenter; iconField.wantsLayer = true; iconField.layer?.backgroundColor = Ink.raised.cgColor; iconField.layer?.cornerRadius = 7
            let copy = vertical([label(name, size: 10, color: Ink.white, weight: .semibold), label(detail, size: 8, color: Ink.muted)], spacing: 3)
            let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            check.state = .on
            check.controlSize = .small
            if name == "Typing guard" {
                check.target = self
                check.action = #selector(toggleTypingGuard(_:))
            }
            let line = horizontal([iconField, copy, spacer(), check], spacing: 9)
            add(line, to: tile, constraints: [line.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 11), line.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -10), line.centerYAnchor.constraint(equalTo: tile.centerYAnchor)])
            row.addArrangedSubview(tile)
        }
        return row
    }

    @objc private func selectEdge(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let edge = Edge(rawValue: raw) else { return }
        selectedEdge = edge
        for (key, button) in edgeButtons {
            button.contentTintColor = key == edge ? .white : Ink.muted
            button.layer?.backgroundColor = key == edge ? Ink.blue.cgColor : Ink.raised.cgColor
        }
        updateAssignment()
    }

    @objc private func changeAction(_ sender: NSPopUpButton) {
        guard let action = EdgeAction(rawValue: sender.titleOfSelectedItem ?? "") else { return }
        assignments[selectedEdge] = action
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgeAssignments")
        if let button = edgeButtons[selectedEdge] { button.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.rawValue) }
    }

    @objc private func toggleInput() {
        if inputEnabled {
            rawTouchMonitor.stop()
            pointerMonitor.stop()
            inputEnabled = false
            usingPointerFallback = false
            requiresInputMonitoring = false
            inputSettingsButton.isHidden = true
            updateInputStatus()
            statusBanner.show(on: false)
            levelHUD.setHeld(.left, held: false)
            levelHUD.setHeld(.right, held: false)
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
                    inputSettingsButton.isHidden = !requiresInputMonitoring
                }
            }
            if inputEnabled {
                updateInputStatus()
                statusBanner.show(on: true)
            }
        }
    }

    @objc private func toggleTypingGuard(_ sender: NSButton) {
        typingGuardEnabled = sender.state == .on
        updateInputStatus()
    }

    @objc private func openAccessibilitySettings() {
        MediaActions.requestAccess()
    }

    @objc private func editShortcut() {
        shortcutRecorder.begin(attachedTo: window) { [weak self] shortcut in
            guard let self, let shortcut else { return }
            let result = self.hotkey.apply(shortcut)
            self.shortcutState = result
            self.shortcutButton.title = "Shortcut \(self.hotkey.shortcut.display)"
            self.updateInputStatus()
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
        guard requiresInputMonitoring else { return }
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
        inputSettingsButton.isHidden = !requiresInputMonitoring
        accessibilityButton.isHidden = MediaActions.canPostKeys
        if shortcutState != .registered {
            inputStatus.stringValue = "Shortcut unavailable — click \(hotkey.shortcut.display) to change"
            return
        }
        guard inputEnabled else {
            inputStatus.stringValue = "Input is off — \(hotkey.shortcut.display) toggles it"
            return
        }
        if usingPointerFallback {
            inputStatus.stringValue = typingGuardEnabled ? "Pointer fallback; typing guard on" : "Pointer fallback active"
        } else {
            inputStatus.stringValue = typingGuardEnabled ? "Trackpad active; typing guard on" : "Raw trackpad contacts active"
        }
    }

    private func applyInput(edge: Edge, delta: Double) {
        guard inputEnabled || previewing, let action = assignments[edge] else { return }
        if typingRecently() { return }
        let scaled = delta * sensitivity

        switch action {
        case .volume:
            let level = min(1, max(0, currentVolume - scaled))
            if SystemActions.setVolume(level) {
                currentVolume = level
                lastActionFailure = nil
                UserDefaults.standard.set(level, forKey: "edgePilotVolume")
                levelHUD.show(title: "Volume", symbol: "speaker.wave.2.fill", value: level, side: .right)
            } else {
                reportFailure("Output device has no scalar volume control",
                              title: "Volume", symbol: "speaker.wave.2.fill", side: .right)
            }
        case .brightness:
            let level = min(1, max(0, currentBrightness - scaled))
            if SystemActions.setScreenBrightness(level) {
                currentBrightness = level
                lastActionFailure = nil
                UserDefaults.standard.set(level, forKey: "edgePilotBrightness")
                levelHUD.show(title: "Brightness", symbol: "sun.max.fill", value: level, side: .left)
            } else {
                reportFailure("Display brightness control is unavailable",
                              title: "Brightness", symbol: "sun.max.fill", side: .left)
            }
        case .keyboard:
            // Top-edge swipes run opposite to the other edges so a rightward
            // swipe raises the keyboard light.
            let level = min(1, max(0, currentKeyboard + scaled))
            guard keyboardBrightness.set(level) else {
                reportFailure("Keyboard light is unavailable",
                              title: "Keyboard light", symbol: "light.max", side: .left)
                return
            }
            // Hardware may clamp to a nonzero floor; show the real level so
            // the bar never claims a darker keyboard than the device reports.
            let actual = keyboardBrightness.level() ?? level
            currentKeyboard = actual
            UserDefaults.standard.set(actual, forKey: "edgePilotKeyboard")
            levelHUD.show(title: "Keyboard light", symbol: "light.max", value: actual, side: .left)
        case .media:
            mediaAccumulator += scaled
            guard abs(mediaAccumulator) >= 0.05 else { return }
            let forward = mediaAccumulator > 0
            let steps = min(3, max(1, Int(abs(mediaAccumulator) / 0.05)))
            for _ in 0..<steps {
                guard MediaActions.scrub(forward: forward) else {
                    reportFailure("Allow Accessibility for media keys",
                                  title: "Media", symbol: "waveform", side: .right)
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
                              title: "Track", symbol: "backward.end.fill", side: .right)
                return
            }
            skipAccumulator = 0
            inputStatus.stringValue = forward ? "Next track" : "Previous track"
        case .off: break
        }
    }

    @objc private func changeSensitivity(_ sender: NSSlider) {
        sensitivity = sender.doubleValue
        UserDefaults.standard.set(sensitivity, forKey: "edgePilotSensitivity")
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
    private func reportFailure(_ message: String, title: String, symbol: String, side: HUDSide) {
        inputStatus.stringValue = message
        levelHUD.showUnavailable(title: title, symbol: symbol, side: side)
        guard lastActionFailure != message else { return }
        lastActionFailure = message
        Log.failure(message)
    }

    @objc private func navigate(_ sender: NSButton) {
        guard let page = sender.identifier?.rawValue else { return }
        selectedPage = page
        for (name, button) in navButtons {
            button.contentTintColor = name == page ? Ink.white : Ink.muted
            button.layer?.backgroundColor = name == page ? Ink.raised.cgColor : NSColor.clear.cgColor
        }
        if page == "Edges" { showEdgesPage() } else { showSimplePage(page) }
    }

    @objc private func togglePreview() {
        previewing.toggle()
        previewTask?.cancel()
        previewButton.title = previewing ? "  Stop preview" : "  Preview gestures"
        previewButton.image = NSImage(systemSymbolName: previewing ? "stop.fill" : "play.fill", accessibilityDescription: nil)
        guard previewing else { return }
        previewTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, self.previewing else { return }
                self.applyInput(edge: self.selectedEdge, delta: 0.03)
            }
            self.previewing = false
            self.previewButton.title = "  Preview gestures"
            self.previewButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        }
    }

    @objc private func updatePreviewValue(_ sender: NSSlider) {
        previewValue.stringValue = "\(Int(sender.doubleValue * 100))%"
    }

    private func updateAssignment() {
        edgeIcon.image = NSImage(systemSymbolName: selectedEdge.symbol, accessibilityDescription: nil)
        edgeTitle.stringValue = selectedEdge.rawValue
        actionPicker.selectItem(withTitle: (assignments[selectedEdge] ?? .off).rawValue)
    }

    private func showSimplePage(_ page: String) {
        clearContent()
        let title = label(page, size: 21, color: Ink.white, weight: .semibold)
        let subtitleText = page == "Gestures" ? "Tune swipe feel and reduce accidental input." : "Save separate setups for different kinds of work."
        let subtitle = label(subtitleText, size: 11, color: Ink.muted)
        let stack = vertical([title, subtitle], spacing: 4)
        add(stack, to: content, constraints: [stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 35)])

        let rows: [(String, String, String)] = page == "Gestures"
            ? [("Swipe sensitivity", "How far to move for a full adjustment", "62%"), ("Corner taps", "Tap near a corner for a secondary action", "On"), ("Typing guard", "Pause briefly after keyboard input", "On")]
            : [("Everyday", "Volume, brightness and media", "ACTIVE"), ("Quiet hours", "Keyboard light and softer feedback", "•••")]
        var previous: NSView = stack
        for (index, item) in rows.enumerated() {
            let (name, detail, value) = item
            let tile = card(); tile.layer?.cornerRadius = 10
            let copy = vertical([label(name, size: 12, color: Ink.white, weight: .semibold), label(detail, size: 10, color: Ink.muted)], spacing: 4)
            let tail: NSView
            if page == "Gestures", index == 0 {
                let slider = NSSlider(value: sensitivity, minValue: 0.4, maxValue: 2.5, target: self, action: #selector(changeSensitivity(_:)))
                slider.isContinuous = true; slider.controlSize = .small
                slider.widthAnchor.constraint(equalToConstant: 110).isActive = true
                let readout = label("\(Int(sensitivity * 100))%", size: 10, color: Ink.blue, weight: .medium)
                readout.widthAnchor.constraint(equalToConstant: 38).isActive = true
                sensitivityLabel = readout
                tail = horizontal([slider, readout], spacing: 8)
            } else {
                tail = label(value, size: 10, color: value == "ACTIVE" ? Ink.blue : Ink.muted, weight: .medium)
            }
            let line = horizontal([copy, spacer(), tail], spacing: 16)
            add(line, to: tile, constraints: [line.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 15), line.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -15), line.centerYAnchor.constraint(equalTo: tile.centerYAnchor)])
            add(tile, to: content, constraints: [tile.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), tile.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28), tile.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 15), tile.heightAnchor.constraint(equalToConstant: 58)])
            previous = tile
        }
        let note = label(page == "Profiles" ? "Profile switching is still a visual prototype." : "Public macOS APIs expose pointer motion, not raw trackpad edge contacts.", size: 10, color: Ink.muted)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28), note.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 15)])
    }

    private func clearContent() {
        for view in content.subviews { view.removeFromSuperview() }
        edgeButtons.removeAll()
    }

    private func card() -> NSView {
        let view = NSView(); view.wantsLayer = true; view.layer?.backgroundColor = Ink.panel.cgColor; view.layer?.cornerRadius = 10
        return view
    }

    private func label(_ text: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: text); field.font = .systemFont(ofSize: size, weight: weight); field.textColor = color
        field.lineBreakMode = .byTruncatingTail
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
        let menuBar = NSMenu()
        let appMenuItem = NSMenuItem(title: "EdgePilot", action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: "EdgePilot")
        appMenu.addItem(withTitle: "Quit EdgePilot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        menuBar.addItem(appMenuItem)
        application.mainMenu = menuBar

        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}
