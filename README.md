# EdgePilot

An independent macOS edge-control prototype with original branding and code.

## Build and launch

Requires macOS 13 or later and the Swift command line tools.

```sh
bash Scripts/build-app.sh
open build/EdgePilot.app
```

To run the app from a macOS application target, install Xcode and open `EdgePilot.xcodeproj`. Select the `EdgePilot` scheme and press Run. This environment currently has only the Command Line Tools, so the Swift package build works but launching its hand-built `.app` bundle has not been verified here.

## Working now

- Configure and persist a separate action for each trackpad edge.
- Enable raw trackpad contact monitoring through the macOS `MultitouchSupport` private framework.
- Swipe along an edge to adjust the default output volume or built-in display brightness.
- Fall back to global pointer-at-screen-edge input if raw trackpad monitoring cannot start.

For a basic hardware check, assign System volume to an edge, click Enable, and swipe along that physical trackpad edge. The right edge is assigned to volume by default; the left edge is assigned to display brightness.

## Limits

Raw contacts use an undocumented Apple framework and may break on future macOS releases. The pointer fallback needs Input Monitoring permission. The edge assignment UI currently performs volume and display-brightness actions; keyboard illumination and media actions are labeled but not connected. Gesture tuning, corner taps, profile switching, and the preview slider are still prototypes. This is an independent implementation and does not include Fader code or assets.
