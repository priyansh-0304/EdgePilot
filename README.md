# EdgePilot

An independent macOS edge-control prototype with original branding and code.

## Build and install

Requires macOS 13 or later and the Swift command line tools. Xcode is not needed.

```sh
bash Scripts/build-app.sh
open ~/Applications/EdgePilot.app
```

The script builds `build/EdgePilot.app`, signs it ad hoc, and installs it to
`~/Applications/EdgePilot.app`. An Xcode project is also included.

## Controls

Swipe along a physical trackpad edge to change the assigned level. Left is
forced to Screen brightness and right to System volume at launch. Top and
bottom are editable and default to Keyboard light and Media scrub.

- Screen brightness and System volume use system setters and show a meter.
- Keyboard light and media controls post special key events. They require
  Accessibility permission; use the **Accessibility** button in the sidebar
  to open the privacy pane. Each rebuild changes the ad-hoc signature, so the
  grant may need to be renewed.
- Media scrub sends fast-forward/rewind keys. Next / previous track sends
  track-skip keys.
- Typing guard pauses gestures briefly after a keystroke. It uses a public
  API and needs no Input Monitoring permission.
- Gesture sensitivity is adjustable on the Gestures page.
- Preview gestures drives the selected edge with simulated deltas.

Raw contacts come from Apple's private `MultitouchSupport` framework. A
pointer-at-screen-edge fallback is available if raw monitoring cannot start;
it needs Input Monitoring permission.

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
