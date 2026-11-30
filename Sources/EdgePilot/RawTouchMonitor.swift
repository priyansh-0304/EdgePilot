import CoreFoundation
import CoreGraphics
import Foundation
import Darwin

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
    }

    nonisolated(unsafe) private static var activeMonitor: RawTouchMonitor?
    private static let touchStride = 0x60
    private static let edgeBand = 0.055
    private static let cornerCutoff = 0.14
    /// A contact that appears this soon after a keystroke is treated as a palm.
    private static let typingWindow = 1.0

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
    private var wasTyping = false

    func start() throws {
        guard framework == nil else { return }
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
        var contacts = contactsByDevice[key, default: [:]]
        var present = Set<Int32>()
        var palmContacts = palmContactsByDevice[key, default: []]
        var acceptedContacts = acceptedContactsByDevice[key, default: [:]]

        // When typing begins, every contact already on the pad is a resting
        // palm. Latch it out until it lifts, so it cannot fire in a key gap.
        if typing && !wasTyping {
            for identifier in contacts.keys {
                guard var contact = contacts[identifier] else { continue }
                contact.accepted = false
                contacts[identifier] = contact
            }
            palmContacts.formUnion(present)
            acceptedContacts.removeAll()
        }
        wasTyping = typing

        for index in 0..<count {
            let touch = data.advanced(by: index * Self.touchStride)
            let identifier = touch.load(fromByteOffset: 0x10, as: Int32.self)
            let phase = touch.load(fromByteOffset: 0x14, as: UInt32.self)
            let x = Double(touch.load(fromByteOffset: 0x20, as: Float.self))
            let y = Double(touch.load(fromByteOffset: 0x24, as: Float.self))
            guard identifier >= 0, ((phase & 0xffff_fffe) == 4),
                  x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else { continue }
            present.insert(identifier)
            if typing {
                palmContacts.insert(identifier)
                acceptedContacts.removeValue(forKey: identifier)
            }

            let classification = Self.classify(x: x, y: y)
            guard let (edge, along) = classification else {
                contacts.removeValue(forKey: identifier)
                continue
            }

            if var active = contacts[identifier], active.edge == edge {
                let delta = along - active.lastAlong
                active.lastAlong = along
                contacts[identifier] = active
                if active.accepted {
                    acceptedContacts[identifier] = edge
                    if abs(delta) >= 0.002 { onDelta?(edge, delta) }
                }
            } else {
                // A palm landing on the edge mid-sentence is not a swipe.
                let accepted = !typing && !palmContacts.contains(identifier)
                contacts[identifier] = ActiveContact(edge: edge, lastAlong: along,
                                                     accepted: accepted)
                if accepted { acceptedContacts[identifier] = edge }
            }
        }

        palmContacts = palmContacts.intersection(present)
        for identifier in contacts.keys where !present.contains(identifier) {
            contacts.removeValue(forKey: identifier)
        }
        for identifier in acceptedContacts.keys where !present.contains(identifier) {
            acceptedContacts.removeValue(forKey: identifier)
        }
        contactsByDevice[key] = contacts
        palmContactsByDevice[key] = palmContacts
        acceptedContactsByDevice[key] = acceptedContacts
        publishPresence(key: key, edges: Set(acceptedContacts.values))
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

    private static func classify(x: Double, y: Double) -> (String, Double)? {
        if x <= edgeBand, y > cornerCutoff, y < 1 - cornerCutoff { return ("Left edge", 1 - y) }
        if x >= 1 - edgeBand, y > cornerCutoff, y < 1 - cornerCutoff { return ("Right edge", 1 - y) }
        // Raw contact y is bottom-origin: small y is the near/bottom edge.
        if y >= 1 - edgeBand, x > cornerCutoff, x < 1 - cornerCutoff { return ("Top edge", x) }
        if y <= edgeBand, x > cornerCutoff, x < 1 - cornerCutoff { return ("Bottom edge", x) }
        return nil
    }
}
