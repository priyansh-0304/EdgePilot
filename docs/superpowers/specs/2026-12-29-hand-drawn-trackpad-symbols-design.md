# Hand-drawn trackpad symbols and continuous Undo / Redo — design

Date: 2026-12-29
Branch: `fix/hidden-space-theme`
Reference: screen recording of ZincWolf Trackpad (`~/Desktop/Screen Recording 2026-12-29 at 1.58.40 PM.mov`)

## Intent

Add a second kind of trackpad gesture to EdgePilot: while holding the activation key, draw a
symbol in the middle of the trackpad and EdgePilot recognizes it and runs an assigned action.
The symbol is taught once by drawing it three times, then triggered by drawing it once. This
matches the workflow shown in the reference recording, but uses EdgePilot's own activation key,
actions, storage, HUDs and visual language.

Also fix the new Undo / Redo top/bottom edge action so a person can undo and redo repeatedly in
one continuous touch by reversing swipe direction without lifting the finger.

## Goals

- Hold the activation key, draw a single-stroke symbol in the trackpad interior, run its assigned
  action once.
- Teach a symbol by drawing it three times, validate that the three drawings are consistent and
  different from existing symbols, name it, choose an action, and save it locally.
- Offer every one-shot EdgePilot action in the symbol action picker, plus the new actions the
  recording needs (Type Text and Open Search) and one-shot equivalents of continuous controls
  (10% volume/brightness/keyboard steps, previous-app switch).
- Management on its own **Symbols** sidebar page: preview strokes, name, action, Retrain, Delete.
- Orientation-sensitive recognition that keeps `Z` and `N` distinct and refuses to guess when a
  drawing is too close to two symbols or matches none.
- Undo / Redo: one continuous touch fires Undo (right-to-left) or Redo (left-to-right) on the
  first directional movement; reversing direction past a small movement threshold fires the
  opposite action once; continuing in the same direction never repeats; lifting resets.

## Non-goals / anti-goals

- No multi-stroke symbols (each symbol is one continuous finger stroke; lifting finishes it).
- No machine-learning model, no bundled sketch dataset, no network access.
- No replacement for edge/corner gestures: an edge- or corner-started touch always follows the
  existing edge/corner path.
- No real symbol gestures while the activation key is `Always` (symbols are middle-of-trackpad
  drawings and need a held key, like single-tap corners) and no symbols on the lock screen.
  Practice-mode previews stay key-free (see Practice mode below).
- Do not change existing edge/corner actions, presets, app profiles, wallpaper/theme behavior,
  or emoji/dictation behavior.
- Do not reintroduce `DisplayServicesGetBrightness` at startup.
- Undo / Redo does not repeat from continued travel in the same direction (user chose
  direction-reversal-only over distance repeats).

## Constraints and existing hooks

- Swift command-line target, macOS 13+, no third-party dependencies. Tests via `swift test`.
- `RawTouchMonitor` owns the MultitouchSupport contact stream, activation gate, typing/palm
  latching, edge/corner classification, and cursor suppression hooks.
- Activation key modes live in `ActivationGate`: `always`, `fn`, `modifier`. The monitor already
  drops gated contacts before anything claims them. Single-tap corners already show the
  "set an activation key" pattern through `CornerTapPolicy`; symbols follow the same policy
  idea: available only when activation mode is not `always`.
- Existing HUD primitives: `LevelHUD.showConfirmation(symbol:valueText:position:)` for a compact
  confirmation pill, `show`/`showSymbol`/`showUnavailable` for meters/toggles/failures, plus
  `InputHUD` and the practice `ContactOverlayView`. HUD panels are non-activating, ignore mouse
  events, join all Spaces and sit at `.statusBar`.
- Persistence uses `UserDefaults.standard` (`edgePilot*` keys), Codable JSON for structured
  data, and `SettingsArchive` for export/import. Archive decoding must stay backward compatible
  (new fields optional).
- Sidebar/pages are built in code with `clearContent`, `card`, `eyebrow`, `label`, `symbol`,
  `pillButton`, `addSettingsRow`, `presentPopover`, `popoverRow`, `promptThemedText`, and the
  `navigate`/`openPage` dispatcher. Sidebar order is used for the slide direction; add Symbols
  to `pageOrder`, `showPageFromMenu`/status tiles where appropriate, and `refreshForActiveProfile`
  dispatch (Symbols content is global and does not change per app).

## Approaches considered (user picked A)

- **A — On-device template matching (chosen).** Store the user's three training strokes per
  symbol. Normalize translation/scale, stay orientation-sensitive, compare a new stroke to each
  template with a small tilt tolerance and ambiguity rejection. Works for any personal symbol,
  instant 3-sample training, offline, tiny footprint.
- **B — Built-in shape rules.** Recognize fixed shapes (circle, square, line) geometrically.
  Rejected: cannot learn arbitrary personal symbols.
- **C — Machine-learning sketch recognition (Core ML/QuickDraw).** Needs a trained model and
  hundreds of examples per class; fixed vocabulary; cannot learn a custom symbol from three
  examples; adds size and a second recognition path. Explained to the user; not chosen.

## Part 1 — Continuous Undo / Redo reversal

### Behavior

On a top or bottom edge assigned `Undo / Redo`:

1. First accepted along-edge movement maps to `Undo` (right-to-left) or `Redo` (left-to-right),
   honoring the edge's existing Invert setting (inverted edges flip the direction). It fires
   once, with the existing confirmation pill, status text, haptic and Accessibility failure
   handling.
2. State remembers the direction already fired. Further deltas in that same direction do nothing.
3. Opposite-direction deltas accumulate as raw along-edge travel (unscaled trackpad fraction).
   When the accumulated opposite travel reaches `reversalTravel = 0.015` (1.5% of the trackpad),
   the opposite command fires once and becomes the active direction; the accumulator resets.
4. If the finger returns to the active direction before reaching the threshold, the opposite
   accumulator resets and nothing fires.
5. Finger lift, activation-key release / gate close, and cancellation reset the state. Lifting
   still never starts momentum for a discrete action and momentum deltas are ignored.

### Implementation shape

- Add a pure value type (for example `UndoRedoGestureTracker` in `Models.swift`, near
  `UndoRedoCommand`) with `mutating func reset()` and
  `mutating func consume(rawDelta: Double, inverted: Bool) -> UndoRedoCommand?`.
  It returns a command only when a new direction should fire. Direction mapping remains
  `UndoRedoCommand.command(forSwipeDelta:)` semantics.
- Keep `discreteFiredEdges` for the other discrete actions. In `applyInput`, route `.undoRedo`
  to the tracker instead of the one-shot latch. Reset the edge's tracker wherever
  `discreteFiredEdges` is cleared (lift, `releaseGatedGesture`, activation reset). Practice mode
  uses the same tracker and calls `previewInput`, never posting keys.
- Synthetic Cmd+Z / Shift+Cmd+Z key posts must suppress the typing guard for the active touch
  using the existing `rawTouchMonitor.suppressTypingUntil` window (same mechanism the app
  switcher uses), and `applyInput` must honor that window. Otherwise the posted shortcut looks
  like human typing, causes `RawTouchMonitor` to latch the finger as a palm, and drops the
  reversal deltas that follow in the same touch.
- Accessibility failure: report through the existing unavailable HUD/status with the Undo or
  Redo symbol, exactly as today; failed attempts do not latch a direction.

### Tests

- Tracker unit tests: first delta fires Undo/Redo; same direction ignored; sub-threshold opposite
  ignored; threshold crossing fires opposite once; same direction then ignored; second reversal
  fires first command; returning before threshold clears accumulation; reset restarts; inverted
  edge flips mapping; momentum/non-directional input ignored.
- Existing Undo/Redo availability, direction and discrete-action tests continue to pass.

## Part 2 — Hand-drawn symbols

### Data model and storage

New Codable types (in a new `Symbols.swift` or equivalent):

- `SymbolPoint { x: Double, y: Double }` — normalized trackpad coordinates, 0...1 with x right
  and y up (same as `RawTouchMonitor` contact coordinates).
- `SymbolStroke { points: [SymbolPoint] }` — raw captured stroke, simplified for storage.
- `SavedSymbol { id: UUID, name: String, action: SymbolActionKind, actionText: String?,
  actionAppPath: String?, samples: [SymbolStroke] }` — exactly three samples per saved symbol.
- `SymbolActionKind: String, Codable, CaseIterable` — flat enum for persistence/UI; payloads
  (`actionText`, `actionAppPath`) live on `SavedSymbol` so Codable stays simple.

Persistence:

- `edgePilotSymbols` holds the JSON-encoded `[SavedSymbol]` array (global, not per app profile).
- Store limits: 12 symbols maximum (`SymbolsStore.maximumCount`); Add is disabled at the cap
  with an explanatory note. Symbols survive restart, Retrain replaces samples in place, Delete
  removes immediately after a confirmation? (Delete may be immediate with the row disappearing;
  no need for a modal unless implementation prefers `confirmThemed`.)
- `SettingsArchive` gains `var symbols: [SavedSymbol]?`. Export includes them; import replaces
  the store when present and leaves it empty when absent (older archives still decode). Symbols
  are local only; no network.

### Action kinds

The picker is one unified list grouped by heading (Text & search, Editing, Windows & apps, Media,
System, Controls) using existing `popoverRow`/themed dialog patterns. It covers every existing
discrete EdgePilot action plus the new ones:

- **Text & search:** `Type Text…` (prompt for text at configuration time; same clipboard-safe
  paste path as Paste Snippet), `Open Search` (post ⌘Space, keyCode 49, so Spotlight/Raycast or
  whatever the user configured opens).
- **Editing:** `Undo`, `Redo` (separate actions).
- **Windows & apps:** `Next Window` (⌘`), `Previous Window` (⇧⌘`), `Switch to Previous App`
  (one-shot ⌘Tab), `Open App…` (choose app path), `Show Desktop`, `Mission Control`, `App Exposé`,
  `Snap Window Left`, `Snap Window Right`, `Maximize`, `Restore Window`.
  (`Snap Window Left/Right` and corner `Tile Left/Right` are the same `WindowTiler` targets; the
  symbol picker shows one canonical pair, not duplicates.)
- **Media:** `Play / Pause`, `Next Track`, `Previous Track`.
- **System:** `Dark Mode`, `Lock Screen`, `Screenshot`, `Sleep Display`, `Mute Microphone`,
  `Mission Control/App Exposé/Show Desktop` as above, `Emoji Picker`, `Dictation`, `Switch
  Audio Output`, `Mute / Unmute`, `Keyboard Light On/Off`.
- **Controls (10% steps):** `Volume Up`, `Volume Down`, `Brightness Up`, `Brightness Down`,
  `Keyboard Light Up`, `Keyboard Light Down`.
  - Steps adjust by exactly 10% (`SymbolStep.step = 0.10`) clamped to 0...1.
  - Volume uses live `SystemActions.currentVolume()` / mute-aware writes, snaps below 1% to 0
    like edge volume, persists `edgePilotVolume`, clears hardware mute on audible steps, and
    shows the volume HUD/percent.
  - Brightness targets the display under the cursor, uses the same hardware mapping, persists
    per-display level and `currentBrightness`, and engages/dismisses the 0% blackout at the
    same <1% threshold as brightness swipes.
  - Keyboard light writes with fade speed 0, respects hardware readback/retry, persists
    `edgePilotKeyboard`, and reports unavailable if the device refuses the write.
- Existing live/continuous edge behavior (`App switcher` live session, `Media scrub`, direct
  edge brightness/volume/keyboard swipes) is not offered as a symbol action; the step and
  one-shot equivalents above are.
- `Type Text…` / Paste Snippet behavior: save the current pasteboard contents (string/items),
  write the configured text, post ⌘V (keyCode 9, Command), restore the previous clipboard after
  0.25 s. If Accessibility is missing, restore immediately and show the same failure HUD/status
  style as existing snippets.
- Unavailable/failed actions (Accessibility, missing app, no audio control, unsupported
  external display) use the existing failure HUD/status wording style, anchored to the bottom
  HUD position (symbols have no edge); no action pretends to succeed. `Open App…` validates
  file existence as `openEdgeApplication` does.
- **Practice mode:** saved symbols can be rehearsed without the activation key (including in
  `Always` mode, matching how practice edges/corners stay key-free), with the same live stroke
  overlay and confirmation pill/status prefixed "Practice". Symbol actions never touch hardware,
  clipboard, apps or post keys in practice mode. Training capture is the exception: it always
  requires a held activation key and is unavailable under `Always` (see below). This was settled
  from the project's existing practice convention rather than by asking the user; flag it during
  review if different practice behavior is wanted.
- Symbols never execute on the lock screen, and any in-progress stroke is cancelled on lock.

### Capture, recognition and training

**Normal capture path (`RawTouchMonitor`):**

- Monitor gains a "symbols armed" flag controlled by the app. For real use it is true when saved
  symbols exist, input is on, activation gate is not `always`, screen is not locked, not
  suspended by app blacklist, and not in the typing guard. In practice mode it is true whenever
  saved symbols exist (the practice monitor already bypasses the activation gate, matching how
  practice edges/corners work even under `Always`), with all side effects suppressed. Training
  capture is its own armed mode routed to the training draft (see below). The monitor also gains
  callbacks:
  live stroke update, stroke finished (with full raw points), and stroke cancelled/ended, plus a
  stroke-presence callback for cursor freezing; all dispatched to the main queue like existing
  callbacks.
- A single finger contact that starts **outside** the edge bands and corner zones (using the same
  `classify` / `classifyCorner` geometry) becomes a stroke candidate when symbols are armed.
  Edge/corner-started contacts keep the existing edge/corner behavior. A stroke candidate stays a
  stroke even if it later crosses an edge band; it never turns into an edge/corner gesture.
- The stroke becomes claimed once it travels a small claim threshold (so a resting tap does not
  freeze the cursor); while claimed, the cursor is frozen through the existing cursor guard
  path, and the window shows the live stroke overlay. A short/small stroke below the minimum path
  length is discarded on lift without recognition.
- Second finger, typing-guard hit, activation-key release/gate close, screen lock, or monitor
  stop cancels the stroke immediately, unfreezes the cursor, hides the live overlay, and fires
  nothing. Lifting a completed stroke sends the finished stroke to the app.
- Existing palm/typing latching, multi-touch latching, and edge classification are unchanged.
- Training capture reuses the same stroke path: when the Symbols page arms capture, strokes are
  routed to the training draft instead of recognition/execution. If input is off, start the raw
  monitor temporarily for the capture; stop it again when capture ends if input is still off
  (resuming practice monitoring if practice mode is still on). Training capture requires the
  activation key held even while practice mode is on — it is configuration, not rehearsal —
  and is unavailable under `Always`, where the Symbols page shows the "Set an activation key to
  use symbols" note and disables Add/Retrain/training capture, same pattern as `CornerTapPolicy`.
  Capture takes precedence over practice previews while armed; leaving the page or Esc cancels
  it and restores the previous monitoring/practice state.

**Recognition algorithm:**

- Points are filtered with a minimum spacing (drop jitter) and resampled by arc length to
  `N = 64` equidistant points. Reject strokes with fewer than 8 points, path length below 0.08
  normalized trackpad units, or degenerate extent.
- Normalize each resampled stroke: translate to its bounding-box center (or centroid; pick one
  and keep it consistent), then uniformly scale by its larger bounding-box dimension so
  position and size do not matter while aspect ratio and orientation do.
- Compare two normalized strokes by average Euclidean distance between corresponding
  arc-length fractions, minimized over small query rotations of −15°, −10°, −5°, 0°, +5°, +10°,
  +15° (tilt tolerance only; full rotation is not allowed). Direction/start-to-end order remains
  part of the comparison. No reflection.
- **Closed-stroke start tolerance (user request):** a stroke is treated as closed when its
  normalized start and end points are close (endpoint gap below a constant, initially 0.22 of
  the normalized shape size, tuned in tests). When both the query and the template are closed,
  the start point may differ: evaluate all cyclic point shifts of the resampled sequence (N
  shifts) together with the tilt rotations and keep the minimum distance. Direction is still
  preserved (no reversed/reflected alignment), so a triangle drawn clockwise matches the same
  triangle started from any vertex, while a reversed triangle does not; open strokes such as
  `Z` and `N` keep strict start/end order and remain distinct. The shift search is only done
  for closed-vs-closed comparisons; open strokes use fixed arc-length alignment.
- Distance from a query to a saved symbol = minimum distance across its three samples.
- Acceptance: best symbol distance must be below `matchThreshold`; otherwise result is
  `unrecognized`. If the second-best symbol is within an ambiguity margin of the best (for
  example `secondBest < best * 1.20` or an absolute margin calibrated in tests), result is
  `ambiguous(contenders)` and nothing fires. Exact numeric thresholds (`matchThreshold`,
  `ambiguityFactor`, tilt range, min stroke length) are constants in `StrokeRecognizer` tuned
  with synthetic test strokes; they live in one place and are unit-tested.
- `Z` vs `N` are 90° apart, well outside the ±15° tilt window, so their best matches stay far
  apart; a query equally close to both is rejected as ambiguous.
- Training validation after three strokes:
  - Pairwise distance between the three samples must be within a looser consistency threshold;
    otherwise show "Those drawings differ too much — draw it three times again" and reset the
    three attempts.
  - Each sample must stay farther than a `distinctThreshold` from every existing symbol's
    samples; if too close, show "Too similar to <name> — try a different shape" and reset.
  - Failure messages are inline on the Symbols page; nothing is saved until validation passes.

**Symbols page:**

- Sidebar item **Symbols** (under CONTROLS after Apps, with a scribble/pencil SF Symbol, tooltip
  shortcut; include in page order and dispatch). Header "Symbols" with a short subtitle.
- If activation mode is `Always`, show the same kind of note as single-tap corners: "Set an
  activation key to use symbols" and disable Add/Retrain capture.
- List of saved symbols as cards/rows: a small stroke preview canvas (normalized stroke drawn in
  accent ink), symbol name, action label (including configured text/app name for payload
  actions), **Retrain**, **Delete**.
- **Add symbol** flow:
  1. Click Add symbol -> capture card opens, armed for trackpad strokes. It shows three attempt
     slots (1 / 2 / 3) and a live stroke preview.
  2. Draw once on the trackpad with activation key held -> live stroke appears in the slot;
     lifting records it. Repeat until three are recorded; page says "Draw it 3 times (n of 3)".
  3. On validation failure reset all three attempts and show the inline reason.
  4. On validation success reveal a name field (default auto-name), the unified action picker
     (using themed popover), and any payload prompt (`Type Text…`, `Open App…`). Save persists the
     symbol and returns to the list; Cancel discards.
  5. Leaving the page/window or pressing Esc while capturing cancels the draft and disarms
     capture so normal symbol recognition/actions resume. Retrain runs the same 3-stroke capture
     and replaces the samples (keeping name/action on validation success).
- Cap 12 symbols; Add disabled with a short note at the cap.

**Recognition feedback:**

- While drawing in normal use, show a compact live stroke overlay: a small non-activating,
  mouse-ignoring card centered horizontally near the bottom of the active screen, showing the
  current stroke in accent ink and following palette (`Ink`). It shows/hides with the claimed
  stroke; no animation when Reduce Motion is on.
- In practice mode on the Trackpad page, draw the forming stroke directly on the trackpad
  diagram surface (extending the existing practice `ContactOverlayView` dots) so the shape is
  visible while it is drawn, then show the recognition result in the practice confirmation
  pill/status ("Practice: <name> · <action>" or "Not recognized"). The floating live stroke
  overlay is for normal use (and when the diagram is not visible). In training, the Symbols
  page canvas shows the live stroke and the three attempt slots.
- On lift, run recognition, hide the stroke overlay, then:
  - recognized & executed: `levelHUD.showConfirmation(symbol: action symbol, valueText: "<name> · <action title>" , position: .bottom)` (for 10% steps include the resulting percent, e.g. "Vol Up · 60%"), update status line, haptic generic, and refresh chip meters for level actions.
  - recognized but action failed: existing failure HUD/status wording (Accessibility, missing app,
    etc.), no haptic success.
  - unrecognized: compact confirmation pill or message "Not recognized"; ambiguous: "Too close
    to <A> and <B>"; no action runs and no haptic success.
- Synthetic key/typing events posted by symbol actions (and Undo/Redo) extend
  `rawTouchMonitor.suppressTypingUntil` so our own events do not trip the typing guard.

### Testing

Unit tests for pure logic (in `Tests/EdgePilotTests/`):

- Undo/Redo tracker behavior listed in Part 1.
- Stroke preprocessing: resampling to fixed count, normalization invariance to position/scale,
  rejection of short/degenerate strokes.
- Recognition: each of Z and N matches its own template and not the other; same shape at a
  different position/size matches; ±15° tilt matches; 90° rotation does not; reversed directional
  stroke does not match (unless genuinely symmetric); a closed triangle matches when started
  from a different vertex in the same direction, but a reversed triangle does not; a shifted
  start on an open stroke does not match; too-far returns unrecognized; equidistant query
  returns ambiguous with both names; training consistency and duplicate-symbol checks; three
  samples chosen by minimum distance.
- Model/store: `SavedSymbol` Codable round-trip, 3-sample requirement, 12-symbol cap, defaults
  persistence, archive export/import round-trip and backward compatibility when `symbols` is
  absent.
- Action metadata: every `SymbolActionKind` has a title and SF Symbol; 10% step math clamps
  correctly (including sub-1% volume/brightness zero snapping); `SymbolCapturePolicy` disallows
  training capture in `Always` and allows it in `fn`/`modifier`, while practice-mode saved-symbol
  arming stays key-free even under `Always` and training capture still requires the key in
  practice mode; symbol HUD/status labels are built from symbol name and action.
- Existing tests all keep passing; new tests use `UserDefaults` snapshot/restore defers like the
  existing pending-single-tap tests.

Live verification (user + agent build/log check):

- `swift test`, `bash Scripts/build-app.sh`, launch installed app, check runtime logs for no
  startup brightness getter and no fatals.
- Train Z and N separately (three strokes each); drawing Z triggers Z's action and N triggers
  N's; a scribble triggers Not recognized; duplicate/close strokes reject during training.
- Verify Type Text pastes into a focused field and restores the previous clipboard; Open Search
  opens Raycast; volume/brightness/keyboard 10% steps show HUD and change hardware; Previous App
  switches apps.
- Verify activation `Always` disables capture with the note; fn/modifier gating works; edge and
  corner gestures still win at edges/corners; multi-touch/gate release cancels a stroke; lock
  screen disables symbols; practice mode previews without side effects.
- Undo / Redo in a text field: swipe left (Undo), reverse without lifting (Redo), reverse again
  (Undo), same direction continues to do nothing, lift resets, quick typing after a swipe still
  respects the typing guard while our own shortcut does not break the reversal.

## What is left to the builder (implementation calls)

- Choose exact file split (suggested `Symbols.swift`, `AppDelegate+SymbolsPage.swift`, optional
  `AppDelegate+SymbolActions.swift`; modify `RawTouchMonitor.swift`, `HUDViews.swift`,
  `EdgePilotApp.swift`, `Models.swift`, `AppDelegate+Actions.swift`, `AppDelegate+Activation.swift`,
  `AppDelegate+Pages.swift`, `AppDelegate+Window.swift`, `AppDelegate+Presets.swift`,
  `AppDelegate+StatusMenu.swift`/`StatusMenuViews.swift` if page tiles include Symbols,
  `AppDelegate+Input.swift` for temporary capture monitoring, `handoff.md`).
- Tune matcher constants and thresholds with synthetic tests; keep them exported/testable and
  documented next to the recognizer.
- Match existing UI/RTL/theme/accessibility conventions: use `Ink`, `card`, `eyebrow`, `label`,
  `pillButton`, `ThemedSwitch`, `presentPopover`, focus rings, accessibility labels, Reduce
  Motion checks, and palette rebuild hooks for the new page/overlay/HUD. Ensure the Symbols page
  re-renders correctly when palette/theme changes (page dispatch/rebuild paths).
- Decide exact inline copy and HUD wording where not specified, keeping it consistent with
  existing EdgePilot voice ("Allow Accessibility for …", "Practice: …").
- Add regression coverage before implementation (TDD) for every behavior above that can be pure
  tested; run `swift test` and `bash Scripts/build-app.sh`; update `handoff.md` with behavior and
  verification state.

## Approval

User has approved: Option A (on-device template matching), three training samples vs one
triggering draw, own Symbols page, all existing actions rather than five, 10% step actions for
volume/brightness/keyboard, one-shot previous-app switch plus existing window actions, Type Text
via clipboard-safe paste, Open Search via ⌘Space, activation-key gating with Always disallowed,
middle-start symbol vs edge/corner precedence, orientation-sensitive matching with ambiguity
rejection (Z vs N), closed-stroke cyclic start-point tolerance (triangle from different vertex
matches if same direction), practice-mode diagram stroke visualization and key-free practice
previews (training capture still requires the held key), and Undo/Redo direction-reversal-only
continuous behavior.
