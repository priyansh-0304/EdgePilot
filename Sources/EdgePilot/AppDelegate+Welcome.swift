import AppKit
import QuartzCore

extension AppDelegate {
    func showWelcomePage() {
        clearContent()
        let eyebrowLabel = eyebrow("EDGEPILOT")
        let titleLine1 = label("Your trackpad,", size: 40, color: Ink.primary, weight: .bold)
        let titleLine2 = label("upgraded.", size: 40, color: Ink.accent, weight: .bold)
        let tagline = label("Swipe the edges. Tap the corners. Everything happens under your fingers.",
                            size: 15, color: Ink.muted)
        let header = vertical([eyebrowLabel, titleLine1, titleLine2, tagline], spacing: 10)
        header.alignment = .centerX
        add(header, to: content, constraints: [
            header.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            header.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 34),
            header.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -34),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 44)
        ])

        let diagram = makeTrackpadMap()
        let diagramWidth = diagram.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -68)
        diagramWidth.priority = NSLayoutConstraint.Priority(499)
        add(diagram, to: content, constraints: [
            diagram.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            diagram.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 34),
            diagram.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -34),
            diagram.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 26),
            diagram.heightAnchor.constraint(equalToConstant: 458),
            diagram.widthAnchor.constraint(lessThanOrEqualToConstant: 700),
            diagramWidth
        ])

        if let surface = diagram.subviews.first(where: { $0 is GradientSurface }) {
            let demo = DemoOverlayView()
            demoOverlay = demo
            add(demo, to: surface, constraints: [
                demo.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
                demo.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
                demo.topAnchor.constraint(equalTo: surface.topAnchor),
                demo.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
            ])
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                demo.progress = 0.12
            } else {
                let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                    guard let self, let demo = self.demoOverlay else { return }
                    self.demoProgress = (self.demoProgress + (1.0 / 30) / 8)
                        .truncatingRemainder(dividingBy: 1)
                    demo.progress = self.demoProgress
                }
                RunLoop.main.add(timer, forMode: .common)
                demoTimer = timer
            }
        }

        let tryButton = pillButton(title: "Try practice mode", action: #selector(welcomeTryPractice), accent: true)
        let exploreButton = pillButton(title: "Start exploring", action: #selector(welcomeDismiss))
        let buttons = horizontal([tryButton, exploreButton], spacing: 12)
        buttons.alignment = .centerY
        add(buttons, to: content, constraints: [
            buttons.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            buttons.topAnchor.constraint(equalTo: diagram.bottomAnchor, constant: 26)
        ])

        let hint = label("Double-tap ⌘ turns gestures on or off · Practice mode changes nothing on your Mac",
                         size: 12, color: Ink.faint)
        add(hint, to: content, constraints: [
            hint.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            hint.topAnchor.constraint(equalTo: buttons.bottomAnchor, constant: 14)
        ])
        content.bottomAnchor.constraint(greaterThanOrEqualTo: hint.bottomAnchor, constant: 36).isActive = true
    }

    func markWelcomeSeen() {
        welcomeSeen = true
        UserDefaults.standard.set(true, forKey: "edgePilotSeenWelcome")
    }

    @objc func welcomeTryPractice() {
        markWelcomeSeen()
        showingWelcome = false
        setPracticeMode(true)
        openPage("Trackpad")
        if wallpaperThemeEnabled {
            attemptPendingWakeCapture()
            refreshWallpaperTheme(force: true)
        }
    }

    @objc func welcomeDismiss() {
        markWelcomeSeen()
        showingWelcome = false
        openPage("Trackpad")
        if wallpaperThemeEnabled {
            attemptPendingWakeCapture()
            refreshWallpaperTheme(force: true)
        }
    }

    @objc func showWelcomeFromSettings() {
        showingWelcome = true
        showWelcomePage()
    }
}
