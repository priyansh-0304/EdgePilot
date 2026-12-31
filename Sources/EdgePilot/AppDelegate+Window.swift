import AppKit
import QuartzCore

private enum WindowFrameDefaults {
    static let key = "edgePilotWindowFrame"
}

/// Keeps the scroll view's vertical scroller functional (wheel/trackpad
/// scrolling and autohide keep working) while never painting its knob. The
/// system overlay scroller can otherwise linger as a pale strip along the
/// content edge on an inactive or freshly rebuilt window.
final class QuietScroller: NSScroller {
    override func draw(_ dirtyRect: NSRect) {}

    override func drawKnobSlot(in slotRect: NSRect, highlight: Bool) {}

    override func drawKnob() {}
}

extension AppDelegate {
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: 1100, height: frameSize.height)
    }

    /// Mission Control temporarily scales our window surface server-side; a
    /// real user resize must update the settled size or the palette rebuild
    /// guard mistakes the resized window for an active Mission Control.
    func windowDidResize(_ notification: Notification) {
        guard let window, (notification.object as? NSWindow) === window else { return }
        lastSettledWindowSize = window.frame.size
        saveWindowFrame()
    }

    /// Persists the window frame so the next launch opens at the size and
    /// position the user left it at.
    func saveWindowFrame() {
        guard let window, window.isVisible else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: WindowFrameDefaults.key)
    }

    /// Restores the saved frame, clamped to the current screens. Returns
    /// false when nothing usable is saved, so the caller can centre instead.
    @discardableResult
    func restoreSavedWindowFrame() -> Bool {
        guard let window,
              let saved = UserDefaults.standard.string(forKey: WindowFrameDefaults.key) else { return false }
        var frame = NSRectFromString(saved)
        guard frame.width > 0, frame.height > 0 else { return false }
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(frame) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return false }
        // Width is locked; height honours the minimum and the screen, and the
        // origin stays reachable if the display layout changed since saving.
        frame.size.width = 1100
        frame.size.height = min(max(frame.height, window.minSize.height), visible.height)
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        window.setFrame(frame, display: false)
        Log.lifecycle("Restored window frame \(NSStringFromRect(frame))")
        return true
    }

    /// Zoom keeps the window's width and grows it to the screen's full visible
    /// height, preserving the top edge. This is the vertical "plus" behaviour
    /// used by System Settings now that full screen is disabled.
    /// A page whose fitting width overshoots can still grow the window
    /// programmatically, bypassing both min/max and the resize delegate.
    /// Pull the width back to the locked 1100 while keeping the left edge
    /// fixed, so the window never jumps to the right.
    func normalizeWindowWidth() {
        guard window != nil else { return }
        let frame = window.frame
        guard abs(frame.width - 1100) > 0.5 else { return }
        var normalized = frame
        normalized.size.width = 1100
        window.setFrame(normalized, display: true)
        Log.lifecycle("Normalised window width \(Int(frame.width)) → 1100")
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        // Explicit toggle: remember the frame from before zooming so a
        // second click on the green button restores exactly that size and
        // position, instead of AppKit guessing from frame equality.
        let current = window.frame
        func sameFrame(_ a: NSRect, _ b: NSRect) -> Bool {
            abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1
                && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
        }
        if let zoomed = zoomedFrame, sameFrame(current, zoomed), let saved = preZoomFrame {
            zoomedFrame = nil
            preZoomFrame = nil
            Log.lifecycle("Unzoom to saved frame \(saved)")
            return saved
        }
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? newFrame
        var frame = current
        let top = frame.maxY
        frame.size.height = visible.height
        frame.origin.y = top - frame.height
        if frame.origin.y < visible.minY { frame.origin.y = visible.minY }
        if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        preZoomFrame = current
        zoomedFrame = frame
        Log.lifecycle("Zoom to standard frame \(frame) (saved \(current))")
        return frame
    }

    func buildWindow() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.background.cgColor
        window.contentView = root

        let side = makeSidebar()
        root.addSubview(side)
        side.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            side.leadingAnchor.constraint(equalTo: root.leadingAnchor), side.topAnchor.constraint(equalTo: root.topAnchor),
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor), side.widthAnchor.constraint(equalToConstant: 236)
        ])

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.verticalScroller = QuietScroller(frame: .zero)
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .allowed
        scroll.borderType = .noBorder
        scroll.contentView.drawsBackground = false
        root.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: side.trailingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        // Pages are laid out top-down from the document view. A flipped
        // document keeps the page at the top, and the low-priority height
        // match keeps short pages centred in the viewport without clipping
        // long ones.
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        content = document
        // Cap the page column at 1100 pt and centre it, so very wide (or
        // full-screen) windows don't stretch cards edge-to-edge; the
        // near-required width match yields to the cap when the viewport
        // is wider than it.
        let widthMatch = document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        widthMatch.priority = NSLayoutConstraint.Priority(rawValue: 999)
        NSLayoutConstraint.activate([
            document.centerXAnchor.constraint(equalTo: scroll.contentView.centerXAnchor),
            document.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(lessThanOrEqualTo: scroll.contentView.trailingAnchor),
            document.widthAnchor.constraint(lessThanOrEqualToConstant: 1100),
            widthMatch,
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor)
        ])
        let viewportHeight = document.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor)
        viewportHeight.priority = .defaultLow
        viewportHeight.isActive = true
        openPage(selectedPage)
        // The page rebuild replaces the sidebar status fields; repaint them so
        // a palette change cannot leave practice or input state stale.
        updateInputStatus()
    }

    func makeSidebar() -> NSView {
        // The sidebar is the functional layer, so it gets the real system
        // material. Content below stays opaque.
        let side = NSVisualEffectView()
        side.material = .sidebar
        // Blend inside the window rather than sampling the desktop, so the
        // sidebar stays consistent over any wallpaper.
        side.blendingMode = .withinWindow
        side.state = .followsWindowActiveState
        side.appearance = NSAppearance(named: AppTheme.current.appearance)

        // A translucent tint brings the system material to the selected
        // palette: deep green-black in dark, near-white in light.
        let tint = NSView()
        tint.wantsLayer = true
        tint.layer?.backgroundColor = Ink.sidebarTint.cgColor
        add(tint, to: side, constraints: [
            tint.leadingAnchor.constraint(equalTo: side.leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            tint.topAnchor.constraint(equalTo: side.topAnchor),
            tint.bottomAnchor.constraint(equalTo: side.bottomAnchor)
        ])

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = Ink.stroke.cgColor
        add(divider, to: side, constraints: [
            divider.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            divider.topAnchor.constraint(equalTo: side.topAnchor),
            divider.bottomAnchor.constraint(equalTo: side.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1)
        ])

        let brandIcon = NSImageView()
        brandIcon.image = NSApp.applicationIconImage
            ?? NSImage(systemSymbolName: "rectangle.split.2x2.fill", accessibilityDescription: "EdgePilot")
        brandIcon.imageScaling = .scaleProportionallyUpOrDown
        brandIcon.widthAnchor.constraint(equalToConstant: 30).isActive = true
        brandIcon.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let brandName = label("EdgePilot", size: 15, color: Ink.primary, weight: .semibold)
        let brandCaption = NSTextField(labelWithString: "TRACKPAD CONTROLS")
        brandCaption.attributedStringValue = NSAttributedString(
            string: "TRACKPAD CONTROLS",
            attributes: [.font: Ink.type(10, .medium), .foregroundColor: Ink.faint, .kern: 1.1]
        )
        let brandText = vertical([brandName, brandCaption], spacing: 1)
        let brand = horizontal([brandIcon, brandText], spacing: 10)
        add(brand, to: side, constraints: [
            brand.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 20),
            brand.trailingAnchor.constraint(lessThanOrEqualTo: side.trailingAnchor, constant: -14),
            brand.topAnchor.constraint(equalTo: side.topAnchor, constant: 52),
            brand.heightAnchor.constraint(equalToConstant: 34)
        ])

        let nav = vertical([], spacing: 4)
        let sections: [(String, [(String, String, String)])] = [
            ("CONTROLS", [("Trackpad", "rectangle.split.2x2", "1"),
                          ("Apps", "square.stack.3d.up", "2"),
                          ("Symbols", "scribble.variable", "3")]),
            ("GESTURES", [("Gestures", "hand.tap", "4"),
                          ("Devices", "display", "5")]),
            ("PREFERENCES", [("Settings", "gearshape", ","),
                             ("How to Use", "questionmark.circle", "6")])
        ]
        for (sectionIndex, (section, items)) in sections.enumerated() {
            if sectionIndex > 0 {
                let spacerView = NSView()
                spacerView.heightAnchor.constraint(equalToConstant: 8).isActive = true
                nav.addArrangedSubview(spacerView)
            }
            let header = eyebrow(section)
            nav.addArrangedSubview(header)
            for (name, icon, key) in items {
                let button = SidebarButton(title: "", target: self, action: #selector(navigate(_:)))
                button.identifier = NSUserInterfaceItemIdentifier(name)
                button.configure(symbolIcon: icon, name: name)
                button.isBordered = false
                button.wantsLayer = true
                button.layer?.cornerRadius = 9
                button.layer?.cornerCurve = .continuous
                button.focusRingType = .exterior
                button.toolTip = "\(name) (⌘\(key))"
                button.heightAnchor.constraint(equalToConstant: 36).isActive = true
                button.isSelected = name == selectedPage
                navButtons[name] = button
                nav.addArrangedSubview(button)
                button.widthAnchor.constraint(equalTo: nav.widthAnchor).isActive = true
            }
        }
        let statusWrap = NSView()
        statusWrap.wantsLayer = true
        statusWrap.layer?.backgroundColor = Ink.inset.cgColor
        statusWrap.layer?.cornerRadius = 12
        statusWrap.layer?.cornerCurve = .continuous
        statusWrap.layer?.borderWidth = 1
        statusWrap.layer?.borderColor = Ink.stroke.cgColor

        let statusTitle = label("Input", size: 12, color: Ink.primary, weight: .semibold)
        let toggle = ThemedSwitch()
        toggle.state = inputEnabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleInputFromSwitch(_:))
        toggle.controlSize = .small
        toggle.setAccessibilityLabel("Edge controls")
        inputSwitch = toggle
        let switchRow = horizontal([statusTitle, spacer(), toggle], spacing: 8)
        // One inner inset for every row (14 pt sides) so the switch, status
        // text and shortcut button line up instead of each hugging the card
        // edge at a different distance.
        add(switchRow, to: statusWrap, constraints: [
            switchRow.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 14),
            switchRow.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -14),
            switchRow.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 12)
        ])

        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.backgroundColor = Ink.faint.cgColor
        statusDot.layer?.cornerRadius = 3
        statusDot.widthAnchor.constraint(equalToConstant: 6).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 6).isActive = true
        inputStatusDot = statusDot
        inputStatus = label("Off — \(hotkey.shortcut.hint) to start", size: 11, color: Ink.muted)
        inputStatus.lineBreakMode = .byWordWrapping
        inputStatus.maximumNumberOfLines = 2
        add(statusDot, to: statusWrap, constraints: [
            statusDot.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 14),
            statusDot.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 41)
        ])
        add(inputStatus, to: statusWrap, constraints: [
            inputStatus.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 7),
            inputStatus.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -14),
            inputStatus.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 36)
        ])

        shortcutButton = NSButton(title: "Change shortcut", target: self, action: #selector(editShortcut))
        shortcutButton.isBordered = false
        shortcutButton.font = Ink.type(11, .semibold)
        shortcutButton.contentTintColor = Ink.accent
        shortcutButton.focusRingType = .exterior
        shortcutButton.toolTip = "Change the input shortcut (currently \(hotkey.shortcut.hint))"
        add(shortcutButton, to: statusWrap, constraints: [
            shortcutButton.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 14),
            shortcutButton.bottomAnchor.constraint(equalTo: statusWrap.bottomAnchor, constant: -10)
        ])

        // Input state sits under the brand, not at the sidebar's bottom edge:
        // people often move windows so the bottom edge is off-screen, and the
        // switch is too important to lose that way.
        add(statusWrap, to: side, constraints: [
            statusWrap.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            statusWrap.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            statusWrap.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 20),
            statusWrap.heightAnchor.constraint(equalToConstant: 104)
        ])
        add(nav, to: side, constraints: [
            nav.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            nav.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -12),
            nav.topAnchor.constraint(equalTo: statusWrap.bottomAnchor, constant: 20)
        ])
        return side
    }

    /// First-launch hero: the live diagram with an animated demo loop, so
    /// the very first thing a new user does is play with the trackpad map.

    @objc func hideMainWindow(_ sender: Any?) {
        guard let window, window.isVisible else { return }
        saveWindowFrame()
        window.orderOut(sender)
        windowPaletteStale = true
        // Hiding only the window left EdgePilot active with a stale app menu
        // bar at top left. Hide the application too so the previous app gets
        // the menu bar back; the status item and edge gestures keep running.
        NSApp.hide(nil)
        Log.lifecycle("Main window hidden; EdgePilot remains running for edge controls")
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === window { saveWindowFrame() }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let window, (notification.object as? NSWindow) === window else { return }
        windowPaletteStale = true
        NSApp.hide(nil)
        Log.lifecycle("Main window closed; EdgePilot remains running for edge controls")
    }

    func presentMainWindow() {
        guard let window else { return }
        NSApp.unhide(nil)
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        finishMainWindowPresentation(attempt: 0)
    }

    func finishMainWindowPresentation(attempt: Int) {
        guard window.isVisible else { return }
        // AppKit can drop the first ordering request while activation or a
        // Desktop move is still settling. Keep reordering until the app is
        // active on the window's Desktop rather than assuming activation has
        // already completed synchronously.
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if NSApp.isActive, window.isOnActiveSpace {
            // A palette deferred while the window was closed or the app was
            // hidden must be applied on reopen even if activation never
            // transitions again.
            if windowPaletteStale || pendingPalette != nil {
                rebuildWindowForPalette(note: "Wallpaper palette applied on window open")
            }
            return
        }
        guard attempt < 40 else {
            Log.lifecycle("Open EdgePilot: window did not become active on its Desktop")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.finishMainWindowPresentation(attempt: attempt + 1)
        }
    }

    func restoreScroll(_ origin: NSPoint, attempt: Int = 0) {
        guard let scroll = content.enclosingScrollView else { return }
        window.layoutIfNeeded()
        scroll.layoutSubtreeIfNeeded()
        scroll.documentView?.layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: NSPoint(x: 0, y: origin.y))
        scroll.reflectScrolledClipView(scroll.contentView)
        let settled = scroll.contentView.bounds.origin.y
        Log.lifecycle(String(format: "restoreScroll origin=%.1f settled=%.1f attempt=%d",
                             origin.y, settled, attempt))
        // The rebuilt page can still be resolving its height on the first
        // pass, and the clip view clamps to that provisional extent. If the
        // requested offset didn't stick, try again after the next layout.
        guard abs(settled - origin.y) > 0.5, attempt < 6 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.restoreScroll(origin, attempt: attempt + 1)
        }
    }

    /// Plain-language guide as its own sidebar page (moved out of Settings
    /// on request), especially for the secondary-action idea (Option/hold
    /// per edge) which is invisible until explained.
}
