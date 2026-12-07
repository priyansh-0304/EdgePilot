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
scrub, Next / previous track, Play / pause or Off. Defaults are Left brightness,
Top keyboard light, Right volume and Bottom media scrub. Change them on the
Trackpad page; assignments apply immediately and survive restarts. A swipe
starts only after a short movement along the edge, so resting a finger or
starting a normal drag near an edge leaves the cursor free.

Input starts off. Double-tap Command to toggle it by default, or click **Change
shortcut** in the sidebar status card, or **Input shortcut** on the Settings
page, to record a different key combination or modifier double-tap. Key
combinations are registered exclusively, so macOS reports combinations already
owned by another app or by a system shortcut; modifier double-taps cannot be
conflict-checked. A banner in the top-right corner confirms the new state and
follows the active theme. The shortcut is stored and survives restarts.

A menu bar icon mirrors the input state. Its menu turns input on or off, shows
the active app profile, reopens the window and quits. Closing the window keeps
EdgePilot and its gestures running.

Double-tap a trackpad corner to run a corner action. The four corners are
separate from the edges: top left, top right, bottom left and bottom right.
Assign Show Desktop, Calculator, Open app, Mission Control, App Exposé, Lock
Screen, Screenshot, Sleep display, Mute microphone, Mute / Unmute, Play / pause
or Off directly from the Trackpad diagram. Open app shows a menu of installed
apps plus **Choose Other…**; the chosen app's name and icon replace the chip
label. Only a double-tap inside the outer corner region fires, so edge swipes
keep working. Mission Control, App Exposé and Show Desktop ask the Dock
directly; Screenshot posts the system screenshot shortcut, so it follows the
settings in the macOS Screenshot app and may copy the image to the clipboard
instead of saving a file.

The **Trackpad** page is a single centred diagram: each side and corner shows its
current action in place. Click any chip to open a short action list and pick a
new one; there is no separate editor panel. Double-tap Command to toggle input,
or use the switches below the diagram for corner taps and the typing guard.

**Appearance** on Settings switches between the two palettes: **Light** keeps
the original blue and white, while **Dark** uses a green and lime palette. The
window, sidebar, HUD and confirmation banner all follow the chosen theme.

- Screen brightness, System volume and Keyboard light show a macOS-style HUD
  with the symbol, percentage and a meter. The meter follows the edge it came
  from: left and right are vertical on their screen side, top and bottom are
  horizontal at the top and bottom centre.
- Keyboard light uses a private CoreBrightness client. The real level is read
  at launch, and changes are continuous like brightness and volume. On the top
  and bottom edges, swiping right raises it; on the left and right edges,
  swiping up raises it and swiping down lowers it.
- Media controls pick a path by target. Scrub posts arrow keys to browsers and
  sends AppleScript position changes to Music and Spotify. Next / previous
  sends Shift+N / Shift+P to the active browser (YouTube uses these for the next
  and previous video) and AppleScript next/previous to Music and Spotify.
  Play / pause sends AppleScript `playpause` to Music and Spotify and MediaRemote
  pause/toggle elsewhere. macOS asks for Automation permission on first use, one
  prompt per player. MediaRemote and media keys are fallbacks; synthetic media
  keys are ignored by current macOS. Enable Accessibility from the Permissions
  card on Settings for the browser paths and for the pointer freeze during edge
  gestures, so the cursor stays still while adjusting a level. Relaunch after
  granting. The stable signing identity keeps this grant across builds; only the
  first grant is needed on a machine. `EDGEPILOT_SIGN_IDENTITY` can override the
  identity name.
- Accessibility, Input Monitoring and Automation status and Settings links are
  on the Settings page under **Permissions**. Accessibility is used for media
  keys, keyboard shortcuts, screenshots and pointer control. Input Monitoring is
  only needed for pointer-edge fallback. Automation covers Music and Spotify
  scripts; macOS records the grant per app, so re-check it after moving the app
  or changing its signature.
- Typing guard pauses gestures briefly after a keystroke. It uses a public
  API and needs no Input Monitoring permission.
- Gesture sensitivity is adjustable on the Settings page.
- **Launch at login** is on the Settings page under Startup and is off by
  default; EdgePilot registers itself only when you turn it on.
- The boxed **Editing app** selector at the top of the Trackpad page and on Apps
  lets you choose Default or a saved app setup. Open **Apps** and choose an app
  from `/Applications` to create app-specific controls. New app controls copy
  the current edge and corner actions and sensitivity, then activate when that
  app comes to the front. Apps without a setup use the existing default settings.
  Remove app controls from **Apps**.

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
