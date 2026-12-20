EdgePilot — beta test build
============================

Thanks for trying EdgePilot! It's a macOS trackpad app: swipe along the
edges of your trackpad to change brightness, volume, keyboard light, scrub
media, switch apps/windows, and more. Everything is editable in the app.

This is an unsigned (locally signed, not notarized) beta build, so macOS
will block it on first launch. That's expected — do the steps below once.

INSTALL
-------
1. Unzip EdgePilot-beta.zip.
2. Drag EdgePilot.app into your Applications folder.
3. Open Terminal and run ONE of these:
     xattr -dr com.apple.quarantine /Applications/EdgePilot.app
   (or: right-click EdgePilot.app -> Open, and if macOS still refuses,
    go to System Settings -> Privacy & Security -> "Open Anyway".)
4. Launch EdgePilot. It lives in the menu bar (top-right icons) — look for
   the small split-window icon. Click it to open the dropdown menu.

PERMISSIONS (the app asks for these; both are needed for edge gestures)
------------------------------------------------------------------------
- Accessibility: System Settings -> Privacy & Security -> Accessibility
  -> enable EdgePilot.
- Screen Recording: System Settings -> Privacy & Security -> Screen
  Recording -> enable EdgePilot. (Used only to sample your wallpaper
  colours for the theme.)
If gestures don't respond, it's almost always one of these not enabled.

TRY IT
------
- First launch shows a short welcome demo. Gestures stay off until you
  turn them on: use the Input switch in the sidebar, the switch in the
  menu-bar dropdown, or double-tap Command.
- Swipe slowly along the left edge (brightness), top edge (keyboard
  light), right edge (volume) or bottom edge (media scrub). Start the
  swipe a little way in from the corner so your normal cursor use near
  the edge isn't hijacked.
- Click the menu-bar icon for the full dropdown: Trackpad/Apps/Gestures/
  Devices/Settings pages, practice mode, and the input on/off switch.
- Hide from Dock (Settings -> Startup) keeps EdgePilot in the menu bar
  only: the Dock tile and the EdgePilot app menu are hidden while it is on;
  the menu-bar icon and window still work normally.
- To try actions without changing anything: turn on Gesture preview
  (Gestures page) to see live touches — the pointer freezes only while
  an edge or corner action is engaged — or Practice mode (Trackpad
  page) for a dedicated rehearsal where the pointer stays parked;
  press Esc there to exit and free it.

KNOWN QUIRKS (beta — please report anything else you notice)
-------------------------------------------------------------
- In full-screen apps with menu-bar auto-hide on, the menu bar slides
  away while the dropdown is open and the panel floats over content.
  Turning auto-hide off (System Settings -> Control Center) avoids it.
- Entering Mission Control from a full-screen app, the EdgePilot window
  may jump into its slot instead of gliding like other windows.
- If the EdgePilot window is assigned to multiple Desktops (Spaces),
  its Mission Control thumbnail may jump during the first frames.
  Leaving it on a single Desktop avoids this.
- If your wallpaper changes while Mission Control is open, EdgePilot
  picks up the new colours the moment you leave Mission Control.
- Theme colours come from your wallpaper per Space; they update a beat
  after switching Spaces.

SENDING FEEDBACK
----------------
Note what you did, what happened, and what you expected. If it crashed or
misbehaved, also run this in Terminal and include the output:

  /usr/bin/log show --last 10m --info --predicate 'subsystem == "com.edgepilot.local"' --style compact

UNINSTALL
---------
Quit EdgePilot (menu-bar icon -> Quit EdgePilot), delete the app, then:
  defaults delete com.edgepilot.local
  tccutil reset Accessibility com.edgepilot.local
  tccutil reset ScreenCapture com.edgepilot.local

Requires a Mac with Apple silicon or Intel, macOS 13 or later.
