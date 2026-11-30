# EdgePilot handoff

Last inspected: 2026-11-29. Project root: `/Users/Priyansh/Projects/EdgePilot`.

## 1. Project overview

EdgePilot is an independently implemented macOS trackpad edge-control prototype inspired by the user's desired Fader-style workflow. Its purpose is to let a user swipe along a physical trackpad edge to change a system level. It is original code and branding; it does not include Fader source code or assets. The intended experience includes configurable edge assignments, brightness and volume adjustment, a temporary on-screen level display, typing protection, and eventually keyboard illumination, media controls, profiles, and gesture tuning.

The immediate user goal is to get a usable app launching reliably and make the requested edge controls behave predictably. The latest user report before handoff was that the app would not open. During the current session history, an earlier launch had shown a macOS crash-recovery prompt; choosing “Don't Reopen” exposed the EdgePilot window. Treat that as evidence the UI did open once after the prompt, not proof that the current installed copy always opens cleanly.

## 2. Technology stack

- Swift 6 language mode; Swift Package Manager executable target; macOS deployment target 13.0.
- AppKit builds the app window and floating HUD. CoreGraphics provides display enumeration and event taps; CoreAudio/AudioToolbox sets output volume; Foundation, CoreFoundation, Darwin, and Quartz APIs support persistence, dynamic loading, and event monitoring.
- The app dynamically loads Apple's private `MultitouchSupport.framework` to read raw contact frames and `DisplayServices.framework` to set display brightness. These APIs are undocumented/private and may change across macOS versions.
- No database, network service, or third-party package dependencies.
- `Scripts/build-app.sh` runs `swift build`, assembles a hand-built `.app`, creates an icon with Swift and Python scripts, then ad-hoc signs the bundle. An Xcode project is present, but Xcode is not required for the command-line build.
- Environment seen in the preceding work: Apple Silicon MacBook Air, macOS 27.2.1. Verify on the actual target machine if it differs.

## 3. Architecture and data flow

- `Sources/EdgePilot/EdgePilotApp.swift` contains the AppKit application entry point, `AppDelegate`, UI, assignment persistence, `PointerEdgeMonitor`, and `LevelHUD`.
  - `EdgePilotMain.main()` explicitly creates `NSApplication`, sets regular activation policy and a Quit menu, assigns the delegate, then runs the event loop. This replaced a previous entrypoint that appeared stuck in AppKit's default delegate main path.
  - `AppDelegate` builds Edges, Gestures, and Profiles screens. Edge assignments and last app-set levels are persisted in `UserDefaults`.
  - Raw touch deltas and pointer fallback deltas are dispatched to `applyInput(edge:delta:)`. The assigned action is applied relative to an in-memory/persisted level, clamped to 0...1.
  - `LevelHUD` is a borderless, non-activating `NSPanel` at status-bar window level. Successful brightness/volume writes show a symbol, name, percent, and bar for about 1.1 seconds.
  - `PointerEdgeMonitor` uses a listen-only CoreGraphics session event tap for pointer motion and/or key-down events. Pointer fallback monitors the pointer near screen edges; the keyboard event tap supports the typing guard. Input Monitoring permission may be needed.
- `Sources/EdgePilot/RawTouchMonitor.swift` dynamically loads `MultitouchSupport`, registers frame callbacks on devices, decodes contact fields at fixed byte offsets, classifies contacts in edge bands, and emits per-contact along-edge deltas. It retains the device list while monitoring and unregisters/stops devices when stopped.
- `Sources/EdgePilot/SystemActions.swift` sets volume through CoreAudio, probing master, left/right channel, and virtual-main volume properties. It sets display brightness through dynamically loaded `DisplayServicesSetBrightness` and `DisplayServicesCanChangeBrightness` symbols.
- `Resources/Info.plist` supplies the hand-built app bundle metadata and identifier `com.edgepilot.local`.
- `Package.swift` defines the executable. `EdgePilot.xcodeproj/project.pbxproj` is an alternate Xcode project definition with the same source files and bundle ID.
- `Scripts/build-app.sh` builds `build/EdgePilot.app`; the script does not install it. A prior workflow manually copied it to `~/Applications/EdgePilot.app`.

## 4. Current progress (verified from code)

Implemented in current source:

- Programmatic AppKit window and sidebar with Edges, Gestures, and Profiles navigation.
- Persisted edge-to-action assignments, with left edge forcibly set to Screen brightness and right edge forcibly set to System volume at every launch. Top/bottom assignments are retained from defaults and editable.
- Raw trackpad contact monitoring through the private MultitouchSupport API, plus an opt-in pointer-at-screen-edge fallback if raw monitor start fails.
- Relative delta logic: a contact records its along-edge coordinate at entry, then emits movements from that point. The UI applies those movements to the last app-known level. Both volume and brightness use the same delta direction.
- Brightness and output-volume setters, plus the temporary HUD after successful setter calls.
- Typing Guard checkbox and suppression logic: when enabled and the keyboard event tap is active, edge deltas are ignored for 0.9 seconds after a key-down event.
- Custom generated app icon and hand-built app bundle recipe.

Not verified just because code exists: physical trackpad gesture direction, whether the HUD is visible during real adjustments, Input Monitoring prompt/permission behavior, and the accuracy of the level state versus macOS's actual current brightness/volume.

Latest update: the app now subtracts the raw delta from both stored levels to restore the previously requested direction. Its HUD is a vertical meter, brightness on the left and volume on the right. The interface and generated icon use black/blue accents. A new build succeeded and was copied to `~/Applications/EdgePilot.app`; signature verification passed. EdgePilot was already open in the UI session after replacement, so it may still be running the prior executable image. Quit and relaunch before evaluating these changes. Gesture direction and HUD placement still need physical/runtime verification.

The icon was redesigned again as a bright blue geometric E inside a dark trackpad outline because the prior version looked too similar to the old icon. The Input Monitoring flow no longer requests access or opens System Settings automatically during enable; it checks permission, and shows an explicit Settings button only when permission appears missing. In pointer fallback mode, pointer monitoring is kept active when the Typing Guard event tap cannot start. The guard pause after key input was shortened from 0.9 to 0.35 seconds. The updated app rebuilt, was copied to `~/Applications/EdgePilot.app`, and passed strict signature verification. LaunchServices force-registration failed with a Spotlight scan error, and restarting Dock was blocked by process-list permissions; the user may need to remove/re-add the Dock item if its icon cache stays stale. No real key/trackpad hardware check was made after these changes.

Latest requested UI change: the HUD meter is a transparent side overlay whose white track is anchored directly to the left screen edge for brightness and the right screen edge for volume; the fill remains blue. Current installed copy is `/Users/Priyansh/Applications/EdgePilot.app`; its `Contents/Resources/AppIcon.icns` SHA-256 matches the project icon, its Info.plist has `CFBundleIconFile=AppIcon`, and strict code-signature verification passed. The HUD layout was rebuilt and installed, but not visually exercised via a real gesture. The user asked for remaining-feature requirements only; do not implement those yet.

Follow-up visual adjustment: the user asked to retain a box around the meters but make it narrow. HUD panels now have a 72 px width with a dark translucent background and thin blue border; the white track/blue fill remains pinned to the outer screen edge. Rebuilt and copied to `~/Applications/EdgePilot.app`; signature verification passed. Runtime appearance remains untested.

The user reported that boxes were not visible and the Dock still showed the prior icon. Inspection showed the HUD source and installed bundle were updated, but the app process was old. It was quit and relaunched directly from `/Users/Priyansh/Applications/EdgePilot.app`; the fresh window appeared with input off. The meters only appear during a successful brightness/volume adjustment, so their latest appearance still needs a physical gesture check. Dock relaunch/cache refresh could not be performed due process permissions; the Applications copy contains the new icon.

After the user still saw no boxes and a stale Dock icon, HUD card rendering was moved from a layer background to an explicit `NSView.draw(_:)` rounded dark card with a blue stroke. The display duration increased to 1.5 seconds. App launch now assigns `NSApp.applicationIconImage` from the packaged `AppIcon.icns` to refresh the running Dock icon. Rebuilt, installed, signature-verified, quit, and relaunched the home Applications app; its main window opened. Still no physical gesture check for the HUD and no Dock screenshot/verification.

## 5. Current task

Recover and validate the app launch after the user reported “the app is not opening.” In the previous troubleshooting, attempted startup reads for system brightness and volume caused crashes. Those getters were removed; startup now uses the last levels EdgePilot persisted or defaults to 50%. A build succeeded, the resulting app was copied to `~/Applications/EdgePilot.app`, and its ad-hoc signature verified. A macOS crash-recovery prompt had appeared; after selecting “Don't Reopen,” the app window was visible in a CUA session. The user then switched to a model with this handoff request. Continue by helping the user verify/open the current home-directory app copy, then address the launch reliability and control behavior based on concrete results.

## 6. Important technical decisions and rationale

- Keep this as an independent implementation; do not copy Fader binaries, assets, or code. Reverse-engineering is not required to continue the current prototype.
- Use Swift command-line tools and a shell packaging script; user previously objected to installing Xcode because of its large download size. Xcode project remains available but is not a prerequisite.
- Explicitly construct/run `NSApplication` and install a Quit menu so the app is a normal foreground app with a window. The previous default `@main AppDelegate` behavior was associated with an app that appeared running without showing the window.
- Prefer raw touch contacts where available because public macOS APIs do not expose raw trackpad edge contact data. Keep pointer edge monitoring as a clearly limited fallback.
- Apply relative contact deltas to the last app-known level, rather than treating the first finger location as an absolute level. This addresses the reported jump to near maximum when touching near the top of the trackpad.
- Persist app-known brightness/volume. Do not restore the old startup getters without investigating safe supported APIs: `DisplayServicesGetBrightness` produced a SIGSEGV in observed crash logs; a CoreAudio volume read attempt was associated with a SIGTRAP during HAL initialization. Current setters remain, but actual-device operation needs retesting.
- Force left=brightness and right=volume because the user explicitly requested this layout. This means saved assignments on those two sides are intentionally overwritten each launch.
- Typing Guard relies on a global key-down event tap, so it can fail until macOS Input Monitoring permission is granted. The UI tries to open the relevant Privacy settings pane when permission is unavailable.
- `~/Applications/EdgePilot.app` is the intended current user-installed copy. The build script emits only `build/EdgePilot.app`; copy/re-sign separately if installing. During this inspection `/Applications/EdgePilot.app` was not found in the current shell environment, despite historical reports of duplicate icons. Check Finder/LaunchServices on the user's machine before cleanup.

## 7. Important files and changes from the existing implementation

This project directory has no Git metadata, so a reliable source-control diff is unavailable. The following files contain implementation work made during the ongoing EdgePilot task; this handoff does not attribute every line to a specific past edit:

- `Sources/EdgePilot/EdgePilotApp.swift` — app entry point, AppKit UI, edge assignments, fallback monitor, permission status and explicit Settings button, typing guard, relative level state, UserDefaults persistence, HUD, preview/prototype screens.
- `Sources/EdgePilot/RawTouchMonitor.swift` — private MultitouchSupport integration and edge contact parsing/deltas.
- `Sources/EdgePilot/SystemActions.swift` — CoreAudio volume setter and DisplayServices brightness setter; unsafe startup getters are absent.
- `Resources/Info.plist` — app metadata, including `com.edgepilot.local` identifier.
- `EdgePilot.xcodeproj/project.pbxproj` — matching Xcode target metadata and bundle ID.
- `Scripts/build-app.sh` — command-line Swift build and app/icon/signing packaging flow (inspected; do not claim it was edited during this handoff).
- `Scripts/make-icon.swift`, `Scripts/make-icns.py`, `Resources/AppIcon.icns` — generated black-and-blue EdgePilot trackpad/E icon and packaging pipeline. The icon script and `.icns` asset were updated in the latest turns.
- `README.md` — basic build/use and limitations. It is now stale/incomplete about relative-level behavior, HUD, typing guard, and launch troubleshooting.
- `handoff.md` — created for this handoff; only file modified in the current handoff task.

## 8. Pending work

- Verify the latest installed app launches for the user with no crash-recovery dialog and show the expected UI.
- Physically verify left-edge brightness and right-edge volume, including direction, continuity, OSD visibility, and no jump on first contact.
- Verify raw monitor works on this exact trackpad/macOS version; fixed private-API struct offsets can be wrong across versions.
- Verify Typing Guard with Input Monitoring granted and denied; clarify whether Apple event taps actually deliver key events to this app on the user's configuration.
- Decide how to initialize the true current system levels safely. Current first-run fallback is 50%, which can jump from the OS's actual setting when the first gesture starts. Persisted levels only track values changed by EdgePilot.
- Implement or explicitly remove/disable placeholder actions: keyboard illumination, media scrub, next/previous track, corner taps, gesture sensitivity tuning, real preview behavior, and profile switching.
- Update README so it matches current functionality and accurately documents packaging, permissions, and limitations.
- Consider adding structured logging/diagnostics to make startup and monitor failures observable to the user.
- Resolve duplicate app/icon confusion only after checking actual installed copies and bundle IDs on the user's machine. Do not remove user applications blindly.

## 9. Known issues and prior failures

- Startup crash investigation found `DisplayServicesGetBrightness` crashing in `SystemActions.screenBrightness()` during launch (SIGSEGV). A CoreAudio `SystemActions.volume()` getter attempt was associated with a SIGTRAP in HAL initialization. Both getters were removed; do not reintroduce them based on assumption.
- The latest implementation defaults each uninitialized level to 0.5. This is safer at launch but does not reflect the actual OS level and can produce an initial level mismatch.
- The GUI checkbox for Corner taps is visual only. The Gestures and Profiles pages are static mock content. The preview slider changes its displayed percentage but is not wired to real adjustments. Keyboard/media/skip assigned actions report “isn't connected yet.”
- Typing Guard only suppresses gestures if its keyboard event tap starts. Input Monitoring denial leaves it inactive and updates status/opens System Settings.
- `RawTouchMonitor` uses undocumented private API symbols and hard-coded contact stride/offsets (`0x60`, ID `0x10`, phase `0x14`, x `0x20`, y `0x24`). This is fragile and needs runtime validation.
- Raw contact callback state is global via one static `activeMonitor`; design assumes only one monitor instance at a time.
- Pointer fallback responds to pointer movement near screen boundaries, not a raw finger contact. It cannot faithfully reproduce edge-only trackpad gestures.
- Older launch history included a stale process that kept the old app alive after rebuilding. Fully quit/force-quit EdgePilot before judging a newly copied binary.
- Earlier attempt to open the bundle from the agent shell returned LaunchServices `kLSNoExecutableErr`, although the binary existed and was signed. This may be an execution environment limitation; separately verify through Finder or the user's Terminal.
- No automated test suite was found. This directory is not a Git repository, so use explicit file backups/diffs if edits need review.
- Current shell inspection found `~/Applications/EdgePilot.app` and `build/EdgePilot.app`, both identified as `com.edgepilot.local`; `/Applications/EdgePilot.app` was absent in this environment. `codesign --verify --deep --strict ~/Applications/EdgePilot.app` returned success. Process-list inspection was blocked by the local sysmon/pgrep environment, so no current runtime status is asserted.
- In the latest turn, source was changed so both brightness and volume apply `currentLevel - delta`; build and installation succeeded, and the bundled icon was visually inspected. CUA showed an EdgePilot window, but because the app was already running when its bundle was replaced, that does not verify the new executable or HUD at runtime. Quit/relaunch before testing.
- In the follow-up, the event tap no longer calls `CGRequestListenEventAccess` and Settings opens only via an explicit button. The guard's quiet period is now 0.35s. Pointer fallback can continue without keyboard monitoring. New icon artwork was inspected; the copied icon and app signature verify. LaunchServices scan registration and `killall Dock` were blocked by environment permissions. Runtime key event behavior remains unverified.
- Latest: HUD track is white with blue fill, with its outer side flush to the matching display edge. Build and install succeeded, and app bundle icon metadata/resource hash were verified. No physical gesture test or Dock-cache refresh was possible.
- Latest follow-up: the meter boxes were restored at 72 px wide, keeping the track flush to the screen edge. Build and install succeeded; code signature passed. No runtime visual test was run.
- After the user's report, the prior app instance was quit and the home Applications copy was launched directly; its window opened. No brightness/volume gesture was available to visually verify the boxes. Dock cache still needs refresh by removing the old Dock shortcut and re-adding the home Applications copy.
- Latest follow-up: explicit rounded card drawing and 1.5 s duration were added to the HUD; the app sets the bundled icon on launch. Build/signature passed and a fresh process from `~/Applications/EdgePilot.app` opened. Verify the actual HUD with a successful control gesture; Dock still needs user-side confirmation.

## 10. Prioritized next steps

1. Ask the user to launch `~/Applications/EdgePilot.app` (or use Finder) and report whether the window appears or macOS shows another recovery/error dialog. First check Activity Monitor and quit stale EdgePilot instances after any rebuild.
2. If launch fails, inspect the newest `~/Library/Logs/DiagnosticReports/EdgePilot-*.ips` and Console output before changing code. Do not put private hardware-level getters back into startup.
3. Rebuild with `bash Scripts/build-app.sh`; inspect/signature-check `build/EdgePilot.app`; install by copying to `~/Applications/EdgePilot.app` and verify the installed executable timestamp/identifier. Avoid silently testing a stale `/Applications` copy.
4. With the current app visibly open, grant Input Monitoring if requested and test the typing guard. Then enable input and test left brightness and right volume using small gestures; record direction, jumps, and HUD behavior.
5. Fix the most reproducible control bug. Pay particular attention to the raw contact coordinate orientation and whether first-contact delta handling preserves the prior level. Confirm on hardware before claiming behavior.
6. Design a safe way to synchronize the initial brightness/volume state, using supported APIs or a deliberate user calibration flow. Avoid repeating the crashing getters.
7. After core controls are stable, implement or remove placeholder UI actions, then update README and packaging instructions.

## 11. Testing and verification status

- Latest recorded build: `bash Scripts/build-app.sh` completed successfully after removing the startup getters. The build included ad-hoc signing; linker emitted harmless warnings about missing Command Line Tools framework/library search paths in this environment.
- Latest recorded install: copied `build/EdgePilot.app` to `~/Applications/EdgePilot.app`; strict deep signature verification succeeded.
- Latest recorded UI launch: the recovery prompt was dismissed with “Don't Reopen,” and an EdgePilot window was observed in the CUA session. This was a launch/UI observation only.
- Latest build after the black/blue palette, icon, vertical side HUD, and direction update: `bash Scripts/build-app.sh` succeeded, the home Applications copy was replaced, `codesign --verify --deep --strict` succeeded, and `AppIcon.icns` was present. The app window was visible in CUA, but it was already running during the bundle replacement; a fresh launch of the new executable remains unverified.
- Latest follow-up build after redesigning the app icon and changing Input Monitoring/Typing Guard handling also succeeded. The installed `.icns` matches the project resource and the app signature verifies. LaunchServices re-registration could not scan the bundle, and process permissions prevented restarting Dock. No hardware validation was done.
- No automated tests exist and no test suite was run. No physical gesture, HUD, brightness/volume-direction, or typing-guard verification was completed after the latest changes.
- During this handoff preparation, code and packaging metadata were inspected; no build or test was run.

## 12. Instructions for the next agent

- Treat this document and the current source as the handoff baseline; verify actual machine state before assuming an installed copy is active.
- Do not modify Fader or use its assets/code. Keep EdgePilot independently implemented.
- Do not reinstall Hopper or Xcode just to build: Swift command-line tools are the established build path. Ghidra was previously discussed for binary inspection, but this immediate task is app launch/control troubleshooting.
- Do not reintroduce the observed crashing startup getters. Any new hardware API should be investigated and validated in isolation before launch-time use.
- Do not claim raw touch, HUD, typing guard, or placeholder actions work until verified on the target hardware and permission state.
- Preserve left=brightness/right=volume unless the user asks to change it. Preserve relative delta behavior and the last app-set values while investigating the first-run baseline issue.
- The shell environment could not inspect `/Applications` or process listing reliably in this turn; use user-visible Finder/Activity Monitor or a user-authorized Terminal command if necessary.
- The user asked not to add or run tests unless explicitly requested in the preceding developer instructions. Do not add/run tests without a request; builds and direct runtime checks are appropriate when they advance launch verification.
- Modify application code only when continuing the implementation task, and keep this handoff file updated if important state changes.

## 13. Session update: 2026-11-29 (after the handoff above)

Phase 0 (ground truth) and Phase 1 (core control correctness) of the agreed plan are complete. Sections 1-12 above are historical; several claims in them are now superseded.

### Corrections to earlier sections

- **The "CoreAudio getter caused SIGTRAP" claim in §9 is not supported by the crash logs.** The two `SIGTRAP` reports from 04:33:24 and 04:33:31 have this stack: `libsystem_malloc` ← `-[__NSArrayM insertObject:atIndex:]` ← `_createUniqueStringWithUTF8Bytes` ← `parseStringTag` ← `parseXMLElement` ← `parseDictTag`. That is **CoreFoundation parsing a corrupt XML plist**, not CoreAudio HAL initialization. The likely cause is the preceding `SIGSEGV` in `DisplayServicesGetBrightness` (04:33:16) killing the process mid-write of `com.edgepilot.local.plist`. Both plists now pass `plutil -lint`, so the failure is latent rather than fixed: any future crash during a preferences write can restart the loop. A volume *getter* is therefore not proven unsafe and may be re-tested in isolation.
- **The icon resource is `EdgePilotMark.icns`, not `AppIcon.icns`.** `Resources/Info.plist` has `CFBundleIconFile=EdgePilotMark`, `Scripts/build-app.sh` copies `Resources/EdgePilotMark.icns`, and the app loads `EdgePilotMark.icns` for the runtime Dock-icon refresh. The pre-rename bundles that contained only `AppIcon.icns` are gone.
- **The handoff was one edit stale.** `EdgePilotApp.swift` and `build/EdgePilot.app` were modified at 23:46, after `handoff.md` was last written at 23:36.

### Changes made in this session

- The project is now a **Git repository**. Baseline commit `78f18f8` captures the handed-off state; `.gitignore` excludes `.build/`, `build/`, and `DerivedData/`.
- **Single-instance guard** in `EdgePilotMain.main()`: a second launch activates the existing process and exits. Previously two copies could run at once, each registering its own `MTRegisterContactFrameCallback`, so every gesture was applied twice. Verified: a forced second instance logged `Second instance refused; activating pid ...` and exited.
- **Pointer fallback direction fixed.** `PointerEdgeMonitor` now computes `along = 1 - (y - minY)/height` for the left and right edges, matching `RawTouchMonitor`'s `1 - y`. Before this, the fallback adjusted volume and brightness in the opposite direction to a real swipe. Horizontal edges were already consistent.
- **Failed adjustments are no longer silent.** `LevelHUD.showUnavailable(...)` renders the same card with `n/a` and an empty track when `setVolume`/`setScreenBrightness` returns false, and the failure is logged once per distinct message. Previously a rejected write produced no HUD at all, which is why "the boxes did not appear" was ambiguous.
- **Diagnostics added** in `Sources/EdgePilot/Diagnostics.swift`, using unified logging under subsystem `com.edgepilot.local` (categories `lifecycle`, `input`, `actions`). Launch, window display, raw-monitor start/failure, fallback start, and setter rejections are recorded. Read them with:
  `/usr/bin/log show --last 5m --info --predicate 'subsystem == "com.edgepilot.local"' --style compact`
  Note: `log` is a zsh builtin, so the absolute path `/usr/bin/log` is required in this shell.
- **`Scripts/build-app.sh` hardened.** It now deletes the output bundle before assembling (a stale `AppIcon.icns` had been accumulating), derives the icon name from one `icon_name` variable, quits any running instance before installing, and installs to `~/Applications/EdgePilot.app` so `build/` and the installed copy cannot drift apart. It still builds the debug binary.
- **Stale duplicate removed.** `/Applications/EdgePilot.app` (23:08 build) was deleted after confirming its bundle ID. `~/Applications/EdgePilot.app` is now the only installed copy.

### Verified in this session

- `bash Scripts/build-app.sh` completes; the bundle contains only `EdgePilotMark.icns`; `codesign --verify --deep --strict` passes; the installed copy launches and shows its window.
- Persisted levels reload correctly at launch (`brightness 0.4397`, `volume 0.3720`).
- The single-instance guard behaves as described above.

### Still unverified / outstanding

- No physical trackpad gesture test has been run for any of this. Direction, continuity, HUD appearance, and typing guard remain unconfirmed on hardware.
- First-run baseline is still 0.5 when no persisted value exists, so a fresh install can jump on the first gesture.
- Typing guard still depends on a global key-down event tap and therefore on Input Monitoring. Because the bundle is ad-hoc signed, the cdhash changes on every rebuild and the grant is invalidated each time; this is the likely cause of recurring "typing guard could not start". Replacing the tap with `CGEventSource.secondsSinceLastEventType` would remove the permission requirement and is the planned next step.
- Placeholder features (keyboard illumination, media scrub, next/previous track, corner taps, gesture sensitivity, preview slider, profiles) are still mock.
- `README.md` is still stale and `AGENTS.md` does not exist.
- The corrupt-preferences crash loop has no guard. A launch-time validation that backs up and resets an unreadable preferences domain would close it.

## 14. Session update: 2026-11-30

- The user requested Caveman and the `karpathy-guidelines` skill. Node.js 22.23.2 is present.
- npm network access is unavailable in this shell: `npm ping --fetch-timeout=5000 --fetch-retries=0` returned `ENOTFOUND registry.npmjs.org`. The Caveman CLI (`npx @caveman-ai/cli@latest`) and the user's `npx skills add multica-ai/andrej-karpathy-skills --skill karpathy-guidelines` command could not download packages.
- Project-local skill files now exist at `.agents/skills/caveman/SKILL.md` and `.agents/skills/karpathy-guidelines/SKILL.md`, copied from their public GitHub raw sources. They are project scoped, not installed in `~/.codex/skills`. Continue applying their concise, simple, surgical guidance in this project.
- Latest EdgePilot source uses `EdgePilotMark.icns` as the uniquely named bundle icon, bundle version 2, explicit app icon assignment at launch, and a 72 px HUD card whose outer side is square and placed against `NSScreen.frame` edge. The latest build succeeded and the installed bundle's signature and icon resource were checked. A physical gesture still needs to confirm the HUD.
- When npm DNS works, install Caveman CLI with `npx @caveman-ai/cli@latest` (Node 22.13+ required), then disable its default telemetry with `caveman telemetry off` if the user wants local-only usage. The CLI itself is not installed yet.

### Session update: 2026-11-30 (typing guard, sidebar, HUD)

Requested by the user: install the `karpathy-guidelines` skill and use it from now on; fix the weak typing guard; fix the sidebar being too narrow to read; and redo the on-screen meter boxes, which were misaligned and needed to be white.

- **Skill installed** at `.agents/skills/karpathy-guidelines/SKILL.md` and referenced from the new `AGENTS.md`. It is committed with the project so it survives for future sessions.
- **Typing guard rewritten and now permission-free.** The old guard needed a global key-down event tap, so it only worked when Input Monitoring had been granted. Because the bundle is ad-hoc signed, every rebuild changed the cdhash and silently invalidated that grant, which is why the guard felt "very weak". `AppDelegate.typingRecently()` now calls `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)` and suppresses gestures for 0.45 s after the last key-down. This is a public API, needs no tap and no permission, and was verified to return a sane value in this environment. Consequently `PointerEdgeMonitor` no longer handles keyboard events at all, and `keyboardMonitorActive` / `lastKeyboardInputTime` / `onKeyboardActivity` were removed. In raw trackpad mode the app now starts **no** event tap, so no Input Monitoring grant is required; the tap is used only by the pointer fallback.
- **Sidebar widened from 205 to 240 px.** The footer was restructured: the status label is pinned to both sides and wraps to two lines at 9 pt instead of being squeezed between the dot and the buttons, and the Settings/Enable buttons moved to their own bottom row. The footer card is 84 px tall.
- **HUD redesigned.** The card is now a plain white rounded rectangle (all four corners, 16 pt radius, subtle border and shadow) instead of a dark card with a square outer edge. Every element shares one centred vertical axis — icon, title, percentage, then the meter — and the panel is inset 14 px from the visible screen edge rather than flush against it. Panel is 96 x 250; the track is 8 px wide, light grey, with a blue fill. `HUDCardView` no longer has a `side` property and `LevelHUD` no longer keeps per-side constraint sets.
- **Fixed a pre-existing Auto Layout conflict**: the preview panel heading row was fixed at 17 pt tall while containing an 18 pt symbol, so AppKit broke a constraint on every launch. The row is now 22 pt. No constraint conflicts are logged after the fix.
- Build succeeded, installed to `~/Applications/EdgePilot.app`, and the app launches with `Main window shown` in the log.

**Not verified:** the HUD and sidebar appearance were not seen by the agent. `screencapture` fails in this environment (`could not create image from display`), so a human must confirm the visuals. The typing-guard timing and gesture direction also still need a physical test. The white card keeps a blue fill; if the user wanted the fill white as well, that is a one-line change to `fill.layer?.backgroundColor` in `LevelHUD.buildIfNeeded()`.

### Session update: 2026-11-30 (narrower HUD, dismiss animation, palm rejection)

User feedback: the boxes look right but are too broad; the sidebar is now readable; gestures fire when a palm rests on the trackpad edge while typing; the meters should animate away instead of vanishing.

- **HUD narrowed** from 96 to 78 px (`LevelHUD.width`). Height, inset, colours and centred layout unchanged.
- **HUD dismiss is animated.** After the 1.5 s hold, `LevelHUD.fadeOut(generation:)` fades alpha to 0 while sliding the panel 24 px past its own screen edge over 0.3 s with an ease-in curve, then orders it out. A `generation` counter makes a stale completion handler harmless if a new gesture arrives mid-animation, and `present` restores `alphaValue` and the origin on every show.
- **Palm rejection added in `RawTouchMonitor`**, using two rules that need no private-API offsets:
  - A contact that first appears within 1.0 s of a key-down is marked unaccepted for its entire lifetime, so a palm that lands while typing can never drive a control even after the guard expires.
  - A contact that has not moved for 0.8 s loses acceptance, so a palm that was already resting before typing started stops responding.
  Accepted contacts emit deltas as before; movement smaller than 0.0005 is used only to refresh the idle timer.
- **App-level typing guard window raised** from 0.45 s to 1.0 s to match `RawTouchMonitor.typingWindow`.
- Builds with no Swift warnings; the only remaining warnings are the environment's missing CommandLineTools search paths. Installed copy launches and logs no Auto Layout conflicts.

**Not verified:** the HUD's new width, the slide/fade, and the palm behaviour all need a physical test; screen capture is unavailable to the agent. The palm heuristics are timing-based rather than size-based, so if they over-block, `RawTouchMonitor.idleTimeout` and `typingWindow` are the two values to tune. If they under-block, the next step is contact-size filtering using the `size`/`majorAxis` fields of the contact struct, which would need logging first to calibrate a threshold.

### Session update: 2026-11-30 (caveman skills installed)

The user installed the skill bundle from `https://github.com/JuliusBrussee/caveman` with `npx skills add` and asked for it to be used from now on. It copied 22 skills into `.agents/skills/`, including `caveman`, `cavecrew`, `caveman-commit`, `caveman-compress`, `caveman-discover`, `caveman-evidence-review`, `caveman-explore`, `caveman-help`, `caveman-learn`, `caveman-manage`, `caveman-optimize`, `caveman-review`, `caveman-setup`, `caveman-stats`, `investigate-first`, `lean-build`, `megacave`, `migration`, `safe-refactor`, `surgical-patch`, `ultracave` and `verify-and-stop`. The main `caveman` skill is a terse chat voice that persists until the user says "stop caveman" or "normal mode"; it does not change code, comments, commits or documentation. `AGENTS.md` now records both this and the karpathy-guidelines requirement. The installed files were reviewed: no destructive commands or credential exfiltration were found. The `caveman-compress` scripts reference API keys only for their own summarisation feature and are not used by the app.

### Session update: 2026-11-30 (hold meters during contact, palm latch)

User reported that meters vanished while a finger still rested on the edge, and that the previous palm heuristics did not stop gestures during typing. Work followed the installed `surgical-patch`, `lean-build` and `verify-and-stop` skills: narrow fix at the layer owning the behaviour, no unrelated cleanup, focused build and launch checks only.

- **Meters now stay visible while an accepted edge contact is present.** `RawTouchMonitor` publishes edge presence through `onEdgePresence`, derived from accepted contacts only, so a rejected palm cannot hold a meter. `LevelHUD.setHeld(_:held:)` cancels the hide countdown for that side; the 1.5 s countdown plus the 0.3 s slide-and-fade starts only after every held edge is released. Disabling input releases both holds. Pointer-fallback presence is not published; this applies to the raw trackpad path.
- **Palm rejection latched to typing.** On the transition into a typing window, every contact already tracked on the device is marked unaccepted, and contact IDs seen while typing are kept in `palmContactsByDevice` until they lift. A contact can only be accepted if it appeared outside a typing window and was never seen during one. This replaces reliance on the idle timer alone, which failed because small continuous palm jitter kept refreshing `lastMove`.
- Presence callbacks are invoked synchronously from the monitor callback and hop to the main actor with `Task { @MainActor ... }` in `AppDelegate`, which keeps Swift 6 region isolation satisfied.
- Build is clean apart from the known CommandLineTools linker search-path warnings. Installed copy launches, logs `Main window shown`, and reports no Auto Layout conflicts.

**Not verified:** no physical gesture test was possible; screen capture is unavailable to the agent. The user must confirm that the meter stays up during a held swipe, that it animates away after lifting, and that typing with a palm on the edge no longer moves volume or brightness. If palm rejection now over-blocks, `RawTouchMonitor.typingWindow` is the value to shorten; if it still under-blocks, contact-size filtering is the next mechanism, which needs logging first to calibrate a threshold.

### Verified visually: 2026-11-30 screen capture

Screen Recording access was granted to the host terminal, so `screencapture -x` now works from the agent shell. Captured 75 frames at 0.4 s intervals while the user swiped and held an edge.

- The meter was visible from frame 41 to frame 73, about 13 seconds, while the finger remained on the edge. The hold behaviour is confirmed; it no longer disappears after 1.5 s during contact.
- Frame 52 shows the meter as a white 78 px rounded card. Icon, title, percentage and meter share one centred vertical axis; the track is light grey and the fill is blue. This matches the requested design.
- Frame 73 shows the card shifted outward and faded; it is gone by frame 74. The slide-and-fade dismissal is confirmed.
- The widened sidebar is readable, and the preview heading renders without the previous constraint break.

Cursor suppression during edge gestures remains an open question. Two mechanisms were presented: a modifying CoreGraphics event tap, which needs Accessibility or Input Monitoring permission, or `CGAssociateMouseAndMouseCursorPosition(false)` during contact, which needs no new permission but is deprecated and may jump the cursor on release. The user has not chosen yet.

### Session update: 2026-11-30 (held contact motion restored, cursor left alone)

Visual capture confirmed the meter stayed up while held, but the user reported that moving the finger after a pause no longer changed the level; they had to lift and re-place the finger. Cause: the 0.8 s idle rule from the previous palm attempt permanently marked a still contact as a palm. Removed `idleTimeout`, `ActiveContact.lastMove` and the movement-threshold branch. A contact now keeps emitting deltas for as long as it stays in the edge band. Palm rejection remains latched only to typing: contacts seen during a typing window are rejected until they lift.

The user asked to leave cursor behaviour unchanged, so no event tap or cursor-disassociation code was added.

Build clean; installed and launched successfully. The held-then-move behaviour still needs a physical retest.

### Session update: 2026-11-30 (top/bottom actions, sensitivity, preview, spacing)

The user asked for the remaining features, specifically keyboard backlight and media scrub, and a more spaced, better aligned window. Per the answer to the clarifying question, no event tap or cursor disassociation was added; cursor behaviour is unchanged.

- **`MediaActions.swift` added.** It posts special keys through `CGEvent` at the HID tap using `NX_KEYTYPE_ILLUMINATION_UP/DOWN`, `NX_KEYTYPE_FAST/REWIND` and `NX_KEYTYPE_NEXT/PREVIOUS`. Posting needs Accessibility; `AXIsProcessTrusted()` gates it and a new **Accessibility** sidebar button opens the privacy pane. `MediaActions.canPost` controls the button's visibility.
- **Top/bottom actions wired in `applyInput`.** Keyboard light accumulates deltas and posts illumination keys in steps of about 0.06, persisting `edgePilotKeyboard` and showing the meter with `light.max`. Media scrub posts fast-forward/rewind keys in steps of about 0.05. Next/previous track posts skip keys at a 0.12 threshold. Failures use `reportFailure`, so a missing permission is visible in the meter and log. All actions multiply incoming deltas by the new sensitivity.
- **Gesture sensitivity slider** on the Gestures page now writes `edgePilotSensitivity`; the readout updates live.
- **Preview gestures** now runs a 1.6 s simulated gesture stream against the selected edge instead of only changing the button title.
- **Window spacing increased**: content window 960 x 680, content gutters 28 to 34 pt, card gaps 14/16 to 18/20 pt, sidebar brand and nav shifted down, footer lowered. Visual check via `screencapture` shows the new layout renders with no constraint conflicts.
- `README.md` rewritten to match current behaviour, permissions and diagnostics.

**Not verified:** keyboard light and media keys need Accessibility permission, which is not granted in this environment, so their hardware effect is untested. Sensitivity, preview and spacing compile and render, but gesture-level feel still needs a physical test. `AXIsProcessTrusted()` returned false here, consistent with the visible Accessibility button.

### Session update: 2026-11-30 (continuous keyboard light, MediaRemote control)

The user reported that keyboard light only moved in 6% key-event steps and did not match the bar, and that media scrub did nothing because Accessibility was never granted.

- **`KeyboardBrightness.swift` added.** It uses the private Objective-C class `KeyboardBrightnessClient` in `CoreBrightness.framework`. `copyKeyboardBacklightIDs` finds the keyboard, `brightnessForKeyboard:` reads the true level, and `setBrightness:forKeyboard:` writes a continuous float. Auto brightness is disabled on first write and restored on app termination, because it otherwise overrides manual values. Verified in an isolated probe: read returned 0.0, `set 0.5` returned true, and after disabling auto brightness the read returned 0.5. At app launch the log now reports `Keyboard light available: true, level 0.0`.
- `applyInput` now handles `.keyboard` exactly like brightness and volume: `level = currentKeyboard - delta * sensitivity`, continuous, persisted, with a HUD. The keyboard accumulator and the 0.06 stepping are gone.
- **`MediaActions.swift` rewritten** to call `MRMediaRemoteSendCommand` from `MediaRemote.framework` instead of posting synthetic key events. Scrub sends rewind15/forward15 commands (12/13) and skip sends next/previous (4/5). A probe confirmed the symbol can be called without Accessibility. The Accessibility sidebar button and all `AXIsProcessTrusted()` checks were removed, since no synthetic key posting remains.
- README updated: no Accessibility permission needed for these actions.

**Not verified:** actual keyboard glow and media scrubbing in a playing app still need the user's hardware test. MediaRemote command support varies by now-playing app; if scrubbing does nothing in a browser, that app may not register MediaRemote commands.

### Session update: 2026-11-30 (media control fallback for browsers)

The user reported media controls still did nothing. The MediaRemote command numbers were confirmed correct with `MRMediaRemoteCopyCommandDescription` (4 NextTrack, 5 PreviousTrack, 12 Rewind15Seconds, 13 FastForward15Seconds), so the failure is the target app: browsers such as Chrome often do not register as MediaRemote command handlers.

`MediaActions` now has two paths:
- Without Accessibility, it sends MediaRemote commands as before.
- With Accessibility granted, it posts real key events: Left/Right arrows when the frontmost app is a browser (Chrome, Safari, Firefox, Brave, Opera, Edge), so YouTube seeks; `NX_KEYTYPE_FAST/REWIND` for other apps, and `NX_KEYTYPE_NEXT/PREVIOUS` for track skip. `AXIsProcessTrusted()` still returns false in this environment.

A **Media keys** sidebar button opens Accessibility settings; it is hidden once permission is granted. Failure messages in the meter now ask for Accessibility. Build clean; installed; screenshot shows the button and no constraint conflicts.

**Not verified:** the user must grant Accessibility, relaunch, and test scrubbing in a playing browser tab. MediaRemote only path remains dependent on the target app.

### Session update: 2026-11-30 (edge mapping fix, Accessibility prompt)

The user reported that the lower trackpad area drove keyboard light even though the top edge was assigned to it, and asked what media keys do.

- **Raw contact coordinates fixed.** MultitouchSupport y is bottom-origin, so `classify` had Top and Bottom reversed: small y was labelled Top. Now `y >= 1 - edgeBand` is Top and `y <= edgeBand` is Bottom, matching the pointer fallback and the physical pad. Left/right direction is unchanged.
- **Media keys explained**: they exist because browsers ignore MediaRemote commands. With Accessibility granted, EdgePilot posts Left/Right arrows in browsers and media keys in other apps. `AXIsProcessTrusted()` remains false here, so only the MediaRemote path is active, which is why scrubbing did nothing.
- The **Media keys** button now calls `AXIsProcessTrustedWithOptions` with the prompt option, so macOS should show the grant dialog directly instead of only opening System Settings. A literal option key is used because the Swift global constant is not concurrency-safe.
- Build clean; installed and launched. Physical verification of edge mapping and keyboard/media behaviour still required.

### Session update: 2026-11-30 (media targeting, permission visibility)

Media keys were reported still inactive. Launch log now records `Media keys available: false`, confirming EdgePilot itself has not been granted Accessibility; checks run from the agent shell are not a proxy for the app. `MediaActions.scrub` now sends arrow keys with `CGEvent.postToPid` to a running browser (active one preferred), so scrubbing works even when EdgePilot's window is frontmost. MediaRemote remains the no-permission fallback.

The user also reported cursor movement during edge gestures and said it is annoying, reversing an earlier instruction to leave the cursor alone. No cursor code changed yet; two options need a decision: a modifying event tap, which needs Accessibility, or `CGAssociateMouseAndMouseCursorPosition(false)` during contact, which needs no permission but can jump on release.

### Session update: 2026-11-30 (cursor suppression)

The user reversed the earlier "leave cursor as is" decision and chose a modifying event tap over cursor disassociation.

- `CursorGuard.swift` added. It installs a modifying `CGEvent.tapCreate` at `.cgSessionEventTap` with head insertion and no listen-only option, filtering mouse-moved and drag events. `suppressing` is set from the raw monitor's edge-presence callback only when raw tracking is active and pointer fallback is not, so fallback pointer events still flow. The tap is enabled when raw monitoring starts, stopped when input is disabled or the app terminates.
- Launch log now reports `Media keys available: ..., cursor guard available: ...`. Latest run: both false, confirming EdgePilot has no Accessibility grant yet. The key path and cursor guard share that permission.
- Pointer suppression cannot be verified until the user grants Accessibility and relaunches. A modifying tap that cannot be created fails quietly and is logged.

Keyboard light read 0.52 at launch in this run, confirming direct continuous control and persistence work.

### Session update: 2026-11-30 (media targets and backlight floor)

The user uses Brave and Spotify, and reported that the keyboard bar can read 0 while the hardware light stays at 10-20%.

- `MediaActions` now chooses a target app from running processes: the active non-EdgePilot app first, then Spotify/Music/iTunes/VLC, then Brave/Chrome/Safari/Firefox/Opera/Edge. Events go to that PID with `CGEvent.postToPid`, so EdgePilot being frontmost no longer blocks control. Browsers receive Left/Right arrows; media players receive fast-forward/rewind and track-skip keys. MediaRemote is the fallback when Accessibility is absent.
- Keyboard light now reads `brightnessForKeyboard:` after every write and stores that real value. The device can clamp to a nonzero floor, so the bar now matches the hardware instead of the requested value.
- Launch log still reports `Media keys available: false, cursor guard available: false`; the user has not completed the Accessibility grant. Both features stay inactive until EdgePilot is added in System Settings > Privacy & Security > Accessibility and relaunched.

### Session update: 2026-11-30 (media direction inverted)

The user reported media scrubbing ran opposite to finger motion: moving left fast-forwarded, moving right rewound. For horizontal edges `along = x`, so rightward motion makes the accumulator positive. `applyInput` had treated a negative accumulator as forward. Flipped both `.media` and `.skip` to use `accumulator > 0`, so rightward motion now moves forward and leftward rewinds.

Build succeeded. `open` returned LaunchServices error -600 once after the bundle was replaced; `open -n` launched the installed copy successfully. Launch log still reports `Media keys available: false, cursor guard available: false`, so the working media path in the user's session appears to be MediaRemote, not synthetic keys; the direction fix applies to both. Cursor suppression remains inactive until Accessibility is granted.

### Session update: 2026-11-30 (stable code signing)

The user asked whether Accessibility must be granted after every launch. It must not, but ad-hoc signing had been invalidating the grant on every rebuild because the cdhash changed. The user chose stable signing.

- Created a self-signed code-signing identity named `EdgePilot Local` (CN=EdgePilot Local, codeSigning EKU) imported into the login keychain and trusted in the user domain. `security find-identity -v -p codesigning` reports it as valid.
- `Scripts/build-app.sh` now signs with `${EDGEPILOT_SIGN_IDENTITY:-EdgePilot Local}` instead of ad-hoc. The designated requirement is now `identifier "com.edgepilot.local" and certificate root = H"ae9b..."`, which is stable across builds. `codesign --verify --deep --strict` passes.
- The private key is only in this machine's login keychain, not in the repository. A new machine needs a new identity.
- One re-grant is still required now because the signature changed. The installed app launched and logged `Media keys available: false, cursor guard available: false`; after the user adds `~/Applications/EdgePilot.app` in Privacy & Security > Accessibility and relaunches, both should be true and should stay true across future builds.

### Session update: 2026-11-30 (global shortcut replaces Enable button)

The user asked to remove the Enable button and replace it with a changeable hotkey, preferring a double Command tap and asking for a check against combinations owned by other apps.

- `Sources/EdgePilot/HotkeyManager.swift` added. It stores the shortcut in `edgePilotShortcut`, installs either a Carbon key combination or a modifier double-tap detector, and notifies the app through `onTrigger`.
- Modifier double-taps are detected by polling `CGEventSource.flagsState(.combinedSessionState)` every 30 ms. This needs no Accessibility grant. A keyDown during the hold invalidates the tap, so Command shortcuts such as Command-C do not toggle input.
- Key combinations use `RegisterEventHotKey` with `kEventHotKeyExclusive`. macOS then returns `eventHotKeyExistsErr` (-9878) when another process already owns the combination exclusively. `Shortcut.usedBySystem` also scans `com.apple.symbolichotkeys` for enabled macOS shortcuts. A rejected combination reverts to the previous shortcut and shows an alert.
- The sidebar Enable/Disable button is gone. A **Shortcut** button shows the current shortcut and opens a recorder sheet that accepts a modifier plus key, or a double-tap of one modifier. Escape cancels.
- Input still starts off; the status line reports the current shortcut.
- Observed in use: the log recorded `Shortcut changed to ⌥⌥` and then `Shortcut changed to ⌘⌘` while the recorder was used, confirming capture, registration and persistence. The modifier double-tap path itself has not been tested from the agent shell: synthesized modifier events did not update `CGEventSource.flagsState`, so a physical double-tap is still required.
- Limits: apps that use event taps instead of exclusive Carbon registration cannot be detected, and modifier double-taps cannot be conflict-checked at all.

### Session update: 2026-11-30 (input state banner)

The user asked for a small banner in the top-right corner showing whether EdgePilot input is on or off.

- `StatusBanner` added in `EdgePilotApp.swift`. It is a borderless non-activating `NSPanel` at status-bar level, ignores mouse events, joins all spaces and shows over full-screen apps. It draws a small white rounded card with a blue or grey dot and the text `EdgePilot: On` or `EdgePilot: Off`.
- Positioned inside `NSScreen.visibleFrame` with a 14 pt margin, so it clears the menu bar and screen corner.
- Shown from `toggleInput` on both transitions: enabling after the monitors start, disabling after they stop. It holds for 1.2 seconds, then fades over 0.25 seconds. A second toggle cancels the pending hide and resets opacity.
- Layout checked with a temporary launch call and a screenshot: the card renders at the top right with the dot and text aligned. The temporary call was removed; the banner now appears only on a real toggle.

### Session update: 2026-11-30 (banner styling)

The user asked for the input banner to be black, larger and lower.

- Card changed from white to near-black (`0.04` white, 0.96 alpha) with a subtle white border, and the label from dark to near-white.
- Size raised from 152×38 to 240×50, corner radius 12 to 14, text 12 to 15 pt, dot 7 to 9 px, row padding 14 to 18.
- Vertical offset increased from 14 to 60 pt below `visibleFrame.maxY`, so the banner sits lower while the right margin stays 14 pt.
- Layout checked with a temporary launch call and screenshot; the temporary call was removed before the final build.

### Session update: 2026-12-01 (keyboard light direction)

The user asked to reverse the keyboard backlight direction.

- The `.keyboard` case in `applyInput` now uses `currentKeyboard + scaled` instead of `- scaled`, so a rightward swipe along the top edge raises the keyboard light. Brightness and volume keep their existing direction.

### Session update: 2026-12-01 (media key codes, banner lifetime, cursor latch)

The user reported digits "2" and "3" appearing in a text field while scrubbing the media edge, the banner disappearing when toggling again, and the cursor still moving during edge gestures.

- Media bug: `NX_KEYTYPE_FAST`, `NX_KEYTYPE_REWIND`, `NX_KEYTYPE_NEXT` and `NX_KEYTYPE_PREVIOUS` are media-key identifiers (19, 20, 17, 18), not virtual key codes. Passing them to `CGEvent` typed key codes 19 and 20, which are "2" and "3". `MediaActions.postMediaKey` now posts proper `.systemDefined` subtype 8 media events. Browsers still receive Left/Right arrows by PID; MediaRemote remains the fallback when Accessibility is absent.
- Banner: a fade-out completion from an earlier show could call `orderOut` after a new toggle, hiding the new banner. `StatusBanner` now increments a generation token on every show and both the delayed hide and the fade completion check it. Hold time raised from 1.2 to 2.5 seconds.
- Cursor: edge presence was published only while the contact stayed inside the 5.5% edge band. Drifting inward removed the contact and released the guard mid-swipe. Accepted contacts are now latched by identifier until the finger lifts, and presence is derived from that latch. Typing still clears the latch. The guard mask also includes `otherMouseDragged`.

### Session update: 2026-12-01 (hard cursor freeze)

The user reported the cursor still moved during brightness, volume and keyboard-light gestures, while media scrub kept it still. The event tap alone was not reliable: the WindowServer can move the pointer before or while the tap is disabled under load, and the slow CoreAudio/DisplayServices calls widen that window.

- `CursorGuard` now freezes pointer association with `CGAssociateMouseAndMouseCursorPosition(0)` when an accepted edge contact appears and restores it with `(1)` when the last contact lifts. It records the pointer position at freeze time and warps back on release, so accumulated deltas cannot make the cursor jump.
- The event tap remains in place as a second layer. The pointer fallback still bypasses both, because it needs motion events.
- A 15 second watchdog on a background queue restores association if the main thread stalls. Normal quit and toggle-off call `stop()`, which unfreezes first. `start()` also re-associates on launch, so a force-killed run cannot leave the pointer frozen across restarts.
- Wired from `rawTouchMonitor.onEdgePresence`; freeze and unfreeze only run for raw contacts.

### Session update: 2026-12-01 (glassy banner, icon HUD, editable edge actions)

The user asked for a glassy blue-white banner, macOS-style symbol-only HUD cards, every edge action editable as in the Fader reel, and labels on the edges.

- `StatusBanner` now uses an `NSVisualEffectView` (`.popover`, `.behindWindow`, forced Aqua) with a blue wash over the material, a white border, navy text and the blue state dot. Size and position are unchanged at 240×50, 60 pt below the top edge.
- `LevelHUD` dropped the written title and percentage. It now shows only the SF Symbol above the vertical meter, with a narrower 66×220 card. All call sites use `show(symbol:value:side:)` and `showUnavailable(symbol:side:)`.
- Added `EdgeAction.playPause` and `MediaActions.playPause()`, which posts `NX_KEYTYPE_PLAY` and falls back to MediaRemote command 2. The gesture is rate-limited to one toggle per 0.7 seconds.
- The Edges page now lists all four edges at once under **EDGE ACTIONS**, each with an icon, edge name and action popup. The trackpad map shows labeled pills on every edge and updates live. Removed the launch-time override that forced left to brightness and right to volume, so saved assignments apply.
- Edge labels are the pills on the map plus the names in the editor. No separate on-screen overlay yet.
- Verified layout with temporary launch calls for the banner and HUD, then removed them before the final build.

### Session update: 2026-12-01 (white banner, edge-aligned HUD, corner taps)

The user asked for a white banner like the HUD cards, percentages back in the HUD with the symbol instead of a written title, corner-tap actions, and meters that follow the edge they came from.

- Banner: dropped the visual-effect material and returned to a white rounded card with a thin border, dark text and the blue state dot.
- HUD: symbol at the top (or left), percentage beside/below it, then the meter. `LevelHUD` now takes the `Edge` that fired, rebuilds as a 66×220 vertical card for left/right or a 220×66 horizontal card for top/bottom, and positions itself at the matching screen edge. Top and bottom sit at the horizontal centre. The fade slides off the same edge.
- Cursor: removed `CGAssociateMouseAndMouseCursorPosition(1)` from `CursorGuard.start()`. It could race a freeze that arrived between raw monitoring starting and the guard starting, which explains why the cursor moved again after the previous build. Recovery now runs once in `applicationDidFinishLaunching`. `applyInput` also freezes on every delta, and raw contacts are clamped to 0...1 instead of being dropped when they report just outside the edge. Freeze and unfreeze now log under the input category.
- Corners: `RawTouchMonitor` detects double-taps in the outer 16% corner regions (NW, NE, SW, SE). Corner contacts are excluded from edge classification. A tap must lift within 0.3 s with less than 3% travel; two taps within 0.45 s fire `onCornerTap`.
- Corner actions: Show Desktop (F11), Calculator, Volume (mute/unmute), Play / pause, Off. New Corners page with a trackpad map showing the four corner icons and an editable list for all four. Stored under `edgePilotCornerActions`. Defaults are NW Show Desktop, NE Calculator, SW Volume, SE Off.
- Verified the white banner, top-centre horizontal HUD with `62%`, and the Corners page with a temporary launch call and screenshot; removed the temporary calls before the final build.

### Session update: 2026-12-01 (corner names)

Renamed the four trackpad corners in the UI to Top left, Top right, Bottom left and Bottom right. The internal cases stay `northWest`, `northEast`, `southWest` and `southEast`. Stored corner actions are read from the new names first, then from the old "North west" style keys, so existing assignments survive the rename.

### Session update: 2026-12-01 (play/pause reliability, cursor drift)

Play/pause toggled on every delta while the old 0.7 s cooldown was open, so a swipe longer than 0.7 s toggled twice and the track ended where it started. Each edge now arms play/pause once per gesture (on edge presence, if 0.9 s have passed since the last toggle), fires once, and disarms. `MediaActions.postMediaKey` now posts the canonical down (`0xa00`) and up (`0xb00`) pair; the old single down event was ignored for `NX_KEYTYPE_PLAY`. `playPause()` logs which path ran.

Cursor drift came from the freeze point being captured after the pointer had already moved. `CursorGuard` now freezes synchronously on the raw contact thread before the main-queue hop, `release()` re-associates 0.18 s after the last presence so trailing motion events settle, and `unfreeze()` warps back once more on the next runloop (guarded by a generation token) in case re-association replays accumulated deltas.
