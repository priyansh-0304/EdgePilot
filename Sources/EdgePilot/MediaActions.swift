import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import IOKit.hidsystem

/// Media control for the now-playing app. Browsers rarely accept MediaRemote
/// commands, so synthetic arrow keys are used when Accessibility is granted.
/// Tracks the scrub HUD slider during one swipe. Swipe distance maps to a
/// fraction of the track, like volume/brightness map distance to a level:
/// the slider moves on every delta (including momentum), while seek commands
/// are only sent once the pending visual movement reaches a small threshold.
struct MediaScrubPreview {
    private(set) var fraction: Double = 0.5
    private(set) var sentFraction: Double = 0.5

    mutating func reset(actual: Double?) {
        let seed = min(1, max(0, actual ?? 0.5))
        fraction = seed
        sentFraction = seed
    }

    /// Moves the slider by `delta` and returns the clamped movement applied.
    mutating func move(by delta: Double) -> Double {
        let before = fraction
        fraction = min(1, max(0, fraction + delta))
        return fraction - before
    }

    /// Signed visual movement owed to the player once it reaches `threshold`.
    /// Nil below the threshold. The caller commits what the player actually
    /// applied so coarse seek steps (5 s arrows) accumulate their remainder
    /// instead of drifting away from the slider.
    mutating func takeSeekDelta(threshold: Double = 0.05) -> Double? {
        let pending = fraction - sentFraction
        guard abs(pending) >= threshold else { return nil }
        return pending
    }

    mutating func commitSeek(applied delta: Double) {
        sentFraction = min(1, max(0, sentFraction + delta))
    }
}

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

    static var canPostKeys: Bool { AXIsProcessTrusted() }

    // Last position/duration reported by a scriptable player, updated
    // asynchronously after each scrub. `estimatedPosition` moves by each
    // queued ±15s seek immediately, so the HUD is right even while the
    // confirming query is still in flight; the next query result
    // reconciles it.
    nonisolated(unsafe) private static var cachedPosition: Double = 0
    nonisolated(unsafe) private static var cachedPositionDate = Date.distantPast
    nonisolated(unsafe) private static var cachedDuration: Double = 0
    nonisolated(unsafe) private static var estimatedPosition: Double?
    nonisolated(unsafe) private static var cachedPlayerName: String?
    nonisolated(unsafe) private static var refreshPending = false
    nonisolated(unsafe) private static var queuedTrackRefreshApp: String?
    nonisolated(unsafe) private static var cacheGeneration: UInt64 = 0

    /// Signed seconds actually seeked by the last successful `scrub` call
    /// (nil when the path taken has no measurable step, e.g. media keys).
    /// The scrub HUD accumulates this per swipe for its readout.
    nonisolated(unsafe) static var lastScrubSeconds: Double?

    // Same idea for browsers, whose seek slider is read through
    // Accessibility ("10 Minutes 37 Seconds of 26 Minutes 36 Seconds").
    // Arrow-key seeks move YouTube by 5s, which the estimate mirrors until
    // the next slider reading reconciles it.
    nonisolated(unsafe) private static var browserPosition: Double = 0
    nonisolated(unsafe) private static var browserPositionDate = Date.distantPast
    nonisolated(unsafe) private static var browserDuration: Double = 0
    nonisolated(unsafe) private static var browserEstimatedPosition: Double?
    nonisolated(unsafe) private static var browserPID: pid_t = 0
    nonisolated(unsafe) private static var browserRefreshPending = false
    nonisolated(unsafe) private static var queuedBrowserRefreshPID: pid_t?
    nonisolated(unsafe) private static var browserCacheGeneration: UInt64 = 0
    // The window title the reading came from. The same browser PID serves
    // every tab, so a title change (new video/site) invalidates the cache
    // immediately at the next scrub instead of after a timed expiry.
    nonisolated(unsafe) private static var browserTitle: String?
    nonisolated(unsafe) private static var lastTargetKey: String?

    /// Called on the main queue when a delayed position/duration reading
    /// lands, so a visible scrub HUD can show the reconciled time.
    nonisolated(unsafe) static var onTimeCacheUpdated: (() -> Void)?

    /// Advances a cached position by the time since it was read so the first
    /// estimate after a pause in scrubbing starts near the live position.
    static func projectedPosition(position: Double, updatedAt: Date, duration: Double,
                                  now: Date = Date()) -> Double {
        guard duration > 0 else { return max(0, position) }
        let elapsed = max(0, now.timeIntervalSince(updatedAt))
        return min(duration, max(0, position + elapsed))
    }

    private static var projectedTrackPosition: Double {
        projectedPosition(position: cachedPosition, updatedAt: cachedPositionDate,
                          duration: cachedDuration)
    }

    private static var projectedBrowserPosition: Double {
        projectedPosition(position: browserPosition, updatedAt: browserPositionDate,
                          duration: browserDuration)
    }

    /// Position/duration to display, for whichever kind of target is
    /// current: a scriptable player, or a browser with a slider reading.
    private static var displayedTime: (position: Double, duration: Double)? {
        if let target = mediaTarget {
            if !target.browser, let name = cachedPlayerName, cachedDuration > 0,
               scriptablePlayer(target.bundleID) == name {
                return (estimatedPosition ?? projectedTrackPosition, cachedDuration)
            }
            if target.browser, target.pid == browserPID, browserDuration > 0 {
                return (browserEstimatedPosition ?? projectedBrowserPosition, browserDuration)
            }
        }
        return nil
    }

    static var cachedFraction: Double? {
        guard let time = displayedTime else { return nil }
        return min(1, max(0, time.position / time.duration))
    }

    static var displayedDuration: Double? {
        displayedTime?.duration
    }

    static var cachedTimeText: String? {
        guard let time = displayedTime else { return nil }
        return "\(Self.formatTime(time.position)) / \(Self.formatTime(time.duration))"
    }

    private static func invalidateCache() {
        cacheGeneration &+= 1
        cachedPosition = 0
        cachedPositionDate = .distantPast
        cachedDuration = 0
        estimatedPosition = nil
        cachedPlayerName = nil
    }

    private static func invalidateBrowserCache() {
        browserCacheGeneration &+= 1
        browserPosition = 0
        browserPositionDate = .distantPast
        browserDuration = 0
        browserEstimatedPosition = nil
        browserPID = 0
        browserTitle = nil
    }

    /// Drops cached times when the media target changes (a different player
    /// or browser window), so switching back never revives an old track's
    /// position/duration.
    private static func noteTarget(
        _ target: (pid: pid_t, browser: Bool, bundleID: String, path: String)?
    ) {
        let key: String
        if let target {
            key = target.browser
                ? "browser:\(target.pid)"
                : "player:\(scriptablePlayer(target.bundleID) ?? target.bundleID)"
        } else {
            key = "none"
        }
        guard key != lastTargetKey else { return }
        lastTargetKey = key
        invalidateCache()
        invalidateBrowserCache()
    }

    static func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    /// Signed cumulative-seek readout for the unknown-duration scrub HUD
    /// (e.g. "+1:30" / "-0:45"), so the card shows what the swipe actually
    /// did instead of a progress bar seeded at an arbitrary mid-track.
    static func signedSeekText(_ seconds: Double) -> String {
        Int(abs(seconds).rounded()) == 0 ? "+0:00" : (seconds < 0 ? "-" : "+") + formatTime(abs(seconds))
    }

    static func requestAccess() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Seeks by a signed fraction of the current track (positive = forward)
    /// and returns the signed fraction actually applied, or nil on failure.
    /// Scriptable players and browsers use their known duration so swipe
    /// distance maps to the track proportional to the HUD slider; without a
    /// duration the previous fixed-step mapping is kept.
    @discardableResult
    static func scrub(byFraction delta: Double) -> Double? {
        lastScrubSeconds = nil
        let forward = delta > 0
        let fraction = abs(delta)
        let sign = forward ? 1.0 : -1.0
        let target = mediaTarget
        noteTarget(target)
        if let target {
            if target.browser {
                // Browser seeks report nothing back; never show a previous
                // player's stale position over them. The seek slider is
                // read back through Accessibility instead (below).
                invalidateCache()
                // Switching site/video changes the window title: drop the
                // old reading instantly so this scrub already targets the
                // current page, then refresh below replaces it.
                if browserWindowTitle(pid: target.pid) != browserTitle {
                    invalidateBrowserCache()
                }
                guard canPostKeys else { return nil }
                let knownDuration = browserPID == target.pid && browserDuration > 0
                    ? browserDuration : nil
                // Arrow keys seek in fixed 5 s steps; convert the requested
                // fraction of the track into that many presses, one batch at
                // a time so a fast swipe can cover a large part of a video.
                let presses: Int
                if let knownDuration {
                    presses = max(1, Int((fraction * knownDuration / 5).rounded()))
                } else {
                    presses = max(1, Int((fraction / 0.05).rounded()))
                }
                for _ in 0..<presses {
                    guard post(forward ? 124 : 123, to: target.pid) else { return nil }
                }
                let appliedSeconds = 5 * Double(presses)
                lastScrubSeconds = sign * appliedSeconds
                if browserPID == target.pid, browserDuration > 0 {
                    let base = browserEstimatedPosition ?? projectedBrowserPosition
                    let moved = base + sign * appliedSeconds
                    browserEstimatedPosition = min(browserDuration, max(0, moved))
                }
                scheduleBrowserRefresh(pid: target.pid)
                return sign * (knownDuration.map { appliedSeconds / $0 } ?? fraction)
            }
            if let player = scriptablePlayer(target.bundleID) {
                let knownDuration = cachedPlayerName == player && cachedDuration > 0
                    ? cachedDuration : nil
                let seconds = knownDuration.map { fraction * $0 } ?? fraction / 0.05 * 15
                let amount = max(1, Int(seconds.rounded()))
                if scriptScrub(player, amount: amount, forward: forward) {
                    lastScrubSeconds = sign * Double(amount)
                    return knownDuration.map { sign * Double(amount) / $0 } ?? (sign * fraction)
                }
                // Automation was denied; MediaRemote scrub is a no-op on this
                // macOS, so surface the missing permission instead.
                if automationDenied { return nil }
            }
        }
        let steps = min(10, max(1, Int((fraction / 0.05).rounded())))
        var sent = false
        var sentCount = 0
        for _ in 0..<steps where sendRemote(forward ? forward15 : rewind15) {
            sent = true
            sentCount += 1
        }
        if sent {
            lastScrubSeconds = sign * 15 * Double(sentCount)
            return sign * fraction
        }
        if canPostKeys {
            for _ in 0..<steps where postMediaKey(forward ? NX_KEYTYPE_FAST : NX_KEYTYPE_REWIND) {
                sent = true
            }
        }
        return sent ? sign * fraction : nil
    }

    @discardableResult
    static func skip(forward: Bool, lockSafe: Bool = false) -> Bool {
        // A new track/video invalidates position/duration until re-queried.
        invalidateCache()
        invalidateBrowserCache()
        if lockSafe {
            // Synthetic keys and Automation can't be used while the lock
            // screen owns input. Only the system now-playing command is safe.
            guard sendRemote(forward ? nextTrack : previousTrack) else { return false }
            Log.input("Skip via MediaRemote \(forward ? "next" : "previous") (lock screen)")
            return true
        }
        if let target = mediaTarget {
            // Browsers ignore MediaRemote next/previous. YouTube binds Shift+N
            // and Shift+P to the next and previous video in the queue.
            if target.browser {
                if canPostKeys, post(forward ? 45 : 35, to: target.pid, flags: .maskShift) {
                    Log.input("Skip via browser Shift+\(forward ? "N" : "P")")
                    return true
                }
            } else if let player = scriptablePlayer(target.bundleID),
                      scriptSkip(player, forward: forward) {
                scheduleTrackRefresh(player)
                return true
            }
        }
        if sendRemote(forward ? nextTrack : previousTrack) { return true }
        if canPostKeys, postMediaKey(forward ? NX_KEYTYPE_NEXT : NX_KEYTYPE_PREVIOUS) { return true }
        return false
    }

    /// Command to send for a known playback state. Pause (1) works
    /// everywhere; play (0) is ignored by Spotify, while toggle (2) starts
    /// playback there and in Music.
    static func playPauseCommand(isPlaying: Bool) -> Int {
        isPlaying ? pauseCommand : togglePlayPause
    }

    nonisolated(unsafe) private static var playPauseQueryPending = false
    private typealias AnyApplicationIsPlaying = @convention(c) (DispatchQueue, @convention(block) (Bool) -> Void) -> Void

    /// Asks MediaRemote whether anything is playing, then sends the right
    /// command. The state getter is gated, but the any-application getter is
    /// available (including on the lock screen) and its block callback is
    /// safe when typed as a block rather than a C function pointer.
    private static func mediaRemotePlayPause(lockSafe: Bool) -> Bool {
        guard let remoteHandle,
              let symbol = dlsym(remoteHandle, "MRMediaRemoteGetAnyApplicationIsPlaying") else {
            return sendRemote(togglePlayPause)
        }
        guard !playPauseQueryPending else { return true }
        playPauseQueryPending = true
        let query = unsafeBitCast(symbol, to: AnyApplicationIsPlaying.self)
        let completion: @convention(block) (Bool) -> Void = { playing in
            DispatchQueue.main.async {
                playPauseQueryPending = false
                let command = playPauseCommand(isPlaying: playing)
                guard sendRemote(command) else {
                    Log.failure("Play/pause MediaRemote command failed")
                    return
                }
                Log.input("Play/pause via MediaRemote \(command == pauseCommand ? "pause" : "toggle")\(lockSafe ? " (lock screen)" : "")")
            }
        }
        query(DispatchQueue.main, completion)
        return true
    }

    @discardableResult
    static func playPause(lockSafe: Bool = false) -> Bool {
        // Scriptable players give a real toggle, so no guessed state.
        if !lockSafe, let target = mediaTarget, !target.browser,
           let player = scriptablePlayer(target.bundleID),
           scriptPlayPause(player) {
            return true
        }
        if mediaRemotePlayPause(lockSafe: lockSafe) { return true }
        if !lockSafe, canPostKeys, postMediaKey(NX_KEYTYPE_PLAY) {
            Log.input("Play/pause via media key")
            return true
        }
        Log.failure(lockSafe ? "Play/pause unavailable on the lock screen"
                             : "Play/pause had no working media path")
        return false
    }

    private static var mediaTarget: (pid: pid_t, browser: Bool, bundleID: String, path: String)? {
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
        return (app.processIdentifier, browsers.contains { id.contains($0) }, id, app.bundleURL?.path ?? "")
    }

    // Icon for the app the HUD is about to scrub, so the meter identifies
    // its target (Spotify, Brave, …) by the app's own icon. Resolved at
    // most twice a second; scrubbing asks on every batch.
    nonisolated(unsafe) private static var iconCacheKey = ""
    nonisolated(unsafe) private static var iconCache: NSImage?
    nonisolated(unsafe) private static var iconCacheAt = Date.distantPast

    static var scrubTargetIcon: NSImage? {
        guard let target = mediaTarget else { return nil }
        let fresh = target.bundleID == iconCacheKey
            && Date().timeIntervalSince(iconCacheAt) < 0.75
        if !fresh {
            iconCacheKey = target.bundleID
            iconCacheAt = Date()
            iconCache = target.path.isEmpty ? nil : NSWorkspace.shared.icon(forFile: target.path)
        }
        return iconCache
    }

    /// Players that expose next/previous through AppleScript. Automation
    /// permission is granted on first use, one prompt per player.
    private static func scriptablePlayer(_ bundleID: String) -> String? {
        if bundleID.contains("com.apple.music") || bundleID.contains("itunes") { return "Music" }
        if bundleID.contains("spotify") { return "Spotify" }
        return nil
    }

    nonisolated(unsafe) private static var automationDenied = false
    private static let automationQueue = DispatchQueue(label: "com.edgepilot.automation")

    /// Apple events can block on a first-use permission prompt, so scripts run
    /// off the main thread, one at a time.
    private static func runScript(_ source: String, label: String) -> Bool {
        guard !automationDenied else { return false }
        automationQueue.async {
            // Never trigger Automation while the lock screen owns input.
            guard !LockScreenState.isCurrentlyLocked(),
                  let script = NSAppleScript(source: source) else { return }
            var error: NSDictionary?
            script.executeAndReturnError(&error)
            if let error {
                let code = error[NSAppleScript.errorNumber] as? Int ?? 0
                if code == -1743 {
                    automationDenied = true
                    Log.failure("Automation permission was denied")
                } else {
                    Log.failure("\(label) failed with \(code)")
                }
            } else {
                Log.input(label)
            }
        }
        return true
    }

    private static func scriptSkip(_ app: String, forward: Bool) -> Bool {
        let command = forward ? "next track" : "previous track"
        return runScript("tell application \"\(app)\" to \(command)",
                         label: "Skip via \(app) script")
    }

    private static func scriptScrub(_ app: String, amount: Int, forward: Bool) -> Bool {
        // Clamp at zero: a negative position errors and the seek is lost.
        let operation = forward ? "+" : "-"
        let source = """
        tell application "\(app)"
            set newPosition to (player position) \(operation) \(amount)
            if newPosition < 0 then set newPosition to 0
            set player position to newPosition
        end tell
        """
        let queued = runScript(source, label: "Scrub via \(app) script (\(amount)s)")
        if queued {
            let base = estimatedPosition ?? projectedTrackPosition
            let moved = max(0, base + (forward ? Double(amount) : -Double(amount)))
            estimatedPosition = cachedDuration > 0 ? min(moved, cachedDuration) : moved
            cachedPlayerName = app
            scheduleTrackRefresh(app)
        }
        return queued
    }

    /// Spotify reports duration in milliseconds; Music in seconds. Queries
    /// are coalesced and delayed briefly so the seek above has landed (and
    /// any further queued seeks ahead of this block have run) before the
    /// player is asked where it now is. A result is dropped if the cache was
    /// invalidated (target or track change) while the query was in flight.
    private static func scheduleTrackRefresh(_ app: String) {
        guard !automationDenied else { return }
        if refreshPending {
            queuedTrackRefreshApp = app
            return
        }
        refreshPending = true
        let generation = cacheGeneration
        let source = "tell application \"\(app)\" to return (player position as text) & \",\" & (duration of current track as text)"
        automationQueue.asyncAfter(deadline: .now() + 0.3) {
            var reading: (position: Double, duration: Double)?
            if !automationDenied, !LockScreenState.isCurrentlyLocked(),
               let script = NSAppleScript(source: source) {
                var error: NSDictionary?
                let result = script.executeAndReturnError(&error)
                if error == nil, let text = result.stringValue {
                    let parts = text.split(separator: ",").compactMap { Double($0) }
                    if parts.count == 2 {
                        reading = (parts[0], app == "Spotify" ? parts[1] / 1000 : parts[1])
                    }
                }
            }
            DispatchQueue.main.async {
                refreshPending = false
                if generation == cacheGeneration, let reading {
                    cachedPosition = reading.position
                    cachedPositionDate = Date()
                    cachedDuration = reading.duration
                    cachedPlayerName = app
                    estimatedPosition = nil
                    onTimeCacheUpdated?()
                }
                if let queued = queuedTrackRefreshApp {
                    queuedTrackRefreshApp = nil
                    scheduleTrackRefresh(queued)
                }
            }
        }
    }

    /// Read the browser seek slider's spoken value through Accessibility
    /// and parse out position/duration. Coalesced and delayed like the
    /// scriptable refresh so rapid seeks don't walk the tree constantly.
    /// Readings are dropped if the cache was invalidated or the window title
    /// changed mid-query (tab/video switch).
    private static func scheduleBrowserRefresh(pid: pid_t) {
        guard canPostKeys else { return }
        if browserRefreshPending {
            queuedBrowserRefreshPID = pid
            return
        }
        browserRefreshPending = true
        let generation = browserCacheGeneration
        automationQueue.asyncAfter(deadline: .now() + 0.15) {
            var reading: (position: Double, duration: Double, title: String?)?
            if !LockScreenState.isCurrentlyLocked(), let title = browserWindowTitle(pid: pid) {
                if let seek = queryBrowserSeek(pid: pid),
                   browserWindowTitle(pid: pid) == title {
                    reading = (seek.position, seek.duration, title)
                }
            }
            DispatchQueue.main.async {
                browserRefreshPending = false
                if generation == browserCacheGeneration, let reading {
                    browserPosition = reading.position
                    browserPositionDate = Date()
                    browserDuration = reading.duration
                    browserPID = pid
                    browserEstimatedPosition = nil
                    browserTitle = reading.title
                    onTimeCacheUpdated?()
                }
                if let queued = queuedBrowserRefreshPID {
                    queuedBrowserRefreshPID = nil
                    scheduleBrowserRefresh(pid: queued)
                }
            }
        }
    }

    private static func browserWindowTitle(pid: pid_t) -> String? {
        let axApp = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }

    private static func queryBrowserSeek(pid: pid_t) -> (position: Double, duration: Double)? {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.5)
        func copy(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success ? value : nil
        }
        // One batched IPC for the four attributes the walk needs, instead
        // of four round trips per element — the difference between a
        // sub-second skim and a multi-second crawl of a browser tree.
        let wantedAttributes = [kAXRoleAttribute, kAXTitleAttribute,
                                kAXDescriptionAttribute, kAXValueAttribute] as CFArray
        func attributes(of element: AXUIElement) -> [String: String] {
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, wantedAttributes, [], &values) == .success,
                  let list = values as? [Any] else { return [:] }
            var result: [String: String] = [:]
            let keys = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
            for (index, key) in keys.enumerated() where index < list.count {
                if let text = list[index] as? String { result[key] = text }
            }
            return result
        }
        guard let windowRef = copy(axApp, kAXFocusedWindowAttribute) else { return nil }
        let window = windowRef as! AXUIElement
        var result: (position: Double, duration: Double)?
        var visited = 0
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard result == nil, visited < 6000, depth <= 40 else { return }
            visited += 1
            let attrs = attributes(of: element)
            if attrs[kAXRoleAttribute] == "AXSlider",
               (attrs[kAXTitleAttribute] ?? "").lowercased().contains("seek"),
               let value = attrs[kAXValueAttribute],
               let parsed = parseSeekValue(value) {
                result = parsed
                return
            }
            for child in (copy(element, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                walk(child, depth + 1)
                if result != nil { return }
            }
        }
        walk(window, 0)
        return result
    }

    /// Parses "10 Minutes 37 Seconds of 26 Minutes 36 Seconds" (and the
    /// colon forms some players use) into (position, duration) seconds.
    private static func parseSeekValue(_ value: String) -> (position: Double, duration: Double)? {
        guard let separator = value.range(of: " of ", options: .backwards) else { return nil }
        let currentText = value[..<separator.lowerBound]
        let durationText = value[separator.upperBound...]
        guard let position = parseSpokenTime(currentText) ?? parseColonTime(currentText),
              let duration = parseSpokenTime(durationText) ?? parseColonTime(durationText),
              duration > 0 else { return nil }
        return (position, duration)
    }

    private static func parseSpokenTime(_ text: Substring) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: "(\\d+)\\s*(Hours?|Minutes?|Seconds?)") else { return nil }
        let nsText = text as NSString
        let matches = regex.matches(in: String(text), range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return nil }
        var total = 0.0
        for match in matches {
            guard let number = Double(nsText.substring(with: match.range(at: 1))) else { continue }
            let unit = nsText.substring(with: match.range(at: 2)).lowercased()
            total += number * (unit.hasPrefix("hour") ? 3600 : unit.hasPrefix("min") ? 60 : 1)
        }
        return total
    }

    private static func parseColonTime(_ text: Substring) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: "\\d+:\\d{2}(?::\\d{2})?") else { return nil }
        let nsText = text as NSString
        guard let match = regex.firstMatch(in: String(text), range: NSRange(location: 0, length: nsText.length))
        else { return nil }
        let parts = nsText.substring(with: match.range).split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2 || parts.count == 3 else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    private static func scriptPlayPause(_ app: String) -> Bool {
        runScript("tell application \"\(app)\" to playpause",
                  label: "Play/pause via \(app) script")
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
