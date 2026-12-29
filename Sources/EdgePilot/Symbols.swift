import Foundation

/// One point of a hand-drawn symbol in normalized trackpad coordinates
/// (0...1, x right, y up — the same space as `RawTouchMonitor` contacts).
struct SymbolPoint: Codable, Equatable {
    var x: Double
    var y: Double
}

/// A single continuous finger stroke as drawn on the trackpad.
struct SymbolStroke: Codable, Equatable {
    var points: [SymbolPoint]
}

enum SymbolActionGroup: String, CaseIterable {
    case text = "TEXT & SEARCH"
    case editing = "EDITING"
    case windows = "WINDOWS & APPS"
    case media = "MEDIA"
    case system = "SYSTEM"
    case controls = "CONTROLS"
}

/// Flat, persistable list of every action a trackpad symbol can run.
/// Payloads (typed text, app path) live on `SavedSymbol` so archives stay
/// simple and forward compatible.
enum SymbolActionKind: String, Codable, CaseIterable {
    case typeText
    case openSearch
    case undo
    case redo
    case nextWindow
    case previousWindow
    case previousApp
    case openApp
    case showDesktop
    case missionControl
    case appExpose
    case snapLeft
    case snapRight
    case maximize
    case restoreWindow
    case playPause
    case nextTrack
    case previousTrack
    case darkMode
    case lockScreen
    case screenshot
    case sleepDisplay
    case muteMic
    case emojiPicker
    case dictation
    case switchAudioOutput
    case muteToggle
    case keyboardLightToggle
    case volumeUp
    case volumeDown
    case brightnessUp
    case brightnessDown
    case keyboardLightUp
    case keyboardLightDown

    var group: SymbolActionGroup {
        switch self {
        case .typeText, .openSearch: .text
        case .undo, .redo: .editing
        case .nextWindow, .previousWindow, .previousApp, .openApp, .showDesktop,
             .missionControl, .appExpose, .snapLeft, .snapRight, .maximize, .restoreWindow:
            .windows
        case .playPause, .nextTrack, .previousTrack: .media
        case .darkMode, .lockScreen, .screenshot, .sleepDisplay, .muteMic, .emojiPicker,
             .dictation, .switchAudioOutput, .muteToggle, .keyboardLightToggle: .system
        case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown,
             .keyboardLightUp, .keyboardLightDown:
            .controls
        }
    }

    var title: String {
        switch self {
        case .typeText: "Type Text…"
        case .openSearch: "Open Search"
        case .undo: "Undo"
        case .redo: "Redo"
        case .nextWindow: "Next Window"
        case .previousWindow: "Previous Window"
        case .previousApp: "Switch to Previous App"
        case .openApp: "Open App…"
        case .showDesktop: "Show Desktop"
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .snapLeft: "Snap Window Left"
        case .snapRight: "Snap Window Right"
        case .maximize: "Maximize"
        case .restoreWindow: "Restore Window"
        case .playPause: "Play / Pause"
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        case .darkMode: "Dark Mode"
        case .lockScreen: "Lock Screen"
        case .screenshot: "Screenshot"
        case .sleepDisplay: "Sleep Display"
        case .muteMic: "Mute Microphone"
        case .emojiPicker: "Emoji Picker"
        case .dictation: "Dictation"
        case .switchAudioOutput: "Switch Audio Output"
        case .muteToggle: "Mute / Unmute"
        case .keyboardLightToggle: "Keyboard Light On/Off"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .brightnessUp: "Brightness Up"
        case .brightnessDown: "Brightness Down"
        case .keyboardLightUp: "Keyboard Light Up"
        case .keyboardLightDown: "Keyboard Light Down"
        }
    }

    var symbol: String {
        switch self {
        case .typeText: "text.cursor"
        case .openSearch: "magnifyingglass"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .nextWindow: "arrow.right.square.fill"
        case .previousWindow: "arrow.left.square.fill"
        case .previousApp: "rectangle.2.swap"
        case .openApp: "app"
        case .showDesktop: "desktopcomputer"
        case .missionControl: "rectangle.3.group"
        case .appExpose: "rectangle.on.rectangle"
        case .snapLeft: "rectangle.lefthalf.inset.filled"
        case .snapRight: "rectangle.righthalf.inset.filled"
        case .maximize: "arrow.up.left.and.arrow.down.right"
        case .restoreWindow: "arrow.down.right.and.arrow.up.left"
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.end.fill"
        case .previousTrack: "backward.end.fill"
        case .darkMode: "moon.fill"
        case .lockScreen: "lock.fill"
        case .screenshot: "camera.viewfinder"
        case .sleepDisplay: "moon.zzz.fill"
        case .muteMic: "mic.slash.fill"
        case .emojiPicker: "face.smiling.fill"
        case .dictation: "mic.fill"
        case .switchAudioOutput: "speaker.wave.3.fill"
        case .muteToggle: "speaker.slash.fill"
        case .keyboardLightToggle: "light.max"
        case .volumeUp: "speaker.wave.3.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        case .keyboardLightUp: "light.max"
        case .keyboardLightDown: "light.min"
        }
    }

    var needsText: Bool { self == .typeText }
    var needsAppPath: Bool { self == .openApp }

    /// 10% step controls append the resulting percent to the HUD/status.
    var isStep: Bool {
        switch self {
        case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown,
             .keyboardLightUp, .keyboardLightDown:
            true
        default:
            false
        }
    }
}

/// A trained symbol: exactly three drawing samples and the action it runs.
struct SavedSymbol: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var action: SymbolActionKind
    var actionText: String?
    var actionAppPath: String?
    var samples: [SymbolStroke]

    init(id: UUID = UUID(), name: String, action: SymbolActionKind,
         actionText: String? = nil, actionAppPath: String? = nil,
         samples: [SymbolStroke] = []) {
        self.id = id
        self.name = name
        self.action = action
        self.actionText = actionText
        self.actionAppPath = actionAppPath
        self.samples = samples
    }

    var isValid: Bool {
        samples.count == 3 && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Label shown on the Symbols page, including the configured payload.
    var actionLabel: String {
        switch action {
        case .typeText:
            let text = actionText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { return action.title }
            let preview = text.replacingOccurrences(of: "\n", with: " ")
            return "Type Text · \(String(preview.prefix(24)))\(preview.count > 24 ? "…" : "")"
        case .openApp:
            guard let path = actionAppPath, !path.isEmpty else { return action.title }
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            return "Open App · \(name)"
        default:
            return action.title
        }
    }
}

enum SymbolsStore {
    static let key = "edgePilotSymbols"
    static let maximumCount = 12

    static func load(from defaults: UserDefaults = .standard) -> [SavedSymbol] {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode([SavedSymbol].self, from: data) else {
            return []
        }
        return Array(saved.filter(isValid).prefix(maximumCount))
    }

    static func save(_ symbols: [SavedSymbol], to defaults: UserDefaults = .standard) {
        let normalized = Array(symbols.filter(isValid).prefix(maximumCount))
        guard let data = try? JSONEncoder().encode(normalized) else { return }
        defaults.set(data, forKey: key)
    }

    static func isValid(_ symbol: SavedSymbol) -> Bool {
        symbol.isValid
    }
}

/// Gating rules for symbol recognition and training capture. Mirrors the
/// single-tap corner policy: real symbols need an activation key and never run
/// locked or suspended; saved symbols rehearse key-free in practice, while
/// training capture always needs the held key.
enum SymbolCapturePolicy {
    static let alwaysNote = "Set an activation key to use symbols"

    static func allowsSavedSymbols(activationMode: ActivationGate.Mode) -> Bool {
        activationMode != .always
    }

    static func allowsTrainingCapture(activationMode: ActivationGate.Mode) -> Bool {
        activationMode != .always
    }

    static func shouldArmRecognition(savedCount: Int, inputOn: Bool, practiceMode: Bool,
                                     activationMode: ActivationGate.Mode,
                                     screenLocked: Bool, suspended: Bool) -> Bool {
        guard savedCount > 0, !screenLocked, !suspended else { return false }
        if practiceMode { return true }
        return inputOn && allowsSavedSymbols(activationMode: activationMode)
    }

    static func shouldArmTrainingCapture(activationMode: ActivationGate.Mode,
                                         screenLocked: Bool, suspended: Bool) -> Bool {
        !screenLocked && !suspended && allowsTrainingCapture(activationMode: activationMode)
    }

    /// Training is configuration, not rehearsal: it requires the key even in
    /// practice mode. Ordinary gestures ignore the gate in practice.
    static func requiresHeldKey(trainingCapture: Bool, practiceMode: Bool) -> Bool {
        trainingCapture || !practiceMode
    }
}

enum SymbolStep {
    static let step = 0.10

    /// Apply one 10% step, clamped to 0...1, snapping below 1% to true zero
    /// (the volume mute and brightness blackout zones).
    static func adjusted(_ current: Double, increase: Bool) -> Double {
        let raw = min(1, max(0, current + (increase ? step : -step)))
        return raw < 0.01 ? 0 : raw
    }

    static func percentText(_ level: Double) -> String {
        "\(Int((min(1, max(0, level)) * 100).rounded()))%"
    }
}

/// Pure accumulator for one in-progress trackpad stroke. The stroke stays
/// unclaimed until the finger moves away from its starting point, so a resting
/// click or tap never freezes the cursor or opens the live overlay.
struct StrokeAccumulator: Equatable {
    static let claimTravel = 0.02
    static let minimumSpacing = 0.0005

    let start: SymbolPoint
    private(set) var points: [SymbolPoint]
    private(set) var claimed = false

    init(start: SymbolPoint) {
        self.start = start
        points = [start]
    }

    /// Appends a point moved far enough from the last one. Returns true on
    /// the single frame where the stroke first crosses the claim threshold.
    @discardableResult
    mutating func append(_ point: SymbolPoint) -> Bool {
        guard let last = points.last else {
            points = [point]
            return false
        }
        guard hypot(point.x - last.x, point.y - last.y) >= Self.minimumSpacing else { return false }
        points.append(point)
        guard !claimed,
              hypot(point.x - start.x, point.y - start.y) >= Self.claimTravel else { return false }
        claimed = true
        return true
    }
}

struct PreparedStroke: Equatable {
    var points: [SymbolPoint]
    var closed: Bool
}

enum TrainingValidation: Equatable {
    case valid
    case inconsistent
    case tooSimilar(String)
}

enum RecognitionResult: Equatable {
    case matched(index: Int, distance: Double)
    case ambiguous(first: Int, second: Int)
    case unrecognized
}

/// On-device template matcher over the user's three training strokes.
/// All tuning constants live here and are exercised by synthetic tests.
enum StrokeRecognizer {
    static let resampleCount = 64
    static let minimumInputPoints = 8
    static let minimumPathLength = 0.08
    /// After normalization the larger bounding-box side is 1; a start/end
    /// gap below this fraction of the shape size counts as a closed stroke.
    static let closedGapThreshold = 0.22
    /// Tilt tolerance only (degrees): full rotation is deliberately not allowed.
    static let tiltDegrees: [Double] = [-15, -10, -5, 0, 5, 10, 15]
    static let matchThreshold = 0.13
    static let ambiguityFactor = 1.20
    static let consistencyThreshold = 0.16
    static let distinctThreshold = 0.11

    /// Drop jitter, resample by arc length, then center and uniformly scale by
    /// the larger bounding-box side. Returns nil for strokes too short or
    /// degenerate to recognize.
    static func prepare(_ points: [SymbolPoint]) -> PreparedStroke? {
        guard points.count >= minimumInputPoints,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        var filtered: [SymbolPoint] = []
        for point in points {
            if let last = filtered.last,
               hypot(point.x - last.x, point.y - last.y) < 0.0005 { continue }
            filtered.append(point)
        }
        guard filtered.count >= 2 else { return nil }
        var lengths: [Double] = [0]
        var total = 0.0
        for index in 1..<filtered.count {
            total += hypot(filtered[index].x - filtered[index - 1].x,
                           filtered[index].y - filtered[index - 1].y)
            lengths.append(total)
        }
        guard total >= minimumPathLength else { return nil }

        var resampled: [SymbolPoint] = []
        resampled.reserveCapacity(resampleCount)
        var segment = 1
        for index in 0..<resampleCount {
            let target = total * Double(index) / Double(resampleCount - 1)
            while segment < filtered.count - 1, lengths[segment] < target { segment += 1 }
            let start = lengths[segment - 1]
            let end = lengths[segment]
            let span = max(end - start, 1e-9)
            let t = min(1, max(0, (target - start) / span))
            let a = filtered[segment - 1]
            let b = filtered[segment]
            resampled.append(SymbolPoint(x: a.x + (b.x - a.x) * t,
                                         y: a.y + (b.y - a.y) * t))
        }

        let xs = filtered.map(\.x)
        let ys = filtered.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return nil }
        let width = maxX - minX
        let height = maxY - minY
        let scale = max(width, height)
        guard scale >= 0.02 else { return nil }
        let centerX = (minX + maxX) / 2
        let centerY = (minY + maxY) / 2
        let normalized = resampled.map {
            SymbolPoint(x: ($0.x - centerX) / scale, y: ($0.y - centerY) / scale)
        }
        let gap = hypot(normalized[0].x - normalized[normalized.count - 1].x,
                        normalized[0].y - normalized[normalized.count - 1].y)
        return PreparedStroke(points: normalized, closed: gap < closedGapThreshold)
    }

    /// Average distance between corresponding arc-length points, minimized
    /// over small query tilts. Closed-vs-closed comparisons also try every
    /// cyclic start shift (direction preserved).
    static func distance(_ a: PreparedStroke, _ b: PreparedStroke) -> Double {
        guard a.points.count == b.points.count, !a.points.isEmpty else { return .infinity }
        let count = a.points.count
        let shifts: [Int] = (a.closed && b.closed) ? Array(0..<count) : [0]
        var best = Double.infinity
        for degrees in tiltDegrees {
            let radians = degrees * .pi / 180
            let cosA = cos(radians)
            let sinA = sin(radians)
            let rotated = a.points.map {
                SymbolPoint(x: $0.x * cosA - $0.y * sinA,
                            y: $0.x * sinA + $0.y * cosA)
            }
            for shift in shifts {
                var sum = 0.0
                for index in 0..<count {
                    let p = rotated[(index + shift) % count]
                    let q = b.points[index]
                    sum += hypot(p.x - q.x, p.y - q.y)
                }
                best = min(best, sum / Double(count))
            }
        }
        return best
    }

    static func recognize(_ stroke: SymbolStroke, symbols: [SavedSymbol]) -> RecognitionResult {
        guard !symbols.isEmpty else { return .unrecognized }
        let query = prepare(stroke.points)
        if let query {
            var distances = [Double](repeating: .infinity, count: symbols.count)
            for (index, symbol) in symbols.enumerated() {
                var best = Double.infinity
                for sample in symbol.samples {
                    if let prepared = prepare(sample.points) {
                        best = min(best, distance(query, prepared))
                    }
                }
                distances[index] = best
            }
            let ranked = distances.enumerated().sorted { $0.element < $1.element }
            guard let first = ranked.first, first.element < matchThreshold else {
                return .unrecognized
            }
            if ranked.count > 1 {
                let second = ranked[1]
                if second.element < first.element * ambiguityFactor {
                    return .ambiguous(first: first.offset, second: second.offset)
                }
            }
            return .matched(index: first.offset, distance: first.element)
        }
        // A too-short or degenerate stroke is discarded silently rather than
        // claiming "Not recognized" for an accidental resting touch.
        return .unrecognized
    }

    static func validate(samples: [SymbolStroke], against existing: [SavedSymbol]) -> TrainingValidation {
        guard samples.count == 3 else { return .inconsistent }
        let prepared = samples.compactMap { prepare($0.points) }
        guard prepared.count == 3 else { return .inconsistent }
        for i in 0..<3 {
            for j in (i + 1)..<3 where distance(prepared[i], prepared[j]) > consistencyThreshold {
                return .inconsistent
            }
        }
        for symbol in existing {
            for sample in prepared {
                for saved in symbol.samples {
                    guard let preparedSaved = prepare(saved.points) else { continue }
                    if distance(sample, preparedSaved) < distinctThreshold {
                        return .tooSimilar(symbol.name)
                    }
                }
            }
        }
        return .valid
    }
}
