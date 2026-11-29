import AudioToolbox
import CoreGraphics
import Darwin

enum SystemActions {
    static func setVolume(_ value: Double) -> Bool {
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var deviceSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, 0, nil,
                                         &deviceSize, &device) == noErr, device != 0 else { return false }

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
