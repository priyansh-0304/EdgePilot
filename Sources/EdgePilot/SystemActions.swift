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
        if let value = read(kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain) {
            return value
        }
        if let left = read(kAudioDevicePropertyVolumeScalar, element: 1),
           let right = read(kAudioDevicePropertyVolumeScalar, element: 2) {
            return (left + right) / 2
        }
        return read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                    element: kAudioObjectPropertyElementMain)
    }

    static func setVolume(_ value: Double) -> Bool {
        guard let device = defaultOutputDevice() else { return false }

        var scalar = Float(min(1, max(0, value)))

        // Audio devices expose volume at different channel elements. Prefer the
        // device's master control, then fall back to an output channel.
        func setVolume(element: AudioObjectPropertyElement) -> Bool {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(device, &address) else { return false }
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr,
                  settable.boolValue else { return false }
            return AudioObjectSetPropertyData(device, &address, 0, nil,
                                              UInt32(MemoryLayout<Float>.size), &scalar) == noErr
        }
        if setVolume(element: kAudioObjectPropertyElementMain) { return true }
        let leftSet = setVolume(element: 1)
        let rightSet = setVolume(element: 2)
        if leftSet || rightSet { return true }

        // A few devices expose only the virtual master volume property.
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &virtualAddress) else { return false }
        var virtualSettable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &virtualAddress, &virtualSettable) == noErr,
              virtualSettable.boolValue else { return false }
        return AudioObjectSetPropertyData(device, &virtualAddress, 0, nil,
                                          UInt32(MemoryLayout<Float>.size), &scalar) == noErr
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
