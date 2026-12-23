import AppKit

/// Draws the Dock / app-switcher icon from the palette that is currently on
/// screen, so it follows Light, Dark and the wallpaper-generated theme.
///
/// The bundled `EdgePilotMark.icns` remains the Finder/Spotlight icon; this is
/// only painted when the palette changes, not continuously.
@MainActor
enum AppIcon {
    static func apply() {
        // 512 px is still 2× the Dock/app-switcher display size on Retina.
        // Rendering the old 1024 px bitmap took ~75 ms on every theme click.
        NSApp.applicationIconImage = render(size: 512)
    }

    static func render(size: CGFloat) -> NSImage {
        let scale = size / 1024
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        defer { image.unlockFocus() }
        guard let context = NSGraphicsContext.current?.cgContext else { return image }
        context.clear(CGRect(x: 0, y: 0, width: size, height: size))

        func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
        }
        func rounded(_ frame: CGRect, _ radius: CGFloat) -> CGPath {
            CGPath(roundedRect: frame, cornerWidth: radius * scale,
                   cornerHeight: radius * scale, transform: nil)
        }

        let tile = rounded(rect(42, 42, 940, 940), 220)
        context.saveGState()
        context.addPath(tile)
        context.clip()
        let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [Ink.surfaceTop.cgColor, Ink.background.cgColor] as CFArray,
            locations: [0, 1])!
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 140 * scale, y: 930 * scale),
            end: CGPoint(x: 880 * scale, y: 90 * scale),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()

        let pad = rounded(rect(166, 132, 692, 760), 132)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -18 * scale),
            blur: 40 * scale,
            color: NSColor.black.withAlphaComponent(0.45).cgColor)
        context.setFillColor(Ink.panel.cgColor)
        context.addPath(pad)
        context.fillPath()
        context.restoreGState()
        context.setStrokeColor(Ink.strokeStrong.cgColor)
        context.setLineWidth(12 * scale)
        context.addPath(pad)
        context.strokePath()

        // The same geometric E and edge mark as the bundled icon.
        context.setFillColor(Ink.accent.cgColor)
        for shape in [
            rect(334, 356, 60, 312),
            rect(334, 608, 356, 60),
            rect(334, 482, 282, 60),
            rect(334, 356, 356, 60)
        ] {
            context.addPath(rounded(shape, 28))
            context.fillPath()
        }

        context.setFillColor(Ink.fill.cgColor)
        context.addPath(rounded(rect(754, 406, 30, 212), 15))
        context.fillPath()
        return image
    }
}
