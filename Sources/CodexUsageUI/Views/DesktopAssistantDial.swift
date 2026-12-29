import SwiftUI

/// One agent as a small dial, for the Desktop Assistant's Ultra Small mode.
/// The arc is the leading window; the 7D level and the reset times are in the tool tip.
struct DesktopAssistantDial: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ObservedObject private var themes = AUVThemeStore.shared

    let card: DesktopAssistantCard
    let appearanceOverride: DesktopAssistantAppearanceOverride?
    let showsLogo: Bool
    let showsLevel: Bool
    let onSelect: ((String) -> Void)?

    static let sweep = 0.72
    private var d: CGFloat { DesktopAssistantMetrics.dialDiameter }
    private var isDark: Bool { colorScheme == .dark }
    private var usesReduceTransparency: Bool {
        appearanceOverride?.reduceTransparency ?? reduceTransparency
    }

    var body: some View {
        if let gauge = card.gauge {
            UsageGaugeMover(agent: card.id, reading: gauge) { dial($0?.reading ?? gauge, moving: $0 != nil) }
        } else {
            dial(nil, moving: false)
        }
    }

    private func dial(_ gauge: UsageGaugeReading?, moving: Bool) -> some View {
        ZStack {
            if showsLevel { level(gauge) }
            Text(moving && gauge?.lead != .credits && card.gauge?.primaryValueText.replacingOccurrences(of: "%", with: "") == Self.figure(card)
                 ? (gauge?.primaryValueText.replacingOccurrences(of: "%", with: "") ?? "") : Self.figure(card))
                .font(figureFont)
                .foregroundStyle(isLow && card.gauge?.lead == .credits
                                 ? AUVLookPalette.lowFigure(isDark: isDark) : inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: d * 0.66)
                .offset(y: showsLogo ? -d * 0.03 : 0)
            if showsLogo {
                DesktopAgentLogo(providerID: card.id, tint: logoTint, diameter: d * 0.3, silhouetteScale: 1.1)
                    .offset(y: d * 0.335)
            }
        }
        .frame(width: d, height: d)
        .background { ground }
        .clipShape(Circle())
        .opacity(card.isStale ? 0.78 : 1)
        .help(Self.toolTip(card))
        .contentShape(Circle())
        .onTapGesture { onSelect?(card.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(card.accessibilityLabel))
        .accessibilityAction { onSelect?(card.id) }
    }

    private var isLow: Bool { card.isRunningLow }

    /// A dial has room for a theme's colours and icon only.
    private var palette: AUVThemePalette? {
        themes.theme(for: card.id).map { theme in
            AUVThemePalette(theme: theme, isDark: theme.shade == .dark || (theme.shade == .system && isDark), hue: themes.info(theme.art)?.hue)
        }
    }
    private var inkColor: Color {
        guard let palette else { return AUVLookPalette.ink(isDark: isDark) }
        if let own = AUVThemeColor(hex: palette.inks.figure) { return own.color }
        // Whichever the ground carries, whatever colour a person gave it.
        return Color(cgColor: (palette.ground.luminance > 0.3 ? AUVThemePalette.nearBlack : AUVThemePalette.nearWhite).cg())
    }

    /// The figure without its percent sign: the dial already says it is a
    /// level, and at this size the digits need the room.
    static func figure(_ card: DesktopAssistantCard) -> String {
        let text = card.usageText(for: .ultraSmall)
        return text.hasSuffix("%") ? String(text.dropLast()) : text
    }

    /// What the dial has no room for: each window's figure and its reset.
    static func toolTip(_ card: DesktopAssistantCard) -> String {
        guard let gauge = card.gauge else { return card.toolTip }
        let zh = card.language == .simplifiedChinese
        func line(_ label: String, _ value: String, _ reset: String) -> String {
            let first = [label, value].filter { !$0.isEmpty }.joined(separator: " ")
            return reset.isEmpty ? first : first + (zh ? "，\(reset) 重置" : ", resets \(reset)")
        }
        var lines = [card.providerName]
        if gauge.lead == .credits {
            lines.append(line(gauge.primaryLabel, card.usageText(for: .regular), ""))
            let refill = UsageGaugeText.secondary(gauge, language: card.language)
            if !refill.isEmpty { lines.append(refill) }
        } else {
            lines.append(line(gauge.primaryLabel, gauge.primaryValueText,
                              UsageGaugeText.primaryReset(gauge, language: card.language)))
            if let week = gauge.secondaryValueText {
                lines.append(line("7D", week, UsageGaugeText.secondary(gauge, language: card.language)))
            }
        }
        return lines.joined(separator: "\n")
    }

    private var figureFont: Font {
        let size = d * (Self.figure(card).count > 3 ? 0.31 : 0.36)
        return switch AUVLook.current {
        case .standard: .system(size: size, weight: .semibold).width(.condensed).monospacedDigit()
        case .wabiSabi: .system(size: size, weight: .regular, design: .serif).monospacedDigit()
        case .brutalist: .system(size: size, weight: .heavy).width(.condensed).monospacedDigit()
        }
    }

    // MARK: Level

    private func tier(_ gauge: UsageGaugeReading?) -> UsageGaugeTier {
        guard let gauge else { return .forRemaining(card.remainingPercent) }
        // Credits with no full scale have no level: a whole ring in the
        // capsule's blue, unless few are left.
        return gauge.lead == .credits && gauge.primaryFraction == nil && !gauge.creditsAreLow ? .unlimited : gauge.primaryTier
    }

    private func level(_ gauge: UsageGaugeReading?) -> some View {
        let tier = tier(gauge)
        let width = d * 0.085
        let style = StrokeStyle(lineWidth: width, lineCap: AUVLook.current == .brutalist ? .butt : .round)
        let color = palette.map { Color(cgColor: $0.frame(tier).cg()) } ?? AUVLookPalette.tier(tier, isDark: isDark)
        let shown = gauge?.primaryFraction ?? card.tintFraction ?? (gauge?.lead == .credits ? 1 : 0)
        func arc(_ from: Double, _ to: Double) -> some Shape {
            Circle().inset(by: width).trim(from: Self.sweep * from, to: Self.sweep * to)
        }
        return ZStack {
            arc(0, 1).stroke(color.opacity(isDark ? 0.24 : 0.2), style: style)
            if shown > 0 { arc(0, min(1, shown)).stroke(color, style: style) }
            // Brutalist: the level ends in a block of the system colour.
            if AUVLook.current == .brutalist, shown > 0 {
                arc(max(0, shown - 0.09), min(1, shown)).stroke(AUVLookPalette.system(tier, isDark: isDark), style: style)
            }
        }
        .rotationEffect(.degrees(90 + (1 - Self.sweep) * 180))
    }

    // MARK: Ground

    @ViewBuilder
    private var ground: some View {
        if let palette {
            Color(cgColor: palette.ground.cg(usesReduceTransparency ? 1 : palette.theme.groundOpacity / 100))
        } else if let surface = AUVLookPalette.surface(isDark: isDark) {
            surface
        } else if usesReduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            // The capsule's glass, with the same wash over a dark wallpaper.
            Rectangle().fill(.ultraThinMaterial)
                .overlay { if !isDark { Color.white.opacity(UsageGaugePalette.minimalLightWash) } }
        }
    }

    private var logoTint: Color {
        switch card.connectionState {
        case .connected:
            palette != nil ? inkColor : card.sourceMark == .manual ? .secondary
                : AgentConnectionIndicatorPalette.connected(isDark: isDark, increasedLightContrast: true)
        case .reconnecting, .stale: .orange
        case .disconnected, .unavailable: .secondary
        case .failed: .red
        }
    }
}

public extension DesktopAssistantCard {
    /// Whether either window, or the credits, is in the red.
    var isRunningLow: Bool {
        if let gauge { return gauge.primaryTier == .low || (gauge.lead == .fiveHour && gauge.barTier == .low) }
        return UsageGaugeTier.forRemaining(remainingPercent) == .low
    }

    /// The first `limit` agents in the person's order; zero is all of them.
    /// With `lowFirst`, one left out that runs low takes the place of the last
    /// one shown that does not, and gives it back once it has recovered.
    static func shown(_ cards: [Self], limit: Int, lowFirst: Bool) -> [Self] {
        guard limit > 0, cards.count > limit else { return cards }
        var shown = Array(cards.indices.prefix(limit))
        if lowFirst {
            for index in cards.indices.dropFirst(limit) where cards[index].isRunningLow {
                guard let place = shown.lastIndex(where: { !cards[$0].isRunningLow }) else { break }
                shown.remove(at: place)
                shown.append(index)
            }
        }
        return shown.sorted().map { cards[$0] }
    }
}
