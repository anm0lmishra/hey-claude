// Draws the app icon: swift scripts/icon.swift <output.iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = points * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(red: 0.13, green: 0.20, blue: 0.33, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.09, y: s * 0.09, width: s * 0.82, height: s * 0.82), xRadius: s * 0.19, yRadius: s * 0.19).fill()
    NSColor.white.setFill()
    for (i, h) in [0.16, 0.34, 0.50, 0.26, 0.40, 0.18].enumerated() {
        let w = s * 0.055, x = s * (0.235 + 0.095 * CGFloat(i)), height = s * h
        NSBezierPath(roundedRect: NSRect(x: x, y: (s - height) / 2, width: w, height: height), xRadius: w / 2, yRadius: w / 2).fill()
    }
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
