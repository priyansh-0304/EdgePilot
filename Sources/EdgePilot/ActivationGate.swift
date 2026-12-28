import AppKit
import CoreGraphics

/// Fn key-state lookup. `CGEventSource.keyState` reports Fn as released while
/// the lock screen is up, but the combined-session flags still carry
/// `.maskSecondaryFn` there. Outside the lock screen function-key events can
/// also leave that flag set without Fn held, so the flag is only a lock-screen
/// fallback.
enum ActivationKeyState {
    static func fnHeld(screenLocked: Bool) -> Bool {
        fnHeld(keyState: CGEventSource.keyState(.combinedSessionState, key: 63),
               flags: CGEventSource.flagsState(.combinedSessionState),
               screenLocked: screenLocked)
    }

    static func fnHeld(keyState: Bool, flags: CGEventFlags, screenLocked: Bool) -> Bool {
        keyState || (screenLocked && flags.contains(.maskSecondaryFn))
    }
}

/// How edges and corners are gated: always, while fn is held, or while a
/// chosen modifier is held. fn is chosen over Option because Option
/// already means "fire the secondary action" here; other modifiers are
/// allowed with a warning.
///
/// Owns the chosen mode, its persistence, the key-state check and the release
/// watchdog. The owner supplies the monitor mirror and the release action.
@MainActor
final class ActivationGate {
    enum Mode: String {
        case always
        case fn
        case modifier
    }

    var mode: Mode = .always
    var modifier: NSEvent.ModifierFlags?

    /// Whether practice mode is active; practice ignores the gate entirely.
    var isPracticeMode: () -> Bool = { false }
    /// Whether the lock screen is up; enables the Fn flag fallback there.
    var isScreenLocked: () -> Bool = { false }
    /// Mirrors the gate into the raw touch monitor.
    var applyToMonitor: (_ mode: Mode, _ modifier: NSEvent.ModifierFlags?, _ practice: Bool) -> Void = { _, _, _ in }
    /// Called when a held key is released while a gesture is gated.
    var onRelease: () -> Void = {}

    private var timer: Timer?
    private var wasHeld = true

    func load() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "edgePilotActivationKey") == "fn" {
            mode = .fn
        } else if defaults.string(forKey: "edgePilotActivationKey") == "modifier",
                  let modifier = Self.modifier(named: defaults.string(forKey: "edgePilotActivationModifier")) {
            mode = .modifier
            self.modifier = modifier
        } else {
            mode = .always
        }
        sync()
    }

    func persist() {
        UserDefaults.standard.set(mode.rawValue, forKey: "edgePilotActivationKey")
        if let modifier {
            UserDefaults.standard.set(Self.modifierName(modifier), forKey: "edgePilotActivationModifier")
        } else {
            UserDefaults.standard.removeObject(forKey: "edgePilotActivationModifier")
        }
        sync()
    }

    /// Keeps the contact-thread gate and the release watchdog in step with the
    /// chosen mode. Practice mode ignores the gate entirely.
    func sync() {
        let practice = isPracticeMode()
        applyToMonitor(mode, modifier, practice)
        refreshTimer(practice: practice)
    }

    private func refreshTimer(practice: Bool) {
        guard mode != .always, !practice else {
            timer?.invalidate()
            timer = nil
            wasHeld = true
            return
        }
        wasHeld = isHeld()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Releasing the key has to free the pointer even if no further contact
    /// frame arrives, so this watchdog mirrors the raw monitor's own check.
    private func poll() {
        let held = isHeld()
        if wasHeld && !held { onRelease() }
        wasHeld = held
    }

    func isHeld() -> Bool {
        switch mode {
        case .always:
            return true
        case .fn:
            return ActivationKeyState.fnHeld(screenLocked: isScreenLocked())
        case .modifier:
            guard let modifier else { return true }
            return UInt(CGEventSource.flagsState(.combinedSessionState).rawValue)
                & modifier.rawValue != 0
        }
    }

    var gateText: String? {
        switch mode {
        case .always: return nil
        case .fn: return "hold fn"
        case .modifier: return modifier.map { "hold \(Shortcut.symbol(for: $0))" }
        }
    }

    var keyName: String? {
        switch mode {
        case .always: return nil
        case .fn: return "fn"
        case .modifier: return modifier.map { Shortcut.symbol(for: $0) }
        }
    }

    var description: String {
        switch mode {
        case .always: return "always"
        case .fn: return "hold fn"
        case .modifier: return "hold \(modifier.map { Shortcut.symbol(for: $0) } ?? "key")"
        }
    }

    func detailText() -> String {
        switch mode {
        case .always:
            return "Edges and corners always respond"
        case .fn:
            return "Edges and corners work only while fn is held"
        case .modifier:
            guard let modifier else { return "Choose a key to hold" }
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

    static func modifierName(_ flag: NSEvent.ModifierFlags) -> String {
        switch flag {
        case .command: "command"
        case .option: "option"
        case .control: "control"
        case .shift: "shift"
        default: "command"
        }
    }

    static func modifier(named name: String?) -> NSEvent.ModifierFlags? {
        switch name {
        case "command": .command
        case "option": .option
        case "control": .control
        case "shift": .shift
        default: nil
        }
    }
}
