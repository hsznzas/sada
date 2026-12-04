// Draws the Sada app icon and writes Resources/AppIcon.icns and docs/icon.png.
// A gold mihrab arch on deep green, with a voice and its echo rippling out inside it.
// Run from the repo root: swift tools/make-icon.swift
import AppKit

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let gold: UInt32 = 0xE9C46A

/// Laid out on a 1024 grid with the origin top-left.
func drawIcon(_ ctx: CGContext, size: CGFloat) {
    let s = size / 1024
    ctx.saveGState()
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: s, y: -s)

    // Tile with a soft shadow, as macOS icons have.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.3))
    ctx.addPath(tile); ctx.setFillColor(color(0x0B4F43)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color(0x13715F), color(0x07352D)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    // A faint glow behind the arch.
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color(gold, 0.18), color(gold, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 560), startRadius: 0, endCenter: CGPoint(x: 512, y: 560), endRadius: 330, options: [])
    ctx.restoreGState()

    ctx.setLineCap(.round); ctx.setLineJoin(.round)

    // The mihrab: a pointed arch standing on a base line.
    let arch = CGMutablePath()
    arch.move(to: CGPoint(x: 322, y: 770))
    arch.addLine(to: CGPoint(x: 322, y: 470))
    arch.addQuadCurve(to: CGPoint(x: 512, y: 232), control: CGPoint(x: 322, y: 300))
    arch.addQuadCurve(to: CGPoint(x: 702, y: 470), control: CGPoint(x: 702, y: 300))
    arch.addLine(to: CGPoint(x: 702, y: 770))
    ctx.addPath(arch); ctx.setStrokeColor(color(gold)); ctx.setLineWidth(36); ctx.strokePath()
    ctx.move(to: CGPoint(x: 262, y: 770)); ctx.addLine(to: CGPoint(x: 762, y: 770))
    ctx.setLineWidth(36); ctx.strokePath()

    // The voice: a waveform in the middle of the arch, fading outward like an echo.
    let heights: [CGFloat] = [70, 130, 210, 300, 210, 130, 70]
    let alphas: [CGFloat] = [0.35, 0.6, 0.85, 1, 0.85, 0.6, 0.35]
    let middle = CGPoint(x: 512, y: 545)
    ctx.setLineWidth(26)
    for (i, h) in heights.enumerated() {
        let x = middle.x + CGFloat(i - 3) * 46
        ctx.setStrokeColor(color(0xFFF4D6, alphas[i]))
        ctx.move(to: CGPoint(x: x, y: middle.y - h / 2)); ctx.addLine(to: CGPoint(x: x, y: middle.y + h / 2))
        ctx.strokePath()
    }
    ctx.restoreGState()
}

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    drawIcon(g.cgContext, size: CGFloat(px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: set)
try fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try png(1024).write(to: URL(fileURLWithPath: "docs/icon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and docs/icon.png" : "iconutil failed")
