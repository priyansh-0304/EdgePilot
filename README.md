# EdgePilot

An independent macOS edge-control prototype with original branding and code.

## Build and install

Requires macOS 13 or later and the Swift command line tools. Xcode is not needed.

```sh
bash Scripts/build-app.sh
open ~/Applications/EdgePilot.app
```

The script builds `build/EdgePilot.app`, signs it with the local
`EdgePilot Local` identity, and installs it to
`~/Applications/EdgePilot.app`. An Xcode project is also included.

## Controls

Swipe along a physical trackpad edge to run the action assigned to it. Every
edge is editable: Screen brightness, Keyboard light, System volume, Media
scrub, Next / previous track, Play / pause or Off. Defaults are Left brightness,
Top keyboard light, Right volume and Bottom media scrub. Change them on the
Edges page; assignments apply immediately and survive restarts.

Input starts off. Double-tap Command to toggle it by default, or click **Shortcut** in the
sidebar to record a different key combination or modifier double-tap. Key
combinations are registered exclusively, so macOS reports combinations already
owned by another app or by a system shortcut; modifier double-taps cannot be
conflict-checked. A white banner in the top-right corner confirms the new
state. The shortcut is stored and survives restarts.

Double-tap a trackpad corner to run a corner action. The four corners are
separate from the edges: top left, top right, bottom left and bottom right.
Assign Show Desktop, Calculator, Mission Control, App Exposé, Lock Screen,
Screenshot, Sleep display, Mute microphone, Volume (mute), Play / pause or Off
on the Corners page. Only a double-tap inside the outer corner region fires, so
edge swipes keep working.

- Screen brightness, System volume and Keyboard light show a macOS-style HUD
  with the symbol, percentage and a meter. The meter follows the edge it came
  from: left and right are vertical on their screen side, top and bottom are
  horizontal at the top and bottom centre.
- Keyboard light uses a private CoreBrightness client. The real level is read
  at launch, and changes are continuous like brightness and volume.
- Media scrub tries MediaRemote rewind/forward commands first. Browsers such
  as Chrome often ignore those commands, so enable Accessibility from the
  Permissions card on Gestures to use real arrow keys in browsers. Next /
  previous sends Shift+N and Shift+P to the active browser, which YouTube uses
  for the next and previous video. Music and Spotify use an AppleScript
  next/previous command instead; macOS asks for Automation permission on first
  use, one prompt per player. MediaRemote is the fallback. Play / pause
  uses MediaRemote pause and toggle commands because synthetic media keys are
  ignored by current macOS; it keeps a local guess of the playing state since
  the system state getter is gated for third-party apps. Targets Spotify, Music,
  Brave, Chrome, Safari, Firefox, Opera or Edge directly, so it works even when
  EdgePilot is frontmost. Native-player skip and scrub may be ignored by macOS.
  The same permission enables the
  pointer freeze during edge gestures, so the cursor stays still while
  adjusting a level. Relaunch after granting. The stable signing identity keeps
  this grant across builds; only the first grant is needed on a machine.
  `EDGEPILOT_SIGN_IDENTITY` can override the identity name.
- Accessibility and Input Monitoring status and Settings links are on the
  Gestures page under **Permissions**. Accessibility is used for media keys,
  keyboard shortcuts and pointer control. Input Monitoring is only needed for
  pointer-edge fallback.
- Typing guard pauses gestures briefly after a keystroke. It uses a public
  API and needs no Input Monitoring permission.
- Gesture sensitivity is adjustable on the Gestures page.
- **Launch at login** is on the Gestures page under General. The first launch
  shows a short welcome that points at the shortcut and the Accessibility step.
- Preview gestures drives the selected edge with simulated deltas.
- The boxed **Editing app** selector on Edges, Corners and Apps lets you choose
  Default or a saved app setup. Open **Apps** and choose an app from
  `/Applications` to create app-specific controls. New app controls copy the
  current edge and corner actions and sensitivity, then activate when that app
  comes to the front. Apps without a setup use the existing default settings.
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
private Dock command is unavailable.
Startup reads the live system volume and keyboard light level. Brightness has no
safe public getter, so it starts from the last value EdgePilot set, or 50% on
first run.
