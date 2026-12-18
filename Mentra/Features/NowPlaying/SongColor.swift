import CoreGraphics
import Foundation
import ImageIO

/// The color that tints the island for a song, picked from its artwork and bright enough to read on black.
/// Grey artwork gives white.
struct SongColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = SongColor(red: 1, green: 1, blue: 1)

    /// Side of the square the artwork is shrunk to before its pixels are read.
    static let sampleSide = 24
    /// Least share of pixels that must be colorful for the artwork to count as colored.
    static let minimumColorfulShare = 0.05
    /// Least relative luminance of the result, so it stays readable on black.
    static let minimumLuminance = 0.5

    /// Rec. 709 luminance of the sRGB components, without linearizing them first.
    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
}

extension SongColor {
    /// Decodes `artwork` (any format ImageIO reads) at a small size and picks its color.
    init(artwork: Data) {
        guard let source = CGImageSourceCreateWithData(artwork as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: Self.sampleSide * 2,
              ] as CFDictionary)
        else {
            self = .white
            return
        }
        self.init(image: image)
    }

    init(image: CGImage) {
        let side = Self.sampleSide
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        self = drawn ? Self(rgbaPixels: pixels) : .white
    }

    /// Picks the color from premultiplied RGBA pixels: the average of the reasonably saturated and bright ones,
    /// weighted toward the most vivid, then scaled to full brightness and lightened until it reads on black.
    init(rgbaPixels pixels: [UInt8]) {
        var sum = (red: 0.0, green: 0.0, blue: 0.0)
        var weight = 0.0
        var colorful = 0
        let count = pixels.count / 4
        for index in 0..<count {
            let alpha = Double(pixels[index * 4 + 3]) / 255
            guard alpha > 0.5 else { continue }
            let red = min(Double(pixels[index * 4]) / 255 / alpha, 1)
            let green = min(Double(pixels[index * 4 + 1]) / 255 / alpha, 1)
            let blue = min(Double(pixels[index * 4 + 2]) / 255 / alpha, 1)
            let brightness = max(red, green, blue)
            let saturation = brightness > 0 ? (brightness - min(red, green, blue)) / brightness : 0
            guard saturation >= 0.25, brightness >= 0.2 else { continue }
            let pixelWeight = saturation * brightness
            sum = (sum.red + red * pixelWeight, sum.green + green * pixelWeight, sum.blue + blue * pixelWeight)
            weight += pixelWeight
            colorful += 1
        }
        guard count > 0, Double(colorful) / Double(count) >= Self.minimumColorfulShare, weight > 0 else {
            self = .white
            return
        }
        let average = (red: sum.red / weight, green: sum.green / weight, blue: sum.blue / weight)
        let peak = max(average.red, average.green, average.blue)
        var color = SongColor(red: average.red / peak, green: average.green / peak, blue: average.blue / peak)
        let luminance = color.luminance
        if luminance < Self.minimumLuminance {
            let lift = (Self.minimumLuminance - luminance) / (1 - luminance)
            color = SongColor(red: color.red + (1 - color.red) * lift,
                              green: color.green + (1 - color.green) * lift,
                              blue: color.blue + (1 - color.blue) * lift)
        }
        self = color
    }
}
