import CoreFoundation
import CoreGraphics
import Foundation
import Darwin

enum TrackpadCorner: String, CaseIterable {
    case northWest = "Top left"
    case northEast = "Top right"
    case southWest = "Bottom left"
    case southEast = "Bottom right"

    /// Names used before the rename, so saved corner actions survive.
    var legacyName: String {
        switch self {
        case .northWest: "North west"
        case .northEast: "North east"
        case .southWest: "South west"
        case .southEast: "South east"
        }
    }

    var symbol: String {
        switch self {
        case .northWest: "arrow.up.left"
        case .northEast: "arrow.up.right"
        case .southWest: "arrow.down.left"
        case .southEast: "arrow.down.right"
        }
    }

    /// Which half of the trackpad the corner belongs to.
    var isLeft: Bool { self == .northWest || self == .southWest }

    /// The corner on the other side of the same row.
    var mirrored: TrackpadCorner {
        switch self {
        case .northWest: .northEast
        case .northEast: .northWest
        case .southWest: .southEast
        case .southEast: .southWest
        }
    }
}

/// Accumulates along-edge deltas until one is worth applying. Continuing
/// in the last emitted direction steps at `minimumStep`, but reversing
/// direction needs `reversalStep` of travel first: a finger resting
/// half off the trackpad edge makes the sensed centroid jitter back and
/// forth by a few thousandths, and without the deadband each jitter
/// emitted a step, flickering the level (e.g. volume 50% <-> 51%)
/// while the finger was perfectly still. A genuine reversal crosses
/// the deadband after ~1% of trackpad travel and then steps normally.
struct EdgeStepGate {
    static let reversalStep = 0.01

    private var pending: Double = 0
    private var lastStepSign: Double = 0

    /// Feeds one frame's movement; returns the step to apply, if any.
    mutating func add(_ delta: Double, minimumStep: Double) -> Double? {
        pending += delta
        let reversing = lastStepSign != 0 && (pending > 0) != (lastStepSign > 0)
        let threshold = reversing ? max(minimumStep, Self.reversalStep) : minimumStep
        guard abs(pending) >= threshold else { return nil }
        let step = pending
        pending = 0
        lastStepSign = step > 0 ? 1 : -1
        return step
    }
}

/// When a resting edge finger counts as "held still" long enough to fire
/// the hold (secondary) trigger. Only movement at or above the current
/// step size resets the stillness timer: a resting finger's sensed
/// centroid jitters by thousandths every frame, and resetting on any
/// nonzero delta meant a still finger almost never reached the hold
/// duration — the trigger felt like a miss. The hold also fires only
/// while Option is held (the app ignores holds without it anyway), so
/// pressing Option after the rest has begun fires on a later frame
/// instead of being consumed by an ignored first fire.
enum EdgeHoldPolicy {
    static let holdDuration: Double = 0.6

    static func isSignificantMove(delta: Double, minimumStep: Double) -> Bool {
        abs(delta) >= minimumStep
    }

    static func shouldFire(stillDuration: Double, optionHeld: Bool,
                           alreadyFired: Bool, blocked: Bool) -> Bool {
        stillDuration >= holdDuration && optionHeld && !alreadyFired && !blocked
    }

    /// Tap recognition for edge contacts, evaluated on lift. A short tap
    /// with Option held should fire the secondary like a hold does: on
    /// left/right edges taps drift along-edge and trip the swipe path,
    /// but on top/bottom edges they drift perpendicular, trip neither
    /// path, and used to miss. Longer touches belong to the hold path;
    /// real along-edge travel belonged to the swipe/momentum paths.
    static let tapMaxTravel: Double = 0.02

    static func shouldFireTap(duration: Double, travel: Double, optionHeld: Bool,
                              alreadyFired: Bool, blocked: Bool) -> Bool {
        duration < holdDuration && travel < tapMaxTravel
            && optionHeld && !alreadyFired && !blocked
    }
}

/// Independent adapter for the macOS MultitouchSupport private framework.
/// The API is undocumented and can change between macOS releases.
final class RawTouchMonitor {
    enum StartError: Error, CustomStringConvertible {
        case frameworkUnavailable
        case missingSymbols
        case noDevices

        var description: String {
            switch self {
            case .frameworkUnavailable: "MultitouchSupport is unavailable"
            case .missingSymbols: "Required MultitouchSupport symbols are missing"
            case .noDevices: "No trackpad devices were found"
            }
        }
    }

    var onDelta: ((String, Double) -> Void)?
    var onEdgePresence: ((String, Bool) -> Void)?
    /// An accepted edge contact held still for `holdDuration` seconds.
    var onEdgeHold: ((String) -> Void)?
    /// An accepted edge contact lifted, with its smoothed along-edge
    /// velocity (fraction of trackpad per second) for momentum.
    var onEdgeLift: ((String, Double) -> Void)?
    var onCornerTap: ((TrackpadCorner) -> Void)?
    /// Called from the contact thread when the activation key is released
    /// while a gesture is in flight, so the app can release the cursor and
    /// cancel anything the gesture started.
    var onActivationGateClosed: (() -> Void)?

    /// One touching contact in normalized trackpad coordinates (x right,
    /// y up from the near edge), for the practice-mode visualizer.
    struct ContactPoint {
        let x: Double
        let y: Double
    }
    var onContactFrame: (([ContactPoint]) -> Void)?

    /// True when interior single-finger drawings should be captured as symbol
    /// strokes (recognized on lift or routed to a training draft).
    var symbolsArmed = false
    /// While training capture is armed, contacts require the activation key
    /// even in practice mode (training is configuration, not rehearsal).
    var trainingCapture = false
    var onStrokeBegan: ((SymbolPoint) -> Void)?
    var onStrokeMoved: (([SymbolPoint]) -> Void)?
    var onStrokeFinished: (([SymbolPoint]) -> Void)?
    var onStrokeCancelled: (() -> Void)?
    /// True while a claimed stroke is owning the touch, for cursor freezing.
    var onStrokePresence: ((Bool) -> Void)?

    private typealias Device = UnsafeMutableRawPointer
    private typealias DeviceList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterCallback = @convention(c) (Device, ContactCallback) -> Void
    private typealias UnregisterCallback = @convention(c) (Device, ContactCallback) -> Void
    private typealias DeviceControl = @convention(c) (Device, Int32) -> Int32
    private typealias ContactCallback = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias DeviceIDGetter = @convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias ActuatorCreate = @convention(c) (UInt64) -> CFTypeRef?
    private typealias ActuatorOpen = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuatorClose = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuatorIsOpen = @convention(c) (CFTypeRef) -> Bool
    private typealias ActuatorActuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private struct ActiveContact {
        let edge: String
        var lastAlong: Double
        var accepted: Bool
        /// Distance travelled along the edge before the contact is treated as
        /// a gesture. A resting finger or ordinary pointer drag must not
        /// freeze the cursor just because it started near an edge.
        var travel: Double
        var lastFrameAt: Double
        var lastMoveAt: Double
        /// Contact birth (systemUptime), for tap-duration recognition.
        var bornAt: Double
        /// Along-edge movement not yet large enough to apply, with reversal
        /// hysteresis (see EdgeStepGate). Very slow swipes add up here
        /// instead of being dropped frame by frame.
        var stepGate = EdgeStepGate()
        /// Smoothed along-edge velocity (fraction/sec), signed.
        var velocity: Double = 0
        var holdFired = false
    }

    private struct CornerCandidate {
        let corner: TrackpadCorner
        let start: Double
        let x: Double
        let y: Double
    }

    nonisolated(unsafe) private static var activeMonitor: RawTouchMonitor?
    private static let touchStride = 0x60
    // Corner cutoff stays fixed: it separates edges from corners, while the
    // three values below are user-adjustable in Settings.
    private static let cornerCutoff = 0.14
    private static let tapTravel = 0.06
    private static let tapDuration = 0.45
    private static let doubleTapWindow = 0.45
    /// A contact that appears this soon after a keystroke is treated as a palm.
    private static let typingWindow = 1.0
    /// (Hold timing lives in EdgeHoldPolicy.)

    /// Distance from a trackpad side that counts as its edge band.
    var edgeBand = 0.055
    /// Outer square (fraction of side) that counts as a corner.
    var cornerZone = 0.16
    /// Movement along an edge before the contact counts as a swipe. Keeping
    /// this small makes gestures feel immediate while ignoring resting fingers.
    var activationTravel = 0.004
    /// Taps required per corner (default double; a corner can be set to fire
    /// on a single tap from the corner popover).
    var cornerRequiredTaps: [TrackpadCorner: Int] = [:]
    /// Synthetic Tab/Escape posts from the app switcher look exactly like
    /// physical typing to `typingRecently()`. Without this, the first Tab
    /// latches the swiping finger out as a palm a moment later — killing
    /// further steps (including reversal) and clearing the accepted contact
    /// before lift, so the switcher is never committed.
    var suppressTypingUntil: Date = .distantPast
    /// Activation gate, read on the contact thread. "always", "fn" or
    /// "modifier"; the app keeps these in sync with the Settings choice.
    /// With a gate set, contacts that arrive while the key is up are latched
    /// as palms: no presence, no cursor freeze, no corners, no HUD.
    var activationMode = "always"
    var activationModifierFlags: UInt = 0
    var screenLocked = false
    /// Practice previews are key-free, so the gate never applies there.
    var practiceMode = false

    private var framework: UnsafeMutableRawPointer?
    private var devices: [Device] = []
    private var retainedDeviceList: CFArray?
    private var register: RegisterCallback?
    private var unregister: UnregisterCallback?
    private var startDevice: DeviceControl?
    private var stopDevice: DeviceControl?
    /// Direct actuator access. The public NSHapticFeedbackManager is documented
    /// for the active app and produces nothing from a background accessory,
    /// which is why ticks went missing while EdgePilot was not frontmost.
    private let actuatorLock = NSLock()
    /// One actuation costs ~3.6 ms, so it must never run on the main thread
    /// during a swipe. A single-slot queue collapses bursts to the newest
    /// pattern instead of replaying stale ticks late.
    private let hapticQueue = DispatchQueue(label: "com.priyansh.edgepilot.haptic",
                                            qos: .userInteractive)
    private var actuator: CFTypeRef?
    private var actuatorOpen: ActuatorOpen?
    private var actuatorClose: ActuatorClose?
    private var actuatorIsOpen: ActuatorIsOpen?
    private var actuatorActuate: ActuatorActuate?
    private var pendingHaptic: Int32?
    private var hapticScheduled = false
    private var hapticStopping = false
    private var contactsByDevice: [UInt: [Int32: ActiveContact]] = [:]
    private var palmContactsByDevice: [UInt: Set<Int32>] = [:]
    private var activeEdgesByDevice: [UInt: Set<String>] = [:]
    /// Accepted edge contacts stay latched until the finger lifts, even if it
    /// drifts outside the narrow edge band. Presence drives cursor suppression.
    private var acceptedContactsByDevice: [UInt: [Int32: String]] = [:]
    private var cornerCandidatesByDevice: [UInt: [Int32: CornerCandidate]] = [:]
    private var cornerTapTimesByDevice: [UInt: [TrackpadCorner: [Double]]] = [:]
    private var wasTyping = false

    private struct ActiveStroke {
        let identifier: Int32
        var accumulator: StrokeAccumulator
    }
    private var strokeByDevice: [UInt: ActiveStroke] = [:]

    func start() throws {
        guard framework == nil else { return }
        if UserDefaults.standard.double(forKey: "edgePilotEdgeBand") > 0 {
            edgeBand = UserDefaults.standard.double(forKey: "edgePilotEdgeBand")
        }
        if UserDefaults.standard.double(forKey: "edgePilotCornerZone") > 0 {
            cornerZone = UserDefaults.standard.double(forKey: "edgePilotCornerZone")
        }
        if UserDefaults.standard.double(forKey: "edgePilotActivationTravel") > 0 {
            activationTravel = UserDefaults.standard.double(forKey: "edgePilotActivationTravel")
        }
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW) else {
            throw StartError.frameworkUnavailable
        }
        framework = handle

        guard let createList = symbol("MTDeviceCreateList", as: DeviceList.self),
              let register = symbol("MTRegisterContactFrameCallback", as: RegisterCallback.self),
              let start = symbol("MTDeviceStart", as: DeviceControl.self) else {
            stop()
            throw StartError.missingSymbols
        }
        self.register = register
        self.unregister = symbol("MTUnregisterContactFrameCallback", as: UnregisterCallback.self)
        startDevice = start
        stopDevice = symbol("MTDeviceStop", as: DeviceControl.self)

        guard let list = createList() else {
            stop()
            throw StartError.noDevices
        }
        let retained = list.takeRetainedValue()
        retainedDeviceList = retained
        let count = CFArrayGetCount(retained)
        guard count > 0 else {
            stop()
            throw StartError.noDevices
        }

        Self.activeMonitor = self
        for index in 0..<count {
            let opaque = CFArrayGetValueAtIndex(retained, index)
            guard let opaque else { continue }
            let device = UnsafeMutableRawPointer(mutating: opaque)
            register(device, Self.contactCallback)
            _ = start(device, 0)
            devices.append(device)
        }
        if devices.isEmpty {
            stop()
            throw StartError.noDevices
        }
        startHaptics()
    }

    func stop() {
        for key in Array(strokeByDevice.keys) {
            cancelStroke(key: key)
        }
        for device in devices {
            unregister?(device, Self.contactCallback)
            _ = stopDevice?(device, 0)
        }
        devices.removeAll()
        contactsByDevice.removeAll()
        strokeByDevice.removeAll()
        palmContactsByDevice.removeAll()
        activeEdgesByDevice.removeAll()
        cornerCandidatesByDevice.removeAll()
        cornerTapTimesByDevice.removeAll()
        wasTyping = false
        retainedDeviceList = nil
        if Self.activeMonitor === self { Self.activeMonitor = nil }
        stopHaptics()
        if let framework { dlclose(framework) }
        framework = nil
        register = nil
        unregister = nil
        startDevice = nil
        stopDevice = nil
    }

    /// Opens the trackpad's actuator once per monitoring session. Failure is
    /// silent: callers fall back to the public AppKit feedback.
    private func startHaptics() {
        guard let create = symbol("MTActuatorCreateFromDeviceID", as: ActuatorCreate.self),
              let open = symbol("MTActuatorOpen", as: ActuatorOpen.self),
              let actuate = symbol("MTActuatorActuate", as: ActuatorActuate.self),
              let getDeviceID = symbol("MTDeviceGetDeviceID", as: DeviceIDGetter.self) else { return }
        let close = symbol("MTActuatorClose", as: ActuatorClose.self)
        let isOpen = symbol("MTActuatorIsOpen", as: ActuatorIsOpen.self)
        for device in devices {
            var deviceID: UInt64 = 0
            guard getDeviceID(device, &deviceID) == 0, deviceID != 0 else { continue }
            guard let created = create(deviceID) else { continue }
            guard open(created) == 0 else {
                Unmanaged.passUnretained(created).release()
                continue
            }
            actuatorLock.lock()
            actuator = created
            actuatorOpen = open
            actuatorClose = close
            actuatorIsOpen = isOpen
            actuatorActuate = actuate
            hapticStopping = false
            actuatorLock.unlock()
            // The dlsym'd create function follows the CF Create rule; Swift
            // now owns the reference stored above, so drop the +1 it came with.
            Unmanaged.passUnretained(created).release()
            Log.input("Haptic actuator ready (device \(String(deviceID, radix: 16)))")
            return
        }
        Log.input("Haptic actuator unavailable; using AppKit feedback")
    }

    private func stopHaptics() {
        actuatorLock.lock()
        hapticStopping = true
        pendingHaptic = nil
        actuatorLock.unlock()
        // Wait for an in-flight actuation before closing: the framework call
        // takes a few milliseconds and must not race the teardown.
        hapticQueue.sync {}
        actuatorLock.lock()
        if let actuator {
            _ = actuatorClose?(actuator)
        }
        actuator = nil
        actuatorOpen = nil
        actuatorClose = nil
        actuatorIsOpen = nil
        actuatorActuate = nil
        hapticScheduled = false
        hapticStopping = false
        actuatorLock.unlock()
    }

    /// Requests one actuator pattern (1–6, 15, 16). Returns false when the
    /// private actuator is unavailable so the caller can use AppKit instead.
    /// The request itself is cheap; the actuation happens on a background
    /// queue so a swipe never waits on the trackpad.
    func actuateHaptic(_ pattern: Int32) -> Bool {
        actuatorLock.lock()
        guard actuator != nil, !hapticStopping else {
            actuatorLock.unlock()
            return false
        }
        pendingHaptic = pattern
        let schedule = !hapticScheduled
        hapticScheduled = true
        actuatorLock.unlock()
        if schedule {
            hapticQueue.async { [weak self] in self?.drainHaptics() }
        }
        return true
    }

    private func drainHaptics() {
        while true {
            actuatorLock.lock()
            guard !hapticStopping, let pattern = pendingHaptic else {
                hapticScheduled = false
                actuatorLock.unlock()
                return
            }
            pendingHaptic = nil
            let instance = actuator
            let isOpen = actuatorIsOpen
            let open = actuatorOpen
            let actuate = actuatorActuate
            actuatorLock.unlock()
            guard let instance, let actuate else { continue }
            if let isOpen, !isOpen(instance) {
                guard let open, open(instance) == 0 else { continue }
            }
            _ = actuate(instance, pattern, 0, 0, 0)
        }
    }

    private func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let framework, let address = dlsym(framework, name) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    private static let contactCallback: ContactCallback = { device, data, count, _, _ in
        guard let device, let data, count > 0, let monitor = RawTouchMonitor.activeMonitor else { return 0 }
        monitor.consume(device: device, data: data, count: min(Int(count), 20))
        return 0
    }

    private func consume(device: Device, data: UnsafeRawPointer, count: Int) {
        let key = UInt(bitPattern: device)
        let typing = Date() > suppressTypingUntil && Self.typingRecently()
        let now = ProcessInfo.processInfo.systemUptime
        var contacts = contactsByDevice[key, default: [:]]
        var present = Set<Int32>()
        var palmContacts = palmContactsByDevice[key, default: []]
        var acceptedContacts = acceptedContactsByDevice[key, default: [:]]
        var cornerCandidates = cornerCandidatesByDevice[key, default: [:]]
        var cornerTapTimes = cornerTapTimesByDevice[key, default: [:]]

        // When typing begins, every contact already on the pad is a resting
        // palm. Latch it out until it lifts, so it cannot fire in a key gap.
        if typing && !wasTyping {
            cancelStroke(key: key)
            for identifier in contacts.keys {
                guard var contact = contacts[identifier] else { continue }
                contact.accepted = false
                contact.travel = 0
                contacts[identifier] = contact
            }
            palmContacts.formUnion(present)
            acceptedContacts.removeAll()
            cornerCandidates.removeAll()
        }
        wasTyping = typing
        if !symbolsArmed {
            cancelStroke(key: key)
        }

        // Edge and corner gestures are single-finger only. Count the touching
        // contacts before processing any of them: during a multi-finger system
        // gesture (Mission Control, scrolling) the outermost finger travels
        // inside an edge band and must not claim the edge. Cancel any gesture
        // in progress and latch these contacts out until they lift, so the
        // gesture cannot resume when the extra fingers lift first. Zero-touch
        // frames are finger lifts: they fall through so corner candidates can
        // emit and cleanup can run.
        var touchingCount = 0
        var touchingIdentifiers = Set<Int32>()
        var touchingPoints: [ContactPoint] = []
        for index in 0..<count {
            let touch = data.advanced(by: index * Self.touchStride)
            let identifier = touch.load(fromByteOffset: 0x10, as: Int32.self)
            let phase = touch.load(fromByteOffset: 0x14, as: UInt32.self)
            let rawX = Double(touch.load(fromByteOffset: 0x20, as: Float.self))
            let rawY = Double(touch.load(fromByteOffset: 0x24, as: Float.self))
            guard identifier >= 0, ((phase & 0xffff_fffe) == 4),
                  rawX.isFinite, rawY.isFinite else { continue }
            touchingCount += 1
            touchingIdentifiers.insert(identifier)
            touchingPoints.append(ContactPoint(x: min(1, max(0, rawX)), y: min(1, max(0, rawY))))
        }
        // Gate before anything is claimed. With the activation key up this
        // must read exactly like input off: the cursor stays free, corners
        // stay silent, and no HUD or hold can start. Contacts are latched as
        // palms so pressing the key mid-contact cannot claim an edge.
        // Training capture is configuration, not rehearsal: it requires the
        // key even while practice mode bypasses the gate.
        let requiresKey = !practiceMode || trainingCapture
        if requiresKey, !activationKeyHeld() {
            cancelStroke(key: key)
            let hadGesture = !contacts.isEmpty || !acceptedContacts.isEmpty || !cornerCandidates.isEmpty
            palmContacts.formUnion(touchingIdentifiers)
            contactsByDevice[key] = [:]
            palmContactsByDevice[key] = palmContacts.intersection(touchingIdentifiers)
            acceptedContactsByDevice[key] = [:]
            cornerCandidatesByDevice[key] = [:]
            cornerTapTimesByDevice[key] = [:]
            publishPresence(key: key, edges: [])
            onContactFrame?(touchingPoints)
            if hadGesture { onActivationGateClosed?() }
            return
        }

        if touchingCount > 1 {
            cancelStroke(key: key)
            palmContacts.formUnion(touchingIdentifiers)
            contactsByDevice[key] = [:]
            palmContactsByDevice[key] = palmContacts.intersection(touchingIdentifiers)
            acceptedContactsByDevice[key] = [:]
            cornerCandidatesByDevice[key] = [:]
            cornerTapTimesByDevice[key] = [:]
            publishPresence(key: key, edges: [])
            onContactFrame?(touchingPoints)
            return
        }

        for index in 0..<count {
            let touch = data.advanced(by: index * Self.touchStride)
            let identifier = touch.load(fromByteOffset: 0x10, as: Int32.self)
            let phase = touch.load(fromByteOffset: 0x14, as: UInt32.self)
            let rawX = Double(touch.load(fromByteOffset: 0x20, as: Float.self))
            let rawY = Double(touch.load(fromByteOffset: 0x24, as: Float.self))
            guard identifier >= 0, ((phase & 0xffff_fffe) == 4),
                  rawX.isFinite, rawY.isFinite else { continue }
            // Contacts can report a hair outside 0...1 at the physical edge.
            // Clamp instead of dropping them, or presence releases mid-swipe.
            let x = min(1, max(0, rawX))
            let y = min(1, max(0, rawY))
            present.insert(identifier)
            if typing {
                palmContacts.insert(identifier)
                acceptedContacts.removeValue(forKey: identifier)
                cornerCandidates.removeValue(forKey: identifier)
            }

            // Interior single-finger strokes stay strokes even if they cross
            // an edge band later: a claimed stroke never becomes an edge or
            // corner gesture. The candidate latches on its first interior
            // frame, before edge/corner classification runs.
            if var active = strokeByDevice[key], active.identifier == identifier {
                let before = active.accumulator.points.count
                let crossed = active.accumulator.append(SymbolPoint(x: x, y: y))
                strokeByDevice[key] = active
                if crossed {
                    if let first = active.accumulator.points.first {
                        onStrokeBegan?(first)
                    }
                    onStrokeMoved?(active.accumulator.points)
                    onStrokePresence?(true)
                } else if active.accumulator.claimed, active.accumulator.points.count != before {
                    onStrokeMoved?(active.accumulator.points)
                }
                continue
            } else if strokeByDevice[key] != nil {
                // A different contact appeared while another stroke was
                // active (the old finger lifted in the same frame).
                cancelStroke(key: key)
            }
            if symbolsArmed, !typing, !palmContacts.contains(identifier),
               classifyCorner(x: x, y: y) == nil, classify(x: x, y: y) == nil,
               SymbolInterior.contains(x: x, y: y, edgeBand: edgeBand) {
                strokeByDevice[key] = ActiveStroke(
                    identifier: identifier,
                    accumulator: StrokeAccumulator(start: SymbolPoint(x: x, y: y)))
                continue
            }

            // An already-claimed edge contact stays claimed until it
            // lifts: keep tracking along its edge wherever the finger
            // drifts (out of the band, into the corner square). The
            // previous flow deleted delta tracking on drift and forced
            // a re-claim on re-entry, so off-centre swipes — whose paths
            // arc inward and pass near corners — often stalled out.
            var classification: (String, Double)?
            if let claimedEdge = acceptedContacts[identifier] {
                classification = (claimedEdge, alongCoordinate(for: claimedEdge, x: x, y: y))
            } else if let corner = classifyCorner(x: x, y: y) {
            // Corners are separate from edges: a contact in the outer corner
            // region only counts toward a double-tap, never toward a swipe.
                contacts.removeValue(forKey: identifier)
                if typing || palmContacts.contains(identifier) {
                    cornerCandidates.removeValue(forKey: identifier)
                } else if let candidate = cornerCandidates[identifier] {
                    let moved = hypot(x - candidate.x, y - candidate.y)
                    if candidate.corner != corner || moved > Self.tapTravel {
                        cornerCandidates.removeValue(forKey: identifier)
                    }
                } else {
                    cornerCandidates[identifier] = CornerCandidate(corner: corner, start: now,
                                                                   x: x, y: y)
                }
                continue
            } else {
                cornerCandidates.removeValue(forKey: identifier)
                classification = classify(x: x, y: y)
            }

            guard let (edge, along) = classification else {
                // Unclaimed contact that drifted out of the band: keep
                // it (and its hold timer) while still near the edge,
                // silently tracking the projected position so re-entry
                // neither jumps nor resets travel. Deeper drift still
                // drops it.
                if var active = contacts[identifier],
                   withinExpandedBand(edge: active.edge, x: x, y: y) {
                    active.lastAlong = alongCoordinate(for: active.edge, x: x, y: y)
                    let driftOptionHeld = CGEventSource.flagsState(.combinedSessionState)
                        .contains(.maskAlternate)
                    if EdgeHoldPolicy.shouldFire(
                        stillDuration: now - active.lastMoveAt,
                        optionHeld: driftOptionHeld,
                        alreadyFired: active.holdFired,
                        blocked: typing || palmContacts.contains(identifier)) {
                        active.holdFired = true
                        contacts[identifier] = active
                        onEdgeHold?(active.edge)
                    } else {
                        contacts[identifier] = active
                    }
                } else {
                    contacts.removeValue(forKey: identifier)
                }
                continue
            }

            if var active = contacts[identifier], active.edge == edge {
                let delta = along - active.lastAlong
                let frameInterval = max(now - active.lastFrameAt, 0.001)
                active.lastAlong = along
                active.lastFrameAt = now
                // Option is the secondary-action modifier. It may be pressed
                // as the swipe starts, so read it per frame (cheap) instead of
                // waiting for the first delta the app sees. Claiming the
                // gesture sooner makes light Option touches register without
                // lowering the threshold for ordinary swipes.
                let optionHeld = CGEventSource.flagsState(.combinedSessionState)
                    .contains(.maskAlternate)
                let claimTravel = optionHeld ? 0.002 : activationTravel
                let minimumStep = optionHeld ? 0.001 : 0.002
                // Movement at or above one step keeps the hold timer alive,
                // however slow. Otherwise a creeping finger looks still and
                // fires hold. Sub-step centroid jitter from a resting
                // finger must not reset it (see EdgeHoldPolicy).
                if delta != 0 {
                    active.velocity = active.velocity * 0.6 + (delta / frameInterval) * 0.4
                }
                if EdgeHoldPolicy.isSignificantMove(delta: delta, minimumStep: minimumStep) {
                    active.lastMoveAt = now
                }
                let step = active.stepGate.add(delta, minimumStep: minimumStep)
                if active.accepted {
                    contacts[identifier] = active
                    acceptedContacts[identifier] = edge
                    if let step { onDelta?(edge, step) }
                } else {
                    // Wait for real movement along the edge before claiming the
                    // contact. Pointer drags that merely start in the edge band
                    // then move inward leave `along` almost unchanged.
                    active.travel += abs(delta)
                    if active.travel >= claimTravel,
                       !typing, !palmContacts.contains(identifier) {
                        active.accepted = true
                        active.lastMoveAt = now
                        contacts[identifier] = active
                        acceptedContacts[identifier] = edge
                        if let step { onDelta?(edge, step) }
                    } else {
                        contacts[identifier] = active
                    }
                }
                // Hold works for a light, still finger too: the app only acts
                // on it when Option (and any activation key) is down, so a
                // resting finger without those stays silent. The monitor
                // likewise only fires (and latches) while Option is held,
                // so pressing Option mid-rest still triggers the hold.
                if EdgeHoldPolicy.shouldFire(
                    stillDuration: now - active.lastMoveAt,
                    optionHeld: optionHeld,
                    alreadyFired: active.holdFired,
                    blocked: typing || palmContacts.contains(identifier)) {
                    active.holdFired = true
                    contacts[identifier] = active
                    onEdgeHold?(edge)
                }
            } else {
                // A palm landing on the edge mid-sentence is not a swipe.
                // Movement is required before the contact counts.
                contacts[identifier] = ActiveContact(edge: edge, lastAlong: along,
                                                     accepted: false, travel: 0,
                                                     lastFrameAt: now, lastMoveAt: now,
                                                     bornAt: now)
            }
        }

        // A lifted stroke finishes here; an unclaimed tap is dropped
        // silently, since the cursor was never frozen for it.
        if let active = strokeByDevice[key], !present.contains(active.identifier) {
            strokeByDevice.removeValue(forKey: key)
            if active.accumulator.claimed {
                onStrokeFinished?(active.accumulator.points)
                onStrokePresence?(false)
            }
        }

        // Capture lift velocities before cleanup removes the contacts, so
        // the app can run momentum after a flick.
        let liftedVelocities: [(String, Double)] = acceptedContacts.compactMap { identifier, edge in
            present.contains(identifier) ? nil : (edge, contacts[identifier]?.velocity ?? 0)
        }

        // A short tap that stayed in the edge band fires the hold callback
        // on lift (see EdgeHoldPolicy.shouldFireTap). Fired before the
        // lift callbacks below so the app's secondary latch suppresses
        // momentum for the same touch.
        let tapOptionHeld = CGEventSource.flagsState(.combinedSessionState)
            .contains(.maskAlternate)
        for (identifier, contact) in contacts where !present.contains(identifier) {
            if EdgeHoldPolicy.shouldFireTap(
                duration: now - contact.bornAt,
                travel: contact.travel,
                optionHeld: tapOptionHeld,
                alreadyFired: contact.holdFired,
                blocked: typing || palmContacts.contains(identifier)) {
                onEdgeHold?(contact.edge)
            }
        }

        palmContacts = palmContacts.intersection(present)
        for identifier in contacts.keys where !present.contains(identifier) {
            contacts.removeValue(forKey: identifier)
        }
        for identifier in acceptedContacts.keys where !present.contains(identifier) {
            acceptedContacts.removeValue(forKey: identifier)
        }
        // A corner contact that lifts without leaving the corner is a tap.
        for identifier in cornerCandidates.keys where !present.contains(identifier) {
            guard let candidate = cornerCandidates.removeValue(forKey: identifier) else { continue }
            guard now - candidate.start <= Self.tapDuration else { continue }
            var times = (cornerTapTimes[candidate.corner] ?? []).filter {
                now - $0 <= Self.doubleTapWindow
            }
            times.append(now)
            let required = max(1, cornerRequiredTaps[candidate.corner] ?? 2)
            if times.count >= required {
                cornerTapTimes[candidate.corner] = []
                onCornerTap?(candidate.corner)
            } else {
                cornerTapTimes[candidate.corner] = times
            }
        }

        contactsByDevice[key] = contacts
        palmContactsByDevice[key] = palmContacts
        acceptedContactsByDevice[key] = acceptedContacts
        cornerCandidatesByDevice[key] = cornerCandidates
        cornerTapTimesByDevice[key] = cornerTapTimes
        publishPresence(key: key, edges: Set(acceptedContacts.values))
        onContactFrame?(touchingPoints)
        for (edge, velocity) in liftedVelocities {
            onEdgeLift?(edge, velocity)
        }
    }

    /// Drops an in-progress stroke, notifying the app only if it had been
    /// claimed (and therefore froze the cursor and showed an overlay).
    private func cancelStroke(key: UInt) {
        guard let stroke = strokeByDevice.removeValue(forKey: key),
              stroke.accumulator.claimed else { return }
        onStrokeCancelled?()
        onStrokePresence?(false)
    }

    private func publishPresence(key: UInt, edges: Set<String>) {
        let before = activeEdgesByDevice
        activeEdgesByDevice[key] = edges
        for edge in (before[key] ?? []).symmetricDifference(edges) {
            let wasActive = before.values.contains { $0.contains(edge) }
            let isActive = activeEdgesByDevice.values.contains { $0.contains(edge) }
            if wasActive != isActive {
                self.onEdgePresence?(edge, isActive)
            }
        }
    }

    private static func typingRecently() -> Bool {
        let since = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        return since >= 0 && since < typingWindow
    }

    /// Read live on the contact thread so the decision is made before this
    /// frame's contact can freeze the cursor. A blank modifier means no gate.
    private func activationKeyHeld() -> Bool {
        switch activationMode {
        case "fn":
            return ActivationKeyState.fnHeld(screenLocked: screenLocked)
        case "modifier":
            guard activationModifierFlags != 0 else { return true }
            return UInt(CGEventSource.flagsState(.combinedSessionState).rawValue) & activationModifierFlags != 0
        default:
            return true
        }
    }

    private func classify(x: Double, y: Double) -> (String, Double)? {
        if x <= edgeBand, y > Self.cornerCutoff, y < 1 - Self.cornerCutoff { return ("Left edge", 1 - y) }
        if x >= 1 - edgeBand, y > Self.cornerCutoff, y < 1 - Self.cornerCutoff { return ("Right edge", 1 - y) }
        // Raw contact y is bottom-origin: small y is the near/bottom edge.
        if y >= 1 - edgeBand, x > Self.cornerCutoff, x < 1 - Self.cornerCutoff { return ("Top edge", x) }
        if y <= edgeBand, x > Self.cornerCutoff, x < 1 - Self.cornerCutoff { return ("Bottom edge", x) }
        return nil
    }

    /// Position along an edge for a contact at (x, y), matching
    /// `classify`'s along coordinate so claimed contacts can keep
    /// tracking after drifting out of the band or into a corner.
    private func alongCoordinate(for edge: String, x: Double, y: Double) -> Double {
        switch edge {
        case "Top edge", "Bottom edge": return x
        default: return 1 - y
        }
    }

    /// Slightly wider than the edge band: where an unclaimed contact
    /// that drifted out of the band is kept alive instead of dropped.
    private func withinExpandedBand(edge: String, x: Double, y: Double) -> Bool {
        let band = edgeBand + 0.04
        switch edge {
        case "Left edge": return x <= band
        case "Right edge": return x >= 1 - band
        case "Top edge": return y >= 1 - band
        default: return y <= band
        }
    }

    private func classifyCorner(x: Double, y: Double) -> TrackpadCorner? {
        // y is bottom-origin, so a large y is the far/top side.
        if x <= cornerZone, y >= 1 - cornerZone { return .northWest }
        if x >= 1 - cornerZone, y >= 1 - cornerZone { return .northEast }
        if x <= cornerZone, y <= cornerZone { return .southWest }
        if x >= 1 - cornerZone, y <= cornerZone { return .southEast }
        return nil
    }
}
