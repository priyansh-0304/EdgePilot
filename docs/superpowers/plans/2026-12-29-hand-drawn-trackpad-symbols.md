# Hand-Drawn Trackpad Symbols and Continuous Undo / Redo Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Undo / Redo reverse direction within one continuous touch and add trained, single-stroke trackpad symbols with on-device template matching, a Symbols page, and the full one-shot action picker.

**Architecture:** Pure value types (`UndoRedoGestureTracker`, `Symbols.swift` models, `StrokeRecognizer`) own all logic and are unit-tested first. `RawTouchMonitor` captures interior single-finger strokes (normal use, practice, and training capture) and emits callbacks. `AppDelegate` arms the monitor, executes symbol actions, renders the live stroke overlay and practice diagram stroke, and builds the Symbols page. `EdgePilotApp` loads the store and wires callbacks.

**Tech Stack:** Swift 5, AppKit, CoreGraphics, MultitouchSupport (existing `RawTouchMonitor`), `swift test`, `Scripts/build-app.sh`.

**Spec:** `docs/superpowers/specs/2026-12-29-hand-drawn-trackpad-symbols-design.md`

## Global Constraints

- Swift command-line target, macOS 13+, no third-party dependencies; tests via `swift test`.
- Do not change existing edge/corner actions, presets, app profiles, wallpaper/theme behavior, or emoji/dictation behavior.
- Do not reintroduce the `DisplayServicesGetBrightness` startup getter.
- Symbols are single-stroke; max 12 saved (`SymbolsStore.maximumCount`); exactly 3 samples per saved symbol.
- Training capture requires a held activation key even in practice mode and is unavailable under `Always`; practice previews of saved symbols are key-free even under `Always`.
- Symbols never run on the lock screen; lock, multi-touch, typing latch, gate close, and monitor stop cancel an in-progress stroke.
- Existing `SettingsArchive` decoding must stay backward compatible (`symbols` is optional).
- Tuning constants live in one place (`StrokeRecognizer`), documented and tested.

## Review Focus

- A stroke starts in the interior and later crosses an edge band: it must remain a stroke and never become an edge/corner gesture or leave the cursor frozen.
- Synthetic key posts from Undo / Redo, Open Search, Type Text, ⌘Tab, and window shortcuts trip `RawTouchMonitor.typingRecently()` and latch the swiping finger: the `suppressTypingUntil` window must be extended after posting (and `applyInput` must honor it).
- A resting interior tap must not claim a stroke, freeze the cursor, or fire "Not recognized" noise on every click.
- Reversed/closed strokes: triangle from another vertex in the same direction matches, reversed triangle does not; Z and N stay distinct; ambiguous drawings fire nothing.
- Activation gate `Always`, practice mode, and training capture combinations, plus leaving the Symbols page / Esc mid-capture, restore prior monitoring/practice state.

---

### Task 1: Continuous Undo / Redo reversal tracker

**Files:**
- Modify: `Sources/EdgePilot/Models.swift`
- Modify: `Sources/EdgePilot/AppDelegate+Actions.swift`
- Modify: `Sources/EdgePilot/AppDelegate+Activation.swift`, `Sources/EdgePilot/EdgePilotApp.swift` (reset hooks)
- Test: `Tests/EdgePilotTests/EdgePilotTests.swift`

**Interfaces:**
- Produces: `struct UndoRedoGestureTracker { static let reversalTravel = 0.015; mutating func reset(); mutating func consume(rawDelta: Double, inverted: Bool) -> UndoRedoCommand? }`
- Consumes: `UndoRedoCommand.command(forSwipeDelta:)`, `EdgePilotApp.undoRedoTrackers: [Edge: UndoRedoGestureTracker]`, `rawTouchMonitor.suppressTypingUntil`.

- [ ] **Step 1: Write failing tracker tests** in `Tests/EdgePilotTests/EdgePilotTests.swift`: first negative delta → `.undo`, positive → `.redo`; same direction ignored; opposite below 0.015 ignored; opposite reaching 0.015 fires opposite once; continued opposite ignored; second reversal fires first command; returning to active direction clears opposite accumulation; `reset()` restarts; `inverted: true` flips mapping; zero delta returns nil.
- [ ] **Step 2: Run `swift test`** — expect compile failure (`UndoRedoGestureTracker` undefined).
- [ ] **Step 3: Implement tracker in `Models.swift`** near `UndoRedoCommand`. Active direction command; accumulate opposite raw travel; on reaching `reversalTravel` flip active direction, clear accumulation, return the new command. Inverted edges negate the delta before `UndoRedoCommand.command(forSwipeDelta:)`.
- [ ] **Step 4: Integrate in `applyInput`**: route `.undoRedo` before the `discreteFiredEdges` latch; in preview/practice call `previewInput`; in real mode post keys, on failure `reportFailure` and do not latch; call `rawTouchMonitor.suppressTypingUntil = .now + 0.2` after posting. In `applyInput` treat `typingRecently()` as suppressed when `Date() <= rawTouchMonitor.suppressTypingUntil`. Reset the edge tracker wherever `discreteFiredEdges` is cleared (lift, `releaseGatedGesture`, gate close).
- [ ] **Step 5: Run `swift test`** — all pass; **Step 6: Commit** `add continuous undo/redo reversal tracker`.

### Task 2: Symbol models, store, archive and pure policies

**Files:**
- Create: `Sources/EdgePilot/Symbols.swift`
- Modify: `Sources/EdgePilot/Models.swift` (`SettingsArchive.symbols: [SavedSymbol]? = nil`)
- Modify: `Sources/EdgePilot/AppDelegate+Presets.swift` (export/import)
- Test: `Tests/EdgePilotTests/EdgePilotTests.swift`

**Interfaces:**
- Produces: `SymbolPoint`, `SymbolStroke`, `SymbolActionKind` (flat `String` enum, all picker cases), `SavedSymbol` (`id`, `name`, `action`, `actionText`, `actionAppPath`, `samples`), `SymbolActionKind.title`, `.symbol`, `.group`, `.needsText`, `.needsAppPath`; `SymbolsStore` (`maximumCount = 12`, key `edgePilotSymbols`, `load()`, `save(_:)`); `SymbolCapturePolicy.alwaysNote`, `allowsSavedSymbols(activationMode:)`, `allowsTrainingCapture(activationMode:)`, `shouldArmRecognition(savedCount:inputOn:practiceMode:activationMode:screenLocked:suspended:)`, `trainingRequiresKey`; `SymbolStep.step = 0.10`, `adjusted(_:delta:)`; `SymbolFeedback` label builders (`nameActionText`, percent text).
- Archive: `currentArchive()` includes `symbols`; import replaces store when present, clears it when absent.

- [ ] **Step 1: Failing tests**: `SavedSymbol` Codable round-trip; store load/save/cap/delete; archive decode of JSON without `symbols`; archive round-trip; every `SymbolActionKind` has non-empty title/symbol/group; `SymbolStep` clamps 0...1 and snaps sub-1% to 0; `SymbolCapturePolicy` disallows training under `always`, allows `fn`/`modifier`, requires key in practice, saved-symbol arming key-free in practice even under `always`, requires input+key+unlocked otherwise.
- [ ] **Step 2: Run `swift test`** — expect failure.
- [ ] **Step 3: Implement `Symbols.swift` models/store/policies; extend archive** with optional `symbols`; update export/import in `AppDelegate+Presets.swift` and archive construction call sites.
- [ ] **Step 4: Run `swift test`** — pass; **Step 5: Commit** `add symbol models, store, archive and policies`.

### Task 3: Stroke recognizer and training validation

**Files:**
- Modify: `Sources/EdgePilot/Symbols.swift`
- Test: `Tests/EdgePilotTests/EdgePilotTests.swift`

**Interfaces:**
- Produces: `StrokeRecognizer` constants (`resampleCount = 64`, `minimumInputPoints = 8`, `minimumPathLength = 0.08`, `closedGapThreshold = 0.22`, `tiltDegrees = [-15, -10, -5, 0, 5, 10, 15]`, `matchThreshold`, `ambiguityFactor`, `consistencyThreshold`, `distinctThreshold`); `PreparedStroke`; `prepare(_ points: [SymbolPoint]) -> PreparedStroke?`; `distance(_:_:) -> Double`; `recognize(_ stroke: SymbolStroke, symbols: [SavedSymbol]) -> RecognitionResult` (`.matched(Int)`, `.ambiguous(Int, Int)`, `.unrecognized`); `validate(samples: [SymbolStroke], against: [SavedSymbol]) -> TrainingValidation` (`.valid`, `.inconsistent`, `.tooSimilar(String)`).
- Algorithm per spec: drop jitter → arc-length resample to 64 → bounding-box center translate → uniform scale by larger bbox dimension → mean corresponding Euclidean distance over tilt rotations; cyclic shifts only when both strokes are closed (normalized endpoint gap < `closedGapThreshold`); symbol distance is min over its 3 samples; accept if best < `matchThreshold`, ambiguous if second-best < best * `ambiguityFactor`, else unrecognized.

- [ ] **Step 1: Failing tests**: preprocessing resample count and position/scale invariance; reject short/degenerate; synthetic Z/N match own symbol and not the other; translated/scaled copy matches; ±15° tilt matches, 90° rotation does not; reversed open stroke does not match; closed triangle from another vertex (same direction) matches, reversed triangle does not; shifted start on open stroke does not match; far stroke unrecognized; equidistant stroke ambiguous with both names; training 3 consistent samples accepted; inconsistent trio rejected; duplicate-of-existing rejected with existing name; three-sample minimum distance.
- [ ] **Step 2: Run `swift test`** — expect failure; tune constants against synthetic strokes so tests document exact behavior.
- [ ] **Step 3: Implement recognizer and validation** in `Symbols.swift`.
- [ ] **Step 4: Run `swift test`** — pass; **Step 5: Commit** `add on-device stroke recognizer with closed-stroke tolerance`.

### Task 4: Monitor stroke capture and training routing

**Files:**
- Modify: `Sources/EdgePilot/RawTouchMonitor.swift`
- Test: `Tests/EdgePilotTests/EdgePilotTests.swift` (pure helper geometry if separated)

**Interfaces:**
- Produces on `RawTouchMonitor`: `var symbolsArmed = false`, `var trainingCapture = false`; callbacks `onStrokeBegan: ((SymbolPoint) -> Void)?`, `onStrokeMoved: (([SymbolPoint]) -> Void)?`, `onStrokeFinished: (([SymbolPoint]) -> Void)?`, `onStrokeCancelled: (() -> Void)?`, `onStrokePresence: ((Bool) -> Void)?` (main-queued by app; monitor invokes directly like existing callbacks).
- Consumes existing `classify`, `classifyCorner`, `practiceMode`, `activationMode`, gate block, typing latch, multi-touch latch, `stop()`.

- [ ] **Step 1: Implement stroke state in `RawTouchMonitor`**: a single touching contact that starts with `classifyCorner == nil` and `classify == nil` is a stroke candidate when `symbolsArmed`; latch its identifier and point list; once travel reaches `strokeClaimTravel` (0.02) set claimed, emit began/moved/presence(true); subsequent frames append clamped points even across edge bands and emit moved; lift emits finished with collected points (if claimed) and presence(false); below-claim lift discards silently. Cancel (emit cancelled + presence(false), clear state) on multi-touch, typing latch, gate block, `stop()`, and when `trainingCapture` requires key held while not in practice (training key gate: if `!practiceMode` normal gate already applies; in practice + training capture, require `activationKeyHeld()`).
- [ ] **Step 2: Ensure claimed stroke is excluded from edge/corner code paths** and `Left/Right`/corner starts keep existing behavior; a claimed edge never becomes a stroke.
- [ ] **Step 3: Run `swift test`** (compile + existing tests pass); **Step 4: Commit** `capture interior strokes in RawTouchMonitor`.

### Task 5: App integration — actions, overlays, practice, Symbols page, sidebar, persistence

**Files:**
- Create: `Sources/EdgePilot/AppDelegate+Symbols.swift` (actions, feedback, capture state)
- Create: `Sources/EdgePilot/AppDelegate+SymbolsPage.swift` (page UI, cards, capture flow, popover picker)
- Modify: `Sources/EdgePilot/EdgePilotApp.swift` (load store, wire callbacks, live overlay, practice stroke)
- Modify: `Sources/EdgePilot/AppDelegate+Actions.swift` (paste helper reuse, symbol action execution hooks), `AppDelegate+Activation.swift`, `AppDelegate+Input.swift` (temporary monitor start/stop for capture), `AppDelegate+Pages.swift` (`pageOrder`, `openPage`, `clearContent`, practice refresh), `AppDelegate+Window.swift` (sidebar Symbols), `AppDelegate+Presets.swift`, `AppDelegate+Theme.swift` (page dispatch), `HUDViews.swift` (live stroke overlay/panel + `ContactOverlayView` stroke path), `StatusMenuViews.swift`/`AppDelegate+StatusMenu.swift` if page tile/palette refresh is touched, `handoff.md`.

**Interfaces:**
- Produces: `AppDelegate.symbols: [SavedSymbol]`, `symbolActions`, `runSymbolAction(_:text:appPath:position:)`, `symbolCaptureState`, `startSymbolCapture(mode:)`, `cancelSymbolCapture()`, `finishSymbolCapture(stroke:)`, `showLiveStroke(points:)`, `hideLiveStroke()`, `updatePracticeStroke(points:)`, page builder `showSymbolsPage()` with `pageOrder` entry `"Symbols"` (after Apps) and sidebar section under CONTROLS with `scribble.variable`/pencil symbol.
- Behavior: all picker actions map to existing helpers (`SystemActions`, `DisplayBrightness`, `KeyboardBrightness`, `MediaActions`, `WindowTiler`, `openEdgeApplication`-style app open, `postKeyCombo`, clipboard-safe paste helper); step actions 10% with HUD/persistence; practice suppresses all side effects and prefixes "Practice"; normal recognition on lift shows confirmation `"<name> · <action title>"` (percent appended for steps) or "Not recognized" / "Too close to A and B" at `.bottom`; live stroke overlay floating non-activating card; practice draws stroke on `ContactOverlayView`; `Always` shows note and disables Add/Retrain; 12-symbol cap note; capture 3 slots validation with inline failure messages and reset; name + action picker + payload prompt; Cancel/Esc/leave page cancels capture and restores previous monitoring state.
- Undo/Redo mirroring: tracker reset on gate close/lift; synthetic posts extend `suppressTypingUntil`.

- [ ] **Step 1: Implement action execution and picker metadata**; wire `symbols` load/save into launch, archive import/export, palette rebuild.
- [ ] **Step 2: Implement monitor callbacks and overlays** (normal live overlay, practice stroke on diagram, HUD confirmations/failures).
- [ ] **Step 3: Implement Symbols page** (list cards with `StrokePreviewView`, Retrain, Delete, Add flow, validation, cap/always notes) and sidebar/page order/practice refresh.
- [ ] **Step 4: Implement training capture monitoring** (temporary start if input off, restore afterward; key requirement; Esc cancel).
- [ ] **Step 5: Run `swift test`**, add regression tests for any extracted pure logic; **Step 6: Commit** `add symbols page, actions, overlays and capture flow`.

### Task 6: Verification and handoff

- [ ] **Step 1:** `swift test` — all pass.
- [ ] **Step 2:** `bash Scripts/build-app.sh` — installs `/Applications/EdgePilot.app`.
- [ ] **Step 3:** Launch app; check `/usr/bin/log show --last 5m --info --predicate 'subsystem == "com.priyansh.edgepilot"' --style compact` for no startup brightness getter/fatals.
- [ ] **Step 4:** Update `handoff.md` with behavior, verification, and what still needs live trackpad testing.
- [ ] **Step 5:** Commit and push on `fix/hidden-space-theme`.
