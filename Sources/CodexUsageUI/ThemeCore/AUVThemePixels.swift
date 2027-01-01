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
        guard width > 0, height > 0, width <= 8192, height <= 8192, let context = Self.context(width, height), let data = context.data else { return nil }
        self.width = width
        self.height = height
        self.context = context
        row = context.bytesPerRow
        bytes = data.assumingMemoryBound(to: UInt8.self)
        context.interpolationQuality = .high
        if let image { context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height)) }
    }

    /// From pages of its own, which go back whole. Between the many small
    /// things of an app, sheets that come and go leave holes that stay.
    private static func context(_ width: Int, _ height: Int) -> CGContext? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue, size = width * 4 * height
        guard size >= 16_384, let pages = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0), pages != MAP_FAILED else {
            return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info)
        }
        let length = UnsafeMutableRawPointer(bitPattern: size)
        guard let made = CGContext(data: pages, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info,
                                   releaseCallback: { size, pages in if let pages { munmap(pages, Int(bitPattern: size)) } }, releaseInfo: length) else { munmap(pages, size); return nil }
        return made
    }

    var image: CGImage? { context.makeImage() }

    @inline(__always) func at(_ x: Int, _ y: Int) -> UnsafeMutablePointer<UInt8> { bytes + y * row + x * 4 }

    /// Where something is drawn: side by side, with the wide empty spaces
    /// between them left out.
    func filled(apart: Int = 48) -> [CGRect] {
        var tops = [Int](repeating: height, count: width), ends = [Int](repeating: -1, count: width)
        for y in 0..<height {
            let line = bytes + y * row
            for x in 0..<width where line[x * 4 + 3] != 0 {
                if tops[x] == height { tops[x] = y }
                ends[x] = y
            }
        }
        var out: [CGRect] = [], start: Int?, last = 0
        func close() {
            guard let from = start else { return }
            let top = tops[from...last].min()!, end = ends[from...last].max()!
            out.append(CGRect(x: from, y: top, width: last - from + 1, height: end - top + 1))
            start = nil
        }
        for x in 0..<width where ends[x] >= 0 {
            if start != nil, x - last > apart { close() }
            if start == nil { start = x }
            last = x
        }
        close()
        return out
    }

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
