import AppKit
import CoreGraphics
import Foundation

let size = 1024
guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                   bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Could not create icon canvas")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
let cg = context.cgContext
cg.clear(CGRect(x: 0, y: 0, width: size, height: size))

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: 1)
}

let tile = CGPath(roundedRect: CGRect(x: 42, y: 42, width: 940, height: 940), cornerWidth: 220, cornerHeight: 220, transform: nil)
let background = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [color(0.035, 0.05, 0.085), color(0.004, 0.006, 0.012)] as CFArray,
                            locations: [0, 1])!
cg.saveGState()
cg.addPath(tile)
cg.clip()
cg.drawLinearGradient(background, start: CGPoint(x: 140, y: 930), end: CGPoint(x: 880, y: 90), options: [])
cg.restoreGState()

let pad = CGPath(roundedRect: CGRect(x: 166, y: 132, width: 692, height: 760), cornerWidth: 132, cornerHeight: 132, transform: nil)
cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0, 0, 0).copy(alpha: 0.5))
cg.setFillColor(color(0.018, 0.024, 0.038))
cg.addPath(pad)
cg.fillPath()
cg.setShadow(offset: .zero, blur: 0, color: nil)

cg.setStrokeColor(color(0.22, 0.42, 0.72).copy(alpha: 0.52)!)
cg.setLineWidth(12)
cg.addPath(pad)
cg.strokePath()

// A custom E mark suggests EdgePilot and its edge-driven controls.
// Keep the symbol large and geometric so it remains distinct at Dock size.
cg.setFillColor(color(0.16, 0.45, 1.0))
let spine = CGPath(roundedRect: CGRect(x: 334, y: 356, width: 60, height: 312), cornerWidth: 28, cornerHeight: 28, transform: nil)
let topBar = CGPath(roundedRect: CGRect(x: 334, y: 608, width: 356, height: 60), cornerWidth: 28, cornerHeight: 28, transform: nil)
let midBar = CGPath(roundedRect: CGRect(x: 334, y: 482, width: 282, height: 60), cornerWidth: 28, cornerHeight: 28, transform: nil)
let bottomBar = CGPath(roundedRect: CGRect(x: 334, y: 356, width: 356, height: 60), cornerWidth: 28, cornerHeight: 28, transform: nil)
for shape in [spine, topBar, midBar, bottomBar] {
    cg.addPath(shape)
    cg.fillPath()
}

let activeEdge = CGPath(roundedRect: CGRect(x: 754, y: 406, width: 30, height: 212), cornerWidth: 15, cornerHeight: 15, transform: nil)
cg.setFillColor(color(0.27, 0.58, 1.0))
cg.addPath(activeEdge)
cg.fillPath()

NSGraphicsContext.restoreGraphicsState()
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try bitmap.representation(using: .png, properties: [:])!.write(to: output)
