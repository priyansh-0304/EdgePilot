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
        // 128 px, matching the capture path's finer sampling (see
        // captureSeed): coarser thumbnails blend sparse colours.
        let side = 128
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

    private static let windowSpacesFunction: (@convention(c) (UInt32, UInt32) -> CFArray?)? = {
        guard let skyLightHandle, let symbol = dlsym(skyLightHandle, "CGSGetWindowSpaces") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (UInt32, UInt32) -> CFArray?).self)
    }()

    /// True when the window belongs to more than one Space (assigned to
    /// several/all Desktops in Mission Control, or canJoinAllSpaces).
    /// An all-spaces window may report a single all-spaces sentinel ID
    /// instead of the full list, which also counts as multiple.
    @MainActor
    static func windowIsOnMultipleSpaces(_ windowNumber: Int) -> Bool {
        guard let connection = mainConnectionID, let windowSpaces = windowSpacesFunction,
              let spaces = windowSpaces(connection(), UInt32(truncatingIfNeeded: windowNumber))
        else { return false }
        let count = CFArrayGetCount(spaces)
        if count > 1 { return true }
        guard count == 1,
              let value = CFArrayGetValueAtIndex(spaces, 0) else { return false }
        let spaceID = Unmanaged<NSNumber>.fromOpaque(value).takeUnretainedValue().uint64Value
        return spaceID == UInt64.max
    }

    /// Moves a window to the active Space. AppKit's `.moveToActiveSpace`
    /// refuses full-screen Spaces, so a window that should be present on
    /// a live-wallpaper Desktop (VinylPod) needs this direct move via
    /// SkyLight. Returns false when the private calls are unavailable.
    @MainActor
    static func moveWindowToActiveSpace(_ windowNumber: Int) -> Bool {
        guard let handle = skyLightHandle, let connection = mainConnectionID,
              let activeSpace = activeSpaceFunction else { return false }
        let conn = connection()
        let wid = UInt32(truncatingIfNeeded: windowNumber)
        let spaceID = activeSpace(conn)
        if let windowSpaces = windowSpacesFunction,
           let spaces = windowSpaces(conn, wid) {
            for index in 0..<CFArrayGetCount(spaces) {
                guard let value = CFArrayGetValueAtIndex(spaces, index) else { continue }
                if Unmanaged<NSNumber>.fromOpaque(value).takeUnretainedValue().uint64Value == spaceID {
                    return true
                }
            }
        }
        if let symbol = dlsym(handle, "SLSSetWindowSpaces") ?? dlsym(handle, "CGSSetWindowSpaces") {
            typealias SetSpaces = @convention(c) (UInt32, UInt32, CFArray) -> Int32
            let setSpaces = unsafeBitCast(symbol, to: SetSpaces.self)
            guard let spaces = CFArrayCreateMutable(nil, 0, nil) else { return false }
            CFArrayAppendValue(spaces, Unmanaged.passUnretained(NSNumber(value: spaceID)).toOpaque())
            let ok = setSpaces(conn, wid, spaces) == 0
            if ok { Log.lifecycle("Moved window \(wid) to Space \(spaceID)") }
            return ok
        }
        guard let addSymbol = dlsym(handle, "SLSAddWindowToSpace") ?? dlsym(handle, "CGSAddWindowToSpace"),
              let removeSymbol = dlsym(handle, "SLSRemoveWindowFromSpace") ?? dlsym(handle, "CGSRemoveWindowFromSpace") else { return false }
        typealias SpaceOp = @convention(c) (UInt32, UInt32, UInt64) -> Int32
        let add = unsafeBitCast(addSymbol, to: SpaceOp.self)
        let remove = unsafeBitCast(removeSymbol, to: SpaceOp.self)
        guard add(conn, wid, spaceID) == 0 else { return false }
        if let windowSpaces = windowSpacesFunction,
           let spaces = windowSpaces(conn, wid) {
            for index in 0..<CFArrayGetCount(spaces) {
                guard let value = CFArrayGetValueAtIndex(spaces, index) else { continue }
                let other = Unmanaged<NSNumber>.fromOpaque(value).takeUnretainedValue().uint64Value
                if other != spaceID && other != UInt64.max { _ = remove(conn, wid, other) }
            }
        }
        return true
    }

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

    /// True when a third-party window above the normal layer covers a
    /// whole display — a live wallpaper (e.g. VinylPod) presenting itself
    /// as the desktop. Such a Space reports as fullscreen, so the
    /// not-a-desktop guard would otherwise block sampling it forever,
    /// even though the overlay window in the capture *is* the picture.
    static func hasFullDisplayOverlay() -> Bool {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let displays = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var displayRects: [CGRect] = []
        var activeCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &activeCount)
        if activeCount > 0 {
            var ids = [CGDirectDisplayID](repeating: 0, count: Int(activeCount))
            CGGetActiveDisplayList(activeCount, &ids, &activeCount)
            displayRects = ids.map { CGDisplayBounds($0) }
        }
        return displays.contains { window in
            guard (window[kCGWindowLayer as String] as? Int ?? 0) > 0,
                  (window[kCGWindowOwnerPID as String] as? pid_t) != ownPID,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? Double, let y = bounds["Y"] as? Double,
                  let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double
            else { return false }
            return coversDisplay(CGRect(x: x, y: y, width: width, height: height), displays: displayRects)
        }
    }

    static func coversDisplay(_ frame: CGRect, displays: [CGRect]) -> Bool {
        displays.contains { display in
            frame.minX <= display.minX + 2 && frame.maxX >= display.maxX - 2
                && frame.minY <= display.minY + 2 && frame.maxY >= display.maxY - 2
        }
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

    /// Compares two `fileIdentity()` values. A wallpaper inside another app's
    /// container can hide its modification date intermittently (`|?`), which
    /// made the same picture look changed every 4 s. When either side lacks
    /// the stamp, compare the picture URL alone.
    static func identityMatches(_ stored: String?, _ current: String?) -> Bool {
        guard let stored, let current else { return false }
        if stored == current { return true }
        let storedHasStamp = !stored.hasSuffix("|?")
        let currentHasStamp = !current.hasSuffix("|?")
        guard !storedHasStamp || !currentHasStamp else { return false }
        return stored.split(separator: "|", maxSplits: 1).first
            == current.split(separator: "|", maxSplits: 1).first
    }

    /// Cheap check for the settings row: an ordinary wallpaper file is
    /// readable, while a picture inside another app's container is not.
    @MainActor
    static func hasReadableFile() -> Bool {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return false }
        return FileManager.default.isReadableFile(atPath: url.path)
    }

    /// Window numbers of this app's on-screen windows (any layer), used to
    /// notice a window appearing between the ScreenCaptureKit snapshot and the
    /// capture, which would otherwise leak its pixels into the wallpaper.
    private static func ownOnScreenWindowIDs() -> Set<Int> {
        let pid = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var ids = Set<Int>()
        for info in list where (info[kCGWindowOwnerPID as String] as? pid_t) == pid {
            if let number = info[kCGWindowNumber as String] as? Int { ids.insert(number) }
        }
        return ids
    }

    @available(macOS 14.0, *)
    private static func captureSeed() async -> WallpaperPaletteSeed? {
        do {
            let ownPID = ProcessInfo.processInfo.processIdentifier
            // Exclude every app by application identity rather than by a
            // snapshot of window IDs: a window ordered in between the snapshot
            // and captureImage (launch, activation, Space switch) would leak
            // its pixels into the sample. Keep full-display overlays from
            // other apps (third-party live wallpaper apps such as VinylPod) in
            // the capture.
            //
            // At launch ScreenCaptureKit's application list can be taken
            // before our own window exists, so our app is missing from it and
            // the window that appears moments later leaks into the capture.
            // Retry until the snapshot accounts for every on-screen window we
            // have, and no new one appeared during the capture.
            for attempt in 0..<3 {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    true, onScreenWindowsOnly: true)
                guard !content.displays.isEmpty else { return nil }
                let ownBefore = ownOnScreenWindowIDs()
                if !ownBefore.isEmpty,
                   !content.applications.contains(where: { $0.processID == ownPID }) {
                    if attempt < 2 {
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        continue
                    }
                    return nil
                }
                let displayFrames = content.displays.map(\.frame)
                func isFullDisplayOverlay(_ window: SCWindow) -> Bool {
                    guard window.windowLayer > 0,
                          window.owningApplication?.processID != ownPID else { return false }
                    let frame = window.frame
                    return displayFrames.contains { display in
                        frame.minX <= display.minX + 2 && frame.maxX >= display.maxX - 2
                            && frame.minY <= display.minY + 2 && frame.maxY >= display.maxY - 2
                    }
                }
                let overlays = content.windows.filter(isFullDisplayOverlay)
                var values: [RGB] = []
                for display in content.displays {
                    let filter = SCContentFilter(
                        display: display, excludingApplications: content.applications,
                        exceptingWindows: overlays)
                    let config = SCStreamConfiguration()
                    let aspect = Double(display.width) / Double(max(1, display.height))
                    // 256 px wide, not 64: at 64 px, sparse subjects (stars,
                    // galaxy arms) average into muddy intermediate hues
                    // (tan core + blue arms + black reads as teal) before
                    // hue voting ever sees the pure colours.
                    config.width = 256
                    config.height = max(1, Int((256.0 / max(0.2, aspect)).rounded()))
                    config.showsCursor = false
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: filter, configuration: config)
                    // Sample the whole picture. Masking the pixels behind our
                    // own window made the palette depend on whether the window
                    // was on screen and where it sat: on a lake-and-forest
                    // wallpaper the visible strips read as bright sea-green
                    // while the full picture read as dark green, so the theme
                    // changed between samples of the same picture.
                    values.append(contentsOf: pixels(of: image))
                }
                if !ownOnScreenWindowIDs().isSubset(of: ownBefore) {
                    if attempt < 2 { continue }
                    return nil
                }
                return seed(from: values)
            }
            return nil
        } catch {
            Log.failure("Wallpaper theme capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    struct RGB {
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
        // order32Big pins the memory layout to R,G,B,A. Without it,
        // premultipliedLast on little-endian lays out B,G,R,A while the
        // reads below assume R first — red/blue swapped, which turns
        // blue hues green (verified against a dark blue wallpaper whose
        // palette kept coming out green).
        let bitmapInfo = CGImageByteOrderInfo.order32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: bitmapInfo) else { return [] }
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
    static func seed(from values: [RGB]) -> WallpaperPaletteSeed? {
        guard !values.isEmpty else { return nil }
        let binCount = 36
        var weight = [Double](repeating: 0, count: binCount)
        var saturation = [Double](repeating: 0, count: binCount)
        var hits = [Double](repeating: 0, count: binCount)
        var totalLuminance = 0.0
        var totalSaturation = 0.0
        // Per-pixel hue votes, collected first so the brightness gate can
        // fall back to ungated voting for pictures with no bright pixels.
        var votes: [(hue: Double, sat: Double, luminance: Double, brightness: Double)] = []
        votes.reserveCapacity(values.count)
        for value in values {
            let luminance = 0.2126 * value.red + 0.7152 * value.green + 0.0722 * value.blue
            totalLuminance += luminance
            let (hue, sat, brightness) = hsb(value)
            totalSaturation += sat
            guard sat > 0.05 else { continue }
            votes.append((hue, sat, luminance, brightness))
        }
        // Near-black pixels have no meaningful hue (quantisation noise
        // saturates randomly), yet on dark pictures they outnumber the
        // lit areas and drag the seed to a spurious green. Only pixels
        // bright enough to carry a real hue vote; if none qualify (a
        // nearly black picture), fall back to voting with all of them.
        let gated = votes.filter { $0.brightness >= 0.12 }
        for vote in (gated.isEmpty ? votes : gated) {
            let index = min(binCount - 1, Int(vote.hue * Double(binCount)))
            // Vivid mid-tones define a photo's colour better than dark shadows
            // or blown highlights.
            let vibrancy = pow(vote.sat, 1.6) * (0.30 + 0.70 * min(1, vote.luminance * 2))
            weight[index] += vibrancy
            saturation[index] += vote.sat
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
        let surfaceHue = meanHue(weight, around: surfaceBin)
        // Accent = the most saturated substantial bin, not the largest muted
        // area: a small vivid colour (e.g. orange light trails covering a
        // minority of the frame) gives the picture its character, while the
        // larger pale area would otherwise win on weight alone. Prefer a
        // substantial hue that is distinct from the surface, so a sunset can
        // become the accent instead of the same blue being picked twice.
        var accentWeights = [Double](repeating: 0, count: binCount)
        for index in 0..<binCount where hits[index] > 0 {
            let mean = saturation[index] / hits[index]
            accentWeights[index] = weight[index] * mean
        }
        let totalHits = hits.reduce(0, +)
        let minimumAccentHits = max(10.0, Double(totalHits) * 0.02)
        var accentBin = surfaceBin
        var bestAccentWeight = -1.0
        for index in 0..<binCount where hits[index] >= minimumAccentHits {
            let candidateHue = meanHue(weight, around: index)
            let directDistance = abs(candidateHue - surfaceHue)
            let hueDistance = min(directDistance, 1 - directDistance)
            guard hueDistance >= 0.10 else { continue }
            if accentWeights[index] > bestAccentWeight {
                accentBin = index
                bestAccentWeight = accentWeights[index]
            }
        }
        var accentHue = meanHue(accentWeights, around: accentBin)
        let surfaceRaw = average(saturation, hits, around: surfaceBin)
        var accentRaw = average(saturation, hits, around: accentBin)
        if accentRaw < 0.08 {
            accentHue = surfaceHue
            accentRaw = surfaceRaw
        }

        var surfaceSaturation = min(0.52, max(0.06, pow(surfaceRaw, 0.65) * 1.5))
        var accentSaturation = min(0.80, max(0.18, pow(accentRaw, 0.7) * 1.35))
        // Near-black pictures carry no reliable hue: a stop or two of
        // quantisation tint, normalised above, used to paint a plain
        // black wallpaper blue-and-pink. Fade saturation out as
        // luminance drops below 0.08. The fade is proportional with a
        // 0.15 floor (no cliff), so a vivid subject on black keeps most
        // of its accent while a uniform black goes near-neutral.
        let darknessFade = min(1, max(0.15, luminance / 0.08))
        surfaceSaturation *= darknessFade
        accentSaturation *= darknessFade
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
