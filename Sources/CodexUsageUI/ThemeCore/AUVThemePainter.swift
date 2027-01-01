#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import CoreText

/// What one card has to say, and how large.
struct AUVThemeScene: Hashable {
    enum Kind: Hashable { case card, capsule }
    /// Something wrong with the connection must show in every theme.
    enum Trouble: Hashable { case none, off, waiting, failed }

    var kind = Kind.card
    var theme: AUVTheme
    var size: CGSize
    var scale: CGFloat = 2
    var isDark = false
    var providerID = ""
    var showsLogo = true
    var showsLevel = true
    var trouble = Trouble.none

    var title: String?
    var value = ""
    var unit = ""
    /// 5H's reset, or what stands in its place.
    var reset = ""
    /// A time has a mark before it; "No limit" has none.
    var resetIsTime = true
    /// 7D's, on the band below.
    var secondReset = ""
    var week: String?

    /// Shares, 0 to 1; nil has no level.
    var share: Double?
    var weekShare: Double?
    var tier = UsageGaugeTier.plenty
    var weekTier = UsageGaugeTier.plenty
    /// One window only: no band of its own for a second.
    var isSingle = false
    /// Plenty, half, nearly out, filled up, nothing left; and which of its two pictures.
    var pose = 0
    var version = 0
    var isDown: Bool { pose == 2 || pose == 4 }
    /// The two calm states take turns, and the figure stays put meanwhile.
    var turns = false
    /// 1 while the level rushes, and how long it has.
    var heat = 0.0
    var seconds = 0.0
}

/// Draws a themed card. All layers of a pixel theme share one grid, whose
/// cells are whole pixels of the screen, so nothing in it can differ in
/// density. Small text and company logos stay sharp.
@MainActor
final class AUVThemePainter {
    enum Part: CaseIterable { case back, level, front }

    /// The moving end of the level, in points, for while the panel is dragged.
    struct End { var start, front, height, radius: CGFloat; var color: AUVThemeColor }

    private let s: AUVThemeScene
    private let t: AUVTheme
    private let art: AUVThemeShelf.Info?
    private let shelf: AUVThemeShelf?
    private let palette: AUVThemePalette
    /// Screen pixels to one unit; a card is 60 units high, a capsule 30.
    private let k: CGFloat
    private let w, h: CGFloat
    /// One cell in screen pixels and in units; 0 without a grid.
    private let cell: Int
    private let g: CGFloat
    private let full: AUVThemePixels
    private var parts: [Part: AUVThemePixels] = [:]
    private(set) var end: End?
    /// The character is kept out of the layers, for the system to move.
    private var isApart = false
    private(set) var figure: AUVThemeFigure?

    private var isPixel: Bool { cell > 0 }

    init?(_ scene: AUVThemeScene, shelf: AUVThemeShelf?, info: AUVThemeShelf.Info?) {
        s = scene
        t = scene.theme
        self.shelf = shelf
        art = info
        palette = AUVThemePalette(theme: scene.theme, isDark: scene.isDark, hue: info?.hue)
        let width = Int((scene.size.width * scene.scale).rounded()), height = Int((scene.size.height * scene.scale).rounded())
        guard width > 8, height > 8, let pixels = AUVThemePixels(width, height) else { return nil }
        full = pixels
        h = scene.kind == .card ? 60 : 30
        k = CGFloat(height) / h
        w = CGFloat(width) / k
        cell = scene.theme.texture == .pixel ? max(1, Int((scene.theme.cell.side * k).rounded())) : 0
        g = cell > 0 ? CGFloat(cell) / k : 0
        Self.upright(pixels.context, k)
        AUVThemeRest.touched()
    }

    func paint() -> CGImage? {
        s.kind == .card ? card() : capsule()
        return full.image
    }

    /// The same in three, each on a clear ground, so that the level can move
    /// between the other two.
    func paintParts(apart: Bool = false) -> [Part: CGImage]? {
        isApart = apart
        for part in Part.allCases {
            guard let pixels = AUVThemePixels(full.width, full.height) else { return nil }
            Self.upright(pixels.context, k)
            parts[part] = pixels
        }
        _ = paint()
        return parts.compactMapValues { $0.image.map(AUVThemeOneCopy.image) }
    }

    /// The card as it is shown with a character that moves: what is behind
    /// it, and the words over it without the empty room between them.
    func paintLayers() -> AUVThemeLayers? {
        guard let parts = autoreleasepool(invoking: { paintSheets() }), let figure else { return nil }
        return AUVThemeLayers(back: parts.back, words: parts.words, figure: figure)
    }

    private func paintSheets() -> (back: CGImage, words: [AUVThemeLayers.Sheet])? {
        isApart = true
        guard let back = AUVThemePixels(full.width, full.height), let front = AUVThemePixels(full.width, full.height) else { return nil }
        for pixels in [back, front] { Self.upright(pixels.context, k) }
        (parts[.back], parts[.level], parts[.front]) = (back, back, front)
        _ = paint()
        parts = [:]
        guard let ground = back.image.map(AUVThemeOneCopy.image), let all = front.image else { return nil }
        let dot = s.size.width / CGFloat(full.width)
        // A small piece as well: it would keep the whole sheet otherwise.
        return (ground, front.filled().compactMap { area in
            all.cropping(to: area).map { .init(image: AUVThemeOneCopy.always($0), box: area.applying(CGAffineTransform(scaleX: dot, y: dot))) }
        })
    }

    /// Units from the top left corner.
    private static func upright(_ c: CGContext, _ k: CGFloat) {
        c.translateBy(x: 0, y: CGFloat(c.height))
        c.scaleBy(x: k, y: -k)
    }

    // MARK: Layers

    private func on(_ part: Part, _ draw: (CGContext) -> Void) {
        draw(full.context)
        if let pixels = parts[part] { draw(pixels.context) }
    }

    /// One layer: drawn on the grid, if there is one, then laid down.
    private func layer(_ part: Part, _ opacity: Double, _ draw: (CGContext) -> Void) {
        guard opacity > 0 else { return }
        guard isPixel else {
            return on(part) { c in
                c.saveGState()
                c.setAlpha(opacity)
                c.beginTransparencyLayer(auxiliaryInfo: nil)
                draw(c)
                c.endTransparencyLayer()
                c.restoreGState()
            }
        }
        let across = (full.width + cell - 1) / cell, down = (full.height + cell - 1) / cell
        guard let grid = AUVThemePixels(across, down) else { return }
        Self.upright(grid.context, 1 / g)
        draw(grid.context)
        grid.forEach { $0.a = $0.a > 118 ? 255 : 0 }
        guard let image = grid.image else { return }
        on(part) { c in
            c.saveGState()
            c.setAlpha(opacity)
            c.interpolationQuality = .none
            Self.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(across) * g, height: CGFloat(down) * g), c)
            c.restoreGState()
        }
    }

    /// Core Graphics draws pictures upside down on an upright ground.
    private static func draw(_ image: CGImage, in rect: CGRect, _ c: CGContext) {
        c.saveGState()
        c.translateBy(x: rect.minX, y: rect.maxY)
        c.scaleBy(x: 1, y: -1)
        c.draw(image, in: CGRect(origin: .zero, size: rect.size))
        c.restoreGState()
    }

    private func round(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        let r = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect.standardized, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    private var whole: CGRect { CGRect(x: 0, y: 0, width: w, height: h) }
    private func clip(_ c: CGContext, _ radius: CGFloat) {
        c.addPath(round(whole, radius))
        c.clip()
    }

    /// A face as its person set it in the circle.
    private func picture(_ part: AUVThemeShelf.Part) -> CGImage? {
        guard let image = shelf?.image(t.art, part), case .face = part, let place = t.placed[part.file] else { return shelf?.image(t.art, part) }
        return AUVThemeFace.framed(image, AUVThemeFace.outer(image), place) ?? image
    }

    /// A picture no larger than it is drawn, and kept: while the level moves
    /// the card is drawn sixty times a second.
    private func ready(_ part: AUVThemeShelf.Part, width: CGFloat, height: CGFloat, crop: (CGImage) -> CGRect? = { _ in nil }) -> CGImage? {
        let key = ReadyKey(art: t.art, place: t.placed[part.file], part: part, width: Int((width * k).rounded(.up)), height: Int((height * k).rounded(.up)))
        Self.readiesUsed = CACurrentMediaTime()
        if let kept = Self.readies[key] { return kept }
        guard var image = picture(part) else { return nil }
        image = crop(image).flatMap(image.cropping) ?? image
        let share = max(CGFloat(key.width) / CGFloat(image.width), CGFloat(key.height) / CGFloat(image.height))
        if share < 1, let small = AUVThemePixels(Int((CGFloat(image.width) * share).rounded(.up)), Int((CGFloat(image.height) * share).rounded(.up)), image)?.image { image = small }
        if Self.readies.count >= 12 { Self.readies = [:] }
        Self.readies[key] = image
        return image
    }

    private struct ReadyKey: Hashable { let art: String; var place: AUVTheme.Place?; let part: AUVThemeShelf.Part; let width, height: Int }
    private static var readies: [ReadyKey: CGImage] = [:], readiesUsed = 0.0

    private func cover(_ c: CGContext, _ image: CGImage) {
        let share = max(w / CGFloat(image.width), h / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * share, height: CGFloat(image.height) * share)
        c.interpolationQuality = .high
        Self.draw(image, in: CGRect(x: (w - size.width) / 2, y: (h - size.height) / 2, width: size.width, height: size.height), c)
    }

    // MARK: The level

    private func steps(_ y: CGFloat) -> CGFloat {
        let heights: [CGFloat] = [1, 0, 2, 0, -2, 1, -1, 2, -1, 0, 1, -2]
        let i = Int((y / (unit * 3)).rounded(.down)) + Int(phase * 9)
        return heights[((i % 12) + 12) % 12] * unit * 1.5
    }
    private var unit: CGFloat { isPixel ? g : 1.5 }
    private var phase: Double { s.heat > 0.01 ? s.seconds : 0 }

    private func bend(_ y: CGFloat) -> CGFloat {
        let v = Double(y), p = phase
        func tooth(_ period: Double) -> Double {
            let x = (v + p * 22).truncatingRemainder(dividingBy: period)
            return (x < 0 ? x + period : x) / period * 2 - 1
        }
        switch t.edge {
        case .wave: return CGFloat(2.8 * sin(v * 0.31 + p * 9) + sin(v * 0.7 - p * 13))
        case .cloud: let u = tooth(14); return CGFloat(6 * max(0, 1 - u * u).squareRoot() - 4.7)
        case .saw: return CGFloat(6 * (1 - abs(tooth(8))) - 3)
        case .pixel: return steps(y)
        case .round, .flat, .soft: return 0
        }
    }

    private func levelPath(from a: CGFloat, to f: CGFloat, height: CGFloat, radius: CGFloat, bottomRadius: CGFloat = 0) -> CGPath {
        let path = CGMutablePath(), heat = CGFloat(s.heat)
        path.move(to: CGPoint(x: a, y: 0))
        if f >= w - 0.5 {
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: w, y: height))
        } else if t.edge == .round || t.edge == .flat || t.edge == .soft {
            if heat > 0.01 {
                for y in stride(from: CGFloat(0), through: height, by: 1) {
                    let sway = sin(Double(y) * 0.13 + s.seconds * 9) + 0.4 * sin(Double(y) * 0.27 - s.seconds * 13)
                    path.addLine(to: CGPoint(x: max(a, f + heat * 6 * CGFloat(sway)), y: y))
                }
            } else {
                let q = t.edge == .round ? max(0, min(radius, f - a, height / 2)) : 0
                let low = t.edge == .round ? max(0, min(bottomRadius, f - a, height / 2)) : 0
                path.addLine(to: CGPoint(x: f - q, y: 0))
                path.addQuadCurve(to: CGPoint(x: f, y: q), control: CGPoint(x: f, y: 0))
                path.addLine(to: CGPoint(x: f, y: height - low))
                path.addQuadCurve(to: CGPoint(x: f - low, y: height), control: CGPoint(x: f, y: height))
            }
        } else {
            for y in stride(from: CGFloat(0), through: height, by: 0.5) {
                path.addLine(to: CGPoint(x: max(a, f + bend(y) * min(1, (f - a) / 10)), y: y))
            }
        }
        path.addLine(to: CGPoint(x: a, y: height))
        path.closeSubpath()
        return path
    }

    private func paintLevel(from a: CGFloat, to front: CGFloat, height: CGFloat, corner: CGFloat, inner: CGFloat, bottomRadius: CGFloat) {
        let photo = t.fill == .picture ? ready(.photo, width: w, height: h) : nil
        let color = palette.level(s.tier), isFull = front >= w - 0.5
        if photo == nil, t.edge != .soft, !isPixel, !isFull {
            end = End(start: a / unitsPerPoint, front: front / unitsPerPoint, height: height / unitsPerPoint,
                      radius: (t.edge == .round ? min(corner, front - a) : 0) / unitsPerPoint, color: color)
        }
        layer(.level, t.fillOpacity / 100) { c in
            clip(c, corner)
            if inner > 0 {
                // The turn of the L.
                let p = CGMutablePath()
                p.move(to: CGPoint(x: a, y: 0))
                p.addLine(to: CGPoint(x: w, y: 0))
                p.addLine(to: CGPoint(x: w, y: height))
                p.addLine(to: CGPoint(x: a + inner, y: height))
                p.addQuadCurve(to: CGPoint(x: a, y: height - inner), control: CGPoint(x: a, y: height))
                p.closeSubpath()
                c.addPath(p)
                c.clip()
            }
            @MainActor func fill(_ c: CGContext) {
                if let photo { cover(c, photo) } else {
                    c.setFillColor(color.cg())
                    c.fill(whole)
                }
            }
            c.saveGState()
            if t.edge == .soft, !isFull {
                let reach: CGFloat = isPixel ? 8 : 14
                if isPixel {
                    // Scattered cells in place of a gradient.
                    let order: [[Double]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
                    for row in 0...Int(height / g) {
                        for column in Int(a / g)...Int(w / g) {
                            let x = CGFloat(column) * g, share = Double((front + reach - x) / (2 * reach))
                            guard share > order[row % 4][column % 4] / 16 + 0.03 else { continue }
                            c.addRect(CGRect(x: x, y: CGFloat(row) * g, width: g, height: g))
                        }
                    }
                    if !c.isPathEmpty { c.clip(); fill(c) }
                } else {
                    c.clip(to: CGRect(x: a, y: 0, width: w - a, height: height))
                    c.beginTransparencyLayer(auxiliaryInfo: nil)
                    fill(c)
                    c.setBlendMode(.destinationIn)
                    let sway = CGFloat(s.heat * 4 * sin(s.seconds * 9))
                    if let fade = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 1]) {
                        c.drawLinearGradient(fade, start: CGPoint(x: front - reach + sway, y: 0), end: CGPoint(x: front + reach + sway, y: 0),
                                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    }
                    c.endTransparencyLayer()
                }
            } else {
                c.addPath(levelPath(from: a, to: front, height: height, radius: corner, bottomRadius: bottomRadius))
                c.clip()
                fill(c)
            }
            c.restoreGState()
        }
    }

    private var unitsPerPoint: CGFloat { s.scale / k }

    private func paintGround(_ corner: CGFloat) {
        let photo = t.fill == .picture ? ready(.photo, width: w, height: h) : nil
        layer(.back, t.groundOpacity / 100) { c in
            clip(c, corner)
            c.setFillColor(palette.ground.cg())
            c.fill(whole)
            // Where the level is a picture, its pale shadow goes on.
            if let photo {
                c.saveGState()
                c.setAlpha(0.2)
                c.setBlendMode(.luminosity)
                cover(c, photo)
                c.restoreGState()
            }
        }
    }

    // MARK: The character

    private struct Sprite { let image: CGImage; let width, height: CGFloat }
    private struct SpriteKey: Hashable { let art: String; var place: AUVTheme.Place?; let part: AUVThemeShelf.Part; let height, cell: Int; let crop: Double; let sticker, tired, isHead: Bool }
    private final class Kept {
        private let loan: AUVThemeLoan, sizes: [CGSize]
        init(_ sprites: [Sprite]) { (loan, sizes) = (AUVThemeLoan(sprites.map(\.image)), sprites.map { CGSize(width: $0.width, height: $0.height) }) }
        var sprites: [Sprite]? { loan.images.map { zip($0, sizes).map { Sprite(image: $0, width: $1.width, height: $1.height) } } }
        var bytes: Int { loan.isHeld ? loan.bytes : 0 }
        var isThere: Bool { loan.isThere }
        func letGo(unused seconds: Double) { loan.letGo(unused: seconds) }
    }
    private static var sprites: [SpriteKey: Kept] = [:]
    private static var order: [SpriteKey] = []

    /// Pictures made ready for a size, so that the large ones need not stay.
    static func forgetSprites() { sprites = [:]; order = []; readies = [:] }
    static func letGoSprites(unused seconds: Double) {
        for kept in sprites.values { kept.letGo(unused: seconds) }
        sprites = sprites.filter { $0.value.isThere }
        order.removeAll { sprites[$0] == nil }
        if CACurrentMediaTime() - readiesUsed >= seconds { readies = [:] }
    }
    static var spriteBytes: Int { sprites.values.reduce(0) { $0 + $1.bytes } }

    /// One pose at this height, or all its moments; `isHead` takes the head
    /// and shoulders alone.
    private func sprites(_ part: AUVThemeShelf.Part, height: CGFloat, tired: Bool, crop: Double, isHead: Bool = false) -> [Sprite] {
        let cells = isPixel ? Int((height / g).rounded()) : Int((height * k).rounded())
        let key = SpriteKey(art: t.art, place: t.placed[part.file], part: part, height: cells, cell: cell, crop: crop, sticker: t.sticker, tired: tired, isHead: isHead)
        if let kept = Self.sprites[key]?.sprites { return kept }
        guard cells > 6 else { return [] }
        let name = "sprite/\(key)/\(isApart)"
        if let known = AUVThemeStash.load(name) {
            return keep(known.images.map { Sprite(image: $0, width: CGFloat($0.width) * perCell, height: CGFloat($0.height) * perCell) }, key)
        }
        guard let whole = picture(part) else { return [] }
        var frames = [whole]
        if case let .strip(pose) = part {
            guard let strip = art?.strip(pose) else { return [] }
            let moments = AUVThemeStrip(image: whole, count: strip.count, pace: strip.pace)
            frames = (0..<strip.count).compactMap(moments.frame)
        }
        guard let first = frames.first else { return [] }
        let area = isHead ? Self.head(first, crop) : { shown in
            CGRect(x: 0, y: Self.start(first, shown), width: first.width, height: shown)
        }(max(1, Int(CGFloat(first.height) * crop / 100)))
        let made = frames.compactMap { sprite($0, area, cells, tired) }
        AUVThemeStash.save(name, made.map(\.image))
        return keep(made, key)
    }

    private var perCell: CGFloat { isPixel ? g : 1 / k }

    private func keep(_ made: [Sprite], _ key: SpriteKey) -> [Sprite] {
        if Self.sprites.updateValue(Kept(made), forKey: key) == nil { Self.order.append(key) }
        AUVThemeRest.touched()
        var bytes = Self.spriteBytes
        while Self.order.count > 64 || (bytes > 12_000_000 && Self.order.count > 12) {
            let old = Self.sprites.removeValue(forKey: Self.order.removeFirst())
            bytes -= old?.bytes ?? 0
        }
        return made
    }

    private func sprite(_ whole: CGImage, _ area: CGRect, _ cells: Int, _ tired: Bool) -> Sprite? {
        let rim = t.sticker ? (isPixel ? 1 : max(1, Int((1.1 * k).rounded()))) : 0
        let tall = cells - rim, wide = max(1, Int((area.width * CGFloat(tall) / area.height).rounded()))
        guard let cut = whole.cropping(to: area), let small = AUVThemePixels(wide, tall, cut) else { return nil }
        if tired || isPixel {
            small.forEach { p in
                if tired {
                    let grey = (p.r * 54 + p.g * 183 + p.b * 19) / 256
                    p.r = (grey * 65 + p.r * 35) * 92 / 10_000
                    p.g = (grey * 65 + p.g * 35) * 92 / 10_000
                    p.b = (grey * 65 + p.b * 35) * 92 / 10_000
                }
                if isPixel {
                    p.r = (p.r + 8) / 17 * 17
                    p.g = (p.g + 8) / 17 * 17
                    p.b = (p.b + 8) / 17 * 17
                    p.a = p.a > 118 ? 255 : 0
                }
            }
        }
        guard var image = small.image else { return nil }
        if rim > 0, let edged = Self.sticker(image, rim) { image = edged }
        // Only those the system moves are shown by themselves.
        if isApart { image = AUVThemeOneCopy.image(image) }
        return Sprite(image: image, width: CGFloat(image.width) * perCell, height: CGFloat(image.height) * perCell)
    }

    /// Head and shoulders: a square from the top of the figure, about its middle there.
    nonisolated static func head(_ image: CGImage, _ crop: Double) -> CGRect {
        guard let small = AUVThemePixels(48, 48, image) else { return CGRect(x: 0, y: 0, width: image.width, height: image.height) }
        func isFilled(_ x: Int, _ y: Int) -> Bool { small.at(x, y)[3] > 60 }
        let top = (0..<48).first { y in (0..<48).contains { isFilled($0, y) } } ?? 0
        let w = Double(image.width), h = Double(image.height), from = Double(top) / 48 * h
        let side = min(w, max(24, min(h - from, h * crop / 100 * 0.66)))
        var sum = 0.0, seen = 0.0
        for y in top..<min(48, top + max(1, Int(side / h * 48))) { for x in 0..<48 where isFilled(x, y) { sum += Double(x) + 0.5; seen += 1 } }
        let middle = seen > 0 ? sum / seen / 48 * w : w / 2
        return CGRect(x: min(w - side, max(0, middle - side / 2)).rounded(), y: from.rounded(), width: side.rounded(.down), height: min(h - from, side).rounded(.down))
    }

    /// Puts the character down, or hands it over to be moved. Units.
    private func stand(_ sprites: [Sprite], _ part: AUVThemeShelf.Part, crop: Double, x: CGFloat, foot: CGFloat, corner: CGFloat, turned: Bool, tilt: CGFloat = 0, pace: Double = 1, isGrey: Bool = false) {
        guard let sprite = sprites.first else { return }
        func draw(_ c: CGContext) {
            c.saveGState()
            clip(c, corner)
            c.translateBy(x: x + sprite.width / 2, y: foot)
            if turned { c.scaleBy(x: -1, y: 1) }
            if !isPixel { c.rotate(by: tilt) }
            c.interpolationQuality = isPixel ? .none : .high
            Self.draw(sprite.image, in: CGRect(x: -sprite.width / 2, y: -sprite.height, width: sprite.width, height: sprite.height), c)
            c.restoreGState()
        }
        guard isApart else { return on(.front, draw) }
        // The words still have to know what lies behind them.
        draw(full.context)
        let u = unitsPerPoint
        figure = AUVThemeFigure(
            id: .init(art: t.art, part: part, width: sprite.image.width, height: sprite.image.height, cell: cell, count: sprites.count, extra: Int(crop) * 4 + (isGrey ? 2 : 0) + (t.sticker ? 1 : 0)),
            frames: sprites.map(\.image), box: CGRect(x: x / u, y: (foot - sprite.height) / u, width: sprite.width / u, height: sprite.height / u),
            floor: foot / u, isTurned: turned, cell: isPixel ? g / u : 0, pace: pace, isTired: s.tier == .low)
    }

    /// The pose with its moments, if it is to move and has any.
    private func moving(_ pose: Int) -> (part: AUVThemeShelf.Part, pace: Double) {
        if isApart, let strip = art?.strip(pose) { return (.strip(pose), strip.pace) }
        return (.pose(pose), 1)
    }

    /// Where the part that is shown starts. One lying down is lower than the
    /// others in the same frame: it is let up until its face is in sight, and
    /// still stays a little lower.
    static func start(_ image: CGImage, _ shown: Int) -> Int {
        guard shown < image.height, let small = AUVThemePixels(32, 64, image) else { return 0 }
        var empty = 0
        while empty < 64, !(0..<32).contains(where: { (x: Int) -> Bool in small.at(x, empty)[3] > 60 }) { empty += 1 }
        let lift = Double(empty) / 64 * Double(image.height) * 0.85
        return min(Int(lift), image.height - shown)
    }

    /// A white rim on the left, top and right; it stands on its lower end.
    private static func sticker(_ image: CGImage, _ rim: Int) -> CGImage? {
        guard let white = AUVThemePixels(image.width, image.height, image),
              let out = AUVThemePixels(image.width + rim * 2, image.height + rim) else { return nil }
        white.context.setBlendMode(.sourceIn)
        white.context.setFillColor(CGColor(gray: 1, alpha: 1))
        white.context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let shape = white.image else { return nil }
        out.context.interpolationQuality = .none
        for i in 0..<24 {
            let turn = Double(i) * .pi / 12
            out.context.draw(shape, in: CGRect(x: rim + Int((Double(rim) * cos(turn)).rounded()), y: Int((Double(rim) * sin(turn)).rounded()),
                                               width: image.width, height: image.height))
        }
        out.context.draw(image, in: CGRect(x: rim, y: 0, width: image.width, height: image.height))
        return out.image
    }

    // MARK: Text

    private struct Ink {
        enum Help { case none, glow(AUVThemeColor, Double), outline }
        var color: AUVThemeColor
        var help: Help
    }

    /// Black or white, whichever the ground there carries; a soft light
    /// behind it where neither does, and an outline where one can see
    /// through the card.
    private func ink(at rect: CGRect, only: AUVThemeColor? = nil) -> Ink {
        if t.legibility == .outline { return Ink(color: only ?? palette.ink, help: .outline) }
        let x0 = min(full.width - 1, max(0, Int(rect.minX * k))), y0 = min(full.height - 1, max(0, Int(rect.minY * k)))
        let x1 = min(full.width, max(x0 + 1, Int(rect.maxX * k))), y1 = min(full.height, max(y0 + 1, Int(rect.maxY * k)))
        var seen: [Double] = [], colors: [AUVThemeColor] = [], thin = 0, count = 0
        for y in stride(from: y0, to: y1, by: 2) {
            for x in stride(from: x0, to: x1, by: 2) {
                let p = full.at(x, y)
                count += 1
                guard p[3] >= 150 else { thin += 1; continue }
                let a = Double(p[3])
                let color = AUVThemeColor(Double(p[0]) / a, Double(p[1]) / a, Double(p[2]) / a)
                colors.append(color)
                seen.append(color.luminance)
            }
        }
        if t.legibility == .plain {
            let light = seen.isEmpty ? (palette.isDark ? 0 : 1) : seen.reduce(0, +) / Double(seen.count)
            return Ink(color: only ?? (light > 0.3 ? AUVThemePalette.nearBlack : AUVThemePalette.nearWhite), help: .none)
        }
        if thin * 25 > count || seen.isEmpty {
            guard seen.count * 2 > count else { return Ink(color: only ?? palette.ink, help: .outline) }
            let light = seen.reduce(0, +) / Double(seen.count)
            return Ink(color: only ?? (light > 0.3 ? AUVThemePalette.nearBlack : AUVThemePalette.nearWhite), help: .outline)
        }
        var best: (ink: Ink, strength: Double)?
        for choice in only.map({ [$0] }) ?? [AUVThemePalette.nearBlack, AUVThemePalette.nearWhite] {
            let own = choice.luminance
            let glow = own < 0.2 ? AUVThemeColor(1, 1, 1) : AUVThemeColor(14 / 255, 15 / 255, 18 / 255)
            let sorted = colors.indices.sorted { AUVThemeColor.contrast(seen[$0], own) < AUVThemeColor.contrast(seen[$1], own) }
            let hardest = colors[sorted[Int(Double(sorted.count) * 0.04)]]
            var strength = 0.0
            while strength < 0.92, AUVThemeColor.contrast(hardest.mixed(with: glow, strength).luminance, own) < 4.6 { strength += 0.03 }
            if best == nil || strength < best!.strength - 0.02 {
                best = (Ink(color: choice, help: strength > 0.02 ? .glow(glow, strength) : .none), strength)
            }
        }
        return best!.ink
    }

    private func glow(_ ink: Ink, _ rect: CGRect) {
        guard case let .glow(color, strength) = ink.help else { return }
        on(.front) { c in
            c.saveGState()
            // Only its soft shadow is wanted, so the shape itself is off the card.
            c.setShadow(offset: CGSize(width: 4000, height: 0), blur: 6 * k, color: color.cg(min(1, strength * 1.15)))
            c.addPath(round(rect.insetBy(dx: -5, dy: -3).offsetBy(dx: -4000 / k, dy: 0), 7))
            c.setFillColor(color.cg())
            c.fillPath()
            c.restoreGState()
        }
    }

    private struct Line {
        let line: CTLine, width: CGFloat
    }

    private func line(_ text: String, _ font: NSFont, _ color: AUVThemeColor? = nil, outline: Bool = false) -> Line {
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if let color {
            attributes[.foregroundColor] = NSColor(cgColor: color.cg()) ?? .black
            if outline {
                attributes[.strokeColor] = NSColor(cgColor: color.luminance > 0.3 ? CGColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 0.82)
                                                    : CGColor(gray: 1, alpha: 0.9)) ?? .white
                attributes[.strokeWidth] = 2.4 / font.pointSize * 100
            }
        }
        let made = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        return Line(line: made, width: CGFloat(CTLineGetTypographicBounds(made, nil, nil, nil)))
    }

    private func fitted(_ text: String, _ font: NSFont, _ width: CGFloat) -> String {
        guard line(text, font).width > width else { return text }
        var short = text
        while short.count > 1, line(short + "…", font).width > width { short.removeLast() }
        return short + "…"
    }

    private func put(_ text: String, _ font: NSFont, _ x: CGFloat, _ y: CGFloat, _ ink: Ink) {
        var isOutlined = false
        if case .outline = ink.help { isOutlined = true }
        on(.front) { c in
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            c.setLineJoin(.round)
            if isOutlined {
                c.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(line(text, font, ink.color, outline: true).line, c)
            }
            c.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line(text, font, ink.color).line, c)
        }
    }

    /// Text over whatever lies there, seen to be readable.
    private func say(_ text: String, _ font: NSFont, _ x: CGFloat, _ y: CGFloat, right: Bool = false, only: AUVThemeColor? = nil) {
        guard !text.isEmpty else { return }
        let width = line(text, font).width, left = right ? x - width : x
        let box = CGRect(x: left, y: y - font.capHeight - 1, width: width, height: font.capHeight + 2)
        let ink = ink(at: box, only: only)
        glow(ink, box)
        put(text, font, left, y, ink)
    }

    private func small(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        // Never under ten points on screen, whatever the card's height.
        let size = max(size, 10 * unitsPerPoint)
        return switch t.textFont {
        case .system: .monospacedDigitSystemFont(ofSize: size, weight: weight)
        case .serif: Self.designed(.serif, size, weight)
        case .round: Self.designed(.rounded, size, weight)
        case .mono: Self.designed(.monospaced, size, weight)
        }
    }

    private func figureFont(_ size: CGFloat) -> NSFont {
        switch t.figureFont {
        case .system: .systemFont(ofSize: size, weight: .semibold, width: .condensed)
        case .heavy: .systemFont(ofSize: size, weight: .black)
        case .serif: Self.designed(.serif, size, .medium)
        case .round: Self.designed(.rounded, size, .bold)
        case .own: AUVThemePage.installed(t.figureFamily, size) ?? .systemFont(ofSize: size, weight: .semibold)
        }
    }

    /// The person's own colour for the card's words.
    private var wordInk: AUVThemeColor? { AUVThemeColor(hex: palette.inks.figure) }

    private static func designed(_ design: NSFontDescriptor.SystemDesign, _ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let plain = NSFont.systemFont(ofSize: size, weight: weight)
        return plain.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
    }

    /// Figures on the grid: each starts on one of its lines, so that every
    /// stroke is even.
    private func gridFont(_ size: CGFloat) -> NSFont { .systemFont(ofSize: max(10, (size / g).rounded()) * g, weight: .bold) }
    private func gridWidth(_ text: String, _ size: CGFloat) -> CGFloat { gridSteps(text, size).last! }
    private func gridSteps(_ text: String, _ size: CGFloat) -> [CGFloat] {
        let font = gridFont(size)
        var x: CGFloat = 0, out: [CGFloat] = [0]
        for letter in text {
            x += ((line(String(letter), font).width + 0.15 * g) / g).rounded() * g
            out.append(x)
        }
        return out
    }

    /// On a coarse grid a typeface falls apart, so figures are drawn by hand.
    private func drawnFigures(_ size: CGFloat) -> AUVPixelFigures? { .fitting(size * 0.72 / g) }

    private func figureWidth(_ text: String, _ size: CGFloat) -> CGFloat {
        guard isPixel else { return line(text, figureFont(size)).width }
        if let drawn = drawnFigures(size)?.layout(text) { return CGFloat(drawn.width) * g }
        return gridWidth(text, size)
    }

    private func putFigure(_ text: String, _ size: CGFloat, _ x: CGFloat, _ y: CGFloat, _ ink: Ink) {
        if isPixel, let drawn = drawnFigures(size), let layout = drawn.layout(text) {
            let left = (x / g).rounded(), top = (y / g).rounded() - CGFloat(drawn.rows)
            func cells(_ c: CGContext, _ color: CGColor, _ dx: CGFloat, _ dy: CGFloat) {
                c.setFillColor(color)
                for (letter, place) in zip(text, layout.places) {
                    for cell in drawn.cells(letter) {
                        c.addRect(CGRect(x: (left + CGFloat(place + cell.x) + dx) * g, y: (top + CGFloat(cell.y) + dy) * g, width: g, height: g))
                    }
                }
                c.fillPath()
            }
            return layer(.front, 1) { c in
                if case .outline = ink.help {
                    let edge = ink.color.luminance > 0.3 ? CGColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 1) : CGColor(gray: 1, alpha: 1)
                    for dx in -1...1 { for dy in -1...1 { cells(c, edge, CGFloat(dx), CGFloat(dy)) } }
                }
                cells(c, ink.color.cg(), 0, 0)
            }
        }
        if case .outline = ink.help { return put(text, isPixel ? gridFont(size) : figureFont(size), x, y, ink) }
        guard isPixel else { return put(text, figureFont(size), x, y, ink) }
        let left = (x / g).rounded() * g, base = (y / g).rounded() * g, font = gridFont(size), steps = gridSteps(text, size)
        layer(.front, 1) { c in
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            for (i, letter) in text.enumerated() {
                c.textPosition = CGPoint(x: left + steps[i], y: base)
                CTLineDraw(line(String(letter), font, ink.color).line, c)
            }
        }
    }

    // MARK: Icon

    private func paintIcon(at center: CGPoint, size: CGFloat) {
        let box = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        func place(_ image: CGImage, _ crop: CGRect? = nil, _ size: CGFloat, round: Bool = false, turned: Bool = false) {
            let image = crop.flatMap { image.cropping(to: $0) } ?? image
            let share = size / CGFloat(max(image.width, image.height))
            let rect = CGRect(x: center.x - CGFloat(image.width) * share / 2, y: center.y - CGFloat(image.height) * share / 2,
                              width: CGFloat(image.width) * share, height: CGFloat(image.height) * share)
            func draw(_ c: CGContext) {
                c.saveGState()
                if round { c.addEllipse(in: rect); c.clip() }
                if turned { c.translateBy(x: center.x * 2, y: 0); c.scaleBy(x: -1, y: 1) }
                c.interpolationQuality = .high
                Self.draw(image, in: rect, c)
                c.restoreGState()
            }
            if round { layer(.front, 1, draw) } else { on(.front, draw) }
        }
        if t.icon == .face, let art, let face = art.face(s.pose, s.version), let image = ready(.face(face), width: size * 1.35, height: size * 1.35) {
            place(image, nil, size * 1.35, round: true, turned: t.isTurned(.face(face)))
        } else if t.icon == .face, let art, let pose = art.pose(0), let image = ready(.pose(pose), width: size * 1.35, height: size * 1.35, crop: AUVThemeFace.inside) {
            place(image, nil,
                  size * 1.35, round: true, turned: t.isTurned(pose))
        } else if t.icon == .own, art?.hasMark == true, let image = ready(.mark, width: size * 1.35, height: size * 1.35) {
            place(image, nil, size * 1.35)
        } else {
            let ink = ink(at: box), color = troubleColor ?? ink.color
            glow(ink, box)
            if let image = DesktopAgentLogo.silhouette(providerID: s.providerID, color: color.cg(), side: Int((size * k).rounded(.up))) {
                place(image, nil, size)
            } else if s.providerID.hasPrefix(DesktopAgentLogo.madeUpPrefix) {
                let letter = String(s.providerID.dropFirst(DesktopAgentLogo.madeUpPrefix.count).prefix(1)), font = Self.designed(.rounded, size * 0.8, .bold)
                put(letter, font, center.x - line(letter, font).width / 2, center.y + font.capHeight / 2, Ink(color: color, help: ink.help))
            }
            return
        }
        paintTrouble(CGPoint(x: center.x + size * 0.5, y: center.y - size * 0.5))
    }

    private var troubleColor: AUVThemeColor? {
        switch s.trouble {
        case .none: nil
        case .off: palette.ink.mixed(with: palette.ground, 0.45)
        case .waiting: palette.isDark ? AUVThemeColor(1, 0.62, 0.04) : AUVThemeColor(0.76, 0.36, 0)
        case .failed: palette.isDark ? AUVThemeColor(1, 0.38, 0.35) : AUVThemeColor(0.80, 0.10, 0.10)
        }
    }

    /// Without a logo to colour, a dot says that something is wrong.
    private func paintTrouble(_ at: CGPoint) {
        guard let color = troubleColor else { return }
        on(.front) { c in
            c.setFillColor(CGColor(gray: 1, alpha: 0.95))
            c.fillEllipse(in: CGRect(x: at.x - 3.4, y: at.y - 3.4, width: 6.8, height: 6.8))
            c.setFillColor(color.cg())
            c.fillEllipse(in: CGRect(x: at.x - 2.5, y: at.y - 2.5, width: 5, height: 5))
        }
    }

    // MARK: A card

    private var isOutdated: Bool { s.tier == .outdated || s.tier == .unavailable }

    private func card() {
        let corner = min(CGFloat(t.radius), 18), hasIcon = s.showsLogo && t.icon != .none
        var frame = t.frame == .wrap && !hasIcon ? AUVTheme.Frame.bar : t.frame
        if s.isSingle, frame != .wrap { frame = .none }
        let gap = isPixel ? g : 1.5, cap: CGFloat = frame == .wrap ? 36 : 0
        let hasBand = !s.isSingle && (frame == .wrap || frame == .bar)
        let band: CGFloat = hasBand ? 42 : (frame == .line ? h - 3 - gap : h)
        let start = cap > 0 ? cap + gap : 0
        let share = CGFloat(min(1, max(0, s.share ?? 0))), front = start + (w - start) * share
        let inner: CGFloat = cap > 0 && hasBand ? min(6, corner) : 0

        paintGround(corner)
        if frame != .none, let filled = s.weekShare {
            let f = CGFloat(min(1, max(0, filled)))
            layer(.back, t.frameOpacity / 100) { c in
                clip(c, corner)
                c.setFillColor(palette.frame(s.weekTier).cg())
                guard frame == .wrap else { return c.fill(CGRect(x: 0, y: band + gap, width: w * f, height: h - band - gap)) }
                c.fill(CGRect(x: 0, y: 0, width: cap, height: h * min(1, f * 10)))
                guard f >= 0.1, hasBand else { return }
                let far = cap + (w - cap) * max(0, (f - 0.1) / 0.9), r = f >= 0.995 ? 0 : min(corner, 8, far - cap)
                let top = band + gap, p = CGMutablePath()
                // The turn follows the level's inner corner, one gap away.
                p.move(to: CGPoint(x: cap - 1, y: top - inner - gap))
                p.addLine(to: CGPoint(x: cap, y: top - inner - gap))
                p.addQuadCurve(to: CGPoint(x: cap + inner + gap, y: top), control: CGPoint(x: cap, y: top))
                p.addLine(to: CGPoint(x: max(cap + inner + gap, far), y: top))
                p.addLine(to: CGPoint(x: max(cap + inner + gap, far), y: h - r))
                p.addQuadCurve(to: CGPoint(x: far - r, y: h), control: CGPoint(x: far, y: h))
                p.addLine(to: CGPoint(x: cap - 1, y: h))
                p.closeSubpath()
                c.addPath(p)
                c.fillPath()
            }
        }
        if s.share != nil, front > start {
            paintLevel(from: start, to: front, height: band, corner: corner, inner: inner, bottomRadius: hasBand || frame == .line ? 0 : corner)
        }

        // Where the words go.
        let pad: CGFloat = cap > 0 ? cap + 9 : (hasIcon ? 35 : 11), margin: CGFloat = 11
        let size = 19 * CGFloat(t.figureSize) / 100
        let isApproximate = s.value.hasPrefix("≈"), isPercent = s.value.hasSuffix("%")
        let digits = String(s.value.dropFirst(isApproximate ? 1 : 0).dropLast(isPercent ? 1 : 0))
        let sign = NSFont.systemFont(ofSize: size * 0.5, weight: .semibold)
        let digitWidth = figureWidth(digits, size)
        let before = isApproximate ? line("≈", sign).width + 1 : 0, after = isPercent ? line("%", sign).width + 1 : 0
        let valueWidth = before + digitWidth + after

        // The character first: the words leave it its room.
        let isAlone = art?.single != nil, tired = isOutdated || (isAlone && s.isDown)
        let pose = t.showsCharacter ? art?.pose(s.pose, s.version) : nil
        let tall = min(h - 1, (band - 1) * CGFloat(pose.map(t.size) ?? t.characterSize) / 100), crop = pose.map(t.crop) ?? 100
        let source = pose.map(moving), figures = source.map { sprites($0.part, height: tall, tired: tired, crop: crop) } ?? [], figure = figures.first

        let titleFont = small(10.5, .semibold), resetFont = small(9.5, .medium), weekFont = small(9.5, .semibold)
        let room = w - margin - valueWidth - 8 - pad, shared = room - (figure.map { $0.width + 4 } ?? 0)
        var title = s.title ?? ""
        if !title.isEmpty, line(title, titleFont).width > min(shared, w * 0.42) {
            // "Name · plan" where it fits, else the name.
            title = fitted(title.components(separatedBy: " · ").first ?? title, titleFont, room)
        }
        let reset = t.showsReset && !s.reset.isEmpty ? fitted((s.resetIsTime ? "↻ " : "") + s.reset, resetFont, room) : ""
        let week = t.showsWeek && !hasBand ? s.week.map { "7D " + $0 } ?? "" : ""
        let words = [line(title, titleFont).width, line(reset, resetFont).width, line(week, weekFont).width].max() ?? 0
        let clear = pad + (words > 0 ? words + 5 : 0)

        // The character, at the end of the level and facing the figure.
        var characterEnd: CGFloat?
        if let pose, let sprite = figure {
            let foot = max(band, tall.rounded(.up)), heat = CGFloat(s.heat)
            let weekRoom: CGFloat = hasBand && t.showsWeek && s.week != nil && tall > band ? 52 : 0
            let wall = min(w - margin - valueWidth - 5, w - margin - weekRoom)
            func start(_ width: CGFloat, _ pose: Int) -> CGFloat {
                var x = front - width + 4
                if x < clear { x = max(clear, front + 2) }
                x = max(min(x, wall - width), pad - 4)
                // Where a person moved it, but not over the words.
                let shift = width * CGFloat(t.shift(pose)) / 100
                if shift != 0 { x = max(min(x + shift, wall - width), min(x, max(clear, pad - 4))) }
                return x
            }
            var x = start(sprite.width, pose)
            var hop = heat * 2.5 * CGFloat(abs(sin(s.seconds * 11)))
            if isPixel {
                x = (x / g).rounded() * g
                hop = (hop / g).rounded() * g
            }
            if let source {
                stand(figures, source.part, crop: crop, x: x, foot: isPixel ? (foot / g).rounded() * g - hop : foot - hop, corner: corner, turned: t.isTurned(pose),
                      tilt: (isAlone && s.isDown ? 0.12 : 0) + heat * 0.12 * CGFloat(sin(s.seconds * 11)), pace: source.pace, isGrey: tired)
            }
            characterEnd = x + sprite.width
            if s.turns, let other = art?.other(than: pose, state: s.pose),
               let wide = sprites(moving(other).part, height: min(h - 1, (band - 1) * CGFloat(t.size(other)) / 100), tired: tired, crop: t.crop(other)).first?.width {
                characterEnd = max(x + sprite.width, start(wide, other) + wide)
            }
        }

        // The figure.
        let follows = t.figurePlace == .follow
        let left = follows ? min(w - margin - valueWidth, max(clear, (characterEnd ?? front + 1) + 5)) : w - margin - valueWidth
        let hasUnit = !s.unit.isEmpty
        let base = band / 2 + size * 0.36 + (hasUnit ? 4 : 0), labelBase = base - size * 0.76 - 2.5
        let red = s.tier == .low ? palette.lowFigure : wordInk
        if t.legibility == .plate {
            layer(.front, 0.94) { c in
                let top = max(1, labelBase - 9)
                c.addPath(round(CGRect(x: left - 6, y: top, width: valueWidth + 12, height: min(band - 2, base + 5) - top), 7))
                c.setFillColor(palette.ground.cg())
                c.fillPath()
            }
        }
        let label = small(8.5, .semibold), labelWidth = line(s.unit, label).width
        let labelX = follows ? left : w - margin - labelWidth
        let labelInk = ink(at: CGRect(x: labelX, y: labelBase - 7, width: max(1, labelWidth), height: 8), only: wordInk)
        let ink = ink(at: CGRect(x: left, y: base - size * 0.74, width: valueWidth, height: size * 0.78), only: red)
        glow(ink, CGRect(x: left, y: labelBase - 7, width: valueWidth, height: base - labelBase + 7))
        if isApproximate { put("≈", sign, left, base, ink) }
        putFigure(digits, size, left + before, base, ink)
        if isPercent { put("%", sign, left + before + digitWidth + 1, base, ink) }
        if hasUnit { put(s.unit, label, labelX, labelBase, labelInk) }

        // The words on the left, one under the other.
        let lines = [(title, titleFont, wordInk), (reset, resetFont, wordInk), (week, weekFont, s.weekTier == .low ? palette.lowFigure : wordInk)].filter { !$0.0.isEmpty }
        let pitch: CGFloat = max(12.5, resetFont.pointSize * 1.32)
        for (i, item) in lines.enumerated() {
            say(item.0, item.1, pad, band / 2 + 3.5 + (CGFloat(i) - CGFloat(lines.count - 1) / 2) * pitch, only: item.2)
        }
        if hasBand {
            let y = band + gap + (h - band - gap) / 2 + 3.4, font = small(8.6, .medium), strong = small(9.5, .bold)
            var free = w - margin - pad
            if t.showsWeek, let week = s.week {
                let text = "7D " + week
                say(text, strong, w - margin, y, right: true, only: s.weekTier == .low ? palette.lowFigure : wordInk)
                free -= line(text, strong).width + 6
            }
            if t.showsReset, !s.secondReset.isEmpty { say(fitted("↻ " + s.secondReset, font, free), font, cap > 0 ? pad : margin, y, only: wordInk) }
        }
        if hasIcon {
            paintIcon(at: CGPoint(x: cap > 0 ? cap / 2 : 19, y: cap > 0 ? h / 2 : band / 2), size: cap > 0 ? 21 : 18)
        } else {
            paintTrouble(CGPoint(x: 7, y: 7))
        }
    }

    // MARK: A capsule

    private func capsule() {
        let corner = min(CGFloat(t.radius), 15), line: CGFloat = t.frame == .none || s.weekShare == nil ? 0 : 3
        paintGround(corner)
        if s.showsLevel, let share = s.share, share > 0 {
            paintLevel(from: 0, to: w * CGFloat(min(1, share)), height: h, corner: corner, inner: 0, bottomRadius: line > 0 ? 0 : corner)
        }
        if s.showsLevel, line > 0, let share = s.weekShare {
            layer(.back, t.frameOpacity / 100) { c in
                clip(c, corner)
                c.setFillColor(palette.frame(s.weekTier).cg())
                c.fill(CGRect(x: 0, y: h - line, width: w * CGFloat(min(1, share)), height: line))
            }
        }
        // The character small and whole, or else its head, says who it is;
        // without one, the icon does.
        let hasIcon = s.showsLogo
        var size: CGFloat = 12.5, iconEnd: CGFloat = 25
        let isGrey = s.tier == .outdated || s.tier == .unavailable, foot = h - line
        var small: (part: AUVThemeShelf.Part, sprites: [Sprite], turned: Bool, pace: Double)?
        if hasIcon, t.showsCharacter, let art {
            if let mini = art.mini(s.pose == 4 ? 2 : s.pose) {
                small = (.mini(mini), sprites(.mini(mini), height: foot - 1.5, tired: isGrey, crop: 100), t.flips, 1)
            } else if let face = art.face(s.pose, s.version) {
                small = (.face(face), sprites(.face(face), height: foot - 1.5, tired: isGrey, crop: 100), t.isTurned(.face(face)), 1)
            } else if let pose = art.pose(s.pose, s.version) {
                let source = moving(pose)
                small = (source.part, sprites(source.part, height: foot - 2, tired: isGrey || (art.single != nil && s.isDown), crop: t.crop(pose), isHead: true),
                         t.isTurned(pose), source.pace)
            }
            if let wide = small?.sprites.first?.width { iconEnd = 4 + wide + 3 } else { small = nil }
            // Large cells make wide figures: those come first.
            if small != nil, figureWidth(s.value, 9) > w - iconEnd - 6 { small = nil; iconEnd = 25 }
        }
        if let small {
            let foot = isPixel ? (foot / g).rounded(.down) * g : foot
            stand(small.sprites, small.part, crop: 100, x: isPixel ? (4 / g).rounded() * g : 4, foot: foot, corner: corner, turned: small.turned, pace: small.pace, isGrey: isGrey || s.isDown)
        }
        let room = w - (hasIcon ? iconEnd : 8) - 6
        while size > 9, figureWidth(s.value, size) > room { size -= 0.5 }
        // On coarse cells "100%" is wider than what is left; everyone knows the sign.
        let value = isPixel && s.value.hasSuffix("%") && figureWidth(s.value, size) > room ? String(s.value.dropLast()) : s.value
        let width = figureWidth(value, size), x = hasIcon ? w - 7 - width : (w - width) / 2, y = h / 2 + size * 0.36
        let box = CGRect(x: x, y: y - size * 0.74, width: width, height: size * 0.78)
        let ink = ink(at: box, only: s.tier == .low ? palette.lowFigure : wordInk)
        glow(ink, box)
        putFigure(value, size, x, y, ink)
        if small != nil { paintTrouble(CGPoint(x: 6, y: 6)) } else if hasIcon { paintIcon(at: CGPoint(x: 15, y: h / 2), size: 15) } else { paintTrouble(CGPoint(x: 6, y: 6)) }
    }
}

struct AUVThemeLayers {
    /// One piece, and its place on the card in points.
    struct Sheet { let image: CGImage; let box: CGRect }
    let back: CGImage
    let words: [Sheet]
    let figure: AUVThemeFigure
}

/// The same, held only as long as something shows it.
struct AUVThemeLayersLoan {
    let loan: AUVThemeLoan
    private let boxes: [CGRect], figure: AUVThemeFigure

    init(_ layers: AUVThemeLayers) {
        loan = AUVThemeLoan([layers.back] + layers.words.map(\.image) + layers.figure.frames)
        (boxes, figure) = (layers.words.map(\.box), layers.figure.with([]))
    }

    var layers: AUVThemeLayers? {
        loan.images.map { all in
            AUVThemeLayers(back: all[0], words: zip(all.dropFirst(), boxes).map { .init(image: $0, box: $1) }, figure: figure.with(Array(all.dropFirst(1 + boxes.count))))
        }
    }
}
