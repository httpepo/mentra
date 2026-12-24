// Renders Mentra's app icon into Mentra/Assets.xcassets/AppIcon.appiconset, and its m, as the menu bar icon,
// into MenuBarIcon.imageset.
// Run from the repository root: swift Tools/make-icon.swift
//
// The icon is the brand's Brasa symbol: the m of the wordmark on a black tile,
// lit from below like the island at the notch. The m is drawn in glyph units
// (x-height 100, y pointing down) and placed on Apple's 1024-point icon grid.
// Up to 64 pixels the m is solid, because the spectrum turns to mud that small.
import AppKit

let outDir = URL(fileURLWithPath: "Mentra/Assets.xcassets/AppIcon.appiconset")
let menuBarDir = URL(fileURLWithPath: "Mentra/Assets.xcassets/MenuBarIcon.imageset")
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat(hex >> 16 & 0xFF) / 255, CGFloat(hex >> 8 & 0xFF) / 255,
                                           CGFloat(hex & 0xFF) / 255, alpha])!
}

// Brand palette
let nevoa: UInt32 = 0xF7EDE9, rosyLight: UInt32 = 0xF3DDD5, almondDeep: UInt32 = 0xE3B9AF
let rosy: UInt32 = 0xDA9F93, berry: UInt32 = 0xB6465F, burgundy: UInt32 = 0x890620, spark: UInt32 = 0xFFF6F2

// The m: three stems 24 units wide joined by two arches of radius 28.5.
let stem: CGFloat = 24, arch: CGFloat = 28.5
let archY = stem / 2 - 1.5 + arch
let legs: [CGFloat] = [12, 12 + 2 * arch, 12 + 4 * arch]
let glyphWidth = 4 * arch + stem

/// The m's centre lines. Stroked `stem` wide with butt caps, they give the letter.
let mPath: CGPath = {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: legs[0], y: 100))
    p.addLine(to: CGPoint(x: legs[0], y: 0))
    for i in 0..<2 {
        p.move(to: CGPoint(x: legs[i], y: archY))
        p.addArc(center: CGPoint(x: legs[i] + arch, y: archY), radius: arch,
                 startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        p.addLine(to: CGPoint(x: legs[i + 1], y: 100))
    }
    return p
}()

/// Maps glyph units onto the icon: the m spans 60% of the tile and sits at its centre.
func enterGlyphSpace(_ ctx: CGContext, scale s: CGFloat) {
    let k = 0.6 * 824 / glyphWidth
    ctx.translateBy(x: 512 * s, y: 512 * s)
    ctx.scaleBy(x: k * s, y: -k * s)
    ctx.translateBy(x: -glyphWidth / 2, y: -49)
}

func strokeM(_ ctx: CGContext) {
    ctx.addPath(mPath)
    ctx.setLineWidth(stem)
    ctx.setLineCap(.butt)
    ctx.strokePath()
}

/// A soft elliptical light: the colour at the centre, fading to nothing at the rim.
func glow(_ ctx: CGContext, _ hex: UInt32, _ alpha: CGFloat, center: CGPoint, radii: CGSize) {
    let gradient = CGGradient(colorsSpace: srgb, colors: [color(hex, alpha), color(hex, 0)] as CFArray,
                              locations: [0, 1])!
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.scaleBy(x: radii.width, y: radii.height)
    ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}

func verticalGradient(_ ctx: CGContext, from y0: CGFloat, to y1: CGFloat, _ stops: [(CGFloat, UInt32)]) {
    let gradient = CGGradient(colorsSpace: srgb, colors: stops.map { color($0.1) } as CFArray,
                              locations: stops.map { $0.0 })!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// The m as a greyscale mask, white where the letter is. Clipping to it fills the
/// whole letter in one pass, so glows don't double up where strokes overlap.
func glyphMask(pixels: Int) -> CGImage {
    let mask = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    enterGlyphSpace(mask, scale: CGFloat(pixels) / 1024)
    mask.setStrokeColor(gray: 1, alpha: 1)
    strokeM(mask)
    return mask.makeImage()!
}

/// The Brasa fill, in glyph units: a pale letter holding a luminous liquid that
/// deepens from Rosy to Burgundy below a soft wave.
func drawBrasa(_ ctx: CGContext) {
    let w = glyphWidth, y: CGFloat = 57
    verticalGradient(ctx, from: -32, to: 62, [(0, nevoa), (0.6, nevoa), (1, almondDeep)])
    glow(ctx, rosy, 0.9, center: CGPoint(x: w * 0.5, y: 58), radii: CGSize(width: w * 0.62, height: 10))

    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: -14, y: y + 2))
    wave.addCurve(to: CGPoint(x: w * 0.52, y: y),
                  control1: CGPoint(x: w * 0.18, y: y - 7), control2: CGPoint(x: w * 0.34, y: y + 8))
    wave.addCurve(to: CGPoint(x: w + 14, y: y + 3),
                  control1: CGPoint(x: w * 0.70, y: y - 8), control2: CGPoint(x: w * 0.84, y: y - 6))
    wave.addLine(to: CGPoint(x: w + 14, y: 114))
    wave.addLine(to: CGPoint(x: -14, y: 114))
    wave.closeSubpath()
    ctx.addPath(wave)
    ctx.clip()

    verticalGradient(ctx, from: 50, to: 102, [(0, rosyLight), (0.18, rosy), (0.55, berry), (1, burgundy)])
    glow(ctx, spark, 0.85, center: CGPoint(x: w * 0.66, y: 68), radii: CGSize(width: w * 0.3, height: 9))
    glow(ctx, burgundy, 0.5, center: CGPoint(x: w * 0.36, y: 99), radii: CGSize(width: w * 0.4, height: 12))
}

func render(pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(pixels) / 1024
    let canvas = CGRect(x: 0, y: 0, width: pixels, height: pixels)

    // The black tile, lit from below the bottom edge. Glow points are on the 1024 grid, y up.
    ctx.addPath(CGPath(roundedRect: CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                       cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil))
    ctx.clip()
    ctx.setFillColor(color(0x000000))
    ctx.fill(canvas)
    ctx.saveGState()
    ctx.scaleBy(x: s, y: s)
    glow(ctx, burgundy, 1, center: CGPoint(x: 769.5, y: 17.6), radii: CGSize(width: 772.5, height: 412))
    glow(ctx, berry, 0.9, center: CGPoint(x: 357.5, y: 38.2), radii: CGSize(width: 618, height: 329.6))
    glow(ctx, rosy, 0.75, center: CGPoint(x: 409, y: 58.8), radii: CGSize(width: 360.5, height: 175.1))
    ctx.restoreGState()

    if pixels <= 64 {
        enterGlyphSpace(ctx, scale: s)
        ctx.setStrokeColor(color(nevoa))
        strokeM(ctx)
    } else {
        ctx.clip(to: canvas, mask: glyphMask(pixels: pixels))
        enterGlyphSpace(ctx, scale: s)
        drawBrasa(ctx)
    }
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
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

func number(_ value: CGFloat) -> String { String(format: "%g", value) }

let menuBarSize = CGSize(width: 16, height: 12)
let menuBarHeight = glyphWidth * menuBarSize.height / menuBarSize.width
let glyphTop = archY - arch - stem / 2
let menuBarTop = glyphTop - (menuBarHeight - (100 - glyphTop)) / 2
let menuBarStrokes = "M\(number(legs[0])) 100V0" + legs.dropLast().map {
    "M\(number($0)) \(number(archY))a\(number(arch)) \(number(arch)) 0 0 1 \(number(2 * arch)) 0V100"
}.joined()
let menuBarIcon = """
<svg xmlns="http://www.w3.org/2000/svg" width="\(number(menuBarSize.width))" height="\(number(menuBarSize.height))" viewBox="0 \(number(menuBarTop)) \(number(glyphWidth)) \(number(menuBarHeight))">
  <path d="\(menuBarStrokes)" fill="none" stroke="#000" stroke-width="\(number(stem))"/>
</svg>

"""
let menuBarContents = """
{
  "images" : [
    { "filename" : "MenuBarIcon.svg", "idiom" : "universal" }
  ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "preserves-vector-representation" : true, "template-rendering-intent" : "template" }
}

"""
try! FileManager.default.createDirectory(at: menuBarDir, withIntermediateDirectories: true)
try! menuBarIcon.write(to: menuBarDir.appendingPathComponent("MenuBarIcon.svg"), atomically: true, encoding: .utf8)
try! menuBarContents.write(to: menuBarDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("wrote the menu bar icon")
