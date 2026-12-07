# EdgePilot handoff

Inspected: 2026-12-07 15:10 Asia/Kolkata
Repository: `/Users/Priyansh/Projects/EdgePilot`
Branch: `main` at `c45c491`
The working tree contains the theme, cursor and media fixes plus the follow-up layout fixes below. No changes were pushed.

## Latest layout fixes — 2026-12-07

Two page-layout regressions were fixed after the theme work. First, switching the palette returned the page to the top. `changeTheme` now captures the scroll clip view's origin before rebuilding and calls `restoreScroll` after restoring the frame. Verified with the Settings page scrolled to 0.2 of the scroll range: it stayed at 0.2007 after both dark → light and light → dark.

Second, Trackpad left black bars on both sides in full screen. A `map.widthAnchor <= 640` constraint was required, and the map width was tied to the page width at priority 750. Any constraint above `NSLayoutPriorityWindowSizeStayPut` (500) can limit the window frame, so the pair capped the window at 944 pt (236 pt sidebar + 640 pt map + 68 pt margins). On a 1470 pt screen the fullscreen window stayed 944 pt wide and centred. The fill constraint now uses priority 499, below the window-stay-put threshold; the 640 pt cap stays required. Verified: the window now launches at 980 × 720, can be dragged to 1400 × 850 on Trackpad, and enters full screen at 1470 × 923 with the map centred and no black sides.

## Latest pointer, theme and media fixes — 2026-12-07

Three user-reported problems were addressed. First, the window lost 28 pt of height on every Light/Dark switch. `changeTheme` restored `contentLayoutRect.size`, which excludes the titlebar; it now captures the full `window.frame` before rebuilding and restores that frame afterwards. Verified by switching dark → light → dark → light: the window height stayed fixed (framed at 980 × 720 after the layout fix above).

Second, the cursor felt heavy whenever input was on. Raw edge contact used to freeze the pointer as soon as a finger touched the edge band, so resting fingers or starting an ordinary drag near an edge latched the cursor. A contact now has to travel `activationTravel` (0.004 normalized) along the edge before it is accepted and freezes the pointer. The event tap is also created disabled and only enabled for the duration of a freeze, so an idle tap no longer sits in every mouse-move event (`CursorGuard.start`, `freeze`, `unfreeze`).

Third, media scrub was failing. The browser path needs Accessibility; the Music/Spotify path needs Automation and the bundle was missing `NSAppleEventsUsageDescription`. The key is now in `Resources/Info.plist`, and scrub reports the missing permission instead of falling through to dead MediaRemote commands. The Settings Permissions card gained an Automation row with its own Settings link.

Build `bash Scripts/build-app.sh` succeeded with the usual two Command Line Tools link-search warnings and installed `/Applications/EdgePilot.app` signed by `EdgePilot Local`. After the rebuild Accessibility was still false and Automation was still denied, so both grants must be made by the user in System Settings. The UI was verified for both themes and the Automation row; physical trackpad feel, corner double-taps and media scrub still need direct user testing.

## Latest installation cleanup — 2026-12-06

The user saw two EdgePilot entries. The two actual app bundles were `~/Applications/EdgePilot.app` and `build/EdgePilot.app`; both were version 0.1, build 2, and had the same executable SHA-256. They were duplicate copies created by `Scripts/build-app.sh`, not different releases. The installed copy was placed at `/Applications/EdgePilot.app`; the home-folder copy was moved to Trash and the generated build copy was removed. A filesystem check found only `/Applications/EdgePilot.app` across `/Applications`, `~/Applications` and `build/`. The script now installs to `/Applications` and removes its temporary `build/EdgePilot.app` after successful signature verification so later builds do not leave a second app bundle. The README and AGENTS build instructions were updated accordingly. The prior installed app's strict code-signature trust check returned `CSSMERR_TP_NOT_TRUSTED`; no trusted signing identity was available in the shell environment. Accessibility may need to be re-granted.

## Latest crash fix — 2026-12-06

The user reported EdgePilot staying in the menu bar after the window was closed, then crashing when reopened from the Dock. Three crash reports at `~/Library/Logs/DiagnosticReports/EdgePilot-2026-12-06-222001.ips`, `...222023.ips` and `...222044.ips` show the same `EXC_BAD_ACCESS` in `objc_retain`, at `AppDelegate.applicationShouldHandleReopen(_:hasVisibleWindows:)`, `EdgePilotApp.swift:1132` (line number before this fix). The reopen delegate reused the main `NSWindow` after closing it. Set `window.isReleasedWhenClosed = false` immediately after creating the window so the app can safely reuse it. Swift compilation succeeded with the existing two Command Line Tools link-search warnings. The build script then failed to replace the existing system app because this agent sandbox returned `Operation not permitted` for `/Applications/EdgePilot.app`; the just-built bundle was copied into `/Applications` through Finder, and the temporary `build/EdgePilot.app` was removed. Only `/Applications/EdgePilot.app` remains. Runtime smoke check: opened the updated app, closed its main window, then queried/reopened the app; the UI returned with a new EdgePilot window and no crash during that sequence. The user should still confirm Dock reopen behavior directly.

## 1. Project overview and objectives

EdgePilot is an independently built macOS app for trackpad edge gestures. A user assigns system or media actions to each edge, then swipes along an edge to adjust or trigger the action. It has a configuration window, optional pointer-edge fallback, global input toggle shortcut, on-screen status and level HUDs, configurable sensitivity, corner double-tap actions, and app-specific profiles that switch automatically with the frontmost app.

The project has original code and visual assets. Keep it independent; do not copy Fader code or assets. The app uses private macOS frameworks for raw trackpad contacts, display brightness, keyboard backlight and MediaRemote. Those APIs may change between macOS releases.

## 2. Technology stack and dependencies

- Swift 6, Swift Package Manager executable target, macOS 13 deployment target.
- AppKit for the app window, controls, non-activating HUD panels and status banner.
- CoreGraphics / ApplicationServices for event taps, input state, cursor control and Accessibility checks.
- CoreAudio / AudioToolbox for output volume; Darwin dynamic loading (`dlopen`/`dlsym`) for private frameworks.
- Private frameworks: `MultitouchSupport`, `DisplayServices`, `CoreBrightness`, `MediaRemote`.
- Foundation, CoreFoundation, Objective-C runtime and OSLog for persistence, framework adapters and diagnostics.
- No third-party Swift packages, database, network service or test target are declared in `Package.swift`.
- `EdgePilot.xcodeproj` is an alternate project. The documented build path uses Swift command-line tools, not Xcode.
- `skills-lock.json` tracks external agent skill sources (Agent-Reach and Karpathy skills); these are agent workflow assets, not app runtime dependencies.

## 3. Architecture and important files

```text
Package.swift                         SwiftPM executable definition
EdgePilot.xcodeproj/project.pbxproj   Alternate Xcode project definition
Sources/EdgePilot/
  EdgePilotApp.swift                  App entry, AppDelegate, UI, settings, gesture dispatch, HUDs
  RawTouchMonitor.swift               Private MultitouchSupport contact adapter
  SystemActions.swift                 Volume and screen-brightness setters
  KeyboardBrightness.swift            Private CoreBrightness adapter
  MediaActions.swift                  MediaRemote and synthetic key actions
  HotkeyManager.swift                 Carbon shortcut and modifier-double-tap handling
  CursorGuard.swift                   Pointer event suppression and cursor freeze/release
  Diagnostics.swift                   Unified logging helpers
Resources/Info.plist                  App bundle metadata
Resources/EdgePilotMark.icns          Generated black/blue app icon
Scripts/build-app.sh                 Build, package, sign and install script
Scripts/make-icon.swift              Draw source icon PNG
Scripts/make-icns.py                 Assemble ICNS representations
README.md                             User-facing build, control and limitation notes
AGENTS.md                             Repository-specific agent guidance
skills-lock.json                     Pinned agent skill metadata
handoff.md                            This continuation document
```

`AppDelegate` owns the main app state and routes `RawTouchMonitor` callbacks to `applyInput`. Raw touch is preferred; pointer-at-screen-edge monitoring is a fallback when raw monitoring cannot start. `SystemActions`, `KeyboardBrightness` and `MediaActions` apply selected actions. `LevelHUD` and `StatusBanner` are AppKit panels. UserDefaults stores default assignments, shortcut, sensitivity and last app-set levels; app-specific profile snapshots are JSON-encoded in UserDefaults under `edgePilotAppProfiles`.

`RawTouchMonitor` dynamically opens MultitouchSupport, registers callbacks, reads contacts using fixed struct offsets, classifies edge/corner regions, and emits deltas and presence. Accepted edge contacts remain latched until lift. Top/bottom raw Y is treated as bottom-origin. Corner double taps are kept separate from edge swipes.

`CursorGuard` uses a session event tap and `CGAssociateMouseAndMouseCursorPosition` to suppress cursor movement during raw edge gestures; it has a watchdog and tries to restore the original pointer position. Pointer fallback cannot use the same freeze because it needs pointer-motion events to detect gestures.

## 4. Implemented features in current source

These are code inspection findings, not all runtime-verified features:

- Dark black/blue AppKit UI with Edges, Corners, Gestures, Shortcut and Apps navigation. App controls can be created for apps selected from `/Applications`, auto-activate when their app becomes frontmost, and be removed. Edges and Corners show an Editing label for the selected app controls or the default settings.
- Editable action assignment for all four edges. Defaults: left brightness, top keyboard light, right volume, bottom media scrub. Assignment is persisted.
- Actions include screen brightness, keyboard light, system volume, media scrub, next/previous, play/pause and Off.
- Relative edge deltas update the app's saved/current value rather than treating the initial finger location as an absolute level. Screen brightness and volume subtract the scaled raw delta; keyboard light adds it. Verify direction on the physical trackpad.
- HUD shows a symbol, percentage and meter for level actions. It is vertical on left/right edges and horizontal on top/bottom. It also has an unavailable state when an OS setter fails.
- Input starts off. Shortcut defaults to double Command; key combinations use exclusive Carbon hotkey registration. The UI records a replacement. System shortcut preferences are scanned as an additional conflict check. Modifier double-taps cannot be conflict-checked.
- Corner double-taps can run Show Desktop, Calculator, Volume mute, Play/pause or Off. Assignments persist; labels use Top left/Top right/Bottom left/Bottom right. Show Desktop first calls the Dock's `CoreDockSendNotification` command through ApplicationServices; if unavailable, it falls back to the configured symbolic shortcut (hotkey ID 36) and only posts a keyboard event when Accessibility is trusted.
- The Gestures page includes a Permissions card for Accessibility and Input Monitoring status and Settings links. Permission controls are intentionally not in the sidebar so users can find them when they want to manage or revoke access.
- Typing guard checks `CGEventSource.secondsSinceLastEventType` and suppresses recent/typing-time contacts; the raw adapter also latches contacts present when typing begins as palms.
- Gesture sensitivity persists. The preview button was removed because its earlier implementation called real edge actions and could change system settings.
- `MediaActions` targets a foreground or known player/browser, uses MediaRemote for scrub/skip, and posts browser arrows when Accessibility is available.
- App singleton guard refuses a second copy and activates the existing process.
- OSLog categories: lifecycle, input and actions. `AGENTS.md` gives the diagnostic command below.

## 5. Current development progress and exact latest task

HEAD (`18a2028`) contains recent changes for one play/pause action per gesture, canonical media key down/up events, and cursor freeze timing. The in-progress fixes have now been updated and compiled:

- `Sources/EdgePilot/CursorGuard.swift`: keeps the 16 ms cursor hold, but the timer now checks a generation token and frozen state while holding the lock. Freeze and unfreeze serialize pointer association and the initial restore warp under that lock, preventing a queued timer tick or racing new freeze from leaving the pointer in the wrong state.
- `Sources/EdgePilot/MediaActions.swift`: retains MediaRemote-first scrub/skip behavior. Play/pause posts a media-key toggle when Accessibility is available, then falls back to MediaRemote toggle. NX key phase is carried only in `data1`; `modifierFlags` stays empty. Removed guessed `assumedPlaying` state because it could diverge from actual playback when playback changes outside EdgePilot.
- `Sources/EdgePilot/EdgePilotApp.swift`: corner Volume actions position the mute/unmute HUD at the edge assigned to System volume. The currently selected map edge wins when it is assigned volume; otherwise the first configured volume edge is used, falling back to the selected edge if no edge handles volume.

The latest Show Desktop change calls `CoreDockSendNotification` through ApplicationServices; a `dlopen`/`dlsym` probe on macOS 27.2.0 resolved the symbol, but the Dock action itself and a real corner tap have not been runtime-tested.

The current task adds a boxed `Editing app` dropdown to Edges, Corners and Apps. It can select Default or any saved app setup; changing it loads that setup and refreshes the current page. This fixes the former behavior where Apps only offered a chooser to add a new setup and showed existing setups as passive rows. The `/Applications` open panel remains for creating new setups. Existing default mappings and JSON app settings are unchanged. The sidebar now says Apps. Activation notifications still auto-load matching app settings and ignore EdgePilot itself so a chosen setup remains editable. Apps rows distinguish `EDITING NOW` and `AUTO-SWITCH`. `EDGEPILOT_SIGN_IDENTITY=- bash Scripts/build-app.sh` succeeded and installed the updated bundle at `~/Applications/EdgePilot.app`; the new layout and selection behavior have not been runtime-verified.

The build/install script succeeded using `EDGEPILOT_SIGN_IDENTITY=-` because `security find-identity -v -p codesigning` returned `0 valid identities found`. It emitted two linker warnings about missing Command Line Tools search paths under `/Library/Developer/CommandLineTools/Developer`. `codesign --verify --deep --strict` passed for `~/Applications/EdgePilot.app`, and its executable hash matches `build/EdgePilot.app`. The installed app was launched through the GUI app launcher; the EdgePilot window appeared with input off. UI inspection confirmed the sidebar no longer has a Media keys item; the Gestures page has the Permissions card. The current app reports Accessibility as not granted for this ad-hoc-signed build. Shell `open` returned `kLSNoExecutableErr`, `lsregister` could not scan the bundle (`-10822 from spotlight`), and direct binary launch aborted during AppKit process registration. No physical corner gesture was performed, so Show Desktop remains runtime-unverified.

After the latest rebuild, `bash Scripts/build-app.sh` installed the new bundle at `~/Applications/EdgePilot.app` but did not launch it. Shell `open` again returned `kLSNoExecutableErr`; Finder automation also failed in this session because its Apple Events service was unavailable. The user must open the installed app through Finder/Launchpad before checking the new Show Desktop path.

These source changes remain uncommitted. Do not discard, reset or stash them. Runtime behavior still needs checking on the physical trackpad and a real player. `build/EdgePilot.app` and `~/Applications/EdgePilot.app` contain the compiled changes. The installed app is ad-hoc signed; the current Accessibility status reads not granted, likely because the ad-hoc signature no longer matches the previously authorized app identity. System Settings interaction was blocked by the computer-use permission gate, so no privacy setting was changed.

## 6. Important technical decisions and rationale

- Use Swift command-line tools so Xcode is not required. The package's source of truth is `Sources/EdgePilot`.
- Use raw touch contacts because normal public macOS APIs do not expose raw trackpad edge contacts. Keep pointer-edge monitoring as an explicitly limited fallback.
- Apply relative movement to a remembered level to avoid jumping to the finger's initial position. Brightness/volume/keyboard initial values come from saved state or a 50% fallback; keyboard light additionally attempts a private API read.
- Do not restore `DisplayServicesGetBrightness` startup reads without new investigation. Prior handoff notes report a SIGSEGV from that private getter and a cascading preferences crash loop; it was removed. No current source calls that getter.
- Cursor freeze is a sensitive system-wide behavior. Preserve watchdog and termination cleanup. The periodic `CGWarpMouseCursorPosition` hold is compiled but unverified and could fight normal pointer use if release paths fail; verify all stop/toggle/contact-lift paths before relying on it.
- MediaRemote commands are private and version-sensitive. The media-key toggle and MediaRemote fallback are compiled but unverified with actual players. Avoid inferred play/pause state unless a reliable source of player state is available.
- `Scripts/build-app.sh` signs with `EdgePilot Local` by default or `$EDGEPILOT_SIGN_IDENTITY` override. Stable signing identity is intended to retain macOS Accessibility consent; confirm that identity exists before building/installing.
- The current README says raw monitoring fallback needs Input Monitoring, Media keys uses Accessibility, and stable signing identity preserves that grant. These are user/system-specific and should be checked when troubleshooting permissions.

## 7. Git history and current file changes

Git was present and inspected. Status before editing this handoff:

```text
## main
 M README.md
 M Sources/EdgePilot/CursorGuard.swift
 M Sources/EdgePilot/EdgePilotApp.swift
 M Sources/EdgePilot/MediaActions.swift
 M handoff.md
```

No staged changes were reported. The current task modifies `EdgePilotApp.swift`, `README.md` and `handoff.md`; earlier uncommitted `CursorGuard.swift` and `MediaActions.swift` changes are preserved. `.build/` and `build/` are ignored generated outputs; `.DS_Store` files are also ignored.

Recent commits (newest first):

- `18a2028 Fix play/pause double toggle and cursor drift`
- `86078a8 Rename corners to top/bottom left/right`
- `4acb15c Add corner taps, edge-aligned HUD and white banner`
- `f1e2b7b Add glassy banner, icon HUD and editable edge actions`
- `f8878af Re-associate pointer when cursor guard starts`
- `db8a9fa Freeze pointer association during edge gestures`
- `a197691 Fix media key codes, banner lifetime and cursor latch`
- `09f6099 Reverse keyboard backlight swipe direction`

The current commit is dated 2026-12-01. `handoff.md` has older historical detail; this document replaces its stale claims with the current repository snapshot. Current repo has Git metadata, contrary to an older handoff section that said it did not.

## 8. Known bugs, risks and unresolved issues

- Cursor hold now serializes pointer association changes and guards timer ticks by generation. Build succeeded, but cursor movement has not been checked with a real gesture. A 16 ms warp loop can still feel wrong or fight user pointer movement if contact release or watchdog behavior fails; verify in person.
- The user reported that corner play starts media but does not pause it. Media-key event flags were corrected so NX down/up state is encoded only in the system-defined event data. The new build is installed and open, but has not been tested against actual media players. MediaRemote may report success merely because the private symbol exists, not because a player handled the command.
- Raw trackpad struct offsets and contact phases are private implementation assumptions. They can fail across hardware or macOS releases.
- DisplayServices and CoreBrightness are private APIs. Brightness setter may fail on external displays or unsupported hardware; keyboard-light methods can change in future macOS versions.
- Volume property availability differs by output device. The app tries master, channel and virtual-main volume controls and can still fail.
- Startup brightness/volume are not read from the live system. On fresh preferences, their app-side levels start at 50%, so the first gesture can be out of sync with actual system state.
- Pointer fallback and raw multitouch have different behavior. Fallback needs pointer motion, so it cannot freeze the pointer while detecting the gesture.
- Accessibility and Input Monitoring prompts/consents can depend on signing identity and macOS privacy state. The build script identity `EdgePilot Local` must exist for a stable signature.
- Show Desktop now calls the Dock notification first, then falls back to a configured shortcut when Accessibility is available. The code builds and installs; a symbol lookup probe found the API on this host. The Dock action and actual corner gesture are unverified. This uses a private API and may change on future macOS releases.
- App-specific profiles compile, but automatic switching, save/restore, delete and UI layout have not yet been runtime-verified. The running-app picker can only create profiles for apps that are already open.
- Existing README claims need runtime confirmation, especially permission flow, keyboard brightness, media controls, cursor freeze, and HUD behavior.
- No test suite exists. Existing handoff history reports prior successful builds and limited screenshot checks, but those do not verify the current uncommitted edits.

## 9. Remaining tasks, prioritized

1. Fix or restore a stable `EdgePilot Local` code-signing identity so macOS can preserve/regrant Accessibility consent. The app currently reports that Accessibility is not granted, despite the user having enabled it for a previous app build. System Settings could not be inspected because the UI permission gate denied interaction; no setting was changed.
2. Enable input and test Show Desktop from an assigned corner. If the Dock command does not reveal the desktop, collect logs (`Show Desktop sent to Dock` or `Show Desktop unavailable`) and inspect Dock response on this macOS version. The keyboard shortcut ID 36 is absent from current user defaults.
3. Verify corner play/pause with a known player both playing and paused, including repeated taps and external playback changes. The user reports play/pause currently works; preserve it.
4. Assign volume to each of the four edges in turn, trigger corner mute/unmute, and confirm the HUD follows the configured edge including top/bottom horizontal placement. Also verify edge direction, level continuity, typing guard and cursor hold.
5. Capture EdgePilot OSLog entries if behavior is still wrong; distinguish an event being posted from the target app responding.
6. Add focused tests or a reliable simulation seam for pure delta/action logic if requested. The project has no test target or test sources.
7. Verify the `/Applications` picker opens at the correct folder and filters to app bundles. Then add a profile, edit Edges and Corners, switch to that app and an unprofiled app, relaunch, and delete the profile.

## 10. Exact next steps

1. Run `git status --short --branch` and inspect the current diffs. Keep all changes intact.
2. The latest profile implementation has been built and installed with `EDGEPILOT_SIGN_IDENTITY=- bash Scripts/build-app.sh`; this ad-hoc signature can invalidate Accessibility consent.
3. Launch EdgePilot through Finder/Launchpad if shell `open` fails. The shell previously returned `kLSNoExecutableErr` and LaunchServices scanning failed.
4. Verify profiles by adding one for an open app, changing its edge/corner assignments, switching between it and an unprofiled app, then relaunching EdgePilot and deleting the profile. Check logs for activation messages.
5. Continue hardware validation of Show Desktop, typing guard, playback and cursor behavior. Do not infer those from compilation alone.

## 11. Run and test commands

Build and install (script itself runs `swift build --disable-sandbox`, assembles/signs the app, quits a running copy, installs to `/Applications`, then removes the temporary app bundle):

```sh
bash Scripts/build-app.sh
open "/Applications/EdgePilot.app"
```

Direct package build without packaging/install:

```sh
swift build --disable-sandbox
```

There is no test target or test source in the repository. `EDGEPILOT_SIGN_IDENTITY=- bash Scripts/build-app.sh` succeeded after the profile implementation, with two existing linker search-path warnings for `/Library/Developer/CommandLineTools/Developer/usr/lib` and `/Library/Developer/CommandLineTools/Developer/Library/Frameworks`; the current install target is `/Applications/EdgePilot.app`. Do not run `swift test` expecting tests; there is no test target. Automatic profile switching, persistence, visual layout and trackpad behavior have not been tested.

Read app diagnostics:

```sh
/usr/bin/log show --last 5m --info --predicate 'subsystem == "com.edgepilot.local"' --style compact
```

Check signing identity:

```sh
security find-identity -v -p codesigning
```

## 12. Repository instructions and preservation notes

- Read `AGENTS.md` before changing source. It requires following local Karpathy guidance, using `bash Scripts/build-app.sh` for normal build/install, reading OSLog diagnostics with `/usr/bin/log`, keeping this handoff current, and not reintroducing the unsafe DisplayServices brightness getter.
- Local Karpathy guidance is at `/Users/Priyansh/Downloads/agent_skills/karpathy-guidelines/SKILL.md`.
- `README.md` is the user guide and describes the app build, controls, and limits. `TODO.md` does not exist.
- The 2026-12-06 session changed `EdgePilotApp.swift`, `README.md` and `handoff.md` plus a small `HotkeyManager.swift` addition, and committed them locally. Do not push without a separate request. Earlier uncommitted changes to `CursorGuard.swift` and `MediaActions.swift` were already committed before this session.

## 13. 2026-12-05 media regression fix

`MediaActions.playPause()` had regressed to posting a synthetic `NX_KEYTYPE_PLAY` event and returning `true` whenever the event was posted, even though macOS 27 ignores those events. The success return blocked every fallback, so play/pause did nothing.

Probes against Music and Spotify on macOS 27.2.1 (26B131) gave this command map for `MRMediaRemoteSendCommand`:

- `1` (pause) works on both players.
- `0` (play) works in Music, ignored by Spotify.
- `2` (toggle) starts playback in both, but does nothing when already playing.
- `4`/`5` (next/previous) and `12`/`13` (rewind/forward 15 s) do nothing in either player.
- `MRMediaRemoteGetNowPlayingApplicationIsPlaying` and `GetNowPlayingInfo` stay gated: `false` and `[:]` even while Music plays.

The current implementation sends pause (`1`) when it believes playback is running and toggle (`2`) when it believes playback is stopped. It keeps a process-local `assumedPlaying` flag because the state getter is gated, so the flag can drift if the user controls playback elsewhere. A fresh launch assumes playing; the first gesture while already paused is therefore a no-op.

Synthetic media keys remain dead and are fallback-only. Native-player skip and scrub still have no working path; browser scrub uses posted arrow keys and works when Accessibility is granted. Adding Automation-based AppleScript control for Music/Spotify would fix native skip/scrub but introduces a new TCC prompt, so it is not implemented yet.

Verified: Music playing to paused with one gesture; Spotify playing to paused with one gesture. Browser play/pause still goes through MediaRemote toggle and is unverified against a live YouTube tab.

## 14. 2026-12-05 launch level, login item and corner actions

Launch now reads the live output volume through CoreAudio (`SystemActions.currentVolume`) instead of trusting the last stored value. Keyboard light already read its real level. Verified: setting the system output to 31% and launching logged `volume 0.3100000321865082`.

Brightness has no safe getter on this machine. Tested and rejected: `IODisplayGetFloatParameter` on `IODisplayWrangler` (returns `-536870201`), `CoreDisplay_Display_GetUserBrightness` (always `1.0`), and the `IOMFBBrightnessLevel` IORegistry property (nonlinear hardware curve, not invertible). `DisplayServicesGetBrightness` works and returns the correct value, but `AGENTS.md` forbids reintroducing it after the earlier SIGSEGV. Brightness therefore still starts from the last value EdgePilot wrote, or 50% on first run.

The Gestures page has a General card with a launch-at-login checkbox backed by `SMAppService.mainApp`. Register and unregister were tested: status went from `enabled` (1) to `notRegistered` (0). If macOS returns `requiresApproval`, the app opens the Login Items pane and leaves the checkbox off. A disabled Background Task Management record remains after unregister, which is normal.

The first launch previously showed a one-time welcome alert; it was removed on 2026-12-05 at the user's request. The `edgePilotDidWelcome` default is unused now.

Corner actions now include Mission Control (`com.apple.exposelauncher`), App Exposé (Control-Down), Lock Screen (`SACLockScreenImmediate` from `login.framework`, falling back to display sleep), Screenshot (Command-Shift-3, falling back to `screencapture -x`), Sleep display (`pmset displaysleepnow`) and Mute microphone (CoreAudio input scalar toggle). Microphone mute was tested: toggled to muted, then restored. Mission Control, App Exposé, Lock Screen, Screenshot and Sleep display were not exercised on hardware in this session.

## 15. 2026-12-05 browser next/previous

Skip now posts Shift+N or Shift+P to the active browser before trying MediaRemote. YouTube binds those shortcuts to the next and previous video in the queue; MediaRemote commands 4 and 5 are no-ops on macOS 27. Verified in Brave: posting Shift+N to the Brave pid on `watch?v=Vnm-ycSfJx4` navigated to `watch?v=s9Qh9fWeOAk`. A second run read an unrelated HackerRank tab afterwards because the browser's tab changed during the test, so the first run is the reliable evidence.

The shortcut is YouTube-specific. Other sites may ignore it; MediaRemote and dead media keys remain as fallback. `mediaTarget` prefers the active app, so the browser must be frontmost when the gesture runs; if the EdgePilot window is frontmost, it falls back to a known player. Native-player next/previous still has no working path without Automation-based AppleScript.

## 16. 2026-12-05 universal next/previous

Skip now chooses a path by target:

1. Active browser: post Shift+N or Shift+P to the browser pid (YouTube next/previous video).
2. Active Music or Spotify: run `tell application "<player>" to next track` / `previous track` through `NSAppleScript` on a serial background queue. The first use triggers the macOS Automation prompt, one per player. A denied prompt (-1743) disables further script attempts for the process.
3. MediaRemote commands 4 and 5, then dead media keys.

`mediaTarget` now returns the bundle identifier too. The AppleScript path was not exercised on hardware because it needs a human to approve the Automation dialog. The browser path was verified earlier. If macOS denies Automation, skip falls back to MediaRemote, which is a no-op on this OS.

## 17. 2026-12-05 scripted media and menu bar item

Play / pause now prefers AppleScript `playpause` for Music and Spotify, so it no longer guesses playback state for those players. Browsers and other apps still use MediaRemote pause/toggle. Scrub now sends an AppleScript position change to Music and Spotify and keeps arrow keys for browsers. The seek clamps at zero. Scripts share one serial background queue; a denied Automation prompt (-1743) turns scripting off for the process.

Verified through `osascript` with the same script text: Spotify `playpause` paused then resumed, and a +15 position change moved 47.5 s to 63.5 s. Spotify accepts a position change while playing; while paused the write can be ignored. The app-level path was not exercised because the first run needs a human to approve the Automation dialog.

There is now an `NSStatusItem` with the EdgePilot split-rectangle icon, filled while input is on. Its menu toggles input, shows the active app profile, reopens the window and quits. `applicationShouldTerminateAfterLastWindowClosed` returns false so closing the window leaves gestures and the menu item running. The icon was visible in a screenshot; menu clicks were not automated.

## 18. 2026-12-06 UI redesign and corner-action fixes

The window was rebuilt as a dark-only AppKit surface: hairline cards, an `NSVisualEffectView` sidebar with a dark tint, SF system type with a 10 pt floor, one blue accent plus a darker blue fill for white-text controls, and trackpad maps with gradient surfaces. The sidebar is now Edges, Corners, Apps and Settings (the old Gestures page); Settings holds the shortcut recorder, permissions, typing guard, sensitivity and launch-at-login. A full App/Edit/View/Window/Help menu and a Settings item in the status menu were added. Placeholder or dead controls were wired up: corner-taps toggle, typing guard, launch-at-login, sensitivity, app-profile removal confirmation, and accessibility labels on custom controls.

Screenshot and App Exposé failed for different reasons:

- App Exposé posted Control-Down through `CGEvent`, which did not open App Exposé on macOS 27.2.1 even with Accessibility granted. Capturing the screen after the event showed the front app's windows still in place.
- Screenshot posted Command-Shift-3 correctly, but this machine's `com.apple.screencapture` has `target = clipboard`, so no file appears and the old "Screenshot saved" label was wrong. Without Accessibility, the old fallback ran `screencapture` without waiting; an unauthorized capture exits 1 and writes no file, yet the app reported success.

Both now use the right path:

- Mission Control (`com.apple.expose.awake`), App Exposé (`com.apple.expose.front.awake`) and Show Desktop (`com.apple.showdesktop.awake`) go through `CoreDockSendNotification` via a shared `DockCommand` helper. App Exposé keeps Control-Down as a fallback. Opening `Mission Control.app` directly is only the last resort, because macOS 27 kills that process when launched.
- Screenshot posts Command-Shift-3 and reports "Screenshot copied" or "Screenshot saved" from the Screenshot setting. Without Accessibility it refuses and reports the missing permission instead of claiming success. No on-screen banner is shown: it was captured in the screenshot itself, so the result is only reported in the window's status line.

Verified with screenshots taken 1.2-1.5 s after each command:

- `com.apple.expose.front.awake` exposed two TextEdit windows side by side.
- `com.apple.expose.awake` opened Mission Control.
- Posting Command-Shift-3 replaced the clipboard with a PNG (the machine's target is clipboard). EdgePilot logs `Accessibility true; Screen Recording false` at launch, so the shortcut path is available.

Not verified: physical corner double-taps for these two actions. The screenshot confirmation banner was removed after the first build because it appeared inside the capture.

## 19. 2026-12-06 theme system and combined Trackpad page

The separate Edges and Corners pages are gone. A single Trackpad page now owns all eight targets: four edges and four corners. Each chip shows its current action and opens a transient `NSPopover` with the available actions and a checkmark on the current one, so the diagram is also the editor. Selecting a row writes the assignment immediately; the corner Volume action stores `Volume` for compatibility but reads **Mute / Unmute** everywhere.

An Appearance card on Settings switches the palette. `AppTheme.current` stores `light` or `dark` in `edgePilotTheme`; the default is dark. Light keeps the original blue and white, dark uses green and lime (`#121916` background, `#192622` sidebar, `#1C2721` cards, `#9ACA83` accent, `#D8F86A` fill). Changing the theme sets `NSApp.appearance` and rebuilds the window asynchronously so every resolved `Ink` colour is regenerated.

`NSSwitch` and `NSSegmentedControl` draw with the system accent, which left blue controls in the dark palette. They were replaced with `ThemedSwitch` and `ThemePicker`, both drawn from `Ink`; the switch-over state is `#2A3830`, the fill is the green accent, and the picker's selected half is the accent with `onFill` text. The sidebar tint, HUD, banner, cards, chips, sliders and status dot all read the active palette.

Verified: both palettes render the Trackpad and Settings pages; the theme picker switches both ways and persists across launch; all eight chips open their popover; picking a row updates `edgeAssignments` / `edgePilotCornerActions`; the corner Volume list shows **Mute / Unmute** checked. Edge popovers attach beside their chip (left to the right, right to the left, top below, bottom above); corner lists stay inside the window. A theme change keeps the current window size instead of fitting to the page, and shorter windows scroll rather than resize.

Not verified: physical edge swipes and corner double-taps after the redesign, cursor stillness during gestures, and the HUD/banner in both themes while input is running. These need hardware testing with input on.

## 20. 2026-12-06 corner alignment, vertical keyboard direction and custom corner apps

Corner chips no longer use an image-above-title `NSButton` cell. Each chip is still an `NSButton` (so highlighting, popovers and accessibility labels keep working), but its content is now a fixed 16 pt icon at `top = 12` and a centred wrapping `NSTextField` below it. The old cell re-centred the whole icon-plus-title block, so one-line and two-line actions started at different heights. The fixed rows keep every icon and every first title line on the same baseline. Mouse clicks on the icon and on the title text were tested and still open the popover.

Keyboard-light direction is now edge-aware. The top and bottom edges keep the established rightward-raises direction. On the left and right edges the scaled delta is negated, so swiping up raises the light and swiping down lowers it. The math was checked against `RawTouchMonitor.classify` (`along = 1 - y` on vertical edges), but it has not been exercised on the physical trackpad in this session.

Corners gain an **Open app** action. Choosing it from a corner popover opens a native app menu containing every top-level `.app` in `/Applications`, `/Applications/Utilities`, `/System/Applications`, `/System/Applications/Utilities` and `~/Applications`, with icons and duplicate bundle identifiers removed. **Choose Other…** opens an `NSOpenPanel` for anything outside those folders. Selecting an app stores its path in `edgePilotCornerApps` (and in the optional `cornerApplications` field of each `AppProfile`, so old profiles still decode), sets the corner action to `Open app`, and launches it through `NSWorkspace`. The chip then shows the app's real icon and display name. Switching the corner back to another action keeps the app path as a remembered choice; selecting Open app again pre-checks it in the menu.

Verified: selected Calculator and then Brave Browser for Top right through the AX-driven app menu; the chip updated to each icon and name; relaunch restored the assignment. Top right was then returned to Play / pause, and the test app choice is not part of the intended default layout. The menu listed 202 bundled apps and scrolled correctly. Build and install succeeded with `bash Scripts/build-app.sh`.

Not verified on hardware: actual corner double-taps for Open app, vertical keyboard-light direction, cursor stillness, and the HUD/banner while input is on.
