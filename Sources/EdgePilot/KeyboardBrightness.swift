import Darwin
import Foundation
import ObjectiveC

/// Direct keyboard backlight control through CoreBrightness. Reading the real
/// level keeps the meter in sync at launch; setting is continuous, not keyed.
final class KeyboardBrightness {
    private typealias CopyIDs = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    private typealias GetLevel = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetLevel = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private typealias GetAuto = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    private typealias SetAuto = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool

    private var handle: UnsafeMutableRawPointer?
    private var klass: AnyClass?
    private var client: NSObject?
    private var keyboardID: UInt64?
    private var originalAuto: Bool?
    private var autoDisabled = false

    @discardableResult
    func start() -> Bool {
        guard handle == nil else { return keyboardID != nil }
        guard let handle = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW),
              let klass = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return false }
        let client = klass.init()
        guard let imp = method(klass, "copyKeyboardBacklightIDs"),
              let ids = unsafeBitCast(imp, to: CopyIDs.self)(client, NSSelectorFromString("copyKeyboardBacklightIDs"))?
                  .takeRetainedValue() as? [NSNumber],
              let first = ids.first else { return false }
        self.handle = handle
        self.klass = klass
        self.client = client
        keyboardID = first.uint64Value
        if let autoImp = method(klass, "isAutoBrightnessEnabledForKeyboard:") {
            originalAuto = unsafeBitCast(autoImp, to: GetAuto.self)(
                client, NSSelectorFromString("isAutoBrightnessEnabledForKeyboard:"), keyboardID!)
        }
        return true
    }

    func level() -> Double? {
        guard let client, let keyboardID, let klass,
              let imp = method(klass, "brightnessForKeyboard:") else { return nil }
        return Double(unsafeBitCast(imp, to: GetLevel.self)(
            client, NSSelectorFromString("brightnessForKeyboard:"), keyboardID))
    }

    /// Keeps a deliberate sub-1% desired level when the hardware reads 0
    /// (below 1% is sent as exact 0 because the firmware only lights a
    /// nonzero LED step). Real external changes are adopted.
    static func adoptedLevel(existing: Double?, live: Double) -> Double? {
        guard live.isFinite else { return nil }
        let clamped = min(1, max(0, live))
        if let existing, existing > 0, existing < 0.01, clamped < 0.001 {
            return nil
        }
        if let existing, abs(clamped - existing) <= 0.001 { return nil }
        return clamped
    }

    /// The actual LED level, as opposed to `level()`'s setpoint: during a
    /// fade the setpoint already reads the target while the backlight is
    /// still ramping.
    func backlightLevel() -> Double? {
        guard let client, let keyboardID, let klass,
              let imp = method(klass, "backlightLevelForKeyboard:") else { return nil }
        return Double(unsafeBitCast(imp, to: GetLevel.self)(
            client, NSSelectorFromString("backlightLevelForKeyboard:"), keyboardID))
    }

    private func disableAutoIfNeeded() {
        guard !autoDisabled, let client, let keyboardID, let klass,
              let autoImp = method(klass, "enableAutoBrightness:forKeyboard:") else { return }
        _ = unsafeBitCast(autoImp, to: SetAuto.self)(
            client, NSSelectorFromString("enableAutoBrightness:forKeyboard:"), false, keyboardID)
        autoDisabled = true
    }

    /// Set with an explicit fade speed (0 = no fade). Used by the edge
    /// swipe adjustment and the secondary toggle so the backlight steps
    /// immediately instead of ramping; `set` keeps the default fade.
    @discardableResult
    func setWithFade(_ value: Double, speed: Int32) -> Bool {
        guard let client, let keyboardID, let klass else { return false }
        disableAutoIfNeeded()
        guard let imp = method(klass, "setBrightness:fadeSpeed:commit:forKeyboard:") else {
            return set(value)
        }
        typealias SetFade = @convention(c) (AnyObject, Selector, Float, Int32, Bool, UInt64) -> Bool
        let clamped = min(1, max(0, value))
        let hardwareValue = clamped < 0.01 ? 0 : clamped
        return unsafeBitCast(imp, to: SetFade.self)(
            client, NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:"),
            Float(hardwareValue), speed, true, keyboardID)
    }

    @discardableResult
    func set(_ value: Double) -> Bool {
        guard let client, let keyboardID, let klass else { return false }
        // Auto brightness overrides a manual value, so take control once.
        disableAutoIfNeeded()
        guard let imp = method(klass, "setBrightness:forKeyboard:") else { return false }
        // The firmware shows its lowest LED step for any nonzero value, so
        // a sub-1% level still looks lit next to a 0% HUD readout. Only an
        // exact 0 is off; callers keep their own desired level to accumulate
        // through this dead zone.
        let clamped = min(1, max(0, value))
        let hardwareValue = clamped < 0.01 ? 0 : clamped
        return unsafeBitCast(imp, to: SetLevel.self)(
            client, NSSelectorFromString("setBrightness:forKeyboard:"),
            Float(hardwareValue), keyboardID)
    }

    func stop() {
        if autoDisabled, let originalAuto, let client, let keyboardID, let klass,
           let imp = method(klass, "enableAutoBrightness:forKeyboard:") {
            _ = unsafeBitCast(imp, to: SetAuto.self)(
                client, NSSelectorFromString("enableAutoBrightness:forKeyboard:"), originalAuto, keyboardID)
        }
        autoDisabled = false
        client = nil
        klass = nil
        keyboardID = nil
        if let handle { dlclose(handle) }
        self.handle = nil
    }

    private func method(_ cls: AnyClass, _ name: String) -> IMP? {
        let selector = NSSelectorFromString(name)
        guard let found = class_getInstanceMethod(cls, selector) else { return nil }
        return method_getImplementation(found)
    }
}
