import CoreGraphics
import Foundation

/// sRGB, 0 to 1, with the few sums a theme needs. Colours AUV chooses are
/// picked in OKLCH, so that light, dark and every hue weigh the same.
struct AUVThemeColor: Hashable, Sendable, Codable {
    var r, g, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    init?(hex: String) {
        guard hex.count == 7, hex.first == "#", let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(Double(value >> 16) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    var hex: String {
        String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    func cg(_ alpha: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }

    private static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private static func gamma(_ v: Double) -> Double {
        min(1, max(0, v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055))
    }

    var luminance: Double { 0.2126 * Self.linear(r) + 0.7152 * Self.linear(g) + 0.0722 * Self.linear(b) }
    /// Dark enough that white reads better on it than black.
    var isDeep: Bool { luminance < 0.18 }
    static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
    func mixed(with other: Self, _ share: Double) -> Self {
        Self(r + (other.r - r) * share, g + (other.g - g) * share, b + (other.b - b) * share)
    }

    var lab: (l: Double, a: Double, b: Double) {
        let r = Self.linear(r), g = Self.linear(g), b = Self.linear(b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s)
    }

    /// The strongest colour of this kind a screen can show, up to `chroma`.
    static func lch(_ lightness: Double, _ chroma: Double, _ hue: Double) -> Self {
        var c = chroma, out = [0.0, 0, 0]
        for _ in 0..<24 {
            let a = c * cos(hue), b = c * sin(hue)
            let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
            let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
            let s = pow(lightness - 0.0894841775 * a - 1.291485548 * b, 3)
            out = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                   -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                   -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s]
            if out.allSatisfy({ $0 > -0.001 && $0 < 1.001 }) { break }
            c *= 0.92
        }
        return Self(gamma(out[0]), gamma(out[1]), gamma(out[2]))
    }
}

/// The colours of one theme, in light or dark.
struct AUVThemePalette {
    static let red = 0.44, amber = 1.35
    static let nearBlack = AUVThemeColor(24 / 255, 25 / 255, 28 / 255), nearWhite = AUVThemeColor(250 / 255, 250 / 255, 251 / 255)

    let theme: AUVTheme
    let inks: AUVTheme.Inks
    /// What the card is, not what the system is: a ground a person made dark
    /// needs everything else to go with it.
    let isDark: Bool
    /// The character's own hue, or a calm blue without one.
    var hue: Double?

    /// `isDark` picks the set of colours.
    init(theme: AUVTheme, isDark: Bool, hue: Double?) {
        self.theme = theme
        self.hue = hue
        inks = theme.inks(isDark)
        self.isDark = AUVThemeColor(hex: inks.ground)?.isDeep ?? isDark
    }

    var ink: AUVThemeColor { isDark ? AUVThemeColor(240 / 255, 241 / 255, 243 / 255) : Self.nearBlack }
    var ground: AUVThemeColor {
        AUVThemeColor(hex: inks.ground)
            ?? (isDark ? AUVThemeColor(36 / 255, 38 / 255, 42 / 255) : AUVThemeColor(248 / 255, 248 / 255, 246 / 255))
    }
    var main: AUVThemeColor { AUVThemeColor(hex: inks.main) ?? .lch(isDark ? 0.44 : 0.88, 0.045, hue ?? 4.2) }
    private var grey: AUVThemeColor { ground.mixed(with: ink, 0.16) }

    func level(_ tier: UsageGaugeTier) -> AUVThemeColor {
        switch tier {
        case .outdated, .unavailable: grey
        case .low where theme.warns: .lch(isDark ? 0.48 : 0.82, 0.095, Self.red)
        case .caution where theme.warns: .lch(isDark ? 0.52 : 0.90, 0.075, Self.amber)
        default: main
        }
    }

    func frame(_ tier: UsageGaugeTier) -> AUVThemeColor {
        switch tier {
        case .outdated, .unavailable: return ground.mixed(with: ink, 0.24)
        case .low where theme.warns: return .lch(isDark ? 0.55 : 0.76, 0.12, Self.red)
        case .caution where theme.warns: return .lch(isDark ? 0.6 : 0.85, 0.095, Self.amber)
        default:
            if let own = AUVThemeColor(hex: inks.frame) { return own }
            let lab = main.lab
            return .lch(max(0.2, lab.l + (isDark ? 0.1 : -0.06)), hypot(lab.a, lab.b) * 1.15, atan2(lab.b, lab.a))
        }
    }

    var lowFigure: AUVThemeColor { .lch(isDark ? 0.80 : 0.46, 0.19, Self.red) }
}
