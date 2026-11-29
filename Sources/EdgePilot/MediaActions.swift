import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import IOKit.hidsystem

/// Media control for the now-playing app. Browsers rarely accept MediaRemote
/// commands, so synthetic arrow keys are used when Accessibility is granted.
enum MediaActions {
    private typealias Send = @convention(c) (Int, Any?) -> Void

    nonisolated(unsafe) private static let remoteHandle = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
    private static let rewind15 = 12
    private static let forward15 = 13
    private static let nextTrack = 4
    private static let previousTrack = 5

    static var canPostKeys: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    @discardableResult
    static func scrub(forward: Bool) -> Bool {
        if canPostKeys {
            return post(frontmostIsBrowser ? (forward ? 124 : 123)
                        : Int(forward ? NX_KEYTYPE_FAST : NX_KEYTYPE_REWIND))
        }
        return sendRemote(forward ? forward15 : rewind15)
    }

    @discardableResult
    static func skip(forward: Bool) -> Bool {
        if canPostKeys {
            return post(Int(forward ? NX_KEYTYPE_NEXT : NX_KEYTYPE_PREVIOUS))
        }
        return sendRemote(forward ? nextTrack : previousTrack)
    }

    private static var frontmostIsBrowser: Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() else { return false }
        return ["chrome", "safari", "firefox", "brave", "opera", "edge"].contains { id.contains($0) }
    }

    private static func post(_ keyCode: Int) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: false) else { return false }
        down.post(tap: CGEventTapLocation(rawValue: 0)!)
        up.post(tap: CGEventTapLocation(rawValue: 0)!)
        return true
    }

    private static func sendRemote(_ command: Int) -> Bool {
        guard let remoteHandle, let symbol = dlsym(remoteHandle, "MRMediaRemoteSendCommand") else { return false }
        let function = unsafeBitCast(symbol, to: Send.self)
        function(command, nil)
        return true
    }
}
