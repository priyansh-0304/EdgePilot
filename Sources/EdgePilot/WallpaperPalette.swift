import AppKit

/// A complete control-surface palette generated from the desktop picture.
///
/// The surfaces keep a light or dark base from the wallpaper's brightness and
/// take their hue from the picture; the accent comes from its most saturated
/// region. Saturation is normalised so muted photographs still read as
/// coloured and neon pictures are toned down, and text/on-accent colours are
/// chosen by contrast.
struct WallpaperPalette {
    let isDark: Bool
    let background: NSColor
    let sidebar: NSColor
    let panel: NSColor
    let raised: NSColor
    let selected: NSColor
    let stroke: NSColor
    let strokeStrong: NSColor
    let muted: NSColor
    let faint: NSColor
    let accent: NSColor
    let fill: NSColor
    let onFill: NSColor
    let onAccent: NSColor
    let primary: NSColor
    let surfaceTop: NSColor
    let surfaceBottom: NSColor
    let hudCard: NSColor
    let hudText: NSColor
    let switchOff: NSColor
    let switchKnob: NSColor
    let chip: NSColor
    let sidebarTint: NSColor

    init(seed: WallpaperPaletteSeed) {
        isDark = seed.isDark
        let h = seed.surfaceHue
        let s = seed.surfaceSaturation
        let ah = seed.accentHue
        let asat = seed.accentSaturation

        if seed.isDark {
            background = Self.hsb(h, s * 0.72, 0.072)
            sidebar = Self.hsb(h, s * 0.82, 0.094)
            panel = Self.hsb(h, s * 0.78, 0.108)
            raised = Self.hsb(h, s, 0.142)
            selected = Self.hsb(h, min(s * 1.12, 0.46), 0.182)
            stroke = Self.hsb(h, s * 0.88, 0.272)
            strokeStrong = Self.hsb(h, s, 0.360)
            muted = Self.hsb(h, max(0.04, s * 0.22), 0.690)
            faint = Self.hsb(h, max(0.03, s * 0.18), 0.520)
            primary = Self.hsb(h, min(0.08, s * 0.10), 0.932)
            accent = Self.accentColor(hue: ah, saturation: asat, against: panel, isDark: true)
            fill = Self.hsb(ah, asat, 0.850)
            switchOff = Self.hsb(h, s * 0.72, 0.200)
            switchKnob = Self.hsb(h, 0.03, 0.930)
            chip = Self.hsb(h, min(s * 1.05, 0.46), 0.168)
            surfaceTop = Self.hsb(h, s * 0.92, 0.138)
            surfaceBottom = Self.hsb(h, s * 0.72, 0.086)
            sidebarTint = Self.hsb(h, s * 0.82, 0.094, alpha: 0.90)
        } else {
            background = Self.hsb(h, s * 0.34, 0.940)
            sidebar = Self.hsb(h, s * 0.34, 0.965)
            panel = Self.hsb(h, s * 0.22, 0.990)
            raised = Self.hsb(h, s * 0.66, 0.892)
            selected = Self.hsb(h, s * 0.80, 0.852)
            stroke = Self.hsb(h, s * 0.70, 0.810)
            strokeStrong = Self.hsb(h, s * 0.82, 0.710)
            muted = Self.hsb(h, max(0.06, s * 0.45), 0.420)
            faint = Self.hsb(h, max(0.05, s * 0.35), 0.550)
            primary = Self.hsb(h, min(0.15, s * 0.52), 0.168)
            accent = Self.accentColor(hue: ah, saturation: asat, against: panel, isDark: false)
            fill = Self.hsb(ah, asat, 0.500)
            switchOff = Self.hsb(h, s * 0.62, 0.790)
            switchKnob = Self.hsb(h, 0.02, 0.990)
            chip = Self.hsb(h, s * 0.76, 0.872)
            surfaceTop = Self.hsb(h, s * 0.20, 0.995)
            surfaceBottom = Self.hsb(h, s * 0.56, 0.900)
            sidebarTint = Self.hsb(h, s * 0.34, 0.965, alpha: 0.80)
        }
        hudCard = panel
        hudText = primary
        onFill = Self.contrastColor(against: fill)
        onAccent = Self.contrastColor(against: accent)
    }

    private static func hsb(
        _ hue: Double, _ saturation: Double, _ brightness: Double, alpha: Double = 1
    ) -> NSColor {
        let h = hue - floor(hue)
        let s = min(max(saturation, 0), 1)
        let v = min(max(brightness, 0), 1)
        let sector = Int(h * 6) % 6
        let fraction = h * 6 - floor(h * 6)
        let p = v * (1 - s)
        let q = v * (1 - fraction * s)
        let t = v * (1 - (1 - fraction) * s)
        let rgb: (Double, Double, Double)
        switch sector {
        case 0: rgb = (v, t, p)
        case 1: rgb = (q, v, p)
        case 2: rgb = (p, v, t)
        case 3: rgb = (p, q, v)
        case 4: rgb = (t, p, v)
        default: rgb = (v, p, q)
        }
        return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
    }

    /// Keeps the accent readable against the panel, lightening it on dark
    /// surfaces and deepening it on light ones.
    private static func accentColor(
        hue: Double, saturation: Double, against panel: NSColor, isDark: Bool
    ) -> NSColor {
        var brightness = isDark ? 0.780 : 0.430
        var color = hsb(hue, saturation, brightness)
        var steps = 0
        while contrast(color, panel) < 3.0 && steps < 16 {
            brightness += isDark ? 0.012 : -0.012
            brightness = min(max(brightness, 0.22), 0.96)
            color = hsb(hue, saturation, brightness)
            steps += 1
        }
        return color
    }

    /// Dark ink or white, whichever stands out more against `background`.
    private static func contrastColor(against background: NSColor) -> NSColor {
        let ink = NSColor(srgbRed: 0.07, green: 0.09, blue: 0.075, alpha: 1)
        let white = NSColor(srgbRed: 0.98, green: 0.99, blue: 0.98, alpha: 1)
        return contrast(ink, background) >= contrast(white, background) ? ink : white
    }

    private static func relativeLuminance(_ color: NSColor) -> Double {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        func linear(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(srgb.redComponent)
            + 0.7152 * linear(srgb.greenComponent)
            + 0.0722 * linear(srgb.blueComponent)
    }

    static func contrast(_ first: NSColor, _ second: NSColor) -> Double {
        let a = relativeLuminance(first)
        let b = relativeLuminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// The small set of values saved so the last wallpaper palette can paint the
/// first frame after a relaunch, even before the wallpaper is sampled again.
struct WallpaperPaletteSeed: Codable {
    var surfaceHue: Double
    var surfaceSaturation: Double
    var accentHue: Double
    var accentSaturation: Double
    var isDark: Bool
    /// Overall brightness of the sampled picture; also used to reject a frame
    /// captured during the black part of a Space-switch animation.
    var luminance: Double = 0.5

    // V6: V1 seeds were sampled with red/blue channels swapped (see
    // WallpaperTheme.pixels), so hues like blue persisted as green.
    // V2 could itself be poisoned by a transition-time capture leaking
    // EdgePilot's own window. V3/V4 were sampled before near-black
    // pixels stopped voting on hue, and at 64 px capture width where
    // sparse colours blended into muddy intermediates. V5 still
    // leaked own-window pixels on some captures. A fresh key makes
    // launch re-sample instead of repainting a stored seed.
    static let storageKey = "edgePilotWallpaperPaletteSeedV6"

    var palette: WallpaperPalette { WallpaperPalette(seed: self) }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    static func load() -> WallpaperPaletteSeed? {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let seed = try? JSONDecoder().decode(WallpaperPaletteSeed.self, from: data),
              seed.isValid else { return nil }
        return seed
    }

    private var isValid: Bool {
        [surfaceHue, surfaceSaturation, accentHue, accentSaturation, luminance]
            .allSatisfy(\.isFinite)
            && (0...1).contains(surfaceHue)
            && (0...1).contains(surfaceSaturation)
            && (0...1).contains(accentHue)
            && (0...1).contains(accentSaturation)
            && (0...1).contains(luminance)
    }

    /// Sampling the same picture twice can jitter slightly; keep the current
    /// window instead of rebuilding it for a difference no one can see.
    func matches(_ other: WallpaperPaletteSeed) -> Bool {
        isDark == other.isDark
            && abs(surfaceHue - other.surfaceHue) < 0.03
            && abs(surfaceSaturation - other.surfaceSaturation) < 0.05
            && abs(accentHue - other.accentHue) < 0.03
            && abs(accentSaturation - other.accentSaturation) < 0.05
    }
}
