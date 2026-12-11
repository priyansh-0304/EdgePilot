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

    /// One touching contact in normalized trackpad coordinates (x right,
    /// y up from the near edge), for the practice-mode visualizer.
    struct ContactPoint {
        let x: Double
        let y: Double
    }
    var onContactFrame: (([ContactPoint]) -> Void)?

    private typealias Device = UnsafeMutableRawPointer
    private typealias DeviceList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterCallback = @convention(c) (Device, ContactCallback) -> Void
    private typealias UnregisterCallback = @convention(c) (Device, ContactCallback) -> Void
    private typealias DeviceControl = @convention(c) (Device, Int32) -> Int32
    private typealias ContactCallback = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32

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
    private static let tapTravel = 0.03
    private static let tapDuration = 0.3
    private static let doubleTapWindow = 0.45
    /// A contact that appears this soon after a keystroke is treated as a palm.
    private static let typingWindow = 1.0
    /// Accepted contact held still this long fires the hold callback once.
    private static let holdDuration = 0.8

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

    private var framework: UnsafeMutableRawPointer?
    private var devices: [Device] = []
    private var retainedDeviceList: CFArray?
    private var register: RegisterCallback?
    private var unregister: UnregisterCallback?
    private var startDevice: DeviceControl?
    private var stopDevice: DeviceControl?
    private var contactsByDevice: [UInt: [Int32: ActiveContact]] = [:]
    private var palmContactsByDevice: [UInt: Set<Int32>] = [:]
    private var activeEdgesByDevice: [UInt: Set<String>] = [:]
    /// Accepted edge contacts stay latched until the finger lifts, even if it
    /// drifts outside the narrow edge band. Presence drives cursor suppression.
    private var acceptedContactsByDevice: [UInt: [Int32: String]] = [:]
    private var cornerCandidatesByDevice: [UInt: [Int32: CornerCandidate]] = [:]
    private var cornerTapTimesByDevice: [UInt: [TrackpadCorner: [Double]]] = [:]
    private var wasTyping = false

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
    }

    func stop() {
        for device in devices {
            unregister?(device, Self.contactCallback)
            _ = stopDevice?(device, 0)
        }
        devices.removeAll()
        contactsByDevice.removeAll()
        palmContactsByDevice.removeAll()
        activeEdgesByDevice.removeAll()
        cornerCandidatesByDevice.removeAll()
        cornerTapTimesByDevice.removeAll()
        wasTyping = false
        retainedDeviceList = nil
        if Self.activeMonitor === self { Self.activeMonitor = nil }
        if let framework { dlclose(framework) }
        framework = nil
        register = nil
        unregister = nil
        startDevice = nil
        stopDevice = nil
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
        let typing = Self.typingRecently()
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
        if touchingCount > 1 {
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

            // Corners are separate from edges: a contact in the outer corner
            // region only counts toward a double-tap, never toward a swipe.
            if let corner = classifyCorner(x: x, y: y) {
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
            }
            cornerCandidates.removeValue(forKey: identifier)

            let classification = classify(x: x, y: y)
            guard let (edge, along) = classification else {
                contacts.removeValue(forKey: identifier)
                continue
            }

            if var active = contacts[identifier], active.edge == edge {
                let delta = along - active.lastAlong
                let frameInterval = max(now - active.lastFrameAt, 0.001)
                active.lastAlong = along
                active.lastFrameAt = now
                if abs(delta) >= 0.002 {
                    active.velocity = active.velocity * 0.6 + (delta / frameInterval) * 0.4
                    active.lastMoveAt = now
                }
                if active.accepted {
                    contacts[identifier] = active
                    acceptedContacts[identifier] = edge
                    if abs(delta) >= 0.002 { onDelta?(edge, delta) }
                    // Held still after claiming the edge: fire hold once.
                    if !active.holdFired, now - active.lastMoveAt >= Self.holdDuration {
                        active.holdFired = true
                        contacts[identifier] = active
                        onEdgeHold?(edge)
                    }
                } else {
                    // Wait for real movement along the edge before claiming the
                    // contact. Pointer drags that merely start in the edge band
                    // then move inward leave `along` almost unchanged.
                    active.travel += abs(delta)
                    if active.travel >= activationTravel,
                       !typing, !palmContacts.contains(identifier) {
                        active.accepted = true
                        active.lastMoveAt = now
                        contacts[identifier] = active
                        acceptedContacts[identifier] = edge
                        onDelta?(edge, delta)
                    } else {
                        contacts[identifier] = active
                    }
                }
            } else {
                // A palm landing on the edge mid-sentence is not a swipe.
                // Movement is required before the contact counts.
                contacts[identifier] = ActiveContact(edge: edge, lastAlong: along,
                                                     accepted: false, travel: 0,
                                                     lastFrameAt: now, lastMoveAt: now)
            }
        }

        // Capture lift velocities before cleanup removes the contacts, so
        // the app can run momentum after a flick.
        let liftedVelocities: [(String, Double)] = acceptedContacts.compactMap { identifier, edge in
            present.contains(identifier) ? nil : (edge, contacts[identifier]?.velocity ?? 0)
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

    private func classify(x: Double, y: Double) -> (String, Double)? {
        if x <= edgeBand, y > Self.cornerCutoff, y < 1 - Self.cornerCutoff { return ("Left edge", 1 - y) }
        if x >= 1 - edgeBand, y > Self.cornerCutoff, y < 1 - Self.cornerCutoff { return ("Right edge", 1 - y) }
        // Raw contact y is bottom-origin: small y is the near/bottom edge.
        if y >= 1 - edgeBand, x > Self.cornerCutoff, x < 1 - Self.cornerCutoff { return ("Top edge", x) }
        if y <= edgeBand, x > Self.cornerCutoff, x < 1 - Self.cornerCutoff { return ("Bottom edge", x) }
        return nil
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
