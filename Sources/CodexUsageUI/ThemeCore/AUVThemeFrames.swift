import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A few moments of one pose, side by side in one picture and all of one
/// width: a page turned, a thumb on a phone, a blink.
struct AUVThemeStrip {
    var image: CGImage
    var count: Int
    /// Seconds a moment stays.
    var pace: Double

    func frame(_ index: Int) -> CGImage? {
        let wide = image.width / max(1, count)
        return image.part(index * wide, 0, wide, image.height)
    }
}

/// Moving pictures taken apart, and moments put together to one strip.
enum AUVThemeFrames {
    /// More would cost memory and tell nothing new in a movement this small.
    static let most = 12
    static let sheetPace = 0.45
    static let paces = 0.04...2.0

    struct Reel { var frames: [CGImage]; var pace: Double }

    /// A GIF, an animated PNG or WebP; nil for a picture that stands still.
    static func read(_ data: Data) -> Reel? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let all = CGImageSourceGetCount(source), type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        guard all > 1, let type, [.gif, .png, .webP].contains(type) || type.identifier == "public.heics" else { return nil }
        let picked = pick(all)
        let frames = picked.compactMap { index in
            !AUVThemeShelf.fits(source, index, most: AUVThemeShelf.mostInFile) ? nil : CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)?.limited(to: 1024)
        }
        guard frames.count > 1 else { return nil }
        let whole = (0..<min(all, 400)).reduce(0.0) { $0 + delay(source, $1) } * Double(all) / Double(min(all, 400))
        return Reel(frames: frames, pace: whole / Double(frames.count))
    }

    /// The first seconds of a short film.
    static func read(film url: URL) async -> Reel? {
        let asset = AVURLAsset(url: url)
        guard let whole = try? await asset.load(.duration).seconds, whole.isFinite, whole > 0.1,
              (try? await asset.loadTracks(withMediaType: .video))?.isEmpty == false else { return nil }
        let long = min(whole, 4), maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 1024, height: 1024)
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .init(seconds: 0.1, preferredTimescale: 600)
        var frames: [CGImage] = []
        for index in 0..<most {
            let time = CMTime(seconds: long * Double(index) / Double(most), preferredTimescale: 600)
            if let image = try? await maker.image(at: time).image { frames.append(image) }
        }
        return frames.count > 1 ? Reel(frames: frames, pace: long / Double(frames.count)) : nil
    }

    static func isFilm(_ url: URL) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true }

    /// So many of them, evenly spread.
    static func pick(_ all: Int) -> [Int] { all <= most ? Array(0..<all) : (0..<most).map { $0 * all / most } }

    private static func delay(_ source: CGImageSource, _ index: Int) -> Double {
        let all = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        for (part, keys) in [(kCGImagePropertyGIFDictionary, [kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime]),
                             (kCGImagePropertyPNGDictionary, [kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime]),
                             (kCGImagePropertyWebPDictionary, [kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime]),
                             (kCGImagePropertyHEICSDictionary, [kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime])] {
            guard let found = all[part] as? [CFString: Any] else { continue }
            for key in keys { if let time = found[key] as? Double, time > 0.005 { return time } }
        }
        return 0.1
    }

    // MARK: To one strip

    /// Moments cut from one place in one frame each: they fit as they are.
    static func strip(aligned frames: [CGImage], pace: Double, height: Int) -> AUVThemeStrip? {
        guard let first = frames.first, frames.count > 1 else { return nil }
        let scale = min(1, Double(height) / Double(first.height)), h = max(1, Int(Double(first.height) * scale))
        let w = min(8192 / frames.count, max(1, Int(Double(first.width) * scale)))
        guard let out = AUVThemePixels(w * frames.count, h) else { return nil }
        for (index, frame) in frames.enumerated() { out.context.draw(frame, in: CGRect(x: index * w, y: 0, width: w, height: h)) }
        return out.image.map { AUVThemeStrip(image: $0, count: frames.count, pace: min(paces.upperBound, max(paces.lowerBound, pace))) }
    }

    /// Moments an AI drew one beside the other, each cut to its own size:
    /// every one is laid where it fits the first best, so that only what
    /// really moves is seen to move.
    static func strip(drawn frames: [CGImage], pace: Double = sheetPace) -> AUVThemeStrip? {
        guard frames.count > 1, let first = frames.first else { return nil }
        let places = [CGPoint.zero] + frames.dropFirst().map { offset(of: $0, to: first) }
        // From the first one's left and bottom.
        let left = zip(places, frames).map { $0.0.x }.min()!, right = zip(places, frames).map { $0.0.x + CGFloat($0.1.width) }.max()!
        let top = zip(places, frames).map { $0.0.y + CGFloat($0.1.height) }.max()!
        let w = Int((right - left).rounded(.up)), h = Int(top.rounded(.up))
        guard w > 0, w * frames.count <= 8192, h > 0, let out = AUVThemePixels(w * frames.count, h) else { return nil }
        for (index, frame) in frames.enumerated() {
            let place = CGRect(x: CGFloat(index * w) + (places[index].x - left).rounded(), y: places[index].y.rounded(), width: CGFloat(frame.width), height: CGFloat(frame.height))
            out.context.saveGState()
            out.context.clip(to: CGRect(x: index * w, y: 0, width: w, height: h))
            out.context.draw(frame, in: place)
            out.context.restoreGState()
        }
        return out.image.map { AUVThemeStrip(image: $0, count: frames.count, pace: pace) }
    }

    /// How far from the first one's lower left corner. Looked for on small
    /// copies, a seventh of the size to either side.
    static func offset(of frame: CGImage, to first: CGImage) -> CGPoint { fit(of: frame, to: first).place }

    /// And how much still differs there: 0 for the same picture.
    static func fit(of frame: CGImage, to first: CGImage) -> (place: CGPoint, cost: Double) {
        let tall = 72, scale = Double(first.height) / Double(tall)
        func small(_ image: CGImage) -> AUVThemePixels? {
            AUVThemePixels(max(2, Int(Double(image.width) / scale)), max(2, Int(Double(image.height) / scale)), image)
        }
        guard let a = small(first), let b = small(frame) else { return (.zero, 0) }
        let middle = (a.width - b.width) / 2, reach = max(3, a.width / 7), rise = tall / 9
        var best = (cost: Double.infinity, x: middle, y: 0)
        // Up from the foot, which most of them share.
        for dy in -rise...rise {
            for dx in (middle - reach)...(middle + reach) {
                var sum = 0, seen = 0
                for y in stride(from: 0, to: tall, by: 2) {
                    let ay = a.height - 1 - y, by = b.height - 1 - (y - dy)
                    guard ay >= 0 else { continue }
                    for x in stride(from: 0, to: a.width, by: 2) {
                        let p = a.at(x, ay), bx = x - dx
                        seen += 1
                        guard by >= 0, by < b.height, bx >= 0, bx < b.width else { sum += Int(p[3]) * 2; continue }
                        let q = b.at(bx, by)
                        for c in 0..<4 { sum += abs(Int(p[c]) - Int(q[c])) }
                    }
                }
                // Where two fit alike, the one that moves less.
                let cost = Double(sum) / Double(max(1, seen)) + Double(abs(dx - middle) + abs(dy)) * 0.05
                if cost < best.cost { best = (cost, dx, dy) }
            }
        }
        // None may hang below the ground, where it would be cut.
        return (CGPoint(x: Double(best.x) * scale, y: max(0, Double(best.y) * scale)), best.cost)
    }
}
