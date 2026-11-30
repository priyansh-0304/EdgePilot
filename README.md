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
Assign Show Desktop, Calculator, Volume (mute), Play / pause or Off on the
Corners page. Only a double-tap inside the outer corner region fires, so edge
swipes keep working.

- Screen brightness, System volume and Keyboard light show a macOS-style HUD
  with the symbol, percentage and a meter. The meter follows the edge it came
  from: left and right are vertical on their screen side, top and bottom are
  horizontal at the top and bottom centre.
- Keyboard light uses a private CoreBrightness client. The real level is read
  at launch, and changes are continuous like brightness and volume.
- Media scrub tries MediaRemote rewind/forward commands first. Browsers such
  as Chrome often ignore those commands, so the **Media keys** button grants
  Accessibility and switches to real arrow keys in browsers, media keys in
  other apps. Next / previous and Play / pause use the same path. Targets
  Spotify, Music, Brave, Chrome, Safari, Firefox, Opera or Edge directly, so it
  works even when EdgePilot is frontmost. The same permission enables the
  pointer freeze during edge gestures, so the cursor stays still while
  adjusting a level. Relaunch after granting. The stable signing identity keeps
  this grant across builds; only the first grant is needed on a machine.
  `EDGEPILOT_SIGN_IDENTITY` can override the identity name.
- Typing guard pauses gestures briefly after a keystroke. It uses a public
  API and needs no Input Monitoring permission.
- Gesture sensitivity is adjustable on the Gestures page.
- Preview gestures drives the selected edge with simulated deltas.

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
hardware and the frontmost app. Profiles are a visual prototype. Show Desktop
uses the F11 system shortcut, so a custom Show Desktop key may not trigger.
Startup uses the last values EdgePilot set, or 50% on first run; it does not
read the live system level.
