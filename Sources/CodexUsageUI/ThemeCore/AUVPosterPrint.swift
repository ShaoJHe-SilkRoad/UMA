import CoreGraphics
import CoreText
import SwiftUI

/// What is done to a character's picture before it is put on a page.
enum AUVPosterTreat: Hashable {
    /// As it is, its lines sharp again where it is enlarged.
    case own
    /// In these flat inks only, from its darkest parts to its lightest.
    case inks([String])
    /// Red, green and blue beside each other, and lines out of their place.
    /// Both in parts of the figure's height.
    case tube(shift: Int, tears: [Tear])
    /// Light behind it, a little shade on it.
    case glow(String, String)

    /// In thousandths of the figure's height.
    struct Tear: Hashable { let from, high, by: Int }
}

extension AUVPosterStore {
    /// The part of the figure that is on the page, as sharp as it is shown
    /// there, and where that part stands. A close-up is several times larger
    /// than the picture it is made from: enlarged by the system its edges
    /// would run and its lines go soft.
    static func close(_ picture: AUVPosterPicture, _ plan: AUVPosterPlan, density: CGFloat, _ kind: AUVPosterTreat, extra room: CGFloat = 0) -> (picture: AUVPosterPicture, box: CGRect)? {
        guard picture.moments.count > 0, plan.figure.width > 1, plan.figure.height > 1 else { return nil }
        // Its moments stay as they are; a grid of pixels as well.
        if kind == .own, picture.moments.count > 1 || picture.id.cell > 0 { return (picture, plan.figure) }
        let figure = plan.figure, margin = (plan.tilt == 0 ? 0.07 : 0.24) * max(plan.size.width, plan.size.height) + room
        let seen = CGRect(origin: .zero, size: plan.size).insetBy(dx: -margin, dy: -margin).intersection(figure)
        guard !seen.isNull, seen.width > 1, seen.height > 1 else { return nil }
        // In steps, so that a window being resized seldom makes it anew.
        let steps: CGFloat = 14
        let l = max(0, ((seen.minX - figure.minX) / figure.width * steps).rounded(.down) / steps), r = min(1, ((seen.maxX - figure.minX) / figure.width * steps).rounded(.up) / steps)
        let t = max(0, ((seen.minY - figure.minY) / figure.height * steps).rounded(.down) / steps), b = min(1, ((seen.maxY - figure.minY) / figure.height * steps).rounded(.up) / steps)
        let w = CGFloat(picture.moments.width), h = CGFloat(picture.moments.height)
        var high = picture.id.cell > 0 ? h : pow(1.22, (log(max(8, figure.height * density)) / log(1.22)).rounded(.up))
        // Not finer than a page can show, whatever it is enlarged to.
        let area = high * (b - t) * high * w / h * (r - l), most: CGFloat = 1_700_000
        if area > most { high *= (most / area).squareRoot() }
        let part = CGRect(x: (picture.isTurned ? 1 - r : l) * w, y: t * h, width: (r - l) * w, height: (b - t) * h)
        let width = max(1, Int(part.width * high / h)), height = max(1, Int(part.height * high / h))
        let key = "close/\(picture.isGrey)/\(picture.id)/\(picture.isTurned)/\(Int(part.minX)),\(Int(part.minY)),\(Int(part.width)),\(Int(part.height))/\(width)x\(height)/\(kind)"
        defer { picture.moments.letGo() }
        let made = treated(key) { picture.frames.first.flatMap { first in treat(first, part, width, height, kind, isTurned: picture.isTurned, top: Double(t), high: Double(high)) } }
        guard let image = made.image else { return nil }
        // Slanted round the figure's middle, not round the part's own.
        var box = CGRect(x: figure.minX + l * figure.width, y: figure.minY + t * figure.height, width: (r - l) * figure.width, height: (b - t) * figure.height)
        if plan.tilt != 0 {
            let turn = plan.tilt * .pi / 180, dx = box.midX - figure.midX, dy = box.midY - figure.midY
            box = box.offsetBy(dx: dx * cos(turn) - dy * sin(turn) - dx, dy: dx * sin(turn) + dy * cos(turn) - dy)
        }
        if made.pad > 0 { let pad = CGFloat(made.pad) * box.height / CGFloat(height); box = box.insetBy(dx: -pad, dy: -pad) }
        return (AUVPosterPicture(id: .init(art: picture.id.art, part: picture.id.part, width: image.width, height: image.height, cell: picture.id.cell, count: 1, extra: AUVThemeStash.stable(key)),
                                 frames: [image], isCut: picture.isCut, isTurned: picture.isTurned, pace: 1, isGrey: picture.isGrey), box)
    }

    private static func treated(_ key: String, _ make: () -> (CGImage, Int)?) -> (image: CGImage?, pad: Int) {
        let image = kept(key) { make().map { made in pads[key] = made.1; return [made.0] } ?? [] }.first
        if pads.count > 80 { pads = pads.filter { $0.key == key } }
        return (image, pads[key] ?? 0)
    }

    nonisolated static func treat(_ image: CGImage, _ part: CGRect, _ width: Int, _ height: Int, _ kind: AUVPosterTreat, isTurned: Bool, top: Double, high: Double) -> (CGImage, Int)? {
        let grows = Double(height) / Double(part.height)
        guard let cut = image.cropping(to: part.integral) else { return nil }
        let p: AUVThemePixels
        if grows > 1.15, let source = AUVThemePixels(cut.width, cut.height, cut), let large = source.enlarged(CGRect(x: 0, y: 0, width: cut.width, height: cut.height), width, height) {
            large.sharpenEdge(by: grows)
            p = large
        } else if let same = AUVThemePixels(width, height, cut) { p = same } else { return nil }
        switch kind {
        case .own:
            if grows > 1.6 { p.crispen(steps: 15, reach: 24) }
            return p.image.map { ($0, 0) }
        case let .inks(names):
            p.inInks(names.compactMap(AUVThemeColor.init(hex:)))
            return p.image.map { ($0, 0) }
        case let .tube(shift, tears):
            if grows > 1.6 { p.crispen(steps: 15, reach: 24) }
            guard let out = AUVThemePixels(p.width, p.height) else { return nil }
            let side = isTurned ? -1 : 1, by = max(1, Int(Double(shift) / 1000 * high)) * side
            for y in 0..<p.height {
                let at = Int((top + Double(y) / high) * 1000), torn = tears.first { at >= $0.from && at < $0.from + $0.high }.map { Int(Double($0.by) / 1000 * high) * side } ?? 0
                for x in 0..<p.width {
                    let q = out.at(x, y)
                    var alpha: UInt8 = 0
                    for (c, move) in [by, 0, -by].enumerated() {
                        let from = x + move - torn
                        guard from >= 0, from < p.width else { continue }
                        let s = p.at(from, y)
                        q[c] = s[c]; alpha = max(alpha, s[3])
                    }
                    q[3] = alpha
                }
            }
            return out.image.map { ($0, 0) }
        case let .glow(light, shade):
            if grows > 1.6 { p.crispen(steps: 15, reach: 24) }
            guard let light = AUVThemeColor(hex: light), let shade = AUVThemeColor(hex: shade) else { return nil }
            p.context.setBlendMode(.sourceAtop)
            p.context.setFillColor(shade.cg(0.16))
            p.context.fill(CGRect(x: 0, y: 0, width: p.width, height: p.height))
            let pad = max(4, Int(high * 0.02))
            guard let body = p.image, let out = AUVThemePixels(p.width + pad * 2, p.height + pad * 2) else { return nil }
            let box = CGRect(x: pad, y: pad, width: p.width, height: p.height)
            out.context.setShadow(offset: .zero, blur: CGFloat(pad) * 0.8, color: light.cg(0.9))
            out.context.draw(body, in: box)
            return out.image.map { ($0, pad) }
        }
    }

    /// Its outline only, small: it is drawn many times over.
    static func outline(_ picture: AUVPosterPicture) -> CGImage? {
        kept("outline/\(picture.id)") {
            guard let first = picture.frames.first else { return [] }
            let small = first.limited(to: 760)
            guard let p = AUVThemePixels(small.width, small.height, small) else { return [] }
            p.context.setBlendMode(.sourceIn)
            p.context.setFillColor(CGColor(gray: 0, alpha: 1))
            p.context.fill(CGRect(x: 0, y: 0, width: p.width, height: p.height))
            return [p.image].compactMap { $0 }
        }.first
    }

    // MARK: Prints of a face

    /// One tile for each scheme: its first colour is the paper, the others go
    /// from the darkest to the lightest.
    static func tiles(_ face: AUVPosterFace, ratio: CGFloat, side: Int, schemes: [[String]]) -> [CGImage] {
        kept("tiles/\(face.key)/\(face.isTurned)/\(Int(ratio * 12))/\(side)/\(schemes)") {
            let all = face.all(), faces = all.isEmpty ? [face.image()].compactMap { $0 } : all
            guard !faces.isEmpty else { return [] }
            let width = max(8, ratio > 1 ? side : Int(CGFloat(side) * ratio)), height = max(8, ratio > 1 ? Int(CGFloat(side) / ratio) : side)
            return schemes.enumerated().compactMap { index, names in
                let image = faces[index % faces.count], head = AUVPosterHead.agreed(image, all), scheme = names.compactMap(AUVThemeColor.init(hex:))
                let wide = head.width * 1.52 * max(1, ratio), high = wide / ratio
                // No gap under the shoulders.
                let part = CGRect(x: head.midX - wide / 2, y: min(head.minY + head.height * 0.52 - high / 2, CGFloat(image.height) - high), width: wide, height: high)
                // Room around what there is, clear.
                guard scheme.count > 2, let sheet = AUVThemePixels(Int(part.width), Int(part.height)) else { return nil }
                sheet.context.draw(image, in: CGRect(x: -part.minX, y: part.maxY - CGFloat(image.height), width: CGFloat(image.width), height: CGFloat(image.height)))
                guard let p = sheet.enlarged(CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height), width, height) else { return nil }
                p.sharpenEdge(by: Double(height) / Double(sheet.height))
                p.inInks(Array(scheme.dropFirst()))
                guard let out = AUVThemePixels(width, height) else { return nil }
                let page = CGRect(x: 0, y: 0, width: width, height: height)
                out.context.setFillColor(scheme[0].cg())
                out.context.fill(page)
                if face.isTurned { out.context.translateBy(x: CGFloat(width), y: 0); out.context.scaleBy(x: -1, y: 1) }
                if let face = p.image { out.context.draw(face, in: page) }
                return out.image
            }
        }
    }

    // MARK: Typefaces a style has of its own

    /// All of them come with the system.
    enum Lettering: String {
        case heavy = "HelveticaNeue-CondensedBlack", block = "Futura-CondensedExtraBold", fine = "BodoniSvtyTwoITCTT-Book", dark = "BodoniSvtyTwoITCTT-Bold"
        case title = "Didot-Bold", screen = "Menlo-Bold"

        /// Chinese words beside it; the first one there is.
        var beside: [String] {
            switch self {
            case .fine: ["STSongti-SC-Regular", "AUVSong-Light", "PingFangSC-Regular"]
            case .dark, .title: ["STSongti-SC-Bold", "PingFangSC-Semibold"]
            case .heavy, .block, .screen: ["PingFangSC-Semibold"]
            }
        }

        func font(_ size: CGFloat) -> CTFont {
            let others = beside.map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0) }
            let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: rawValue, kCTFontCascadeListAttribute: others] as [CFString: Any] as CFDictionary)
            return CTFontCreateWithFontDescriptor(descriptor, size, nil)
        }
    }

    /// The figures in the style's own typeface, unless a person chose one.
    static func letters(_ text: String, _ theme: AUVTheme, _ type: Lettering) -> CGPath {
        theme.figureFont == .system ? letters(text, type) : letters(text, theme)
    }

    static func letters(_ text: String, _ type: Lettering) -> CGPath {
        outline("\(type.rawValue)/\(text)", text, type.font(200), kern: type == .title ? -6 : -4)
    }
}

extension AUVThemePixels {
    /// Edges that ran when they were enlarged are drawn together again.
    func sharpenEdge(by grows: Double) {
        let k = max(1, grows * 0.7)
        for y in 0..<height { for x in 0..<width {
            let q = at(x, y)
            guard q[3] > 0, q[3] < 255 else { continue }
            let old = Double(q[3]) / 255, new = min(1, max(0, (old - 0.5) * k + 0.5)), share = new / old
            for c in 0..<3 { q[c] = UInt8(max(0, min(255 * new, Double(q[c]) * share))) }
            q[3] = UInt8(new * 255)
        } }
    }

    private static func light(_ q: UnsafeMutablePointer<UInt8>) -> Double { Double(Int(q[0]) * 54 + Int(q[1]) * 183 + Int(q[2]) * 19) / 65_280 }

    /// Its light parted into flat steps with clean borders, as a print has it.
    func crispen(steps: Double, reach: Int) {
        guard let wide = image?.resized(width / reach, height / reach).flatMap({ AUVThemePixels(width, height, $0) }) else { return }
        for y in 0..<height { for x in 0..<width {
            let q = at(x, y)
            guard q[3] > 0 else { continue }
            let l = Self.light(q), around = Self.light(wide.at(x, y))
            // At its rim the ground is mixed in; there it is left alone.
            let sharp = q[3] < 250 ? l * steps : min(1, max(0, l + (l - around) * 0.30)) * steps, whole = sharp.rounded(.down), rest = sharp - whole
            let new = (whole + min(1, max(0, (rest - 0.5) * 4 + 0.5))) / steps, change = new / max(0.02, l)
            for c in 0..<3 { q[c] = UInt8(max(0, min(Double(q[3]), Double(q[c]) * change))) }
        } }
    }

    /// In a few flat inks. White hair has its strands as well as dark hair:
    /// the steps lie between the picture's own darkest and lightest parts.
    func inInks(_ inks: [AUVThemeColor]) {
        guard inks.count > 1 else { return }
        var counts = [Int](repeating: 0, count: 256), all = 0
        func light(_ q: UnsafeMutablePointer<UInt8>) -> Double { min(1, Self.light(q) * 255 / Double(q[3])) }
        for y in stride(from: 0, to: height, by: 3) { for x in stride(from: 0, to: width, by: 3) {
            let q = at(x, y)
            if q[3] > 250 { counts[Int(light(q) * 255)] += 1; all += 1 }
        } }
        guard all > 0 else { return }
        func level(_ share: Double) -> Double {
            var sum = 0
            for (value, count) in counts.enumerated() { sum += count; if Double(sum) >= Double(all) * share { return Double(value) / 255 } }
            return 1
        }
        let low = min(0.3, level(0.02)), high = max(low + 0.25, level(0.93)), middle = level(0.35)
        // Mostly light ones are pulled down, or half of them would have no lines.
        let bend = max(1, min(2.6, log(0.55) / log(min(0.97, max(0.3, (middle - low) / (high - low))))))
        let steps = Double(inks.count)
        let table = inks.map { (r: $0.r * 255, g: $0.g * 255, b: $0.b * 255) }
        for y in 0..<height { for x in 0..<width {
            let q = at(x, y)
            guard q[3] > 0 else { continue }
            let l = pow(min(1, max(0, (light(q) - low) / (high - low))), bend) * steps - 0.5, whole = l.rounded(.down)
            let share = min(1, max(0, (l - whole - 0.5) * 5 + 0.5)), alpha = Double(q[3]) / 255
            let a = table[min(inks.count - 1, max(0, Int(whole)))], b = table[min(inks.count - 1, max(0, Int(whole) + 1))]
            q[0] = UInt8((a.r + (b.r - a.r) * share) * alpha)
            q[1] = UInt8((a.g + (b.g - a.g) * share) * alpha)
            q[2] = UInt8((a.b + (b.b - a.b) * share) * alpha)
        } }
    }
}
