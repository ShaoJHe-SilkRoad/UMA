import CoreGraphics
import CoreText
import SwiftUI

/// A character's picture as a poster takes it.
@MainActor
struct AUVPosterPicture {
    let id: AUVThemeFigure.ID
    let moments: AUVThemeMoments
    var frames: [CGImage] { moments.images }
    /// It ends in a straight cut instead of feet.
    let isCut: Bool
    let isTurned: Bool
    var pace = 1.0
    /// Drawn without its colours, for a reading that is old: another picture.
    var isGrey = false

    init(id: AUVThemeFigure.ID, moments: AUVThemeMoments, isCut: Bool, isTurned: Bool, pace: Double = 1, isGrey: Bool = false) {
        (self.id, self.moments, self.isCut, self.isTurned, self.pace, self.isGrey) = (id, moments, isCut, isTurned, pace, isGrey)
    }
    init(id: AUVThemeFigure.ID, frames: [CGImage], isCut: Bool, isTurned: Bool, pace: Double = 1, isGrey: Bool = false) {
        self.init(id: id, moments: AUVThemeMoments(frames), isCut: isCut, isTurned: isTurned, pace: pace, isGrey: isGrey)
    }
}

/// The moments of one picture. A poster makes its print from them and needs
/// no more than their size afterwards: they can be let go, and are read
/// again should they be wanted once more.
@MainActor
final class AUVThemeMoments {
    nonisolated let width, height, count: Int
    private var loan: AUVThemeLoan
    private let read: (() -> [CGImage])?

    init(_ images: [CGImage], again read: (() -> [CGImage])? = nil) {
        (loan, self.read) = (AUVThemeLoan(images), read)
        (width, height, count) = (images.first?.width ?? 0, images.first?.height ?? 0, images.count)
    }

    var images: [CGImage] {
        if let found = loan.images { return found }
        let made = read?() ?? []
        if !made.isEmpty { loan = AUVThemeLoan(made); AUVThemeRest.touched() }
        return made
    }
    func letGo(unused seconds: Double = 0) { if read != nil { loan.letGo(unused: seconds) } }
}

/// A face alone, opened only where it is drawn anew.
struct AUVPosterFace {
    let key: String
    let isTurned: Bool
    let image: () -> CGImage?
    /// Every expression there is, to look for the head with: the figure may
    /// have been painted with any of them.
    let all: () -> [CGImage]

    /// The one made for this state, or cut from the character's picture.
    init?(_ theme: AUVTheme, _ info: AUVThemeShelf.Info, state: Int, shelf: AUVThemeShelf) {
        let art = theme.art
        if let index = info.face(state) {
            (key, isTurned) = ("\(art)/face\(index)", theme.isTurned(.face(index)))
            image = { shelf.image(art, .face(index)) }
            all = { (0..<4).filter { info.parts.contains(.face($0)) }.compactMap { shelf.image(art, .face($0)) } }
        } else if let part: AUVThemeShelf.Part = info.body().map({ .body($0) }) ?? info.pose(0).map({ .pose($0) }) {
            (key, isTurned) = ("\(art)/\(part.file)", theme.isTurned(part))
            image = {
                shelf.image(art, part).flatMap { whole in
                    let upper = whole.part(0, 0, whole.width, max(1, info.body() == nil ? whole.height : whole.height * 2 / 5)) ?? whole
                    let head = info.body() == nil ? AUVThemeFace.inside(upper) : AUVPosterHead.find(upper, isFace: false).insetBy(dx: -CGFloat(whole.height) * 0.05, dy: -CGFloat(whole.height) * 0.05)
                    return upper.cropping(to: head)
                }
            }
            all = { [] }
        } else { return nil }
    }
}

/// What a poster is made of, kept for the few that were shown last: nothing
/// is drawn again while a character breathes or a level moves.
@MainActor
enum AUVPosterStore {
    private static var shapes: [String: AUVPosterPlan.Shape] = [:]
    private static var tones: [String: AUVPosterTone] = [:]
    private static var pictures: [(key: String, loan: AUVThemeLoan)] = []
    private static var letters: [String: CGPath] = [:]
    /// The room left around a picture that was made larger than it was.
    static var pads: [String: Int] = [:]

    /// In bytes, beside what is on the screen; the newest few stay whatever
    /// they take while a page is put together.
    static let room = 6_000_000, always = 2
    /// Names of pictures that are gone cost nothing, but there is an end to it.
    private static let most = 60

    private static func trim() {
        var all = bytes
        for entry in pictures.dropLast(always) where all > room && entry.loan.isHeld {
            entry.loan.letGo()
            all -= entry.loan.bytes
        }
        if pictures.count > most { pictures.removeAll { !$0.loan.isThere } }
        if pictures.count > most * 2 { pictures.removeFirst(pictures.count - most) }
    }
    static var bytes: Int { pictures.reduce(0) { $0 + ($1.loan.isHeld ? $1.loan.bytes : 0) } }

    /// What is made meanwhile is not kept, and pushes nothing out.
    static func aside<Value>(_ make: () -> Value) -> Value {
        let own = pictures
        defer { pictures = own }
        return make()
    }

    static func forget() { (shapes, tones, pictures) = ([:], [:], []) }
    /// What is on the screen has its own hold on its pictures, and is found again.
    static func letGo(unused seconds: Double = 0) {
        for entry in pictures { entry.loan.letGo(unused: seconds) }
        pictures.removeAll { !$0.loan.isThere }
    }
    static func hasTone(_ art: String) -> Bool { tones[art] != nil }
    /// Worked out beforehand, beside what is moving.
    static func keep(_ tone: AUVPosterTone, for art: String) { tones[art] = tone }

    static func kept(_ key: String, _ make: () -> [CGImage]) -> [CGImage] {
        if let at = pictures.firstIndex(where: { $0.key == key }) {
            let hit = pictures.remove(at: at)
            if let images = hit.loan.images { pictures.append(hit); return images }
        }
        let made: [CGImage]
        if let known = AUVThemeStash.load(key) {
            made = known.images
            if known.extra > 0 { pads[key] = known.extra }
        } else {
            made = autoreleasepool { make().map(AUVThemeOneCopy.image) }
            AUVThemeStash.save(key, made, extra: pads[key] ?? 0)
        }
        pictures.append((key, AUVThemeLoan(made)))
        trim()
        AUVThemeRest.touched()
        return made
    }

    private static func key(_ picture: AUVPosterPicture) -> String { "\(picture.id)/\(picture.isTurned)/\(picture.isCut)" }

    static func shape(_ picture: AUVPosterPicture, face: AUVPosterFace?) -> AUVPosterPlan.Shape? {
        guard picture.moments.count > 0 else { return nil }
        let key = key(picture)
        if let known = shapes[key] { return known }
        if shapes.count > 40 { shapes = [:] }
        shapes[key] = AUVThemeStash.value("shape/\(key)") {
            picture.frames.first.flatMap { shape(of: $0, isTurned: picture.isTurned, isCut: picture.isCut, faces: picture.isCut ? [] : face?.all() ?? []) }
        }
        return shapes[key]
    }

    nonisolated static func shape(of image: CGImage, isTurned: Bool, isCut: Bool, faces: [CGImage] = []) -> AUVPosterPlan.Shape? {
        let w = CGFloat(image.width), h = CGFloat(image.height), n = AUVPosterPlan.Shape.grid
        guard w > 0, h > 0, let small = AUVThemePixels(n, n, image) else { return nil }
        // Its hands are as much skin as its face, but lower.
        let upper = isCut ? image : image.part(0, 0, image.width, max(1, Int(h * AUVPosterHead.upper))) ?? image
        var head = AUVPosterHead.find(upper, isFace: isCut, known: faces)
        head = CGRect(x: head.minX / w, y: head.minY / h, width: head.width / w, height: head.height / h)
        var filled = [Bool](repeating: false, count: n * n), sum = 0, count = 0
        for y in 0..<n { for x in 0..<n where small.at(isTurned ? n - 1 - x : x, y)[3] > 110 {
            filled[y * n + x] = true
            if y >= n * 7 / 10 { sum += x; count += 1 }
        } }
        if isTurned { head.origin.x = 1 - head.maxX }
        return .init(ratio: w / h, head: head, foot: count > 0 ? (CGFloat(sum) / CGFloat(count) + 0.5) / CGFloat(n) : 0.5, isCut: isCut, filled: filled)
    }

    static func tone(_ art: String, _ image: () -> CGImage?) -> AUVPosterTone {
        if let known = tones[art] { return known }
        guard let tone = AUVThemeStash.value("tone/\(art)", { image().map { AUVPosterTone($0) } }) else { return AUVPosterTone(hue: 4.6, chroma: 0) }
        tones[art] = tone
        return tone
    }

    // MARK: The hard shadow of a print

    /// The figure with its own outline in one colour behind it, moved by so
    /// many pixels. The picture grows by `pad` on every side.
    static func shadowed(_ picture: AUVPosterPicture, _ color: AUVThemeColor, dx: Int, dy: Int) -> (frames: [CGImage], pad: Int) {
        let pad = max(abs(dx), abs(dy))
        guard pad > 0 else { return (picture.frames, 0) }
        let across = picture.isTurned ? -dx : dx
        defer { picture.moments.letGo() }
        return (kept("shadow/\(picture.isGrey)/\(picture.id)/\(picture.isTurned)/\(color.hex)/\(dx)/\(dy)") {
            picture.frames.compactMap { image in
                guard let p = AUVThemePixels(image.width + pad * 2, image.height + pad * 2) else { return nil }
                let box = CGRect(x: pad, y: pad, width: image.width, height: image.height), behind = box.offsetBy(dx: CGFloat(across), dy: CGFloat(-dy))
                let c = p.context
                c.draw(image, in: behind)
                c.setBlendMode(.sourceIn)
                c.setFillColor(color.cg())
                c.fill(CGRect(x: 0, y: 0, width: p.width, height: p.height))
                c.setBlendMode(.normal)
                c.draw(image, in: box)
                return p.image
            }
        }, pad)
    }

    // MARK: The face in dots

    nonisolated static let sheetTall = CGSize(width: 402, height: 874), sheetWide = CGSize(width: 864, height: 661)

    private static func dotsKey(_ face: AUVPosterFace, _ isWide: Bool, _ ink: AUVPosterInk) -> String { "dots/\(face.key)/\(face.isTurned)/\(isWide)/\(ink.main.hex)/\(ink.ground.hex)" }

    /// What a page has to measure and to draw the first time, done beside
    /// everything else before anybody asks for it. Only the disk keeps it.
    static func warm(_ picture: AUVPosterPicture, _ face: AUVPosterFace?, isWide: Bool, ink: AUVPosterInk?) async {
        guard AUVThemeStash.folder != nil else { return }
        nonisolated(unsafe) let faces = face?.all, own = face?.image
        let shapeKey = key(picture), (isTurned, isCut) = (picture.isTurned, picture.isCut)
        if shapes[shapeKey] == nil, let first = picture.frames.first {
            shapes[shapeKey] = await Task.detached(priority: .utility) {
                autoreleasepool { AUVThemeStash.value("shape/\(shapeKey)") { shape(of: first, isTurned: isTurned, isCut: isCut, faces: isCut ? [] : faces?() ?? []) } }
            }.value
        }
        guard let face, let ink else { return }
        let dotsKey = dotsKey(face, isWide, ink), turned = face.isTurned, main = ink.main, dark = ink.ground
        guard !AUVThemeStash.has(dotsKey) else { return }
        await Task.detached(priority: .utility) {
            autoreleasepool {
                if let made = own?().flatMap({ dots($0, isTurned: turned, isWide: isWide, main: main, dark: dark, others: faces?() ?? []) }) { AUVThemeStash.save(dotsKey, [made]) }
            }
        }.value
    }

    /// Large as a wall, in two colours. Drawn once for each shape of page and
    /// only scaled after that.
    static func dots(_ face: AUVPosterFace, isWide: Bool, ink: AUVPosterInk) -> CGImage? {
        kept(dotsKey(face, isWide, ink)) {
            [face.image().flatMap { dots($0, isTurned: face.isTurned, isWide: isWide, main: ink.main, dark: ink.ground, others: face.all()) }].compactMap { $0 }
        }.first
    }

    nonisolated static func dots(_ face: CGImage, isTurned: Bool, isWide: Bool, main: AUVThemeColor, dark: AUVThemeColor, others: [CGImage] = []) -> CGImage? {
        let sheet = isWide ? sheetWide : sheetTall, scale: CGFloat = 1.75
        guard let p = AUVThemePixels(Int(sheet.width * scale), Int(sheet.height * scale)) else { return nil }
        let w = CGFloat(p.width), h = CGFloat(p.height), head = AUVPosterHead.agreed(face, others)
        let side = (isWide ? 1.40 : 1.95) * sheet.width * scale, k = side / max(1, head.width)
        let at = CGPoint(x: (isWide ? 0.64 : 0.55) * w, y: (isWide ? 0.40 : 0.27) * h), turn = (isWide ? 4.0 : 7.0) * .pi / 180
        let c = p.context
        c.saveGState()
        c.translateBy(x: at.x, y: h - at.y)
        c.rotate(by: turn)
        if isTurned { c.scaleBy(x: -1, y: 1) }
        c.draw(face, in: CGRect(x: -head.midX * k, y: -(CGFloat(face.height) - head.midY) * k, width: CGFloat(face.width) * k, height: CGFloat(face.height) * k))
        c.restoreGState()
        // From the darkest lines to the lightest skin, whatever its colours are:
        // white hair is to have its strands as well.
        var counts = [Int](repeating: 0, count: 256), all = 0
        func light(_ q: UnsafeMutablePointer<UInt8>) -> Int { (Int(q[0]) * 54 + Int(q[1]) * 183 + Int(q[2]) * 19) >> 8 }
        for y in stride(from: 0, to: p.height, by: 3) { for x in stride(from: 0, to: p.width, by: 3) {
            let q = p.at(x, y)
            if q[3] > 250 { counts[light(q)] += 1; all += 1 }
        } }
        func level(_ share: Double) -> Double {
            var sum = 0
            for (value, count) in counts.enumerated() { sum += count; if Double(sum) >= Double(all) * share { return Double(value) } }
            return 255
        }
        let low = level(0.04), high = max(low + 24, level(0.62))
        // Rows of dots at 45 degrees.
        let pitch = Double((isWide ? 9.5 : 7.5) * scale), step = 2 * .pi / pitch * 0.70710678
        let across = (0..<p.width + p.height).map { cos(Double($0) * step) }, down = (0..<p.width + p.height).map { cos((Double($0) - Double(p.height)) * step) }
        func byte(_ v: Double) -> Double { v * 255 }
        let from = (byte(dark.r), byte(dark.g), byte(dark.b)), to = (byte(main.r), byte(main.g), byte(main.b))
        for y in 0..<p.height { for x in 0..<p.width {
            let q = p.at(x, y), alpha = Double(q[3]) / 255
            var tone = (Double(light(q)) - low) / (high - low)
            tone = min(1.06, max(-0.06, tone)) * alpha - (1 - alpha) * 0.06
            let spot = (across[x + y] + down[x - y + p.height]) * 0.25 + 0.5
            let share = min(1, max(0, (tone - spot) * 5 + 0.5))
            q[0] = UInt8(from.0 + (to.0 - from.0) * share)
            q[1] = UInt8(from.1 + (to.1 - from.1) * share)
            q[2] = UInt8(from.2 + (to.2 - from.2) * share)
            q[3] = 255
        } }
        return p.image
    }

    // MARK: The eyes

    /// From the brows to the nose, `ratio` as wide as high, with its lines
    /// drawn sharp again after it is enlarged.
    static func eyes(_ face: AUVPosterFace, ratio: CGFloat) -> CGImage? {
        kept("eyes/\(face.key)/\(face.isTurned)/\(Int(ratio * 20))") { [face.image().flatMap { eyes($0, isTurned: face.isTurned, ratio: ratio, others: face.all()) }].compactMap { $0 } }.first
    }

    nonisolated static func eyes(_ face: CGImage, isTurned: Bool, ratio: CGFloat, others: [CGImage] = []) -> CGImage? {
        let head = AUVPosterHead.agreed(face, others), wide = head.width * 0.84, high = wide / ratio
        let width = 1080, height = max(1, Int(CGFloat(width) / ratio))
        guard var drawn = AUVThemePixels(face.width, face.height, face)?.enlarged(CGRect(x: head.midX - wide / 2, y: head.minY + head.height * 0.52 - high / 2, width: wide, height: high), width, height) else { return nil }
        if isTurned, let image = drawn.image, let back = AUVThemePixels(width, height) {
            back.context.translateBy(x: CGFloat(width), y: 0); back.context.scaleBy(x: -1, y: 1)
            back.context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            drawn = back
        }
        // Enlarged this far its pixels show. Smoothed, and then its light parted
        // into flat steps with clean borders, it is a print again.
        guard let wide = drawn.image?.resized(width / 28, height / 28).flatMap({ AUVThemePixels(width, height, $0) }) else { return drawn.image }
        let steps = 9.0
        for y in 0..<height { for x in 0..<width {
            let q = drawn.at(x, y), around = wide.at(x, y)
            guard q[3] > 0 else { continue }
            func light(_ q: UnsafeMutablePointer<UInt8>) -> Double { Double(Int(q[0]) * 54 + Int(q[1]) * 183 + Int(q[2]) * 19) / 65_280 }
            let l = light(q), sharp = min(1, max(0, l + (l - light(around)) * 0.55)) * steps, whole = sharp.rounded(.down), rest = sharp - whole
            let new = (whole + min(1, max(0, (rest - 0.5) * 5 + 0.5))) / steps, change = new / max(0.02, l)
            for c in 0..<3 { q[c] = UInt8(max(0, min(Double(q[3]), Double(q[c]) * change))) }
        } }
        return drawn.image
    }

    // MARK: Figures as shapes

    /// The outline of the figures, its corner at zero: a typeface's own line
    /// height would leave gaps no poster has.
    static func letters(_ text: String, _ theme: AUVTheme) -> CGPath {
        let key = "\(theme.figureFont)/\(theme.figureFamily)/\(text)"
        if let known = letters[key] { return known }
        let size: CGFloat = 200, font: NSFont = switch theme.figureFont {
        case .system: .systemFont(ofSize: size, weight: .black, width: .compressed)
        case .heavy: .systemFont(ofSize: size, weight: .black)
        case .serif: designed(.serif, size, .bold)
        case .round: designed(.rounded, size, .heavy)
        case .own: AUVThemePage.installed(theme.figureFamily, size) ?? .systemFont(ofSize: size, weight: .black, width: .compressed)
        }
        return outline(key, text, font as CTFont, kern: theme.figureFont == .system ? -2.5 : 0)
    }

    static func outline(_ key: String, _ text: String, _ font: CTFont, kern: CGFloat) -> CGPath {
        if let known = letters[key] { return known }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font, .kern: kern]))
        let whole = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            // A sign the typeface lacks comes from another one.
            let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                if let path = CTFontCreatePathForGlyph(used, glyph, nil) { whole.addPath(path, transform: CGAffineTransform(translationX: place.x, y: place.y)) }
            }
        }
        let box = whole.boundingBoxOfPath
        var place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -box.minX, ty: box.maxY)
        let made = whole.isEmpty ? CGPath(rect: CGRect(x: 0, y: 0, width: 1, height: 1), transform: nil) : whole.copy(using: &place) ?? whole
        if letters.count > 60 { letters = [:] }
        letters[key] = made
        return made
    }

    private static func designed(_ design: NSFontDescriptor.SystemDesign, _ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let plain = NSFont.systemFont(ofSize: size, weight: weight)
        #if os(macOS)
        return plain.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
        #else
        return plain.fontDescriptor.withDesign(design).map { NSFont(descriptor: $0, size: size) } ?? plain
        #endif
    }
}

// MARK: - Shapes

/// Everything on one side of a slanted line, whose two ends are in parts of
/// the page.
struct AUVPosterCut: Shape {
    enum Side { case below, left, right }
    var a, b: CGFloat
    let side: Side
    init(_ side: Side, _ a: CGFloat, _ b: CGFloat) { (self.side, self.a, self.b) = (side, a, b) }

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(a, b) }
        set { (a, b) = (newValue.first, newValue.second) }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        return Path { path in
            switch side {
            case .below: path.addLines([CGPoint(x: 0, y: a * h), CGPoint(x: w, y: b * h), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)])
            case .left: path.addLines([.zero, CGPoint(x: a * w, y: 0), CGPoint(x: b * w, y: h), CGPoint(x: 0, y: h)])
            case .right: path.addLines([CGPoint(x: a * w, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: b * w, y: h)])
            }
            path.closeSubpath()
        }
    }
}

/// Four corners, in parts of the page.
struct AUVPosterPanel: Shape {
    let corners: [CGPoint]
    init(_ corners: (CGFloat, CGFloat)...) { self.corners = corners.map { CGPoint(x: $0.0, y: $0.1) } }
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(corners.map { CGPoint(x: $0.x * rect.width, y: $0.y * rect.height) })
            path.closeSubpath()
        }
    }
}

/// Lines from one point, as a comic draws speed.
struct AUVPosterRays: Shape {
    let x, y: CGFloat
    nonisolated func path(in rect: CGRect) -> Path {
        let at = CGPoint(x: rect.width * x, y: rect.height * y), far = rect.width + rect.height, count = 82
        return Path { path in
            for ray in 0..<count {
                let turn = Double(ray) / Double(count) * 2 * .pi, half = .pi / Double(count * 2)
                path.move(to: at)
                path.addLine(to: CGPoint(x: at.x + far * cos(turn - half), y: at.y + far * sin(turn - half)))
                path.addLine(to: CGPoint(x: at.x + far * cos(turn + half), y: at.y + far * sin(turn + half)))
                path.closeSubpath()
            }
        }
    }
}

/// An outline, stretched to its place.
struct AUVPosterLetters: Shape {
    let outline: Path
    nonisolated func path(in rect: CGRect) -> Path {
        let box = outline.boundingRect
        return outline.applying(CGAffineTransform(scaleX: rect.width / max(1, box.width), y: rect.height / max(1, box.height)))
    }
}

extension AUVPosterFace {
    /// The picture its colours are taken from: as much of the character as there is.
    static func toned(_ info: AUVThemeShelf.Info) -> AUVThemeShelf.Part? { info.body().map { .body($0) } ?? info.pose(0).map { .pose($0) } }
}

/// Where a head is, closely enough to enlarge it. Hands and shoulders have as
/// much skin as a face, but no eyes and no fringe within it.
enum AUVPosterHead {
    /// The upper part of a whole figure: heads are drawn to much the same
    /// share of it.
    static let ofFigure = 0.135, upper = 0.4

    /// A square with the eyes a little below its middle. `isFace` for a
    /// picture that shows little else.
    /// `known` is the same character's face alone, in its expressions: they
    /// are looked for, which no hand or sleeve can be taken for.
    static func find(_ image: CGImage, isFace: Bool, known: [CGImage] = []) -> CGRect {
        if !isFace, let hit = known.compactMap({ match($0, agreed($0, known), in: image) }).max(by: { $0.score < $1.score }) { return hit.box }
        let longest = CGFloat(max(image.width, image.height)), k = max(1, longest / 200)
        let small = image.resized(Int((CGFloat(image.width) / k).rounded()), Int((CGFloat(image.height) / k).rounded())) ?? image
        let found = AUVThemePixels(small.width, small.height, small).flatMap { face($0, isFace: isFace) }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let side: CGFloat, middle: CGPoint
        if isFace {
            // Faces are cut alike, from the hair to the shoulders.
            side = min(w, h) * 0.62
            middle = found.map { CGPoint(x: $0.middle.x * k, y: $0.middle.y * k) } ?? CGPoint(x: w * 0.55, y: h * 0.56)
        } else {
            side = h / upper * ofFigure
            middle = found.map { CGPoint(x: $0.middle.x * k, y: $0.middle.y * k) } ?? { let old = AUVThemeFace.head(image); return CGPoint(x: old.midX, y: old.midY) }()
        }
        return CGRect(x: middle.x - side / 2, y: middle.y - side * 0.55, width: side, height: side)
    }

    /// The head in a picture of a face, held against the same character's
    /// other faces: they are cut alike, so one that is far off was mistaken.
    static func agreed(_ face: CGImage, _ others: [CGImage]) -> CGRect {
        let own = find(face, isFace: true)
        guard others.count > 2 else { return own }
        func place(_ image: CGImage, _ head: CGRect) -> CGPoint { CGPoint(x: head.midX / CGFloat(image.width), y: head.midY / CGFloat(image.height)) }
        let places = others.map { place($0, find($0, isFace: true)) }, at = place(face, own)
        func middle(_ list: [CGFloat]) -> CGFloat { let list = list.sorted(); return (list[(list.count - 1) / 2] + list[list.count / 2]) / 2 }
        let usual = CGPoint(x: middle(places.map(\.x)), y: middle(places.map(\.y)))
        guard hypot(at.x - usual.x, at.y - usual.y) > 0.07 else { return own }
        return own.offsetBy(dx: (usual.x - at.x) * CGFloat(face.width), dy: (usual.y - at.y) * CGFloat(face.height))
    }

    /// The place in `image` most like the face, at a few sizes: by how light
    /// and colour change across it, not by how light it is.
    static func match(_ known: CGImage, _ head: CGRect, in image: CGImage) -> (score: Float, box: CGRect)? {
        let n = 14
        guard let crop = known.cropping(to: head.insetBy(dx: head.width * 0.08, dy: head.height * 0.08)), let face = AUVThemePixels(n, n, crop) else { return nil }
        func tones(_ p: AUVThemePixels) -> [Float] {
            var out = [Float](repeating: 0, count: p.width * p.height * 3)
            // Clear ground counts as a middle grey.
            for y in 0..<p.height { for x in 0..<p.width { let q = p.at(x, y), rest = Float(255 - q[3]) * 0.45; for c in 0..<3 { out[(y * p.width + x) * 3 + c] = Float(q[c]) + rest } } }
            return out
        }
        var wanted = tones(face)
        let mean = wanted.reduce(0, +) / Float(wanted.count)
        wanted = wanted.map { $0 - mean }
        let size = wanted.reduce(0) { $0 + $1 * $1 }.squareRoot(), usual = CGFloat(image.height) / upper * ofFigure * 0.84
        var best: (score: Float, box: CGRect) = (0, .zero)
        for scale in [0.74, 0.86, 1, 1.16, 1.34] as [CGFloat] {
            let k = CGFloat(n) / (usual * scale)
            guard let small = image.resized(Int(CGFloat(image.width) * k), Int(CGFloat(image.height) * k)), small.width > n, small.height > n,
                  let p = AUVThemePixels(small.width, small.height, small) else { continue }
            let field = tones(p)
            for y in 0...(p.height - n) { for x in 0...(p.width - n) {
                var sum: Float = 0, squares: Float = 0, both: Float = 0
                for row in 0..<n {
                    let from = ((y + row) * p.width + x) * 3, at = row * n * 3
                    for i in 0..<n * 3 { let v = field[from + i]; sum += v; squares += v * v; both += v * wanted[at + i] }
                }
                let spread = (squares - sum * sum / Float(wanted.count)).squareRoot()
                guard spread > 1 else { continue }
                // A hand held out may look like it, but is lower.
                let low = max(0, (Float(y) + Float(n) / 2) / Float(p.height) - 0.36)
                let score = both / spread / max(1, size) * (1 - 0.9 * low)
                if score > best.score { best = (score, CGRect(x: CGFloat(x) / k, y: CGFloat(y) / k, width: CGFloat(n) / k, height: CGFloat(n) / k)) }
            } }
        }
        guard best.score > 0.42 else { return nil }
        return (best.score, best.box.insetBy(dx: -best.box.width * 0.095, dy: -best.box.height * 0.095))
    }

    private static func isSkin(_ q: UnsafeMutablePointer<UInt8>) -> Bool {
        guard q[3] > 235, q[0] > 214, q[0] >= q[1], q[1] >= 170, Int(q[0]) - Int(q[2]) >= 6 else { return false }
        let lab = AUVThemeColor(Double(q[0]) / 255, Double(q[1]) / 255, Double(q[2]) / 255).lab, c = hypot(lab.a, lab.b), turn = atan2(lab.b, lab.a)
        return lab.l > 0.84 && (0.012...0.078).contains(c) && (0.15...1.16).contains(turn)
    }

    /// The line of the eyes: where the most dark lies between skin.
    private static func lashes(_ p: AUVThemePixels, _ skin: [Bool], _ across: ClosedRange<Int>, _ down: ClosedRange<Int>) -> CGPoint? {
        let w = p.width, h = p.height
        var rows = [Double](repeating: 0, count: h), field = [Double](repeating: 0, count: w * h)
        for y in down {
            var l = -1, r = -1
            for x in across where skin[y * w + x] { if l < 0 { l = x }; r = x }
            guard r - l > 2 else { continue }
            let off = Double(y) / Double(h) - 0.56, near = exp(-off * off * 200)
            for x in l...r where !skin[y * w + x] {
                let q = p.at(x, y), dark = 150 - (Int(q[0]) * 54 + Int(q[1]) * 183 + Int(q[2]) * 19) / 256
                guard q[3] > 235, dark > 0 else { continue }
                rows[y] += Double(dark) * near; field[y * w + x] = Double(dark)
            }
        }
        let reach = max(2, h / 24)
        func window(_ y: Int) -> ClosedRange<Int> { max(0, y - reach)...min(h - 1, y + reach) }
        func near(_ y: Int) -> Double { rows[window(y)].reduce(0, +) }
        guard let y = rows.indices.max(by: { near($0) < near($1) }), near(y) > 0 else { return nil }
        // Half way from the outer end of one eye to that of the other: the
        // nearer one is larger, so their mean would lean to it.
        let columns = across.map { x in window(y).reduce(0) { $0 + field[$1 * w + x] } }, all = columns.reduce(0, +)
        func end(_ share: Double) -> Double {
            var sum = 0.0
            for (at, value) in columns.enumerated() { sum += value; if sum >= all * share { return Double(across.lowerBound + at) } }
            return Double(across.upperBound)
        }
        return CGPoint(x: (end(0.06) + end(0.94)) / 2, y: Double(y) + Double(h) * 0.03)
    }

    private static func face(_ p: AUVThemePixels, isFace: Bool) -> (middle: CGPoint, score: Double)? {
        let w = p.width, h = p.height
        var open = [Bool](repeating: false, count: w * h)
        for y in 0..<h { for x in 0..<w { open[y * w + x] = isSkin(p.at(x, y)) } }
        let skin = open
        struct Patch { var count = 0, sumX = 0, sumY = 0, l = Int.max, r = 0, t = Int.max, b = 0 }
        var patches: [Patch] = []
        for start in open.indices where open[start] {
            var stack = [start], patch = Patch()
            open[start] = false
            while let i = stack.popLast() {
                let x = i % w, y = i / w
                patch.count += 1; patch.sumX += x; patch.sumY += y
                patch.l = min(patch.l, x); patch.r = max(patch.r, x); patch.t = min(patch.t, y); patch.b = max(patch.b, y)
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where (0..<w).contains(x + dx) && (0..<h).contains(y + dy) {
                    let j = (y + dy) * w + x + dx
                    if open[j] { open[j] = false; stack.append(j) }
                }
            }
            if patch.count >= 12 { patches.append(patch) }
        }
        var best: (middle: CGPoint, score: Double)?
        for patch in patches {
            let across = patch.r - patch.l + 1, down = patch.b - patch.t + 1
            guard across > 4, down > 4 else { continue }
            // Eyes and strands: dark or strong colour with skin on both sides.
            var inside = 0, sumX = 0.0, sumY = 0.0
            for y in patch.t...patch.b {
                var l = -1, r = -1
                for x in patch.l...patch.r where skin[y * w + x] { if l < 0 { l = x }; r = x }
                guard r - l > 2 else { continue }
                for x in l...r where !skin[y * w + x] {
                    let q = p.at(x, y), top = Int(max(q[0], q[1], q[2])), low = Int(min(q[0], q[1], q[2]))
                    guard q[3] > 235, top < 150 || top - low > 60 else { continue }
                    inside += 1; sumX += Double(x); sumY += Double(y)
                }
            }
            let height = 1 - Double(patch.t + patch.b) / 2 / Double(h)
            // Where the face is in a picture of one.
            let off = hypot(Double(patch.sumX) / Double(patch.count) / Double(w) - 0.57, Double(patch.sumY) / Double(patch.count) / Double(h) - 0.6)
            let near = isFace ? exp(-off * off * 90) : 1
            let score = near * Double(min(inside, patch.count)) * (0.35 + height) * min(1, Double(patch.count) / 60)
            guard score > best?.score ?? 0 else { continue }
            let eyes = CGPoint(x: sumX / Double(max(1, inside)), y: sumY / Double(max(1, inside)))
            if isFace, let row = lashes(p, skin, patch.l...patch.r, patch.t...patch.b) {
                best = (row, score)
                continue
            }
            let middle = CGPoint(x: Double(patch.sumX) / Double(patch.count), y: Double(patch.sumY) / Double(patch.count))
            best = (CGPoint(x: (middle.x + eyes.x) / 2, y: (middle.y + eyes.y) / 2), score)
        }
        return best
    }
}

extension AUVThemePixels {
    /// A part of the picture, much larger and without its pixels showing: Core
    /// Graphics leaves steps when it enlarges this far.
    func enlarged(_ part: CGRect, _ w: Int, _ h: Int) -> AUVThemePixels? {
        guard let out = AUVThemePixels(w, h) else { return nil }
        func weights(_ count: Int, _ from: CGFloat, _ span: CGFloat, _ most: Int) -> [(at: [Int], share: [Float])] {
            (0..<count).map { i in
                let x = from + (CGFloat(i) + 0.5) / CGFloat(count) * span - 0.5, base = x.rounded(.down), t = Float(x - base)
                // A cubic between a soft and a sharp one.
                func side(_ d: Float) -> Float {
                    let d = abs(d), b: Float = 0.55, c: Float = 0.22
                    if d < 1 { return ((12 - 9 * b - 6 * c) * d * d * d + (-18 + 12 * b + 6 * c) * d * d + (6 - 2 * b)) / 6 }
                    return d < 2 ? ((-b - 6 * c) * d * d * d + (6 * b + 30 * c) * d * d + (-12 * b - 48 * c) * d + (8 * b + 24 * c)) / 6 : 0
                }
                return ((-1...2).map { min(most - 1, max(0, Int(base) + $0)) }, (-1...2).map { side(Float($0) - t) })
            }
        }
        let across = weights(w, part.minX, part.width, width), down = weights(h, part.minY, part.height, height)
        let first = max(0, Int(part.minY) - 3), last = min(height - 1, Int(part.maxY) + 3)
        guard last > first else { return nil }
        var rows = [Float](repeating: 0, count: (last - first + 1) * w * 4)
        for y in first...last { for x in 0..<w { let from = across[x]; for c in 0..<4 {
            var sum: Float = 0
            for k in 0..<4 { sum += Float(at(from.at[k], y)[c]) * from.share[k] }
            rows[((y - first) * w + x) * 4 + c] = sum
        } } }
        for y in 0..<h { let from = down[y]; for x in 0..<w { let q = out.at(x, y); for c in 0..<4 {
            var sum: Float = 0
            for k in 0..<4 { sum += rows[((min(last, max(first, from.at[k])) - first) * w + x) * 4 + c] * from.share[k] }
            q[c] = UInt8(max(0, min(255, sum.rounded())))
        } } }
        return out
    }
}
