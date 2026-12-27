import AppKit

@main
enum EdgePilotMain {
    @MainActor
    static func main() {
        // Each instance registers its own trackpad callback, so a second copy
        // would apply every gesture twice. Activate the existing one instead.
        if let bundleID = Bundle.main.bundleIdentifier,
           let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
               .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            Log.lifecycle("Second instance refused; activating pid \(existing.processIdentifier)")
            existing.activate(options: [.activateAllWindows])
            return
        }

        let application = NSApplication.shared
        // Apply the persisted Hide-from-Dock choice before run() so a hidden
        // launch never flashes a Dock icon. Absent/false keeps the Dock icon.
        let hideFromDock = UserDefaults.standard.bool(forKey: "edgePilotHideFromDock")
        application.setActivationPolicy(hideFromDock ? .accessory : .regular)
        let menuBar = makeMainMenu()
        application.mainMenu = menuBar
        application.windowsMenu = menuBar.item(withTitle: "Window")?.submenu
        application.helpMenu = menuBar.item(withTitle: "Help")?.submenu

        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    /// Full menu bar: standard app, edit, and window commands plus page
    /// navigation. Menu actions target nil so they resolve through the
    /// responder chain to `AppDelegate`.
    private static func makeMainMenu() -> NSMenu {
        let menuBar = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "EdgePilot")
        appItem.submenu = appMenu
        appMenu.addItem(NSMenuItem(title: "About EdgePilot",
                                   action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Settings…",
                                   action: #selector(AppDelegate.showSettingsFromMenu),
                                   keyEquivalent: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide EdgePilot Window",
                                   action: #selector(AppDelegate.hideMainWindow(_:)),
                                   keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "Hide Others",
                                    action: #selector(NSApplication.hideOtherApplications(_:)),
                                    keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: "Show All",
                                   action: #selector(NSApplication.unhideAllApplications(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit EdgePilot",
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        menuBar.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: NSSelectorFromString("cut:"), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Delete", action: NSSelectorFromString("delete:"), keyEquivalent: ""))
        editMenu.addItem(NSMenuItem(title: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a"))
        menuBar.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewItem.submenu = viewMenu
        viewMenu.addItem(NSMenuItem(title: "Trackpad",
                                    action: #selector(AppDelegate.showTrackpadFromMenu),
                                    keyEquivalent: "1"))
        viewMenu.addItem(NSMenuItem(title: "Apps",
                                    action: #selector(AppDelegate.showAppsFromMenu),
                                    keyEquivalent: "2"))
        menuBar.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(NSMenuItem(title: "Minimize",
                                      action: #selector(NSWindow.performMiniaturize(_:)),
                                      keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom",
                                      action: #selector(NSWindow.performZoom(_:)),
                                      keyEquivalent: ""))
        windowMenu.addItem(.separator())
        windowMenu.addItem(NSMenuItem(title: "Bring All to Front",
                                      action: #selector(NSApplication.arrangeInFront(_:)),
                                      keyEquivalent: ""))
        menuBar.addItem(windowItem)

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        helpItem.submenu = helpMenu
        helpMenu.addItem(NSMenuItem(title: "EdgePilot Help",
                                    action: #selector(AppDelegate.showHelpFromMenu),
                                    keyEquivalent: "?"))
        menuBar.addItem(helpItem)

        return menuBar
    }
}
