import SwiftUI

extension AUVThemeColor {
    var color: Color { Color(cgColor: cg()) }
}

/// One agent's page or screen as a poster. Every screen AUV has shows
/// this same view and only says what is on it.
struct AUVPosterView: View {
    struct Words: Equatable {
        /// On a wide page only.
        var name = ""
        /// "47" and "%", or a count of credits without a sign.
        var value = "", sign = ""
        /// "5H", "02:20", "7D 71%", "1月2日".
        var lead = "", reset = "", week = "", weekReset = ""
        /// 0 to 1; nil has no level.
        var share: Double?
        var isLow = false, isOld = false
        /// 7D as a part of the whole, for a page that shows two of them.
        var weekShare: Double?
    }

    /// The other one, where a style shows two agents.
    struct Rival {
        let theme: AUVTheme
        let picture: AUVPosterPicture?
        let face: AUVPosterFace?
        let words: Words
        let tone: AUVPosterTone
    }

    let style: AUVPosterStyle
    let theme: AUVTheme
    let picture: AUVPosterPicture?
    /// The face alone, for the dots and the eyes.
    let face: AUVPosterFace?
    let words: Words
    let tone: AUVPosterTone
    /// What stays clear of an island and of round corners; the colours do not.
    var edges = EdgeInsets()
    var moves = true
    var rival: Rival?
    /// Pixels to a point for what is drawn anew at the size it is shown.
    var density: CGFloat = 1.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var ink: AUVPosterInk { AUVPosterInk(theme, tone: tone, style: style, isLow: words.isLow, isOld: words.isOld) }
    var share: Double { min(1, max(0, words.share ?? 0)) }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 40, proxy.size.height > 40 { page(proxy.size) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: words)
    }

    private func page(_ size: CGSize) -> some View {
        let type = lettering, shape = picture.flatMap { AUVPosterStore.shape($0, face: face) }
        func outline(_ text: String) -> CGPath { type.map { AUVPosterStore.letters(text, theme, $0) } ?? AUVPosterStore.letters(text, theme) }
        let value = outline(words.value), sign = words.sign.isEmpty ? nil : outline(words.sign)
        func ratio(_ path: CGPath) -> CGFloat { path.boundingBoxOfPath.width / max(1, path.boundingBoxOfPath.height) }
        var plan = AUVPosterPlan(style, size: size, top: edges.top, left: edges.leading, right: edges.trailing, ratio: ratio(value), percentRatio: sign.map(ratio), shape: shape, own: theme.poster, share: share)
        // On a grid of pixels nothing is slanted.
        if theme.texture == .pixel { plan.tilt = 0 }
        return ZStack(alignment: .topLeading) {
            ink.ground.color
            switch style {
            case .big: big(plan, value, sign)
            case .double: double(plan, value, sign)
            case .panels: panels(plan, value, sign)
            case .cover: cover(plan, value, sign)
            case .quiet: quiet(plan, value, sign)
            case .echo: echo(plan, value, sign)
            case .strips: strips(plan, value, sign)
            case .pop: pop(plan, value, sign)
            case .build: build(plan, value, sign)
            case .tube: tube(plan, value, sign)
            case .versus: versus(plan, value)
            case .window: window(plan)
            case .moon: moon(plan, value, sign)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
    }

    // MARK: Pieces

    func letters(_ path: CGPath, _ box: CGRect, _ color: AUVThemeColor) -> some View {
        AUVPosterLetters(outline: Path(path)).fill(color.color).frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
    }

    func number(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?, _ color: AUVThemeColor) -> some View {
        ZStack(alignment: .topLeading) {
            letters(value, plan.number, color)
            if let sign, let box = plan.percent { letters(sign, box, color) }
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
    }

    /// Light on the ground and, where the main colour is a light one, dark
    /// on that: both halves of a figure can be read.
    @ViewBuilder private func split<Edge: Shape, Content: View>(_ edge: Edge, _ color: AUVThemeColor, @ViewBuilder _ content: (AUVThemeColor) -> Content) -> some View {
        if ink.isMainLight || (color == ink.number && ink.plain != ink.number) {
            content(color).mask { Rectangle().overlay { edge.blendMode(.destinationOut) }.compositingGroup() }
            content(ink.over(color)).clipShape(edge)
        } else {
            content(color)
        }
    }

    @ViewBuilder private func figure(_ plan: AUVPosterPlan, _ shadow: AUVThemeColor, _ dx: CGFloat, _ dy: CGFloat) -> some View {
        if let picture, picture.moments.count > 0, plan.figure.width > 1 {
            let k = CGFloat(picture.moments.height) / plan.figure.height, u = plan.unit
            let drawn = AUVPosterStore.shadowed(picture, shadow, dx: Int((dx * u * k).rounded()), dy: Int((dy * u * k).rounded()))
            let id = AUVThemeFigure.ID(art: picture.id.art, part: picture.id.part, width: drawn.frames.first?.width ?? 0, height: drawn.frames.first?.height ?? 0, cell: picture.id.cell, count: drawn.frames.count,
                                       extra: AUVThemeStash.stable("\(shadow.hex)/\(picture.isGrey)"))
            moving(picture, id, drawn.frames, plan.figure.insetBy(dx: -CGFloat(drawn.pad) / k, dy: -CGFloat(drawn.pad) / k), plan, isLow: words.isLow, isOld: words.isOld)
        }
    }

    /// A character's picture at its place: breathing, unless it is to stand still.
    @ViewBuilder func moving(_ picture: AUVPosterPicture, _ id: AUVThemeFigure.ID, _ frames: [CGImage], _ box: CGRect, _ plan: AUVPosterPlan, isLow: Bool, isOld: Bool) -> some View {
        if let one = frames.first {
            if !moves || reduceMotion || !theme.moves || isOld {
                Image(decorative: one, scale: 1).resizable().interpolation(picture.id.cell > 0 ? .none : .high)
                    .scaleEffect(x: picture.isTurned ? -1 : 1).rotationEffect(.degrees(plan.tilt))
                    .frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
                    .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading).clipped()
                    .saturation(isOld ? 0.3 : 1)
            } else {
                AUVThemeFigureView(figure: AUVThemeFigure(id: id, frames: frames, box: box, floor: plan.size.height, isTurned: picture.isTurned,
                                                          cell: picture.id.cell > 0 ? box.height / CGFloat(one.height) : 0, pace: picture.pace, isTired: isLow, tilt: plan.tilt), size: plan.size)
                    .frame(width: plan.size.width, height: plan.size.height)
            }
        }
    }

    private func back(_ own: AUVTheme.Poster.Back) -> AUVTheme.Poster.Back { theme.poster.back == .own ? own : theme.poster.back }

    /// The coloured part, whatever its edge is.
    @ViewBuilder private func colour(_ kind: AUVTheme.Poster.Back, _ plan: AUVPosterPlan, isPaper: Bool = false) -> some View {
        let plain = isPaper ? ink.paper : ink.main, line = isPaper ? ink.ray : ink.main.mixed(with: ink.isMainLight ? ink.paper : ink.ground, ink.isMainLight ? 0.35 : 0.16)
        switch kind {
        case .dots:
            if let face, let dots = AUVPosterStore.dots(face, isWide: plan.isWide, ink: ink) {
                AUVThemeStill(image: dots, isLive: moves, fills: true).frame(width: plan.size.width, height: plan.size.height)
            } else { plain.color }
        case .rays:
            ZStack { plain.color; AUVPosterRays(x: plan.isWide ? 0.74 : 0.62, y: plan.isWide ? 0.5 : 0.46).fill(line.color) }
        case .own, .plain: plain.color
        }
    }

    private func type(_ size: CGFloat, _ plan: AUVPosterPlan, least: CGFloat = 13) -> Font {
        let size = max(least, size * plan.unit)
        return switch theme.textFont {
        case .system: .system(size: size, weight: .heavy).width(.compressed)
        case .serif: .system(size: size * 0.86, weight: .bold, design: .serif)
        case .round: .system(size: size * 0.86, weight: .bold, design: .rounded)
        case .mono: .system(size: size * 0.76, weight: .bold, design: .monospaced)
        }
    }

    private func text(_ text: String, _ size: CGFloat, _ plan: AUVPosterPlan, _ color: AUVThemeColor, quiet: Bool = false) -> some View {
        Text(text).font(type(size, plan)).monospacedDigit().foregroundStyle(color.color.opacity(quiet ? 0.78 : 1)).lineLimit(1).minimumScaleFactor(0.6)
    }

    /// The level as a slanted bar, where it is not the page itself.
    private func bar(_ plan: AUVPosterPlan, width: CGFloat, height: CGFloat, _ empty: Color) -> some View {
        ZStack(alignment: .leading) {
            empty
            Rectangle().fill(ink.main.color).frame(width: width * share)
        }
        .frame(width: width, height: height)
        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.58, d: 1, tx: 0.58 * height, ty: 0))
    }

    private func name(_ plan: AUVPosterPlan) -> some View {
        text(words.name, 46, plan, ink.words)
            .frame(maxWidth: plan.size.width * 0.42, alignment: .leading)
            .offset(x: max(26 * plan.unit, edges.leading), y: max(20 * plan.unit, edges.top))
    }

    private var oneLine: String { [words.lead, words.reset].filter { !$0.isEmpty }.joined(separator: " · ") }

    // MARK: The styles

    @ViewBuilder private func big(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, ends = plan.isWide ? min(0.5, (max(26 * u, edges.leading) + max(150, 232 * u)) / plan.size.width) : 0
        let at = AUVPosterPlan.edge(share, isWide: plan.isWide, textEnds: ends), edge = AUVPosterCut(plan.isWide ? .right : .below, at.0, at.1)
        colour(back(.plain), plan).clipShape(edge)
        let inFront = theme.poster.isNumberInFront || picture == nil
        let ground = AUVPosterCut(.below, 1 - 0.143, 1 - 0.217).fill(ink.ground.color)
        // Whole, it stands before the dark ground; else that hides where it ends.
        let stands = !plan.isWide && picture?.isCut == false
        if stands { ground }
        if inFront { figure(plan, words.isLow ? ink.main : ink.ground, plan.isWide ? 12 : 9, plan.isWide ? 8 : 7) }
        split(edge, ink.number) { number(plan, value, sign, $0) }
        if !inFront { figure(plan, words.isLow ? ink.main : ink.ground, plan.isWide ? 12 : 9, plan.isWide ? 8 : 7) }
        if plan.isWide {
            name(plan)
            VStack(alignment: .leading, spacing: 1) {
                text(words.lead, 22, plan, ink.words)
                text(words.reset, 22, plan, ink.words)
                text([words.week, words.weekReset].filter { !$0.isEmpty }.joined(separator: " · "), 22, plan, ink.words, quiet: true)
            }
            .frame(maxWidth: plan.size.width * 0.24, alignment: .leading)
            .offset(x: max(26 * u, edges.leading), y: max(20 * u, edges.top) + max(20, 58 * u))
        } else {
            if !stands { ground }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    text(words.lead, 30, plan, ink.words)
                    text(words.reset, 19, plan, ink.words, quiet: true)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 0) {
                    text(words.week, 30, plan, ink.words)
                    text(words.weekReset, 19, plan, ink.words, quiet: true)
                }
            }
            .padding(.horizontal, 28 * u).padding(.bottom, 34 * u)
            .frame(width: plan.size.width, height: plan.size.height, alignment: .bottom)
        }
    }

    @ViewBuilder private func double(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit
        colour(back(.dots), plan)
        // What ends in a cut stands behind the slanted edge, the whole figure before it.
        let isBehind = picture?.isCut == true && !plan.isWide
        if isBehind { figure(plan, ink.ground, -8, 6) }
        if plan.isWide {
            AUVPosterCut(.left, 0.38, 0.52).fill(ink.ground.color)
        } else {
            AUVPosterCut(.below, 0.66, 0.53).fill(ink.ground.color)
        }
        if !isBehind { figure(plan, ink.deep, plan.isWide ? -10 : -8, plan.isWide ? 7 : 6) }
        if !plan.isWide, !isBehind {
            AUVPosterLetters(outline: Path(value)).stroke(ink.ground.color, style: StrokeStyle(lineWidth: 9 * u, lineJoin: .round))
                .frame(width: plan.number.width, height: plan.number.height).offset(x: plan.number.minX, y: plan.number.minY)
        }
        number(plan, value, sign, ink.number)
        if plan.isWide {
            name(plan)
            below(plan)
        } else {
            VStack(alignment: .leading, spacing: 5 * u) {
                bar(plan, width: 120 * u, height: 9 * u, ink.words.color.opacity(0.22)).padding(.bottom, 4 * u)
                text(oneLine, 26, plan, ink.words)
                text([words.week, words.weekReset].filter { !$0.isEmpty }.joined(separator: " · "), 19, plan, ink.words, quiet: true)
            }
            .frame(maxWidth: plan.size.width * 0.5, alignment: .leading)
            .modifier(AUVPosterRim(color: ink.ground.color, width: 1.6 * u))
            .padding(.leading, 24 * u).padding(.bottom, 40 * u)
            .frame(width: plan.size.width, height: plan.size.height, alignment: .bottomLeading)
        }
    }

    /// Under the number on a wide page: the level, and the two times.
    private func below(_ plan: AUVPosterPlan) -> some View {
        let u = plan.unit
        return VStack(alignment: .leading, spacing: 9 * u) {
            bar(plan, width: plan.size.width * 0.33, height: 11 * u, ink.words.color.opacity(0.22))
            HStack(spacing: 16 * u) {
                text(oneLine, 20, plan, ink.words)
                text([words.week, words.weekReset].filter { !$0.isEmpty }.joined(separator: " · "), 20, plan, ink.words, quiet: true)
            }
            .frame(maxWidth: plan.size.width * 0.37, alignment: .leading)
        }
        .offset(x: max(26 * u, edges.leading), y: plan.number.maxY + 18 * u)
    }

    @ViewBuilder private func panels(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height
        if plan.isWide {
            eyes(plan).clipShape(AUVPosterPanel((0.50, 0), (1, 0), (1, 0.23), (0.466, 0.31)))
            colour(back(.rays), plan, isPaper: true).clipShape(AUVPosterPanel((0.463, 0.326), (1, 0.246), (1, 1), (0.37, 1)))
            // Its head reaches into the panel above.
            figure(plan, ink.ground, -11, 8).clipShape(AUVPosterPanel((0.49, 0.10), (1, 0.02), (1, 1), (0.37, 1)))
            number(plan, value, sign, ink.plain)
            name(plan)
            below(plan)
        } else {
            eyes(plan).clipShape(AUVPosterPanel((0, 0), (1, 0), (1, 0.21), (0, 0.29)))
            colour(back(.rays), plan, isPaper: true).clipShape(AUVPosterPanel((0, 0.302), (1, 0.222), (1, 0.66), (0, 0.74)))
            let stands = picture?.isCut == false
            if !stands { figure(plan, ink.ground, -9, 7).clipShape(AUVPosterPanel((0, 0.17), (1, 0.09), (1, 0.66), (0, 0.74))) }
            ink.deep.color.clipShape(AUVPosterCut(.below, 0.752, 0.672))
            let middle = CGFloat(share) * 1.12 - 0.06, edge = AUVPosterCut(.left, middle + 0.2, middle - 0.06)
            ink.main.color.clipShape(edge).clipShape(AUVPosterCut(.below, 0.752, 0.672))
            // From head to sole, out of its panel and onto the edge of the next.
            if stands { figure(plan, ink.ground, -7, 5) }
            split(edge, words.isLow ? ink.paper : ink.plain) { number(plan, value, sign, $0) }
            split(edge, ink.paper) { color in
                VStack(alignment: .trailing, spacing: 1) {
                    text(words.lead, 25, plan, color)
                    text(words.reset, 25, plan, color)
                    text(words.week, 25, plan, color, quiet: true)
                }
                .frame(maxWidth: w * 0.36, alignment: .trailing)
                .padding(.trailing, 26 * u).padding(.bottom, 38 * u)
                .frame(width: w, height: h, alignment: .bottomTrailing)
            }
        }
    }

    @ViewBuilder private func eyes(_ plan: AUVPosterPlan) -> some View {
        let box = plan.isWide ? CGRect(x: 0.466, y: 0, width: 0.534, height: 0.31) : CGRect(x: 0, y: 0, width: 1, height: 0.29)
        let place = CGRect(x: box.minX * plan.size.width, y: 0, width: box.width * plan.size.width, height: box.height * plan.size.height)
        ZStack(alignment: .topLeading) {
            ink.main.color
            if let face, let eyes = AUVPosterStore.eyes(face, ratio: place.width / place.height) {
                AUVThemeStill(image: eyes, isLive: moves)
                    .frame(width: place.width, height: place.height).offset(x: place.minX)
                    .saturation(words.isOld ? 0.3 : 1)
            }
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
    }
}

/// Words a skirt or loose hair may pass behind keep a dark rim.
struct AUVPosterRim: ViewModifier {
    let color: Color, width: CGFloat
    func body(content: Content) -> some View {
        content.shadow(color: color, radius: 0, x: width, y: width).shadow(color: color, radius: 0, x: -width, y: -width)
            .shadow(color: color, radius: 0, x: width, y: -width).shadow(color: color, radius: 0, x: -width, y: width)
    }
}
