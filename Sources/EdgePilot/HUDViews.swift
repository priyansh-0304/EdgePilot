import AppKit
import CoreGraphics
import QuartzCore

final class HUDCardView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        Ink.hudCard.setFill()
        card.fill()
        Ink.hudStroke.setStroke()
        card.lineWidth = 1
        card.stroke()
    }
}

/// Scroll-view documents are bottom-up unless flipped, which would open the
/// window at the end of a page.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Trackpad surface: a hairline-bordered plane with a slight top-to-bottom
/// falloff. It reads as a physical pad without imitating glass in the content
/// layer.
final class GradientSurface: NSView {
    private let gradient = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.startPoint = CGPoint(x: 0.5, y: 1)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        applyTheme()
        layer?.addSublayer(gradient)
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func applyTheme() {
        gradient.colors = [Ink.surfaceTop.cgColor, Ink.surfaceBottom.cgColor]
    }

    override func layout() {
        super.layout()
        gradient.frame = bounds
        gradient.cornerRadius = layer?.cornerRadius ?? 0
    }
}

@MainActor
final class LevelHUD {
    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var valueField: NSTextField?
    private var fillView: NSView?
    private var trackView: NSView?
    private var fillConstraint: NSLayoutConstraint?
    private var valueWidthConstraint: NSLayoutConstraint?
    private var hideTask: Task<Void, Never>?
    private var position: Edge = .left
    private var generation = 0
    private var heldEdges: Set<Edge> = []
    private var horizontal = false
    private var contentKind: ContentKind = .other
    /// Fired when the card appears or is ordered out, so the app can run
    /// kind-specific live sync only while that card is on screen.
    var onVisibilityChange: (() -> Void)?

    var visibleKind: ContentKind? {
        panel?.isVisible == true ? contentKind : nil
    }

    enum ContentKind {
        case volume, brightness, keyboard, media, other
    }

    private static let verticalSize = NSSize(width: 66, height: 220)
    private static let horizontalSize = NSSize(width: 220, height: 66)
    /// Bar-less card (unknown-duration scrub): icon + text only, so the
    /// panel shrinks instead of showing a big empty meter.
    private static let compactVerticalSize = NSSize(width: 66, height: 112)
    private static let compactHorizontalSize = NSSize(width: 150, height: 66)

    func show(symbol: String, value: Double, position: Edge, kind: ContentKind = .other) {
        let normalized = min(1, max(0, value))
        present(symbol: symbol,
                valueText: "\(Int((normalized * 100).rounded()))%",
                fill: normalized, position: position, kind: kind)
    }

    static func canRefresh(kind: ContentKind, currentKind: ContentKind, visible: Bool) -> Bool {
        kind == currentKind && visible
    }

    static func canRefreshVolume(kind: ContentKind, visible: Bool) -> Bool {
        canRefresh(kind: .volume, currentKind: kind, visible: visible)
    }

    /// Refreshes the visible volume meter when the system volume changes
    /// outside EdgePilot (Mac volume/mute keys, Control Center). Never
    /// overwrites a brightness, keyboard, media, or practice card.
    func refreshVolume(symbol: String, value: Double) {
        guard Self.canRefreshVolume(kind: contentKind, visible: panel?.isVisible ?? false) else { return }
        show(symbol: symbol, value: value, position: position, kind: .volume)
    }

    /// Refreshes a visible continuous level card of the same kind (brightness
    /// or keyboard) from live hardware without replacing another action's card.
    func refreshLevel(symbol: String, value: Double, kind: ContentKind) {
        guard Self.canRefresh(kind: kind, currentKind: contentKind,
                              visible: panel?.isVisible ?? false) else { return }
        show(symbol: symbol, value: value, position: position, kind: kind)
    }

    // MARK: Symbol-only badge

    private var badgePanel: NSPanel?
    private var badgeIconView: NSImageView?
    private var badgeHideTask: Task<Void, Never>?
    private var badgeGeneration = 0

    /// Compact icon-only card for one-shot toggles (Dark Mode): a lone moon
    /// or sun confirms the flip without inventing a percentage.
    func showSymbol(_ symbol: String, position: Edge) {
        if badgePanel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 56, height: 56),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            let root = HUDCardView(frame: NSRect(origin: .zero, size: NSSize(width: 56, height: 56)))
            root.autoresizingMask = [.width, .height]
            root.wantsLayer = true
            panel.contentView = root
            let icon = NSImageView()
            icon.imageScaling = .scaleProportionallyDown
            icon.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 26),
                icon.heightAnchor.constraint(equalToConstant: 26)
            ])
            badgePanel = panel
            badgeIconView = icon
        }
        guard let badgePanel, let badgeIconView else { return }
        badgeGeneration += 1
        let token = badgeGeneration
        badgeIconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        badgeIconView.contentTintColor = Ink.accent
        let wasVisible = badgePanel.isVisible
        if let screen = Self.screenForCursor() {
            badgePanel.setFrameOrigin(Self.edgeOrigin(for: badgePanel.frame.size,
                                                     position: position, on: screen))
        }
        badgePanel.alphaValue = 1
        badgePanel.orderFrontRegardless()
        // Slide in from the edge with a soft spring + fade on fresh shows.
        // A repeat while the badge is still up (rapid re-toggles, e.g.
        // Dark Mode every half second) only swaps the icon in place:
        // restarting the spring re-offsets the badge every time, so the
        // second reaction visibly jumps out of its space.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
           let layer = badgePanel.contentView?.layer {
            layer.removeAnimation(forKey: "hudInTransform")
            layer.removeAnimation(forKey: "hudInOpacity")
            if wasVisible {
                // Repeat while visible: animations removed above, none
                // re-added — the badge stays exactly where it is.
            } else {
            let offsetX: CGFloat
            let offsetY: CGFloat
            switch position {
            case .left: offsetX = -8; offsetY = 0
            case .right: offsetX = 8; offsetY = 0
            case .top: offsetX = 0; offsetY = 8
            case .bottom: offsetX = 0; offsetY = -8
            }
            let spring = CASpringAnimation(keyPath: "transform")
            spring.fromValue = CATransform3DMakeTranslation(offsetX, offsetY, 0)
            spring.toValue = CATransform3DIdentity
            spring.damping = 28 // ≈0.8 damping ratio at stiffness 300, mass 1
            spring.stiffness = 300
            spring.mass = 1
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.18
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(spring, forKey: "hudInTransform")
            layer.add(fade, forKey: "hudInOpacity")
            }
        }
        badgeHideTask?.cancel()
        badgeHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, self.badgeGeneration == token, let badgePanel = self.badgePanel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                badgePanel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.badgeGeneration == token else { return }
                    self.badgePanel?.orderOut(nil)
                    self.badgePanel?.alphaValue = 1
                }
            })
        }
    }

    /// Same card with caller-supplied text, e.g. media position as time.
    func showText(symbol: String, valueText: String, fill: Double, position: Edge) {
        present(symbol: symbol, valueText: valueText,
                fill: min(1, max(0, fill)), position: position, kind: .other)
    }

    // MARK: Compact confirmation

    private var confirmationPanel: NSPanel?
    private var confirmationIconView: NSImageView?
    private var confirmationLabel: NSTextField?
    private var confirmationHideTask: Task<Void, Never>?
    private var confirmationGeneration = 0

    /// Compact icon + word confirmation for one-shot actions (Undo / Redo).
    /// No meter or empty track: there is no level to show, just what ran.
    func showConfirmation(symbol: String, valueText: String, position: Edge) {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let textWidth = (valueText as NSString).size(withAttributes: [.font: font]).width
        let width = min(180, max(104, ceil(textWidth) + 58))
        let size = NSSize(width: width, height: 44)
        if confirmationPanel == nil {
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            let root = HUDCardView(frame: NSRect(origin: .zero, size: size))
            root.autoresizingMask = [.width, .height]
            root.wantsLayer = true
            panel.contentView = root
            let icon = NSImageView()
            icon.imageScaling = .scaleProportionallyDown
            icon.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(icon)
            let label = NSTextField(labelWithString: valueText)
            label.font = font
            label.alignment = .left
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(label)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
                icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 18),
                icon.heightAnchor.constraint(equalToConstant: 18),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
                label.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -14),
                label.centerYAnchor.constraint(equalTo: root.centerYAnchor)
            ])
            confirmationPanel = panel
            confirmationIconView = icon
            confirmationLabel = label
        }
        guard let confirmationPanel, let confirmationIconView, let confirmationLabel else { return }
        confirmationGeneration += 1
        let token = confirmationGeneration
        confirmationIconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        confirmationIconView.contentTintColor = Ink.accent
        confirmationLabel.stringValue = valueText
        confirmationLabel.font = font
        confirmationLabel.textColor = Ink.hudText
        let wasVisible = confirmationPanel.isVisible
        if let screen = Self.screenForCursor() {
            confirmationPanel.setFrame(
                NSRect(origin: Self.edgeOrigin(for: size, position: position, on: screen), size: size),
                display: true)
        }
        confirmationPanel.contentView?.needsDisplay = true
        confirmationPanel.alphaValue = 1
        confirmationPanel.orderFrontRegardless()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
           let layer = confirmationPanel.contentView?.layer {
            layer.removeAnimation(forKey: "hudInTransform")
            layer.removeAnimation(forKey: "hudInOpacity")
            if !wasVisible {
                let offsetX: CGFloat
                let offsetY: CGFloat
                switch position {
                case .left: offsetX = -8; offsetY = 0
                case .right: offsetX = 8; offsetY = 0
                case .top: offsetX = 0; offsetY = 8
                case .bottom: offsetX = 0; offsetY = -8
                }
                let spring = CASpringAnimation(keyPath: "transform")
                spring.fromValue = CATransform3DMakeTranslation(offsetX, offsetY, 0)
                spring.toValue = CATransform3DIdentity
                spring.damping = 28
                spring.stiffness = 300
                spring.mass = 1
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.duration = 0.18
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(spring, forKey: "hudInTransform")
                layer.add(fade, forKey: "hudInOpacity")
            }
        }
        confirmationHideTask?.cancel()
        confirmationHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, self.confirmationGeneration == token,
                  let panel = self.confirmationPanel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.confirmationGeneration == token else { return }
                    self.confirmationPanel?.orderOut(nil)
                    self.confirmationPanel?.alphaValue = 1
                }
            })
        }
    }

    /// Where an edge card sits on a screen: centred on the edge it came from.
    private static func edgeOrigin(for size: NSSize, position: Edge, on screen: NSScreen) -> NSPoint {
        let visible = screen.visibleFrame
        let margin: CGFloat = 14
        switch position {
        case .left:
            return NSPoint(x: visible.minX + margin, y: visible.midY - size.height / 2)
        case .right:
            return NSPoint(x: visible.maxX - size.width - margin, y: visible.midY - size.height / 2)
        case .top:
            return NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - margin)
        case .bottom:
            return NSPoint(x: visible.midX - size.width / 2, y: visible.minY + margin)
        }
    }

    /// Scrub HUD with the target app's icon in place of the waveform symbol,
    /// so the meter says whose playback is moving (Spotify, Brave, …).
    func showScrub(valueText: String, fill: Double, position: Edge, showsBar: Bool = true) {
        present(symbol: "waveform", valueText: valueText,
                fill: min(1, max(0, fill)), position: position,
                iconImage: MediaActions.scrubTargetIcon, kind: .media,
                showsBar: showsBar)
    }

    /// Updates the visible scrub card when a delayed position query lands.
    func refreshScrub(valueText: String, fill: Double) {
        guard Self.canRefresh(kind: .media, currentKind: contentKind,
                              visible: panel?.isVisible ?? false) else { return }
        present(symbol: "waveform", valueText: valueText,
                fill: min(1, max(0, fill)), position: position,
                iconImage: MediaActions.scrubTargetIcon, kind: .media)
    }

    /// The screen the cursor is on, so the meter follows multi-monitor setups.
    private static func screenForCursor() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Shown when the system rejects the change, so a failed adjustment is not
    /// indistinguishable from no gesture at all.
    func showUnavailable(symbol: String, position: Edge) {
        present(symbol: symbol, valueText: "n/a", fill: 0, position: position, kind: .other)
    }

    func applyTheme() {
        iconView?.contentTintColor = Ink.accent
        valueField?.textColor = Ink.hudText
        fillView?.layer?.backgroundColor = Ink.fill.cgColor
        trackView?.layer?.backgroundColor = Ink.hudTrack.cgColor
        panel?.contentView?.needsDisplay = true
        badgeIconView?.contentTintColor = Ink.accent
        confirmationIconView?.contentTintColor = Ink.accent
        confirmationLabel?.textColor = Ink.hudText
        confirmationPanel?.contentView?.needsDisplay = true
    }

    private func present(symbol: String, valueText: String, fill normalized: Double, position: Edge, iconImage: NSImage? = nil, kind: ContentKind, showsBar: Bool = true) {
        let wantsHorizontal = position == .top || position == .bottom
        if panel == nil || horizontal != wantsHorizontal {
            build(horizontal: wantsHorizontal)
        }
        guard let panel, let iconView, let valueField, let fillView else { return }

        generation += 1
        self.position = position
        self.contentKind = kind
        panel.alphaValue = 1

        iconView.image = iconImage
            ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        applyTheme()

        // Time text ("12:34 / 48:10") is far wider than a percentage. Size
        // the label to the text instead of truncating it; on the narrow
        // vertical card, stack position over duration on two lines.
        var displayText = valueText
        if !wantsHorizontal, valueText.contains(":") {
            let parts = valueText.components(separatedBy: " / ")
            if parts.count == 2 { displayText = parts[0] + "\n" + parts[1] }
        }
        valueField.stringValue = displayText
        valueField.maximumNumberOfLines = wantsHorizontal ? 1 : 2
        valueField.lineBreakMode = wantsHorizontal ? .byTruncatingTail : .byWordWrapping
        let font = valueField.font ?? .systemFont(ofSize: 15, weight: .semibold)
        let longestLine = displayText.components(separatedBy: "\n")
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let minimumWidth: CGFloat = wantsHorizontal ? 42 : 54
        let maximumWidth: CGFloat = wantsHorizontal ? 150 : 56
        valueWidthConstraint?.constant = min(maximumWidth, max(minimumWidth, longestLine + 6))

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fillConstraint?.isActive = false
        let constraint: NSLayoutConstraint
        if wantsHorizontal {
            constraint = fillView.widthAnchor.constraint(equalTo: fillView.superview!.widthAnchor,
                                                         multiplier: normalized)
        } else {
            constraint = fillView.heightAnchor.constraint(equalTo: fillView.superview!.heightAnchor,
                                                          multiplier: normalized)
        }
        constraint.isActive = true
        fillConstraint = constraint
        // Unknown-duration scrub hides the track entirely: an empty bar
        // still reads as a progress bar with missing data.
        trackView?.isHidden = !showsBar
        fillView.isHidden = !showsBar

        let targetSize = showsBar
            ? (wantsHorizontal ? Self.horizontalSize : Self.verticalSize)
            : (wantsHorizontal ? Self.compactHorizontalSize : Self.compactVerticalSize)
        if panel.frame.size != targetSize {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: targetSize), display: true)
        }

        // The meter follows the edge it came from: sides sit at the vertical
        // centre of their screen edge, top and bottom sit at the horizontal
        // centre of theirs.
        if let screen = Self.screenForCursor() {
            panel.setFrameOrigin(Self.edgeOrigin(for: panel.frame.size,
                                                 position: position, on: screen))
        }
        panel.contentView?.needsDisplay = true
        // Fresh show: grow/fade in from 0.96. Repeat shows: the fill tweens
        // from its current presentation value (animator layout), so rapid
        // further swipes retarget smoothly instead of snapping.
        let wasVisible = panel.isVisible
        panel.orderFrontRegardless()
        onVisibilityChange?()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.contentView?.animator().layoutSubtreeIfNeeded()
        })
        if !wasVisible, !reduceMotion, let layer = panel.contentView?.layer {
            layer.removeAnimation(forKey: "hudIn")
            layer.removeAnimation(forKey: "hudInScale")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.12
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let scale = CABasicAnimation(keyPath: "transform")
            scale.fromValue = CATransform3DMakeScale(0.96, 0.96, 1)
            scale.toValue = CATransform3DIdentity
            scale.duration = 0.12
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "hudIn")
            layer.add(scale, forKey: "hudInScale")
        }

        if heldEdges.isEmpty {
            scheduleHide()
        } else {
            hideTask?.cancel()
            hideTask = nil
        }
    }

    /// A contact resting on an edge keeps its meter up. The hide countdown
    /// starts only after every held edge is released.
    func setHeld(_ edge: Edge, held: Bool) {
        if held { heldEdges.insert(edge) } else { heldEdges.remove(edge) }
        if held {
            hideTask?.cancel()
            hideTask = nil
        } else if heldEdges.isEmpty {
            scheduleHide()
        }
    }

    func releaseAll() {
        heldEdges.removeAll()
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            self.fadeOut(generation: self.generation)
        }
    }

    /// Slides the card off its own screen edge while fading, instead of
    /// vanishing between frames.
    private func fadeOut(generation token: Int) {
        guard let panel else { return }
        let distance = (horizontal ? panel.frame.height : panel.frame.width) + 24
        var target = panel.frame.origin
        switch position {
        case .left: target.x -= distance
        case .right: target.x += distance
        case .top: target.y += distance
        case .bottom: target.y -= distance
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(target)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
                self.onVisibilityChange?()
            }
        })
    }

    private func build(horizontal: Bool) {
        panel?.orderOut(nil)
        panel = nil
        iconView = nil
        valueField = nil
        fillView = nil
        trackView = nil
        fillConstraint = nil
        valueWidthConstraint = nil
        hideTask?.cancel()
        hideTask = nil

        let size = horizontal ? Self.horizontalSize : Self.verticalSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let root = HUDCardView(frame: NSRect(origin: .zero, size: size))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        panel.contentView = root

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)
        icon.contentTintColor = Ink.accent
        icon.imageScaling = .scaleProportionallyDown

        let value = NSTextField(labelWithString: "0%")
        value.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        value.textColor = Ink.hudText
        value.alignment = .center

        let track = NSView()
        track.wantsLayer = true
        track.layer?.backgroundColor = Ink.hudTrack.cgColor
        track.layer?.cornerRadius = 4

        let fill = NSView()
        fill.wantsLayer = true
        fill.layer?.backgroundColor = Ink.fill.cgColor
        fill.layer?.cornerRadius = 4

        for view in [icon, value, track] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)

        if horizontal {
            let valueWidth = value.widthAnchor.constraint(equalToConstant: 42)
            valueWidthConstraint = valueWidth
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
                icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                value.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
                value.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                valueWidth,

                track.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
                track.trailingAnchor.constraint(equalTo: value.leadingAnchor, constant: -12),
                track.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                track.heightAnchor.constraint(equalToConstant: 8),

                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fill.topAnchor.constraint(equalTo: track.topAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor)
            ])
            fillConstraint = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: 0)
        } else {
            let valueWidth = value.widthAnchor.constraint(equalToConstant: 54)
            valueWidthConstraint = valueWidth
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                icon.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                value.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                value.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 4),
                valueWidth,

                track.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                track.topAnchor.constraint(equalTo: value.bottomAnchor, constant: 8),
                track.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
                track.widthAnchor.constraint(equalToConstant: 8),

                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fill.trailingAnchor.constraint(equalTo: track.trailingAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor)
            ])
            fillConstraint = fill.heightAnchor.constraint(equalTo: track.heightAnchor, multiplier: 0)
        }
        fillConstraint?.isActive = true

        self.panel = panel
        iconView = icon
        valueField = value
        fillView = fill
        trackView = track
        self.horizontal = horizontal
    }
}

/// Covers only the built-in panel with black while its brightness is at zero.
/// DisplayServices cannot go below the panel's ~8-nit hardware floor, so a
/// borderless window supplies the actual black. It is removed by any
/// brightness increase, the input toggle, or app termination; because it
/// belongs to the process, a crash takes it down too.
@MainActor
final class BrightnessBlackout {
    private var windows: [NSWindow] = []
    private var pendingShow: DispatchWorkItem?
    private var keyMonitor: Any?
    private var localKeyMonitor: Any?
    private var poll: Timer?
    private var builtinDisplayIDs: [CGDirectDisplayID] = []
    private var cursorObservers: [NSObjectProtocol] = []

    /// Engagement is debounced: the cover only appears after the level
    /// stays below the engage threshold for this long. A finger hovering
    /// at the bottom trembles across 1% repeatedly; engaging instantly
    /// toggled the cover (true black <-> panel floor) on every crossing.
    /// Release is immediate, so rising shows the screen at 1% again.
    private static let engageDelay: TimeInterval = 0.3

    var isActive: Bool { !windows.isEmpty || pendingShow != nil }
    /// Called after the hardware brightness rises past the blackout floor
    /// and the cover is dismissed, so cached levels/chips can adopt it.
    var onHardwareLifted: ((CGDirectDisplayID, Double) -> Void)?

    /// Invisible cursor used while the blackout covers the display.
    /// `CGDisplayHideCursor` reports success but leaves the pointer visible
    /// for a background app; AppKit only honors the cursor for a key window.
    /// The blackout is a non-activating panel that becomes key without
    /// replacing the frontmost app, so the pointer can still be replaced.
    private static let transparentCursor: NSCursor = {
        let side = 32
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        memset(rep.bitmapData!, 0, rep.bytesPerRow * rep.pixelsHigh)
        rep.size = NSSize(width: side, height: side)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
    }()

    private final class BlackoutWindow: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class BlackoutCursorView: NSView {
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: BrightnessBlackout.transparentCursor)
        }
        override func cursorUpdate(with event: NSEvent) {
            BrightnessBlackout.transparentCursor.set()
        }
        override func mouseEntered(with event: NSEvent) {
            BrightnessBlackout.transparentCursor.set()
        }
        override func mouseMoved(with event: NSEvent) {
            BrightnessBlackout.transparentCursor.set()
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas { removeTrackingArea(area) }
            addTrackingArea(NSTrackingArea(rect: bounds,
                                           options: [.mouseMoved, .mouseEnteredAndExited,
                                                     .cursorUpdate, .activeAlways, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
    }

    func setActive(_ active: Bool) {
        if active { scheduleShow() } else { dismiss() }
    }

    private func scheduleShow() {
        guard windows.isEmpty, pendingShow == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingShow = nil
            self.show()
        }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.engageDelay, execute: work)
    }

    private func cancelPendingShow() {
        pendingShow?.cancel()
        pendingShow = nil
    }

    func dismiss() {
        cancelPendingShow()
        poll?.invalidate()
        poll = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        localKeyMonitor = nil
        for observer in cursorObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        cursorObservers.removeAll()
        for window in windows {
            window.contentView = nil
            window.orderOut(nil)
        }
        windows.removeAll()
        builtinDisplayIDs.removeAll()
        NSCursor.arrow.set()
    }

    private func show() {
        guard windows.isEmpty else { return }
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0 else { continue }
            let displayID = CGDirectDisplayID(number.uint32Value)
            let window = BlackoutWindow(contentRect: screen.frame,
                                        styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered,
                                        defer: false,
                                        screen: screen)
            window.isFloatingPanel = true
            window.becomesKeyOnlyIfNeeded = false
            window.hidesOnDeactivate = false
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            // Above the menu bar (level 25): .mainMenu (24) left it visible.
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.ignoresMouseEvents = false
            window.acceptsMouseMovedEvents = true
            window.contentView = BlackoutCursorView(frame: NSRect(origin: .zero, size: screen.frame.size))
            // Feedback, not content for a screen recording.
            window.sharingType = .none
            window.orderFrontRegardless()
            // The key window owns the cursor; being key without activating
            // EdgePilot is what lets a background gesture hide the pointer.
            window.makeKey()
            windows.append(window)
            builtinDisplayIDs.append(displayID)
        }
        guard !windows.isEmpty else { return }
        // A black screen still showing the pointer is not a blackout; replace
        // it with a transparent cursor for as long as the cover is up.
        Self.transparentCursor.set()
        // AppKit only honors a custom cursor while the panel is key and the app
        // is active. If another app takes activation while the cover is up,
        // re-key the panel and reclaim the cursor so the pointer cannot
        // reappear over the blackout.
        observeCursorVisibility()
        // The hardware brightness keys are handled by the system, not by
        // EdgePilot, so watch the panel itself: raising brightness any way at
        // all has to remove the cover, or the screen would look stuck black.
        poll = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let lifted = self.builtinDisplayIDs.compactMap { id -> (CGDirectDisplayID, Double)? in
                    guard let level = DisplayBrightness.builtinLevel(id),
                          level >= Float(DisplayBrightness.blackoutReleaseLevel) else { return nil }
                    return (id, Double(level))
                }.first
                if let lifted {
                    self.dismiss()
                    self.onHardwareLifted?(lifted.0, lifted.1)
                } else if !NSApp.isActive || self.windows.contains(where: { !$0.isKeyWindow }) {
                    self.keepCursorHidden()
                } else {
                    Self.transparentCursor.set()
                }
            }
        }
        // Common modes so the watch keeps running during menu tracking too.
        RunLoop.main.add(poll!, forMode: .common)
        // Any key press is an escape hatch when gestures are the only way out.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
            DispatchQueue.main.async { self?.dismiss() }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.dismiss()
            return event
        }
    }

    private func observeCursorVisibility() {
        let center = NotificationCenter.default
        let appNames: [Notification.Name] = [
            NSApplication.didResignActiveNotification,
            NSApplication.didBecomeActiveNotification
        ]
        for name in appNames {
            cursorObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.keepCursorHidden()
            })
        }
        for window in windows {
            cursorObservers.append(center.addObserver(forName: NSWindow.didResignKeyNotification,
                                                      object: window, queue: .main) { [weak self] _ in
                self?.keepCursorHidden()
            })
        }
    }

    private func keepCursorHidden() {
        guard !windows.isEmpty else { return }
        if NSApp.isHidden {
            NSApp.unhide(nil)
        }
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        for window in windows where !window.isKeyWindow {
            window.makeKey()
        }
        Self.transparentCursor.set()
    }
}

/// Small transient confirmation used only when the menu bar is out of reach
/// (a full-screen app is in front), so the hotkey still reports its state.
/// Practice-mode feedback reuses it as a general message pill.
@MainActor
final class InputHUD {
    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var textField: NSTextField?
    private var hideTask: Task<Void, Never>?
    private var generation = 0

    private static let size = NSSize(width: 176, height: 46)

    func show(on: Bool) {
        display(symbolName: on ? "rectangle.split.2x2.fill" : "rectangle.split.2x2",
                highlighted: on,
                text: on ? "Input on" : "Input off")
    }

    /// Transient message for practice-mode feedback, where the
    /// sidebar status line alone is too easy to miss.
    func showMessage(_ message: String, symbolName: String) {
        display(symbolName: symbolName, highlighted: true, text: message)
    }

    private func display(symbolName: String, highlighted: Bool, text: String) {
        buildIfNeeded()
        guard let panel, let iconView, let textField else { return }

        generation += 1
        let token = generation
        hideTask?.cancel()
        hideTask = nil

        iconView.image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: text
        )
        iconView.contentTintColor = highlighted ? Ink.accent : Ink.muted
        textField.stringValue = text
        textField.textColor = Ink.primary
        // Follow EdgePilot's palette even when a full-screen app is in front;
        // without an explicit appearance the borderless panel inherits the
        // system look and flips black/white under the active app.
        applyTheme()

        let cursorScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        var origin: NSPoint?
        if let screen = cursorScreen ?? NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let margin: CGFloat = 16
            origin = NSPoint(
                x: visible.maxX - panel.frame.width - margin,
                y: visible.maxY - panel.frame.height - 60
            )
        }
        let wasVisible = panel.isVisible
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let origin {
            if reduceMotion {
                panel.setFrameOrigin(origin)
                panel.alphaValue = 1
            } else if wasVisible {
                // Re-show mid-entrance (e.g. toggling input back off
                // within the 220 ms slide-in): retarget from the current
                // presentation position instead of snapping to the
                // resting origin, which read as a sudden downward jump.
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.15
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1
                    panel.animator().setFrameOrigin(origin)
                })
            } else {
                // Slide down 8 pt from above the top edge while fading in.
                panel.setFrameOrigin(NSPoint(x: origin.x, y: origin.y + 8))
                panel.alphaValue = 0
            }
        } else {
            panel.alphaValue = 1
        }
        panel.orderFrontRegardless()
        if !wasVisible, !reduceMotion, let origin {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrameOrigin(origin)
            })
        }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.fadeOut(token: token)
        }
    }

    /// Re-pins the panel to the current palette. Called on every show and
    /// whenever the app's appearance is refreshed (e.g. returning from a
    /// full-screen Space) so the banner never falls back to system grey.
    func applyTheme() {
        guard let panel else { return }
        panel.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        panel.contentView?.layer?.backgroundColor = Ink.panel.withAlphaComponent(0.98).cgColor
        panel.contentView?.layer?.borderColor = Ink.strokeStrong.cgColor
    }

    private func fadeOut(token: Int) {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.panel?.orderOut(nil)
                self.panel?.alphaValue = 1
            }
        })
    }

    private func buildIfNeeded() {
        guard panel == nil else { return }

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        // Transient feedback, not part of the screen the person is capturing.
        panel.sharingType = .none

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Ink.panel.withAlphaComponent(0.98).cgColor
        root.layer?.cornerRadius = 12
        root.layer?.cornerCurve = .continuous
        root.layer?.borderWidth = 1
        root.layer?.borderColor = Ink.strokeStrong.cgColor
        panel.contentView = root

        let icon = NSImageView()
        icon.contentTintColor = Ink.accent
        icon.imageScaling = .scaleProportionallyDown
        icon.translatesAutoresizingMaskIntoConstraints = false

        let text = NSTextField(labelWithString: "Input on")
        text.font = Ink.type(12, .semibold)
        text.textColor = Ink.primary
        text.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(icon)
        root.addSubview(text)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 17),
            icon.heightAnchor.constraint(equalToConstant: 17),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 9),
            text.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -14),
            text.centerYAnchor.constraint(equalTo: root.centerYAnchor)
        ])

        self.panel = panel
        iconView = icon
        textField = text
    }
}

/// A single stroke drawn normalized into the view (position/scale free), in
/// accent ink. Used for saved-symbol previews, the training slots, and the
/// live bottom overlay while a symbol is being drawn.
final class StrokePreviewView: NSView {
    var strokePoints: [SymbolPoint] = [] {
        didSet { needsDisplay = true }
    }
    /// The other training samples, drawn faintly behind the main stroke so
    /// a saved-symbol preview shows the set it was taught from.
    var ghostStrokes: [[SymbolPoint]] = [] {
        didSet { needsDisplay = true }
    }
    /// Draw in true trackpad coordinates (0...1 across the view) instead of
    /// normalizing the bounding box to fill it. Used on trackpad-shaped
    /// capture surfaces, where the stroke should sit where it was drawn.
    var useRawCoordinates = false {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Chaikin smoothing for live/raw drawing, kept faithful to the hand.
    private func smoothed(_ points: [SymbolPoint]) -> [SymbolPoint] {
        StrokeRegularizer.chaikin(points)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard strokePoints.count > 1 else { return }
        let inset = bounds.insetBy(dx: 8, dy: 8)
        guard inset.width > 0, inset.height > 0 else { return }
        if useRawCoordinates {
            let path = NSBezierPath()
            for (index, point) in smoothed(strokePoints).enumerated() {
                let mapped = NSPoint(x: inset.minX + CGFloat(min(1, max(0, point.x))) * inset.width,
                                     y: inset.minY + CGFloat(min(1, max(0, point.y))) * inset.height)
                if index == 0 { path.move(to: mapped) } else { path.line(to: mapped) }
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            Ink.accent.setStroke()
            path.lineWidth = 2.5
            path.stroke()
            return
        }
        // One shared transform over the main stroke and its ghosts, so the
        // faint samples sit exactly where they were drawn relative to it.
        // Normalized trackpad coordinates span a pad ~1.5x wider than tall,
        // so a physical circle has a taller normalized bounding box and
        // would render as a vertical oval. Correct x by the pad aspect
        // first, so shapes appear as they were drawn on the glass.
        let aspect: Double = 1.52
        let allPoints = strokePoints + ghostStrokes.flatMap { $0 }
        let xs = allPoints.map { $0.x * aspect }
        let ys = allPoints.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return }
        // Fit by a single points-per-unit factor so the shape's own aspect
        // is preserved inside whatever box it is drawn in. (Scaling x by
        // the box width and y by its height separately flattened every
        // shape in wide boxes — the wide-tent triangle.)
        let correctedWidth = max(maxX - minX, 1e-9)
        let correctedHeight = max(maxY - minY, 1e-9)
        let fitScale = min(Double(inset.width) / correctedWidth,
                           Double(inset.height) / correctedHeight)
        let centerX = (minX + maxX) / 2
        let centerY = (minY + maxY) / 2
        func path(for points: [SymbolPoint]) -> NSBezierPath {
            // Saved previews get the adaptive cleanup (simplify, then
            // straight or smoothed by point count); recognition uses raw.
            let path = NSBezierPath()
            for (index, point) in StrokeRegularizer.regularized(points).enumerated() {
                let x = inset.midX + CGFloat((point.x * aspect - centerX) * fitScale)
                let y = inset.midY + CGFloat((point.y - centerY) * fitScale)
                if index == 0 { path.move(to: NSPoint(x: x, y: y)) }
                else { path.line(to: NSPoint(x: x, y: y)) }
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            return path
        }
        for ghost in ghostStrokes where ghost.count > 1 {
            Ink.accent.withAlphaComponent(0.28).setStroke()
            let ghostPath = path(for: ghost)
            ghostPath.lineWidth = 2
            ghostPath.stroke()
        }
        Ink.accent.setStroke()
        let mainPath = path(for: strokePoints)
        mainPath.lineWidth = 3
        mainPath.stroke()
    }
}

/// Small non-activating, mouse-ignoring card near the bottom centre showing
/// the stroke being drawn in normal use. Shown only while a stroke is
/// claimed; hidden on finish/cancel.
@MainActor
final class LiveStrokeOverlay {
    private var panel: NSPanel?
    private var preview: StrokePreviewView?

    func show(points: [SymbolPoint]) {
        buildIfNeeded()
        guard let panel, let preview else { return }
        preview.strokePoints = points
        if !panel.isVisible {
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main ?? NSScreen.screens.first {
                let visible = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(
                    x: visible.midX - panel.frame.width / 2,
                    y: visible.minY + 16))
            }
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        panel?.orderOut(nil)
        preview?.strokePoints = []
    }

    func applyTheme() {
        panel?.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        panel?.contentView?.needsDisplay = true
        preview?.needsDisplay = true
    }

    private func buildIfNeeded() {
        guard panel == nil else { return }
        let size = NSSize(width: 176, height: 120)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: Ink.isDark ? .darkAqua : .aqua)
        panel.sharingType = .none
        let root = HUDCardView(frame: NSRect(origin: .zero, size: size))
        root.autoresizingMask = [.width, .height]
        panel.contentView = root
        let preview = StrokePreviewView(frame: root.bounds.insetBy(dx: 10, dy: 10))
        preview.autoresizingMask = [.width, .height]
        root.addSubview(preview)
        self.panel = panel
        self.preview = preview
    }
}

/// Practice-mode contact dots over the trackpad diagram. Points are
/// normalized trackpad coordinates (0 at left/bottom, 1 at right/top),
/// matching NSView's bottom-up drawing directly. The system pointer is
/// deliberately left visible: it is the screen cursor, the dots are the
/// pad, and hiding it over the diagram made its position unknowable.
final class ContactOverlayView: NSView {
    var points: [CGPoint] = []
    /// Forming symbol stroke in practice, drawn as a polyline over the dots.
    var strokePoints: [CGPoint] = [] {
        didSet { needsDisplay = true }
    }
    /// Set by the app delegate to echo the surface that enabled practice;
    /// the Esc hint appears only in a Practice mode session.
    var captionText = "Practice mode · live touch · Esc to exit" {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        if isHidden == false {
            let caption = captionText
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: Ink.muted
            ]
            let size = caption.size(withAttributes: attrs)
            // Just below the centred "Edges adjust · corners act" stack, so
            // the caption shares its centre line instead of colliding with
            // the top edge chip.
            caption.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: bounds.height / 2 - 40),
                         withAttributes: attrs)
        }
        if strokePoints.count > 1 {
            let path = NSBezierPath()
            for (index, point) in strokePoints.enumerated() {
                let mapped = NSPoint(x: point.x * bounds.width, y: point.y * bounds.height)
                if index == 0 { path.move(to: mapped) } else { path.line(to: mapped) }
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            Ink.accent.withAlphaComponent(0.9).setStroke()
            path.lineWidth = 3
            path.stroke()
        }
        for point in points {
            let center = CGPoint(x: point.x * bounds.width, y: point.y * bounds.height)
            let rect = CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)
            let path = NSBezierPath(ovalIn: rect)
            Ink.accent.withAlphaComponent(0.85).setFill()
            path.fill()
            NSColor.white.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }
}

/// Animated demo dot for the welcome hero: travels the trackpad surface
/// perimeter, pulsing at corners and edge midpoints as it passes.
final class DemoOverlayView: NSView {
    var progress: Double = 0 {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func perimeterPoint(in rect: NSRect, at fraction: Double) -> CGPoint {
        // Clockwise from the top-left corner (draw coordinates are y-up).
        let perimeter = 2 * (rect.width + rect.height)
        var distance = (fraction.truncatingRemainder(dividingBy: 1) + 1)
            .truncatingRemainder(dividingBy: 1) * perimeter
        if distance < rect.width {
            return CGPoint(x: rect.minX + distance, y: rect.maxY)
        }
        distance -= rect.width
        if distance < rect.height {
            return CGPoint(x: rect.maxX, y: rect.maxY - distance)
        }
        distance -= rect.height
        if distance < rect.width {
            return CGPoint(x: rect.maxX - distance, y: rect.minY)
        }
        distance -= rect.width
        return CGPoint(x: rect.minX, y: rect.minY + distance)
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 30, dy: 30)
        let perimeter = 2 * (inset.width + inset.height)
        let cornerFraction = inset.width / perimeter
        let anchors = [0.0, cornerFraction, 0.5, 0.5 + cornerFraction]
        for anchor in anchors {
            let travelled = progress - anchor
            let wrapped = travelled - floor(travelled)
            guard wrapped < 0.06 else { continue }
            let center = perimeterPoint(in: inset, at: anchor)
            let phase = wrapped / 0.06
            let radius = 10 + phase * 30
            let ring = NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                   width: radius * 2, height: radius * 2))
            Ink.accent.withAlphaComponent(Double(1 - phase) * 0.7).setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
        let dot = perimeterPoint(in: inset, at: progress)
        let shadow = NSShadow()
        shadow.shadowColor = Ink.accent
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = .zero
        shadow.set()
        Ink.accent.setFill()
        let dotPath = NSBezierPath(ovalIn: CGRect(x: dot.x - 9, y: dot.y - 9, width: 18, height: 18))
        dotPath.fill()
        shadow.set()
        Ink.accent.setFill()
        NSColor.white.setStroke()
        dotPath.lineWidth = 2
        dotPath.stroke()
    }
}

/// The thin rail under an edge chip's primary row. Continuous actions fill it
/// like a level meter; App Switch fills evenly spaced steps from the left, so
/// a relative action never pretends to have an absolute position. Every step
/// keeps the same height and rhythm, which is what stops the row from reading
/// as a dashed/broken bar.
final class ChipRailView: NSView {
    enum Style {
        case meter(Double)
        case steps(Int)
    }

    var style: Style = .meter(0) {
        didSet { needsDisplay = true }
    }

    private static let stepCount = 7

    /// The empty part of the rail needs to stay visible against the chip, so
    /// it is a touch stronger than the global inset fill.
    private var trackColor: NSColor {
        Ink.isDark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.08)
    }

    override func draw(_ dirtyRect: NSRect) {
        switch style {
        case .meter(let value):
            let track = NSBezierPath(roundedRect: bounds, xRadius: 1.5, yRadius: 1.5)
            trackColor.setFill()
            track.fill()
            let fraction = min(1, max(0, value))
            guard fraction > 0.004 else { return }
            let width = max(bounds.height, bounds.width * fraction)
            Ink.fill.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: bounds.height),
                         xRadius: 1.5, yRadius: 1.5).fill()
        case .steps(let lit):
            // Seven equal pips, always visible: at rest they read as a step
            // rail (not a level), and a live switcher session fills them from
            // the left one step at a time.
            let count = CGFloat(Self.stepCount)
            let gap: CGFloat = 3
            let width = max(1, (bounds.width - gap * (count - 1)) / count)
            let clamped = min(Self.stepCount, max(0, lit))
            for index in 0..<Self.stepCount {
                let rect = NSRect(x: CGFloat(index) * (width + gap), y: 0,
                                  width: width, height: bounds.height)
                (index < clamped ? Ink.fill : trackColor).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }
}
