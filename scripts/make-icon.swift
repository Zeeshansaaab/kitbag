#!/usr/bin/env swift
// Draws the Kitbag app icon and writes Resources/AppIcon.icns and docs/icon.png.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
// The artwork is plain vector drawing, so it's original and MIT like the rest of the repo.
import AppKit

let size: CGFloat = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ ctx: CGContext, in path: CGPath, top: UInt32, bottom: UInt32) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let box = path.boundingBox
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
    ctx.restoreGState()
}

/// A closed polygon with every corner rounded by `radius`.
func roundedPolygon(_ points: [CGPoint], radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let n = points.count
    let start = CGPoint(x: (points[0].x + points[n - 1].x) / 2, y: (points[0].y + points[n - 1].y) / 2)
    p.move(to: start)
    for i in 0..<n {
        p.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % n], radius: radius)
    }
    p.closeSubpath()
    return p
}

func drawIcon(_ ctx: CGContext) {
    // Work in a top-left origin, y-down space.
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)

    // Background: macOS-style rounded square on the standard 824 pt grid, with a soft drop shadow.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(tile)
    ctx.setFillColor(color(0x24304D))
    ctx.fillPath()
    ctx.restoreGState()
    gradient(ctx, in: tile, top: 0x34456E, bottom: 0x18203A)

    // Handle (behind everything else on the bag).
    let handle = CGMutablePath()
    handle.move(to: CGPoint(x: 395, y: 470))
    handle.addCurve(to: CGPoint(x: 629, y: 470),
                    control1: CGPoint(x: 395, y: 250), control2: CGPoint(x: 629, y: 250))
    ctx.saveGState()
    ctx.addPath(handle)
    ctx.setLineWidth(46)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(color(0x5C3317))
    ctx.strokePath()
    ctx.addPath(handle)
    ctx.setLineWidth(14)
    ctx.setStrokeColor(color(0x8A5A32, 0.8))
    ctx.strokePath()
    ctx.restoreGState()

    // Tools sticking out of the bag.
    // Screwdriver: red handle, steel collar, tilted left.
    ctx.saveGState()
    ctx.translateBy(x: 420, y: 400)
    ctx.rotate(by: -0.30)
    let shaft = CGPath(roundedRect: CGRect(x: -13, y: -20, width: 26, height: 140), cornerWidth: 8, cornerHeight: 8, transform: nil)
    gradient(ctx, in: shaft, top: 0xE6EAF0, bottom: 0x9AA3B0)
    let grip = CGPath(roundedRect: CGRect(x: -42, y: -190, width: 84, height: 190), cornerWidth: 38, cornerHeight: 38, transform: nil)
    gradient(ctx, in: grip, top: 0xF0564A, bottom: 0xB32A22)
    ctx.setFillColor(color(0x000000, 0.18))
    for dx in [-18.0, 0.0, 18.0] {
        ctx.fill(CGRect(x: dx - 4, y: -165, width: 8, height: 140))
    }
    ctx.restoreGState()

    // Pencil: yellow body, wooden tip with graphite point, tilted right, point up.
    ctx.saveGState()
    ctx.translateBy(x: 612, y: 420)
    ctx.rotate(by: 0.32)
    let body = CGRect(x: -30, y: -200, width: 60, height: 230)
    let bodyPath = CGPath(rect: body, transform: nil)
    gradient(ctx, in: bodyPath, top: 0xFFD54A, bottom: 0xF2A91E)
    ctx.setFillColor(color(0xFFFFFF, 0.25))
    ctx.fill(CGRect(x: -30, y: -200, width: 18, height: 230))
    let wood = CGMutablePath()
    wood.move(to: CGPoint(x: -30, y: -200))
    wood.addLine(to: CGPoint(x: 30, y: -200))
    wood.addLine(to: CGPoint(x: 0, y: -285))
    wood.closeSubpath()
    ctx.addPath(wood)
    ctx.setFillColor(color(0xF3D2A2))
    ctx.fillPath()
    let lead = CGMutablePath()
    lead.move(to: CGPoint(x: -11, y: -254))
    lead.addLine(to: CGPoint(x: 11, y: -254))
    lead.addLine(to: CGPoint(x: 0, y: -285))
    lead.closeSubpath()
    ctx.addPath(lead)
    ctx.setFillColor(color(0x3A3A3A))
    ctx.fillPath()
    ctx.restoreGState()

    // Bag body: a slightly flared, rounded trapezoid in tan leather.
    let bag = roundedPolygon([CGPoint(x: 262, y: 450), CGPoint(x: 762, y: 450),
                              CGPoint(x: 812, y: 812), CGPoint(x: 212, y: 812)], radius: 64)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    ctx.addPath(bag)
    ctx.setFillColor(color(0xC97B3A))
    ctx.fillPath()
    ctx.restoreGState()
    gradient(ctx, in: bag, top: 0xE8A764, bottom: 0xB8662B)

    // Top band (the bag's opening) and a darker seam under it.
    ctx.saveGState()
    ctx.addPath(bag)
    ctx.clip()
    ctx.setFillColor(color(0x9C5424))
    ctx.fill(CGRect(x: 0, y: 450, width: size, height: 74))
    ctx.setFillColor(color(0xFFFFFF, 0.12))
    ctx.fill(CGRect(x: 0, y: 450, width: size, height: 16))
    ctx.restoreGState()

    // Stitching around the body.
    let stitch = roundedPolygon([CGPoint(x: 280, y: 548), CGPoint(x: 744, y: 548),
                                 CGPoint(x: 784, y: 786), CGPoint(x: 240, y: 786)], radius: 40)
    ctx.saveGState()
    ctx.addPath(stitch)
    ctx.setLineWidth(7)
    ctx.setLineDash(phase: 0, lengths: [22, 16])
    ctx.setLineCap(.round)
    ctx.setStrokeColor(color(0xFBE3C2, 0.75))
    ctx.strokePath()
    ctx.restoreGState()

    // Brass clasp in the middle of the band.
    let clasp = CGPath(roundedRect: CGRect(x: 462, y: 492, width: 100, height: 78), cornerWidth: 18, cornerHeight: 18, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 8, color: color(0x000000, 0.35))
    ctx.addPath(clasp)
    ctx.setFillColor(color(0xD9A93A))
    ctx.fillPath()
    ctx.restoreGState()
    gradient(ctx, in: clasp, top: 0xFFE08A, bottom: 0xC48F22)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 494, y: 516, width: 36, height: 30), cornerWidth: 8, cornerHeight: 8, transform: nil))
    ctx.setFillColor(color(0x7A5512))
    ctx.fillPath()
}

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(px) / size, y: CGFloat(px) / size)
    drawIcon(ctx)
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }

try fm.createDirectory(atPath: "docs", withIntermediateDirectories: true)
try render(256).write(to: URL(fileURLWithPath: "docs/icon.png"))
try? fm.removeItem(at: iconset)
print("Wrote Resources/AppIcon.icns and docs/icon.png")
