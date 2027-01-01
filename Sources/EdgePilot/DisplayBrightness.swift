import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit

/// Brightness for every active display: the built-in panel goes through
/// DisplayServices (as before), external monitors through DDC/CI over the
/// video cable (`IOAVService` I2C), so the monitor's own brightness chip is
/// what changes. All functions are thread-safe; I2C traffic is serialized on
/// one queue and writes are coalesced to the latest target per display.
enum DisplayBrightness {
    struct Info {
        let id: CGDirectDisplayID
        let name: String
        let isBuiltin: Bool
    }

    private typealias CreateService = @convention(c) (CFAllocator?, io_service_t) -> CFTypeRef?
    private typealias WriteI2C = @convention(c) (CFTypeRef, UInt8, UInt32, UnsafePointer<UInt8>, UInt32) -> Int32
    private typealias ReadI2C = @convention(c) (CFTypeRef, UInt8, UInt32, UnsafeMutablePointer<UInt8>, UInt32) -> Int32
    private typealias DisplayInfoDictionary = @convention(c) (CGDirectDisplayID) -> CFDictionary?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var services: [CGDirectDisplayID: CFTypeRef] = [:]
    nonisolated(unsafe) private static var maxValues: [CGDirectDisplayID: Int] = [:]
    nonisolated(unsafe) private static var levels: [CGDirectDisplayID: Double] = [:]
    nonisolated(unsafe) private static var pending: [CGDirectDisplayID: Int] = [:]
    nonisolated(unsafe) private static var workers: Set<CGDirectDisplayID> = []
    nonisolated(unsafe) private static var versions: [CGDirectDisplayID: UInt64] = [:]
    nonisolated(unsafe) private static var versionCounter: UInt64 = 0
    private static let ioQueue = DispatchQueue(label: "com.priyansh.edgepilot.ddc-io")

    private static func loadFunctions() -> (create: CreateService?, write: WriteI2C?, read: ReadI2C?, info: DisplayInfoDictionary?)? {
        guard let graphics = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let createAddr = dlsym(graphics, "IOAVServiceCreateWithService"),
              let writeAddr = dlsym(graphics, "IOAVServiceWriteI2C"),
              let readAddr = dlsym(graphics, "IOAVServiceReadI2C"),
              let display = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_NOW),
              let infoAddr = dlsym(display, "CoreDisplay_DisplayCreateInfoDictionary") else { return nil }
        return (unsafeBitCast(createAddr, to: CreateService.self),
                unsafeBitCast(writeAddr, to: WriteI2C.self),
                unsafeBitCast(readAddr, to: ReadI2C.self),
                unsafeBitCast(infoAddr, to: DisplayInfoDictionary.self))
    }

    private static let functions = loadFunctions()

    static func activeDisplays() -> [Info] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.map { id in
            Info(id: id, name: name(for: id), isBuiltin: CGDisplayIsBuiltin(id) != 0)
        }
    }

    private static func name(for id: CGDirectDisplayID) -> String {
        let bounds = CGDisplayBounds(id)
        if let screen = NSScreen.screens.first(where: { $0.frame == bounds }) {
            return screen.localizedName
        }
        return CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "External Display"
    }

    static func displayUnderCursor() -> CGDirectDisplayID? {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })
            ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return nil }
        return ids.first { CGDisplayBounds($0) == screen.frame } ?? ids.first
    }

    /// Built-in panels use DisplayServices; external ones need an AV service.
    static func canChange(_ id: CGDirectDisplayID) -> Bool {
        if CGDisplayIsBuiltin(id) != 0 {
            return builtinCanChange(id)
        }
        return service(for: id) != nil
    }

    /// Last known level for an external display, reading the monitor once
    /// when nothing is cached yet. Built-in panels keep their persisted
    /// value in the caller, so this stays nil for them.
    static func level(_ id: CGDirectDisplayID) -> Double? {
        lock.lock()
        let cached = levels[id]
        lock.unlock()
        if let cached { return cached }
        guard CGDisplayIsBuiltin(id) == 0 else { return nil }
        return read(id)
    }

    /// Live level for a display. External monitors do a DDC read, skipped
    /// while a swipe write is queued so the cached level wins; built-in panels
    /// use DisplayServices and must only be called while unlocked and awake.
    static func liveLevel(_ id: CGDirectDisplayID) -> Double? {
        if CGDisplayIsBuiltin(id) != 0 {
            return builtinLevel(id).map(Double.init)
        }
        lock.lock()
        let busy = workers.contains(id) || pending[id] != nil
        let cached = levels[id]
        lock.unlock()
        if busy { return cached }
        return read(id)
    }

    struct ExternalReading {
        let id: CGDirectDisplayID
        let level: Double
        let version: UInt64
    }

    /// Re-reads external displays on the IO queue and delivers levels on the
    /// main queue. Built-in displays are skipped; callers read those with
    /// `builtinLevel` under their locked/awake guard. Each reading carries the
    /// write version it was taken at, so the main queue can reject a value
    /// that a later swipe already superseded.
    static func refreshExternalLevels(_ ids: [CGDirectDisplayID],
                                      completion: @escaping @MainActor ([ExternalReading]) -> Void) {
        let external = ids.filter { CGDisplayIsBuiltin($0) == 0 }
        guard !external.isEmpty else {
            Task { @MainActor in completion([]) }
            return
        }
        ioQueue.async {
            var result: [ExternalReading] = []
            for id in external {
                lock.lock()
                let busy = workers.contains(id) || pending[id] != nil
                let version = versions[id] ?? 0
                lock.unlock()
                if busy { continue }
                if let level = readDirect(id) {
                    result.append(ExternalReading(id: id, level: level, version: version))
                }
            }
            Task { @MainActor in completion(result) }
        }
    }

    /// Current write version for a display; an async reading is only adopted
    /// while this still matches the version captured before the DDC read.
    static func version(of id: CGDirectDisplayID) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return versions[id] ?? 0
    }

    /// Built-in panels are covered by a black window below 1%; writing those
    /// sub-1% values to the panel lets macOS snap brightness up to 1/16 a few
    /// seconds later, so the hardware gets true 0 in the blackout zone.
    static func hardwareLevel(for level: Double, builtin: Bool) -> Double {
        let clamped = min(1, max(0, level))
        return builtin && clamped < blackoutEngageLevel ? 0 : clamped
    }

    /// Blackout-cover thresholds. Engage and release share 1% so rising
    /// shows the screen at 1% with no blank band; tremor-proofing is the
    /// cover's debounced engagement (BrightnessBlackout), not a level
    /// band — a 2% release hid the 1% landing and appeared to jump
    /// straight to 2-3% under finger momentum.
    static let blackoutEngageLevel = 0.01
    static let blackoutReleaseLevel = 0.01

    static func shouldBlackout(for level: Double, currentlyActive: Bool) -> Bool {
        level < blackoutEngageLevel
            || (currentlyActive && level < blackoutReleaseLevel)
    }

    /// Decides whether a live hardware read should replace the cached desired
    /// level. A built-in panel at 0% writes hardware 0 on purpose, so reading
    /// it back must not erase the logical sub-1% level or dismiss the cover.
    /// Returns nil when the cached value should stay.
    static func adoptedBrightness(existing: Double?, live: Double,
                                  builtin: Bool, blackoutActive: Bool) -> Double? {
        guard live.isFinite else { return nil }
        let clamped = min(1, max(0, live))
        if builtin, blackoutActive, clamped < blackoutReleaseLevel { return nil }
        if builtin, let existing, existing > 0, existing < blackoutReleaseLevel,
           clamped < blackoutReleaseLevel {
            return nil
        }
        if let existing, abs(clamped - existing) <= 0.001 { return nil }
        return clamped
    }

    @discardableResult
    static func set(_ id: CGDirectDisplayID, _ value: Double) -> Bool {
        let clamped = min(1, max(0, value))
        if CGDisplayIsBuiltin(id) != 0 {
            return builtinSet(id, Float(clamped))
        }
        guard service(for: id) != nil else { return false }
        lock.lock()
        versionCounter &+= 1
        versions[id] = versionCounter
        levels[id] = clamped
        pending[id] = Int((clamped * 100).rounded())
        let alreadyRunning = workers.contains(id)
        if !alreadyRunning { workers.insert(id) }
        lock.unlock()
        if !alreadyRunning {
            DispatchQueue.global(qos: .userInitiated).async { drain(id) }
        }
        return true
    }

    /// Drains coalesced targets one packet at a time until none remain, so
    /// a fast swipe sends a steady stream of final values instead of a
    /// burst the monitor cannot keep up with.
    private static func drain(_ id: CGDirectDisplayID) {
        while true {
            lock.lock()
            let target = pending.removeValue(forKey: id)
            lock.unlock()
            guard let target, let service = service(for: id), let write = functions?.write else {
                lock.lock()
                workers.remove(id)
                let resumed = pending[id] != nil
                if resumed { workers.insert(id) }
                lock.unlock()
                if resumed { drain(id) }
                return
            }
            let maxValue = cachedMax(id)
            let raw = Int((Double(target) / 100 * Double(maxValue)).rounded())
            var packet: [UInt8] = [0x84, 0x03, 0x10, UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff), 0]
            packet[5] = packet[1] ^ packet[2] ^ packet[3] ^ packet[4] ^ 0xA8
            ioQueue.sync {
                packet.withUnsafeBufferPointer { buffer in
                    _ = write(service, 0x37, 0x51, buffer.baseAddress!, UInt32(packet.count))
                }
            }
            usleep(20_000)
        }
    }

    private static func cachedMax(_ id: CGDirectDisplayID) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return maxValues[id] ?? 100
    }

    /// DDC/CI "get VCP feature" round trip for brightness (0x10). The reply
    /// carries the feature's maximum then current value as big-endian
    /// 16-bit fields; a few retries cover sleepy monitors.
    private static func cString(_ bytes: [Int8]) -> String {
        String(decoding: bytes.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func read(_ id: CGDirectDisplayID) -> Double? {
        ioQueue.sync { readDirect(id) }
    }

    /// Runs on `ioQueue`; a write queued during the round trip wins over the
    /// stale reading instead of pulling the cache backwards.
    private static func readDirect(_ id: CGDirectDisplayID) -> Double? {
        guard let service = service(for: id), let pair = functions,
              let write = pair.write, let readFn = pair.read else { return nil }
        lock.lock()
        let startVersion = versions[id] ?? 0
        lock.unlock()
        let request: [UInt8] = [0x82, 0x01, 0x10, 0xAC]
        for _ in 0..<3 {
            var buffer = [UInt8](repeating: 0, count: 12)
            var wroteOK = false
            request.withUnsafeBufferPointer { req in
                wroteOK = write(service, 0x37, 0x51, req.baseAddress!, UInt32(request.count)) == 0
            }
            guard wroteOK else { usleep(20_000); continue }
            usleep(50_000)
            let bufferCount = UInt32(buffer.count)
            let readOK = buffer.withUnsafeMutableBufferPointer { buf in
                readFn(service, 0x37, 0x51, buf.baseAddress!, bufferCount) == 0
            }
            guard readOK, buffer[2] == 0x02, buffer[3] == 0x00, buffer[4] == 0x10 else {
                usleep(20_000)
                continue
            }
            let maxValue = Int(buffer[6]) << 8 | Int(buffer[7])
            let current = Int(buffer[8]) << 8 | Int(buffer[9])
            guard maxValue > 0 else { usleep(20_000); continue }
            lock.lock()
            if workers.contains(id) || pending[id] != nil || (versions[id] ?? 0) != startVersion {
                lock.unlock()
                return nil
            }
            maxValues[id] = maxValue
            levels[id] = Double(min(current, maxValue)) / Double(maxValue)
            let level = levels[id]
            lock.unlock()
            return level
        }
        return nil
    }

    private static func service(for id: CGDirectDisplayID) -> CFTypeRef? {
        lock.lock()
        let cached = services[id]
        lock.unlock()
        if let cached { return cached }
        guard let pair = functions, let infoFn = pair.info, let create = pair.create,
              let info = infoFn(id) as? [String: Any],
              let location = info["IODisplayLocation"] as? String,
              let entry = matchingEntry(location: location),
              let service = create(kCFAllocatorDefault, entry) else { return nil }
        IOObjectRelease(entry)
        lock.lock()
        if let raced = services[id] {
            lock.unlock()
            return raced
        }
        services[id] = service
        lock.unlock()
        return service
    }

    /// Finds the external display's `DCPAVServiceProxy` registry entry: walk
    /// the IOService plane for the entry at the display's location, then its
    /// children for the proxy marked `External`.
    private static func matchingEntry(location: String) -> io_service_t? {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(kIOMainPortDefault, kIOServicePlane, IOOptionBits(1), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var displayEntry: io_service_t = 0
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            if displayEntry == 0 {
                var pathBuffer = [Int8](repeating: 0, count: 1024)
                if IORegistryEntryGetPath(entry, kIOServicePlane, &pathBuffer) == KERN_SUCCESS,
                   cString(pathBuffer) == location {
                    displayEntry = entry
                    continue
                }
            } else {
                var nameBuffer = [Int8](repeating: 0, count: 128)
                let named = IORegistryEntryGetName(entry, &nameBuffer) == KERN_SUCCESS
                if named, cString(nameBuffer) == "DCPAVServiceProxy" {
                    let type = IORegistryEntryCreateCFProperty(entry, "IODisplayType" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
                    if type == nil || type == "External" {
                        if displayEntry != 0 { IOObjectRelease(displayEntry) }
                        return entry
                    }
                }
            }
            IOObjectRelease(entry)
        }
        if displayEntry != 0 { IOObjectRelease(displayEntry) }
        return nil
    }

    private static func builtinCanChange(_ id: CGDirectDisplayID) -> Bool {
        typealias CanChange = @convention(c) (UInt32) -> Bool
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let address = dlsym(framework, "DisplayServicesCanChangeBrightness") else { return false }
        let canChange = unsafeBitCast(address, to: CanChange.self)
        return canChange(id)
    }

    /// Current built-in panel level, or nil when unavailable. Only called
    /// from the blackout poll or guarded unlocked/awake refreshes, never at
    /// startup.
    static func builtinLevel(_ id: CGDirectDisplayID) -> Float? {
        typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let address = dlsym(framework, "DisplayServicesGetBrightness") else { return nil }
        let getBrightness = unsafeBitCast(address, to: GetBrightness.self)
        var value: Float = 0
        return getBrightness(id, &value) == 0 ? value : nil
    }

    private static func builtinSet(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let address = dlsym(framework, "DisplayServicesSetBrightness") else { return false }
        let setBrightness = unsafeBitCast(address, to: SetBrightness.self)
        return setBrightness(id, value) == 0
    }
}
