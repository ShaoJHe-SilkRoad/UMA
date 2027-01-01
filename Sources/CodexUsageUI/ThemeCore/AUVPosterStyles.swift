import SwiftUI

/// The styles laid out by `AUVPosterSheet`: each has its own way to show how
/// much is left, not only its own colours.
extension AUVPosterView {
    typealias Lettering = AUVPosterStore.Lettering

    /// The typeface of the figures; nil for the first three styles.
    var lettering: Lettering? {
        switch style {
        case .big, .double, .panels: nil
        case .cover: .dark
        case .quiet, .moon: .fine
        case .echo, .strips, .versus: .heavy
        case .pop, .build, .window: .block
        case .tube: .screen
        }
    }

    // MARK: Pieces

    private func font(_ type: Lettering, _ size: CGFloat, _ plan: AUVPosterPlan) -> Font {
        let size = max(13, size * plan.unit)
        return switch theme.textFont {
        case .system: Font(type.font(size))
        case .serif: .system(size: size, weight: .semibold, design: .serif)
        case .round: .system(size: size, weight: .semibold, design: .rounded)
        case .mono: .system(size: size * 0.9, weight: .semibold, design: .monospaced)
        }
    }

    private func line(_ text: String, _ size: CGFloat, _ type: Lettering?, _ plan: AUVPosterPlan, _ color: Color) -> some View {
        Text(verbatim: text).font(type.map { font($0, size, plan) } ?? (theme.textFont == .system ? .system(size: max(13, size * plan.unit), weight: .semibold) : font(.heavy, size, plan)))
            .monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5)
    }

    /// At a corner or an edge of the page, clear of an island and of round corners.
    private func put<Content: View>(_ plan: AUVPosterPlan, _ place: Alignment, _ x: CGFloat, _ y: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.leading, max(x * plan.unit, edges.leading)).padding(.trailing, max(x * plan.unit, edges.trailing))
            .padding(.top, place.vertical == .top ? max(y * plan.unit, edges.top + (edges.top > 0 ? 6 : 0)) : 0)
            .padding(.bottom, place.vertical == .bottom ? y * plan.unit : 0)
            .frame(width: plan.size.width, height: plan.size.height, alignment: place)
    }

    private var lead: String { [words.lead, words.reset].filter { !$0.isEmpty }.joined(separator: " · ") }
    private var week: String { [words.week, words.weekReset].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// Dark on paper, and red where the level is.
    private var figureInk: AUVThemeColor { words.isLow && theme.warns && !words.isOld ? ink.main : AUVThemeColor(hex: theme.poster.number) ?? ink.words }
    private var number: AUVThemeColor { words.isOld ? ink.paper.mixed(with: ink.ground, 0.24) : AUVThemeColor(hex: theme.poster.number) ?? .lch(0.985, 0.006, tone.hue) }

    /// An outline as large as its place allows, without being stretched.
    @ViewBuilder private func headline(_ text: String, _ type: Lettering, _ box: CGRect, _ color: AUVThemeColor, isLeading: Bool = true) -> some View {
        if !text.isEmpty {
            let path = AUVPosterStore.letters(text, type), own = path.boundingBoxOfPath
            let k = min(box.width / max(1, own.width), box.height / max(1, own.height))
            letters(path, CGRect(x: isLeading ? box.minX : box.maxX - own.width * k, y: box.minY, width: own.width * k, height: own.height * k), color)
        }
    }

    private func rim(_ path: CGPath, _ box: CGRect, _ color: AUVThemeColor, _ width: CGFloat) -> some View {
        AUVPosterLetters(outline: Path(path)).stroke(color.color, style: StrokeStyle(lineWidth: width, lineJoin: .round))
            .frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
    }

    /// The character, treated for this page.
    @ViewBuilder private func treated(_ plan: AUVPosterPlan, _ kind: AUVPosterTreat, dx: CGFloat = 0, dy: CGFloat = 0, room: CGFloat = 0, fine: CGFloat = 1) -> some View {
        if let picture, let made = AUVPosterStore.close(picture, plan, density: density * fine, kind, extra: room) {
            moving(made.picture, made.picture.id, made.picture.frames, made.box.offsetBy(dx: dx, dy: dy), plan, isLow: words.isLow, isOld: words.isOld)
        }
    }

    private func shade(_ plan: AUVPosterPlan, _ color: AUVThemeColor, high: CGFloat, full: CGFloat = 0.6, _ most: Double = 1) -> some View {
        LinearGradient(stops: [.init(color: color.color.opacity(0), location: 0), .init(color: color.color.opacity(most), location: full), .init(color: color.color.opacity(most), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(width: plan.size.width, height: high * plan.unit)
            .frame(width: plan.size.width, height: plan.size.height, alignment: .bottom)
    }

    // MARK: Cover

    @ViewBuilder func cover(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, dark = AUVThemeColor.lch(0.165, 0.014, tone.hue)
        let side = max((plan.isWide ? 24 : 14) * u, edges.leading, edges.trailing), top = max((plan.isWide ? 22 : 66) * u, edges.top + (edges.top > 0 ? 6 : 0))
        headline(words.name.uppercased(), .title, CGRect(x: side, y: top, width: w - side * 2, height: (plan.isWide ? 0.29 : 0.13) * plan.size.height), ink.main)
        treated(plan, .own)
        if plan.isWide {
            // Loose hair or a sleeve may pass behind them.
            rim(value, plan.number, ink.ground, 7 * u)
            if let sign, let box = plan.percent { rim(sign, box, ink.ground, 6 * u) }
            number(plan, value, sign, figureInk)
            put(plan, .bottomLeading, 30, 60) {
                VStack(alignment: .leading, spacing: 3 * u) {
                    ink.words.color.frame(width: 210 * u, height: max(1, 1.5 * u)).padding(.bottom, 8 * u)
                    line(words.lead, 23, .dark, plan, ink.words.color)
                    line(words.reset, 23, .dark, plan, ink.words.color)
                }
                .frame(maxWidth: w * 0.3, alignment: .leading)
                .modifier(AUVPosterRim(color: ink.ground.color, width: 1.4 * u))
            }
            put(plan, .topTrailing, 30, 212) {
                VStack(alignment: .trailing, spacing: 3 * u) {
                    line(words.week, 30, .dark, plan, ink.words.color)
                    line(words.weekReset, 19, .fine, plan, ink.words.color)
                }
                .frame(maxWidth: w * 0.2, alignment: .trailing)
            }
            put(plan, .bottomTrailing, 28, 24) {
                bars(plan, 112, 38, ink.words).padding(6 * u).background(ink.ground.color)
            }
        } else {
            shade(plan, dark, high: 350, full: picture?.isCut == true ? 0.42 : 0.72, picture?.isCut == true ? 0.98 : 0.9)
            number(plan, value, sign, .lch(words.isOld ? 0.88 : 0.985, 0.006, tone.hue))
            put(plan, .bottomTrailing, 24, 122) {
                VStack(alignment: .trailing, spacing: 2 * u) {
                    line(words.lead, 21, .dark, plan, .white)
                    line(words.reset, 21, .dark, plan, .white)
                }
                .frame(maxWidth: w * 0.38, alignment: .trailing)
            }
            put(plan, .bottom, 24, 50) {
                VStack(spacing: 10 * u) {
                    Color.white.opacity(0.6).frame(height: 1)
                    HStack(spacing: 12 * u) {
                        line(week, 19, .fine, plan, .white)
                        Spacer(minLength: 0)
                        bars(plan, 96, 44, AUVThemeColor(1, 1, 1))
                    }
                }
            }
        }
    }

    private func bars(_ plan: AUVPosterPlan, _ wide: CGFloat, _ high: CGFloat, _ color: AUVThemeColor) -> some View {
        ZStack(alignment: .leading) {
            AUVPosterBarcode().fill(color.color.opacity(0.26))
            AUVPosterBarcode().fill(color.color).mask(alignment: .leading) { Rectangle().frame(width: wide * plan.unit * share) }
        }
        .frame(width: wide * plan.unit, height: high * plan.unit)
    }

    // MARK: Quiet

    @ViewBuilder func quiet(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height, rule = AUVPosterPlan.line(plan.size, unit: u, top: edges.top), paper = ink.ground, dark = ink.words
        let x = max(rule.minX, edges.leading + 8 * u)
        // The shadow the figure throws on the paper.
        RadialGradient(colors: [dark.color.opacity(0.20), dark.color.opacity(0.08), .clear], center: .center, startRadius: 0, endRadius: w * 0.5)
            .frame(width: w, height: w).scaleEffect(x: 1, y: plan.isWide ? 0.62 : 0.8)
            .position(x: w * (plan.isWide ? 0.80 : 0.72), y: h * (plan.isWide ? 0.86 : 0.88))
        treated(plan, .inks([0.02, 0.30, 0.62, 0.86, 1, 1].map { dark.mixed(with: paper, $0).hex }))
        dark.color.opacity(0.32).frame(width: 1, height: rule.height).offset(x: x, y: rule.minY)
        ink.main.color.frame(width: max(3, 4 * u), height: rule.height * share).offset(x: x - 1.5 * u, y: rule.maxY - rule.height * share)
        number(plan, value, sign, figureInk)
        VStack(alignment: .leading, spacing: 5 * u) {
            line(lead, 17, .fine, plan, dark.color)
            line(week, 17, .fine, plan, dark.color)
        }
        .frame(width: w * (plan.isWide ? 0.3 : 0.44), alignment: .leading)
        .offset(x: plan.number.minX, y: plan.number.maxY + 16 * u)
        line(words.name, 28, .fine, plan, dark.color).kerning(28 * u * 0.3).fixedSize()
            .rotationEffect(.degrees(90), anchor: .topLeading)
            .offset(x: w - max(34 * u, edges.trailing), y: max((plan.isWide ? 48 : 96) * u, edges.top + (edges.top > 0 ? 20 : 0)))
    }

    // MARK: Echo

    @ViewBuilder func echo(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, count = 10, far = ink.main.lab
        // Towards a neighbouring hue, so that the steps can be told apart.
        let end = AUVThemeColor.lch(min(0.84, far.l + 0.14), max(0.10, hypot(far.a, far.b)) * (words.isOld ? 0.05 : 1), atan2(far.b, far.a) + (words.isLow ? 0.35 : 0.75)), off = ink.main.mixed(with: ink.ground, 0.80)
        if let picture, let outline = AUVPosterStore.outline(picture) {
            let step: CGFloat = (plan.isWide ? 0.083 : 0.114) * w, down: CGFloat = plan.isWide || picture.isCut ? 0 : 9 * u
            ForEach((1..<count).reversed(), id: \.self) { index in
                let left = AUVPosterPlan.step(share, index, of: count), k: CGFloat = plan.isWide ? 1 : 1 - CGFloat(index) * 0.03
                let color = off.mixed(with: ink.main.mixed(with: end, Double(index) / 9), left)
                let box = CGRect(x: plan.figure.midX - plan.figure.width * k / 2 - CGFloat(index) * step, y: plan.figure.minY + CGFloat(index) * down, width: plan.figure.width * k, height: plan.figure.height * k)
                ForEach([false, true], id: \.self) { isFront in
                    Image(decorative: outline, scale: 1).renderingMode(.template).resizable().interpolation(.high)
                        .foregroundStyle(isFront ? color.color : ink.ground.color)
                        .scaleEffect(x: picture.isTurned ? -1 : 1).rotationEffect(.degrees(plan.tilt))
                        .frame(width: box.width, height: box.height).offset(x: box.minX - (isFront ? 0 : 5 * u), y: box.minY)
                }
            }
        }
        // Its feet are to be seen: what darkens the page for the number is behind it.
        let stands = !plan.isWide && picture?.isCut == false
        if !stands { treated(plan, .own) }
        if plan.isWide {
            LinearGradient(colors: [ink.ground.color.opacity(0.94), ink.ground.color.opacity(0)], startPoint: .leading, endPoint: UnitPoint(x: 0.62, y: 0.5))
                .mask { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45)) }
                .frame(width: w, height: 270 * u).frame(width: w, height: plan.size.height, alignment: .bottom)
        } else {
            shade(plan, ink.ground, high: 270, full: 0.55)
        }
        if stands { treated(plan, .own) }
        rim(value, plan.number, ink.ground, 12 * u)
        number(plan, value, sign, number)
        headline(words.name, .heavy, CGRect(x: max(26 * u, edges.leading), y: max((plan.isWide ? 26 : 74) * u, edges.top + (edges.top > 0 ? 12 : 0)), width: w * 0.5, height: 30 * u), number)
        if plan.isWide {
            put(plan, .bottomLeading, 28, 42) { HStack(spacing: 20 * u) { line(lead, 19, nil, plan, ink.words.color); line(week, 19, nil, plan, ink.words.color) } }
        } else {
            put(plan, .bottomLeading, 26, 32) {
                HStack { line(lead, 18, nil, plan, ink.words.color); Spacer(minLength: 12); line(week, 18, nil, plan, ink.words.color) }.frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Strips

    @ViewBuilder func strips(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, count = 10, gap = (plan.isWide ? 5 : 3) / w * u, wide = (1 - gap * CGFloat(count - 1)) / CGFloat(count)
        let moved: [CGFloat] = [0, -22, 14, -8, 26, -16, 8, -26, 18, -12], off = ink.main.mixed(with: ink.ground, 0.90)
        let dark = [0.02, 0.12, 0.22, 0.34, 0.47, 0.60].map { ink.ground.mixed(with: ink.main, $0).hex }
        ForEach(0..<count, id: \.self) { index in
            let left = CGFloat(AUVPosterPlan.step(share, index, of: count)), x = CGFloat(index) * (wide + gap), dy = moved[index] * u
            if left < 1 {
                ZStack(alignment: .topLeading) { off.color; treated(plan, .inks(dark), dy: dy, room: 28 * u, fine: 0.6) }.clipShape(AUVPosterBox(x, 0, wide, 1))
            }
            if left > 0 {
                ZStack(alignment: .topLeading) { ink.main.color; treated(plan, .own, dy: dy, room: 28 * u) }.clipShape(AUVPosterBox(x, 0, wide * left, 1))
            }
        }
        shade(plan, ink.ground, high: plan.isWide ? 330 : 310, full: 0.62, 0.88)
        number(plan, value, sign, number)
        put(plan, .bottomTrailing, 26, plan.isWide ? 40 : 40) {
            VStack(alignment: .trailing, spacing: 8 * u) {
                line(words.name, 36, .heavy, plan, ink.words.color)
                HStack(spacing: 12 * u) { line(lead, 19, nil, plan, ink.words.color); Spacer(minLength: 0); line(week, 19, nil, plan, ink.words.color) }
            }
        }
    }

    // MARK: Pop

    @ViewBuilder func pop(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height, cells = AUVPosterPlan.popCells(isWide: plan.isWide), hole = AUVPosterPlan.popNumber(isWide: plan.isWide), dark = AUVThemeColor.lch(0.165, 0.014, tone.hue)
        if let face, let first = cells.first {
            let ratio = first.width * w / (first.height * h), side = Int(max(first.width * w, first.height * h) * density / 60 + 1) * 60
            let lit = AUVPosterStore.tiles(face, ratio: ratio, side: side, schemes: schemes(cells.count))
            let blank = AUVPosterStore.tiles(face, ratio: ratio, side: side, schemes: Array(repeating: [0, 0.13, 0.08, 0.05, 0].map { ink.ground.mixed(with: ink.words, $0).hex }, count: 4))
            ForEach(cells.indices, id: \.self) { index in
                let cell = cells[index], left = CGFloat(AUVPosterPlan.step(share, index, of: cells.count))
                if left < 1, !blank.isEmpty { tile(blank[index % blank.count], cell, plan) }
                if left > 0, !lit.isEmpty { tile(lit[index % lit.count], cell, plan).clipShape(AUVPosterBox(cell.minX, cell.minY, cell.width * left, cell.height)) }
            }
        }
        dark.color.frame(width: hole.width * w + 1, height: hole.height * h + 1).offset(x: hole.minX * w, y: hole.minY * h)
        letters(value, plan.number, words.isOld ? ink.number : AUVThemeColor(hex: theme.poster.number) ?? AUVThemeColor(1, 1, 1))
        if let sign, let box = plan.percent { letters(sign, box, ink.isMainLight || ink.main.luminance > 0.12 ? ink.main : ink.main.mixed(with: AUVThemeColor(1, 1, 1), 0.35)) }
        HStack(spacing: 14 * u) { line(words.name, 16, nil, plan, .white); line(lead, 16, nil, plan, .white); line(week, 16, nil, plan, .white) }
            .padding(.horizontal, 14 * u)
            .frame(width: hole.width * w, height: hole.height * h * 0.28)
            .offset(x: hole.minX * w, y: (hole.maxY - hole.height * 0.29) * h)
    }

    /// Paper first, then the inks from dark to light. One is the character's own.
    private func schemes(_ count: Int) -> [[String]] {
        let lab = ink.main.lab, turn = atan2(lab.b, lab.a)
        var all = [
            [AUVThemeColor.lch(0.86, 0.15, turn + 0.9).hex, AUVThemeColor.lch(0.20, 0.04, turn).hex, ink.main.hex, AUVThemeColor.lch(0.85, 0.12, turn + 0.5).hex, "#fff6e6"],
            ["#00c2b2", "#1b1464", "#ff4fa0", "#ffd1e6", "#fff6fb"], ["#ff7ab8", "#3a0d2e", "#00a88f", "#b8f0d8", "#f7fff6"], ["#3f7bff", "#5a0f0f", "#ff8a3d", "#ffe39a", "#fffbe6"],
            ["#ff5a36", "#0b2a4a", "#3f7bff", "#bcd4ff", "#f3f8ff"], ["#b7e34b", "#14342b", "#ff5a4f", "#ffc9ad", "#fff4ea"],
        ]
        if words.isOld { all = all.map { $0.map { hex in let l = AUVThemeColor(hex: hex)?.lab.l ?? 0.5; return AUVThemeColor.lch(l * 0.8, 0.006, tone.hue).hex } } }
        return (0..<count).map { all[$0 % all.count] }
    }

    private func tile(_ image: CGImage, _ cell: CGRect, _ plan: AUVPosterPlan) -> some View {
        AUVThemeStill(image: image, isLive: moves)
            .frame(width: cell.width * plan.size.width + 0.5, height: cell.height * plan.size.height + 0.5)
            .offset(x: cell.minX * plan.size.width, y: cell.minY * plan.size.height)
            .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
    }

    // MARK: Construct

    @ViewBuilder func build(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height, paper = ink.ground, dark = ink.words, wide = plan.isWide
        let r = wide ? min(270 * u, h * 0.44) : 236 * u, at = wide ? CGPoint(x: 0.62 * w, y: 0.454 * h) : CGPoint(x: 0.56 * w, y: 0.426 * h)
        let disc = CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)
        (wide ? AUVPosterPanel((0, 1), (0, 0.62), (1, 0.02), (1, 0.20)) : AUVPosterPanel((0, 0.80), (0, 0.70), (1, 0.17), (1, 0.31))).fill(dark.color)
        Group {
            Circle().fill(paper.color)
            AUVPosterPie(share: share, from: -24).fill(ink.main.color)
            Circle().strokeBorder(dark.color, lineWidth: 5 * u)
            Circle().inset(by: 26 * u).stroke(dark.color, lineWidth: 1.5 * u)
        }
        .frame(width: disc.width, height: disc.height).offset(x: disc.minX, y: disc.minY)
        treated(plan, .inks([0, 0, 0.32, 0.72, 0.97, 1, 1].enumerated().map { $0.offset > 4 ? paper.mixed(with: AUVThemeColor(1, 1, 1), 0.6).hex : dark.mixed(with: paper, $0.element).hex }))
        if wide {
            AUVPosterPanel((0.58, 1), (0.60, 0.949), (1, 0.949), (1, 1)).fill(dark.color)
            AUVPosterPanel((0, 1), (0.62, 1), (0.45, 0.555), (0, 0.50)).fill(ink.main.color)
        } else {
            AUVPosterPanel((0, 0.68), (1, 0.80), (1, 0.815), (0, 0.695)).fill(dark.color)
            AUVPosterPanel((0, 0.692), (1, 0.812), (1, 1), (0, 1)).fill(ink.main.color)
        }
        let over = ink.isMainLight ? AUVThemeColor.lch(0.165, 0.014, tone.hue) : AUVThemeColor(hex: theme.poster.number) ?? .lch(0.95, 0.02, 1.45)
        letters(value, plan.number, over)
        if let sign, let box = plan.percent { letters(sign, box, ink.isMainLight ? over : .lch(0.165, 0.014, tone.hue)) }
        headline(words.name.uppercased(), .block, CGRect(x: max((wide ? 26 : 22) * u, edges.leading), y: max((wide ? 28 : 78) * u, edges.top + (edges.top > 0 ? 16 : 0)), width: w * (wide ? 0.34 : 0.62), height: (wide ? 86 : 74) * u), dark)
        put(plan, .bottomLeading, wide ? 28 : 24, wide ? 26 : 30) {
            HStack(spacing: 18 * u) {
                line(lead, wide ? 20 : 18, nil, plan, over.color)
                if !wide { Spacer(minLength: 0) }
                line(week, wide ? 20 : 18, nil, plan, over.color)
            }
            .frame(maxWidth: wide ? w * 0.5 : .infinity, alignment: .leading)
        }
    }

    // MARK: Old TV

    @ViewBuilder func tube(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height, wide = plan.isWide, high = (wide ? 92 : 104) * u, lab = ink.main.lab, hue = atan2(lab.b, lab.a), much = min(1, hypot(lab.a, lab.b) / 0.12)
        ZStack {
            AUVThemeColor.lch(0.17, 0.05 * much, hue).color
            RadialGradient(colors: [AUVThemeColor.lch(0.38, 0.13 * much, hue).color, AUVThemeColor.lch(0.17, 0.05 * much, hue).color], center: UnitPoint(x: 0.6, y: 0.4), startRadius: 0, endRadius: max(w, h) * 0.62)
        }
        treated(plan, .tube(shift: Int(9 * u / max(1, plan.figure.height) * 1000), tears: tears(plan)))
        AUVPosterScan(step: max(3, 4 * u)).fill(Color.black.opacity(0.30))
        // White clothes would run into the figures.
        shade(plan, AUVThemeColor.lch(0.13, 0.05 * much, hue), high: wide ? 330 : 380, full: 0.62, 0.62)
        // The whole test picture, dark where it has been used.
        let colours = ["#f2f2f2", "#f5e663", "#4fe3e8", "#54e06a", "#e65be0", "#f0464f", "#4a5cf0", "#ff9a4a", "#9be35a", "#c9c9d6"]
        ZStack(alignment: .leading) {
            Color(cgColor: AUVThemeColor(hex: "#0b0a10")!.cg())
            HStack(spacing: 0) { ForEach(colours, id: \.self) { hex in AUVThemeColor(hex: hex)?.color } }
                .saturation(words.isOld ? 0 : 1)
                .mask(alignment: .leading) { Rectangle().frame(width: w * share) }
            AUVPosterScan(step: max(3, 4 * u)).fill(Color.black.opacity(0.20))
        }
        .frame(width: w, height: high).offset(y: h - high)
        RadialGradient(colors: [.clear, .clear, .black.opacity(0.62)], center: .center, startRadius: 0, endRadius: hypot(w, h) * 0.56)
        ZStack(alignment: .topLeading) {
            put(plan, .top, wide ? 30 : 28, wide ? 28 : 72) {
                HStack { line("▶ " + words.name.uppercased(), 22, .screen, plan, .white); Spacer(minLength: 10); line(words.lead, 22, .screen, plan, .white) }
            }
            number(plan, value, sign, number)
            HStack(spacing: 20 * u) { line(words.reset, 18, .screen, plan, .white); line(week, 18, .screen, plan, .white) }
                .frame(width: w - max((wide ? 32 : 26) * u, edges.leading) * 2, alignment: .leading)
                .offset(x: max((wide ? 32 : 26) * u, edges.leading), y: h - high - 40 * u)
        }
        .shadow(color: Color(red: 1, green: 0.16, blue: 0.33).opacity(0.55), radius: 0, x: 2 * u)
        .shadow(color: Color(red: 0.13, green: 0.88, blue: 1).opacity(0.55), radius: 0, x: -2 * u)
    }

    /// The lines that slipped, where they are on the page.
    private func tears(_ plan: AUVPosterPlan) -> [AUVPosterTreat.Tear] {
        let all: [(CGFloat, CGFloat, CGFloat)] = plan.isWide ? [(0.296, 0.021, 38), (0.655, 0.039, -46), (0.712, 0.009, 60)] : [(0.343, 0.016, 38), (0.595, 0.030, -46), (0.636, 0.007, 60)]
        func part(_ v: CGFloat) -> Int { Int((v / max(1, plan.figure.height) * 1000).rounded()) }
        return all.map { .init(from: part($0.0 * plan.size.height - plan.figure.minY), high: max(1, part($0.1 * plan.size.height)), by: part($0.2 * plan.unit)) }
    }

    // MARK: Versus

    @ViewBuilder func versus(_ plan: AUVPosterPlan, _ value: CGPath) -> some View {
        let u = plan.unit, w = plan.size.width, wide = plan.isWide
        let second = rival.map { AUVPosterInk($0.theme, tone: $0.tone, isLow: $0.words.isLow, isOld: $0.words.isOld) }
        // Two of much the same colour are told apart by how deep it is.
        let other = second.map { near($0.main, ink.main) ? $0.deep : $0.main } ?? ink.deep
        let one = wide ? AUVPosterPanel((0, 0), (0.56, 0), (0.40, 1), (0, 1)) : AUVPosterPanel((0, 0), (1, 0), (1, 0.43), (0, 0.55))
        let two = wide ? AUVPosterPanel((0.56, 0), (1, 0), (1, 1), (0.40, 1)) : AUVPosterPanel((0, 0.55), (1, 0.43), (1, 1), (0, 1))
        half(plan, picture, ink.main, isLow: words.isLow, isOld: words.isOld).clipShape(one)
        if let rival, let picture = rival.picture {
            let shape = AUVPosterStore.shape(picture, face: rival.face)
            let place = AUVPosterPlan(.versus, size: plan.size, top: edges.top, left: edges.leading, right: edges.trailing, ratio: 1, percentRatio: nil, shape: shape, own: .init(), isRival: true)
            half(place, picture, other, isLow: rival.words.isLow, isOld: rival.words.isOld).clipShape(two)
        } else {
            half(plan, nil, other, isLow: false, isOld: words.isOld).clipShape(two)
        }
        (wide ? AUVPosterPanel((0.555, 0), (0.566, 0), (0.406, 1), (0.395, 1)) : AUVPosterPanel((0, 0.546), (1, 0.426), (1, 0.436), (0, 0.556))).fill(.white)
        if wide { shade(plan, AUVThemeColor(0, 0, 0), high: 210, full: 1, 0.72) }
        side(plan, words, isRival: false)
        // Alone, 5H meets its own week.
        if let rival { side(plan, rival.words, isRival: true) }
        else if let share = words.weekShare { side(plan, Words(name: "7D", value: "\(Int((share * 100).rounded()))", lead: words.weekReset, share: share, isOld: words.isOld), isRival: true) }
        if rival != nil || words.weekShare != nil {
            let versus = AUVPosterStore.letters("VS", .block), own = versus.boundingBoxOfPath, high = (wide ? 100 : 58) * u, box = CGRect(x: (wide ? 0.48 : 0.66) * w - high * own.width / own.height / 2, y: (wide ? 0.42 : 0.456) * plan.size.height, width: high * own.width / own.height, height: high)
            ZStack(alignment: .topLeading) { rim(versus, box, AUVThemeColor(0, 0, 0), (wide ? 18 : 13) * u); letters(versus, box, AUVThemeColor(1, 1, 1)) }
                .frame(width: w, height: plan.size.height, alignment: .topLeading)
                .rotationEffect(.degrees(-8), anchor: UnitPoint(x: box.midX / w, y: box.midY / plan.size.height))
        }
    }

    private func near(_ a: AUVThemeColor, _ b: AUVThemeColor) -> Bool { let a = a.lab, b = b.lab; return hypot(a.a - b.a, a.b - b.b) < 0.06 && abs(a.l - b.l) < 0.1 }

    private func half(_ plan: AUVPosterPlan, _ picture: AUVPosterPicture?, _ color: AUVThemeColor, isLow: Bool, isOld: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            color.color
            AUVPosterStripes(step: 13 * plan.unit, turn: plan.isWide ? 106 : 163).stroke(color.mixed(with: AUVThemeColor(0, 0, 0), 0.24).color, lineWidth: 1.6 * plan.unit)
            if let picture, let made = AUVPosterStore.close(picture, plan, density: density, .own) {
                if let outline = AUVPosterStore.outline(picture) {
                    Image(decorative: outline, scale: 1).renderingMode(.template).resizable().interpolation(.high).foregroundStyle(AUVThemeColor.lch(0.165, 0.014, tone.hue).color)
                        .scaleEffect(x: picture.isTurned ? -1 : 1).rotationEffect(.degrees(plan.tilt))
                        .frame(width: plan.figure.width, height: plan.figure.height).offset(x: plan.figure.minX + 11 * plan.unit, y: plan.figure.minY + 8 * plan.unit)
                }
                moving(made.picture, made.picture.id, made.picture.frames, made.box, plan, isLow: isLow, isOld: isOld)
            }
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading).clipped()
    }

    /// One agent's bar, name, figure and times.
    @ViewBuilder private func side(_ plan: AUVPosterPlan, _ words: Words, isRival: Bool) -> some View {
        let u = plan.unit, w = plan.size.width, wide = plan.isWide, black = AUVThemeColor(0, 0, 0), white = AUVThemeColor(1, 1, 1)
        let path = AUVPosterStore.letters(words.value, theme, .heavy), own = path.boundingBoxOfPath
        let box = AUVPosterPlan(.versus, size: plan.size, top: edges.top, left: edges.leading, right: edges.trailing, ratio: own.width / max(1, own.height), percentRatio: nil, shape: nil, own: theme.poster, isRival: isRival).number
        rim(path, box, black, 13 * u)
        letters(path, box, words.isOld ? .lch(0.80, 0.004, 0) : white)
        let long = wide ? min(w * 0.44, w / 2 - max(28 * u, edges.leading, edges.trailing) - 18 * u) : 232 * u, high = (wide ? 26 : 22) * u, share = CGFloat(min(1, max(0, words.share ?? 0)))
        let empties = wide ? !isRival : isRival
        let bar = ZStack(alignment: empties ? .trailing : .leading) {
            Color.black.opacity(0.6)
            (words.isOld ? AUVThemeColor.lch(0.72, 0.004, 0) : words.isLow ? AUVThemeColor.lch(0.60, 0.23, 0.42) : AUVThemeColor.lch(0.88, 0.16, 1.55)).color.frame(width: long * share)
            LinearGradient(colors: [.white.opacity(0.42), .clear], startPoint: .top, endPoint: .center)
        }
        .frame(width: long, height: high).overlay { Rectangle().strokeBorder(.white, lineWidth: max(2, 3 * u)) }
        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.32, d: 1, tx: 0.16 * high, ty: 0))
        let name = AUVPosterName(text: words.name, size: max(14, 32 * u))
        if wide {
            put(plan, isRival ? .topTrailing : .topLeading, 28, 26) {
                VStack(alignment: isRival ? .trailing : .leading, spacing: 8 * u) { bar; name }
            }
            put(plan, isRival ? .bottomTrailing : .bottomLeading, 30, 24) {
                HStack(spacing: 14 * u) {
                    line([words.lead, words.reset].filter { !$0.isEmpty }.joined(separator: " · "), 17, nil, plan, .white)
                    line(words.week, 17, nil, plan, .white)
                }
                .frame(maxWidth: w * (isRival ? 0.44 : 0.36), alignment: isRival ? .trailing : .leading)
            }
        } else {
            let times = line([words.lead, words.reset].filter { !$0.isEmpty }.joined(separator: " · "), 15, nil, plan, .white).modifier(AUVPosterRim(color: .black, width: 1.1 * u))
            put(plan, isRival ? .bottomTrailing : .topLeading, 24, isRival ? 58 : 70) {
                VStack(alignment: isRival ? .trailing : .leading, spacing: 7 * u) {
                    if isRival { times; name; bar } else { bar; name; times }
                }
            }
        }
    }

    // MARK: Window

    @ViewBuilder func window(_ plan: AUVPosterPlan) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height
        let glyphs = AUVPosterStack(texts: AUVPosterStack.rows(words.value, isWide: plan.isWide).map { Path(AUVPosterStore.letters($0, theme, .block)) }, box: plan.number, gap: 12 * u)
        let all = glyphs.path(in: CGRect(origin: .zero, size: plan.size)).boundingRect, dark = ink.ground, mark = all.maxY - all.height * CGFloat(share)
        treated(plan, .inks([0.02, 0.07, 0.15, 0.22, 0.30].map { dark.mixed(with: ink.main, $0).hex }), fine: 0.6)
        ZStack(alignment: .topLeading) {
            dark.mixed(with: ink.main, 0.34).color
            treated(plan, .inks([dark.mixed(with: ink.main, 0.16), dark.mixed(with: ink.main, 0.46), ink.main.mixed(with: dark, 0.22), ink.main.mixed(with: ink.paper, 0.16), ink.main.mixed(with: ink.paper, 0.42)].map(\.hex)), fine: 0.6)
        }
        .clipShape(glyphs)
        ZStack(alignment: .topLeading) { ink.main.color; treated(plan, .own) }
            .clipShape(glyphs).clipShape(AUVPosterBox(0, mark / h, 1, 1 - mark / h))
        glyphs.stroke(ink.main.color, lineWidth: 2.5 * u)
        shade(plan, dark, high: 120, full: 0.5, 0.85)
        put(plan, .bottom, 26, plan.isWide ? 30 : 34) {
            HStack(alignment: .lastTextBaseline, spacing: 16 * u) {
                line(words.name, 32, .heavy, plan, ink.words.color)
                Spacer(minLength: 0)
                if plan.isWide {
                    line(words.value + words.sign, 20, nil, plan, ink.words.color); line(lead, 20, nil, plan, ink.words.color); line(week, 20, nil, plan, ink.words.color)
                } else {
                    VStack(alignment: .trailing, spacing: 3 * u) { line([words.value + words.sign, lead].joined(separator: "　"), 16, nil, plan, ink.words.color); line(week, 16, nil, plan, ink.words.color) }
                }
            }
        }
    }

    // MARK: Moon

    @ViewBuilder func moon(_ plan: AUVPosterPlan, _ value: CGPath, _ sign: CGPath?) -> some View {
        let u = plan.unit, w = plan.size.width, h = plan.size.height, wide = plan.isWide, r = wide ? min(262 * u, h * 0.42) : 232 * u, at = wide ? CGPoint(x: 0.64 * w, y: 0.463 * h) : CGPoint(x: 0.5 * w, y: 0.40 * h)
        let lab = ink.main.lab, hue = atan2(lab.b, lab.a), much = min(1, hypot(lab.a, lab.b) / 0.10), night = ink.ground, light = AUVThemeColor.lch(0.95, 0.035 * much, hue)
        LinearGradient(colors: [night.color, night.mixed(with: ink.main, 0.10).color, night.mixed(with: ink.main, 0.20).color], startPoint: .top, endPoint: .bottom)
        RadialGradient(colors: [ink.main.color.opacity(0.42 * (0.35 + 0.65 * share)), ink.main.color.opacity(0)], center: .center, startRadius: r * 0.6, endRadius: r * 1.7)
            .frame(width: r * 3.4, height: r * 3.4).position(at)
        ZStack {
            Circle().fill(night.mixed(with: ink.main, 0.09).color)
            AUVPosterPhase(share: share).fill(RadialGradient(colors: [.white, light.mixed(with: ink.main, 0.18).color], center: UnitPoint(x: 0.62, y: 0.40), startRadius: 0, endRadius: r * 1.5))
        }
        .rotationEffect(.degrees(-18)).frame(width: r * 2, height: r * 2).position(at)
        let stands = !wide && picture?.isCut == false
        if !stands { treated(plan, .glow(light.hex, night.mixed(with: ink.main, 0.35).hex)) }
        shade(plan, night, high: wide ? 250 : 350, full: 0.72, 0.96)
        if stands { treated(plan, .glow(light.hex, night.mixed(with: ink.main, 0.35).hex)) }
        number(plan, value, sign, words.isLow && !words.isOld ? ink.number : theme.poster.number.isEmpty ? light : number)
        if wide {
            put(plan, .topLeading, 34, 26) { line(words.name, 32, .fine, plan, light.color) }
            put(plan, .bottomLeading, 36, 48) { HStack(spacing: 26 * u) { line(lead, 19, .fine, plan, light.color); line(week, 19, .fine, plan, light.color) } }
        } else {
            put(plan, .top, 24, 66) { line(words.name, 26, .fine, plan, light.color) }
            put(plan, .bottom, 24, 62) { HStack(spacing: 26 * u) { line(lead, 18, .fine, plan, light.color); line(week, 18, .fine, plan, light.color) } }
        }
    }
}

/// White letters with a black edge, as a fighting game has them.
private struct AUVPosterName: View {
    let text: String, size: CGFloat
    var body: some View {
        if !text.isEmpty {
            let path = AUVPosterStore.letters(text, .heavy), box = path.boundingBoxOfPath, k = size * 0.8 / 160
            ZStack {
                AUVPosterLetters(outline: Path(path)).stroke(.black, style: StrokeStyle(lineWidth: size * 0.2, lineJoin: .round))
                AUVPosterLetters(outline: Path(path)).fill(.white)
            }
            .frame(width: box.width * k, height: box.height * k)
        }
    }
}

// MARK: - Shapes

/// A part of the page, in parts of it.
struct AUVPosterBox: Shape {
    var x, y, w, h: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { (self.x, self.y, self.w, self.h) = (x, y, w, h) }
    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(x, y), .init(w, h)) }
        set { (x, y, w, h) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
    }
    nonisolated func path(in rect: CGRect) -> Path { Path(CGRect(x: x * rect.width, y: y * rect.height, width: max(0, w * rect.width), height: max(0, h * rect.height))) }
}

/// A slice of a circle, clockwise from a slant.
struct AUVPosterPie: Shape {
    var share: Double
    let from: Double
    nonisolated var animatableData: Double { get { share } set { share = newValue } }
    nonisolated func path(in rect: CGRect) -> Path {
        guard share < 0.999 else { return Path(ellipseIn: rect) }
        let at = CGPoint(x: rect.midX, y: rect.midY)
        return Path { path in
            path.move(to: at)
            path.addArc(center: at, radius: rect.width / 2, startAngle: .degrees(from - 90), endAngle: .degrees(from - 90 + 360 * max(0, share)), clockwise: false)
            path.closeSubpath()
        }
    }
}

/// The lit part of a moon; `share` of its disc.
struct AUVPosterPhase: Shape {
    var share: Double
    nonisolated var animatableData: Double { get { share } set { share = newValue } }
    nonisolated func path(in rect: CGRect) -> Path {
        let r = rect.width / 2, k = CGFloat(1 - 2 * min(1, max(0, share))), steps = 60
        return Path { path in
            // Down the lit side, and back along the border of the shade.
            for step in 0...steps {
                let turn = CGFloat(step) / CGFloat(steps) * .pi, point = CGPoint(x: rect.midX + r * sin(turn), y: rect.midY - r * cos(turn))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            for step in (0...steps).reversed() {
                let turn = CGFloat(step) / CGFloat(steps) * .pi
                path.addLine(to: CGPoint(x: rect.midX + r * k * sin(turn), y: rect.midY - r * cos(turn)))
            }
            path.closeSubpath()
        }
    }
}

struct AUVPosterBarcode: Shape {
    static let widths = [2, 1, 3, 1, 1, 2, 1, 3, 2, 1, 1, 3, 1, 2, 1, 1, 2, 3, 1, 2, 1, 1, 3, 1, 2, 2, 1, 1, 3, 1, 1, 2, 1, 2]
    nonisolated func path(in rect: CGRect) -> Path {
        let all = CGFloat(Self.widths.reduce(0, +) + Self.widths.count - 1)
        return Path { path in
            var x: CGFloat = 0
            for wide in Self.widths { path.addRect(CGRect(x: x / all * rect.width, y: 0, width: CGFloat(wide) / all * rect.width, height: rect.height)); x += CGFloat(wide) + 1 }
        }
    }
}

/// The dark lines between those of a screen.
struct AUVPosterScan: Shape {
    let step: CGFloat
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in for y in stride(from: step / 2, to: rect.height, by: step) { path.addRect(CGRect(x: 0, y: y, width: rect.width, height: step / 2)) } }
    }
}

struct AUVPosterStripes: Shape {
    let step: CGFloat
    /// The way they run, in degrees.
    let turn: Double
    nonisolated func path(in rect: CGRect) -> Path {
        let a = turn * .pi / 180, along = CGPoint(x: cos(a), y: sin(a)), across = CGPoint(x: -along.y, y: along.x), far = rect.width + rect.height
        return Path { path in
            for d in stride(from: -far, through: far, by: max(2, step)) {
                let at = CGPoint(x: rect.midX + across.x * d, y: rect.midY + across.y * d)
                path.move(to: CGPoint(x: at.x - along.x * far, y: at.y - along.y * far))
                path.addLine(to: CGPoint(x: at.x + along.x * far, y: at.y + along.y * far))
            }
        }
    }
}

/// Figures over each other, or in one line, as large as there is room.
struct AUVPosterStack: Shape {
    let texts: [Path]
    let box: CGRect
    let gap: CGFloat

    /// Upright, up to three stand one over the other, more in two rows.
    static func rows(_ text: String, isWide: Bool) -> [String] {
        let all = Array(text)
        guard !isWide, all.count > 1 else { return [text] }
        if all.count <= 3 { return all.map(String.init) }
        let half = (all.count + 1) / 2
        return [String(all[..<half]), String(all[half...])]
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let sizes = texts.map(\.boundingRect), high = (box.height - gap * CGFloat(texts.count - 1)) / CGFloat(max(1, texts.count))
        let scales = sizes.map { min(high / max(1, $0.height), box.width / max(1, $0.width)) }
        let whole = zip(sizes, scales).reduce(0) { $0 + $1.0.height * $1.1 } + gap * CGFloat(max(0, texts.count - 1))
        var y = box.minY + (box.height - whole) / 2, out = Path()
        for (text, (size, k)) in zip(texts, zip(sizes, scales)) {
            out.addPath(text.applying(CGAffineTransform(translationX: box.midX - size.width * k / 2 - size.minX * k, y: y - size.minY * k).scaledBy(x: k, y: k)))
            y += size.height * k + gap
        }
        return out
    }
}
