import AppKit
import QuartzCore

extension AppDelegate {
    func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = statusImage()
        // The status item opens our own dropdown panel instead of a system
        // menu; see StatusDropdownPanel for why.
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        statusItem = item

        // Title + switch, then the page tiles. Both are custom views so the
        // dropdown reads as EdgePilot's own surface rather than a bare list.
        let titleView = StatusMenuTitleView(width: StatusDropdownView.preferredWidth)
        titleView.onToggle = { [weak self] on in self?.setInputFromMenu(on) }
        statusMenuTitleView = titleView

        let tilesView = StatusMenuTilesView(width: StatusDropdownView.preferredWidth)
        tilesView.onSelect = { [weak self] page in
            self?.hideStatusDropdown()
            self?.showPageFromMenu(page)
        }
        statusMenuTilesView = tilesView

        let dropdown = StatusDropdownView(titleView: titleView, tilesView: tilesView)
        dropdown.onTogglePractice = { [weak self] in
            self?.hideStatusDropdown()
            self?.togglePracticeFromMenu()
        }
        dropdown.onOpen = { [weak self] in
            self?.hideStatusDropdown()
            self?.openMainWindow()
        }
        dropdown.onAbout = { [weak self] in
            self?.hideStatusDropdown()
            NSApp.orderFrontStandardAboutPanel(nil)
        }
        dropdown.onQuit = { [weak self] in
            self?.hideStatusDropdown()
            NSApp.terminate(nil)
        }
        practiceRow = dropdown.practiceRow

        let cardSize = NSSize(width: dropdown.bounds.width,
                              height: dropdown.bounds.height + StatusDropdownMaterial.beakHeight)
        let margins = StatusDropdownMaterial.shadowMargin
        let panelSize = NSSize(width: cardSize.width + margins.left + margins.right,
                               height: cardSize.height + margins.top + margins.bottom)
        let panel = StatusDropdownPanel(contentRect: NSRect(origin: .zero, size: panelSize))
        let material = StatusDropdownMaterial(frame: NSRect(
            x: margins.left, y: margins.bottom, width: cardSize.width, height: cardSize.height))
        material.material = .menu
        // Sample the material's own appearance rather than the backdrop:
        // behindWindow glass turns dark when a dark app is behind the panel,
        // while the palette-pinned labels stay dark, so the dropdown became
        // unreadable over a full-screen video. withinWindow keeps the glass
        // consistent with the appearance the text resolves against.
        material.blendingMode = .withinWindow
        material.state = .active
        dropdown.frame = NSRect(x: margins.left, y: margins.bottom,
                                width: cardSize.width,
                                height: dropdown.bounds.height)
        // Palette tint between glass and content. It lives in the wrapper
        // (above the material, below the dropdown) with its own card mask:
        // inside the material hierarchy the tint rides the vibrancy
        // emphasis and visibly strengthens only when the app activates
        // (e.g. after clicking a row), which read as "tint appears late".
        let tintView = NSView(frame: NSRect(x: margins.left, y: margins.bottom,
                                            width: cardSize.width, height: cardSize.height))
        tintView.wantsLayer = true
        let tintMask = CAShapeLayer()
        tintMask.fillColor = NSColor.black.cgColor
        tintMask.frame = tintView.bounds
        tintView.layer?.mask = tintMask
        statusDropdownTintView = tintView
        // The shadow lives on a plain wrapper's layer (path = card+beak):
        // the material's own layer is masked, and a mask would clip the
        // shadow with it. The wrapper also avoids the contentView frame
        // reset entirely — it fills the panel, the material stays inset.
        let wrapper = NSView(frame: NSRect(origin: .zero, size: panelSize))
        wrapper.wantsLayer = true
        wrapper.layer?.shadowColor = NSColor.black.cgColor
        wrapper.layer?.shadowOpacity = 0.32
        wrapper.layer?.shadowRadius = 14
        wrapper.layer?.shadowOffset = CGSize(width: 0, height: -3)
        wrapper.addSubview(material)
        wrapper.addSubview(tintView)
        wrapper.addSubview(dropdown)
        panel.contentView = wrapper
        statusDropdown = panel
        statusDropdownMaterial = material
        statusDropdownShadowLayer = wrapper.layer
        updateDropdownTint()

        updateStatusItem()
    }

    @objc func statusItemClicked() {
        if statusDropdownOpen {
            hideStatusDropdown()
        } else {
            showStatusDropdown()
        }
    }

    func showStatusDropdown() {
        guard let panel = statusDropdown,
              let material = statusDropdownMaterial,
              let button = statusItem?.button,
              let buttonWindow = button.window else { return }
        // Refresh first so the practice row and the switch match live state.
        updateStatusItem()
        statusMenuTilesView?.setSelectedPage("")
        let onScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let margins = StatusDropdownMaterial.shadowMargin
        var frame = panel.frame
        // Centred on the icon, like the edge/corner popovers. The left and
        // right margins are equal, so centring the panel centres the card;
        // vertically the card's top (beak tip) sits 6 pt below the icon.
        frame.origin = NSPoint(x: onScreen.midX - frame.width / 2,
                               y: onScreen.minY - 6 - frame.height + margins.top)
        if let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame {
            let margin: CGFloat = 6
            frame.origin.x = min(max(frame.origin.x, visible.minX + margin),
                                 visible.maxX - frame.width - margin)
            frame.origin.y = max(frame.origin.y, visible.minY + margin)
        }
        // The beak points at the icon even after the panel is nudged inward
        // to stay on screen; the material keeps it clear of the corners.
        material.beakCenterX = onScreen.midX - frame.origin.x - margins.left
        material.layoutSubtreeIfNeeded()
        // Point the shaped shadow and tint mask at the card's current
        // beak position.
        if let shadowLayer = statusDropdownShadowLayer {
            var offset = CGAffineTransform(translationX: margins.left, y: margins.bottom)
            shadowLayer.shadowPath = material.cardPath().copy(using: &offset)
        }
        if let tintMask = statusDropdownTintView?.layer?.mask as? CAShapeLayer {
            tintMask.path = material.cardPath()
        }
        // Re-apply the tint on every open so it always reflects the current
        // palette (creation/first-open can precede the first palette sample).
        updateDropdownTint()
        panel.setFrame(frame, display: true)
        // A live-wallpaper overlay can place the main window one level above
        // the status-bar panels. Keep the menu dropdown above that lift.
        panel.level = NSWindow.Level(rawValue: max(
            NSWindow.Level.statusBar.rawValue, window.level.rawValue + 1))
        // A close may still be fading out; put it back to full opacity
        // immediately rather than letting the old fade win.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()
        statusDropdownOpen = true
        animateStatusDropdownIn()
        beginDropdownMonitors()
    }

    func hideStatusDropdown() {
        endDropdownMonitors()
        guard let panel = statusDropdown, panel.isVisible else { return }
        statusDropdownOpen = false
        statusDropdownMaterial?.layer?.removeAnimation(forKey: "dropIn")
        statusDropdownShadowLayer?.removeAnimation(forKey: "dropIn")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        // Fade the window, not just its content layer. The layer fade left the
        // window shadow at full strength and then cut it off at `orderOut`,
        // which is the pop at the end of the close; window alpha takes the
        // shadow with it.
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.13
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.statusDropdownOpen else { return }
            self.statusDropdown?.orderOut(nil)
            self.statusDropdown?.alphaValue = 1
        })
    }

    /// Grows out of the beak and fades in, the same motion an NSPopover uses
    /// for the edge/corner popovers.
    func animateStatusDropdownIn() {
        guard let material = statusDropdownMaterial,
              let layer = material.layer else { return }
        layer.removeAnimation(forKey: "dropOut")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let beak = material.beakOrigin
        // CALayer applies `transform` around the anchor point, so express the
        // beak in that space before composing translate/scale/translate.
        let anchor = CGPoint(x: material.bounds.width * layer.anchorPoint.x,
                             y: material.bounds.height * layer.anchorPoint.y)
        let offset = CGPoint(x: beak.x - anchor.x, y: beak.y - anchor.y)
        var transform = CATransform3DMakeTranslation(offset.x, offset.y, 0)
        transform = CATransform3DScale(transform, 0.96, 0.96, 1)
        transform = CATransform3DTranslate(transform, -offset.x, -offset.y, 0)
        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = NSValue(caTransform3D: transform)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.16
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "dropIn")
        // The shaped shadow lives on the wrapper layer; fade it in sync so
        // it never appears ahead of the card.
        if let shadowLayer = statusDropdownShadowLayer {
            let shadowFade = CABasicAnimation(keyPath: "opacity")
            shadowFade.fromValue = 0
            shadowFade.duration = 0.16
            shadowFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shadowLayer.add(shadowFade, forKey: "dropIn")
        }
    }

    func beginDropdownMonitors() {
        endDropdownMonitors()
        // A click in any other app dismisses, like a real menu — except on
        // the status icon itself, which toggles in `statusItemClicked`.
        // The global monitor runs before the item's action, so hiding there
        // would flip the open flag and turn a close-click into a re-open.
        dropdownGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return }
                if let button = self.statusItem?.button, let buttonWindow = button.window {
                    let frame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
                    let location = NSEvent.mouseLocation
                    if frame.contains(location) { return }
                    // With the menu bar auto-hidden (full screen), the
                    // button's window slides off-screen and its converted
                    // frame no longer covers the click. Menu-bar clicks
                    // are always in the top strip of that screen, so widen
                    // the exemption to the strip at the button's x-range.
                    if let screen = buttonWindow.screen ?? NSScreen.main,
                       location.x >= frame.minX - 4, location.x <= frame.maxX + 4,
                       location.y >= screen.frame.maxY - 44 { return }
                }
                DispatchQueue.main.async { self.hideStatusDropdown() }
            }
        dropdownLocalMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
                guard let self, let panel = self.statusDropdown, panel.isVisible else {
                    return event
                }
                if event.type == .keyDown {
                    if event.keyCode == 53 { self.hideStatusDropdown(); return nil }
                    return event
                }
                if event.window === panel { return event }
                // The icon toggles the dropdown itself in `statusItemClicked`.
                if event.window === self.statusItem?.button?.window { return event }
                self.hideStatusDropdown()
                return event
            }
    }

    func endDropdownMonitors() {
        if let dropdownGlobalMonitor { NSEvent.removeMonitor(dropdownGlobalMonitor) }
        dropdownGlobalMonitor = nil
        if let dropdownLocalMonitor { NSEvent.removeMonitor(dropdownLocalMonitor) }
        dropdownLocalMonitor = nil
    }

    /// Tints the dropdown glass with the current palette accent. The tint
    /// sits under the content, so text contrast is unchanged; alpha is a
    /// touch stronger in dark mode. (The menu-bar icon itself is untinted.)
    func updateDropdownTint() {
        let alpha: CGFloat = AppTheme.current.isDark ? 0.12 : 0.10
        statusDropdownTintView?.layer?.backgroundColor =
            Ink.accent.withAlphaComponent(alpha).cgColor
    }

    func updateStatusItem() {
        statusItem?.button?.image = statusImage()
        statusItem?.button?.toolTip = {
            if inputEnabled {
                return practiceModeEnabled ? "EdgePilot: input on (practice)" : "EdgePilot: input on"
            }
            return practiceModeEnabled ? "EdgePilot: input off (practice)" : "EdgePilot: input off"
        }()
        practiceRow?.title = practiceModeEnabled ? "Exit practice mode" : "Practice mode"
        let name = activeProfileBundleIdentifier
            .flatMap { appProfiles[$0]?.applicationName } ?? "Default"
        statusMenuTitleView?.update(active: inputEnabled,
                                    practice: practiceModeEnabled,
                                    profile: "Profile: \(name)")
        // Do not preselect a tile: the dropdown is a launcher, not a state
        // display, and a tinted Trackpad tile read as if it had been clicked.
    }

    func setInputFromMenu(_ on: Bool) {
        guard on != inputEnabled else { return }
        toggleInput()
    }

    func statusImage() -> NSImage? {
        // The original split mark: practice keeps its hand glyph so the
        // always-visible icon says "you're rehearsing, nothing is being
        // applied" at a glance.
        let name = practiceModeEnabled
            ? "hand.tap.fill"
            : (inputEnabled ? "rectangle.split.2x2.fill" : "rectangle.split.2x2")
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "EdgePilot")
        image?.isTemplate = true
        return image
    }

    @objc func togglePracticeFromMenu() {
        setPracticeMode(!practiceModeEnabled)
        updateStatusItem()
    }

    @objc func showTrackpadFromMenu() { showPageFromMenu("Trackpad") }
    @objc func showAppsFromMenu() { showPageFromMenu("Apps") }
    @objc func showSettingsFromMenu() { showPageFromMenu("Settings") }

    func showPageFromMenu(_ page: String) {
        statusMenuTilesView?.setSelectedPage(page)
        openPage(page)
        presentMainWindow()
    }

    @objc func showHelpFromMenu() {
        showThemedMessage(title: "EdgePilot Help", message: """
        Press the input shortcut to turn edge controls on. Swipe along a trackpad edge to use its assigned action; double-tap a corner for its corner action.

        Choose which app's controls you are editing at the top of Trackpad. Assignments are saved automatically and switch when that app becomes active.

        Media and volume controls need Accessibility permission. The pointer fallback, used only when raw trackpad access is unavailable, also needs Input Monitoring.
        """, icon: "questionmark.circle")
    }

    @objc func openMainWindow() {
        presentMainWindow()
    }

    /// Width is locked (min == max == default), but fitting-size growth
    /// from long page content (How to Use labels) can still resize the
    /// window programmatically; clamp every resize to the same width.
    /// Height stays free-form.
}
