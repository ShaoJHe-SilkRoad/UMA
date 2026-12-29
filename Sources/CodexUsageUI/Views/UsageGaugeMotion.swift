import SwiftUI

/// How a card gets from one reading to the next. A pure function of time, so
/// the same motion can be played, tested and filmed frame by frame.
public struct UsageGaugeMotion: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The allowance came back: the level rushes up to its new place.
        case refill
        /// An ordinary change: the level slides there.
        case slide
        /// Read again and found the same: a light passes over the card.
        case glint
    }

    public let from: UsageGaugeReading
    public let to: UsageGaugeReading
    public let look: AUVLook
    public let kind: Kind

    /// Nil where there is nothing to move: no level, another kind of
    /// reading, or the same share as before.
    public init?(from: UsageGaugeReading, to: UsageGaugeReading, look: AUVLook = .current) {
        guard from.lead == to.lead, !to.isOutdated,
              let old = from.primary?.remainingPercent, let new = to.primary?.remainingPercent else { return nil }
        let bar = abs((from.secondary?.remainingPercent ?? 0) - (to.secondary?.remainingPercent ?? 0))
        guard abs(new - old) >= 0.5 || bar >= 0.5 else { return nil }
        self.from = from
        self.to = to
        self.look = look
        let barRise = (to.secondary?.remainingPercent ?? 0) - (from.secondary?.remainingPercent ?? 0)
        kind = Self.isRefill(primary: new - old, secondary: barRise) ? .refill : .slide
    }

    /// From this many points up the allowance came back.
    static let refillRise = 15.0
    /// The week may come back while the five hours are already full.
    static func isRefill(primary: Double, secondary: Double) -> Bool {
        primary >= refillRise || (secondary >= refillRise && primary >= -0.5)
    }

    /// The reading stays; only the light passes.
    static func glint(over reading: UsageGaugeReading, look: AUVLook = .current) -> Self? {
        guard !reading.isOutdated, reading.lead != .unavailable else { return nil }
        return Self(from: reading, to: reading, look: look, kind: .glint)
    }

    private init(from: UsageGaugeReading, to: UsageGaugeReading, look: AUVLook, kind: Kind) {
        self.from = from
        self.to = to
        self.look = look
        self.kind = kind
    }

    public var duration: Double {
        switch (kind, look) {
        case (.refill, .standard): 1.35
        case (.refill, .wabiSabi): 1.7
        case (.refill, .brutalist): 1.0
        case (.glint, _): 0.7
        case (.slide, .brutalist): 0.3
        case (.slide, _): 0.5
        }
    }

    /// What the card shows `seconds` after the change; nil once it is over.
    public func moment(at seconds: Double) -> UsageGaugeMoment? {
        guard seconds < duration else { return nil }
        let t = max(0, seconds)
        let share = progress(t)
        return UsageGaugeMoment(kind: kind, look: look, seconds: t, share: share,
                                reading: reading(at: share), motion: self)
    }

    /// How much of the way the level has gone.
    private func progress(_ t: Double) -> Double {
        switch (kind, look) {
        case (.refill, .standard): Self.easeOut(t / 0.85, 2.4)
        case (.refill, .wabiSabi): Self.easeOut(t / 1.2, 2.0)
        case (.refill, .brutalist): min(1, (t / Self.stamp).rounded(.down) / Self.stamps)
        case (.glint, _): 1
        case (.slide, .brutalist): min(1, (t / 0.09).rounded(.down) / 3)
        case (.slide, _): Self.easeInOut(t / duration)
        }
    }

    static let stamp = 0.085
    static let stamps = 8.0

    static func easeOut(_ x: Double, _ power: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), power) }
    static func easeInOut(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }

    private func reading(at share: Double) -> UsageGaugeReading {
        func window(_ a: UsageGaugeWindow?, _ b: UsageGaugeWindow?) -> UsageGaugeWindow? {
            guard let b, let end = b.remainingPercent, let start = a?.remainingPercent else { return b }
            return UsageGaugeWindow(remainingPercent: start + (end - start) * share, resetsAt: b.resetsAt)
        }
        var now = UsageGaugeReading(lead: to.lead, primary: window(from.primary, to.primary),
                                    secondary: window(from.secondary, to.secondary),
                                    isOutdated: false, isEstimate: to.isEstimate)
        now.creditText = share >= 1 ? to.creditText : Self.count(from.creditText, to.creditText, share)
        now.creditUnit = to.creditUnit
        now.creditsAreLow = to.creditsAreLow
        now.creditsRefreshAt = to.creditsRefreshAt
        now.creditsEstimateText = to.creditsEstimateText
        return now
    }

    /// Credits count up in whole numbers; a figure written another way
    /// ("12k") changes at once.
    private static func count(_ a: String?, _ b: String?, _ share: Double) -> String? {
        func number(_ s: String?) -> Double? { s.flatMap { Double($0.replacingOccurrences(of: ",", with: "")) } }
        guard let start = number(a), let end = number(b) else { return b }
        return Int((start + (end - start) * share).rounded()).formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}

/// One instant of a card's motion.
public struct UsageGaugeMoment: Equatable, Sendable {
    public let kind: UsageGaugeMotion.Kind
    public let look: AUVLook
    public let seconds: Double
    public let share: Double
    public let reading: UsageGaugeReading
    let motion: UsageGaugeMotion

    /// Until its turn comes the card stands still at the old reading.
    var isRefill: Bool { kind == .refill && seconds > 0 }

    /// 1 while the level rushes, falling to 0 as it comes to rest.
    var heat: Double {
        guard isRefill else { return 0 }
        let rest: (Double, Double) = look == .wabiSabi ? (0.75, 0.95) : (0.55, 0.8)
        return min(1, seconds / 0.1) * (1 - UsageGaugeMotion.easeInOut((seconds - rest.0) / rest.1))
    }

    /// The figure swells a little as the level lands.
    var figureScale: CGFloat {
        guard isRefill else { return 1 }
        switch look {
        case .standard: return 1 + 0.13 * CGFloat(bump(seconds, center: 0.62, width: 0.3))
        case .wabiSabi: return 1
        case .brutalist: return isSlam ? 1.16 : 1
        }
    }

    /// Brutalist: each stamp jolts the card; the last one turns it over.
    var jolt: CGFloat {
        guard isRefill, look == .brutalist, share < 1 else { return 0 }
        let inStamp = seconds.truncatingRemainder(dividingBy: UsageGaugeMotion.stamp) / UsageGaugeMotion.stamp
        return inStamp < 0.45 ? 1.5 : 0
    }
    var isSlam: Bool {
        guard isRefill, look == .brutalist else { return false }
        let end = UsageGaugeMotion.stamp * UsageGaugeMotion.stamps
        return seconds >= end && seconds < end + 0.1
    }

    func bump(_ t: Double, center: Double, width: Double) -> Double {
        let x = (t - center) / width
        return abs(x) >= 1 ? 0 : pow(cos(x * .pi / 2), 2)
    }
}

/// The moving level, drawn in place of the still one while a refill runs.
struct UsageGaugeSurge: View {
    let moment: UsageGaugeMoment
    /// The level at its fullest: the moving one never leaves it.
    let bounds: Path
    /// The still level it comes to rest as.
    let rest: Path
    let front: CGFloat
    let height: CGFloat
    let width: CGFloat
    /// The still level's own colour, and the same without its thinness.
    let color: Color
    let strong: Color
    let ink: Color

    // No `Canvas` here: the first one wakes the graphics chip inside the app,
    // which holds some 30 MB until a moment after the last.
    var body: some View {
        ZStack(alignment: .topLeading) {
            switch moment.look {
            case .standard: liquid
            case .wabiSabi: glaze
            case .brutalist: stamp
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(bounds)
        .accessibilityHidden(true)
    }

    /// The moving edge turns into the still level's own as it calms down.
    @ViewBuilder private func settle(_ body: Path) -> some View {
        let moving = min(1, moment.heat / 0.3 + (moment.share < 0.97 ? 1 : 0))
        body.fill(color.opacity(moving))
        if moving < 1 { rest.fill(color.opacity(1 - moving)) }
    }

    // MARK: Standard: a wave

    @ViewBuilder private var liquid: some View {
        let t = moment.seconds, heat = moment.heat
        let swell = 9 * heat
        let wave = { (lead: CGFloat, phase: Double, size: Double) -> Path in
            edge { y in
                front + lead + CGFloat(size * swell * (sin(y * 4.6 + t * 15 + phase) + 0.45 * sin(y * 9.5 - t * 21 + phase)) / 1.45)
            }
        }
        let body = wave(0, 0, 1)
        if heat > 0 { wave(16 * heat, 1.9, 1.1).fill(strong.opacity(0.26 * heat)) }
        settle(body)
        // The water is brightest just behind its crest.
        if heat > 0 {
            ZStack(alignment: .topLeading) {
                Path(CGRect(x: 0, y: 0, width: width, height: height)).fill(LinearGradient(
                    stops: [.init(color: strong.opacity(0.10 * heat), location: 0), .init(color: strong.opacity(0.85 * heat), location: 1)],
                    startPoint: UnitPoint(x: (front - width * 0.62) / width, y: 0), endPoint: UnitPoint(x: (front + 6) / width, y: 0)))
                wave(-1, 0, 1).stroke(.white.opacity(0.75 * heat), lineWidth: 2)
            }
            .clipShape(body)
        }
        // Once there, the light runs back from the crest.
        let back = (t - 0.5) / 0.75
        if back > 0, back < 1 {
            let half = width * 0.16, x = front - (front + half) * UsageGaugeMotion.easeOut(back, 1.6)
            Path(CGRect(x: x - half, y: 0, width: half * 2, height: height))
                .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.42 * (1 - back)), .white.opacity(0)],
                                     startPoint: UnitPoint(x: (x - half) / width, y: 0), endPoint: UnitPoint(x: (x + half) / width, y: 0)))
                .clipShape(body)
        }
    }

    // MARK: Wabi-sabi: glaze soaking into stone

    /// Uneven, yet the same each time: where the stone drinks faster.
    private func grain(_ y: Double, _ seed: Double) -> Double {
        (sin(y * 5.1 + seed) + 0.6 * sin(y * 11.7 + seed * 2.3) + 0.35 * sin(y * 23.0 + seed * 4.1)) / 1.95
    }

    @ViewBuilder private var glaze: some View {
        let t = moment.seconds, wet = moment.heat
        let ragged = 15 * wet
        let body = edge { y in front + CGFloat(ragged * grain(y, 0.7)) }
        if wet > 0 {
            edge { y in front + CGFloat(ragged * (1.1 + grain(y, 4.2))) }.fill(strong.opacity(0.14 * wet))
            edge { y in front + CGFloat(ragged * 0.5 * (1 + grain(y, 2.6))) }.fill(strong.opacity(0.16 * wet))
        }
        settle(body)
        // Where it pools it is deeper.
        if wet > 0 {
            ZStack(alignment: .topLeading) {
                ForEach(Array([0.16, 0.37, 0.55, 0.74, 0.92].enumerated()), id: \.offset) { i, place in
                    let x = width * place, size = height * (0.75 + 0.35 * CGFloat(grain(place * 3, 1.3)))
                    let reached = min(1, max(0, Double((front - x) / 46)))
                    let y = height * (i.isMultiple(of: 2) ? 0.30 : 0.74)
                    Path(ellipseIn: CGRect(x: x - size, y: y - size * 0.42, width: size * 2, height: size * 0.84))
                        .fill(strong.opacity(0.42 * reached * wet))
                }
            }
            .blur(radius: 7)
            .clipShape(body)
        }
        // Each pause leaves a line, as water does on a table; they dry last.
        let dry = 1 - UsageGaugeMotion.easeInOut((t - 1.0) / 0.7)
        ForEach([(0.36, 3.4), (0.68, 6.1), (0.90, 1.8)], id: \.0) { place, seed in
            let x = width * place, reached = min(1, max(0, Double((front - x) / 14)))
            if reached > 0 {
                line { y in x + CGFloat(9 * grain(y, seed)) }.stroke(strong.opacity(0.6 * reached * dry), lineWidth: 0.9)
            }
        }
        line { y in front + CGFloat(ragged * grain(y, 0.7)) }.stroke(strong.opacity(0.75 * wet), lineWidth: 1.1)
    }

    // MARK: Brutalist: stamped, block by block

    @ViewBuilder private var stamp: some View {
        if moment.share >= 1 {
            rest.fill(color)
        } else {
            edge { _ in front }.fill(color)
            // A barrier pushed ahead of the level, until it meets the figure.
            let barrier = CGRect(x: front, y: 0, width: max(0, min(30, width * 0.66 - front)), height: height)
            ZStack(alignment: .topLeading) {
                Path(barrier).fill(AUVLookPalette.system(.caution, isDark: true))
                stripes(over: barrier).fill(.black)
            }
            .clipShape(Path(barrier))
            Path(CGRect(x: front - 5, y: 0, width: 5, height: height)).fill(strong)
            joints.fill(ink.opacity(0.35))
        }
    }

    private func stripes(over barrier: CGRect) -> Path {
        var bars = Path()
        let gap: CGFloat = 15
        var x = barrier.minX - height - gap + (moment.share * 8).truncatingRemainder(dividingBy: 2) * gap / 2
        while x < barrier.maxX + height {
            bars.move(to: CGPoint(x: x, y: height))
            bars.addLine(to: CGPoint(x: x + height, y: 0))
            bars.addLine(to: CGPoint(x: x + height + gap / 2, y: 0))
            bars.addLine(to: CGPoint(x: x + gap / 2, y: height))
            bars.closeSubpath()
            x += gap
        }
        return bars
    }

    /// Between the blocks set so far.
    private var joints: Path {
        var path = Path()
        for i in 1..<8 {
            let x = width * CGFloat(i) / 8
            if x < front - 6 { path.addRect(CGRect(x: x, y: 0, width: 1, height: height)) }
        }
        return path
    }

    // MARK: Shapes

    /// Everything left of an edge given by `x(y)`, y from 0 to 1.
    private func edge(_ x: (Double) -> CGFloat) -> Path {
        var path = line(x)
        path.addLine(to: CGPoint(x: 0, y: height))
        path.addLine(to: .zero)
        path.closeSubpath()
        return path
    }

    private func line(_ x: (Double) -> CGFloat) -> Path {
        var path = Path()
        for i in 0...32 {
            let y = Double(i) / 32, point = CGPoint(x: x(y), y: height * CGFloat(y))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// The light that passes over a card whose reading was read again unchanged.
struct UsageGaugeGlint: View {
    let moment: UsageGaugeMoment
    let size: CGSize
    let ink: Color
    let isDark: Bool

    var body: some View {
        let share = moment.seconds / 0.7
        let brutalist = moment.look == .brutalist
        let along = brutalist ? (share * 7).rounded(.down) / 7 : UsageGaugeMotion.easeInOut(share)
        let half: CGFloat = brutalist ? 7 : (moment.look == .wabiSabi ? 60 : 34)
        let x = -half + (size.width + half * 2) * along
        // Light on the card, brighter where the card is light itself.
        let light = brutalist ? ink.opacity(0.35)
            : Color.white.opacity(moment.look == .wabiSabi ? (isDark ? 0.12 : 0.40) : (isDark ? 0.24 : 0.75))
        LinearGradient(colors: brutalist ? [light] : [light.opacity(0), light, light.opacity(0)],
                       startPoint: .leading, endPoint: .trailing)
            .frame(width: half * 2, height: size.height)
            .offset(x: x - half)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
