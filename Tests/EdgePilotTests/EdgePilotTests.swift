import AppKit
import Carbon.HIToolbox
import Testing
@testable import EdgePilot

@Suite("EdgePilot model and shortcut tests")
struct EdgePilotTests {
    @Test func edgeActionAvailability() {
        for edge in Edge.allCases {
            #expect(EdgeAction.brightness.isAvailable(on: edge))
            #expect(EdgeAction.off.isAvailable(on: edge))
        }
        #expect(EdgeAction.appSwitcher.isAvailable(on: .top))
        #expect(EdgeAction.appSwitcher.isAvailable(on: .bottom))
        #expect(!EdgeAction.appSwitcher.isAvailable(on: .left))
        #expect(!EdgeAction.appSwitcher.isAvailable(on: .right))

        let secondaryOnly: [EdgeAction] = [.nextWindow, .previousWindow, .snippet, .emoji, .dictation]
        for action in secondaryOnly {
            #expect(action.isSecondaryOnly)
            for edge in Edge.allCases {
                #expect(!action.isAvailable(on: edge), "\(action) should not be a primary action")
            }
        }
    }

    @Test func secondaryOnlyActionsMapToSecondary() {
        #expect(EdgeAction.nextWindow.secondaryEquivalent == .nextWindow)
        #expect(EdgeAction.previousWindow.secondaryEquivalent == .previousWindow)
        #expect(EdgeAction.snippet.secondaryEquivalent == .pasteSnippet)
        #expect(EdgeAction.emoji.secondaryEquivalent == .emojiPicker)
        #expect(EdgeAction.dictation.secondaryEquivalent == .dictation)
        #expect(EdgeAction.brightness.secondaryEquivalent == nil)
        #expect(EdgeAction.off.secondaryEquivalent == nil)
    }

    @Test func secondaryDefaultsStayFixedWhenPrimaryChanges() {
        var primary: [Edge: EdgeAction] = [.top: .keyboard]
        var secondary = SecondaryEdgeAction.materializeDefaults(
            for: primary,
            existing: [:]
        )

        #expect(secondary[.top] == .keyboardToggle)
        primary[.top] = .brightness
        secondary = SecondaryEdgeAction.materializeDefaults(
            for: primary,
            existing: secondary
        )

        #expect(secondary[.top] == .keyboardToggle)
    }

    @Test func wallpaperAccentPreservesDistinctSunsetColor() {
        let samples =
            Array(repeating: WallpaperTheme.RGB(red: 0.04, green: 0.13, blue: 0.48), count: 60)
            + Array(repeating: WallpaperTheme.RGB(red: 0.92, green: 0.16, blue: 0.24), count: 15)
            + Array(repeating: WallpaperTheme.RGB(red: 0.96, green: 0.96, blue: 0.96), count: 25)

        let seed = WallpaperTheme.seed(from: samples)

        #expect(seed != nil)
        #expect(seed!.surfaceHue > 0.55 && seed!.surfaceHue < 0.70)
        #expect(seed!.accentHue > 0.90 || seed!.accentHue < 0.10)
    }

    @Test func hapticsDefaultToOnButRespectStoredChoice() {
        let suiteName = "EdgePilotTests.haptics.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(HapticPreference.isEnabled(defaults: defaults))
        defaults.set(false, forKey: HapticPreference.key)
        #expect(!HapticPreference.isEnabled(defaults: defaults))
        defaults.set(true, forKey: HapticPreference.key)
        #expect(HapticPreference.isEnabled(defaults: defaults))
    }

    @Test func discreteActions() {
        for action in [EdgeAction.nextWindow, .previousWindow, .snippet, .emoji, .dictation] {
            #expect(action.isDiscrete)
        }
        for action in [EdgeAction.brightness, .keyboard, .volume, .media, .appSwitcher, .off] {
            #expect(!action.isDiscrete)
        }
    }

    @Test func cornerActionTitlesAndTrackSiblings() {
        #expect(CornerAction.volume.title == "Mute / Unmute")
        #expect(CornerAction.showDesktop.title == "Show Desktop")
        #expect(CornerAction.previousTrack.trackSibling == .nextTrack)
        #expect(CornerAction.nextTrack.trackSibling == .previousTrack)
        #expect(CornerAction.off.trackSibling == nil)
    }

    @Test func settingsArchiveRoundTrip() throws {
        let profile = AppProfile(
            bundleIdentifier: "com.example.app",
            applicationName: "Example",
            edgeAssignments: ["Left edge": "System volume"],
            cornerAssignments: ["Top Left": "Screenshot"],
            sensitivity: 1.25
        )
        let archive = SettingsArchive(
            edges: ["Left edge": "Screen brightness"],
            corners: ["Top Left": "Screenshot"],
            cornerApps: ["Top Right": "com.example.app"],
            sensitivity: 1.0,
            cornerTaps: true,
            typingGuard: false,
            theme: "auto",
            shortcut: "double:command",
            profiles: ["com.example.app": profile],
            startInputOn: false,
            practiceMode: false,
            autoOffMinutes: 15,
            edgeBand: 0.1,
            cornerZone: 0.1,
            activationTravel: 0.1,
            invertEdges: ["Left edge": true],
            edgeSensitivity: ["Left edge": 1.5],
            cornerTapCounts: ["Top Left": 2],
            gestureBlacklist: ["com.example.blocked"],
            customPresets: [CustomPreset(name: "Mine", edges: ["Left edge": "Off"], sensitivity: 0.8)],
            builtInPresets: ["Default": CustomPreset(name: "Default", edges: [:], sensitivity: 1.0)],
            edgeApplications: ["Left edge": "com.example.app"],
            edgeSnippets: ["Bottom edge": "hello"],
            edgeSecondaryAssignments: ["Left edge": "Mute / Unmute"],
            wallpapersPerSpace: true,
            followsWallpaper: false
        )

        let data = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(SettingsArchive.self, from: data)

        #expect(decoded.edges == archive.edges)
        #expect(decoded.corners == archive.corners)
        #expect(decoded.cornerApps == archive.cornerApps)
        #expect(decoded.sensitivity == archive.sensitivity)
        #expect(decoded.cornerTaps == archive.cornerTaps)
        #expect(decoded.typingGuard == archive.typingGuard)
        #expect(decoded.theme == archive.theme)
        #expect(decoded.shortcut == archive.shortcut)
        #expect(decoded.profiles?["com.example.app"]?.bundleIdentifier == "com.example.app")
        #expect(decoded.profiles?["com.example.app"]?.edgeAssignments == ["Left edge": "System volume"])
        #expect(decoded.startInputOn == archive.startInputOn)
        #expect(decoded.autoOffMinutes == archive.autoOffMinutes)
        #expect(decoded.edgeBand == archive.edgeBand)
        #expect(decoded.cornerZone == archive.cornerZone)
        #expect(decoded.activationTravel == archive.activationTravel)
        #expect(decoded.invertEdges == archive.invertEdges)
        #expect(decoded.edgeSensitivity == archive.edgeSensitivity)
        #expect(decoded.cornerTapCounts == archive.cornerTapCounts)
        #expect(decoded.gestureBlacklist == archive.gestureBlacklist)
        #expect(decoded.customPresets?.first?.name == "Mine")
        #expect(decoded.builtInPresets?["Default"]?.name == "Default")
        #expect(decoded.edgeApplications == archive.edgeApplications)
        #expect(decoded.edgeSnippets == archive.edgeSnippets)
        #expect(decoded.edgeSecondaryAssignments == archive.edgeSecondaryAssignments)
        #expect(decoded.wallpapersPerSpace == archive.wallpapersPerSpace)
        #expect(decoded.followsWallpaper == archive.followsWallpaper)
    }

    @Test func shortcutHintsAndCarbonModifiers() {
        #expect(Shortcut.doubleCommand.hint == "double-tap ⌘")
        let combo = Shortcut(kind: .combo(keyCode: 0, modifiers: 0), display: "⌘⇧K")
        #expect(combo.hint == "press ⌘⇧K")
        #expect(Shortcut.symbol(for: .command) == "⌘")
        #expect(Shortcut.symbol(for: .option) == "⌥")
        #expect(Shortcut.symbol(for: .control) == "⌃")
        #expect(Shortcut.symbol(for: .shift) == "⇧")
        #expect(
            Shortcut.carbonModifiers([.command, .shift]) == UInt32(cmdKey | shiftKey)
        )
    }
}
