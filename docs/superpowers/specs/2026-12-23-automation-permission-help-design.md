# Automation Permission Help

## Intent

Help users grant EdgePilot Apple Events access to Music or Spotify. macOS does
not provide a manual “add app” control in Privacy & Security → Automation:
EdgePilot appears after it requests access to a target app.

## Design

Replace the Settings page's misleading **Open Settings** action with
**How to enable**. It opens an in-app explanation that tells users to open
Music or Spotify, make it the active app, then use an EdgePilot media gesture
and approve the macOS permission prompt. Explain that permission is granted
per target app.

## Approaches

- Keep opening the Automation pane: rejected because users cannot add
  EdgePilot there before its first Apple Event request.
- Proactively request permission from the button: rejected for this small fix;
  it would need target-app selection/launch behavior and could prompt
  unexpectedly.
- Explain the macOS flow in-app: selected because it accurately describes the
  existing permission trigger without changing media-control behavior.

## Constraints and non-goals

Keep the existing Apple Event request path unchanged. Do not alter TCC
permissions or attempt to add entries to System Settings programmatically.
