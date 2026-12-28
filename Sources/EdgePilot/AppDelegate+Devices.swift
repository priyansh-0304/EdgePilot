import AppKit
import QuartzCore

extension AppDelegate {
    func refreshOutputDeviceInfo() {
        if let device = SystemActions.currentOutputDevice() {
            currentOutputName = device.name
            currentOutputSymbol = Self.outputSymbol(for: device)
        }
        if let volume = SystemActions.currentVolume() {
            currentVolume = volume
        }
    }

    /// Keeps the cached level, persistence, chip meters, and a visible volume
    /// HUD in step with the Mac's own volume/mute keys or Control Center.
    func applyExternalOutputVolume(_ live: Double) {
        guard let volume = SystemActions.externallyChangedVolume(current: currentVolume,
                                                                 live: live) else { return }
        currentVolume = volume
        UserDefaults.standard.set(volume, forKey: "edgePilotVolume")
        refreshChipMeters()
        guard !screenIsLocked else { return }
        let symbol = volume <= 0.001 ? "speaker.slash.fill" : currentOutputSymbol
        levelHUD.refreshVolume(symbol: symbol, value: volume)
    }

    @objc func refreshDevicesPage() {
        rebuildSettingsPreservingScroll()
    }

    @objc func switchAudioOutputFromDevices() {
        switchAudioOutput(position: volumeControlEdge)
        rebuildSettingsPreservingScroll()
    }

    @objc func useAudioOutput(_ sender: NSButton) {
        let devices = SystemActions.outputDevices()
        guard devices.indices.contains(sender.tag) else { return }
        let device = devices[sender.tag]
        guard SystemActions.setDefaultOutputDevice(device.id) else {
            reportFailure("Could not switch audio output", symbol: currentOutputSymbol, position: volumeControlEdge)
            return
        }
        refreshOutputDeviceInfo()
        levelHUD.show(symbol: currentOutputSymbol, value: currentVolume, position: volumeControlEdge, kind: .volume)
        rebuildSettingsPreservingScroll()
        Log.lifecycle("Switched audio output to \(device.name)")
    }

    static func audioTransportLabel(_ transport: UInt32) -> String {
        switch transport {
        case 0x626c7565: return "Bluetooth"
        case 0x62626c74: return "Built-in"
        case 0x75736220: return "USB"
        case 0x68646d69: return "HDMI"
        case 0x61697270: return "AirPlay"
        case 0x76697274: return "Virtual"
        default: return "Audio output"
        }
    }
}
