# EdgePilot

An independent macOS edge-control prototype with original branding and code.

## Build and install

Requires macOS 13 or later and the Swift command line tools. Xcode is not needed.

```sh
bash Scripts/build-app.sh
open /Applications/EdgePilot.app
```

The script assembles a temporary `build/EdgePilot.app`, signs it with the local
`EdgePilot Local` identity, and installs it to `/Applications/EdgePilot.app`.
It removes the temporary bundle after a successful install to avoid duplicate
app entries. An Xcode project is also included.

## Controls

Swipe along a physical trackpad edge to run the action assigned to it. Every
edge is editable: Screen brightness, Keyboard light, System volume, Media
scrub, Snap Window Left/Right, Next/Previous Window, Open app, Paste Snippet,
Emoji Picker, Dictation or Off. Defaults are Left brightness, Top keyboard light, Right volume and
Bottom media scrub. Change them on the Trackpad page; assignments apply
immediately and survive restarts. A swipe starts only after a short movement
along the edge, so resting a finger or starting a normal drag near an edge
leaves the cursor free. Edge swipes and corner double-taps are single-finger
only: a frame with two or more fingers down cancels any gesture in progress
and latches those fingers out until they lift, so multi-finger system gestures
such as Mission Control or scrolling never trigger an edge or corner action
when their outer finger crosses an edge band.

Input starts off. Double-tap Command to toggle it by default, or click **Change
shortcut** in the sidebar status card, or **Input shortcut** on the Settings
page, to record a different key combination or modifier double-tap. Key
combinations are registered exclusively, so macOS reports combinations already
owned by another app or by a system shortcut; modifier double-taps cannot be
conflict-checked. The shortcut is stored and survives restarts. When a
full-screen app is in front — where the menu bar icon is hidden — toggling with
the shortcut briefly shows a small "Input on" / "Input off" confirmation in the
top-right corner, so the state is visible without leaving full screen. In a
normal window the menu bar icon is enough.

A menu bar icon mirrors the input state. Its menu turns input on or off, shows
the active app profile, reopens the window and quits. Closing the window keeps
EdgePilot and its gestures running.

Double-tap a trackpad corner to run a corner action. The four corners are
separate from the edges: top left, top right, bottom left and bottom right.
Assign Show Desktop, Calculator, Open app, Mission Control, App Exposé, Lock
Screen, Screenshot, Sleep display, Mute microphone, Mute / Unmute, Previous
track, Next track, Play / pause, Tile Left, Tile Right, Maximize, Restore
Window or Off directly from the Trackpad diagram. Window tiling snaps the
frontmost window to the left or right half of its screen (or the full visible
area, or back to its saved frame) and needs Accessibility. Each corner can
also fire on a **single** tap instead of a double tap, chosen at the top of
its popover under “Taps required” (Single tap fires on one quick touch in
the corner; Double tap on two quick touches); single-tap corners are easier
to trigger accidentally. Previous track and Next track must sit on opposite sides of the trackpad;
assigning one on the same side as the other moves that action to the mirrored
corner. Open app shows a menu of installed apps plus **Choose Other…**; the
chosen app's name and icon replace the chip label. Only a double-tap inside the
outer corner region fires, so edge swipes keep working. Mission Control, App
Exposé and Show Desktop ask the Dock directly; Screenshot posts the system
screenshot shortcut, so it follows the settings in the macOS Screenshot app and
may copy the image to the clipboard instead of saving a file.

The **Trackpad** page is a single centred diagram: each side and corner shows its
current action in place. Click any chip to open a short action list and pick a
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
sees the picture actually change, plus on launch, activation, or wake.
Activation always re-samples in this mode (the file URL cannot identify
which Space’s picture is showing, so a gated check could keep a stale
palette from another Space); wake is skipped when the file is unchanged. That watcher also covers this macOS simply not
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
  on a claimed edge for ~1 s) fires that edge’s secondary action instead.
  Each edge has its own secondary choice in its dropdown's Secondary section
  (defaulting to the natural pairing: volume→mute, brightness→Dark Mode,
  keyboard light→toggle, media→play/pause). One-shot actions (snapping, window switching, Open app,
  Paste Snippet, Emoji, Dictation) fire once per touch. “Open app” and
  “Paste Snippet” edges ask you to pick an app / type the snippet when first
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
  --predicate 'subsystem == "com.edgepilot.local"' --style compact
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
