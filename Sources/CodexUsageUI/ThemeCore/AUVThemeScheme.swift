import CoreGraphics
import Foundation

/// A set of colours to choose with one click, for light and for dark. They
/// come from the row of squares an AI painted under its sheet, or from the
/// character itself. Whatever is not set follows from the rest.
struct AUVThemeScheme: Equatable, Identifiable, Sendable {
    enum Source: Sendable { case automatic, picture, character }
    let source: Source
    let light, dark: AUVTheme.Inks
    var id: String { "\(source) \(light.main) \(dark.main)" }

    static let automatic = AUVThemeScheme(source: .automatic, light: .init(), dark: .init())

    /// How many squares the prompt asks for: the level, the card, the page,
    /// and buttons with icons.
    static let squares = 4

    /// The painted squares, moved only as far as words on them need.
    init?(squares: [String]) {
        let colors = squares.compactMap(AUVThemeColor.init(hex:))
        guard squares.count >= Self.squares, colors.count == squares.count else { return nil }
        let (main, card, page, mark) = (colors[0], colors[1], colors[2], colors[3])
        var light = AUVTheme.Inks(), dark = AUVTheme.Inks()
        light.main = main.kept(0.80...0.93, 0.11).hex
        dark.main = main.kept(0.40...0.50, 0.09).hex
        if page.isDeep {
            // A design for the dark; in light mode only its hue is used.
            let ground = page.kept(0.14...0.27, 0.06), body = card.isDeep ? card.kept(0.17...0.33, 0.06) : nil
            dark.page = ground.hex
            dark.ground = body?.hex ?? ""
            dark.accent = mark.reading(on: [ground, body ?? ground], isDark: true).hex
        } else {
            let ground = page.kept(0.93...0.985, 0.045), body = card.kept(0.95...1, 0.03)
            light.page = ground.hex
            light.ground = body.hex
            light.accent = mark.reading(on: [ground, body], isDark: false).hex
        }
        self.init(source: .picture, light: light, dark: dark)
    }

    /// One colour of the character; the rest follows from it.
    init(tone: AUVThemeColor) {
        let lab = tone.lab, hue = atan2(lab.b, lab.a), chroma = hypot(lab.a, lab.b)
        let calm = chroma < 0.012 ? chroma : min(0.075, max(0.035, chroma * 0.6))
        var light = AUVTheme.Inks(), dark = AUVTheme.Inks()
        light.main = AUVThemeColor.lch(0.88, calm, hue).hex
        dark.main = AUVThemeColor.lch(0.44, calm, hue).hex
        self.init(source: .character, light: light, dark: dark)
    }

    private init(source: Source, light: AUVTheme.Inks, dark: AUVTheme.Inks) {
        (self.source, self.light, self.dark) = (source, light, dark)
    }

    func isWorn(by theme: AUVTheme) -> Bool { theme.light == light && theme.dark == dark }

    func dress(_ theme: inout AUVTheme) {
        theme.light = light
        theme.dark = dark
    }

    // MARK: The character's own colours

    /// Up to three colours a person would name when looking at it, the most
    /// of it first, and always a grey.
    static func tones(of image: CGImage) -> [AUVThemeColor] {
        guard let p = AUVThemePixels(56, 56, image) else { return [] }
        var weight = [Double](repeating: 0, count: 36), chroma = weight, seen = 0.0
        p.forEach { c in
            guard c.a >= 200 else { return }
            let lab = AUVThemeColor(Double(c.r) / 255, Double(c.g) / 255, Double(c.b) / 255).lab
            guard lab.l > 0.22 else { return }
            seen += 1
            let strength = hypot(lab.a, lab.b)
            // White hair has a tint too, only a faint one.
            guard strength > 0.008 else { return }
            let turn = (atan2(lab.b, lab.a) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1)
            let bin = min(35, Int(turn * 36)), share = 0.03 + min(0.12, strength)
            weight[bin] += share
            chroma[bin] += share * strength
        }
        guard seen > 0 else { return [] }
        let total = weight.reduce(0, +)
        var out: [AUVThemeColor] = [], left = weight
        while out.count < 3, total > 0 {
            func around(_ i: Int) -> [Int] { (-1...1).map { (i + $0 + 36) % 36 } }
            let sums = (0..<36).map { i in around(i).reduce(0) { $0 + left[$1] } }
            guard let top = sums.indices.max(by: { sums[$0] < sums[$1] }), sums[top] > total * 0.06 else { break }
            let bins = around(top)
            // The middle of the three, by weight.
            let x = bins.reduce(0) { $0 + left[$1] * cos((Double($1) + 0.5) / 36 * 2 * .pi) }
            let y = bins.reduce(0) { $0 + left[$1] * sin((Double($1) + 0.5) / 36 * 2 * .pi) }
            let strength = bins.reduce(0) { $0 + (left[$1] > 0 ? chroma[$1] : 0) } / sums[top]
            out.append(.lch(0.7, strength, atan2(y, x)))
            for i in -3...3 { left[(top + i + 36) % 36] = 0 }
        }
        out.append(.lch(0.7, 0.004, 4.6))
        return out
    }

    /// The hue AUV's own colours take from a character. Reds, oranges and
    /// yellows would look like a warning, so those get the opposite.
    static func hue(_ image: CGImage) -> Double {
        // The most of it, not the mean: skin would turn violet into pink.
        guard let lab = tones(of: image).first?.lab, hypot(lab.a, lab.b) > 0.008 else { return 4.2 }
        let hue = atan2(lab.b, lab.a)
        return hue > -0.15 && hue < 2 ? hue + .pi : hue
    }

    static func name(_ color: AUVThemeColor, _ zh: Bool) -> String {
        let lab = color.lab
        guard hypot(lab.a, lab.b) > 0.012 else { return zh ? "灰" : "Grey" }
        let turn = (atan2(lab.b, lab.a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        let names: [(Double, String, String)] = [
            (15, "粉", "Pink"), (42, "红", "Red"), (78, "橙", "Orange"), (115, "黄", "Yellow"), (165, "绿", "Green"),
            (215, "青", "Teal"), (275, "蓝", "Blue"), (322, "紫", "Purple"), (361, "粉", "Pink"),
        ]
        let found = names.first { turn < $0.0 }!
        return zh ? found.1 : found.2
    }
}

extension AUVThemeColor {
    /// The same hue, no lighter, darker or stronger than allowed.
    fileprivate func kept(_ lightness: ClosedRange<Double>, _ chroma: Double) -> Self {
        let lab = lab
        return .lch(min(lightness.upperBound, max(lightness.lowerBound, lab.l)), min(chroma, hypot(lab.a, lab.b)), atan2(lab.b, lab.a))
    }

    /// Deeper, or lighter in the dark, until marks in it can be read.
    fileprivate func reading(on grounds: [Self], isDark: Bool) -> Self {
        var color = self
        for _ in 0..<60 where grounds.contains(where: { Self.contrast(color.luminance, $0.luminance) < 4.6 }) {
            color = color.mixed(with: isDark ? Self(1, 1, 1) : Self(0, 0, 0), 0.05)
        }
        return color
    }
}
