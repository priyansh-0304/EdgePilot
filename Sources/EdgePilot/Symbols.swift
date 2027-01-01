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
    case openURL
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
        case .typeText, .openSearch, .openURL: .text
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
        case .openURL: "Open URL…"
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
        case .openURL: "link"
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

    /// Type Text payloads and Open URL links both live in `actionText`.
    var needsText: Bool { self == .typeText || self == .openURL }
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
    /// Per-symbol step size for the 10%-style control actions. Optional so
    /// symbols saved before this existed decode with the 10% default.
    var stepPercent: Double?
    var samples: [SymbolStroke]

    init(id: UUID = UUID(), name: String, action: SymbolActionKind,
         actionText: String? = nil, actionAppPath: String? = nil,
         stepPercent: Double? = nil,
         samples: [SymbolStroke] = []) {
        self.id = id
        self.name = name
        self.action = action
        self.actionText = actionText
        self.actionAppPath = actionAppPath
        self.stepPercent = stepPercent
        self.samples = samples
    }

    /// The step this symbol actually runs: the nearest offered choice to
    /// the stored percent, or the 10% default.
    var effectiveStep: Double {
        guard let stepPercent else { return SymbolStep.step }
        return SymbolStep.choices.min {
            abs($0 - stepPercent) < abs($1 - stepPercent)
        } ?? SymbolStep.step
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
        case .openURL:
            let raw = actionText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty else { return action.title }
            let display = raw
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
            return "Open URL · \(String(display.prefix(28)))\(display.count > 28 ? "…" : "")"
        case .volumeUp, .brightnessUp, .keyboardLightUp:
            return "\(action.title) · +\(Int((effectiveStep * 100).rounded()))%"
        case .volumeDown, .brightnessDown, .keyboardLightDown:
            return "\(action.title) · -\(Int((effectiveStep * 100).rounded()))%"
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

/// Cosmetic stroke cleanup for previews only: Ramer–Douglas–Peucker
/// simplification, then adaptive finishing — straight segments for
/// few-corner shapes, Chaikin smoothing for many-point curves.
/// Recognition always uses the raw stored samples, so this can never
/// affect matching — it only makes a hand-drawn circle/triangle *look*
/// like a clean shape. (Smoothing everything bowed triangle sides and
/// blunted apexes; smoothing nothing left circles polygonal.)
enum StrokeRegularizer {
    /// Keep the points needed to stay within `tolerance` of the original
    /// path; endpoints are always kept.
    static func simplified(_ points: [SymbolPoint], tolerance: Double) -> [SymbolPoint] {
        guard points.count > 2 else { return points }
        func distance(from point: SymbolPoint, to a: SymbolPoint, to b: SymbolPoint) -> Double {
            let dx = b.x - a.x
            let dy = b.y - a.y
            let length = hypot(dx, dy)
            guard length > 1e-12 else { return hypot(point.x - a.x, point.y - a.y) }
            return abs(dy * point.x - dx * point.y + b.x * a.y - b.y * a.x) / length
        }
        var keep: Set<Int> = [0, points.count - 1]
        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end > start + 1 else { continue }
            var maxDistance = 0.0
            var maxIndex = -1
            for index in (start + 1)..<end {
                let d = distance(from: points[index], to: points[start], to: points[end])
                if d > maxDistance {
                    maxDistance = d
                    maxIndex = index
                }
            }
            if maxDistance > tolerance, maxIndex > start {
                keep.insert(maxIndex)
                stack.append((start, maxIndex))
                stack.append((maxIndex, end))
            }
        }
        return points.enumerated().filter { keep.contains($0.offset) }.map { $0.element }
    }

    /// Chaikin corner-cutting: softens corners into gentle rounds while
    /// keeping the endpoints (direction still reads).
    static func chaikin(_ points: [SymbolPoint], iterations: Int = 2) -> [SymbolPoint] {
        guard points.count > 2 else { return points }
        var current = points
        for _ in 0..<iterations {
            var next = [current[0]]
            next.reserveCapacity(current.count * 2)
            for index in 0..<(current.count - 1) {
                let a = current[index]
                let b = current[index + 1]
                next.append(SymbolPoint(x: a.x * 0.75 + b.x * 0.25,
                                        y: a.y * 0.75 + b.y * 0.25))
                next.append(SymbolPoint(x: a.x * 0.25 + b.x * 0.75,
                                        y: a.y * 0.25 + b.y * 0.75))
            }
            next.append(current[current.count - 1])
            current = next
        }
        return current
    }

    /// Chaikin smoothing for a closed loop: segments wrap from the last
    /// point back to the first, so there is no anchored seam point to
    /// pinch into a cusp where the finger lifted. The returned points
    /// repeat the first point at the end to close the path for drawing.
    static func chaikinClosed(_ points: [SymbolPoint], iterations: Int = 2) -> [SymbolPoint] {
        guard points.count > 2 else { return points }
        var current = points
        for _ in 0..<iterations {
            var next: [SymbolPoint] = []
            next.reserveCapacity(current.count * 2)
            for index in 0..<current.count {
                let a = current[index]
                let b = current[(index + 1) % current.count]
                next.append(SymbolPoint(x: a.x * 0.75 + b.x * 0.25,
                                        y: a.y * 0.75 + b.y * 0.25))
                next.append(SymbolPoint(x: a.x * 0.25 + b.x * 0.75,
                                        y: a.y * 0.25 + b.y * 0.75))
            }
            current = next
        }
        return current + [current[0]]
    }

    /// Simplify at `relativeTolerance` of the bounding-box size, then
    /// adapt by shape: few-point shapes (triangle, Z, N) draw as straight
    /// segments with round joins — Chaikin would bow their sides and blunt
    /// corners — while many-point shapes (circle, spiral) get Chaikin
    /// smoothing so they read as smooth curves, not polygons. Closed
    /// strokes are rotated to start at their farthest point from the
    /// centroid and smoothed with wrap-around, so the lift-off seam
    /// doesn't render as a pointy cusp.
    static func regularized(_ points: [SymbolPoint], relativeTolerance: Double = 0.018) -> [SymbolPoint] {
        guard points.count > 2 else { return points }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return points }
        let scale = max(maxX - minX, maxY - minY)
        guard scale > 0 else { return points }
        let tolerance = scale * relativeTolerance
        let first = points[0]
        let last = points[points.count - 1]
        let isClosed = hypot(last.x - first.x, last.y - first.y) < 0.22 * scale
        guard isClosed else {
            let simplified = simplified(points, tolerance: tolerance)
            guard simplified.count >= 3 else { return points }
            return simplified.count <= 6 ? simplified : chaikin(simplified)
        }
        // Closed loop: drop a duplicated final point, rotate so the seam
        // sits at the point farthest from the centroid, then simplify the
        // loop as an open path from that anchor back to itself.
        var loop = (hypot(last.x - first.x, last.y - first.y) < 1e-9)
            ? Array(points.dropLast()) : points
        guard loop.count > 2 else { return points }
        let centroidX = loop.map(\.x).reduce(0, +) / Double(loop.count)
        let centroidY = loop.map(\.y).reduce(0, +) / Double(loop.count)
        var anchor = 0
        var farthest = -1.0
        for (index, point) in loop.enumerated() {
            let d = hypot(point.x - centroidX, point.y - centroidY)
            if d > farthest {
                farthest = d
                anchor = index
            }
        }
        loop = Array(loop[anchor...]) + Array(loop[..<anchor])
        let simplified = simplified(loop + [loop[0]], tolerance: tolerance)
        guard simplified.count >= 4 else { return points }
        if simplified.count <= 7 {
            return simplified
        }
        return chaikinClosed(Array(simplified.dropLast()))
    }
}

/// Perfect preset shapes offered on the Add page. Each preset carries
/// three generated samples (position/size are normalized away by the
/// recognizer, so generation size is arbitrary but comfortable). Closed
/// shapes and lines include both drawing directions across the samples,
/// because recognition preserves direction: a counter-clockwise circle
/// must match too.
enum SymbolPresets {
    struct Preset {
        var title: String
        var samples: [SymbolStroke]
    }

    private static func points(along corners: [SymbolPoint], subdivisionsPerEdge: Int = 16) -> [SymbolPoint] {
        var points: [SymbolPoint] = []
        for index in 0..<corners.count {
            let a = corners[index]
            let b = corners[(index + 1) % corners.count]
            for step in 0..<subdivisionsPerEdge {
                let t = Double(step) / Double(subdivisionsPerEdge)
                points.append(SymbolPoint(x: a.x + (b.x - a.x) * t,
                                          y: a.y + (b.y - a.y) * t))
            }
        }
        points.append(corners[0])
        return points
    }

    private static func reversed(_ points: [SymbolPoint]) -> [SymbolPoint] {
        Array(points.reversed())
    }

    /// Shapes above are authored in physical proportions (equal units on
    /// glass); convert to raw trackpad coordinates, where x spans ~1.52x
    /// the physical width of y. Without this a preset "circle" is a raw
    /// circle = a wide physical oval, and previews render it as an oval.
    private static func raw(_ point: SymbolPoint) -> SymbolPoint {
        SymbolPoint(x: 0.5 + (point.x - 0.5) / 1.52, y: point.y)
    }

    private static func rotatedStart(_ points: [SymbolPoint], by fraction: Double) -> [SymbolPoint] {
        guard points.count > 2 else { return points }
        let shift = Int(Double(points.count - 1) * fraction)
        guard shift > 0, shift < points.count - 1 else { return points }
        return Array(points[shift...]) + Array(points[1..<shift]) + [points[shift]]
    }

    private static func circle(clockwise: Bool, startAngle: Double = -90) -> [SymbolPoint] {
        var points: [SymbolPoint] = []
        for step in 0...48 {
            let fraction = Double(step) / 48
            let angle = (startAngle + (clockwise ? -360 : 360) * fraction) * .pi / 180
            points.append(SymbolPoint(x: 0.5 + cos(angle) * 0.18,
                                      y: 0.5 + sin(angle) * 0.18))
        }
        return points
    }

    private static func line(from a: SymbolPoint, to b: SymbolPoint) -> [SymbolPoint] {
        (0...16).map { step in
            let t = Double(step) / 16
            return SymbolPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
    }

    /// Points along an open polyline through the corners (no closing edge).
    private static func openPath(_ corners: [SymbolPoint]) -> [SymbolPoint] {
        corners.enumerated().flatMap { index, corner -> [SymbolPoint] in
            guard index + 1 < corners.count else { return [] }
            let segment = line(from: corner, to: corners[index + 1])
            return index == 0 ? segment : Array(segment.dropFirst())
        }
    }

    static var all: [Preset] {
        let triangleCorners = [SymbolPoint(x: 0.5, y: 0.72),
                               SymbolPoint(x: 0.72, y: 0.28),
                               SymbolPoint(x: 0.28, y: 0.28)]
        let triangle = points(along: triangleCorners)
        let squareCorners = [SymbolPoint(x: 0.32, y: 0.32),
                             SymbolPoint(x: 0.68, y: 0.32),
                             SymbolPoint(x: 0.68, y: 0.68),
                             SymbolPoint(x: 0.32, y: 0.68)]
        let square = points(along: squareCorners)
        let horizontal = line(from: SymbolPoint(x: 0.28, y: 0.5), to: SymbolPoint(x: 0.72, y: 0.5))
        let vertical = line(from: SymbolPoint(x: 0.5, y: 0.28), to: SymbolPoint(x: 0.5, y: 0.72))

        func triple(_ main: [SymbolPoint], _ alt: [SymbolPoint]) -> [SymbolStroke] {
            [SymbolStroke(points: main), SymbolStroke(points: alt), SymbolStroke(points: main)]
        }
        let presets: [Preset] = [
            Preset(title: "Circle", samples: [
                SymbolStroke(points: circle(clockwise: true)),
                SymbolStroke(points: circle(clockwise: false)),
                SymbolStroke(points: rotatedStart(circle(clockwise: true), by: 0.33))
            ]),
            Preset(title: "Triangle", samples: [
                SymbolStroke(points: triangle),
                SymbolStroke(points: reversed(triangle)),
                SymbolStroke(points: rotatedStart(triangle, by: 0.33))
            ]),
            Preset(title: "Square", samples: [
                SymbolStroke(points: square),
                SymbolStroke(points: reversed(square)),
                SymbolStroke(points: rotatedStart(square, by: 0.25))
            ]),
            Preset(title: "Horizontal Line", samples: triple(horizontal, reversed(horizontal))),
            Preset(title: "Vertical Line", samples: triple(vertical, reversed(vertical))),
            Preset(title: "Check", samples: [
                SymbolStroke(points: openPath([
                    SymbolPoint(x: 0.28, y: 0.46), SymbolPoint(x: 0.44, y: 0.28),
                    SymbolPoint(x: 0.72, y: 0.72)])),
                SymbolStroke(points: openPath([
                    SymbolPoint(x: 0.28, y: 0.48), SymbolPoint(x: 0.44, y: 0.30),
                    SymbolPoint(x: 0.72, y: 0.74)])),
                SymbolStroke(points: openPath([
                    SymbolPoint(x: 0.28, y: 0.44), SymbolPoint(x: 0.44, y: 0.26),
                    SymbolPoint(x: 0.72, y: 0.70)]))
            ]),
            Preset(title: "Z", samples: [0.70, 0.72, 0.68].map { top in
                SymbolStroke(points: openPath([
                    SymbolPoint(x: 0.30, y: top), SymbolPoint(x: 0.70, y: top),
                    SymbolPoint(x: 0.30, y: 0.30), SymbolPoint(x: 0.70, y: 0.30)
                ]))
            }),
            Preset(title: "N", samples: [0.70, 0.72, 0.68].map { top in
                SymbolStroke(points: openPath([
                    SymbolPoint(x: 0.32, y: 0.30), SymbolPoint(x: 0.32, y: top),
                    SymbolPoint(x: 0.68, y: 0.30), SymbolPoint(x: 0.68, y: top)
                ]))
            })
        ]
        return presets.map { preset in
            Preset(title: preset.title,
                   samples: preset.samples.map { SymbolStroke(points: $0.points.map(raw)) })
        }
    }

    static var titles: [String] { all.map(\.title) }

    /// Name of the first existing symbol too close to any of these samples
    /// (same distinctness rule as custom training), or nil when clear.
    /// Preset-generated symbols are exempt against *other* presets: e.g.
    /// Square sits within the strict threshold of Circle, yet an exact
    /// square drawing matches Square at ~0 distance and Circle far
    /// enough away to stay unambiguous. Custom-vs-anything still checks.
    static func tooSimilarName(samples: [SymbolStroke], existing: [SavedSymbol]) -> String? {
        for symbol in existing {
            let existingIsOtherPreset = all.contains { $0.samples == symbol.samples }
                && symbol.samples != samples
            if existingIsOtherPreset { continue }
            for sample in samples {
                guard let prepared = StrokeRecognizer.prepare(sample.points) else { continue }
                for saved in symbol.samples {
                    guard let preparedSaved = StrokeRecognizer.prepare(saved.points) else { continue }
                    if StrokeRecognizer.distance(prepared, preparedSaved) < StrokeRecognizer.distinctThreshold {
                        return symbol.name
                    }
                }
            }
        }
        return nil
    }
}

/// Where a symbol stroke may begin. Deliberately deeper inside the pad
/// than the edge band: a finger aiming for an edge swipe often lands just
/// inside the band, and must not be captured as a (possibly line-shaped)
/// symbol instead.
enum SymbolInterior {
    static let margin = 0.14

    static func contains(x: Double, y: Double, edgeBand: Double) -> Bool {
        let inset = max(edgeBand, margin)
        return x >= inset && x <= 1 - inset && y >= inset && y <= 1 - inset
    }
}

extension SymbolStroke {
    /// True when the stroke is essentially a straight line (endpoint
    /// distance ≈ path length). Accidental near-edge swipes look like
    /// this; deliberate symbol attempts usually do not, so straight
    /// strokes that fail to recognize stay silent instead of showing
    /// "Not recognized".
    var isNearlyStraight: Bool {
        guard points.count > 1, let first = points.first, let last = points.last else { return false }
        var pathLength = 0.0
        for index in 1..<points.count {
            pathLength += hypot(points[index].x - points[index - 1].x,
                                points[index].y - points[index - 1].y)
        }
        guard pathLength > 0.08 else { return false }
        let displacement = hypot(last.x - first.x, last.y - first.y)
        return displacement / pathLength > 0.90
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
    /// Step sizes offered per symbol in the config page.
    static let choices: [Double] = [0.05, 0.10, 0.20, 0.50]

    /// Apply one step, clamped to 0...1, snapping below 1% to true zero
    /// (the volume mute and brightness blackout zones).
    static func adjusted(_ current: Double, increase: Bool, step: Double = 0.10) -> Double {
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
