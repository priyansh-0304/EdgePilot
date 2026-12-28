import CoreGraphics
import Foundation

enum LockScreenState {
    static func isLocked(session: [String: Any]?) -> Bool {
        (session?["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    static func isCurrentlyLocked() -> Bool {
        isLocked(session: CGSessionCopyCurrentDictionary() as? [String: Any])
    }
}

/// While the lock screen is up, only media transport and the silent
/// mute/unmute corner stay available. HUD panels cannot appear over the lock
/// screen, so continuous volume and brightness gestures are disabled there
/// rather than changing without visible feedback.
enum LockScreenPolicy {
    /// The 0% blackout cover cannot appear over the lock screen, so brightness
    /// is kept at or above the quietest visible level while locked.
    static let minimumBrightness = 0.01

    static func clampedBrightness(_ level: Double) -> Double {
        max(minimumBrightness, min(1, level))
    }

    static func allows(edge: EdgeAction) -> Bool {
        false
    }

    static func allows(secondary: SecondaryEdgeAction) -> Bool {
        switch secondary {
        // Silent/one-shot actions that need no visible HUD on the lock screen.
        case .playPause, .mute, .keyboardToggle: true
        default: false
        }
    }

    static func allows(corner: CornerAction) -> Bool {
        switch corner {
        // Mute/unmute is a silent toggle, so it stays usable without a HUD.
        case .volume, .previousTrack, .nextTrack, .playPause: true
        default: false
        }
    }
}
