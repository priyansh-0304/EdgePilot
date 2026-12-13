import AppKit
import CoreGraphics
import Darwin
import ScreenCaptureKit

/// Reads the desktop picture and turns it into the seed for a generated
/// palette.
///
/// The wallpaper is sampled through ScreenCaptureKit with every window
/// excluded, so the result is the picture rather than whatever app happens to
/// be in front. That also covers wallpapers stored inside another app's
/// container (wallpaper apps), which `NSWorkspace.desktopImageURL` can point
/// at but cannot open.
enum WallpaperTheme {
    /// The hue, saturation and brightness of the desktop pictures, or nil when
    /// neither ScreenCaptureKit nor a readable wallpaper file can supply one.
    @MainActor
    static func sample() async -> WallpaperPaletteSeed? {
        if #available(macOS 14.0, *), CGPreflightScreenCaptureAccess() {
            if let seed = await captureSeed() { return seed }
        }
        return readableSeed()
    }

    /// No-permission sample for wallpapers that are ordinary files. Returns
    /// nil for wallpaper-app containers, where the file cannot be opened.
    @MainActor
    static func readableSeed() -> WallpaperPaletteSeed? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let image = NSImage(contentsOf: url) else { return nil }
        let side = 32
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side),
                   from: .zero, operation: .copy, fraction: 1)
        graphics.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        var values: [RGB] = []
        values.reserveCapacity(side * side)
        for y in 0..<side {
            for x in 0..<side {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                values.append(RGB(red: Double(color.redComponent),
                                  green: Double(color.greenComponent),
                                  blue: Double(color.blueComponent)))
            }
        }
        return seed(from: values)
    }

    /// Active Space identifier via SkyLight's CGSGetActiveSpace, or 0 when
    /// unavailable. `desktopImageURL(for:)` does not follow the active Space
    /// (verified: same file in every Space), so per-Space sample caching
    /// keys off this instead. Private SPI, cached after first lookup.
    @MainActor
    static func activeSpaceID() -> UInt64 {
        guard let connection = mainConnectionID, let activeSpace = activeSpaceFunction else { return 0 }
        return activeSpace(connection())
    }

    nonisolated(unsafe) private static let skyLightHandle: UnsafeMutableRawPointer? =
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)

    nonisolated(unsafe) private static let mainConnectionID: (@convention(c) () -> UInt32)? = {
        guard let skyLightHandle, let symbol = dlsym(skyLightHandle, "CGSMainConnectionID") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> UInt32).self)
    }()

    nonisolated(unsafe) private static let activeSpaceFunction: (@convention(c) (UInt32) -> UInt64)? = {
        guard let skyLightHandle, let symbol = dlsym(skyLightHandle, "CGSGetActiveSpace") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (UInt32) -> UInt64).self)
    }()

    /// Space types: 0 is a normal desktop, 4 is a native full-screen app
    /// (verified on this Mac), 2 is a system Space such as Mission Control.
    nonisolated(unsafe) private static let spaceTypeFunction: (@convention(c) (UInt32, UInt64) -> Int32)? = {
        guard let skyLightHandle, let symbol = dlsym(skyLightHandle, "CGSSpaceGetType") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (UInt32, UInt64) -> Int32).self)
    }()

    /// True when the active Space is not a normal desktop. ScreenCaptureKit
    /// cannot see the wallpaper window there and returns the app itself, so a
    /// sample would repaint EdgePilot in the app's colours until the next
    /// desktop sample.
    @MainActor
    static func activeSpaceIsNotDesktop() -> Bool {
        guard let connection = mainConnectionID, let activeSpace = activeSpaceFunction,
              let spaceType = spaceTypeFunction else { return false }
        return spaceType(connection(), activeSpace(connection())) > 0
    }

    /// Identity of the current desktop picture file (URL + modification
    /// time), for cheap change detection without sampling. The modification
    /// date may be nil inside another app's container; the URL alone still
    /// distinguishes most rotations (new file per picture).
    @MainActor
    static func fileIdentity() -> String? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let stamp = modified.map { String($0.timeIntervalSinceReferenceDate) } ?? "?"
        return url.absoluteString + "|" + stamp
    }

    /// Cheap check for the settings row: an ordinary wallpaper file is
    /// readable, while a picture inside another app's container is not.
    @MainActor
    static func hasReadableFile() -> Bool {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return false }
        return FileManager.default.isReadableFile(atPath: url.path)
    }

    @available(macOS 14.0, *)
    private static func captureSeed() async -> WallpaperPaletteSeed? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true)
            guard !content.displays.isEmpty else { return nil }
            // Regular windows are left out; the wallpaper window sits at a
            // negative layer and stays in the capture.
            let windows = content.windows.filter { $0.windowLayer >= 0 }
            var values: [RGB] = []
            for display in content.displays {
                let filter = SCContentFilter(display: display, excludingWindows: windows)
                let config = SCStreamConfiguration()
                let aspect = Double(display.width) / Double(max(1, display.height))
                config.width = 64
                config.height = max(1, Int((64.0 / max(0.2, aspect)).rounded()))
                config.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter, configuration: config)
                values.append(contentsOf: pixels(of: image))
            }
            return seed(from: values)
        } catch {
            Log.failure("Wallpaper theme capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    private struct RGB {
        let red: Double
        let green: Double
        let blue: Double
    }

    private static func pixels(of image: CGImage) -> [RGB] {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var values: [RGB] = []
        values.reserveCapacity(width * height)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            values.append(RGB(red: Double(pixels[index]) / 255,
                              green: Double(pixels[index + 1]) / 255,
                              blue: Double(pixels[index + 2]) / 255))
        }
        return values
    }

    /// Clusters the sampled pixels by hue. The most populous hue becomes the
    /// surface tint; the most saturated one becomes the accent. Saturations
    /// are normalised so muted photographs still read as coloured and neon
    /// pictures are toned down.
    private static func seed(from values: [RGB]) -> WallpaperPaletteSeed? {
        guard !values.isEmpty else { return nil }
        let binCount = 36
        var weight = [Double](repeating: 0, count: binCount)
        var saturation = [Double](repeating: 0, count: binCount)
        var hits = [Double](repeating: 0, count: binCount)
        var totalLuminance = 0.0
        var totalSaturation = 0.0
        for value in values {
            let luminance = 0.2126 * value.red + 0.7152 * value.green + 0.0722 * value.blue
            totalLuminance += luminance
            let (hue, sat, _) = hsb(value)
            totalSaturation += sat
            guard sat > 0.05 else { continue }
            let index = min(binCount - 1, Int(hue * Double(binCount)))
            // Vivid mid-tones define a photo's colour better than dark shadows
            // or blown highlights.
            let vibrancy = pow(sat, 1.6) * (0.30 + 0.70 * min(1, luminance * 2))
            weight[index] += vibrancy
            saturation[index] += sat
            hits[index] += 1
        }
        let count = Double(values.count)
        let luminance = totalLuminance / count
        let isDark = luminance < 0.55
        let meanSaturation = totalSaturation / count

        // A nearly grey picture has no hue worth tinting with.
        guard meanSaturation > 0.045 else {
            return WallpaperPaletteSeed(
                surfaceHue: 0.58, surfaceSaturation: 0.03,
                accentHue: 0.58, accentSaturation: 0.05,
                isDark: isDark, luminance: luminance)
        }

        let surfaceBin = strongestBin(weight)
        // Accent = the most saturated substantial bin, not the largest muted
        // area: a small vivid colour (e.g. orange light trails covering a
        // minority of the frame) gives the picture its character, while the
        // larger pale area would otherwise win on weight alone. Bins need a
        // minimum hit count so single-pixel noise cannot become the accent.
        var accentWeights = [Double](repeating: 0, count: binCount)
        for index in 0..<binCount where hits[index] > 0 {
            let mean = saturation[index] / hits[index]
            accentWeights[index] = weight[index] * mean
        }
        let totalHits = hits.reduce(0, +)
        let minimumAccentHits = max(10.0, Double(totalHits) * 0.02)
        var accentBin = surfaceBin
        var bestAccentSaturation = -1.0
        var bestAccentWeight = -1.0
        for index in 0..<binCount where hits[index] >= minimumAccentHits {
            let mean = saturation[index] / hits[index]
            if mean > bestAccentSaturation + 0.02
                || (abs(mean - bestAccentSaturation) <= 0.02 && weight[index] > bestAccentWeight) {
                accentBin = index
                bestAccentSaturation = mean
                bestAccentWeight = weight[index]
            }
        }
        let surfaceHue = meanHue(weight, around: surfaceBin)
        var accentHue = meanHue(accentWeights, around: accentBin)
        let surfaceRaw = average(saturation, hits, around: surfaceBin)
        var accentRaw = average(saturation, hits, around: accentBin)
        if accentRaw < 0.08 {
            accentHue = surfaceHue
            accentRaw = surfaceRaw
        }

        let surfaceSaturation = min(0.52, max(0.06, pow(surfaceRaw, 0.65) * 1.5))
        let accentSaturation = min(0.80, max(0.18, pow(accentRaw, 0.7) * 1.35))
        return WallpaperPaletteSeed(
            surfaceHue: surfaceHue, surfaceSaturation: surfaceSaturation,
            accentHue: accentHue, accentSaturation: accentSaturation,
            isDark: isDark, luminance: luminance)
    }

    private static func strongestBin(_ weights: [Double]) -> Int {
        var best = 0
        var bestWeight = -1.0
        for (index, value) in weights.enumerated() where value > bestWeight {
            best = index
            bestWeight = value
        }
        return best
    }

    /// Circular mean of a group of neighbouring hue bins, so reds near 0/1 do
    /// not cancel out.
    private static func meanHue(_ weights: [Double], around bin: Int) -> Double {
        let count = weights.count
        var x = 0.0
        var y = 0.0
        for offset in -2...2 {
            let index = (bin + offset + count) % count
            let angle = (Double(index) + 0.5) / Double(count) * 2 * .pi
            x += cos(angle) * weights[index]
            y += sin(angle) * weights[index]
        }
        guard x != 0 || y != 0 else { return (Double(bin) + 0.5) / Double(count) }
        var hue = atan2(y, x) / (2 * .pi)
        if hue < 0 { hue += 1 }
        return hue
    }

    private static func average(
        _ values: [Double], _ hits: [Double], around bin: Int
    ) -> Double {
        let count = values.count
        var total = 0.0
        var items = 0.0
        for offset in -1...1 {
            let index = (bin + offset + count) % count
            total += values[index]
            items += hits[index]
        }
        return items > 0 ? total / items : 0
    }

    private static func hsb(_ value: RGB) -> (hue: Double, saturation: Double, brightness: Double) {
        let maximum = max(value.red, value.green, value.blue)
        let minimum = min(value.red, value.green, value.blue)
        let delta = maximum - minimum
        guard maximum > 0, delta > 0 else { return (0, 0, maximum) }
        var hue: Double
        if maximum == value.red {
            hue = (value.green - value.blue) / delta
        } else if maximum == value.green {
            hue = 2 + (value.blue - value.red) / delta
        } else {
            hue = 4 + (value.red - value.green) / delta
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, delta / maximum, maximum)
    }
}
