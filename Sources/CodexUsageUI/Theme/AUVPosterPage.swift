import SwiftUI

/// An agent's page in the main window as a poster.
struct AUVPosterPage: View {
    @ObservedObject private var store = AUVThemeStore.shared
    @ObservedObject private var cheer = UsageCheer.shared
    @ObservedObject private var turns = AUVThemeTurns.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auvThemeMoves) private var moves
    @Environment(\.auvThemeCheers) private var cheers
    @Environment(\.auvThemeSecond) private var showsSecond
    @Environment(\.displayScale) private var displayScale
    let style: AUVPosterStyle
    let providerID: String
    let reading: UsageGaugeReading
    let words: AUVPosterView.Words
    var edges = EdgeInsets()
    /// The editor shows a theme that is not worn yet, and either picture.
    var theme: AUVTheme?
    /// How high its place is, for the sharpness of the picture.
    var tall: CGFloat = 700
    /// Whom it can meet where two are shown, in the person's order.
    var others: [Other] = []
    var density: CGFloat = 1.5

    struct Other { let providerID: String; let reading: UsageGaugeReading; let words: AUVPosterView.Words }

    var body: some View {
        if let theme = theme ?? store.theme(for: providerID), let info = store.info(theme.art), let shelf = store.shelf {
            let isAlive = moves && theme.moves && !reduceMotion && !reading.isOutdated, turn = isAlive ? { turns.state(providerID) } : showsSecond ? { 1 } : nil
            let pick = AUVThemeScene.pick(reading, cheers: cheers || cheer.holds(providerID), turn: turn, info: info)
            AUVPosterView(style: style, theme: theme, picture: picture(theme, info, pick, turn?() ?? 0), face: AUVPosterFace(theme, info, state: pick.state, shelf: shelf), words: words,
                          tone: AUVPosterStore.tone(theme.art) { AUVPosterFace.toned(info).flatMap { shelf.image(theme.art, $0) } }, edges: edges, moves: isAlive, rival: style == .versus ? rival(theme) : nil, density: density)
        }
    }

    /// The one that was chosen, or the next with a character.
    private func rival(_ own: AUVTheme) -> AUVPosterView.Rival? {
        func dressed(_ other: Other) -> AUVTheme? { store.theme(for: other.providerID).flatMap { $0.showsCharacter && store.info($0.art) != nil ? $0 : nil } }
        let able = others.filter { $0.providerID != providerID && dressed($0) != nil }
        guard let other = able.first(where: { AUVThemeSet.key($0.providerID) == own.poster.rival }) ?? able.first, let theme = dressed(other),
              let info = store.info(theme.art), let shelf = store.shelf else { return nil }
        let pick = AUVThemeScene.pick(other.reading, cheers: cheer.holds(other.providerID), turn: nil, info: info)
        // They look at each other.
        let turned = picture(theme, info, pick, 0).map { AUVPosterPicture(id: $0.id, moments: $0.moments, isCut: $0.isCut, isTurned: !$0.isTurned, pace: $0.pace, isGrey: $0.isGrey) }
        return .init(theme: theme, picture: turned, face: AUVPosterFace(theme, info, state: pick.state, shelf: shelf), words: other.words,
                     tone: AUVPosterStore.tone(theme.art) { AUVPosterFace.toned(info).flatMap { shelf.image(theme.art, $0) } })
    }

    private func picture(_ theme: AUVTheme, _ info: AUVThemeShelf.Info, _ pick: AUVThemeShelf.Info.Pick, _ version: Int) -> AUVPosterPicture? {
        let drawn: AUVThemePortraits.Drawn?, isCut: Bool, part = info.poster(pick, body: version, style: style)
        // A close-up is far larger than its page.
        if case let .body(index)? = part {
            (drawn, isCut) = (AUVThemePortraits.body(theme, index, isWhole: true, scale: displayScale, tall: style.isClose ? tall * 1.7 : style == .double ? tall : tall * 1.1), false)
        } else {
            (drawn, isCut) = (AUVThemePortraits.drawn(theme, pose: pick.state, version: pick.version, scale: displayScale, tall: tall * 1.3), true)
        }
        guard let drawn else { return nil }
        let first = drawn.moments
        return AUVPosterPicture(id: .init(art: theme.art, part: drawn.part, width: first.width, height: first.height, cell: drawn.cell, count: first.count),
                                moments: first, isCut: isCut, isTurned: theme.isTurned(isCut ? .pose(drawn.pose) : drawn.part), pace: drawn.pace)
    }
}

extension AUVPosterView.Words {
    init(_ reading: UsageGaugeReading, name: String, language: AppLanguage) {
        let zh = language == .simplifiedChinese, value = reading.primaryValueText
        self.init(name: name, value: value.hasSuffix("%") ? String(value.dropLast()) : value, sign: value.hasSuffix("%") ? "%" : "",
                  lead: reading.primaryLabel, share: reading.primaryFraction, isLow: reading.primaryTier == .low, isOld: reading.isOutdated)
        let time = UsageGaugeText.primaryReset(reading, language: language)
        reset = reading.primary?.resetsAt == nil || time.isEmpty ? time : zh ? "\(time) 重置" : "Resets \(time)"
        weekReset = UsageGaugeText.secondary(reading, language: language)
        if reading.lead == .fiveHour, let left = reading.secondary?.remainingPercent { (week, weekShare) = ("7D \(Int(left.rounded()))%", left / 100) }
    }
}
