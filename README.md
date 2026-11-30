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

Swipe along a physical trackpad edge to change the assigned level. Left is
forced to Screen brightness and right to System volume at launch. Top and
bottom are editable and default to Keyboard light and Media scrub.

Input starts off. Double-tap Command to toggle it by default, or click **Shortcut** in the
sidebar to record a different key combination or modifier double-tap. Key
combinations are registered exclusively, so macOS reports combinations already
owned by another app or by a system shortcut; modifier double-taps cannot be
conflict-checked. A small banner in the top-right corner confirms the new
state. The shortcut is stored and survives restarts.

- Screen brightness and System volume use system setters and show a meter.
- Keyboard light uses a private CoreBrightness client. The real level is read
  at launch, and changes are continuous like brightness and volume.
- Media scrub tries MediaRemote rewind/forward commands first. Browsers such
  as Chrome often ignore those commands, so the **Media keys** button grants
  Accessibility and switches to real arrow keys in browsers, media keys in
  other apps. Targets Spotify, Music, Brave, Chrome, Safari, Firefox, Opera or
  Edge directly, so it works even when EdgePilot is frontmost. The same
  permission enables pointer-event suppression during
  edge gestures, so the cursor stays still while adjusting a level. Relaunch
  after granting. The stable signing identity keeps this grant across builds;
  only the first grant is needed on a machine. `EDGEPILOT_SIGN_IDENTITY` can
  override the identity name.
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
hardware and the frontmost app. Corner taps and profiles are visual prototypes.
Startup uses the last values EdgePilot set, or 50% on first run; it does not
read the live system level.
