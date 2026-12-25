import CoreGraphics
import Foundation
import SwiftUI

/// What the name of the look in use stands on.
/// Standard has none. Wabi-sabi: a piece of old wall the rain has run down,
/// which is matter and time, not a picture of either. Brutalist: a slab over
/// hazard stripes.
struct AUVLookMark<Label: View>: View {
    enum Matter: Sendable { case none, wall, hazard }

    private let matter: Matter
    private let isDark: Bool
    private let label: Label

    init(_ matter: Matter, isDark: Bool, @ViewBuilder label: () -> Label) {
        (self.matter, self.isDark, self.label) = (matter, isDark, label())
    }

    /// The label's colour on it; nil on none.
    static func ink(_ matter: Matter, isDark: Bool) -> Color? {
        switch matter {
        case .none: nil
        case .wall: isDark ? Color(red: 0.90, green: 0.88, blue: 0.84) : Color(red: 0.15, green: 0.14, blue: 0.12)
        case .hazard: isDark ? .black : Color(red: 0.96, green: 0.95, blue: 0.94)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            switch matter {
            case .none:
                label.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .wall:
                label.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        Image(decorative: AUVWeatheredWall.image(isDark: isDark), scale: 2).resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: h)
                    }
                    // A regular card's corner.
                    .clipShape(RoundedRectangle(cornerRadius: min(10, h * 0.3), style: .continuous))
            case .hazard:
                let depth = (h * 0.13).rounded()
                ZStack {
                    Color(red: 1, green: 0.84, blue: 0.04)
                        .overlay { HazardStripes(pitch: depth * 1.7).fill(.black) }
                        .clipped()
                        .padding(.leading, depth).padding(.top, depth)
                    label.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(isDark ? Color(red: 0.94, green: 0.94, blue: 0.93) : .black)
                        .padding(.trailing, depth).padding(.bottom, depth)
                }
            }
        }
    }
}

private struct HazardStripes: Shape {
    let pitch: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(), x = rect.minX - rect.height
        while x < rect.maxX {
            path.addLines([CGPoint(x: x, y: rect.maxY), CGPoint(x: x + rect.height, y: rect.minY),
                           CGPoint(x: x + rect.height + pitch / 2, y: rect.minY), CGPoint(x: x + pitch / 2, y: rect.maxY)])
            path.closeSubpath()
            x += pitch
        }
        return path
    }
}

/// Plaster that has stood in the weather: water runs down it, damp has
/// coloured it, moss has begun at the foot. Worked out point by point, the
/// same every time, once for light and once for dark.
enum AUVWeatheredWall {
    static func image(isDark: Bool) -> CGImage { isDark ? dark : light }
    private static let light = draw(isDark: false)
    private static let dark = draw(isDark: true)

    private static func hash(_ x: Int, _ y: Int, _ seed: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 2_147_483_647))
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h & 0xFFFF) / 65_535
    }

    private static func noise(_ x: Double, _ y: Double, _ seed: Int) -> Double {
        let left = Int(floor(x)), top = Int(floor(y))
        func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let across = ease(x - floor(x)), down = ease(y - floor(y))
        let a = hash(left, top, seed), b = hash(left + 1, top, seed)
        let c = hash(left, top + 1, seed), d = hash(left + 1, top + 1, seed)
        return a + (b - a) * across + (c - a) * down + (a - b - c + d) * across * down
    }

    /// Noise at several sizes at once, as matter has it.
    private static func grain(_ x: Double, _ y: Double, _ seed: Int, _ layers: Int = 4) -> Double {
        var sum = 0.0, share = 0.5, size = 1.0, whole = 0.0
        for layer in 0..<layers {
            sum += share * noise(x * size, y * size, seed + layer * 7)
            whole += share
            share *= 0.5
            size *= 2.03
        }
        return sum / whole
    }

    private static func rise(_ from: Double, _ to: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }

    private static func draw(isDark: Bool) -> CGImage {
        let width = 240.0, height = 64.0, scale = 2.0
        let columns = Int(width * scale), rows = Int(height * scale)
        typealias Tone = SIMD3<Double>
        let plaster: Tone = isDark ? [0.285, 0.278, 0.262] : [0.795, 0.782, 0.748]
        let wet: Tone = isDark ? [0.205, 0.202, 0.190] : [0.655, 0.645, 0.612]
        let damp: Tone = isDark ? [0.335, 0.295, 0.230] : [0.755, 0.685, 0.570]
        let moss: Tone = isDark ? [0.285, 0.325, 0.205] : [0.560, 0.605, 0.440]
        var bytes = [UInt8](repeating: 255, count: columns * rows * 4)
        for row in 0..<rows {
            for column in 0..<columns {
                let x = Double(column) / scale, y = Double(row) / scale
                var tone = plaster
                func mix(_ other: Tone, _ share: Double) { tone += (other - tone) * share }
                mix(wet, rise(0.48, 0.80, grain(x / 3.4, y / 46, 15)) * (0.25 + 0.6 * y / height))
                mix(damp, rise(0.52, 0.78, grain(x / 24, y / 17, 26)) * 0.45)
                let fine = grain(x * 1.9, y * 1.9, 90, 3) - 0.5
                let grows = rise(0.52, 0.76, grain(x / 11, y / 8, 44) * 0.62 + x / width * 0.18 + y / height * 0.28)
                mix(moss, max(0, grows * (0.50 + fine * 0.7)))
                tone += fine * 0.09
                for channel in 0..<3 { bytes[(row * columns + column) * 4 + channel] = UInt8(min(1, max(0, tone[channel])) * 255) }
            }
        }
        let context = CGContext(data: &bytes, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        return context!.makeImage()!
    }
}
