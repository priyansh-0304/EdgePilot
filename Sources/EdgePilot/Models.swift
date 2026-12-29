import AppKit
import CoreGraphics

enum HapticPreference {
    static let key = "edgePilotHaptics"

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}

enum Edge: String, CaseIterable {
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

enum EdgeAction: String, CaseIterable {
    case brightness = "Screen brightness", keyboard = "Keyboard light", volume = "System volume"
    case media = "Media scrub"
    case undoRedo = "Undo / Redo"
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
        if self == .appSwitcher || self == .undoRedo {
            return edge == .top || edge == .bottom
        }
        return true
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
             .snippet, .emoji, .dictation, .undoRedo:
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
        case .undoRedo: "arrow.uturn.backward"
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

/// Direction of a top/bottom edge Undo / Redo swipe and the system shortcut
/// it posts to the frontmost app. Right-to-left undoes; left-to-right redoes.
enum UndoRedoCommand: Equatable {
    case undo
    case redo

    static func command(forSwipeDelta delta: Double) -> UndoRedoCommand? {
        if delta < 0 { return .undo }
        if delta > 0 { return .redo }
        return nil
    }

    var title: String {
        switch self {
        case .undo: "Undo"
        case .redo: "Redo"
        }
    }

    var symbol: String {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        }
    }

    var keyCode: CGKeyCode { 6 } // Z

    var flags: CGEventFlags {
        switch self {
        case .undo: .maskCommand
        case .redo: [.maskCommand, .maskShift]
        }
    }
}

/// Tracks one continuous Undo / Redo touch: the first direction fires once,
/// continued movement in that direction is ignored, and reversing past a
/// small travel threshold fires the opposite command once. Lifting the
/// finger resets the tracker.
struct UndoRedoGestureTracker {
    /// Raw along-edge travel (unscaled trackpad fraction) needed before an
    /// opposite-direction movement counts as a deliberate reversal.
    static let reversalTravel = 0.015

    private var active: UndoRedoCommand?
    private var oppositeTravel = 0.0

    mutating func reset() {
        active = nil
        oppositeTravel = 0
    }

    mutating func consume(rawDelta: Double, inverted: Bool) -> UndoRedoCommand? {
        guard rawDelta != 0 else { return nil }
        let delta = inverted ? -rawDelta : rawDelta
        guard let command = UndoRedoCommand.command(forSwipeDelta: delta) else { return nil }
        guard let active else {
            self.active = command
            oppositeTravel = 0
            return command
        }
        if command == active {
            oppositeTravel = 0
            return nil
        }
        oppositeTravel += abs(rawDelta)
        guard oppositeTravel >= Self.reversalTravel else { return nil }
        self.active = command
        oppositeTravel = 0
        return command
    }
}

/// Single-tap corners are too easy to trigger by accident, so they require a
/// real activation key. When the key is set back to Always, saved single-tap
/// corners downgrade to double tap instead of firing ungated.
enum CornerTapPolicy {
    static let singleTapHint = "Set an activation key to use single taps"
    static let pendingDefaultsKey = "edgePilotPendingSingleTapCorners"

    static func allowsSingleTap(activationMode: ActivationGate.Mode) -> Bool {
        activationMode != .always
    }

    static func normalizedTapCounts(
        _ counts: [TrackpadCorner: Int],
        activationMode: ActivationGate.Mode
    ) -> [TrackpadCorner: Int] {
        var result: [TrackpadCorner: Int] = [:]
        for (corner, value) in counts {
            let clamped = min(2, max(1, value))
            result[corner] = allowsSingleTap(activationMode: activationMode) ? clamped : 2
        }
        return result
    }
}

/// What Option-held (or held-still) edge input does instead of the primary
/// continuous action. Chosen per edge from the edge popover's Secondary
/// section; unset edges fall back to the primary action's natural pairing.
enum SecondaryEdgeAction: String, CaseIterable {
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

    /// Seeds the secondary action once for each edge. After these defaults
    /// are stored, primary-action changes must not recalculate them.
    static func materializeDefaults(
        for primaryAssignments: [Edge: EdgeAction],
        existing: [Edge: SecondaryEdgeAction]
    ) -> [Edge: SecondaryEdgeAction] {
        var result = existing
        for edge in Edge.allCases where result[edge] == nil {
            switch primaryAssignments[edge] {
            case .volume: result[edge] = .mute
            case .brightness: result[edge] = .darkMode
            case .keyboard: result[edge] = .keyboardToggle
            case .media: result[edge] = .playPause
            default: result[edge] = .off
            }
        }
        return result
    }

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

enum CornerAction: String, CaseIterable {
    case showDesktop = "Show Desktop"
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
        case .application, .off: title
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

/// A user-saved edge scheme: current edge actions + sensitivity, by name.
struct CustomPreset: Codable {
    var name: String
    var edges: [String: String]
    var sensitivity: Double
}

/// What a Trackpad Save/Cancel editing session is writing to. Preset targets
/// store edges + sensitivity; app targets store the full profile.
enum EditTarget {
    case builtIn(id: String, name: String)
    case custom(name: String)
    case customDraft(name: String)
    case appProfile(bundleIdentifier: String, name: String, isNew: Bool)
}

/// State captured when an editing session begins, restored verbatim on
/// Cancel (or when a second session replaces the first).
struct EditSession {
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
struct SettingsArchive: Codable {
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
    var hideFromDock: Bool?
    /// Optional so archives saved before symbols existed still decode.
    var symbols: [SavedSymbol]? = nil
}

struct AppProfile: Codable {
    var bundleIdentifier: String
    var applicationName: String
    var edgeAssignments: [String: String]
    var cornerAssignments: [String: String]
    var sensitivity: Double
    /// Optional so profiles saved before custom corner apps still decode.
    var cornerApplications: [String: String]? = nil
}
