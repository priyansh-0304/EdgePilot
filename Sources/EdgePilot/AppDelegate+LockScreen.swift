import AppKit
import CoreGraphics

extension AppDelegate {
    func startLockScreenMonitoring() {
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            center.addObserver(
                self,
                selector: #selector(screenLockStateChanged(_:)),
                name: Notification.Name(name),
                object: nil
            )
        }
        refreshScreenLockState()
    }

    @objc func screenLockStateChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.refreshScreenLockState()
        }
    }

    func refreshScreenLockState() {
        setScreenLocked(LockScreenState.isCurrentlyLocked())
    }

    func setScreenLocked(_ locked: Bool) {
        rawTouchMonitor.screenLocked = locked
        guard screenIsLocked != locked else { return }
        screenIsLocked = locked
        refreshSymbolArming()
        if locked {
            Log.lifecycle("Screen locked")
            cancelSymbolCapture()
            liveStrokeHUD.hide()
            // Drop pointer capture and any in-flight gesture; the lock
            // screen owns input now.
            releaseGatedGesture()
            clampBrightnessForLockScreen()
            lastHapticLevels.removeAll()
        } else {
            Log.lifecycle("Screen unlocked")
            levelHUD.releaseAll()
            // A wake that arrived while the lock screen was up queued one
            // fresh Auto-theme sample; take it now that the desktop is visible.
            attemptPendingWakeCapture()
            scheduleSystemRefresh(reason: "unlock")
        }
    }

    /// A 0% blackout cover must never sit over the lock screen. Dismiss it and
    /// raise any display that was at or below the blackout threshold to the
    /// 1% floor before the lock screen is shown.
    func clampBrightnessForLockScreen() {
        brightnessBlackout.dismiss()
        let floor = LockScreenPolicy.minimumBrightness
        var persistedDisplayLevels = false
        for (displayID, level) in displayLevels where level < floor {
            let clamped = LockScreenPolicy.clampedBrightness(level)
            if DisplayBrightness.set(displayID, clamped) {
                displayLevels[displayID] = clamped
                persistedDisplayLevels = true
                Log.lifecycle("Clamped display \(displayID) brightness to \(clamped) for lock screen")
            } else {
                Log.failure("Could not raise display \(displayID) brightness for lock screen")
            }
        }
        if currentBrightness < floor {
            let clamped = LockScreenPolicy.clampedBrightness(currentBrightness)
            let builtin = DisplayBrightness.activeDisplays().first(where: \.isBuiltin)
            if let builtin {
                if DisplayBrightness.set(builtin.id, clamped) {
                    Log.lifecycle("Clamped built-in display brightness to \(clamped) for lock screen")
                } else {
                    Log.failure("Could not raise built-in display brightness for lock screen")
                }
            }
            currentBrightness = clamped
            UserDefaults.standard.set(clamped, forKey: "edgePilotBrightness")
        }
        if persistedDisplayLevels {
            UserDefaults.standard.set(
                Dictionary(uniqueKeysWithValues: displayLevels.map { (String($0.key), $0.value) }),
                forKey: "edgePilotDisplayBrightness")
        }
        refreshChipMeters()
    }

    /// Failures while locked stay silent: no HUD can appear over the lock
    /// screen, and the usual permission hints are irrelevant there.
    func reportFailure(_ message: String, lockedMessage: String,
                       symbol: String, position: Edge) {
        if screenIsLocked {
            inputStatus.stringValue = lockedMessage
            Log.failure(lockedMessage)
        } else {
            reportFailure(message, symbol: symbol, position: position)
        }
    }
}
