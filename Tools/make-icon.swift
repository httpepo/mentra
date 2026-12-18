// Renders Mentra's app icon into Mentra/Assets.xcassets/AppIcon.appiconset.
// Run from the repository root: swift Tools/make-icon.swift
import AppKit

let outDir = URL(fileURLWithPath: "Mentra/Assets.xcassets/AppIcon.appiconset")

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024

    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.12, blue: 0.36, alpha: 1),
                        NSColor(red: 0.03, green: 0.03, blue: 0.08, alpha: 1)])!
        .draw(in: tilePath, angle: -90)

    let pill = NSRect(x: 262 * s, y: 600 * s, width: 500 * s, height: 150 * s)
    let glow = NSShadow()
    glow.shadowColor = NSColor(red: 0.55, green: 0.45, blue: 1, alpha: 0.85)
    glow.shadowBlurRadius = 60 * s
    NSGraphicsContext.saveGraphicsState()
    glow.set()
    NSColor.black.setFill()
    NSBezierPath(roundedRect: pill, xRadius: 75 * s, yRadius: 75 * s).fill()
    NSGraphicsContext.restoreGraphicsState()

    let bars: [CGFloat] = [0.35, 0.7, 1.0, 0.55, 0.85]
    let barWidth = 22 * s, gap = 16 * s
    let totalWidth = CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * gap
    var x = pill.maxX - 70 * s - totalWidth
    for height in bars {
        let h = 80 * s * height
        let bar = NSRect(x: x, y: pill.midY - h / 2, width: barWidth, height: h)
        NSGradient(colors: [NSColor(red: 0.98, green: 0.45, blue: 0.75, alpha: 1),
                            NSColor(red: 0.47, green: 0.64, blue: 0.98, alpha: 1)])!
            .draw(in: NSBezierPath(roundedRect: bar, xRadius: barWidth / 2, yRadius: barWidth / 2), angle: 90)
        x += barWidth + gap
    }
    let dot = NSRect(x: pill.minX + 50 * s, y: pill.midY - 40 * s, width: 80 * s, height: 80 * s)
    NSGradient(colors: [NSColor(red: 1, green: 0.62, blue: 0.3, alpha: 1),
                        NSColor(red: 0.9, green: 0.3, blue: 0.5, alpha: 1)])!
        .draw(in: NSBezierPath(roundedRect: dot, xRadius: 18 * s, yRadius: 18 * s), angle: -45)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [String] = []
for (points, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for scale in scales {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! render(pixels: points * scale).write(to: outDir.appendingPathComponent(name))
        images.append("""
            { "filename" : "\(name)", "idiom" : "mac", "scale" : "\(scale)x", "size" : "\(points)x\(points)" }
        """)
    }
}
let contents = "{\n  \"images\" : [\n\(images.joined(separator: ",\n"))\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try! contents.write(to: outDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("wrote \(images.count) icon images")
