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
    private static let togglePlayPause = 2
    private static let pauseCommand = 1

    /// The state getter is gated, so this is the last state we asked for.
    nonisolated(unsafe) private static var assumedPlaying = true

    static var canPostKeys: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @discardableResult
    static func scrub(forward: Bool) -> Bool {
        if canPostKeys, let target = mediaTarget, target.browser {
            return post(forward ? 124 : 123, to: target.pid)
        }
        if sendRemote(forward ? forward15 : rewind15) { return true }
        if canPostKeys, postMediaKey(forward ? NX_KEYTYPE_FAST : NX_KEYTYPE_REWIND) { return true }
        return false
    }

    @discardableResult
    static func skip(forward: Bool) -> Bool {
        // Browsers ignore MediaRemote next/previous. YouTube binds Shift+N and
        // Shift+P to the next and previous video in the queue.
        if canPostKeys, let target = mediaTarget, target.browser {
            if post(forward ? 45 : 35, to: target.pid, flags: .maskShift) {
                Log.input("Skip via browser Shift+\(forward ? "N" : "P")")
                return true
            }
        }
        if sendRemote(forward ? nextTrack : previousTrack) { return true }
        if canPostKeys, postMediaKey(forward ? NX_KEYTYPE_NEXT : NX_KEYTYPE_PREVIOUS) { return true }
        return false
    }

    @discardableResult
    static func playPause() -> Bool {
        // Synthetic media keys are ignored on current macOS. The now-playing
        // state getter is gated too, so track the last command we sent.
        // Pause (1) works everywhere; play (0) is ignored by Spotify, but
        // toggle (2) starts playback there and in Music.
        if let target = mediaTarget, target.browser, sendRemote(togglePlayPause) {
            Log.input("Play/pause via MediaRemote toggle (browser)")
            return true
        }
        let command = assumedPlaying ? pauseCommand : togglePlayPause
        assumedPlaying.toggle()
        if sendRemote(command) {
            Log.input("Play/pause via MediaRemote \(command == pauseCommand ? "pause" : "toggle")")
            return true
        }
        if canPostKeys, postMediaKey(NX_KEYTYPE_PLAY) {
            Log.input("Play/pause via media key")
            return true
        }
        Log.failure("Play/pause had no working media path")
        return false
    }

    private static var mediaTarget: (pid: pid_t, browser: Bool)? {
        let running = NSWorkspace.shared.runningApplications
        let browsers = ["brave", "chrome", "safari", "firefox", "opera", "edge"]
        let players = ["spotify", "music", "itunes", "vlc"]
        func first(_ names: [String]) -> NSRunningApplication? {
            for name in names {
                if let app = running.first(where: { ($0.bundleIdentifier?.lowercased() ?? "").contains(name) }) {
                    return app
                }
            }
            return nil
        }
        let active = running.first { $0.isActive && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
        guard let app = active ?? first(players) ?? first(browsers) else { return nil }
        let id = app.bundleIdentifier?.lowercased() ?? ""
        return (app.processIdentifier, browsers.contains { id.contains($0) })
    }

    /// NX key types are media-key identifiers, not virtual key codes. Posting
    /// them as CGKeyCode typed "2" and "3" instead of seeking.
    private static func postMediaKey(_ keyType: Int32) -> Bool {
        // Media keys need a down and an up event. Play/pause in particular is
        // ignored when only the down half is posted.
        func send(flags: Int) -> Bool {
            let data1 = (Int(keyType) << 16) | (flags << 8)
            guard let event = NSEvent.otherEvent(with: .systemDefined,
                                                 location: .zero,
                                                 // NX key phase is encoded in data1, not modifier flags.
                                                 modifierFlags: [],
                                                 timestamp: 0,
                                                 windowNumber: 0,
                                                 context: nil,
                                                 subtype: 8,
                                                 data1: data1,
                                                 data2: -1),
                  let cgEvent = event.cgEvent else { return false }
            cgEvent.post(tap: .cghidEventTap)
            return true
        }
        return send(flags: 0xa00) && send(flags: 0xb00)
    }

    private static func post(_ keyCode: Int, to pid: pid_t? = nil, flags: CGEventFlags = []) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        if let pid {
            down.postToPid(pid)
            up.postToPid(pid)
        } else {
            down.post(tap: CGEventTapLocation(rawValue: 0)!)
            up.post(tap: CGEventTapLocation(rawValue: 0)!)
        }
        return true
    }

    private static func sendRemote(_ command: Int) -> Bool {
        guard let remoteHandle, let symbol = dlsym(remoteHandle, "MRMediaRemoteSendCommand") else { return false }
        let function = unsafeBitCast(symbol, to: Send.self)
        function(command, nil)
        return true
    }
}
