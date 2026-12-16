// Renders Packaging/AppIcon.icns. Run via: swift scripts/make-icon.swift
import AppKit

func render(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = size / 1024

    // macOS icon grid: 824pt body centred in 1024 canvas, continuous-ish corner radius.
    let body = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let radius = 185 * s
    let shape = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 28 * s,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    // Background gradient: Safari blue -> Linkwarden indigo
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let colors = [NSColor(srgbRed: 0.16, green: 0.62, blue: 1.00, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.33, green: 0.30, blue: 0.93, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.48, green: 0.20, blue: 0.80, alpha: 1).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: body.minX, y: body.maxY),
                           end: CGPoint(x: body.maxX, y: body.minY), options: [])
    // Soft top highlight
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [NSColor.white.withAlphaComponent(0.28).cgColor,
                                   NSColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512 * s, y: 900 * s), startRadius: 0,
                           endCenter: CGPoint(x: 512 * s, y: 900 * s), endRadius: 620 * s, options: [])
    ctx.restoreGState()

    func symbol(_ name: String, points: CGFloat, weight: NSFont.Weight, alpha: CGFloat, center: CGPoint) {
        let config = NSImage.SymbolConfiguration(pointSize: points * s, weight: weight)
            .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(alpha)]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { fatalError("missing symbol \(name)") }
        let r = CGRect(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2,
                       width: image.size.width, height: image.size.height)
        image.draw(in: r)
    }
    let centre = CGPoint(x: 512 * s, y: 512 * s)
    // Marksman: target rings with crosshair ticks behind, bookmark in the bullseye.
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
    for (radius, width) in [(300.0, 34.0), (205.0, 30.0)] {
        ctx.setLineWidth(width * s)
        ctx.strokeEllipse(in: CGRect(x: centre.x - radius * s, y: centre.y - radius * s,
                                     width: 2 * radius * s, height: 2 * radius * s))
    }
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.fillEllipse(in: CGRect(x: centre.x - 150 * s, y: centre.y - 150 * s, width: 300 * s, height: 300 * s))
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
    ctx.setLineWidth(26 * s); ctx.setLineCap(.round)
    for (dx, dy) in [(0.0, 1.0), (0.0, -1.0), (1.0, 0.0), (-1.0, 0.0)] {
        ctx.move(to: CGPoint(x: centre.x + dx * 330 * s, y: centre.y + dy * 330 * s))
        ctx.addLine(to: CGPoint(x: centre.x + dx * 380 * s, y: centre.y + dy * 380 * s))
    }
    ctx.strokePath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6 * s), blur: 18 * s,
                  color: NSColor.black.withAlphaComponent(0.30).cgColor)
    symbol("bookmark.fill", points: 250, weight: .regular, alpha: 1, center: centre)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(CGFloat(base)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(CGFloat(base * 2)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let output = root.appendingPathComponent("Packaging/AppIcon.icns")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try task.run(); task.waitUntilExit()
guard task.terminationStatus == 0 else { fatalError("iconutil failed") }
if let preview = ProcessInfo.processInfo.environment["ICON_PREVIEW"] { try render(1024).write(to: URL(fileURLWithPath: preview)) }
print("Wrote \(output.path)")
