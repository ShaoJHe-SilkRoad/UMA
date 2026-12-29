import CoreGraphics
import Foundation

/// A picture as plain numbers: sRGB, 8 bits, four bytes a pixel, top row
/// first, colours multiplied by their alpha as Core Graphics keeps them.
final class AUVThemePixels {
    let width, height: Int
    let context: CGContext
    let bytes: UnsafeMutablePointer<UInt8>
    let row: Int

    /// Empty, or with the picture drawn over the whole of it.
    init?(_ width: Int, _ height: Int, _ image: CGImage? = nil) {
        guard width > 0, height > 0, width <= 8192, height <= 8192,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        self.width = width
        self.height = height
        self.context = context
        row = context.bytesPerRow
        bytes = data.assumingMemoryBound(to: UInt8.self)
        context.interpolationQuality = .high
        if let image { context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height)) }
    }

    var image: CGImage? { context.makeImage() }

    @inline(__always) func at(_ x: Int, _ y: Int) -> UnsafeMutablePointer<UInt8> { bytes + y * row + x * 4 }

    /// Every pixel, its colours without their alpha for the while.
    func forEach(_ change: (inout (r: Int, g: Int, b: Int, a: Int)) -> Void) {
        for y in 0..<height {
            var p = bytes + y * row
            for _ in 0..<width {
                let a = Int(p[3])
                var pixel = a == 0 || a == 255 ? (r: Int(p[0]), g: Int(p[1]), b: Int(p[2]), a: a)
                    : (r: min(255, Int(p[0]) * 255 / a), g: min(255, Int(p[1]) * 255 / a), b: min(255, Int(p[2]) * 255 / a), a: a)
                change(&pixel)
                p[0] = UInt8(pixel.r * pixel.a / 255)
                p[1] = UInt8(pixel.g * pixel.a / 255)
                p[2] = UInt8(pixel.b * pixel.a / 255)
                p[3] = UInt8(pixel.a)
                p += 4
            }
        }
    }
}

extension CGImage {
    /// A part of the picture, counted from its top left corner.
    func part(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> CGImage? {
        cropping(to: CGRect(x: x, y: y, width: width, height: height))
    }

    func resized(_ width: Int, _ height: Int) -> CGImage? { AUVThemePixels(max(1, width), max(1, height), self)?.image }

    /// No longer than so many pixels.
    func limited(to longest: Int) -> CGImage {
        let most = max(width, height)
        guard most > longest else { return self }
        return resized(width * longest / most, height * longest / most) ?? self
    }
}
