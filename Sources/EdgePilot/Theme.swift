import AppKit
import CoreGraphics
import Darwin

/// The control surface follows the person's choice instead of the system
/// appearance. The dark palette is green and lime; the light palette is
/// sage green on a pale green-grey base, so the two feel like siblings.
enum AppTheme: String {
    case dark
    case light

    static var current: AppTheme {
        get { AppTheme(rawValue: UserDefaults.standard.string(forKey: "edgePilotTheme") ?? "") ?? .dark }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "edgePilotTheme") }
    }

    var appearance: NSAppearance.Name { self == .dark ? .darkAqua : .aqua }
    var isDark: Bool { self == .dark }
}

/// What the Theme picker is set to. Auto resolves to one of the two concrete
/// palettes from the desktop picture; the manual choices stay sticky.
enum ThemeMode: String, CaseIterable {
    case auto
    case light
    case dark

    var title: String { rawValue.capitalized }
    var theme: AppTheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
enum Ink {
    /// Set while Auto is on and the desktop picture has been sampled. Every
    /// token below prefers it, so the whole control surface takes its colours
    /// from the wallpaper. Manual Light and Dark leave it nil and keep the
    /// fixed Sage palettes.
    static var wallpaper: WallpaperPalette?

    static var isDark: Bool { wallpaper?.isDark ?? AppTheme.current.isDark }

    static var background: NSColor { wallpaper?.background ?? color(0x121916, light: 0xE8EFE9) }
    static var sidebar: NSColor { wallpaper?.sidebar ?? color(0x192622, light: 0xF1F5EF) }
    static var panel: NSColor { wallpaper?.panel ?? color(0x1C2721, light: 0xFAFCF8) }
    static var raised: NSColor { wallpaper?.raised ?? color(0x202C25, light: 0xDFE9DF) }
    static var selected: NSColor { wallpaper?.selected ?? color(0x26372C, light: 0xD8E6D2) }
    static var hover: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.045)
    }
    static var stroke: NSColor { wallpaper?.stroke ?? color(0x35433A, light: 0xCBDDCB) }
    static var strokeStrong: NSColor { wallpaper?.strokeStrong ?? color(0x46584C, light: 0xA9C2A9) }
    static var muted: NSColor { wallpaper?.muted ?? color(0xA5B1A8, light: 0x5C6E60) }
    /// Tertiary text. Both values clear WCAG AA (4.5:1) on `panel`, so hints,
    /// eyebrows and notes stay legible instead of fading into the card.
    static var faint: NSColor { wallpaper?.faint ?? color(0x859387, light: 0x5C6E60) }
    /// Small secondary/tap text on chips: muted pulled halfway toward
    /// primary, so it stays readable on bright wallpapers where muted
    /// alone washes out (and gains the same contrast in dark mode).
    static var secondaryText: NSColor { muted.blended(withFraction: 0.5, of: primary) ?? muted }
    /// Symbol and focus accent: green in both fixed palettes.
    static var accent: NSColor { wallpaper?.accent ?? color(0x9ACA83, light: 0x3F7A4E) }
    /// Filled controls. Lime in the dark palette, sage green in light.
    static var fill: NSColor { wallpaper?.fill ?? color(0xD8F86A, light: 0x4C9459) }
    static var onFill: NSColor { wallpaper?.onFill ?? color(0x121916, light: 0x16240F) }
    /// Text on accent-filled selections: dark on the dark palette's sage,
    /// white on the light palette's deeper forest green.
    static var onAccent: NSColor { wallpaper?.onAccent ?? color(0x121916, light: 0xFFFFFF) }
    /// Primary text: warm white on dark, deep green-black on light.
    static var primary: NSColor { wallpaper?.primary ?? color(0xE5ECE7, light: 0x1E2B21) }
    static var surfaceTop: NSColor { wallpaper?.surfaceTop ?? color(0x202C25, light: 0xFCFEFA) }
    static var surfaceBottom: NSColor { wallpaper?.surfaceBottom ?? color(0x151E19, light: 0xDFE9DF) }
    static var hudCard: NSColor { wallpaper?.hudCard ?? color(0x1C2721, light: 0xFAFCF8) }
    static var hudText: NSColor { wallpaper?.hudText ?? color(0xE5ECE7, light: 0x1E2B21) }
    static var hudTrack: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.08)
    }
    static var hudStroke: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.10)
    }
    static var switchOff: NSColor { wallpaper?.switchOff ?? color(0x2A3830, light: 0xC9D6C6) }
    static var switchKnob: NSColor { wallpaper?.switchKnob ?? color(0xE5ECE7, light: 0xFFFFFF) }
    /// Small inset surfaces: the sidebar status block and neutral badges.
    static var inset: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.055) : NSColor(white: 0, alpha: 0.035)
    }
    static var badgeFill: NSColor {
        isDark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0, alpha: 0.05)
    }
    /// Clickable chips on the trackpad diagram.
    static var chip: NSColor { wallpaper?.chip ?? color(0x27352C, light: 0xD5E2D2) }
    /// Sidebar tint over the system material: the dark palette's green-black,
    /// or a pale sage lift in light.
    static var sidebarTint: NSColor {
        if let wallpaper { return wallpaper.sidebarTint }
        return isDark
            ? NSColor(srgbRed: 0x19 / 255, green: 0x26 / 255, blue: 0x22 / 255, alpha: 0.90)
            : NSColor(srgbRed: 0xF1 / 255, green: 0xF5 / 255, blue: 0xEF / 255, alpha: 0.80)
    }

    static func type(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        // Display sizes use semibold; label() adds tight tracking there.
        // UI/body sizes keep the requested weight.
        if size >= 24 { return .systemFont(ofSize: size, weight: .semibold) }
        return .systemFont(ofSize: size, weight: weight)
    }

    static func tracking(_ size: CGFloat) -> CGFloat {
        size < 11 ? 0.8 : 0.2
    }

    private static func color(_ dark: UInt32, light: UInt32) -> NSColor {
        let value = AppTheme.current.isDark ? dark : light
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255,
                       alpha: 1)
    }
}

/// Mission Control, App Exposé and Show Desktop are Dock commands. Asking the
/// Dock directly needs no Accessibility consent and keeps working after macOS
/// stopped launching the Mission Control app on its own.
enum DockCommand {
    static func send(_ name: String) -> Bool {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW),
              let symbol = dlsym(handle, "CoreDockSendNotification") else { return false }
        typealias SendDockNotification = @convention(c) (CFString, Int32) -> Int32
        let send = unsafeBitCast(symbol, to: SendDockNotification.self)
        let result = send(name as CFString, 0)
        Log.input("Dock command \(name) returned \(result)")
        return result == 0
    }
}
