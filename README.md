# EdgePilot

An independent macOS edge-control prototype with original branding and code.

![Looping EdgePilot welcome page preview](docs/assets/edgepilot-welcome.gif)

[Download the original welcome-page recording (MP4)](https://github.com/priyansh-0304/EdgePilot/releases/download/v1.0.0-beta.1/EdgePilot-Welcome.mp4).

## Build and install

Requires macOS 13 or later and the Swift command line tools. Xcode is not needed.

```sh
bash Scripts/build-app.sh
open /Applications/EdgePilot.app
```

The script assembles a temporary `build/EdgePilot.app`, signs it with the local
`EdgePilot Local` identity, and installs it to `/Applications/EdgePilot.app`.
It removes the temporary bundle after a successful install to avoid duplicate
app entries. Open `Package.swift` directly in Xcode if you want to browse the
project. Run the unit tests with `swift test`.

## Beta and notarized releases

Build a shareable Apple silicon beta zip (arm64, macOS 13+):

```sh
bash Scripts/build-beta.sh                      # -> ~/Desktop/EdgePilot-beta.zip
bash Scripts/build-beta.sh /path/to/output.zip
```

By default it is signed with the local `EdgePilot Local` identity and is not
notarized, so recipients follow the quarantine steps in `README-BETA.txt`.

With an Apple Developer Program membership and a **Developer ID Application**
certificate in the login keychain, the same script produces a hardened-runtime
build and (when a notary profile is supplied) submits it to Apple, staples the
ticket, and verifies it with Gatekeeper:

```sh
# Once: store notary credentials in the keychain.
xcrun notarytool store-credentials "edgepilot-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"

EDGEPILOT_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
EDGEPILOT_NOTARY_PROFILE="edgepilot-notary" \
bash Scripts/build-beta.sh ~/Desktop/EdgePilot-beta.zip
```

A Developer ID identity signs with `Resources/EdgePilot.entitlements` (Apple
Events for media control), `--options runtime`, and `--timestamp`.

## Controls

Swipe along a physical trackpad edge to run the action assigned to it. Every
edge is editable: Screen brightness, Keyboard light, System volume, Media
scrub, Next/Previous Window, App switcher (top and bottom edges only),
Paste Snippet, Emoji Picker, Dictation or Off.
Defaults are Left brightness, Top keyboard light, Right volume and
Bottom media scrub. Change them on the Trackpad page; assignments apply
immediately and survive restarts. A swipe starts only after a short movement
along the edge, so resting a finger or starting a normal drag near an edge
leaves the cursor free. Very slow swipes still count: movement under the
per-frame step is collected until it adds up, so a creeping finger advances the
level instead of being ignored. Edge swipes and corner double-taps are single-finger
only: a frame with two or more fingers down cancels any gesture in progress
and latches those fingers out until they lift, so multi-finger system gestures
such as Mission Control or scrolling never trigger an edge or corner action
when their outer finger crosses an edge band.

Input starts off. Double-tap Command to toggle it by default, or click **Change
shortcut** in the sidebar status card, or **Input shortcut** on the Gestures
page, to record a different key combination or modifier double-tap. The
recorder is a small themed sheet: it shows the shortcut in use and the keys you
press as live keycaps, confirms a valid combination immediately, keeps the sheet
open with a short red note when the combination is taken or needs a modifier,
resets to the default double-tap Command, and closes on Esc without changing
anything. Key combinations are registered exclusively, so macOS reports combinations already
owned by another app or by a system shortcut; modifier double-taps cannot be
conflict-checked. The shortcut is stored and survives restarts. When a
full-screen app is in front — where the menu bar icon is hidden — toggling with
the shortcut briefly shows a small "Input on" / "Input off" confirmation in the
top-right corner, so the state is visible without leaving full screen. In a
normal window the menu bar icon is enough.

A menu bar icon mirrors the input state. Its dropdown has a switch for input, a
live line naming the active app profile, shortcuts to every page, practice
mode, Open, About and Quit. Closing the window keeps EdgePilot and its gestures
running.

The sidebar is grouped: **Controls** (Trackpad, Apps), **Gestures** (Gestures,
Devices) and **Preferences** (Settings, How to Use). The **Gestures** page holds
everything about how swipes feel — sensitivity, typing guard, zones, presets —
plus an **Activation key** choice and **Haptic ticks** (a small trackpad tick per
step while sliding, including from a background app; off until you turn it on). **Settings** keeps Appearance,
Permissions and Startup.

**Activation key** has three choices: **Always**, **Hold fn**, or **Hold key**
with a modifier you pick (⌃, ⌥, ⌘ or ⇧). The chosen key gates edges *and*
corners: while it is up the app behaves exactly like input off — the cursor moves
freely, no edge changes, no corner taps, no HUD and no edge outline. Hold the key
and everything works normally; Always needs no key. The small **×** clears the
choice and returns to Always, and the choice survives restarts. Practice mode is
always key-free: it still previews every gesture with the Input switch off, and
when a key is configured a muted line under the diagram reminds you that real
swipes need it. Option and Shift are allowed but warn in the row detail, because
⌥ also selects a secondary action and ⇧ also gives quarter steps.

Brightness follows your cursor: swipe the brightness edge with the mouse on an
external monitor and that monitor dims (over DDC/CI, the same channel its own
buttons use), each display remembering its own level; the popup appears on that
screen with a sun for the built-in panel and a display glyph for an external
monitor. At 0% the built-in panel covers itself with true black, below the
panel's own ~8-nit floor, and any brightness increase removes it. The
**Devices** page lists every display with whether brightness is
supported, and every audio output with the current one marked.

Volume edges show which kind of output they are changing through the symbol —
speakers, headphones, AirPods or a display — so the compact popup needs no
device name. Choose **Switch Audio Output** as the Option-secondary on a volume
edge to step to the next output device with each swipe (or use Use/Switch on the
Devices page); plugging in headphones updates the symbol immediately. Toggling
Dark Mode (an Option-secondary) confirms with a lone moon or sun badge instead
of a percentage. The app switcher keeps its live feel; a commit macOS silently
drops — a hidden app, or one with no windows open such as Finder — now lands
reliably instead of leaving you where you started.

Double-tap a trackpad corner to run a corner action. The four corners are
separate from the edges: top left, top right, bottom left and bottom right.
Assign Show Desktop, Calculator, Open app, Mission Control, App Exposé, Lock
Screen, Screenshot, Sleep display, Mute microphone, Mute / Unmute, Previous
track, Next track, Play / pause, Tile Left, Tile Right, Maximize, Restore
Window or Off directly from the Trackpad diagram. Window tiling snaps the
frontmost window to the left or right half of its screen (or the full visible
area, or back to its saved frame) and needs Accessibility. Each corner can
also fire on a **single** tap instead of a double tap, chosen at the top of
its popover as a Single/Double segmented control under “Taps required”
(Single tap fires on one quick touch in the corner; Double tap on two quick
touches; the diagram chips show ×1/×2). Choosing the tap count restyles
the segments and updates the chip badge in place without closing the
dropdown, so an action can be picked right after; single-tap corners are easier
to trigger accidentally. Previous track and Next track must sit on opposite sides of the trackpad;
assigning one on the same side as the other moves that action to the mirrored
corner. Open app shows a menu of installed apps plus **Choose Other…**; the
chosen app's name and icon replace the chip label. Only a double-tap inside the
outer corner region fires, so edge swipes keep working. Mission Control, App
Exposé and Show Desktop ask the Dock directly; Screenshot posts the system
screenshot shortcut, so it follows the settings in the macOS Screenshot app and
may copy the image to the clipboard instead of saving a file.

The **Trackpad** page is a single centred diagram: each side and corner shows its
current action in place. Every side chip is a three-row card: an accent icon well
with the swipe action, a thin live rail, and the Option/hold action behind a
hairline with an ⌥ keycap. The rail fills like a level meter for brightness,
volume and keyboard light, including the previews you make in Practice mode.
App Switch uses a seven-pip step rail: dim at rest, lighting one pip per app
passed while a switch runs, and clearing when you lift. The system switcher
shows which app is selected, so no step count is printed. Nothing needs to be
opened to read either action.
Click any
chip to open a short action list and pick a
new one; there is no separate editor panel. Double-tap Command to toggle input,
or use the switches below the diagram for corner taps and the typing guard.
Switching pages slides and fades the new page in the direction of travel
while the sidebar selection glides between rows; Reduce Motion turns both off.

**Appearance** on Settings picks the palette. **Auto** samples the desktop
picture and builds the interface colours from it: the picture's dominant hue
tints the surfaces and its most saturated colour becomes the accent, while its
brightness chooses a light or dark base. **Light** and **Dark** stay fixed (pale
sage, or green and lime). The row under the picker describes the selected mode,
and the ⓘ next to **Theme** shows only that the Auto theme can take
5–10 seconds to apply.
The Dock icon is redrawn from the same palette, so it matches the theme; the
bundled Finder icon is the green version. Auto needs Screen Recording only when
the wallpaper lives inside another app, so EdgePilot can read a small sample of
the picture: a 64-pixel-wide downscale of the whole desktop picture, never a
continuous recording. How often it samples depends on the **Different
wallpaper in each Space?** setting right below Theme: Yes keeps the 20-second
timer (Spaces post no wallpaper-change notification); No samples only when a
cheap file check (picture URL + modification time, every 4 s, no capture)
sees the picture actually change, plus on launch, activation, or wake. A
launch or activation whose picture is unchanged reuses the stored palette
instead of capturing again, so the purple Screen Recording indicator no
longer flashes at startup. Wake is skipped when the file is unchanged. That watcher also covers this macOS simply not
delivering its distributed wallpaper-change notification (verified by
changing the picture and observing no callback). The green titlebar button zooms the window vertically,
like System Settings, rather than entering full screen.

- Screen brightness, System volume and Keyboard light show a macOS-style HUD
  with the symbol, percentage and a meter. The meter follows the edge it came
  from: left and right are vertical on their screen side, top and bottom are
  horizontal at the top and bottom centre.
- Swipe speed matters: fast flicks amplify up to 3×, and releasing mid-flick
  keeps the level moving briefly with decaying momentum (like throwing a ball
  that rolls a little after you let go). Holding Shift while
  swiping gives quarter steps; holding Option (or holding your finger still
  on a claimed edge for ~0.6 s) fires that edge’s secondary action instead.
  Light Option touches are claimed sooner, while ordinary swipe thresholds
  stay unchanged.
  Each edge has its own secondary choice in its dropdown's Secondary section
  (defaulting to the natural pairing: volume→mute, brightness→Dark Mode,
  keyboard light→toggle, media→play/pause; Snap Window Left/Right and
  Open App are chosen here too, and Open App asks you to pick the app).
  One-shot actions (window switching, Open App,
  Paste Snippet, Emoji, Dictation) fire once per touch. **App switcher**
  (top and bottom edges only) mirrors the system switcher: Command is held
  while you slide, Tab/Shift-Tab step the selection in the finger's
  direction (right = Tab, left = Shift-Tab), and lifting the finger releases
  Command, which opens the highlighted app immediately — no Enter or click
  needed. A hidden app is unhidden; an app whose last window was closed gets a
  reopen (Finder shows the home folder, EdgePilot re-shows its window).
  “Open App” and
  “Paste Snippet” choices ask you to pick an app / type the snippet when first
  assigned. All of this previews safely in Practice mode.
- Keyboard light uses a private CoreBrightness client. The real level is read
  at launch, and changes are continuous like brightness and volume. On the top
  and bottom edges, swiping right raises it; on the left and right edges,
  swiping up raises it and swiping down lowers it.
- Media controls pick a path by target. Scrub posts arrow keys to browsers and
  sends AppleScript position changes to Music and Spotify; for Music and
  Spotify the HUD then shows the track position and duration (e.g. `1:19 /
  3:50`) instead of a percentage. The corner Previous
  track and Next track actions send Shift+P / Shift+N to the active browser
  (YouTube uses these for the previous and next video) and AppleScript
  next/previous to Music and Spotify. Play / pause sends AppleScript `playpause`
  to Music and Spotify and MediaRemote pause/toggle elsewhere. macOS asks for
  Automation permission on first use, one prompt per player. MediaRemote and
  media keys are fallbacks; synthetic media keys are ignored by current macOS.
  Enable Accessibility from the Permissions card on Settings for the browser
  paths and for the pointer freeze during edge gestures, so the cursor stays
  still while adjusting a level. Relaunch after granting. The stable signing
  identity keeps this grant across builds; only the first grant is needed on a
  machine. `EDGEPILOT_SIGN_IDENTITY` can override the identity name.
- Accessibility, Input Monitoring and Automation status and Settings links are
  on the Settings page under **Permissions**. Accessibility is used for media
  keys, keyboard shortcuts, screenshots and pointer control. Input Monitoring is
  only needed for pointer-edge fallback. Automation covers Music and Spotify
  scripts; macOS records the grant per app, so re-check it after moving the app
  or changing its signature.
- Typing guard pauses gestures briefly after a keystroke. It uses a public
  API and needs no Input Monitoring permission.
- **Gesture preview** (Settings; called **Practice mode** on the Trackpad
  page) previews gestures in the HUD and status line without applying
  anything, for calibrating sensitivity and zones safely. It uses its own
  rehearsal monitoring, so the Input switch can stay off. On the Trackpad page
  it also draws live finger dots on the diagram while you touch, so edge bands
  and corner zones can be judged precisely.
- **How to Use** (its own sidebar page) is a plain-language guide to
  turning gestures on/off, the activation key (Always, fn or a chosen
  modifier), edge swipes and their speed/Shift/Option/hold
  variations, corner single/double taps, Practice mode, and where presets,
  app gestures and Auto sampling are configured. The window width is locked
  at the default 980 pt — no horizontal resizing, and opening pages never
  stretches it; vertical resizing stays free.
- **Invert edges** (Settings) has one row per edge with its own switch and
  Normal/Inverted caption. **Action sensitivity** (Settings) picks an edge
  from a dropdown that names its assigned action (e.g. “Left edge ·
  Brightness”) and scales that edge from 25–200% on top of the global swipe
  sensitivity, so e.g. brightness on the left can be finer than volume on the
  right.
- **Auto-off timer** (Settings) turns input off after 5–60 minutes without a
  gesture; any applied gesture resets the clock.
- **Presets** (Settings) are all editable: Default, Media, Presentation and up
  to six custom schemes. The status row under the diagram reads
  **Preset: \<current\> · Practice mode · App controls: \<loaded app\>**. The
  Preset button there is select-only: its themed popover (the three built-ins
  plus customs) applies the chosen scheme immediately, with no editing or
  creation there; the name shows the matching preset, or “Custom” after
  manual edge tweaks. In Settings, clicking a preset opens it on the Trackpad page with a
  small **Save preset / Cancel** bar — adjust edges and sensitivity, then Save
  writes the scheme and applies it to the slot being edited, while Cancel
  restores what was there before. **+** (Settings only) names a new preset
  first and opens the same editor seeded from the current settings; cancelling
  a new preset discards it entirely so it never appears in the list. Presets
  store edges and sensitivity; corner actions are not part of a preset.
- **Trackpad zones** (Settings) sliders set the edge-band width, corner
  double-tap target size, and the movement needed before an edge swipe counts.
- Gesture sensitivity is adjustable on the Settings page.
- **Launch at login** is on the Settings page under Startup and is off by
  default; EdgePilot registers itself only when you turn it on. **Start with
  input on**, directly below it, enables input automatically at launch.
- **Export… / Import…** (Settings → Startup) saves all assignments, profiles,
  shortcut, theme, and preferences to a JSON file and restores them later.
- App controls are created and edited from the **Apps** page: choose an app
  from `/Applications` (or pick a saved one in its Editing-app selector) and
  you land on the Trackpad page (seeded from the current settings) with a
  **Save controls / Cancel** bar — controls are only stored on Save, and
  Cancel discards them (creating nothing for a new app). The Trackpad page
  itself has only a select-only app button beside Practice mode/Presets (it
  shows the loaded app’s name): choosing there loads that app’s controls
  immediately, with no editing session and no creation.
  Saved app controls activate when that app comes to the front. If such an
  app is also in **Gestures disabled in**, its name carries an orange
  exclamation mark (also “— gestures disabled” in the selector menu): the
  controls are stored but cannot run while that app is in front. Apps without
  a setup use the existing default settings.
  Remove app controls from **Apps**. The **Gestures disabled in** section on
  the same page lists apps where all gestures are suspended while they are in
  front (monitoring stops and resumes automatically when you leave).

Raw contacts come from Apple's private `MultitouchSupport` framework. A
pointer-at-screen-edge fallback is available if raw monitoring cannot start;
it needs Input Monitoring permission. Keyboard light also uses a private
framework and may break on future macOS releases.

## Diagnostics

```sh
/usr/bin/log show --last 5m --info \
  --predicate 'subsystem == "com.priyansh.edgepilot"' --style compact
```

## Limits

Private frameworks and fixed contact offsets may break on future macOS
releases. Keyboard light and media behaviour depends on the connected
hardware and the frontmost app. Show Desktop asks the Dock to toggle desktop
reveal, then falls back to the configured macOS Show Desktop shortcut when the
private Dock command is unavailable. Screenshot needs Accessibility; without it
EdgePilot reports the missing permission rather than saving an empty image.
Startup reads the live system volume and keyboard light level. Brightness has no
safe public getter, so it starts from the last value EdgePilot set, or 50% on
first run.
