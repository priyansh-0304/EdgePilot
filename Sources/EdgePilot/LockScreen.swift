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
/// mute/unmute corner stay available. A probe (2027-01-02) showed raw
/// contacts are delivered while locked, CoreAudio volume and
/// DisplayServices brightness writes are accepted, and MediaRemote
/// commands work — but no HUD panel can be formed over the lock screen
/// (a fully-locked .screenSaver panel was invisible, and EdgePilot's own
/// .statusBar HUD does not appear there either; an early .statusBar
/// sighting was a panel displayed mostly before the lock took effect).
/// Continuous gestures therefore stay disabled while locked rather than
/// changing levels with no visual feedback; brightness additionally does
/// not visibly change the panel while locked (loginwindow holds it).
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
