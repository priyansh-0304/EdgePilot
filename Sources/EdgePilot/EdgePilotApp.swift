import AppKit
import CoreGraphics
import Darwin
import QuartzCore
import ServiceManagement
import UniformTypeIdentifiers

private enum Ink {
    static let background = NSColor(calibratedRed: 0.025, green: 0.03, blue: 0.04, alpha: 1)
    static let sidebar = NSColor(calibratedRed: 0.045, green: 0.052, blue: 0.07, alpha: 1)
    static let panel = NSColor(calibratedRed: 0.075, green: 0.085, blue: 0.11, alpha: 1)
    static let raised = NSColor(calibratedRed: 0.12, green: 0.135, blue: 0.17, alpha: 1)
    static let muted = NSColor(calibratedRed: 0.57, green: 0.62, blue: 0.69, alpha: 1)
    static let blue = NSColor(calibratedRed: 0.20, green: 0.48, blue: 1.0, alpha: 1)
    static let white = NSColor(calibratedWhite: 0.94, alpha: 1)
}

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

        let ink = NSColor(calibratedWhite: 0.12, alpha: 1)

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)
        icon.contentTintColor = Ink.blue
        icon.imageScaling = .scaleProportionallyDown

        let value = NSTextField(labelWithString: "0%")
        value.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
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
        self.horizontal = horizontal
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
        root.layer?.backgroundColor = NSColor(calibratedWhite: 0.99, alpha: 0.97).cgColor
        root.layer?.cornerRadius = 14
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor(calibratedWhite: 0, alpha: 0.10).cgColor
        panel.contentView = root

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4.5
        dot.layer?.backgroundColor = Ink.blue.cgColor
        dot.widthAnchor.constraint(equalToConstant: 9).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 9).isActive = true

        let text = NSTextField(labelWithString: "EdgePilot: Off")
        text.font = .systemFont(ofSize: 15, weight: .semibold)
        text.textColor = NSColor(calibratedWhite: 0.12, alpha: 1)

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

private struct AppProfile: Codable {
    var bundleIdentifier: String
    var applicationName: String
    var edgeAssignments: [String: String]
    var cornerAssignments: [String: String]
    var sensitivity: Double
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var statusItem: NSStatusItem?
    private var inputMenuItem: NSMenuItem?
    private var profileMenuItem: NSMenuItem?
    private var selectedEdge: Edge = .right
    private var selectedPage = "Edges"
    private var assignments: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
    private var cornerAssignments: [TrackpadCorner: CornerAction] = [
        .northWest: .showDesktop, .northEast: .calculator, .southWest: .volume, .southEast: .off
    ]
    private var cornerIcons: [TrackpadCorner: NSImageView] = [:]
    private var cornerPickers: [TrackpadCorner: NSPopUpButton] = [:]
    private var edgeButtons: [Edge: NSButton] = [:]
    private var actionPickers: [Edge: NSPopUpButton] = [:]
    private var previewSlider: NSSlider!
    private var previewIcon: NSImageView!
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
    private var accessibilityStatus: NSTextField?
    private var inputMonitoringStatus: NSTextField?
    private var launchAtLoginToggle: NSButton?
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
    private var profileList: NSStackView?
    private let profilesStorageKey = "edgePilotAppProfiles"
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
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgeAssignments")
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgePilotCornerActions")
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
        if let data = UserDefaults.standard.data(forKey: profilesStorageKey),
           let savedProfiles = try? JSONDecoder().decode([String: AppProfile].self, from: data) {
            appProfiles = savedProfiles
        }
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
            DispatchQueue.main.async { self?.runCornerAction(corner) }
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Log.lifecycle("Main window shown")
        Log.lifecycle("Media keys available: \(MediaActions.canPostKeys), cursor guard available: \(CursorGuard.available)")
        if !UserDefaults.standard.bool(forKey: "edgePilotDidWelcome") {
            UserDefaults.standard.set(true, forKey: "edgePilotDidWelcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                let alert = NSAlert()
                alert.messageText = "Welcome to EdgePilot"
                alert.informativeText = """
                Swipe along a trackpad edge to adjust what it controls. Double-tap a corner for a quick action.

                Turn input on with \(self.hotkey.shortcut.display) in the sidebar. Grant Accessibility on the Gestures page for media keys and pointer freeze.
                """
                alert.addButton(withTitle: "Open Gestures")
                alert.addButton(withTitle: "Start")
                if alert.runModal() == .alertFirstButtonReturn {
                    self.openPage("Gestures")
                }
            }
        }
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
        for (name, icon) in [("Edges", "rectangle.split.2x2"), ("Corners", "square.grid.2x2"), ("Gestures", "hand.draw"), ("Apps", "square.stack.3d.up")] {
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
        let buttonRow = horizontal([shortcutButton], spacing: 10)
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

        let appSelector = makeAppSelectionCard()
        add(appSelector, to: content, constraints: [
            appSelector.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appSelector.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appSelector.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            appSelector.heightAnchor.constraint(equalToConstant: 50)
        ])

        let map = makeTrackpadMap()
        let editor = makeAssignmentPanel()
        let top = horizontal([map, editor], spacing: 18)
        add(top, to: content, constraints: [top.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), top.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), top.topAnchor.constraint(equalTo: appSelector.bottomAnchor, constant: 14), top.heightAnchor.constraint(equalToConstant: 236)])
        map.widthAnchor.constraint(equalTo: top.widthAnchor, multiplier: 0.53).isActive = true

        let preview = makePreviewPanel()
        add(preview, to: content, constraints: [preview.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), preview.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), preview.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 20), preview.heightAnchor.constraint(equalToConstant: 112)])

        let toggles = makeToggleRow()
        add(toggles, to: content, constraints: [toggles.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34), toggles.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34), toggles.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 18), toggles.heightAnchor.constraint(equalToConstant: 68)])
    }

    private func showCornersPage() {
        clearContent()
        let title = label("Corner taps", size: 21, color: Ink.white, weight: .semibold)
        let subtitle = label("Double-tap a trackpad corner to run its action.", size: 11, color: Ink.muted)
        let headerText = vertical([title, subtitle], spacing: 4)
        let header = horizontal([headerText, spacer()], spacing: 12)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 38)
        ])

        let appSelector = makeAppSelectionCard()
        add(appSelector, to: content, constraints: [
            appSelector.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            appSelector.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            appSelector.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            appSelector.heightAnchor.constraint(equalToConstant: 50)
        ])

        let map = makeCornerMap()
        let editor = makeCornerEditor()
        let top = horizontal([map, editor], spacing: 18)
        add(top, to: content, constraints: [
            top.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            top.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            top.topAnchor.constraint(equalTo: appSelector.bottomAnchor, constant: 14),
            top.heightAnchor.constraint(equalToConstant: 300)
        ])
        map.widthAnchor.constraint(equalTo: top.widthAnchor, multiplier: 0.53).isActive = true

        let note = label("Corners are separate from edges. Only a double-tap inside the outer corner region fires; swipes along an edge still use the Edges page.", size: 10, color: Ink.muted)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -34),
            note.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 18)
        ])
        refreshCornerIcons()
    }

    private func makeCornerMap() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 12
        let cap = label("TRACKPAD CORNERS", size: 8, color: Ink.muted, weight: .semibold)
        let foot = label("Double-tap a corner", size: 9, color: Ink.muted)
        add(cap, to: panel, constraints: [cap.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14), cap.topAnchor.constraint(equalTo: panel.topAnchor, constant: 13)])
        add(foot, to: panel, constraints: [foot.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14), foot.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12)])

        let surface = NSView(); surface.wantsLayer = true; surface.layer?.backgroundColor = Ink.background.cgColor; surface.layer?.cornerRadius = 10
        surface.layer?.borderWidth = 1; surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.1).cgColor
        add(surface, to: panel, constraints: [
            surface.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 47),
            surface.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -47),
            surface.topAnchor.constraint(equalTo: panel.topAnchor, constant: 33),
            surface.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -32)
        ])

        let center = vertical([
            symbol("hand.tap.fill", color: Ink.muted, size: 20),
            label("DOUBLE-TAP", size: 8, color: Ink.muted, weight: .medium)
        ], spacing: 8)
        center.alignment = .centerX
        add(center, to: surface, constraints: [center.centerXAnchor.constraint(equalTo: surface.centerXAnchor), center.centerYAnchor.constraint(equalTo: surface.centerYAnchor)])

        cornerIcons.removeAll()
        for corner in TrackpadCorner.allCases {
            let symbolName = (cornerAssignments[corner] ?? .off).symbol
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: corner.rawValue) ?? NSImage()
            let icon = NSImageView(image: image)
            icon.contentTintColor = Ink.blue
            icon.imageScaling = .scaleProportionallyDown
            icon.wantsLayer = true
            icon.layer?.backgroundColor = Ink.blue.withAlphaComponent(0.15).cgColor
            icon.layer?.cornerRadius = 9
            icon.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.widthAnchor.constraint(equalToConstant: 38),
                icon.heightAnchor.constraint(equalToConstant: 38)
            ])
            switch corner {
            case .northWest:
                NSLayoutConstraint.activate([icon.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 10), icon.topAnchor.constraint(equalTo: surface.topAnchor, constant: 10)])
            case .northEast:
                NSLayoutConstraint.activate([icon.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -10), icon.topAnchor.constraint(equalTo: surface.topAnchor, constant: 10)])
            case .southWest:
                NSLayoutConstraint.activate([icon.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 10), icon.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -10)])
            case .southEast:
                NSLayoutConstraint.activate([icon.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -10), icon.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -10)])
            }
            cornerIcons[corner] = icon
        }
        return panel
    }

    private func makeCornerEditor() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 12
        let eyebrow = label("CORNER ACTIONS", size: 8, color: Ink.muted, weight: .semibold)
        let hint = label("Double-tap to run", size: 9, color: Ink.muted)
        add(eyebrow, to: panel, constraints: [eyebrow.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16), eyebrow.topAnchor.constraint(equalTo: panel.topAnchor, constant: 15)])
        add(hint, to: panel, constraints: [hint.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16), hint.centerYAnchor.constraint(equalTo: eyebrow.centerYAnchor)])

        cornerPickers.removeAll()
        var previous: NSView = eyebrow
        for corner in TrackpadCorner.allCases {
            let row = NSView()

            let icon = symbol(corner.symbol, color: Ink.blue, size: 11)
            icon.imageAlignment = .alignCenter
            icon.wantsLayer = true
            icon.layer?.backgroundColor = Ink.blue.withAlphaComponent(0.15).cgColor
            icon.layer?.cornerRadius = 6

            let name = label(corner.rawValue, size: 11, color: Ink.white, weight: .medium)

            let picker = NSPopUpButton(frame: .zero, pullsDown: false)
            picker.addItems(withTitles: CornerAction.allCases.map(\.rawValue))
            picker.selectItem(withTitle: (cornerAssignments[corner] ?? .off).rawValue)
            picker.font = .systemFont(ofSize: 10)
            picker.controlSize = .small
            picker.tag = TrackpadCorner.allCases.firstIndex(of: corner) ?? 0
            picker.target = self
            picker.action = #selector(changeCornerAction(_:))
            picker.widthAnchor.constraint(equalToConstant: 146).isActive = true

            let line = horizontal([icon, name, spacer(), picker], spacing: 9)
            add(line, to: row, constraints: [
                line.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                line.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                line.centerYAnchor.constraint(equalTo: row.centerYAnchor)
            ])
            add(row, to: panel, constraints: [
                row.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
                row.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
                row.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 13),
                row.heightAnchor.constraint(equalToConstant: 32)
            ])
            previous = row
            cornerPickers[corner] = picker
        }
        return panel
    }

    @objc private func changeCornerAction(_ sender: NSPopUpButton) {
        let corners = TrackpadCorner.allCases
        guard corners.indices.contains(sender.tag),
              let action = CornerAction(rawValue: sender.titleOfSelectedItem ?? "") else { return }
        let corner = corners[sender.tag]
        cornerAssignments[corner] = action
        persistCurrentSettings()
        refreshCornerIcons()
    }

    private func refreshCornerIcons() {
        for (corner, icon) in cornerIcons {
            let action = cornerAssignments[corner] ?? .off
            icon.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.rawValue)
        }
    }

    private func persistCurrentSettings() {
        let edgeValues = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) })
        let cornerValues = Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) })
        if let bundleIdentifier = activeProfileBundleIdentifier,
           var profile = appProfiles[bundleIdentifier] {
            profile.edgeAssignments = edgeValues
            profile.cornerAssignments = cornerValues
            profile.sensitivity = sensitivity
            appProfiles[bundleIdentifier] = profile
            persistProfiles()
        } else {
            UserDefaults.standard.set(edgeValues, forKey: "edgeAssignments")
            UserDefaults.standard.set(cornerValues, forKey: "edgePilotCornerActions")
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
        case "Edges": showEdgesPage()
        case "Corners": showCornersPage()
        case "Gestures": showSimplePage("Gestures")
        case "Apps": showProfilesPage()
        default: break
        }
    }

    private func makeAppSelectionCard() -> NSView {
        let panel = card()
        let title = label("EDITING APP", size: 9, color: Ink.muted, weight: .semibold)
        let picker = NSPopUpButton(frame: .zero, pullsDown: false)
        picker.addItem(withTitle: "Default app controls")
        picker.lastItem?.representedObject = ""
        for profile in appProfiles.values.sorted(by: { $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName) == .orderedAscending }) {
            picker.addItem(withTitle: profile.applicationName)
            picker.lastItem?.representedObject = profile.bundleIdentifier
        }
        let selectedIdentifier = activeProfileBundleIdentifier ?? ""
        if let index = picker.itemArray.firstIndex(where: { ($0.representedObject as? String) == selectedIdentifier }) {
            picker.selectItem(at: index)
        }
        picker.font = .systemFont(ofSize: 10)
        picker.controlSize = .small
        picker.widthAnchor.constraint(equalToConstant: 240).isActive = true
        picker.target = self
        picker.action = #selector(selectAppControls(_:))
        let row = horizontal([title, spacer(), picker], spacing: 12)
        add(row, to: panel, constraints: [
            row.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: panel.centerYAnchor)
        ])
        return panel
    }

    @objc private func selectAppControls(_ sender: NSPopUpButton) {
        guard let identifier = sender.selectedItem?.representedObject as? String else { return }
        if identifier.isEmpty {
            activeProfileBundleIdentifier = nil
            loadDefaultSettings()
            Log.lifecycle("Selected default app controls")
        } else if let profile = appProfiles[identifier] {
            activeProfileBundleIdentifier = identifier
            assignments = Self.edgeActions(from: profile.edgeAssignments)
            cornerAssignments = Self.cornerActions(from: profile.cornerAssignments)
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

    private func runCornerAction(_ corner: TrackpadCorner) {
        guard let action = cornerAssignments[corner] else { return }
        switch action {
        case .showDesktop:
            inputStatus.stringValue = postShowDesktopShortcut() ? "Show Desktop" : "Could not trigger Show Desktop"
        case .calculator:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calculator.app"))
            inputStatus.stringValue = "Calculator"
        case .missionControl:
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"),
                configuration: NSWorkspace.OpenConfiguration())
            inputStatus.stringValue = "Mission Control"
        case .appExpose:
            inputStatus.stringValue = postApplicationWindows() ? "App Exposé" : "Allow Accessibility for App Exposé"
        case .lockScreen:
            lockScreen()
            inputStatus.stringValue = "Locked"
        case .screenshot:
            inputStatus.stringValue = takeScreenshot() ? "Screenshot saved" : "Could not take screenshot"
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

    /// Control-Down shows the front app's windows.
    private func postApplicationWindows() -> Bool {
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

    private func takeScreenshot() -> Bool {
        if AXIsProcessTrusted(),
           let down = CGEvent(keyboardEventSource: nil, virtualKey: 20, keyDown: true),
           let up = CGEvent(keyboardEventSource: nil, virtualKey: 20, keyDown: false) {
            down.flags = [.maskCommand, .maskShift]
            up.flags = [.maskCommand, .maskShift]
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            return true
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x"]
        do {
            try process.run()
            return true
        } catch {
            Log.failure("Screenshot failed: \(error.localizedDescription)")
            return false
        }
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
        if assignments[selectedEdge] == .volume { return selectedEdge }
        return Edge.allCases.first(where: { assignments[$0] == .volume }) ?? selectedEdge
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
        if let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW),
           let symbol = dlsym(handle, "CoreDockSendNotification") {
            typealias SendDockNotification = @convention(c) (CFString, Int32) -> Int32
            let sendNotification = unsafeBitCast(symbol, to: SendDockNotification.self)
            let result = sendNotification("com.apple.showdesktop.awake" as CFString, 0)
            Log.input("Show Desktop sent to Dock, result: \(result)")
            return result == 0
        }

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

    private func makeTrackpadMap() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 12
        let cap = label("TRACKPAD MAP", size: 8, color: Ink.muted, weight: .semibold)
        let foot = label("Assignments apply instantly", size: 9, color: Ink.muted)
        add(cap, to: panel, constraints: [cap.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14), cap.topAnchor.constraint(equalTo: panel.topAnchor, constant: 13)])
        add(foot, to: panel, constraints: [foot.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14), foot.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12)])

        let surface = NSView(); surface.wantsLayer = true; surface.layer?.backgroundColor = Ink.background.cgColor; surface.layer?.cornerRadius = 10
        surface.layer?.borderWidth = 1; surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.1).cgColor
        add(surface, to: panel, constraints: [surface.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 47), surface.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -47), surface.topAnchor.constraint(equalTo: panel.topAnchor, constant: 33), surface.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -32)])
        let center = symbol("hand.point.up.left.fill", color: Ink.muted, size: 18)
        add(center, to: surface, constraints: [center.centerXAnchor.constraint(equalTo: surface.centerXAnchor), center.centerYAnchor.constraint(equalTo: surface.centerYAnchor)])

        for edge in Edge.allCases {
            let button = NSButton(title: "", target: self, action: #selector(selectEdge(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(edge.rawValue)
            button.image = NSImage(systemSymbolName: assignments[edge]?.symbol ?? "minus", accessibilityDescription: edge.rawValue)
            button.title = assignments[edge]?.shortLabel ?? "Off"
            button.font = .systemFont(ofSize: 10, weight: .medium)
            button.imagePosition = .imageLeading; button.alignment = .center
            button.isBordered = false; button.wantsLayer = true; button.layer?.cornerRadius = 6
            button.contentTintColor = edge == selectedEdge ? .white : Ink.muted
            edgeButtons[edge] = button; surface.addSubview(button); button.translatesAutoresizingMaskIntoConstraints = false
            switch edge {
            case .top:
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 7), button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -7), button.topAnchor.constraint(equalTo: surface.topAnchor, constant: 7), button.heightAnchor.constraint(equalToConstant: 27)])
            case .bottom:
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 7), button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -7), button.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -7), button.heightAnchor.constraint(equalToConstant: 27)])
            case .left:
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 7), button.centerYAnchor.constraint(equalTo: surface.centerYAnchor), button.widthAnchor.constraint(equalToConstant: 96), button.heightAnchor.constraint(equalToConstant: 27)])
            case .right:
                NSLayoutConstraint.activate([button.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -7), button.centerYAnchor.constraint(equalTo: surface.centerYAnchor), button.widthAnchor.constraint(equalToConstant: 96), button.heightAnchor.constraint(equalToConstant: 27)])
            }
        }
        updateEdgeHighlight()
        return panel
    }

    private func makeAssignmentPanel() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 12
        let eyebrow = label("EDGE ACTIONS", size: 8, color: Ink.muted, weight: .semibold)
        let hint = label("Any action on any edge", size: 9, color: Ink.muted)
        add(eyebrow, to: panel, constraints: [eyebrow.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16), eyebrow.topAnchor.constraint(equalTo: panel.topAnchor, constant: 15)])
        add(hint, to: panel, constraints: [hint.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16), hint.centerYAnchor.constraint(equalTo: eyebrow.centerYAnchor)])

        actionPickers.removeAll()
        var previous: NSView = eyebrow
        for edge in Edge.allCases {
            let row = NSView()

            let icon = symbol(edge.symbol, color: Ink.blue, size: 11)
            icon.imageAlignment = .alignCenter
            icon.wantsLayer = true
            icon.layer?.backgroundColor = Ink.blue.withAlphaComponent(0.15).cgColor
            icon.layer?.cornerRadius = 6

            let name = label(edge.rawValue, size: 11, color: Ink.white, weight: .medium)

            let picker = NSPopUpButton(frame: .zero, pullsDown: false)
            picker.addItems(withTitles: EdgeAction.allCases.map(\.rawValue))
            picker.selectItem(withTitle: (assignments[edge] ?? .off).rawValue)
            picker.font = .systemFont(ofSize: 10)
            picker.controlSize = .small
            picker.tag = Edge.allCases.firstIndex(of: edge) ?? 0
            picker.target = self
            picker.action = #selector(changeAction(_:))
            picker.widthAnchor.constraint(equalToConstant: 146).isActive = true

            let line = horizontal([icon, name, spacer(), picker], spacing: 9)
            add(line, to: row, constraints: [
                line.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                line.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                line.centerYAnchor.constraint(equalTo: row.centerYAnchor)
            ])
            add(row, to: panel, constraints: [
                row.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
                row.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
                row.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 9),
                row.heightAnchor.constraint(equalToConstant: 32)
            ])
            previous = row
            actionPickers[edge] = picker
        }
        return panel
    }

    private func makePreviewPanel() -> NSView {
        let panel = card(); panel.layer?.cornerRadius = 11
        let heading = horizontal([symbol("waveform.path", color: Ink.blue, size: 12), label("Gesture preview", size: 12, color: Ink.white, weight: .semibold), spacer(), label("READY", size: 8, color: Ink.muted, weight: .bold)])
        let icon = symbol(assignments[selectedEdge]?.symbol ?? "minus", color: Ink.blue, size: 13)
        previewIcon = icon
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
        updateEdgeHighlight()
    }

    private func updateEdgeHighlight() {
        for (key, button) in edgeButtons {
            button.contentTintColor = key == selectedEdge ? .white : Ink.muted
            button.layer?.backgroundColor = key == selectedEdge ? Ink.blue.cgColor : Ink.raised.cgColor
        }
    }

    @objc private func changeAction(_ sender: NSPopUpButton) {
        let edges = Edge.allCases
        guard edges.indices.contains(sender.tag),
              let action = EdgeAction(rawValue: sender.titleOfSelectedItem ?? "") else { return }
        let edge = edges[sender.tag]
        assignments[edge] = action
        persistCurrentSettings()
        refreshEdgeButtons()
        if edge == selectedEdge {
            previewIcon?.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.rawValue)
        }
    }

    private func refreshEdgeButtons() {
        for (edge, button) in edgeButtons {
            let action = assignments[edge] ?? .off
            button.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.rawValue)
            button.title = action.shortLabel
        }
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

    @objc private func toggleTypingGuard(_ sender: NSButton) {
        typingGuardEnabled = sender.state == .on
        updateInputStatus()
    }

    @objc private func openAccessibilitySettings() {
        MediaActions.requestAccess()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSButton) {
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
            // Top-edge swipes run opposite to the other edges so a rightward
            // swipe raises the keyboard light.
            let level = min(1, max(0, currentKeyboard + scaled))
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
                    reportFailure("Allow Accessibility for media keys",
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
        selectedPage = page
        for (name, button) in navButtons {
            button.contentTintColor = name == page ? Ink.white : Ink.muted
            button.layer?.backgroundColor = name == page ? Ink.raised.cgColor : NSColor.clear.cgColor
        }
        if page == "Edges" {
            showEdgesPage()
        } else if page == "Corners" {
            showCornersPage()
        } else if page == "Apps" {
            showProfilesPage()
        } else {
            showSimplePage(page)
        }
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

    private func showProfilesPage() {
        clearContent()
        let title = label("Apps", size: 21, color: Ink.white, weight: .semibold)
        let subtitle = label("Use different edge and corner actions in different apps.", size: 11, color: Ink.muted)
        let header = vertical([title, subtitle], spacing: 4)
        add(header, to: content, constraints: [
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 35)
        ])

        let addCard = card()
        let addTitle = label("Add app controls", size: 12, color: Ink.white, weight: .semibold)
        let addNote = label("Choose an app from /Applications. New app controls copy the current settings.", size: 10, color: Ink.muted)
        let copy = vertical([addTitle, addNote], spacing: 4)
        let chooseButton = NSButton(title: "Choose app…", target: self, action: #selector(chooseAppProfile))
        chooseButton.bezelStyle = .rounded
        chooseButton.controlSize = .small
        let addLine = horizontal([copy, spacer(), chooseButton], spacing: 16)
        add(addLine, to: addCard, constraints: [
            addLine.leadingAnchor.constraint(equalTo: addCard.leadingAnchor, constant: 15),
            addLine.trailingAnchor.constraint(equalTo: addCard.trailingAnchor, constant: -15),
            addLine.centerYAnchor.constraint(equalTo: addCard.centerYAnchor)
        ])
        let appSelector = makeAppSelectionCard()
        add(appSelector, to: content, constraints: [
            appSelector.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            appSelector.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            appSelector.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
            appSelector.heightAnchor.constraint(equalToConstant: 50)
        ])

        add(addCard, to: content, constraints: [
            addCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            addCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            addCard.topAnchor.constraint(equalTo: appSelector.bottomAnchor, constant: 12),
            addCard.heightAnchor.constraint(equalToConstant: 68)
        ])

        let listTitle = label("SAVED APP CONTROLS", size: 9, color: Ink.muted, weight: .semibold)
        add(listTitle, to: content, constraints: [
            listTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 29),
            listTitle.topAnchor.constraint(equalTo: addCard.bottomAnchor, constant: 16)
        ])
        profileList = vertical([], spacing: 8)
        if appProfiles.isEmpty {
            profileList?.addArrangedSubview(label("No app profiles yet.", size: 11, color: Ink.muted))
        } else {
            for profile in appProfiles.values.sorted(by: { $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName) == .orderedAscending }) {
                let row = card()
                let name = label(profile.applicationName, size: 11, color: Ink.white, weight: .medium)
                let identifier = label(profile.bundleIdentifier, size: 9, color: Ink.muted)
                let details = vertical([name, identifier], spacing: 3)
                let isActive = activeProfileBundleIdentifier == profile.bundleIdentifier
                let activeLabel = label(isActive ? "EDITING NOW" : "AUTO-SWITCH", size: 8, color: Ink.blue, weight: .semibold)
                activeLabel.toolTip = isActive ? "These app controls are loaded in EdgePilot." : "These controls load when this app becomes active."
                let removeButton = NSButton(title: "Remove", target: self, action: #selector(removeAppProfile(_:)))
                removeButton.identifier = NSUserInterfaceItemIdentifier(profile.bundleIdentifier)
                removeButton.bezelStyle = .rounded
                removeButton.controlSize = .small
                let rowLine = horizontal([details, spacer(), activeLabel, removeButton], spacing: 12)
                add(rowLine, to: row, constraints: [
                    rowLine.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
                    rowLine.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
                    rowLine.centerYAnchor.constraint(equalTo: row.centerYAnchor)
                ])
                row.heightAnchor.constraint(equalToConstant: 62).isActive = true
                profileList?.addArrangedSubview(row)
            }
        }
        add(profileList!, to: content, constraints: [
            profileList!.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            profileList!.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            profileList!.topAnchor.constraint(equalTo: listTitle.bottomAnchor, constant: 11)
        ])
        let footer = label("App controls switch when their app becomes active. Edit them from Edges and Corners while EdgePilot is in front.", size: 9, color: Ink.muted)
        footer.maximumNumberOfLines = 2
        add(footer, to: content, constraints: [
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 29),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -29),
            footer.topAnchor.constraint(equalTo: profileList!.bottomAnchor, constant: 14)
        ])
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
            sensitivity: sensitivity
        )
        persistProfiles()
        activeProfileBundleIdentifier = bundleIdentifier
        showProfilesPage()
        Log.lifecycle("Created app profile \(applicationName) (\(bundleIdentifier))")
    }

    @objc private func removeAppProfile(_ sender: NSButton) {
        guard let bundleIdentifier = sender.identifier?.rawValue,
              let removedProfile = appProfiles.removeValue(forKey: bundleIdentifier) else { return }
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
        if page == "Gestures" {
            let permissions = card()
            let heading = label("Permissions", size: 10, color: Ink.muted, weight: .semibold)
            add(heading, to: permissions, constraints: [
                heading.leadingAnchor.constraint(equalTo: permissions.leadingAnchor, constant: 15),
                heading.topAnchor.constraint(equalTo: permissions.topAnchor, constant: 11)
            ])

            let accessibilityTitle = label("Accessibility", size: 11, color: Ink.white, weight: .medium)
            accessibilityStatus = label("", size: 9, color: Ink.muted)
            let accessibilityCopy = vertical([accessibilityTitle, accessibilityStatus!], spacing: 3)
            accessibilityButton = NSButton(title: "Open Settings", target: self, action: #selector(openAccessibilitySettings))
            accessibilityButton.isBordered = false
            accessibilityButton.font = .systemFont(ofSize: 10, weight: .semibold)
            accessibilityButton.contentTintColor = Ink.blue
            let accessibilityRow = horizontal([accessibilityCopy, spacer(), accessibilityButton], spacing: 12)
            add(accessibilityRow, to: permissions, constraints: [
                accessibilityRow.leadingAnchor.constraint(equalTo: permissions.leadingAnchor, constant: 15),
                accessibilityRow.trailingAnchor.constraint(equalTo: permissions.trailingAnchor, constant: -15),
                accessibilityRow.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
                accessibilityRow.heightAnchor.constraint(equalToConstant: 32)
            ])

            let inputTitle = label("Input Monitoring", size: 11, color: Ink.white, weight: .medium)
            inputMonitoringStatus = label("", size: 9, color: Ink.muted)
            let inputCopy = vertical([inputTitle, inputMonitoringStatus!], spacing: 3)
            inputSettingsButton = NSButton(title: "Open Settings", target: self, action: #selector(openInputMonitoringSettings))
            inputSettingsButton.isBordered = false
            inputSettingsButton.font = .systemFont(ofSize: 10, weight: .semibold)
            inputSettingsButton.contentTintColor = Ink.blue
            let inputRow = horizontal([inputCopy, spacer(), inputSettingsButton], spacing: 12)
            add(inputRow, to: permissions, constraints: [
                inputRow.leadingAnchor.constraint(equalTo: permissions.leadingAnchor, constant: 15),
                inputRow.trailingAnchor.constraint(equalTo: permissions.trailingAnchor, constant: -15),
                inputRow.topAnchor.constraint(equalTo: accessibilityRow.bottomAnchor, constant: 3),
                inputRow.heightAnchor.constraint(equalToConstant: 32)
            ])
            add(permissions, to: content, constraints: [
                permissions.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
                permissions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
                permissions.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 13),
                permissions.heightAnchor.constraint(equalToConstant: 105)
            ])
            previous = permissions
            updateInputStatus()

            let general = card()
            let generalHeading = label("General", size: 10, color: Ink.muted, weight: .semibold)
            add(generalHeading, to: general, constraints: [
                generalHeading.leadingAnchor.constraint(equalTo: general.leadingAnchor, constant: 15),
                generalHeading.topAnchor.constraint(equalTo: general.topAnchor, constant: 11)
            ])
            let loginTitle = label("Launch at login", size: 11, color: Ink.white, weight: .medium)
            let loginDetail = label("Start EdgePilot when you sign in", size: 9, color: Ink.muted)
            let loginCopy = vertical([loginTitle, loginDetail], spacing: 3)
            let loginToggle = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleLaunchAtLogin(_:)))
            loginToggle.state = SMAppService.mainApp.status == .enabled ? .on : .off
            launchAtLoginToggle = loginToggle
            let loginRow = horizontal([loginCopy, spacer(), loginToggle], spacing: 12)
            add(loginRow, to: general, constraints: [
                loginRow.leadingAnchor.constraint(equalTo: general.leadingAnchor, constant: 15),
                loginRow.trailingAnchor.constraint(equalTo: general.trailingAnchor, constant: -15),
                loginRow.topAnchor.constraint(equalTo: generalHeading.bottomAnchor, constant: 8),
                loginRow.heightAnchor.constraint(equalToConstant: 32)
            ])
            add(general, to: content, constraints: [
                general.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
                general.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
                general.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 13),
                general.heightAnchor.constraint(equalToConstant: 82)
            ])
            previous = general
        } else {
            accessibilityStatus = nil
            inputMonitoringStatus = nil
        }
        let note = label("Public macOS APIs expose pointer motion, not raw trackpad edge contacts.", size: 10, color: Ink.muted)
        note.maximumNumberOfLines = 2
        add(note, to: content, constraints: [note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28), note.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: 15)])
    }

    private func clearContent() {
        for view in content.subviews { view.removeFromSuperview() }
        edgeButtons.removeAll()
        actionPickers.removeAll()
        cornerIcons.removeAll()
        cornerPickers.removeAll()
        profileList = nil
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
