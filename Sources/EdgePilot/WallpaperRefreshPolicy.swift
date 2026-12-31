import Foundation

/// Capture gating for the Auto theme across sleep, dark wake and the lock
/// screen. Captures cannot see the desktop while the display is asleep or the
/// screen is locked, so triggers are remembered and resolved once macOS shows
/// the real desktop again.
enum WallpaperRefreshPolicy {
    static func shouldDeferCapture(displayAsleep: Bool, screenLocked: Bool) -> Bool {
        displayAsleep || screenLocked
    }

    /// Identity checks keep unchanged wallpapers from being captured again,
    /// but a live-wallpaper overlay changes pixels with no file change, so
    /// its identity must not suppress a sample.
    static func shouldSkipForUnchangedIdentity(onlyIfChanged: Bool,
                                               hasFullDisplayOverlay: Bool,
                                               identityMatches: Bool) -> Bool {
        onlyIfChanged && !hasFullDisplayOverlay && identityMatches
    }

    /// A sample after wake or on a live overlay is taken fresh rather than
    /// replaying a cached seed.
    static func shouldBypassSeedCache(afterWake: Bool, hasFullDisplayOverlay: Bool) -> Bool {
        afterWake || hasFullDisplayOverlay
    }

    /// A shared-cache seed that already matches the palette on screen proves
    /// nothing about the current picture: legacy entries written by the
    /// match-discard path map the old seed onto a new identity, and replaying
    /// one would mark the new picture sampled without ever capturing it.
    /// Only a differing cached seed is safe to replay without a fresh sample.
    static func shouldReuseSharedCachedSeed(matchesCurrentPalette: Bool) -> Bool {
        !matchesCurrentPalette
    }

    /// A wake or explicit wallpaper refresh that lands on a full-screen Space
    /// cannot sample the desktop, so it must stay queued for the next desktop
    /// Space. Ordinary periodic checks in full screen are just dropped.
    static func shouldQueuePendingCapture(force: Bool, afterWake: Bool,
                                          spaceAllowsSampling: Bool) -> Bool {
        (force || afterWake) && !spaceAllowsSampling
    }
}

/// Tracks a wake that still owes one fresh wallpaper sample. Wake notifications
/// can arrive during dark wake or while the lock screen is up; the pending
/// sample stays queued until the display is awake and unlocked.
struct WallpaperWakeState {
    static let maxRetries = 2

    private(set) var pendingFreshCapture = false
    private(set) var retriesRemaining = 0

    mutating func noteWake() {
        pendingFreshCapture = true
        retriesRemaining = Self.maxRetries
    }

    mutating func markPending() {
        pendingFreshCapture = true
    }

    mutating func takePendingCapture(displayAsleep: Bool, screenLocked: Bool) -> Bool {
        guard pendingFreshCapture, !displayAsleep, !screenLocked else { return false }
        pendingFreshCapture = false
        return true
    }

    mutating func consumeRetry() -> Bool {
        guard retriesRemaining > 0 else { return false }
        retriesRemaining -= 1
        return true
    }

    mutating func markCaptureSucceeded() {
        // Only clear the retry allowance; a newer wake that arrived while
        // this capture was in flight stays pending.
        retriesRemaining = 0
    }
}
