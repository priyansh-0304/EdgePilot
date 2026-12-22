import AppKit
import QuartzCore

extension AppDelegate {
    @objc func changeAutoOffMinutes(_ sender: NSButton) {
        let values: [Double] = [0, 5, 15, 30, 60]
        guard values.indices.contains(sender.tag) else { return }
        autoOffMinutes = values[sender.tag]
        refreshAutoOffButtons()
        UserDefaults.standard.set(autoOffMinutes, forKey: "edgePilotAutoOffMinutes")
        lastGestureAt = Date()
        Log.lifecycle("Auto-off timer \(Int(autoOffMinutes)) min")
    }

    func refreshAutoOffButtons() {
        let values: [Double] = [0, 5, 15, 30, 60]
        for (index, button) in autoOffButtons.enumerated() where values.indices.contains(index) {
            let selected = values[index] == autoOffMinutes.rounded()
            // Selected pills use the same accent as the theme picker rather
            // than the brighter fill, so every selected control in Settings
            // reads as one shade.
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
    }

    /// Tag 0 = No (one picture everywhere: no periodic sampling), 1 = Yes.
    @objc func changeWallpapersPerSpace(_ sender: NSButton) {
        wallpapersPerSpace = sender.tag == 1
        refreshMultipleSpacesButtons()
        if wallpaperThemeEnabled {
            if wallpapersPerSpace {
                startWallpaperThemeTracking()
            } else {
                // Keep the identity watcher: it is stat-only (no capture)
                // and is what makes genuine changes appear within seconds.
                stopWallpaperCaptureTimer()
            }
        }
        Log.lifecycle("Per-Space wallpapers \(wallpapersPerSpace ? "enabled (10 s sampling)" : "disabled (event-only sampling)")")
    }

    func refreshMultipleSpacesButtons() {
        for (index, button) in multipleSpacesButtons.enumerated() {
            let selected = (index == 1) == wallpapersPerSpace
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
    }

    static func zoneText(_ value: Double) -> String {
        // Activation distance is sub-percent at its low end; show a decimal
        // there instead of a misleading 0%.
        if value < 0.01 { return String(format: "%.1f%%", value * 100) }
        return "\(Int((value * 100).rounded()))%"
    }

    @objc func changeZone(_ sender: NSSlider) {
        switch sender.tag {
        case 0: rawTouchMonitor.edgeBand = sender.doubleValue
        case 1: rawTouchMonitor.cornerZone = sender.doubleValue
        default: rawTouchMonitor.activationTravel = sender.doubleValue
        }
        UserDefaults.standard.set(rawTouchMonitor.edgeBand, forKey: "edgePilotEdgeBand")
        UserDefaults.standard.set(rawTouchMonitor.cornerZone, forKey: "edgePilotCornerZone")
        UserDefaults.standard.set(rawTouchMonitor.activationTravel, forKey: "edgePilotActivationTravel")
        zoneReadouts[sender.tag]?.stringValue = Self.zoneText(sender.doubleValue)
    }

    @objc func toggleInvertSection(_ sender: NSButton) {
        invertExpanded.toggle()
        rebuildSettingsPreservingScroll()
    }

    @objc func toggleActionSensSection(_ sender: NSButton) {
        actionSensExpanded.toggle()
        rebuildSettingsPreservingScroll()
    }

    /// Collapsing/expanding rebuilds the Settings page; keep the reader's
    /// scroll position so the section they tapped stays on screen.
    func rebuildSettingsPreservingScroll() {
        let origin = content.enclosingScrollView?.contentView.bounds.origin ?? .zero
        switch selectedPage {
        case "Gestures": showGesturesPage()
        case "Devices": showDevicesPage()
        default: showSettingsPage()
        }
        restoreScroll(origin)
    }

    @objc func toggleInvertSwitch(_ sender: ThemedSwitch) {
        guard Edge.allCases.indices.contains(sender.tag) else { return }
        let edge = Edge.allCases[sender.tag]
        if sender.state == .on {
            invertedEdges.insert(edge)
        } else {
            invertedEdges.remove(edge)
        }
        invertStateLabels[edge]?.stringValue = sender.state == .on ? "Inverted" : "Normal"
        invertDetailLabel?.stringValue = invertedEdges.isEmpty
            ? "No edges inverted" : "\(invertedEdges.count) of 4 inverted"
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0.rawValue, invertedEdges.contains($0)) }),
            forKey: "edgePilotInvertEdges")
        Log.lifecycle("Invert \(edge.rawValue.lowercased()) edge: \(invertedEdges.contains(edge))")
    }

    @objc func changeEdgeSensitivity(_ sender: NSSlider) {
        guard Edge.allCases.indices.contains(sender.tag) else { return }
        let edge = Edge.allCases[sender.tag]
        edgeMultipliers[edge] = sender.doubleValue
        let percent = Int((sender.doubleValue * 100).rounded())
        edgeSensReadouts[edge]?.stringValue = "\(percent)%"
        let assigned = assignments[edge]?.rawValue ?? "Off"
        edgeSensDetails[edge]?.stringValue = "\(assigned) · \(percent)% of swipe sensitivity"
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeMultipliers.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeSensitivity")
    }

    @objc func changeSensitivity(_ sender: NSSlider) {
        sensitivity = sender.doubleValue
        persistCurrentSettings()
        sensitivityLabel?.stringValue = "\(Int(sensitivity * 100))%"
    }

    /// Session-wide timestamp of the last key-down. This is a public API that
    /// needs no event tap and no Input Monitoring grant, so the guard keeps
    /// working after every rebuild (the tap version silently stopped when the
    /// ad-hoc signature changed).
}
