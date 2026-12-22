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
    private var navButtons: [String: NSButton] = [:]
    private let pointerMonitor = PointerEdgeMonitor()
    let rawTouchMonitor = RawTouchMonitor()
    var usingPointerFallback = false
    var typingGuardEnabled = true
    private var requiresInputMonitoring = false
    var inputSettingsButton: NSButton!
    var accessibilityButton: NSButton!
    var accessibilityStatus: NSTextField?
    var inputMonitoringStatus: NSTextField?
    var launchAtLoginToggle: NSControl?
    var currentBrightness = 0.5
    var currentVolume = 0.5
    var currentKeyboard = 0.5
    var mediaAccumulator = 0.0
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
    var customPresets: [CustomPreset] = []
    var builtInPresets: [String: CustomPreset] = [:]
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
    var autoOffMinutes: Double = 0
    var lastGestureAt = Date()
    private var autoOffTimer: Timer?
    var autoOffButtons: [NSButton] = []
    var zoneReadouts: [Int: NSTextField] = [:]
    var contactOverlay: ContactOverlayView?
    /// True while the real pointer is parked for a practice gesture.
    private var practiceCursorFrozen = false
    /// Name of the surface that last toggled practice ("Practice mode" on
    /// Trackpad/menu, "Gesture preview" on the Gestures page), so feedback
    /// echoes the control that was used. The state itself is one flag.
    private var practiceSourceName = "Practice mode"
    private var practiceEscapeMonitor: Any?
    /// True only in a Practice mode session (Trackpad pill / menu bar):
    /// the whole-session parking and Esc exit belong to that surface.
    /// Gesture preview (Gestures-page switch) freezes per action only.
    var practiceSessionActive: Bool {
        practiceModeEnabled && practiceSourceName == "Practice mode"
    }

    /// Gesture preview rehearsing with real input off: per-action freeze
    /// only (edge presence / corner zone), never session parking.
    private var gesturePreviewOnlyActive: Bool {
        practiceModeEnabled && practiceSourceName == "Gesture preview"
            && !inputEnabled && !usingPointerFallback
    }

    var practiceCaptionText: String {
        practiceSessionActive
            ? "Practice mode · live touch · Esc to exit"
            : "\(practiceSourceName) · live touch"
    }

    var trackpadPresetsButton: NSButton?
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
    var secondaryFiredEdges: Set<Edge> = []
    var momentumVelocity: [Edge: Double] = [:]
    var momentumTimers: [Edge: Timer] = [:]
    let appSwitcher = AppSwitcherSession()
    /// Dark-mode toggles are serialized: two processes launched ~0.5 s apart
    /// can both read "not dark" and both set dark, losing one toggle (and
    /// showing the wrong badge twice). One in flight at a time; a request
    /// during flight queues as a single pending toggle.
    var darkModeToggleInFlight = false
    var pendingDarkModeToggle: Edge?
    /// Haptic ticks stay off until the user turns them on (default off).
    var hapticsEnabled = false
    var lastHapticLevels: [EdgeAction: Double] = [:]
    var lastHapticAt: [EdgeAction: TimeInterval] = [:]
    private let activationGate = ActivationGate()
    var activationDetailLabel: NSTextField?
    var activationKeyClearButton: NSButton?
    var currentOutputName: String?
    var currentOutputSymbol = "speaker.wave.2.fill"
    /// Per-display brightness accumulators/persistence (external monitors).
    var displayLevels: [CGDirectDisplayID: Double] = [:]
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
    var lastWallpaperThemeCheck = Date.distantPast
    var wallpaperIdentityTimer: Timer?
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
    /// Palette seeds keyed by wallpaper identity, not just the Desktop, so
    /// changing wallpaper and returning to an earlier picture restores that
    /// picture's previous palette even within the same Space.
    struct CachedWallpaperSeed: Codable {
        var identity: String
        var seed: WallpaperPaletteSeed
    }
    var wallpaperSeedCache: [CachedWallpaperSeed] = []
    static let wallpaperSeedCacheKey = "edgePilotWallpaperSeedCacheV2"
    static let wallpaperSeedCacheLimit = 24
    /// Space seen by the last identity-watcher tick. A Space switch shows a
    /// static picture, so it can skip the crossfade settle wait that an
    /// in-place picture edit needs.
    var lastWallpaperIdentitySpace: UInt64?
    /// The seed behind `Ink.wallpaper`, kept so a repeated sample does not
    /// rebuild the window for an invisible jitter.
    var lastWallpaperSeed: WallpaperPaletteSeed?
    /// Palette changed while EdgePilot was not the active app (or its window
    /// was on another Space). Rebuilding then made the window jump forward
    /// during a Space swipe, so the rebuild waits for activation.
    var windowPaletteStale = false
    /// Coalesces rapid palette rebuilds; only the latest may cross-dissolve.
    var paletteGeneration = 0
    var paletteSnapshotView: NSImageView?
    /// When the current Space was entered. A palette applied just after a
    /// switch is snapped in rather than faded: the window has only just
    /// appeared, so a fade reads as the window vanishing for half a second.
    var lastSpaceChange = Date.distantPast
    /// Picture identity behind the stored palette, so a launch with an
    /// unchanged wallpaper can reuse it without capturing the screen (the
    /// capture is what shows the purple Screen Recording dot at startup).
    static let wallpaperSampleIdentityKey = "edgePilotWallpaperSampleIdentity"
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
    /// Practice can run its own monitoring while the user's input switch stays
    /// off, so rehearsing never turns real gestures on.
    private var practiceMonitoring = false
    var inputStatus: NSTextField!
    private var inputSwitch: ThemedSwitch?
    private var inputStatusDot: NSView?
    private var shortcutButton: NSButton!
    var shortcutState = HotkeyManager.Registration.registered
    var cornerTapsEnabled = true
    let hotkey = HotkeyManager()
    private let shortcutRecorder = ShortcutRecorder()
    let levelHUD = LevelHUD()
    let inputHUD = InputHUD()
    let brightnessBlackout = BrightnessBlackout()
    let keyboardBrightness = KeyboardBrightness()
    let cursorGuard = CursorGuard()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep regular policy so the app menu, window activation and Dock
        // registration remain stable. Forget the retired accessory setting.
        UserDefaults.standard.removeObject(forKey: "edgePilotHideFromDock")
        NSApp.setActivationPolicy(.regular)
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
        hapticsEnabled = UserDefaults.standard.bool(forKey: "edgePilotHaptics")
        configureActivationGate()
        loadActivationSettings()
        if let saved = UserDefaults.standard.dictionary(forKey: "edgePilotDisplayBrightness") as? [String: Double] {
            for (raw, level) in saved {
                if let id = UInt32(raw) { displayLevels[id] = level }
            }
        }
        refreshOutputDeviceInfo()
        SystemActions.onDefaultOutputDeviceChanged = { [weak self] in
            self?.refreshOutputDeviceInfo()
        }
        SystemActions.installDefaultOutputListener()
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
            for (raw, value) in saved {
                if let corner = TrackpadCorner(rawValue: raw) { cornerTapCounts[corner] = min(2, max(1, value)) }
            }
        }
        rawTouchMonitor.cornerRequiredTaps = cornerTapCounts
        gestureBlacklist = Set(UserDefaults.standard.stringArray(forKey: "edgePilotGestureBlacklist") ?? [])
        if let data = UserDefaults.standard.data(forKey: "edgePilotCustomPresets"),
           let saved = try? JSONDecoder().decode([CustomPreset].self, from: data) {
            customPresets = saved
        }
        builtInPresets = Self.seedBuiltInPresets()
        if let data = UserDefaults.standard.data(forKey: "edgePilotBuiltInPresets"),
           let saved = try? JSONDecoder().decode([String: CustomPreset].self, from: data) {
            for (id, preset) in saved { builtInPresets[id] = preset }
        }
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
        // Keep the main window on the Desktop where it is opened. Live
        // wallpaper overlays on other Desktops should remain unobstructed.
        window.collectionBehavior.insert(.fullScreenNone)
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
        // Each Space can show its own desktop picture, and switching Space
        // does not post the wallpaper notification.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemSpaceChanged(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification,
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
                self.edgeVelocities.removeValue(forKey: edge)
                self.edgeLastDeltaAt.removeValue(forKey: edge)
                // Lifting the finger releases Command, which commits the
                // system switcher and opens the highlighted app.
                if self.appSwitcher.isActive, self.appSwitcher.edge == edge {
                    self.appSwitcher.finish()
                    return
                }
                guard !wasSecondary,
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
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
                if !wallpapersPerSpace, let identity,
                   let seed = WallpaperPaletteSeed.load(),
                   WallpaperTheme.identityMatches(identity, storedIdentity) {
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
    }

    /// Turns input off after the configured idle interval. Any applied
    /// gesture resets the clock.
    private func checkAutoOff() {
        guard inputEnabled, autoOffMinutes > 0,
              Date().timeIntervalSince(lastGestureAt) >= autoOffMinutes * 60 else { return }
        Log.lifecycle("Input auto-off after \(Int(autoOffMinutes)) min idle")
        toggleInput()
    }

    /// Closing the window must not quit: gestures and the menu bar item keep
    /// running in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { presentMainWindow() }
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshAppearanceNow()
        // The cursor may already sit over a chip: that synthesized entry
        // must not raise its description pill (see HoverButton).
        if (notification.object as? NSWindow) === window {
            HoverButton.beginLandingSuppression(in: window)
            freezePracticeCursorIfNeeded()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Losing the key window (another app, dialog, popover) hands the
        // pointer back; the next practice touch parks it again.
        setPracticeCursorFrozen(false)
        if (notification.object as? NSWindow) === window {
            HoverButton.endLandingSuppression()
            if !NSApp.isActive { window.level = .normal }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Leaving a full-screen app (or waking) can make AppKit re-read the
        // system appearance before the wallpaper sample resolves. Re-pin the
        // palette first, so the window and HUD never flash black/white.
        refreshAppearanceNow()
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

    func applicationDidResignActive(_ notification: Notification) {
        window.level = .normal
        setPracticeCursorFrozen(false)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: 1100, height: frameSize.height)
    }

    /// Zoom keeps the window's width and grows it to the screen's full visible
    /// height, preserving the top edge. This is the vertical "plus" behaviour
    /// used by System Settings now that full screen is disabled.
    /// A page whose fitting width overshoots can still grow the window
    /// programmatically, bypassing both min/max and the resize delegate.
    /// Pull the width back to the locked 1100 while keeping the left edge
    /// fixed, so the window never jumps to the right.
    private func normalizeWindowWidth() {
        guard window != nil else { return }
        let frame = window.frame
        guard abs(frame.width - 1100) > 0.5 else { return }
        var normalized = frame
        normalized.size.width = 1100
        window.setFrame(normalized, display: true)
        Log.lifecycle("Normalised window width \(Int(frame.width)) → 1100")
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        // Explicit toggle: remember the frame from before zooming so a
        // second click on the green button restores exactly that size and
        // position, instead of AppKit guessing from frame equality.
        let current = window.frame
        func sameFrame(_ a: NSRect, _ b: NSRect) -> Bool {
            abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1
                && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
        }
        if let zoomed = zoomedFrame, sameFrame(current, zoomed), let saved = preZoomFrame {
            zoomedFrame = nil
            preZoomFrame = nil
            Log.lifecycle("Unzoom to saved frame \(saved)")
            return saved
        }
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? newFrame
        var frame = current
        let top = frame.maxY
        frame.size.height = visible.height
        frame.origin.y = top - frame.height
        if frame.origin.y < visible.minY { frame.origin.y = visible.minY }
        if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        preZoomFrame = current
        zoomedFrame = frame
        Log.lifecycle("Zoom to standard frame \(frame) (saved \(current))")
        return frame
    }

    func buildWindow() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.background.cgColor
        window.contentView = root

        let side = makeSidebar()
        root.addSubview(side)
        side.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            side.leadingAnchor.constraint(equalTo: root.leadingAnchor), side.topAnchor.constraint(equalTo: root.topAnchor),
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor), side.widthAnchor.constraint(equalToConstant: 236)
        ])

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .allowed
        scroll.borderType = .noBorder
        scroll.contentView.drawsBackground = false
        root.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: side.trailingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        // Pages are laid out top-down from the document view. A flipped
        // document keeps the page at the top, and the low-priority height
        // match keeps short pages centred in the viewport without clipping
        // long ones.
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        content = document
        // Cap the page column at 1100 pt and centre it, so very wide (or
        // full-screen) windows don't stretch cards edge-to-edge; the
        // near-required width match yields to the cap when the viewport
        // is wider than it.
        let widthMatch = document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        widthMatch.priority = NSLayoutConstraint.Priority(rawValue: 999)
        NSLayoutConstraint.activate([
            document.centerXAnchor.constraint(equalTo: scroll.contentView.centerXAnchor),
            document.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(lessThanOrEqualTo: scroll.contentView.trailingAnchor),
            document.widthAnchor.constraint(lessThanOrEqualToConstant: 1100),
            widthMatch,
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor)
        ])
        let viewportHeight = document.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor)
        viewportHeight.priority = .defaultLow
        viewportHeight.isActive = true
        openPage(selectedPage)
        // The page rebuild replaces the sidebar status fields; repaint them so
        // a palette change cannot leave practice or input state stale.
        updateInputStatus()
    }

    private func makeSidebar() -> NSView {
        // The sidebar is the functional layer, so it gets the real system
        // material. Content below stays opaque.
        let side = NSVisualEffectView()
        side.material = .sidebar
        // Blend inside the window rather than sampling the desktop, so the
        // sidebar stays consistent over any wallpaper.
        side.blendingMode = .withinWindow
        side.state = .followsWindowActiveState
        side.appearance = NSAppearance(named: AppTheme.current.appearance)

        // A translucent tint brings the system material to the selected
        // palette: deep green-black in dark, near-white in light.
        let tint = NSView()
        tint.wantsLayer = true
        tint.layer?.backgroundColor = Ink.sidebarTint.cgColor
        add(tint, to: side, constraints: [
            tint.leadingAnchor.constraint(equalTo: side.leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            tint.topAnchor.constraint(equalTo: side.topAnchor),
            tint.bottomAnchor.constraint(equalTo: side.bottomAnchor)
        ])

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = Ink.stroke.cgColor
        add(divider, to: side, constraints: [
            divider.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            divider.topAnchor.constraint(equalTo: side.topAnchor),
            divider.bottomAnchor.constraint(equalTo: side.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1)
        ])

        let brandIcon = NSImageView()
        brandIcon.image = NSApp.applicationIconImage
            ?? NSImage(systemSymbolName: "rectangle.split.2x2.fill", accessibilityDescription: "EdgePilot")
        brandIcon.imageScaling = .scaleProportionallyUpOrDown
        brandIcon.widthAnchor.constraint(equalToConstant: 30).isActive = true
        brandIcon.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let brandName = label("EdgePilot", size: 15, color: Ink.primary, weight: .semibold)
        let brandCaption = NSTextField(labelWithString: "TRACKPAD CONTROLS")
        brandCaption.attributedStringValue = NSAttributedString(
            string: "TRACKPAD CONTROLS",
            attributes: [.font: Ink.type(10, .medium), .foregroundColor: Ink.faint, .kern: 1.1]
        )
        let brandText = vertical([brandName, brandCaption], spacing: 1)
        let brand = horizontal([brandIcon, brandText], spacing: 10)
        add(brand, to: side, constraints: [
            brand.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 20),
            brand.trailingAnchor.constraint(lessThanOrEqualTo: side.trailingAnchor, constant: -14),
            brand.topAnchor.constraint(equalTo: side.topAnchor, constant: 52),
            brand.heightAnchor.constraint(equalToConstant: 34)
        ])

        let nav = vertical([], spacing: 4)
        let sections: [(String, [(String, String, String)])] = [
            ("CONTROLS", [("Trackpad", "rectangle.split.2x2", "1"),
                          ("Apps", "square.stack.3d.up", "2")]),
            ("GESTURES", [("Gestures", "hand.tap", "3"),
                          ("Devices", "display", "4")]),
            ("PREFERENCES", [("Settings", "gearshape", ","),
                             ("How to Use", "questionmark.circle", "5")])
        ]
        for (sectionIndex, (section, items)) in sections.enumerated() {
            if sectionIndex > 0 {
                let spacerView = NSView()
                spacerView.heightAnchor.constraint(equalToConstant: 8).isActive = true
                nav.addArrangedSubview(spacerView)
            }
            let header = eyebrow(section)
            nav.addArrangedSubview(header)
            for (name, icon, key) in items {
                let button = SidebarButton(title: "", target: self, action: #selector(navigate(_:)))
                button.identifier = NSUserInterfaceItemIdentifier(name)
                button.configure(symbolIcon: icon, name: name)
                button.isBordered = false
                button.wantsLayer = true
                button.layer?.cornerRadius = 9
                button.layer?.cornerCurve = .continuous
                button.focusRingType = .exterior
                button.toolTip = "\(name) (⌘\(key))"
                button.heightAnchor.constraint(equalToConstant: 36).isActive = true
                button.isSelected = name == selectedPage
                navButtons[name] = button
                nav.addArrangedSubview(button)
                button.widthAnchor.constraint(equalTo: nav.widthAnchor).isActive = true
            }
        }
        add(nav, to: side, constraints: [
            nav.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            nav.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            nav.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 32)
        ])

        let statusWrap = NSView()
        statusWrap.wantsLayer = true
        statusWrap.layer?.backgroundColor = Ink.inset.cgColor
        statusWrap.layer?.cornerRadius = 12
        statusWrap.layer?.cornerCurve = .continuous
        statusWrap.layer?.borderWidth = 1
        statusWrap.layer?.borderColor = Ink.stroke.cgColor

        let statusTitle = label("Input", size: 12, color: Ink.primary, weight: .semibold)
        let toggle = ThemedSwitch()
        toggle.state = inputEnabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleInputFromSwitch(_:))
        toggle.controlSize = .small
        toggle.setAccessibilityLabel("Edge controls")
        inputSwitch = toggle
        let switchRow = horizontal([statusTitle, spacer(), toggle], spacing: 8)
        add(switchRow, to: statusWrap, constraints: [
            switchRow.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 13),
            switchRow.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -11),
            switchRow.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 11)
        ])

        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.backgroundColor = Ink.faint.cgColor
        statusDot.layer?.cornerRadius = 3
        statusDot.widthAnchor.constraint(equalToConstant: 6).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 6).isActive = true
        inputStatusDot = statusDot
        inputStatus = label("Off — \(hotkey.shortcut.hint) to start", size: 11, color: Ink.muted)
        inputStatus.lineBreakMode = .byWordWrapping
        inputStatus.maximumNumberOfLines = 2
        add(statusDot, to: statusWrap, constraints: [
            statusDot.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 14),
            statusDot.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 41)
        ])
        add(inputStatus, to: statusWrap, constraints: [
            inputStatus.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 7),
            inputStatus.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -12),
            inputStatus.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 36)
        ])

        shortcutButton = NSButton(title: "Change shortcut", target: self, action: #selector(editShortcut))
        shortcutButton.isBordered = false
        shortcutButton.font = Ink.type(11, .semibold)
        shortcutButton.contentTintColor = Ink.accent
        shortcutButton.focusRingType = .exterior
        shortcutButton.toolTip = "Change the input shortcut (currently \(hotkey.shortcut.hint))"
        add(shortcutButton, to: statusWrap, constraints: [
            shortcutButton.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 12),
            shortcutButton.bottomAnchor.constraint(equalTo: statusWrap.bottomAnchor, constant: -9)
        ])

        add(statusWrap, to: side, constraints: [
            statusWrap.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            statusWrap.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            statusWrap.bottomAnchor.constraint(equalTo: side.bottomAnchor, constant: -14),
            statusWrap.heightAnchor.constraint(equalToConstant: 104)
        ])
        return side
    }

    /// First-launch hero: the live diagram with an animated demo loop, so
    /// the very first thing a new user does is play with the trackpad map.
    func refreshOutputDeviceInfo() {
        if let device = SystemActions.currentOutputDevice() {
            currentOutputName = device.name
            currentOutputSymbol = Self.outputSymbol(for: device)
        }
        if let volume = SystemActions.currentVolume() {
            currentVolume = volume
        }
    }

    func makeToggleRow() -> NSView {
        let row = horizontal([], spacing: 12)
        row.distribution = .fillEqually
        let items: [(String, String, String, Selector, Bool)] = [
            ("Corner taps", "Tap a corner for a quick action", "hand.tap", #selector(toggleCornerTaps(_:)), cornerTapsEnabled),
            ("Typing guard", "Ignore edge swipes for 1 s after typing", "keyboard", #selector(toggleTypingGuard(_:)), typingGuardEnabled)
        ]
        for (name, detail, icon, action, on) in items {
            let tile = card(radius: 12)
            let iconField = symbol(icon, color: Ink.accent, size: 12)
            iconField.imageAlignment = .alignCenter
            iconField.wantsLayer = true
            iconField.layer?.backgroundColor = Ink.accent.withAlphaComponent(0.12).cgColor
            iconField.layer?.cornerRadius = 7
            let copy = vertical([label(name, size: 12, color: Ink.primary, weight: .semibold),
                                 label(detail, size: 11, color: Ink.muted)], spacing: 2)
            let toggle = ThemedSwitch()
            toggle.state = on ? .on : .off
            toggle.controlSize = .small
            toggle.setAccessibilityLabel(name)
            toggle.target = self
            toggle.action = action
            let line = horizontal([iconField, copy, spacer(), toggle], spacing: 10)
            add(line, to: tile, constraints: [
                line.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 13),
                line.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -12),
                line.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
            ])
            row.addArrangedSubview(tile)
        }
        return row
    }

    @objc func toggleInput() {
        toggleInput(showFeedback: false)
    }

    /// Starts whichever monitor is available. Shared by the input toggle
    /// and by blacklist resume, so both paths behave identically.
    private func startInputMonitoring() {
        // Real-input mode manages the freeze per gesture; drop any
        // whole-session practice parking first unless Practice mode owns it.
        if !practiceSessionActive { setPracticeCursorFrozen(false) }
        do {
            try rawTouchMonitor.start()
            inputEnabled = true
            usingPointerFallback = false
            Log.input("Raw trackpad monitoring started")
            Log.input(cursorGuard.start() ? "Cursor guard started" : "Cursor guard unavailable (Accessibility required)")
            configureAuxiliaryMonitor()
        } catch {
            Log.input("Raw trackpad monitoring unavailable (\(error)); trying pointer fallback")
            cursorGuard.stop()
            usingPointerFallback = true
            if configureAuxiliaryMonitor() {
                inputEnabled = true
                Log.input("Pointer fallback started")
            } else {
                usingPointerFallback = false
                inputEnabled = false
                requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess
                Log.failure("Pointer fallback failed to start; input monitoring granted: \(!requiresInputMonitoring)")
                inputStatus.stringValue = requiresInputMonitoring
                    ? "Allow Input Monitoring for fallback"
                    : "Pointer fallback could not start"
                inputSettingsButton?.isHidden = false
            }
        }
    }

    /// Monitoring for rehearsal only. Practice calls this when the user's
    /// input switch is off, so the previews show up without arming real
    /// gestures; stopping practice or turning input on takes over cleanly.
    private func startPracticeMonitoring() {
        guard !inputEnabled, !practiceMonitoring else { return }
        do {
            try rawTouchMonitor.start()
            practiceMonitoring = true
            usingPointerFallback = false
            Log.input("Practice monitoring started with input off")
            Log.input(cursorGuard.start() ? "Cursor guard started" : "Cursor guard unavailable (Accessibility required)")
            configureAuxiliaryMonitor()
        } catch {
            Log.input("Practice monitoring unavailable (\(error)); trying pointer fallback")
            usingPointerFallback = true
            if configureAuxiliaryMonitor() {
                practiceMonitoring = true
                Log.input("Practice pointer fallback started")
            } else {
                usingPointerFallback = false
                practiceMonitoring = false
                requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess
                Log.failure("Practice fallback failed to start")
            }
        }
        updateInputStatus()
        updateStatusItem()
    }

    private func stopPracticeMonitoring() {
        guard practiceMonitoring, !inputEnabled else { return }
        rawTouchMonitor.stop()
        pointerMonitor.stop()
        practiceMonitoring = false
        usingPointerFallback = false
        requiresInputMonitoring = false
        setPracticeCursorFrozen(false)
        cursorGuard.stop()
        Log.input("Practice monitoring stopped")
        updateInputStatus()
        updateStatusItem()
    }

    /// Parks the pointer immediately for a Practice session, which also
    /// covers started-with-input-on and restored-from-defaults launches.
    private func freezePracticeCursorIfNeeded() {
        guard practiceSessionActive, !showingWelcome,
              window.isKeyWindow, !usingPointerFallback,
              inputEnabled || practiceMonitoring else { return }
        setPracticeCursorFrozen(true)
    }

    /// Practice draws the finger on the pad while the same finger drives
    /// the screen pointer, and the pointer stays visible throughout so it
    /// is never an unknown cursor. Practice mode parks it for the whole
    /// session (Esc exits to hand it back). Gesture preview freezes it
    /// only while an action is engaged: edges freeze via edge presence
    /// (the same path as real gestures), corners freeze here while the
    /// single touch sits in a corner zone, since corners have no presence
    /// signal. Everywhere else the pointer is free. With real input on,
    /// the gesture path already freezes per swipe, so this stays away.
    private func updatePracticeCursor(points: [RawTouchMonitor.ContactPoint], active: Bool) {
        guard active, !usingPointerFallback else {
            setPracticeCursorFrozen(false)
            return
        }
        if practiceSessionActive {
            setPracticeCursorFrozen(true)
            return
        }
        if gesturePreviewOnlyActive {
            let corner = rawTouchMonitor.cornerZone
            let inCorner = points.count == 1 && points.contains { point in
                (point.x <= corner || point.x >= 1 - corner)
                    && (point.y <= corner || point.y >= 1 - corner)
            }
            setPracticeCursorFrozen(inCorner)
            return
        }
        setPracticeCursorFrozen(false)
    }

    func setPracticeCursorFrozen(_ frozen: Bool) {
        guard practiceCursorFrozen != frozen else { return }
        practiceCursorFrozen = frozen
        if frozen {
            cursorGuard.freeze()
        } else {
            cursorGuard.release()
        }
    }

    /// Escape is the way out while the pointer is parked for a whole
    /// Practice session: the Exit button is unreachable by mouse, so the
    /// keyboard has to release it. Installed only in a Practice mode
    /// session (Gesture preview never freezes, so it needs no exit),
    /// and never steals Escape from dialogs, popovers or the dropdown,
    /// which have their own Escape handling (the key-window guard also
    /// excludes sheets/panels, where the main window is not key).
    func setPracticeEscapeMonitorEnabled(_ enabled: Bool) {
        if enabled {
            guard practiceEscapeMonitor == nil else { return }
            practiceEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.keyCode == 53, self.practiceModeEnabled,
                      self.window.isKeyWindow, !self.statusDropdownOpen,
                      self.activePopover == nil, self.themedDialogPanel == nil,
                      self.editSession == nil else { return event }
                self.setPracticeMode(false, name: self.practiceSourceName)
                return nil
            }
        } else if let monitor = practiceEscapeMonitor {
            NSEvent.removeMonitor(monitor)
            practiceEscapeMonitor = nil
        }
    }

    /// Blacklisted apps suspend monitoring entirely (no actions, no cursor
    /// freeze); leaving the app resumes it when input is on. The input
    /// toggle itself is untouched, so the menu bar state stays truthful.
    func updateBlacklistState(for bundleIdentifier: String?) {
        let blocked = bundleIdentifier.map { gestureBlacklist.contains($0) } ?? false
        guard blocked != inputSuspendedForBlacklist else { return }
        inputSuspendedForBlacklist = blocked
        if blocked {
            if inputEnabled {
                rawTouchMonitor.stop()
                pointerMonitor.stop()
                levelHUD.releaseAll()
                cursorGuard.stop()
            } else if practiceMonitoring {
                rawTouchMonitor.stop()
                pointerMonitor.stop()
                practiceMonitoring = false
                practiceCursorFrozen = false
                cursorGuard.stop()
            }
            Log.lifecycle("Gestures suspended in \(bundleIdentifier ?? "app") (blocked app)")
        } else {
            if inputEnabled {
                startInputMonitoring()
            } else if practiceModeEnabled {
                startPracticeMonitoring()
            }
            Log.lifecycle("Gestures resumed after blocked app")
        }
        updateInputStatus()
    }

    /// The global shortcut passes `showFeedback` so a full-screen app, where
    /// the menu bar icon is hidden, still gets a brief state confirmation.
    func toggleInput(showFeedback: Bool) {
        if inputEnabled {
            appSwitcher.cancel()
            rawTouchMonitor.stop()
            pointerMonitor.stop()
            // A black screen with gestures off would have no gesture exit.
            brightnessBlackout.dismiss()
            inputEnabled = false
            practiceMonitoring = false
            usingPointerFallback = false
            requiresInputMonitoring = false
            inputSettingsButton?.isHidden = false
            updateInputStatus()
            if showFeedback { showInputState(on: false) }
            levelHUD.releaseAll()
            cursorGuard.stop()
            for edge in Edge.allCases { cancelMomentum(edge) }
            // Turning input off should not end an active rehearsal.
            if practiceModeEnabled { startPracticeMonitoring() }
        } else {
            startInputMonitoring()
            if inputEnabled {
                practiceMonitoring = false
                updateInputStatus()
                lastGestureAt = Date()
                if showFeedback { showInputState(on: true) }
            }
        }
        updateStatusItem()
    }

    private func showInputState(on: Bool) {
        guard frontmostWindowIsFullScreen() else { return }
        inputHUD.show(on: on)
    }

    /// The menu bar, and with it the status item, is hidden while another app
    /// is full screen. Accessibility is already used elsewhere; when it is not
    /// granted, prefer showing the confirmation over staying silent.
    private func frontmostWindowIsFullScreen() -> Bool {
        guard AXIsProcessTrusted() else { return true }
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let axApp = AXUIElementCreateApplication(front.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, "AXFullScreen" as CFString, &value) == .success,
              let isFullScreen = value as? Bool else { return false }
        return isFullScreen
    }

    @objc func toggleHaptics(_ sender: ThemedSwitch) {
        hapticsEnabled = sender.state == .on
        lastHapticLevels.removeAll()
        UserDefaults.standard.set(hapticsEnabled, forKey: "edgePilotHaptics")
        Log.lifecycle("Haptic ticks \(hapticsEnabled ? "enabled" : "disabled")")
    }

    @objc func changeActivationKey(_ sender: NSButton) {
        switch sender.tag {
        case 0:
            activationGate.mode = .always
        case 1:
            activationGate.mode = .fn
        case 2:
            // "Hold key" without a chosen modifier asks for one first.
            guard activationGate.modifier != nil else {
                presentActivationModifierMenu(from: sender)
                return
            }
            activationGate.mode = .modifier
        default:
            return
        }
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key \(activationGate.description)")
    }

    @objc private func chooseActivationModifierFromPopover(_ sender: NSButton) {
        activePopover?.performClose(nil)
        activePopover = nil
        HoverButton.setTipsSuppressed(false)
        setActivationModifier(tag: sender.tag)
    }

    private func setActivationModifier(tag: Int) {
        let flags: NSEvent.ModifierFlags
        switch tag {
        case 0: flags = .control
        case 1: flags = .option
        case 2: flags = .command
        case 3: flags = .shift
        default: return
        }
        activationGate.modifier = flags
        activationGate.mode = .modifier
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key hold \(Shortcut.symbol(for: flags))")
    }

    @objc func clearActivationModifier() {
        activationGate.modifier = nil
        activationGate.mode = .always
        persistActivationSettings()
        refreshActivationButtons()
        Log.lifecycle("Activation key always")
    }

    private func presentActivationModifierMenu(from button: NSButton) {
        // Same themed popover as the preset/app pickers. A stock NSMenu here
        // read as a foreign, system-gray list inside the Ink settings card.
        let choices: [(title: String, symbol: String, flags: NSEvent.ModifierFlags)] = [
            ("Control", "control", .control),
            ("Option", "option", .option),
            ("Command", "command", .command),
            ("Shift", "shift", .shift)
        ]
        let rows = choices.enumerated().map { index, choice in
            popoverRow(symbol: choice.symbol, title: choice.title,
                       selected: activationGate.modifier == choice.flags,
                       action: #selector(chooseActivationModifierFromPopover(_:)),
                       tag: index)
        }
        presentPopover(rows: rows, anchor: button, preferredEdge: .minY,
                       highlightsAnchor: false)
    }

    private func configureAppSwitcher() {
        appSwitcher.setStatus = { [weak self] text in self?.inputStatus.stringValue = text }
        appSwitcher.refreshChips = { [weak self] in self?.refreshChipMeters() }
        appSwitcher.haptic = { [weak self] in self?.hapticStep() }
        appSwitcher.suppressTyping = { [weak self] in
            self?.rawTouchMonitor.suppressTypingUntil = Date().addingTimeInterval(1.2)
        }
        appSwitcher.postKey = { [weak self] keyCode, flags in
            self?.postKeyCombo(keyCode: keyCode, flags: flags) ?? false
        }
        appSwitcher.presentMainWindow = { [weak self] in self?.presentMainWindow() }
    }

    private func configureActivationGate() {
        activationGate.isPracticeMode = { [weak self] in self?.practiceModeEnabled ?? false }
        activationGate.applyToMonitor = { [weak self] mode, modifier, practice in
            guard let self else { return }
            self.rawTouchMonitor.activationMode = mode.rawValue
            self.rawTouchMonitor.activationModifierFlags = modifier.map { $0.rawValue } ?? 0
            self.rawTouchMonitor.practiceMode = practice
        }
        activationGate.onRelease = { [weak self] in self?.releaseGatedGesture() }
    }

    private func persistActivationSettings() {
        activationGate.persist()
    }

    private func loadActivationSettings() {
        activationGate.load()
    }

    /// Keeps the contact-thread gate and the release watchdog in step with the
    /// chosen mode. Practice mode ignores the gate entirely.
    func syncActivationGate() {
        activationGate.sync()
    }

    private func releaseGatedGesture() {
        appSwitcher.cancel()
        cursorGuard.suppressing = false
        cursorGuard.unfreeze()
        levelHUD.releaseAll()
        secondaryFiredEdges.removeAll()
        discreteFiredEdges.removeAll()
        edgeVelocities.removeAll()
        edgeLastDeltaAt.removeAll()
        for edge in Edge.allCases { cancelMomentum(edge) }
        updateInputStatus()
    }

    func activationKeyHeld() -> Bool {
        activationGate.isHeld()
    }

    private var activationGateText: String? { activationGate.gateText }

    var activationKeyName: String? { activationGate.keyName }

    private var activationDescription: String { activationGate.description }

    func activationDetailText() -> String {
        activationGate.detailText()
    }

    func refreshActivationButtons() {
        let titles = ["Always", "Hold fn", activationGate.modifier.map { "Hold \(Shortcut.symbol(for: $0))" } ?? "Hold key"]
        for (index, button) in activationButtons.enumerated() {
            guard index < titles.count else { break }
            button.title = titles[index]
            button.setAccessibilityLabel("Activation key: \(titles[index])")
            let selected: Bool
            switch activationGate.mode {
            case .always: selected = index == 0
            case .fn: selected = index == 1
            case .modifier: selected = index == 2
            }
            button.layer?.backgroundColor = (selected ? Ink.accent : Ink.raised).cgColor
            button.contentTintColor = selected ? Ink.onAccent : Ink.primary
        }
        activationKeyClearButton?.isHidden = activationGate.mode != .modifier
        let detail = activationDetailText()
        activationDetailLabel?.stringValue = detail
        activationDetailLabel?.toolTip = detail
        updateInputStatus()
        syncActivationGate()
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
        levelHUD.show(symbol: currentOutputSymbol, value: currentVolume, position: volumeControlEdge)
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

    @objc func toggleTypingGuard(_ sender: ThemedSwitch) {
        typingGuardEnabled = sender.state == .on
        updateInputStatus()
    }

    @objc private func toggleInputFromSwitch(_ sender: ThemedSwitch) {
        toggleInput()
        sender.state = inputEnabled ? .on : .off
    }

    @objc func toggleCornerTaps(_ sender: ThemedSwitch) {
        cornerTapsEnabled = sender.state == .on
        UserDefaults.standard.set(cornerTapsEnabled, forKey: "edgePilotCornerTaps")
        Log.lifecycle("Corner taps \(cornerTapsEnabled ? "enabled" : "disabled")")
    }

    @objc func openAccessibilitySettings() {
        MediaActions.requestAccess()
    }

    @objc func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    @objc func toggleLaunchAtLogin(_ sender: ThemedSwitch) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                sender.state = .off
                Log.lifecycle("Launch at login disabled")
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    sender.state = .off
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    Log.lifecycle("Launch at login needs approval in System Settings")
                } else {
                    sender.state = .on
                    Log.lifecycle("Launch at login enabled")
                }
            }
        } catch {
            sender.state = service.status == .enabled ? .on : .off
            Log.failure("Launch at login change failed: \(error.localizedDescription)")
        }
    }

    @objc func togglePracticeMode(_ sender: ThemedSwitch) {
        setPracticeMode(sender.state == .on, name: "Gesture preview")
    }

    func setPracticeMode(_ enabled: Bool, name: String = "Practice mode") {
        practiceModeEnabled = enabled
        practiceSourceName = name
        // Only a Practice mode session parks the pointer, so only it
        // needs (and gets) the Esc exit. Gesture preview never freezes.
        setPracticeEscapeMonitorEnabled(enabled && name == "Practice mode")
        // Practice previews are key-free; tell the contact-thread gate.
        syncActivationGate()
        // Reseed preview levels from the real ones next time practice runs.
        previewBrightness = nil
        previewVolume = nil
        previewKeyboard = nil
        previewPosition = nil
        previewMediaAccumulator = 0
        refreshChipMeters()
        UserDefaults.standard.set(practiceModeEnabled, forKey: "edgePilotPracticeMode")
        Log.lifecycle("\(name) \(enabled ? "enabled" : "disabled")")
        if practiceModeEnabled {
            // Rehearsal gets its own monitor so the input switch can stay off.
            if !inputEnabled { startPracticeMonitoring() }
            // Park immediately for a Practice session (also when real input
            // is on: the rehearsal must not drag the pointer). Esc frees it.
            freezePracticeCursorIfNeeded()
        } else {
            stopPracticeMonitoring()
        }
        contactOverlay?.captionText = practiceCaptionText
        contactOverlay?.isHidden = !practiceModeEnabled || showingWelcome
        if !practiceModeEnabled {
            contactOverlay?.points = []
            contactOverlay?.needsDisplay = true
            setPracticeCursorFrozen(false)
        }
        updateStatusItem()
        inputHUD.showMessage(enabled ? "\(name) on" : "\(name) off",
                             symbolName: "hand.tap.fill")
        // Keep the visible page in sync (exit button on Trackpad, switch
        // state on Settings) whichever way practice was toggled.
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Settings", "Gestures", "Devices": rebuildSettingsPreservingScroll()
        default: break
        }
    }

    @objc func togglePracticeFromButton(_ sender: NSButton) {
        setPracticeMode(!practiceModeEnabled)
    }

    @objc func toggleStartInputOn(_ sender: ThemedSwitch) {
        startInputOn = sender.state == .on
        UserDefaults.standard.set(startInputOn, forKey: "edgePilotStartInputOn")
        Log.lifecycle("Start with input on \(startInputOn ? "enabled" : "disabled")")
    }

    /// Explicit Open/reopen actions bring the main window forward on its
    /// assigned Desktop.
    func presentMainWindow() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        finishMainWindowPresentation(attempt: 0)
    }

    private func finishMainWindowPresentation(attempt: Int) {
        guard window.isVisible else { return }
        // AppKit can drop the first ordering request while activation or a
        // Desktop move is still settling. Keep reordering until the app is
        // active on the window's Desktop rather than assuming activation has
        // already completed synchronously.
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if NSApp.isActive, window.isOnActiveSpace {
            return
        }
        guard attempt < 40 else {
            Log.lifecycle("Open EdgePilot: window did not become active on its Desktop")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.finishMainWindowPresentation(attempt: attempt + 1)
        }
    }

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

    func persistCustomPresets() {
        guard let data = try? JSONEncoder().encode(customPresets) else { return }
        UserDefaults.standard.set(data, forKey: "edgePilotCustomPresets")
    }

    /// Factory schemes for the three built-in presets. Bottom edges were
    /// Scroll before that action was removed, so Media/Presentation now end
    /// at Off.
    static func seedBuiltInPresets() -> [String: CustomPreset] {
        func scheme(_ name: String, _ edges: [Edge: EdgeAction], _ sensitivity: Double) -> CustomPreset {
            CustomPreset(name: name,
                         edges: Dictionary(uniqueKeysWithValues: edges.map { ($0.key.rawValue, $0.value.rawValue) }),
                         sensitivity: sensitivity)
        }
        return [
            "default": scheme("Default", [.left: .brightness, .top: .keyboard, .right: .volume, .bottom: .media], 1.0),
            "media": scheme("Media", [.left: .volume, .top: .media, .right: .brightness, .bottom: .off], 1.0),
            "presentation": scheme("Presentation", [.left: .off, .top: .media, .right: .off, .bottom: .off], 0.8)
        ]
    }

    func persistBuiltInPresets() {
        guard let data = try? JSONEncoder().encode(builtInPresets) else { return }
        UserDefaults.standard.set(data, forKey: "edgePilotBuiltInPresets")
    }

    func persistEdgeExtras() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeApplications.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeApps")
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: edgeSnippets.map { ($0.key.rawValue, $0.value) }),
            forKey: "edgePilotEdgeSnippets")
    }

    func persistSecondaryAssignments() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: secondaryAssignments.map { ($0.key.rawValue, $0.value.rawValue) }),
            forKey: "edgePilotEdgeSecondary")
    }

    /// Explicit choice if set; otherwise the primary action's natural
    /// pairing (volume→mute, brightness→Dark Mode, keyboard→toggle,
    /// media→play/pause).
    func effectiveSecondary(for edge: Edge) -> SecondaryEdgeAction {
        if let stored = secondaryAssignments[edge] { return stored }
        switch assignments[edge] {
        case .volume: return .mute
        case .brightness: return .darkMode
        case .keyboard: return .keyboardToggle
        case .media: return .playPause
        default: return .off
        }
    }

    /// Name shown in the Trackpad “Preset:” button. Derived from the loaded
    /// edges + sensitivity so manual tweaks read as “Custom”; the last
    /// applied preset wins ties when two schemes are identical.
    func currentPresetName() -> String {
        let currentEdges = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) })
        func matches(_ preset: CustomPreset) -> Bool {
            preset.edges == currentEdges && abs(preset.sensitivity - sensitivity) < 0.001
        }
        let candidates = ["default", "media", "presentation"].compactMap { builtInPresets[$0] } + customPresets
        if let stored = UserDefaults.standard.string(forKey: "edgePilotSelectedPreset"),
           let preferred = candidates.first(where: { $0.name == stored }), matches(preferred) {
            return preferred.name
        }
        if let match = candidates.first(where: matches) { return match.name }
        // The chip names the last preset the person chose, even after a manual
        // tweak. "Custom" was misleading: it forgot which scheme was loaded.
        if let stored = UserDefaults.standard.string(forKey: "edgePilotSelectedPreset"),
           !stored.isEmpty {
            return stored
        }
        return "Default"
    }

    func rememberSelectedPreset(_ name: String) {
        UserDefaults.standard.set(name, forKey: "edgePilotSelectedPreset")
    }

    /// Shared builder for themed dialogs: Ink panel, radius, hairline
    /// border and shadow, so prompts match the app instead of system gray.
    @objc func editShortcut() {
        shortcutRecorder.begin(
            attachedTo: window,
            current: hotkey.shortcut,
            validate: { [weak self] shortcut in
                guard let self else { return "EdgePilot is closing." }
                let result = self.hotkey.apply(shortcut)
                self.shortcutState = result
                switch result {
                case .registered: return nil
                case .conflict: return "That shortcut is already used by macOS or another app."
                case .failed: return "macOS rejected that shortcut. Try another."
                }
            },
            completion: { [weak self] shortcut in
                guard let self, let shortcut else { return }
                self.shortcutButton.title = "Change shortcut"
                self.shortcutButton.toolTip = "Change the input shortcut (currently \(self.hotkey.shortcut.hint))"
                self.updateInputStatus()
                if self.selectedPage == "Settings" {
                    self.showSettingsPage()
                } else if self.selectedPage == "Gestures" {
                    self.showGesturesPage()
                }
                Log.input("Shortcut changed to \(shortcut.display)")
            })
    }

    @objc func openInputMonitoringSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    /// Starts the pointer event tap used by the fallback. Raw trackpad mode
    /// needs no tap at all: the typing guard reads the session key timestamp
    /// directly, so it never depends on Input Monitoring.
    @discardableResult
    private func configureAuxiliaryMonitor() -> Bool {
        pointerMonitor.stop()
        requiresInputMonitoring = false
        guard usingPointerFallback else { return true }
        let started = pointerMonitor.start()
        if !started { requiresInputMonitoring = !PointerEdgeMonitor.hasListenEventAccess }
        return started
    }

    func updateInputStatus() {
        // didBecomeActive can fire during the crash-restore prompt, before
        // the sidebar (and its status label) has been built.
        guard inputStatus != nil else { return }
        inputSettingsButton?.isHidden = false
        accessibilityStatus?.stringValue = MediaActions.canPostKeys
            ? "Granted — media keys and cursor control"
            : "Not granted — media keys and cursor control unavailable"
        if usingPointerFallback {
            inputMonitoringStatus?.stringValue = requiresInputMonitoring
                ? "Required — permission not granted"
                : "Allowed for pointer fallback"
        } else {
            inputMonitoringStatus?.stringValue = PointerEdgeMonitor.hasListenEventAccess
                ? "Granted — used only by pointer fallback"
                : "Not needed for raw trackpad mode"
        }
        inputSwitch?.state = inputEnabled ? .on : .off
        inputStatusDot?.layer?.backgroundColor = (shortcutState != .registered
            ? NSColor.systemOrange
            : (inputEnabled ? Ink.accent : Ink.faint)).cgColor
        if shortcutState != .registered {
            inputStatus.stringValue = "Shortcut unavailable — choose another"
            return
        }
        if practiceModeEnabled && !inputEnabled {
            inputStatus.stringValue = usingPointerFallback
                ? "Practice; pointer fallback"
                : "Practice; input off"
            return
        }
        guard inputEnabled else {
            inputStatus.stringValue = "Off — \(hotkey.shortcut.hint) to start"
            return
        }
        if let gate = activationGateText {
            inputStatus.stringValue = "On — \(gate) for edges & corners"
            if inputSuspendedForBlacklist {
                inputStatus.stringValue += " · paused in this app"
            }
            return
        }
        if usingPointerFallback {
            inputStatus.stringValue = typingGuardEnabled ? "Pointer fallback; typing guard on" : "Pointer fallback active"
        } else {
            inputStatus.stringValue = typingGuardEnabled ? "Trackpad active; typing guard on" : "Raw trackpad contacts active"
        }
        if inputSuspendedForBlacklist {
            inputStatus.stringValue += " · paused in this app"
        }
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
    @objc private func navigate(_ sender: NSButton) {
        guard let page = sender.identifier?.rawValue else { return }
        openPage(page)
    }

    func openPage(_ page: String) {
        if showingWelcome {
            // Navigating away counts as dismissing the welcome.
            markWelcomeSeen()
            showingWelcome = false
        }
        let pageOrder = ["Trackpad", "Apps", "Gestures", "Devices", "Settings", "How to Use"]
        let previousIndex = pageOrder.firstIndex(of: selectedPage) ?? 0
        selectedPage = switch page {
        case "Edges", "Corners": "Trackpad"
        default: page
        }
        let nextIndex = pageOrder.firstIndex(of: selectedPage) ?? previousIndex
        let direction: CGFloat = nextIndex > previousIndex ? 1
            : (nextIndex < previousIndex ? -1 : 0)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animateNavigation = direction != 0 && !reduceMotion
        for (name, button) in navButtons {
            if let sidebarButton = button as? SidebarButton {
                sidebarButton.setSelected(name == selectedPage, animated: animateNavigation)
            } else {
                button.contentTintColor = name == selectedPage ? Ink.accent : Ink.muted
                button.layer?.backgroundColor = name == selectedPage ? Ink.raised.cgColor : NSColor.clear.cgColor
            }
        }
        switch selectedPage {
        case "Trackpad": showTrackpadPage()
        case "Apps": showProfilesPage()
        case "Gestures": showGesturesPage()
        case "Devices": showDevicesPage()
        case "Settings": showSettingsPage()
        case "How to Use": showHowToUsePage()
        default: showTrackpadPage()
        }
        // Slide + fade in the direction of travel instead of a hard cut.
        // Same-page rebuilds (for example a palette change, which fades on
        // its own) and Reduce Motion stay instant.
        // Animate the page's top-level subviews (header, cards, notes)
        // individually: the scroll document's own layer does not reliably
        // composite animations, whereas subview layers (the cards already
        // draw borders/shadows in theirs) present every frame.
        let timing = CAMediaTimingFunction(name: .easeOut)
        func pageFade() -> CABasicAnimation {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.3
            fade.timingFunction = timing
            return fade
        }
        func pageSlide() -> CABasicAnimation {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = direction * 16
            slide.toValue = 0
            slide.duration = 0.3
            slide.timingFunction = timing
            return slide
        }
        for subview in content.subviews {
            subview.wantsLayer = true
            guard let layer = subview.layer else { continue }
            if animateNavigation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
                layer.add(pageFade(), forKey: "edgePilotPageFade")
                layer.add(pageSlide(), forKey: "edgePilotPageSlide")
            } else {
                layer.removeAnimation(forKey: "edgePilotPageFade")
                layer.removeAnimation(forKey: "edgePilotPageSlide")
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
            }
        }
        // Let the new page settle, then undo any width the fitting pass added
        // without moving the left edge.
        DispatchQueue.main.async { [weak self] in self?.normalizeWindowWidth() }
    }

    @objc private func windowOcclusionChanged(_ notification: Notification) {
        guard window.occlusionState.contains(.visible) else {
            // Covered (full-screen app, Mission Control shield, leaving):
            // stop polling; ordering churn here stalls Mission Control
            // thumbnails.
            demotePollGeneration += 1
            return
        }
        guard !NSApp.isActive else { return }
        // Commit the window surface now: after full-screen occlusion the
        // backing store can be stale/purged, and Mission Control snapshots
        // windows at expose entry — a late commit makes this thumbnail
        // arrive after the animation started and snap into place instead
        // of scaling with the others. Force a redraw (displayIfNeeded
        // alone is a no-op when nothing is marked dirty, which is exactly
        // the purged-after-occlusion case).
        window.contentView?.needsDisplay = true
        window.displayIfNeeded()
        // A palette deferred during Mission Control applies as soon as the
        // window is presented outside it again (otherwise it would wait
        // for the next activation while showing the wrong Space's theme).
        if windowPaletteStale {
            windowPaletteStale = false
            refreshWallpaperTheme(force: true)
        }
        // Start the poll 300 ms later, revalidated. Entering Mission
        // Control from a full-screen Space fires this same occlusion
        // signal; polling (a window-list query every 10 ms) during expose
        // entry starves this window's surface commits, so its thumbnail
        // froze mid-animation and teleported when the poll cancelled.
        // Real Space raises land ~450 ms after occlusion-visible, so a
        // 300 ms delayed start still covers them. No window-list query is
        // made in the meantime, keeping WindowServer free to snapshot
        // this window for the expose animation.
        let token = demotePollGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            guard let self, self.demotePollGeneration == token,
                  !NSApp.isActive,
                  self.window.occlusionState.contains(.visible),
                  !self.missionControlPresenting() else { return }
            // A window assigned to all Desktops does not need this
            // single-Space ordering repair; polling it during a transition
            // churns its Mission Control thumbnail.
            if self.windowIsOnMultipleSpaces() {
                self.demotePollGeneration += 1
                return
            }
            self.beginDemotePoll()
        }
    }

    /// Mission Control also presents this window resized to a thumbnail
    /// frame — sometimes before its expose shield window appears in the
    /// window list (notably when entered from a full-screen Space). Either
    /// signal means stop polling immediately. The size
    /// check uses CG bounds: WindowManager scales the surface server-side,
    /// so the in-app `window.frame` never changes.
    private var lastSettledWindowSize: CGSize?

    private func currentCGWindowSize() -> CGSize? {
        let listed = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]]) ?? []
        guard let entry = listed.first(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }),
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? CGFloat,
              let height = bounds["Height"] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    func missionControlPresenting() -> Bool {
        missionControlPresenting(listed: windowListSnapshot())
    }

    func missionControlPresenting(listed: [[String: Any]]) -> Bool {
        if listed.contains(where: {
            ($0[kCGWindowOwnerName as String] as? String) == "WindowManager"
                && ($0[kCGWindowName as String] as? String) == "ExposeShieldWindow"
        }) { return true }
        guard let settled = lastSettledWindowSize,
              let entry = listed.first(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }),
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? CGFloat,
              let height = bounds["Height"] as? CGFloat else { return false }
        return CGSize(width: width, height: height) != settled
    }

    /// Returning to this window's Space can briefly raise the window above
    /// the frontmost app's windows (the Window Server restores the Space's
    /// windows frontmost-first, then re-applies the active app a frame
    /// later). When EdgePilot is not the active app, put the window back
    /// below the topmost real window beneath it right away instead of
    /// letting that stale ordering show. No `isOnActiveSpace` requirement:
    /// the raise begins during the final frames of the transition, before
    /// the Space notification fires, and the poll below runs from the
    /// earlier occlusion-visible signal.
    private var demotePollGeneration = 0

    /// Returns true when the window is settled (not above the frontmost
    /// app's topmost real window), false while still transitioning.
    private func demoteWindowIfRaisedBehindActiveApp() -> Bool {
        demoteWindowIfRaisedBehindActiveApp(listed: windowListSnapshot())
    }

    private func windowListSnapshot() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                    kCGNullWindowID) as? [[String: Any]]) ?? []
    }

    private func demoteWindowIfRaisedBehindActiveApp(listed: [[String: Any]]) -> Bool {
        guard !NSApp.isActive, window.isVisible, !window.isMiniaturized,
              let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.bundleIdentifier != Bundle.main.bundleIdentifier,
              let frontmostName = frontmost.localizedName else { return true }
        let layer0 = listed.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        guard let ours = layer0.firstIndex(where: {
                  ($0[kCGWindowNumber as String] as? Int) == window.windowNumber
              }) else { return false }
        func isReal(_ candidate: [String: Any]) -> Bool {
            guard let alpha = candidate[kCGWindowAlpha as String] as? Double, alpha > 0.5,
                  let bounds = candidate[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? CGFloat,
                  let height = bounds["Height"] as? CGFloat,
                  width * height > 5_000 else { return false }
            return true
        }
        // Demote when we sit above the frontmost app's topmost real window
        // (the raise can put us there while full-screen strips still cover
        // the merged list), or when we are topmost outright — below the
        // first real window beneath us, skipping alpha-0 offscreen stubs
        // (e.g. TypeWhisper's 1×1 window parked at −9999).
        let target: [String: Any]?
        if let frontIndex = layer0.firstIndex(where: {
            isReal($0) && ($0[kCGWindowOwnerName as String] as? String) == frontmostName
        }), ours < frontIndex {
            target = layer0[frontIndex]
        } else if ours == 0 {
            target = layer0.dropFirst().first { isReal($0) }
        } else {
            target = nil
        }
        guard let below = target,
              let belowNumber = below[kCGWindowNumber as String] as? Int else { return true }
        window.order(.below, relativeTo: belowNumber)
        return true
    }

    /// Polls the demote check every 10 ms for ~1.2 s, one window-list
    /// snapshot per step (Mission Control check first, from the same
    /// snapshot). A new poll (new transition) supersedes the previous one
    /// via the generation counter. Stop once ordering settles, EdgePilot
    /// activates, or the transition has had time to complete.
    /// True when the main window lives on more than one Space (Mission
    /// Control assignment or canJoinAllSpaces). Such a window is on the
    /// active Space everywhere, and WindowManager does not scale its
    /// single CG window-list entry during expose — both facts break
    /// the transition machinery's assumptions (see call sites).
    private func windowIsOnMultipleSpaces() -> Bool {
        window.collectionBehavior.contains(.canJoinAllSpaces)
            || WallpaperTheme.windowIsOnMultipleSpaces(window.windowNumber)
    }

    private func beginDemotePoll() {
        demotePollGeneration += 1
        let generation = demotePollGeneration
        let multiSpace = windowIsOnMultipleSpaces()
        for step in 0..<120 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.01) { [weak self] in
                guard let self, self.demotePollGeneration == generation else { return }
                let listed = self.windowListSnapshot()
                if self.missionControlPresenting(listed: listed) {
                    self.demotePollGeneration += 1
                    return
                }
                if multiSpace, !self.window.isOnActiveSpace {
                    self.demotePollGeneration += 1
                    return
                }
                let settled = self.demoteWindowIfRaisedBehindActiveApp(listed: listed)
                if settled && self.window.isOnActiveSpace {
                    if let entry = listed.first(where: {
                           ($0[kCGWindowNumber as String] as? Int) == self.window.windowNumber
                       }),
                       let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                       let width = bounds["Width"] as? CGFloat,
                       let height = bounds["Height"] as? CGFloat {
                        self.lastSettledWindowSize = CGSize(width: width, height: height)
                    }
                    self.demotePollGeneration += 1
                } else if NSApp.isActive || step == 119 {
                    self.demotePollGeneration += 1
                }
            }
        }
    }

    @objc private func systemWallpaperChanged(_ notification: Notification) {
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperTheme(force: true, settleConfirm: true)
    }

    @objc private func systemDidWake(_ notification: Notification) {
        lastWallpaperThemeCheck = .distantPast
        refreshWallpaperTheme(force: true, onlyIfChanged: !wallpapersPerSpace)
    }

    @objc private func systemSpaceChanged(_ notification: Notification) {
        lastSpaceChange = Date()
        // A dropdown left open belongs to the Space it was opened on.
        hideStatusDropdown()
        // Mission Control posts a Space change for its second phase. Palette
        // work (rebuild, capture, even ordering queries) then would replace
        // the content view or stall surface commits mid-animation and snap
        // this window's thumbnail. Defer everything until occlusion/
        // activation outside Mission Control. Occlusion is checked first:
        // while the expose shield covers the screen the window is occluded,
        // so this path needs no window-list query at the shield moment.
        if !window.occlusionState.contains(.visible) || missionControlPresenting() {
            windowPaletteStale = true
            demotePollGeneration += 1
            return
        }
        if windowIsOnMultipleSpaces() {
            // Avoid demoting against whichever app is active on another
            // Desktop.
            demotePollGeneration += 1
        } else {
            // Correct any stale ordering while leaving the window visible
            // throughout the Desktop transition.
            _ = demoteWindowIfRaisedBehindActiveApp()
            // The raise can begin before this notification (final transition
            // frames); poll briefly to catch it whenever it lands.
            beginDemotePoll()
        }
        // Re-pin before anything asynchronous: leaving a full-screen Space
        // can otherwise show the window in the system appearance for a beat.
        refreshAppearanceNow()
        guard wallpaperThemeEnabled else { return }
        lastWallpaperThemeCheck = .distantPast
        // Detect the picture change here, even in event-only mode ("No"),
        // instead of waiting for the 4 s identity watcher: the check is a
        // file stat, so the palette update starts on the switch. When this
        // Space's picture is unchanged, its cached palette is reapplied
        // without any capture at all.
        let spaceID = WallpaperTheme.activeSpaceID()
        let identity = WallpaperTheme.fileIdentity()
        lastWallpaperIdentitySpace = spaceID
        if let cached = wallpaperSeedBySpace[spaceID],
           identity == nil || WallpaperTheme.identityMatches(lastSampleFileBySpace[spaceID], identity) {
            applyWallpaperPalette(cached, reason: "Space palette")
            return
        }
        // A Space's picture is static, not crossfading, so no settle wait.
        refreshWallpaperTheme(force: true)
    }

    func restoreScroll(_ origin: NSPoint) {
        guard let scroll = content.enclosingScrollView else { return }
        window.layoutIfNeeded()
        scroll.layoutSubtreeIfNeeded()
        scroll.documentView?.layoutSubtreeIfNeeded()
        let viewport = scroll.contentView.bounds.height
        let documentHeight = max(scroll.documentView?.frame.height ?? 0,
                                 scroll.documentView?.fittingSize.height ?? 0)
        let y = min(max(0, origin.y), max(0, documentHeight - viewport))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Plain-language guide as its own sidebar page (moved out of Settings
    /// on request), especially for the secondary-action idea (Option/hold
    /// per edge) which is invisible until explained.
}

extension AppDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        brightnessBlackout.dismiss()
        appSwitcher.cancel()
        rawTouchMonitor.stop()
        pointerMonitor.stop()
        keyboardBrightness.stop()
        cursorGuard.stop()
        hotkey.stop()
    }
}
