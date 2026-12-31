import SwiftUI

/// A theme for everything around the cards: an agent's page and its window,
/// its rows and its buttons. What a person did not colour themselves follows
/// from the rest and stays readable.
struct AUVThemePage: Equatable, Sendable {
    let isDark: Bool
    /// The window, and the panels on it.
    let ground, panel, line: AUVThemeColor
    /// Icons, links and marks on either; and a filled button under white text.
    let accent, button: AUVThemeColor
    /// The words; nil is the system's black or white.
    let text: AUVThemeColor?
    let radius: CGFloat
    /// The size of one cell in points; 0 without pixels.
    let cell: CGFloat
    let font: AUVTheme.FigureFont
    let family: String
    let textFont: AUVTheme.TextFont

    init(_ palette: AUVThemePalette) {
        let theme = palette.theme, inks = palette.inks
        let whole = AUVThemeColor(hex: inks.page), own = AUVThemeColor(hex: inks.ground)
        // A ground a person made dark is a dark page, whatever the system is.
        let isDark = whole?.isDeep ?? palette.isDark
        self.isDark = isDark
        let main = palette.main.lab, tint = own?.lab ?? main
        let hue = atan2(tint.b, tint.a), strength = hypot(tint.a, tint.b)
        // A grey theme stays grey; the strongest colour becomes a tint.
        let chroma = min(own == nil ? 0.026 : 0.045, strength * 0.6)
        ground = whole ?? .lch(isDark ? min(0.27, max(0.17, own?.lab.l ?? 0.215)) : max(0.94, own.map { min(0.985, $0.lab.l) } ?? 0.95), chroma, hue)
        let back = ground.lab, near = whole == nil ? chroma : min(0.09, hypot(back.a, back.b)), nearHue = whole == nil ? hue : atan2(back.b, back.a)
        panel = AUVThemeColor(hex: inks.panel) ?? .lch(min(1, back.l + (isDark ? 0.055 : 0.035)), near * (isDark ? 1 : 0.4), nearHue)
        text = AUVThemeColor(hex: inks.text)
        let mainHue = atan2(main.b, main.a), mainChroma = hypot(main.a, main.b)
        line = .lch(isDark ? 0.45 : 0.80, min(0.06, mainChroma), mainHue)
        // Deep enough to read, and more of a colour than a card's calm level.
        let vivid = mainChroma < 0.012 ? mainChroma : min(0.15, max(0.10, mainChroma * 1.6))
        func shade(_ start: Double, _ step: Double, _ reads: (AUVThemeColor) -> Bool) -> AUVThemeColor {
            var l = start, color = AUVThemeColor.lch(l, vivid, mainHue)
            while !reads(color), l > 0.1, l < 0.97 { l += step; color = .lch(l, vivid, mainHue) }
            return color
        }
        let behind = [ground.luminance, panel.luminance], chosen = AUVThemeColor(hex: inks.accent)
        accent = chosen ?? shade(isDark ? 0.74 : 0.56, isDark ? 0.02 : -0.02) { color in
            behind.allSatisfy { AUVThemeColor.contrast(color.luminance, $0) >= 4.6 }
        }
        // Its words are white, so a pale choice goes deeper here.
        var fill = chosen ?? shade(0.60, -0.02) { AUVThemeColor.contrast($0.luminance, 1) >= 4.6 }
        while chosen != nil, AUVThemeColor.contrast(fill.luminance, 1) < 4.5 { fill = fill.mixed(with: AUVThemeColor(0, 0, 0), 0.06) }
        button = fill
        radius = CGFloat(theme.radius)
        cell = theme.texture == .pixel ? CGFloat(theme.cell.side) : 0
        font = theme.figureFont
        family = theme.figureFamily
        textFont = theme.textFont
    }

    /// Words, or marks, too close to what is behind them to be read.
    var isHardToRead: Bool {
        let behind = [ground.luminance, panel.luminance], words = text?.luminance ?? (isDark ? 1 : 0)
        return behind.contains { AUVThemeColor.contrast(words, $0) < 3.5 || AUVThemeColor.contrast(accent.luminance, $0) < 2.2 }
    }

    /// A typeface installed on this Mac, by its family's name.
    static func installed(_ family: String, _ size: CGFloat) -> NSFont? {
        family.isEmpty ? nil : NSFontManager.shared.font(withFamily: family, traits: [], weight: 9, size: size)
            ?? NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
    }

    var design: Font.Design? {
        switch textFont {
        case .system: nil
        case .serif: .serif
        case .round: .rounded
        case .mono: .monospaced
        }
    }

    func number(_ size: CGFloat) -> Font {
        switch font {
        case .system: .system(size: size, weight: .semibold).width(.condensed).monospacedDigit()
        case .heavy: .system(size: size * 0.92, weight: .black).monospacedDigit()
        case .own: Self.installed(family, size * 0.94).map { Font($0 as CTFont) } ?? .system(size: size, weight: .semibold).monospacedDigit()
        case .serif: .system(size: size, weight: .medium, design: .serif).monospacedDigit()
        case .round: .system(size: size * 0.94, weight: .bold, design: .rounded).monospacedDigit()
        }
    }

    var shape: AUVThemePanelShape { AUVThemePanelShape(radius: radius, cell: cell) }
}

extension AUVThemeStore {
    /// `providerID` nil: what all agents share, for places that show several.
    /// `keepsShade` for a mark on a page that is not the agent's own.
    func page(for providerID: String?, isDark: Bool, keepsShade: Bool = false) -> AUVThemePage? {
        guard isWorn, var theme = providerID.map({ themes.theme(for: $0) }) ?? (themes.all.mode == .own ? themes.all.theme : nil) else { return nil }
        if keepsShade {
            theme.shade = .system
            for set in [\AUVTheme.light, \.dark] {
                var inks = AUVTheme.Inks(), own = theme[keyPath: set]
                // Their own accent, made to read on a ground that is not theirs.
                inks.main = own.accent.isEmpty ? own.main : own.accent
                own = inks
                theme[keyPath: set] = own
            }
        }
        // A poster colours the whole window; what is around it goes along.
        if !keepsShade, providerID != nil, let ink = posterInk(theme) {
            var inks = AUVTheme.Inks()
            var accent = ink.main
            for _ in 0..<40 where AUVThemeColor.contrast(accent.luminance, ink.ground.luminance) < 5 { accent = accent.mixed(with: ink.ground.isDeep ? AUVThemeColor(1, 1, 1) : AUVThemeColor(0, 0, 0), 0.05) }
            (inks.main, inks.page, inks.accent) = (ink.main.hex, ink.ground.hex, accent.hex)
            (theme.light, theme.dark) = (inks, inks)
        }
        return AUVThemePage(AUVThemePalette(theme: theme, isDark: theme.shade == .dark || (theme.shade == .system && isDark), hue: info(theme.art)?.hue))
    }
}

extension AUVThemeStore {
    /// The colours of the poster this theme makes of a page, if it makes one.
    func posterInk(_ theme: AUVTheme) -> AUVPosterInk? {
        guard theme.portrait.poster != nil, theme.showsCharacter, let info = info(theme.art), let part = AUVPosterFace.toned(info) else { return nil }
        return AUVPosterInk(theme, tone: AUVPosterStore.tone(theme.art) { self.shelf?.image(theme.art, part) }, style: theme.portrait.poster)
    }
}

/// A rounded panel, its corners in steps where the theme is made of pixels.
struct AUVThemePanelShape: InsettableShape {
    var radius, cell: CGFloat
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.inset += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset), r = max(0, min(radius - inset, box.width / 2, box.height / 2))
        guard cell > 0, r > cell else { return Path(roundedRect: box, cornerRadius: r, style: .continuous) }
        // How far in each row of a corner starts, from the straight side up.
        let steps = (0..<Int((r / cell).rounded())).map { row -> CGFloat in
            let up = r - (CGFloat(row) + 0.5) * cell
            return ((r - (max(0, r * r - up * up)).squareRoot()) / cell).rounded() * cell
        }
        func corner(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) -> [CGPoint] {
            steps.enumerated().flatMap { row, across in
                [CGPoint(x: x + across * dx, y: y + CGFloat(row) * cell * dy), CGPoint(x: x + across * dx, y: y + CGFloat(row + 1) * cell * dy)]
            }
        }
        var path = Path()
        path.addLines(corner(box.maxX, box.minY, -1, 1) + corner(box.maxX, box.maxY, -1, -1).reversed()
            + corner(box.minX, box.maxY, 1, -1) + corner(box.minX, box.minY, 1, 1).reversed())
        path.closeSubpath()
        return path
    }
}

// MARK: - On screen

private struct AUVThemePageKey: EnvironmentKey {
    static let defaultValue: AUVThemePage? = nil
}

extension EnvironmentValues {
    /// The theme of the agent whose page this is; nil in AUV's own look.
    var auvThemePage: AUVThemePage? {
        get { self[AUVThemePageKey.self] }
        set { self[AUVThemePageKey.self] = newValue }
    }

    /// The same page's colour for AppKit controls; nil in AUV's own look.
    public var auvPageTint: NSColor? { auvThemePage.flatMap { NSColor(cgColor: $0.button.cg()) } }
}

private struct AUVThemeSchemeKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    /// Whether the dark set of colours is in use. A page can be dark while
    /// the system is light; its colours are still the light set.
    var auvThemeScheme: Bool? {
        get { self[AUVThemeSchemeKey.self] }
        set { self[AUVThemeSchemeKey.self] = newValue }
    }
}

private struct AUVThemeCardGroundKey: EnvironmentKey {
    static let defaultValue: AUVThemeColor? = nil
}

extension EnvironmentValues {
    /// On its own page a card's empty part is one more panel, unless the
    /// person gave it a colour.
    var auvThemeCardGround: AUVThemeColor? {
        get { self[AUVThemeCardGroundKey.self] }
        set { self[AUVThemeCardGroundKey.self] = newValue }
    }
}

private struct AUVThemedPage: ViewModifier {
    @ObservedObject private var store = AUVThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemeScheme) private var scheme
    let providerID: String?
    let isOn: Bool

    func body(content: Content) -> some View {
        let isDark = scheme ?? (colorScheme == .dark), page = isOn ? store.page(for: providerID, isDark: isDark) : nil
        let plain: Color? = AUVLook.current.isStandard ? nil : AUVLookPalette.ink(isDark: isDark)
        // The same views with and without a theme, so that nothing a person
        // typed or opened is lost when it changes.
        content
            .tint(page.map { $0.button.color } ?? plain)
            .foregroundStyle(page?.text.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.primary))
            .fontDesign(page?.design)
            .environment(\.auvThemePage, page)
            .environment(\.auvThemeScheme, page == nil ? scheme : isDark)
            .environment(\.colorScheme, page.map { $0.isDark ? .dark : .light } ?? colorScheme)
    }
}

extension View {
    /// Everything inside belongs to this agent and wears its theme; with nil,
    /// to all of them.
    public func auvThemedPage(_ providerID: String?, isOn: Bool = true) -> some View {
        modifier(AUVThemedPage(providerID: providerID, isOn: isOn))
    }
}

/// The window's ground: the agent's own, or AUV's.
public struct AUVThemeCanvas: View {
    @Environment(\.auvThemePage) private var page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        (page?.ground.color ?? UMAVisualStyle.canvas)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: page)
    }
}

/// An agent's logo in its theme: the person's own picture or the character's
/// face where they chose one, else the logo. `tint` says how the agent is
/// doing; the theme's colour takes over only while all is well.
struct AUVThemedLogo: View {
    @ObservedObject private var store = AUVThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    let providerID: String
    let tint: Color
    let isWell: Bool
    let diameter: CGFloat
    /// A face needs more room than a logo to be told apart.
    var faceDiameter: CGFloat?
    /// How much is left, for a face that shows it.
    var state = 0

    var body: some View {
        if let theme = store.theme(for: providerID) {
            let size = faceDiameter ?? diameter
            if let image = AUVThemePictures.icon(theme, side: Int((size * displayScale).rounded(.up)), state: state) {
                Image(decorative: image, scale: displayScale).resizable().interpolation(.high)
                    .frame(width: size, height: size)
                    .background {
                        if theme.avatar == .face {
                            // Whole all round, where the hair leaves off too.
                            Circle().fill(store.page(for: providerID, isDark: colorScheme == .dark, keepsShade: true)?.accent.color
                                .opacity(colorScheme == .dark ? 0.42 : 0.3) ?? .clear)
                        }
                    }
                    .opacity(isWell ? 1 : 0.55)
            } else {
                let page = store.page(for: providerID, isDark: colorScheme == .dark, keepsShade: true)
                DesktopAgentLogo(providerID: providerID, tint: isWell ? page?.accent.color ?? tint : tint, diameter: diameter)
            }
        } else {
            DesktopAgentLogo(providerID: providerID, tint: tint, diameter: diameter)
        }
    }
}
