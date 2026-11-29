import Darwin
import Foundation

/// Media commands sent through MediaRemote. This reaches the system's current
/// now-playing app without posting synthetic key events or asking for
/// Accessibility permission.
enum MediaActions {
    private typealias Send = @convention(c) (Int, Any?) -> Void

    nonisolated(unsafe) private static let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
    private static let rewind15 = 12
    private static let forward15 = 13
    private static let nextTrack = 4
    private static let previousTrack = 5

    @discardableResult
    static func scrub(forward: Bool) -> Bool {
        send(forward ? forward15 : rewind15)
    }

    @discardableResult
    static func skip(forward: Bool) -> Bool {
        send(forward ? nextTrack : previousTrack)
    }

    private static func send(_ command: Int) -> Bool {
        guard let handle, let symbol = dlsym(handle, "MRMediaRemoteSendCommand") else { return false }
        let function = unsafeBitCast(symbol, to: Send.self)
        function(command, nil)
        return true
    }
}
