import AppKit
import CoreGraphics
import Darwin
import QuartzCore
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate, NSTextFieldDelegate {
    var window: NSWindow!
    var statusItem: NSStatusItem?
    var statusMenuTitleView: StatusMenuTitleView?
    var statusMenuTilesView: StatusMenuTilesView?
    var statusDropdown: StatusDropdownPanel?
    var statusDropdownMaterial: StatusDropdownMaterial?
    /// Wrapper layer carrying the dropdown's shaped shadow.
    var statusDropdownShadowLayer: CALayer?
    /// Accent tint overlay between the menu glass and its content.
    var statusDropdownTintView: NSView?
    var statusDropdownOpen = false
    var practiceRow: StatusMenuRow?
    var dropdownGlobalMonitor: Any?
    var dropdownLocalMonitor: Any?
    var selectedPage = "Trackpad"
    /// Whether the Settings Appearance card is showing the Screen Recording
    /// warning for an unreadable wallpaper; used to refresh the row when the
    /// permission changes while the app is in the background.
    var settingsWallpaperWarningShown = false
    var assignments: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
    var cornerAssignments: [TrackpadCorner: CornerAction] = [
        .northWest: .showDesktop, .northEast: .off, .southWest: .volume, .southEast: .off
    ]
    var cornerApplications: [TrackpadCorner: String] = [:]
    var edgeButtons: [Edge: NSButton] = [:]
    var edgeWells: [Edge: NSView] = [:]
    var edgePrimaryIcons: [Edge: NSImageView] = [:]
    var edgePrimaryLabels: [Edge: NSTextField] = [:]
    var edgeSecondaryIcons: [Edge: NSImageView] = [:]
    var edgeSecondaryLabels: [Edge: NSTextField] = [:]
    var edgeSecondaryIconSizes: [Edge: (NSLayoutConstraint, NSLayoutConstraint)] = [:]
    var edgeRails: [Edge: ChipRailView] = [:]
    var cornerButtons: [TrackpadCorner: NSButton] = [:]
    var cornerWells: [TrackpadCorner: NSView] = [:]
    var cornerIcons: [TrackpadCorner: NSImageView] = [:]
    var cornerIconSizes: [TrackpadCorner: (NSLayoutConstraint, NSLayoutConstraint)] = [:]
    var cornerLabels: [TrackpadCorner: NSTextField] = [:]
    var cornerTapLabels: [TrackpadCorner: NSTextField] = [:]
    var activePopover: NSPopover?
    var activeChip: NSView?
    var popoverEdge: Edge?
    var popoverCorner: TrackpadCorner?
    var pendingApplicationCorner: TrackpadCorner?
    var content: NSView!
    var navButtons: [String: NSButton] = [:]
    let pointerMonitor = PointerEdgeMonitor()
    let rawTouchMonitor = RawTouchMonitor()
    var usingPointerFallback = false
    var typingGuardEnabled = true
    var requiresInputMonitoring = false
    var inputSettingsButton: NSButton!
    var accessibilityButton: NSButton!
    var accessibilityStatus: NSTextField?
    var inputMonitoringStatus: NSTextField?
    var launchAtLoginToggle: NSControl?
    var currentBrightness = 0.5
    var currentVolume = 0.5
    var currentKeyboard = 0.5
    var volumeBeforeMute = 0.5
    var sensitivity = 1.0
    var sensitivityLabel: NSTextField?
    var practiceModeEnabled = false
    // Accumulated practice levels, seeded from the real levels on first use
    // after toggling practice mode, so a preview swipe sweeps the full
    // range exactly like a real one (for judging sensitivity).
    var previewBrightness: Double?
    var previewVolume: Double?
    var previewKeyboard: Double?
    var previewPosition: Double?
    var previewMediaAccumulator = 0.0
    var invertedEdges: Set<Edge> = []
    var cornerTapCounts: [TrackpadCorner: Int] = [:]
    var gestureBlacklist: Set<String> = []
    var editSession: EditSession?
    var inputSuspendedForBlacklist = false
    var edgeMultipliers: [Edge: Double] = [:]
    var edgeSensReadouts: [Edge: NSTextField] = [:]
    var edgeSensDetails: [Edge: NSTextField] = [:]
    var invertStateLabels: [Edge: NSTextField] = [:]
    var invertExpanded = false
    var actionSensExpanded = false
    var invertDetailLabel: NSTextField?
    var startInputOn = false
    var hideFromDock = false
    /// True while a Hide-from-Dock policy transition is settling; keeps
    /// `windowDidResignKey` from resetting the temporarily floating level.
    var dockTransitionInFlight = false
    var autoOffMinutes: Double = 0
    var lastGestureAt = Date()
    private var autoOffTimer: Timer?
    var autoOffButtons: [NSButton] = []
    var zoneReadouts: [Int: NSTextField] = [:]
    var contactOverlay: ContactOverlayView?
    /// True while the real pointer is parked for a practice gesture.
    var practiceCursorFrozen = false
    /// Name of the surface that last toggled practice ("Practice mode" on
    /// Trackpad/menu, "Gesture preview" on the Gestures page), so feedback
    /// echoes the control that was used. The state itself is one flag.
    var practiceSourceName = "Practice mode"
    var practiceEscapeMonitor: Any?
    /// True only in a Practice mode session (Trackpad pill / menu bar):
    /// the whole-session parking and Esc exit belong to that surface.
    /// Gesture preview (Gestures-page switch) freezes per action only.
    var practiceSessionActive: Bool {
        practiceModeEnabled && practiceSourceName == "Practice mode"
    }

    /// Gesture preview rehearsing with real input off: per-action freeze
    /// only (edge presence / corner zone), never session parking.
    var gesturePreviewOnlyActive: Bool {
        practiceModeEnabled && practiceSourceName == "Gesture preview"
            && !inputEnabled && !usingPointerFallback
    }

    var practiceCaptionText: String {
        practiceSessionActive
            ? "Practice mode · live touch · Esc to exit"
            : "\(practiceSourceName) · live touch"
    }

    var cornerTapSingleButton: NSButton?
    var cornerTapDoubleButton: NSButton?
    /// Per-edge configured payloads for the Open app / Paste Snippet actions.
    /// Global (like corner tap counts), not part of app profiles.
    var edgeApplications: [Edge: String] = [:]
    var edgeSnippets: [Edge: String] = [:]
    var secondaryAssignments: [Edge: SecondaryEdgeAction] = [:]
    var multipleSpacesButtons: [NSButton] = []
    var activationButtons: [NSButton] = []
    var pendingApplicationEdge: Edge?
    /// Smoothed along-edge swipe velocity per edge, for fast-flick boost.
    var edgeVelocities: [Edge: Double] = [:]
    var edgeLastDeltaAt: [Edge: Date] = [:]
    /// One-shot actions and Option-secondary already fired for this touch.
    var discreteFiredEdges: Set<Edge> = []
    /// Per-edge direction state for continuous Undo / Redo reversal.
    var undoRedoTrackers: [Edge: UndoRedoGestureTracker] = [:]
    /// Timestamp of the last Undo / Redo delta per edge; only consulted on
    /// the pointer fallback, where a gap between deltas marks a fresh
    /// gesture (the fallback has no lift or presence callback).
    var undoRedoLastDeltaAt: [Edge: Date] = [:]
    var secondaryFiredEdges: Set<Edge> = []
    var momentumVelocity: [Edge: Double] = [:]
    var momentumTimers: [Edge: Timer] = [:]
    let appSwitcher = AppSwitcherSession()
    /// Dark-mode toggles are serialized: two processes launched ~0.5 s apart
    /// can both read "not dark" and both set dark, losing one toggle (and
    /// showing the wrong badge twice). One in flight at a time; a request
    /// during flight queues as a single pending toggle.
    /// Hand-drawn symbols (global, not per app profile).
    var symbols: [SavedSymbol] = []
    var symbolCapture: SymbolCaptureState?
    /// Samples of a just-validated capture waiting for name/action config.
    var symbolDraftSamples: [SymbolStroke] = []
    /// Non-nil while editing an existing symbol's name/action (samples untouched).
    var symbolDraftEditID: UUID?
    /// True while the name/action config card is showing (add or edit mode).
    var symbolConfigActive: Bool {
        !symbolDraftSamples.isEmpty || symbolDraftEditID != nil
    }
    var symbolDraftAction: SymbolActionKind = .volumeUp
    /// False until the user actually picks an action on the config page;
    /// the pill then reads "Choose Action…" and Save is blocked.
    var symbolDraftActionChosen = false
    var symbolDraftText: String?
    var symbolDraftAppPath: String?
    var symbolDraftStep: Double = SymbolStep.step
    /// True while the Add chooser (preset shapes + Draw your own) is showing.
    var symbolPresetPickerActive = false
    /// Preset shape name to prefill the config name field with, if any.
    var symbolDraftSuggestedName: String?
    var symbolPresetNoteLabel: NSTextField?
    var symbolLivePreview: StrokePreviewView?
    var symbolSlotPreviews: [StrokePreviewView] = []
    var symbolCaptureStatusLabel: NSTextField?
    var symbolEscapeMonitor: Any?
    var symbolNameFieldRef: NSTextField?
    var symbolDraftActionButton: NSButton?
    let liveStrokeHUD = LiveStrokeOverlay()
    var darkModeToggleInFlight = false
    var pendingDarkModeToggle: Edge?
    /// Haptic ticks are on for new installs; saved user preference wins.
    var hapticsEnabled = true
    var lastHapticLevels: [EdgeAction: Double] = [:]
    var lastHapticAt: [EdgeAction: TimeInterval] = [:]
    let activationGate = ActivationGate()
    var activationDetailLabel: NSTextField?
    var activationKeyClearButton: NSButton?
    var currentOutputName: String?
    var currentOutputSymbol = "speaker.wave.2.fill"
    /// Per-display brightness accumulators/persistence (external monitors).
    var displayLevels: [CGDirectDisplayID: Double] = [:]
    /// Guards and dedupe state for live hardware/audio refreshes.
    var externalBrightnessRefreshInFlight = false
    var externalBrightnessRefreshRequested = false
    var devicesPageRefreshScheduled = false
    var hardwareRefreshedEdges: Set<Edge> = []
    var hardwareGestureLastAt: [Edge: Date] = [:]
    var mediaScrubPreview = MediaScrubPreview()
    /// Cumulative signed seconds actually seeked during the current scrub
    /// swipe, for the unknown-duration HUD readout. Nil until a seek lands
    /// with a measurable step.
    var mediaScrubSeekedSeconds: Double?
    /// True between the first scrub delta of an activation session and
    /// the activation key's release: while the key stays held, lifting
    /// and re-touching continues the cumulative seek readout instead of
    /// starting it anew.
    var mediaScrubSessionActive = false
    var mediaScrubLastDeltaAt = Date.distantPast
    var hardwareHUDPollTimer: Timer?
    /// Last time EdgePilot itself wrote built-in brightness; poll
    /// readbacks arriving sooner than the adoption grace are not adopted
    /// (see HardwareRefreshPolicy.shouldAdoptPollReading).
    var lastBrightnessWriteAt = Date.distantPast
    var hasCompletedLaunch = false
    var activationRefreshArmed = false
    var welcomeSeen = false
    var showingWelcome = false
    var demoOverlay: DemoOverlayView?
    var demoTimer: Timer?
    var demoProgress: Double = 0
    var preZoomFrame: NSRect?
    var zoomedFrame: NSRect?
    var themedDialogPanel: NSPanel?
    var themedDialogResult = false
    /// Breathing room around dialog content. Kept tall so prompts feel like
    /// panels rather than thin system strips.
    let themedDialogInset: CGFloat = 30
    var wallpaperThemeTimer: Timer?
    var wallpaperThemeCheckInFlight = false
    var wallpaperWakeState = WallpaperWakeState()
    var lastWallpaperThemeCheck = Date.distantPast
    var wallpaperIdentityTimer: Timer?
    /// Held while the wallpaper timers run so App Nap does not throttle
    /// them when the window is occluded on another Space (the 10 s
    /// sampler otherwise fires about once a minute, not every 10 s).
    var wallpaperTimerActivity: NSObjectProtocol?
    /// Incremented per refresh; stale follow-up re-checks compare against it.
    var wallpaperRefreshGeneration = 0
    /// Picture-file identity last sampled per Space (Space ID → file
    /// identity). The file URL alone is Space-invariant, so keying by Space
    /// is what keeps the palette matched to the picture actually showing.
    var lastSampleFileBySpace: [UInt64: String] = [:]
    /// Palette seed last sampled for each Space. Returning to a Space whose
    /// picture is unchanged reapplies this instead of capturing again, so
    /// back-and-forth switches settle instantly. Memory only: a relaunch
    /// samples afresh.
    var wallpaperSeedBySpace: [UInt64: WallpaperPaletteSeed] = [:]
    /// When each Space's seed was actually sampled. Per-Space mode only
    /// reuses a seed for a few seconds: a live wallpaper (VinylPod)
    /// changes with the playing track without any file change, so reuse
    /// must expire and the next timer tick re-sample.
    var lastWallpaperSampleDateBySpace: [UInt64: Date] = [:]
    /// Palette seeds keyed by wallpaper identity, not just the Desktop, so
    /// changing wallpaper and returning to an earlier picture restores that
    /// picture's previous palette even within the same Space.
    struct CachedWallpaperSeed: Codable {
        var identity: String
        var seed: WallpaperPaletteSeed
    }
    var wallpaperSeedCache: [CachedWallpaperSeed] = []
    static let wallpaperSeedCacheKey = "edgePilotWallpaperSeedCacheV5"
    static let wallpaperSeedCacheLimit = 24
    /// Space seen by the last identity-watcher tick. A Space switch shows a
    /// static picture, so it can skip the crossfade settle wait that an
    /// in-place picture edit needs.
    var lastWallpaperIdentitySpace: UInt64?
    /// Full-display overlay presence at the last identity-watcher tick, so
    /// the tick that sees an overlay end can re-resolve the theme once
    /// against the real desktop (see checkWallpaperIdentityChanged).
    var lastOverlayShowing = false
    /// The seed behind `Ink.wallpaper`, kept so a repeated sample does not
    /// rebuild the window for an invisible jitter.
    var lastWallpaperSeed: WallpaperPaletteSeed?
    /// Palette changed while EdgePilot was not the active app (or its window
    /// was on another Space). Rebuilding then made the window jump forward
    /// during a Space swipe, so the rebuild waits for activation.
    var windowPaletteStale = false
    /// Palette waiting for a rebuild that is allowed to run. Applied to
    /// Ink/AppTheme inside rebuildWindowForPalette once its guards pass,
    /// so a deferred rebuild never leaves on-screen views (still drawn
    /// with the old palette) mixed with surfaces created meanwhile from
    /// the new one.
    enum PendingPalette {
        case wallpaper(WallpaperPaletteSeed, persistForLaunch: Bool)
        case fixed(AppTheme)
    }
    var pendingPalette: PendingPalette?
    /// Coalesces rapid palette rebuilds; only the latest owns the crossfade
    /// completion and highlight slide.
    var paletteGeneration = 0
    /// Token for deferred-palette retry scheduling; scheduling a new retry
    /// supersedes any pending one.
    var paletteRetryGeneration = 0
    var paletteSnapshotView: NSImageView?
    /// Previous picker choice waiting for the palette crossfade to finish
    /// before the rebuilt picker slides its highlight across.
    var pendingThemePickerSlideFrom: ThemeMode?
    weak var themePicker: ThemePicker?
    var scrollRestoreGeneration = 0
    /// When the current Space was entered. A palette applied just after a
    /// switch snaps instead of fading, because the window has only just
    /// appeared and a fade reads like the window vanishing.
    var lastSpaceChange = Date.distantPast
    var spaceChangeGeneration = 0
    /// Picture identity behind the stored palette, so a launch with an
    /// unchanged wallpaper can reuse it without capturing the screen (the
    /// capture is what shows the purple Screen Recording dot at startup).
    static let wallpaperSampleIdentityKey = "edgePilotWallpaperSampleIdentityV2"
    /// Screen Recording state at the last sample. Granting it while Auto is
    /// on changes what a sample can read, so it must not be treated as an
    /// unchanged picture.
    var lastWallpaperSamplePermission: Bool?

    /// The persisted Auto choice. The concrete palette stays in `AppTheme`
    /// so launch, export and import keep working unchanged.
    var wallpaperThemeEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "edgePilotThemeFollowsWallpaper") }
        set { UserDefaults.standard.set(newValue, forKey: "edgePilotThemeFollowsWallpaper") }
    }

    /// Whether the desktop picture differs per Space. Only then does Auto
    /// need its 10 s sampling timer (macOS posts no per-Space wallpaper
    /// notification here); with one picture everywhere, sampling on launch,
    /// activation, wake, and wallpaper change is enough and the periodic
    /// screenshots stop. Unset defaults to true (previous behaviour).
    var wallpapersPerSpace: Bool {
        get { (UserDefaults.standard.object(forKey: "edgePilotWallpapersPerSpace") as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "edgePilotWallpapersPerSpace") }
    }
    var appProfiles: [String: AppProfile] = [:]
    var activeProfileBundleIdentifier: String?
    var profileList: NSView?
    let profilesStorageKey = "edgePilotAppProfiles"
    var lastActionFailure: String?
    var inputEnabled = false
    /// Set from the lock-screen notifications (and refreshed on wake). While
    /// locked, only lock-safe media transport gestures are allowed through.
    var screenIsLocked = false
    /// Practice can run its own monitoring while the user's input switch stays
    /// off, so rehearsing never turns real gestures on.
    var practiceMonitoring = false
    var inputStatus: NSTextField!
    var inputSwitch: ThemedSwitch?
    var inputStatusDot: NSView?
    var shortcutButton: NSButton!
    var shortcutState = HotkeyManager.Registration.registered
    var cornerTapsEnabled = true
    let hotkey = HotkeyManager()
    let shortcutRecorder = ShortcutRecorder()
    let levelHUD = LevelHUD()
    let inputHUD = InputHUD()
    let brightnessBlackout = BrightnessBlackout()
    let keyboardBrightness = KeyboardBrightness()
    let cursorGuard = CursorGuard()

    /// Mission Control also presents this window resized to a thumbnail
    /// frame — sometimes before its expose shield window appears in the
    /// window list (notably when entered from a full-screen Space). Either
    /// signal means stop polling immediately. The size
    /// check uses CG bounds: WindowManager scales the surface server-side,
    /// so the in-app `window.frame` never changes.
    var lastSettledWindowSize: CGSize?

    /// Returning to this window's Space can briefly raise the window above
    /// the frontmost app's windows (the Window Server restores the Space's
    /// windows frontmost-first, then re-applies the active app a frame
    /// later). When EdgePilot is not the active app, put the window back
    /// below the topmost real window beneath it right away instead of
    /// letting that stale ordering show. No `isOnActiveSpace` requirement:
    /// the raise begins during the final frames of the transition, before
    /// the Space notification fires, and the poll below runs from the
    /// earlier occlusion-visible signal.
    var demotePollGeneration = 0
    var moveAlphaToRestore: CGFloat?
    var moveAlphaSuppressedAt: Date?
    var moveAlphaRestoreWorkItem: DispatchWorkItem?
    var pendingSpaceMoveGeneration = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Honor the persisted Hide-from-Dock choice (already applied in
        // main() before run(), so no Dock flash); absent means Dock shown.
        hideFromDock = UserDefaults.standard.bool(forKey: "edgePilotHideFromDock")
        NSApp.setActivationPolicy(hideFromDock ? .accessory : .regular)
        if let data = UserDefaults.standard.data(forKey: Self.wallpaperSeedCacheKey),
           let saved = try? JSONDecoder().decode([CachedWallpaperSeed].self, from: data) {
            wallpaperSeedCache = saved
        }
        // Repaint the first frame with the last generated wallpaper palette;
        // a fresh sample replaces it a moment later.
        if wallpaperThemeEnabled, let seed = WallpaperPaletteSeed.load() {
            Ink.wallpaper = seed.palette
            lastWallpaperSeed = seed
            AppTheme.current = seed.isDark ? .dark : .light
        }
        NSApp.appearance = NSAppearance(named: AppTheme.current.appearance)
        // Recover from a previous run that was killed mid-gesture and left
        // pointer association off. Doing this once at launch avoids racing a
        // freeze that may already be active when input is toggled on.
        CGAssociateMouseAndMouseCursorPosition(1)
        // The Dock icon is drawn from the active palette; the bundled .icns
        // is what Finder and Spotlight show.
        AppIcon.apply()
        if let saved = UserDefaults.standard.dictionary(forKey: "edgeAssignments") as? [String: String] {
            for edge in Edge.allCases {
                guard let rawAction = saved[edge.rawValue] else { continue }
                if let action = EdgeAction(rawValue: rawAction) {
                    assignments[edge] = action
                } else if Self.retiredEdgeActions.contains(rawAction) {
                    assignments[edge] = .off
                }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotCornerActions") as? [String: String] {
            for corner in TrackpadCorner.allCases {
                if let rawAction = saved[corner.rawValue] ?? saved[corner.legacyName],
                   let action = CornerAction(rawValue: rawAction) {
                    cornerAssignments[corner] = action
                }
            }
        }
        cornerApplications = Self.cornerApplications(
            from: UserDefaults.standard.dictionary(forKey: "edgePilotCornerApps") as? [String: String])
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeApps") as? [String: String] {
            for (raw, path) in saved {
                if let edge = Edge(rawValue: raw) { edgeApplications[edge] = path }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeSnippets") as? [String: String] {
            for (raw, text) in saved {
                if let edge = Edge(rawValue: raw) { edgeSnippets[edge] = text }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeSecondary") as? [String: String] {
            for (raw, value) in saved {
                if let edge = Edge(rawValue: raw), let secondary = SecondaryEdgeAction(rawValue: value) {
                    secondaryAssignments[edge] = secondary
                }
            }
        }
        // One-shot actions (Next/Previous Window, Snippet, Emoji, Dictation)
        // are secondary-only now: an edge still carrying one as primary
        // moves it to Secondary (unless the edge already has an explicit
        // secondary) and falls back to the edge's default primary.
        let defaultPrimary: [Edge: EdgeAction] = [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media]
        for edge in Edge.allCases {
            guard let primary = assignments[edge], primary.isSecondaryOnly else { continue }
            if secondaryAssignments[edge] == nil, let secondary = primary.secondaryEquivalent {
                secondaryAssignments[edge] = secondary
            }
            assignments[edge] = defaultPrimary[edge] ?? .off
            Log.lifecycle("Edge \(edge.rawValue): \(primary.rawValue) moved to Secondary (one-shot actions are secondary-only)")
        }
        // Older installs may not have an explicit secondary for every edge.
        // Capture the natural pairing once at load, then keep it independent
        // from future primary edits.
        secondaryAssignments = SecondaryEdgeAction.materializeDefaults(
            for: assignments,
            existing: secondaryAssignments
        )
        persistSecondaryAssignments()
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgeAssignments")
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: cornerAssignments.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "edgePilotCornerActions")
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: cornerApplications.map { ($0.key.rawValue, $0.value) }), forKey: "edgePilotCornerApps")
        currentBrightness = (UserDefaults.standard.object(forKey: "edgePilotBrightness") as? Double) ?? 0.5
        // Volume has a public getter; brightness does not, so it keeps the last
        // value this app wrote. Keyboard light reads its real level below.
        currentVolume = SystemActions.currentVolume()
            ?? (UserDefaults.standard.object(forKey: "edgePilotVolume") as? Double)
            ?? 0.5
        keyboardBrightness.start()
        currentKeyboard = keyboardBrightness.level()
            ?? (UserDefaults.standard.object(forKey: "edgePilotKeyboard") as? Double)
            ?? 0.5
        Log.lifecycle("Keyboard light available: \(keyboardBrightness.level() != nil), level \(currentKeyboard)")
        sensitivity = (UserDefaults.standard.object(forKey: "edgePilotSensitivity") as? Double) ?? 1.0
        cornerTapsEnabled = (UserDefaults.standard.object(forKey: "edgePilotCornerTaps") as? Bool) ?? true
        practiceModeEnabled = UserDefaults.standard.bool(forKey: "edgePilotPracticeMode")
        startInputOn = UserDefaults.standard.bool(forKey: "edgePilotStartInputOn")
        autoOffMinutes = UserDefaults.standard.double(forKey: "edgePilotAutoOffMinutes")
        welcomeSeen = UserDefaults.standard.bool(forKey: "edgePilotSeenWelcome")
        hapticsEnabled = HapticPreference.isEnabled()
        configureActivationGate()
        loadActivationSettings()
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotDisplayBrightness") as? [String: Double] {
            for (raw, level) in saved {
                if let id = UInt32(raw) { displayLevels[id] = level }
            }
        }
        refreshOutputDeviceInfo()
        SystemActions.onDefaultOutputDeviceChanged = { [weak self] in
            self?.applyOutputDeviceChange()
        }
        SystemActions.onAudioDevicesChanged = { [weak self] in
            self?.handleAudioDevicesChanged()
        }
        SystemActions.onOutputLevelChanged = { [weak self] volume in
            self?.applyExternalOutputVolume(volume)
        }
        SystemActions.installDefaultOutputListener()
        MediaActions.onTimeCacheUpdated = { [weak self] in
            self?.refreshVisibleMediaHUD()
        }
        levelHUD.onVisibilityChange = { [weak self] in
            self?.updateVisibleHardwareHUDPolling()
        }
        brightnessBlackout.onHardwareLifted = { [weak self] displayID, level in
            guard let self else { return }
            self.adoptLiveBrightness(displayID: displayID, live: level,
                                     reason: "brightness keys past blackout", updateHUD: true)
            self.scheduleDevicesPageRefresh()
        }
        configureAppSwitcher()
        appSwitcher.installWorkspaceMRUObservers()
        Log.lifecycle("Displays: \(DisplayBrightness.activeDisplays().map { "\($0.name) builtin=\($0.isBuiltin) canChange=\(DisplayBrightness.canChange($0.id))" }.joined(separator: "; "))")
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotInvertEdges") as? [String: Bool] {
            invertedEdges = Set(Edge.allCases.filter { saved[$0.rawValue] == true })
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotEdgeSensitivity") as? [String: Double] {
            for (raw, value) in saved {
                if let edge = Edge(rawValue: raw) { edgeMultipliers[edge] = value }
            }
        } else if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotActionSensitivity") as? [String: Double] {
            // Migrate the earlier per-action values onto the edges that
            // currently run those actions.
            for (raw, value) in saved {
                guard let action = EdgeAction(rawValue: raw) else { continue }
                for edge in Edge.allCases where assignments[edge] == action {
                    edgeMultipliers[edge] = value
                }
            }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotCornerTapCounts") as? [String: Int] {
            var counts: [TrackpadCorner: Int] = [:]
            for (raw, value) in saved {
                if let corner = TrackpadCorner(rawValue: raw) { counts[corner] = min(2, max(1, value)) }
            }
            applyCornerTapCounts(counts)
        } else {
            rawTouchMonitor.cornerRequiredTaps = cornerTapCounts
        }
        symbols = SymbolsStore.load()
        gestureBlacklist = Set(UserDefaults.standard.stringArray(forKey: "edgePilotGestureBlacklist") ?? [])
        if let data = UserDefaults.standard.data(forKey: profilesStorageKey),
           let savedProfiles = try? JSONDecoder().decode([String: AppProfile].self, from: data) {
            appProfiles = savedProfiles
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Log.lifecycle("Launched \(version) from \(Bundle.main.bundlePath); brightness \(currentBrightness), volume \(currentVolume)")
        Log.lifecycle("Accessibility \(AXIsProcessTrusted()); Screen Recording \(CGPreflightScreenCaptureAccess())")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 748),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        // The window is reused when the user reopens the app from the Dock
        // after closing it. Keep AppKit from releasing it on close.
        window.isReleasedWhenClosed = false
        window.title = "EdgePilot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        // Like System Settings, the green button is a vertical zoom, not a
        // full-screen button. Wide full screen left the 700 pt trackpad map
        // stranded in empty space, so the window stays at the user's width.
        // Follow the active Desktop instead of staying on the opening
        // one: the window is then present (and themed) on every Space,
        // including live-wallpaper Desktops where it is lifted above the
        // overlay while active. This replaces a manual All-Desktops assignment,
        // whose window WindowServer composites above the destination
        // Space's windows for ~0.5 s on every switch (a visible flash).
        window.collectionBehavior.insert(.fullScreenNone)
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.collectionBehavior.remove(.canJoinAllSpaces)
        window.delegate = self
        // Stock controls follow the selected palette; the custom surfaces use
        // the same choice through Ink.
        window.appearance = NSAppearance(named: AppTheme.current.appearance)
        window.backgroundColor = Ink.background
        window.minSize = NSSize(width: 1100, height: 640)
        // Width is locked at the default: no horizontal resizing at all
        // (min == max), so neither dragging nor opening a page (whose
        // fitting width once stretched the window) can widen the app.
        // Vertical resizing stays free.
        window.maxSize = NSSize(width: 1100, height: 10000)
        buildWindow()
        lastSettledWindowSize = currentCGWindowSize() ?? window.frame.size
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        // Wallpaper changes do not have a public NSWorkspace notification;
        // this distributed notification is what the system has posted for
        // years when a desktop picture changes.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemWallpaperChanged(_:)),
            name: Notification.Name("com.apple.desktop"),
            object: "BackgroundChanged"
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake(_:)),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        // didWake can be a dark wake with the display still asleep; this is
        // the real display-on event, after which ScreenCaptureKit can see
        // the desktop (subject to the lock screen).
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemScreensDidWake(_:)),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
        // Each Space can show its own desktop picture, and switching Space
        // does not post the wallpaper notification.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemSpaceChanged(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        // Occlusion-visible fires at transition start, well before the
        // Space notification, so the demote poll can start there.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowOcclusionChanged(_:)),
            name: NSWindow.didChangeOcclusionStateNotification,
            object: window
        )
        startLockScreenMonitoring()
        rawTouchMonitor.onDelta = { [weak self] edgeName, delta in
            DispatchQueue.main.async {
                guard let self, let edge = Edge(rawValue: edgeName) else { return }
                self.applyInput(edge: edge, delta: delta)
            }
        }
        pointerMonitor.onDelta = { [weak self] edge, delta in self?.applyInput(edge: edge, delta: delta) }
        let guardRef = cursorGuard
        rawTouchMonitor.onEdgePresence = { [weak self] edge, active in
            // Freeze on the raw contact thread. Waiting for the main queue lets
            // the pointer move first, and the freeze point then drifts a little
            // on every swipe.
            if active { guardRef.freeze() }
            Task { @MainActor in
                guard let self else { return }
                self.cursorGuard.suppressing = active && !self.usingPointerFallback
                if active && !self.usingPointerFallback {
                    self.cursorGuard.freeze()
                } else if self.practiceSessionActive && !self.usingPointerFallback {
                    // Whole-session Practice parking owns the freeze; the
                    // edge-lift release would hand the pointer back mid-session.
                    // (Gesture preview releases here: per-action freeze only.)
                } else {
                    self.cursorGuard.release()
                }
                if active { self.lastHapticLevels.removeAll() }
                // Presence end is the per-touch boundary even when the
                // contact dies without a lift callback (the typing latch
                // drops an in-flight swipe as a palm), so per-touch state
                // like the Undo / Redo tracker resets here too.
                if !active, let ended = Edge(rawValue: edge) {
                    self.edgePresenceEnded(ended)
                }
                switch edge {
                case "Left edge": self.levelHUD.setHeld(.left, held: active)
                case "Right edge": self.levelHUD.setHeld(.right, held: active)
                case "Top edge": self.levelHUD.setHeld(.top, held: active)
                case "Bottom edge": self.levelHUD.setHeld(.bottom, held: active)
                default: break
                }
            }
        }
        rawTouchMonitor.onEdgeHold = { [weak self] edgeName in
            DispatchQueue.main.async {
                // Holding still after a swipe is only a secondary trigger
                // when Option is actually held — without it, resting a
                // finger on the edge after adjusting must not fire anything.
                guard let self, let edge = Edge(rawValue: edgeName),
                      !self.inputSuspendedForBlacklist,
                      !self.appSwitcher.isActive,
                      !self.secondaryFiredEdges.contains(edge),
                      CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate),
                      self.activationKeyHeld() else { return }
                self.secondaryFiredEdges.insert(edge)
                self.runSecondaryAction(edge: edge)
            }
        }
        rawTouchMonitor.onEdgeLift = { [weak self] edgeName, velocity in
            DispatchQueue.main.async {
                guard let self, let edge = Edge(rawValue: edgeName) else { return }
                let wasSecondary = self.secondaryFiredEdges.contains(edge)
                self.secondaryFiredEdges.remove(edge)
                self.discreteFiredEdges.remove(edge)
                self.undoRedoTrackers.removeValue(forKey: edge)
                self.edgeVelocities.removeValue(forKey: edge)
                self.edgeLastDeltaAt.removeValue(forKey: edge)
                self.hardwareRefreshedEdges.remove(edge)
                self.hardwareGestureLastAt.removeValue(forKey: edge)
                // Lifting the finger releases Command, which commits the
                // system switcher and opens the highlighted app.
                if self.appSwitcher.isActive, self.appSwitcher.edge == edge {
                    self.appSwitcher.finish()
                    return
                }
                guard !wasSecondary,
                      self.assignments[edge]?.isDiscrete != true,
                      self.inputEnabled || self.practiceModeEnabled,
                      !self.inputSuspendedForBlacklist else { return }
                self.startMomentum(edge: edge, velocity: velocity)
            }
        }
        rawTouchMonitor.onCornerTap = { [weak self] corner in
            DispatchQueue.main.async {
                guard let self, self.cornerTapsEnabled,
                      !self.inputSuspendedForBlacklist,
                      self.activationKeyHeld() else { return }
                self.runCornerAction(corner)
            }
        }
        rawTouchMonitor.onActivationGateClosed = { [weak self] in
            DispatchQueue.main.async { self?.releaseGatedGesture() }
        }
        rawTouchMonitor.onContactFrame = { [weak self] points in
            DispatchQueue.main.async {
                guard let self else { return }
                // A second finger cancels the swipe without an edge lift.
                // Zero contacts is the normal finger lift: RawTouchMonitor
                // publishes this frame before onEdgeLift, so cancelling here
                // would dismiss the switcher instead of committing it.
                if self.appSwitcher.isActive, points.count > 1 {
                    self.appSwitcher.cancel()
                }
                // The hero shows only its demo dot; practice dots appear
                // only on the Trackpad page, and only for a single finger —
                // gestures are single-finger, so multi-touch shows nothing.
                let practiceVisible = self.practiceModeEnabled && !self.showingWelcome
                    && self.window.isKeyWindow
                if self.practiceModeEnabled, !self.showingWelcome,
                   let overlay = self.contactOverlay {
                    overlay.points = points.count == 1
                        ? points.map { CGPoint(x: $0.x, y: $0.y) }
                        : []
                    overlay.needsDisplay = true
                }
                self.updatePracticeCursor(points: points, active: practiceVisible)
            }
        }
        rawTouchMonitor.onStrokePresence = { active in
            // Freeze on the contact thread like edge presence, so the
            // pointer cannot drift before the main queue runs.
            if active { guardRef.freeze() }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.cursorGuard.suppressing = active && !self.usingPointerFallback
                if active {
                    if !self.usingPointerFallback { self.cursorGuard.freeze() }
                } else if !self.practiceSessionActive {
                    self.cursorGuard.release()
                }
                if !active {
                    self.liveStrokeHUD.hide()
                    self.contactOverlay?.strokePoints = []
                    if let overlay = self.contactOverlay { overlay.needsDisplay = true }
                }
            }
        }
        rawTouchMonitor.onStrokeBegan = { _ in }
        rawTouchMonitor.onStrokeMoved = { [weak self] points in
            DispatchQueue.main.async { self?.handleStrokeMoved(points) }
        }
        rawTouchMonitor.onStrokeFinished = { [weak self] points in
            DispatchQueue.main.async { self?.handleStrokeFinished(points) }
        }
        rawTouchMonitor.onStrokeCancelled = { [weak self] in
            DispatchQueue.main.async { self?.handleStrokeCancelled() }
        }
        if !restoreSavedWindowFrame() {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        moveWindowToActiveSpaceIfNeeded()
        Log.lifecycle("Main window shown")
        Log.lifecycle("Media keys available: \(MediaActions.canPostKeys), cursor guard available: \(CursorGuard.available)")
        hotkey.onTrigger = { [weak self] in self?.toggleInput(showFeedback: true) }
        switch hotkey.start() {
        case .registered:
            Log.lifecycle("Shortcut \(hotkey.shortcut.display) registered")
        case .conflict:
            shortcutState = .conflict
            Log.failure("Shortcut \(hotkey.shortcut.display) is already used by another app")
        case .failed:
            shortcutState = .failed
            Log.failure("Shortcut \(hotkey.shortcut.display) could not be registered")
        }
        updateInputStatus()
        makeStatusItem()
        let autoOff = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkAutoOff()
        }
        RunLoop.main.add(autoOff, forMode: .common)
        autoOffTimer = autoOff
        if !welcomeSeen {
            showingWelcome = true
            showWelcomePage()
        }
        if wallpaperThemeEnabled {
            startWallpaperThemeTracking()
            // Resolving needs an async screen sample: the stored palette
            // paints the first frame, then Auto corrects it if needed. With
            // one picture everywhere and an unchanged picture, skip the
            // launch capture entirely: it would flash the Screen Recording
            // indicator for a palette that is already on screen.
            if !showingWelcome {
                let identity = WallpaperTheme.fileIdentity()
                let storedIdentity = UserDefaults.standard.string(
                    forKey: Self.wallpaperSampleIdentityKey)
                if WallpaperTheme.shouldReuseSharedSeed(
                    wallpapersPerSpace: wallpapersPerSpace,
                    hasFullDisplayOverlay: WallpaperTheme.hasFullDisplayOverlay()),
                   let identity, let seed = WallpaperPaletteSeed.load(),
                   WallpaperTheme.identityMatches(identity, storedIdentity),
                   // The saved seed must be the seed cached for this identity:
                   // a deferred apply stores identity+cache seed before the
                   // palette commits, leaving load() holding the previous
                   // picture's seed. Trusting that pair would skip sampling
                   // and keep the old theme for the new picture.
                   cachedWallpaperSeed(for: identity)?.matches(seed) ?? true {
                    let spaceID = WallpaperTheme.activeSpaceID()
                    lastSampleFileBySpace[spaceID] = identity
                    wallpaperSeedBySpace[spaceID] = seed
                    rememberWallpaperSeed(seed, for: identity)
                    lastWallpaperSamplePermission = CGPreflightScreenCaptureAccess()
                    Log.lifecycle("Wallpaper theme: launch sample skipped (picture unchanged)")
                } else {
                    refreshWallpaperTheme(force: true)
                }
            }
        }
        if startInputOn {
            toggleInput()
        } else if practiceModeEnabled {
            // Practice is a rehearsal and never needs the input switch, so
            // restore its monitor even when input starts off.
            startPracticeMonitoring()
        }
        // Practice restored from defaults never went through a toggle, so
        // arm its Escape exit and park the pointer here.
        setPracticeEscapeMonitorEnabled(practiceSessionActive)
        freezePracticeCursorIfNeeded()
        hasCompletedLaunch = true
    }

    /// Turns input off after the configured idle interval. Any applied
    /// gesture resets the clock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // LaunchServices can promote a running hidden app back to a
        // foreground activation on reopen; re-apply accessory so the Dock
        // icon does not reappear while Hide from Dock is on.
        if hideFromDock { NSApp.setActivationPolicy(.accessory) }
        if !flag || NSApp.isHidden { presentMainWindow() }
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshAppearanceNow()
        // The cursor may already sit over a chip: that synthesized entry
        // must not raise its description pill (see HoverButton).
        if (notification.object as? NSWindow) === window {
            HoverButton.beginLandingSuppression(in: window)
            raiseAboveDesktopOverlayIfNeeded()
            freezePracticeCursorIfNeeded()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Losing the key window (another app, dialog, popover) hands the
        // pointer back; the next practice touch parks it again.
        setPracticeCursorFrozen(false)
        if (notification.object as? NSWindow) === window {
            HoverButton.endLandingSuppression()
            if !NSApp.isActive && !dockTransitionInFlight { window.level = .normal }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshScreenLockState()
        // A wake queued on a full-screen Space waits for a desktop Space;
        // activation is one more chance to run that fresh capture.
        attemptPendingWakeCapture()
        // Skip the launch activation: it must not call the private brightness
        // getter at startup. Only a return after resigning is a real switch
        // back to EdgePilot.
        if hasCompletedLaunch, activationRefreshArmed, !dockTransitionInFlight {
            refreshSystemState(reason: "activation")
        }
        // Leaving a full-screen app (or waking) can make AppKit re-read the
        // system appearance before the wallpaper sample resolves. Re-pin the
        // palette first, so the window and HUD never flash black/white.
        refreshAppearanceNow()
        moveWindowToActiveSpaceIfNeeded()
        raiseAboveDesktopOverlayIfNeeded()
        // A Hide-from-Dock toggle briefly deactivates and re-activates us
        // on purpose; rebuilding the window for a held-back palette inside
        // that synthetic cycle flashes the content. Leave it stale for the
        // next genuine activation instead.
        if dockTransitionInFlight { return }
        // A palette change that arrived while another app was frontmost was
        // held back to avoid a window flash; apply it now that we're active.
        if windowPaletteStale {
            rebuildWindowForPalette(note: "Wallpaper palette applied on activation")
        }
        updateInputStatus()
        // Returning from the Screen Recording prompt (or from changing the
        // wallpaper in System Settings) is the usual moment Auto can resolve.
        // With one picture everywhere the picture cannot change between
        // Spaces, so compare the file identity first: a capture on every
        // activation also flashed the Screen Recording indicator. A changed
        // permission is the exception: the sample can now read more than it
        // could before, so take one fresh look.
        let permission = CGPreflightScreenCaptureAccess()
        let permissionChanged = lastWallpaperSamplePermission != nil
            && lastWallpaperSamplePermission != permission
        refreshWallpaperTheme(force: permissionChanged,
                              onlyIfChanged: !wallpapersPerSpace && !permissionChanged)
        // Granting or revoking Screen Recording while Settings is open
        // changes whether the Appearance card offers the warning row.
        if selectedPage == "Settings",
           settingsWallpaperWarningShown != wallpaperPermissionNeeded() {
            rebuildSettingsPreservingScroll()
        }
    }

    func applicationDidUnhide(_ notification: Notification) {
        refreshAppearanceNow()
        attemptPendingWakeCapture()
        // A palette that arrived while the app was hidden was held back;
        // apply it now even if activation never fired a second time.
        if windowPaletteStale || pendingPalette != nil {
            rebuildWindowForPalette(note: "Wallpaper palette applied after unhide")
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        activationRefreshArmed = true
        // During a Hide-from-Dock transition the window is temporarily
        // floating; resetting here (the policy switch resigns us
        // synchronously) would drop it behind the front app for a frame.
        if !dockTransitionInFlight { window.level = .normal }
        setPracticeCursorFrozen(false)
    }

    @objc func toggleHaptics(_ sender: ThemedSwitch) {
        hapticsEnabled = sender.state == .on
        lastHapticLevels.removeAll()
        UserDefaults.standard.set(hapticsEnabled, forKey: "edgePilotHaptics")
        Log.lifecycle("Haptic ticks \(hapticsEnabled ? "enabled" : "disabled")")
    }

}

extension AppDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        saveWindowFrame()
        brightnessBlackout.dismiss()
        appSwitcher.cancel()
        rawTouchMonitor.stop()
        pointerMonitor.stop()
        stopVisibleHardwareHUDPolling()
        keyboardBrightness.stop()
        cursorGuard.stop()
        hotkey.stop()
    }
}
