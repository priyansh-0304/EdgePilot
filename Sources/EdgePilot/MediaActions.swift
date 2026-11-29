import AppKit
import ApplicationServices
import CoreGraphics
import IOKit.hidsystem

/// Special-key posting for the actions that have no public setter. Posting to
/// the HID tap requires Accessibility; the UI checks this before using them.
enum MediaActions {
    static var canPost: Bool { AXIsProcessTrusted() }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private static func post(_ keyType: Int) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(Int(keyType)), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(Int(keyType)), keyDown: false) else { return false }
        down.post(tap: CGEventTapLocation(rawValue: 0)!)
        up.post(tap: CGEventTapLocation(rawValue: 0)!)
        return true
    }

    static func keyboardLight(up: Bool) -> Bool {
        post(Int(up ? NX_KEYTYPE_ILLUMINATION_UP : NX_KEYTYPE_ILLUMINATION_DOWN))
    }

    static func scrub(forward: Bool) -> Bool {
        post(Int(forward ? NX_KEYTYPE_FAST : NX_KEYTYPE_REWIND))
    }

    static func skip(forward: Bool) -> Bool {
        post(Int(forward ? NX_KEYTYPE_NEXT : NX_KEYTYPE_PREVIOUS))
    }
}
