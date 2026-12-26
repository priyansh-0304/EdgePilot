import AudioToolbox
import CoreGraphics
import Darwin

enum SystemActions {
    nonisolated(unsafe) private static var inputBeforeMute: Float = 0.5

    /// The default output device, or nil when CoreAudio has none.
    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr, device != 0 else { return nil }
        return device
    }

    /// Reads the live output level so the meter matches the system at launch.
    static func currentVolume() -> Double? {
        guard let device = defaultOutputDevice() else { return nil }
        func read(_ selector: AudioObjectPropertySelector,
                  element: AudioObjectPropertyElement) -> Double? {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(device, &address) else { return nil }
            var value: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
            return Double(value)
        }
        let scalar: Double?
        if let value = read(kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain) {
            scalar = value
        } else if let left = read(kAudioDevicePropertyVolumeScalar, element: 1),
                  let right = read(kAudioDevicePropertyVolumeScalar, element: 2) {
            scalar = (left + right) / 2
        } else {
            scalar = read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                          element: kAudioObjectPropertyElementMain)
        }
        guard let scalar else { return nil }
        return logicalVolume(fromHardware: Float(scalar), device: device)
    }

    /// Bluetooth stacks quantise absolute volume (macOS's own volume keys step
    /// in 1/16ths). On a plain 0-1 scalar the bottom 1-3% round to mute, so the
    /// HUD promised sound while the earbuds were silent. Map logical 1...100%
    /// onto the audible range 1/16...1 for those devices; 0 stays true mute.
    private static let bluetoothAudibleFloor: Float = 1.0 / 16.0

    private static func usesAudibleFloor(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else {
            return false
        }
        return transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    /// Logical level (0...1, 1% = 0.01) to the scalar written to CoreAudio.
    static func hardwareVolume(forLogical level: Double, quantized: Bool) -> Float {
        let logical = Float(min(1, max(0, level)))
        guard quantized else { return logical }
        guard logical >= 0.01 else { return 0 }
        let floor = bluetoothAudibleFloor
        return min(1, floor + (logical - 0.01) / 0.99 * (1 - floor))
    }

    /// Device scalar read back from CoreAudio to the logical level shown.
    static func logicalVolume(fromHardware scalar: Float, quantized: Bool) -> Double {
        let hardware = min(1, max(0, scalar))
        guard quantized else { return Double(hardware) }
        guard hardware > 0 else { return 0 }
        let floor = bluetoothAudibleFloor
        let logical = 0.01 + max(0, hardware - floor) / (1 - floor) * 0.99
        return Double(min(1, max(0.01, logical)))
    }

    private static func hardwareVolume(forLogical level: Double, device: AudioDeviceID) -> Float {
        hardwareVolume(forLogical: level, quantized: usesAudibleFloor(device))
    }

    private static func logicalVolume(fromHardware scalar: Float, device: AudioDeviceID) -> Double {
        logicalVolume(fromHardware: scalar, quantized: usesAudibleFloor(device))
    }

    /// Resolved write path for a device's output volume: master if it exists,
    /// otherwise both channels, otherwise the virtual main property.
    private struct VolumeControl {
        var selector: AudioObjectPropertySelector
        var elements: [AudioObjectPropertyElement]
    }

    private static let volumeLock = NSLock()
    nonisolated(unsafe) private static var volumeControls: [AudioDeviceID: VolumeControl] = [:]
    nonisolated(unsafe) private static var pendingVolume: (device: AudioDeviceID, value: Float)?
    nonisolated(unsafe) private static var volumeDraining = false
    private static let volumeQueue = DispatchQueue(label: "com.priyansh.edgepilot.volume",
                                                   qos: .userInitiated)

    /// Applies the level on a background queue, keeping only the newest
    /// target. A CoreAudio write costs ~5 ms (two channel elements), which on
    /// the main thread made fast volume swipes skip values while the HUD and
    /// haptics waited. Brightness never hit this because its panel write is a
    /// single fast call.
    static func setVolume(_ value: Double) -> Bool {
        guard let device = defaultOutputDevice(),
              volumeControl(for: device) != nil else { return false }
        let scalar = hardwareVolume(forLogical: value, device: device)
        volumeLock.lock()
        pendingVolume = (device, scalar)
        let start = !volumeDraining
        if start { volumeDraining = true }
        volumeLock.unlock()
        if start { volumeQueue.async { drainVolume() } }
        return true
    }

    private static func volumeControl(for device: AudioDeviceID) -> VolumeControl? {
        volumeLock.lock()
        let cached = volumeControls[device]
        volumeLock.unlock()
        if let cached { return cached }

        func settable(_ selector: AudioObjectPropertySelector,
                      _ element: AudioObjectPropertyElement) -> Bool {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(device, &address) else { return false }
            var flag = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &address, &flag) == noErr else { return false }
            return flag.boolValue
        }

        let scalar = kAudioDevicePropertyVolumeScalar
        let resolved: VolumeControl?
        if settable(scalar, kAudioObjectPropertyElementMain) {
            resolved = VolumeControl(selector: scalar,
                                     elements: [kAudioObjectPropertyElementMain])
        } else {
            let channels = [AudioObjectPropertyElement(1), AudioObjectPropertyElement(2)]
                .filter { settable(scalar, $0) }
            if !channels.isEmpty {
                resolved = VolumeControl(selector: scalar, elements: channels)
            } else if settable(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                               kAudioObjectPropertyElementMain) {
                resolved = VolumeControl(
                    selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                    elements: [kAudioObjectPropertyElementMain])
            } else {
                resolved = nil
            }
        }
        if let resolved {
            volumeLock.lock()
            volumeControls[device] = resolved
            volumeLock.unlock()
        }
        return resolved
    }

    private static func drainVolume() {
        while true {
            volumeLock.lock()
            guard let (device, value) = pendingVolume else {
                volumeDraining = false
                volumeLock.unlock()
                return
            }
            pendingVolume = nil
            volumeLock.unlock()
            guard let control = volumeControl(for: device) else { continue }
            applyVolume(value, to: device, control: control)
        }
    }

    private static func applyVolume(_ value: Float, to device: AudioDeviceID,
                                    control: VolumeControl) {
        var scalar = value
        var applied = false
        for element in control.elements {
            var address = AudioObjectPropertyAddress(
                mSelector: control.selector,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectSetPropertyData(device, &address, 0, nil,
                                          UInt32(MemoryLayout<Float>.size), &scalar) == noErr {
                applied = true
            }
        }
        if !applied {
            // The device layout changed under us; resolve it again next time.
            volumeLock.lock()
            volumeControls.removeValue(forKey: device)
            volumeLock.unlock()
        }
    }

    struct OutputDevice {
        var id: AudioDeviceID
        var name: String
        var transportType: UInt32
    }

    /// Called off-main when the system default output device changes (device
    /// plugged in, AirPods connected, user picked another in Settings).
    nonisolated(unsafe) static var onDefaultOutputDeviceChanged: (() -> Void)?

    nonisolated(unsafe) private static var defaultOutputListenerInstalled = false

    static func installDefaultOutputListener() {
        guard !defaultOutputListenerInstalled else { return }
        defaultOutputListenerInstalled = true
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { _, _ in
            onDefaultOutputDeviceChanged?()
        }
    }

    /// Every output-capable device, in CoreAudio order.
    static func outputDevices() -> [OutputDevice] {
        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devicesSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, 0, nil, &devicesSize) == noErr,
              devicesSize > 0 else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(devicesSize) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, 0, nil, &devicesSize, &devices) == noErr else { return [] }
        return devices.compactMap { id in
            // Only devices with at least one output channel can be picked.
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return nil }
            var buffer = [UInt8](repeating: 0, count: Int(size))
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &buffer) == noErr else { return nil }
            let channels = buffer.withUnsafeBytes { bytes -> Int in
                let list = bytes.baseAddress!.assumingMemoryBound(to: AudioBufferList.self).pointee
                let buffersOffset = MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!
                let buffers = UnsafeRawPointer(bytes.baseAddress!).advanced(by: buffersOffset)
                    .assumingMemoryBound(to: AudioBuffer.self)
                return (0..<Int(list.mNumberBuffers)).reduce(0) { $0 + Int(buffers.advanced(by: $1).pointee.mNumberChannels) }
            }
            guard channels > 0 else { return nil }

            func string(_ selector: AudioObjectPropertySelector) -> String? {
                var propAddress = AudioObjectPropertyAddress(
                    mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain)
                var value: CFString?
                var dataSize = UInt32(MemoryLayout<CFString?>.size)
                let status = withUnsafeMutablePointer(to: &value) { pointer in
                    AudioObjectGetPropertyData(id, &propAddress, 0, nil, &dataSize, UnsafeMutableRawPointer(pointer))
                }
                guard status == noErr, let value else { return nil }
                return value as String
            }
            let name = string(kAudioDevicePropertyDeviceNameCFString) ?? "Audio output"
            let transport: UInt32 = {
                var propAddress = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain)
                var value: UInt32 = 0
                var dataSize = UInt32(MemoryLayout<UInt32>.size)
                guard AudioObjectGetPropertyData(id, &propAddress, 0, nil, &dataSize, &value) == noErr else { return 0 }
                return value
            }()
            return OutputDevice(id: id, name: name, transportType: transport)
        }
    }

    static func currentOutputDevice() -> OutputDevice? {
        guard let id = defaultOutputDevice() else { return nil }
        return outputDevices().first(where: { $0.id == id })
            ?? OutputDevice(id: id, name: "Audio output", transportType: 0)
    }

    @discardableResult
    static func setDefaultOutputDevice(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &deviceID) == noErr
    }

    /// Toggles the default input level. Returns the new muted state, or nil
    /// when the input device has no scalar volume control.
    static func toggleInputMute() -> Bool? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr, device != 0 else { return nil }

        func volume(element: AudioObjectPropertyElement) -> (value: Float, settable: Bool)? {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(device, &address) else { return nil }
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr else { return nil }
            var value: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
            return (value, settable.boolValue)
        }

        let element = [kAudioObjectPropertyElementMain, 1, 2].first { volume(element: $0)?.settable == true }
        guard let element, let current = volume(element: element)?.value else { return nil }

        let muted = current > 0.001
        let target: Float = muted ? 0 : (inputBeforeMute > 0.001 ? inputBeforeMute : 0.5)
        if muted { inputBeforeMute = current }

        var writeAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: element
        )
        var value = target
        guard AudioObjectSetPropertyData(device, &writeAddress, 0, nil,
                                         UInt32(MemoryLayout<Float>.size), &value) == noErr else { return nil }
        return muted
    }

    static func setScreenBrightness(_ value: Double) -> Bool {
        typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
        typealias CanChangeBrightness = @convention(c) (UInt32) -> Bool

        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW) else { return false }
        defer { dlclose(framework) }
        guard let setAddress = dlsym(framework, "DisplayServicesSetBrightness"),
              let canAddress = dlsym(framework, "DisplayServicesCanChangeBrightness") else { return false }
        let setBrightness = unsafeBitCast(setAddress, to: SetBrightness.self)
        let canChange = unsafeBitCast(canAddress, to: CanChangeBrightness.self)

        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return false }
        guard let display = displays.sorted().first(where: canChange) else { return false }
        return setBrightness(display, Float(min(1, max(0, value)))) == 0
    }

}
