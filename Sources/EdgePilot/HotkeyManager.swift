import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// A global toggle shortcut. Either a key combination registered with Carbon
/// or a double-tap of one modifier key. Both are stored in UserDefaults.
struct Shortcut: Equatable {
    enum Kind: Equatable {
        case doubleModifier(NSEvent.ModifierFlags)
        case combo(keyCode: UInt32, modifiers: UInt32)
    }

    var kind: Kind
    var display: String

    /// Plain-language form for labels: "double-tap ⌘" reads better than "⌘⌘".
    var hint: String {
        switch kind {
        case .doubleModifier(let flag):
            return "double-tap \(Self.symbol(for: flag))"
        case .combo:
            return "press \(display)"
        }
    }

    static let doubleCommand = Shortcut(kind: .doubleModifier(.command), display: "⌘⌘")

    private static let storageKey = "edgePilotShortcut"

    static func load() -> Shortcut {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let parsed = parse(raw) else { return .doubleCommand }
        return parsed
    }

    func save() {
        UserDefaults.standard.set(encoded, forKey: Self.storageKey)
    }

    private var encoded: String {
        switch kind {
        case .doubleModifier(let flag):
            return "double:\(Self.name(for: flag))"
        case .combo(let keyCode, let modifiers):
            return "combo:\(keyCode):\(modifiers):\(display)"
        }
    }

    private static func parse(_ raw: String) -> Shortcut? {
        let parts = raw.split(separator: ":", maxSplits: 3).map(String.init)
        if parts.count == 2, parts[0] == "double", let flag = flag(named: parts[1]) {
            let symbol = self.symbol(for: flag)
            return Shortcut(kind: .doubleModifier(flag), display: symbol + symbol)
        }
        if parts.count == 4, parts[0] == "combo",
           let keyCode = UInt32(parts[1]), let modifiers = UInt32(parts[2]) {
            return Shortcut(kind: .combo(keyCode: keyCode, modifiers: modifiers), display: parts[3])
        }
        return nil
    }

    private static func name(for flag: NSEvent.ModifierFlags) -> String {
        switch flag {
        case .command: "command"
        case .option: "option"
        case .control: "control"
        case .shift: "shift"
        default: "command"
        }
    }

    private static func flag(named name: String) -> NSEvent.ModifierFlags? {
        switch name {
        case "command": .command
        case "option": .option
        case "control": .control
        case "shift": .shift
        default: nil
        }
    }

    static func symbol(for flag: NSEvent.ModifierFlags) -> String {
        switch flag {
        case .command: "⌘"
        case .option: "⌥"
        case .control: "⌃"
        case .shift: "⇧"
        default: ""
        }
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        return modifiers
    }

    /// macOS stores its own global shortcuts in this domain. Carbon cannot see
    /// them, so check them separately before registering a combination.
    static func usedBySystem(keyCode: UInt32, modifiers: UInt32) -> Bool {
        guard let keys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys") as? [String: Any] else { return false }
        let flags = eventFlags(fromCarbon: modifiers)
        for entry in keys.values {
            guard let entry = entry as? [String: Any],
                  (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String: Any],
                  let parameters = value["parameters"] as? [NSNumber],
                  parameters.count >= 3 else { continue }
            if parameters[1].uint32Value == keyCode,
               parameters[2].uintValue == flags {
                return true
            }
        }
        return false
    }

    private static func eventFlags(fromCarbon modifiers: UInt32) -> UInt {
        var flags: UInt = 0
        if modifiers & UInt32(cmdKey) != 0 { flags |= NSEvent.ModifierFlags.command.rawValue }
        if modifiers & UInt32(optionKey) != 0 { flags |= NSEvent.ModifierFlags.option.rawValue }
        if modifiers & UInt32(controlKey) != 0 { flags |= NSEvent.ModifierFlags.control.rawValue }
        if modifiers & UInt32(shiftKey) != 0 { flags |= NSEvent.ModifierFlags.shift.rawValue }
        return flags
    }

    static func comboDisplay(flags: NSEvent.ModifierFlags, key: String) -> String {
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + (key == " " ? "Space" : key.uppercased())
    }
}

/// Installs the global toggle shortcut. Key combinations use Carbon, which
/// reports a conflict when another app already owns the combination. Modifier
/// double-taps are read by polling the session modifier state, so they need no
/// Accessibility grant and cannot be registered or conflict-checked.
///
/// Unchecked Sendable: every entry point runs on the main thread. Carbon
/// handlers run on the app's main run loop, and the timer is on the main run
/// loop.
final class HotkeyManager: @unchecked Sendable {
    enum Registration: Equatable {
        case registered
        case conflict
        case failed
    }

    var onTrigger: (() -> Void)?
    private(set) var shortcut = Shortcut.load()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var previousFlags: NSEvent.ModifierFlags = []
    private var pressStart: TimeInterval = 0
    private var pressSinceKeyDown: Double = 0
    private var lastTapModifier: NSEvent.ModifierFlags?
    private var lastTapEnd: TimeInterval = 0
    private var pendingDouble = false

    private static let relevant: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    @discardableResult
    func start() -> Registration {
        install()
    }

    /// Applies a new shortcut and keeps it only when registration succeeds.
    @discardableResult
    func apply(_ new: Shortcut) -> Registration {
        let previous = shortcut
        shortcut = new
        let result = install()
        if result == .registered {
            new.save()
        } else {
            shortcut = previous
            _ = install()
        }
        return result
    }

    func stop() {
        uninstall()
    }

    private func install() -> Registration {
        uninstall()
        switch shortcut.kind {
        case .doubleModifier(let modifier):
            installDoubleTap(modifier)
            return .registered
        case .combo(let keyCode, let modifiers):
            return installCombo(keyCode: keyCode, modifiers: modifiers)
        }
    }

    private func installCombo(keyCode: UInt32, modifiers: UInt32) -> Registration {
        if Shortcut.usedBySystem(keyCode: keyCode, modifiers: modifiers) {
            return .conflict
        }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        var handler: EventHandlerRef?
        let installStatus = InstallEventHandler(GetApplicationEventTarget(),
                                                hotKeyCallback,
                                                1,
                                                &eventType,
                                                Unmanaged.passUnretained(self).toOpaque(),
                                                &handler)
        guard installStatus == noErr else { return .failed }
        eventHandler = handler

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x45504C54), id: 1)
        // Exclusive registration makes macOS report an existing owner through
        // eventHotKeyExistsErr instead of silently sharing the combination.
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                         GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr else {
            if let handler { RemoveEventHandler(handler) }
            eventHandler = nil
            return status == OSStatus(eventHotKeyExistsErr) ? .conflict : .failed
        }
        hotKeyRef = ref
        return .registered
    }

    private func installDoubleTap(_ modifier: NSEvent.ModifierFlags) {
        previousFlags = []
        lastTapModifier = nil
        pendingDouble = false
        // App Nap throttles main-run-loop timers while EdgePilot is in the
        // background, so the first double-tap after an idle period can fall
        // between polls. Keep the process awake for this work; idle system
        // sleep is still allowed.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Polling for the double-tap input shortcut"
        )
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            self?.poll(modifier)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func poll(_ target: NSEvent.ModifierFlags) {
        let state = CGEventSource.flagsState(.combinedSessionState)
        let flags = NSEvent.ModifierFlags(rawValue: UInt(state.rawValue))
            .intersection(Self.relevant)
        let now = ProcessInfo.processInfo.systemUptime

        if flags == target {
            if previousFlags != target {
                pressStart = now
                pressSinceKeyDown = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                            eventType: .keyDown)
                pendingDouble = lastTapModifier == target && now - lastTapEnd <= 0.4
            }
        } else if flags.isEmpty {
            if previousFlags == target {
                let quick = now - pressStart < 0.45
                let chorded = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                      eventType: .keyDown)
                    < pressSinceKeyDown - 0.001
                if quick && !chorded {
                    if pendingDouble {
                        pendingDouble = false
                        lastTapModifier = nil
                        fire()
                    } else {
                        lastTapModifier = target
                        lastTapEnd = now
                    }
                } else {
                    pendingDouble = false
                }
            }
        } else {
            // Target held with another modifier, so this is a chord.
            pendingDouble = false
        }
        previousFlags = flags
    }

    private func uninstall() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        hotKeyRef = nil
        if let handler = eventHandler { RemoveEventHandler(handler) }
        eventHandler = nil
        timer?.invalidate()
        timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        previousFlags = []
        pressedReset()
    }

    private func pressedReset() {
        lastTapModifier = nil
        pendingDouble = false
    }

    func fire() {
        onTrigger?()
    }
}

private func hotKeyCallback(_ call: EventHandlerCallRef?, _ event: EventRef?,
                            _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let userData else { return noErr }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    manager.fire()
    return noErr
}

/// Small sheet that records a replacement shortcut. It accepts a modifier plus
/// key, or a double-tap of a single modifier. Escape cancels.
@MainActor
final class ShortcutRecorder: NSObject {
    private var panel: NSWindow?
    private var monitor: Any?
    private var completion: ((Shortcut?) -> Void)?
    private var pressedModifier: NSEvent.ModifierFlags?
    private var pressStart: TimeInterval = 0
    private var lastTapModifier: NSEvent.ModifierFlags?
    private var lastTapEnd: TimeInterval = 0

    private static let relevant: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    func begin(attachedTo parent: NSWindow, completion: @escaping (Shortcut?) -> Void) {
        self.completion = completion

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 136),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Change shortcut"
        panel.isReleasedWhenClosed = false

        let title = NSTextField(labelWithString: "Press a new shortcut")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.alignment = .center
        let hint = NSTextField(labelWithString: "Use ⌘, ⌥ or ⌃ with a key, or double-tap a modifier. Esc cancels.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        hint.maximumNumberOfLines = 2
        hint.lineBreakMode = .byWordWrapping
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.bezelStyle = .rounded

        let stack = NSStackView(views: [title, hint, cancel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -32)
        ])
        panel.contentView = content

        self.panel = panel
        parent.beginSheet(panel)
        panel.makeKey()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            MainActor.assumeIsolated {
                if self.panel?.isVisible == true { self.handle(event) }
            }
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 { finish(nil); return }
            let flags = event.modifierFlags.intersection(Self.relevant)
            guard flags.contains(.command) || flags.contains(.option) || flags.contains(.control) else {
                pressedModifier = nil
                return
            }
            let shortcut = Shortcut(
                kind: .combo(keyCode: UInt32(event.keyCode),
                             modifiers: Shortcut.carbonModifiers(flags)),
                display: Shortcut.comboDisplay(flags: flags,
                                               key: event.charactersIgnoringModifiers ?? ""))
            finish(shortcut)
            return
        }

        let flags = event.modifierFlags.intersection(Self.relevant)
        let now = ProcessInfo.processInfo.systemUptime
        if flags.rawValue.nonzeroBitCount == 1 {
            pressedModifier = flags
            pressStart = now
        } else if flags.isEmpty {
            if let pressed = pressedModifier, now - pressStart < 0.45 {
                if lastTapModifier == pressed, now - lastTapEnd <= 0.45 {
                    let symbol = Shortcut.symbol(for: pressed)
                    finish(Shortcut(kind: .doubleModifier(pressed), display: symbol + symbol))
                } else {
                    lastTapModifier = pressed
                    lastTapEnd = now
                }
            }
            pressedModifier = nil
        } else {
            pressedModifier = nil
        }
    }

    private func finish(_ shortcut: Shortcut?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let panel {
            panel.sheetParent?.endSheet(panel)
        }
        panel = nil
        let completion = self.completion
        self.completion = nil
        DispatchQueue.main.async { completion?(shortcut) }
    }

    @objc private func cancel() {
        finish(nil)
    }
}
