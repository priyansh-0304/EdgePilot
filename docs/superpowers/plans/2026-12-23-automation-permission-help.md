# Automation Permission Help Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Explain how to grant EdgePilot Automation access without directing users to a pane where apps cannot be added manually.

**Architecture:** Keep the existing Apple Event permission flow unchanged. Replace the Settings row's generic pane link with an in-app help action using the existing themed-message UI.

**Tech Stack:** Swift 6, AppKit, existing themed dialog helpers, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-23-automation-permission-help-design.md`

## Global Constraints

- macOS controls Automation consent; do not attempt to add TCC entries programmatically.
- Keep permission per target app (Music and Spotify).
- Do not change media-control behavior or Apple Event request timing.

## Review Focus

- User follows the steps for only one player: explain consent is per target app.
- User has already denied consent: note that a denied request may require enabling the existing app entry in Privacy & Security → Automation.

---

### Task 1: Replace the misleading Automation settings link

**Files:**
- Modify: `Sources/EdgePilot/AppDelegate+Pages.swift`
- Modify: `Sources/EdgePilot/AppDelegate+Input.swift`

**Interfaces:**
- Consume: existing `showThemedMessage(title:message:)` helper.
- Produce: an Automation row action titled **How to enable** that explains the initial request and per-app consent.

- [ ] **Step 1: Update the button and add its help action**

Change the Automation row button from **Open Settings** to **How to enable**. Route it to a new `@objc` action that uses the existing themed message helper. Explain that users should open Music or Spotify, make it active, then use an EdgePilot media gesture and approve the macOS prompt; each player needs its own approval. If access was previously denied, direct them to enable EdgePilot in Privacy & Security → Automation after the request has created the entry.

- [ ] **Step 2: Run the test suite**

Run: `swift test`

Expected: all tests pass.

- [ ] **Step 3: Build and install the app**

Run: `bash Scripts/build-app.sh`

Expected: build/install succeeds.

- [ ] **Step 4: Verify the Settings row and help text in the running app**

Open Settings → Permissions. Confirm the button reads **How to enable**, activates the themed help message, and that the explanation matches the consent steps above.
