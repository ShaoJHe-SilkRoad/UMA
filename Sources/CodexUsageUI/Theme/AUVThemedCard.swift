import SwiftUI

/// A card in a person's own theme, in place of `UsageGaugeCardFace`.
struct AUVThemedCard: View {
    let theme: AUVTheme
    let reading: UsageGaugeReading
    let providerID: String
    let size: CGSize
    let title: String?
    let primaryResetText: String
    let secondaryText: String
    let statusColor: Color?
    let showsLogo: Bool

    @ObservedObject private var cheer = UsageCheer.shared
    @ObservedObject private var turns = AUVThemeTurns.shared
    @Environment(\.auvThemeCheers) private var cheers
    @Environment(\.auvThemeTurns) private var changes
    @Environment(\.auvThemeSecond) private var second
    @Environment(\.auvThemeMoves) private var moves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemeCardGround) private var ground
    @Environment(\.auvPortraitIsShown) private var isShownLarge
    @Environment(\.auvThemeScheme) private var scheme

    var body: some View {
        UsageGaugeMover(agent: providerID, reading: reading, look: .standard) { moment in
            AUVThemePicture(scene: scene(moment), glint: moment.flatMap { $0.kind == .glint ? $0 : nil })
        }
    }

    private func scene(_ moment: UsageGaugeMoment?) -> AUVThemeScene {
        let reading = moment?.reading ?? reading
        var scene = AUVThemeScene(theme: theme, size: size)
        let isDark = theme.shade == .dark || (theme.shade == .system && scheme ?? (colorScheme == .dark))
        if theme.inks(isDark).ground.isEmpty, let ground { scene.theme.groundColor = ground.hex }
        if isShownLarge { scene.theme.showsCharacter = false }
        scene.providerID = providerID
        scene.showsLogo = showsLogo
        scene.trouble = .init(statusColor: statusColor, isDark: colorScheme == .dark)
        scene.title = title
        scene.reset = primaryResetText
        scene.resetIsTime = reading.lead == .fiveHour || reading.lead == .sevenDay
        scene.secondReset = secondaryText
        scene.take(reading, moment, cheers: cheers || cheer.holds(providerID),
                   turn: changes && moves && !reduceMotion && theme.moves && scene.theme.showsCharacter ? { turns.state(providerID) } : nil,
                   info: AUVThemeStore.shared.info(theme.art), second: second)
        return scene
    }
}

/// The Minimalist capsule in a person's own theme.
struct AUVThemedCapsule: View {
    let theme: AUVTheme
    let reading: UsageGaugeReading
    let providerID: String
    let size: CGSize
    let value: String
    let statusColor: Color?
    let showsLogo: Bool
    let showsLevel: Bool
    let moment: UsageGaugeMoment?

    @ObservedObject private var cheer = UsageCheer.shared
    @ObservedObject private var turns = AUVThemeTurns.shared
    @Environment(\.auvThemeCheers) private var cheers
    @Environment(\.auvThemeTurns) private var changes
    @Environment(\.auvThemeSecond) private var second
    @Environment(\.auvThemeMoves) private var moves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        var scene = AUVThemeScene(kind: .capsule, theme: theme, size: size)
        scene.providerID = providerID
        scene.showsLogo = showsLogo
        scene.showsLevel = showsLevel
        scene.trouble = .init(statusColor: statusColor, isDark: colorScheme == .dark)
        scene.take(reading, moment, cheers: cheers || cheer.holds(providerID),
                   turn: changes && moves && !reduceMotion && theme.moves && theme.showsCharacter ? { turns.state(providerID) } : nil,
                   info: AUVThemeStore.shared.info(theme.art), second: second)
        scene.value = value
        return AUVThemePicture(scene: scene)
    }
}

extension AUVThemeScene {
    mutating func take(_ reading: UsageGaugeReading, _ moment: UsageGaugeMoment?, cheers: Bool = false, turn: (() -> Int)? = nil, info: AUVThemeShelf.Info? = nil, second: Bool = false) {
        value = reading.primaryValueText
        unit = reading.lead == .unlimited ? "API" : reading.primaryLabel
        week = reading.secondaryValueText
        share = reading.primaryFraction
        weekShare = reading.barFraction
        tier = reading.primaryTier
        weekTier = reading.barTier
        isSingle = reading.lead == .sevenDay || reading.lead == .unlimited || reading.lead == .unavailable
        let pick = Self.pick(reading, cheers: cheers, turn: turn, info: info)
        (pose, version, turns) = (pick.state, pick.version, pick.turns)
        if turn == nil, second, info?.hasTwo(pose) == true { version = 1 }
        if let moment, moment.isRefill {
            heat = moment.heat
            seconds = moment.seconds
        }
    }

    /// Plenty, half, nearly out, as the colours divide them; cheering only
    /// from the reading that filled it up to the next. With `turn` the two calm
    /// ones take turns while there is plenty.
    static func pick(_ reading: UsageGaugeReading, cheers: Bool = false, turn: (() -> Int)? = nil, info: AUVThemeShelf.Info? = nil) -> AUVThemeShelf.Info.Pick {
        let now = state(reading, cheers: cheers)
        return (info ?? .init()).pick(now.state, isCalm: now.isCalm, turn: reading.isOutdated ? nil : turn)
    }

    /// Of one agent in a list; with nothing known, the calm face.
    static func state(_ provider: ProviderProductState, _ language: AppLanguage) -> Int {
        guard let reading = UsageGaugeReading.from(provider: provider, language: language), !reading.isOutdated else { return 0 }
        return state(reading).state
    }

    /// By the reading alone; calm is one with enough left to change about.
    static func state(_ reading: UsageGaugeReading, cheers: Bool = false) -> (state: Int, isCalm: Bool) {
        if cheers, !reading.isOutdated, reading.lead != .unavailable { return (3, false) }
        switch reading.lead {
        case .unlimited: return (0, true)
        case .unavailable: return (2, false)
        case .fiveHour, .sevenDay, .credits:
            guard let percent = reading.primary?.remainingPercent else { return reading.creditsAreLow ? (2, false) : (0, true) }
            // What is shown as 0% is nothing.
            return (percent > 50 ? 0 : percent >= 20 ? 1 : percent < 0.5 ? 4 : 2, percent >= AUVThemeTurns.least)
        }
    }
}

extension AUVThemeScene.Trouble {
    /// The colour a card would give the logo, back to what it means.
    init(statusColor: Color?, isDark: Bool) {
        switch statusColor {
        case .some(.red): self = .failed
        case .some(.orange): self = .waiting
        case .some(.secondary): self = .off
        default: self = .none
        }
    }
}

/// One scene as a picture; while its panel is dragged, as three with a
/// flowing level between them.
struct AUVThemePicture: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.auvUsageFlow) private var flow
    @Environment(\.auvThemeScheme) private var scheme
    @Environment(\.auvThemeMoves) private var moves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var store = AUVThemeStore.shared

    var scene: AUVThemeScene
    var glint: UsageGaugeMoment?

    var body: some View {
        let scene = finished
        Group {
            if let flow, scene.heat == 0 {
                Flowing(flow: flow, scene: scene, moves: canMove)
            } else {
                Self.resting(scene, moves: canMove, isLive: moves)
            }
        }
        .frame(width: scene.size.width, height: scene.size.height, alignment: .topLeading)
        .overlay {
            if let glint {
                UsageGaugeGlint(moment: glint, size: scene.size, ink: .white, isDark: scene.isDark)
                    .clipShape(RoundedRectangle(cornerRadius: scene.cornerRadius))
            }
        }
        .accessibilityHidden(true)
    }

    /// A card that is grey stands still: what it shows is old.
    private var canMove: Bool {
        moves && !reduceMotion && scene.heat == 0 && scene.theme.moves && scene.theme.showsCharacter
            && scene.tier != .outdated && scene.tier != .unavailable && store.info(scene.theme.art)?.hasCharacter == true
    }

    private var finished: AUVThemeScene {
        var scene = scene
        scene.scale = displayScale
        switch scene.theme.shade {
        case .system: scene.isDark = scheme ?? (colorScheme == .dark)
        case .light: scene.isDark = false
        case .dark: scene.isDark = true
        }
        if reduceTransparency { scene.theme.groundOpacity = 100 }
        return scene
    }

    private struct Flowing: View {
        @ObservedObject var flow: UsageFlow
        let scene: AUVThemeScene
        let moves: Bool

        var body: some View {
            if flow.isFlowing, scene.tier != .outdated, let parts = AUVThemePictures.parts(scene, apart: moves) {
                ZStack(alignment: .topLeading) {
                    AUVThemePicture.show(parts.back, scene, isLive: true)
                    UsageFlowingLevel(edge: parts.edge) { AUVThemePicture.show(parts.level, scene, isLive: true) }
                    if let figure = parts.figure { AUVThemeFigureView(figure: figure, size: scene.size) }
                    AUVThemePicture.show(parts.front, scene, isLive: true)
                }
                .clipShape(RoundedRectangle(cornerRadius: scene.cornerRadius))
            } else {
                AUVThemePicture.resting(scene, moves: moves, isLive: true)
            }
        }
    }

    @ViewBuilder static func resting(_ scene: AUVThemeScene, moves: Bool, isLive: Bool) -> some View {
        if moves, let layers = AUVThemePictures.layers(scene) {
            ZStack(alignment: .topLeading) {
                show(layers.back, scene, isLive: true)
                AUVThemeFigureView(figure: layers.figure, size: scene.size)
                AUVThemeWords(sheets: layers.words)
            }
            .clipShape(RoundedRectangle(cornerRadius: scene.cornerRadius))
        } else {
            still(scene, isLive: isLive)
        }
    }

    @ViewBuilder static func still(_ scene: AUVThemeScene, isLive: Bool = false) -> some View {
        if let image = AUVThemePictures.whole(scene) { show(image, scene, isLive: isLive) }
    }

    static func show(_ image: CGImage, _ scene: AUVThemeScene, isLive: Bool = false) -> some View {
        AUVThemeStill(image: image, isLive: isLive, isSharp: true)
            .frame(width: scene.size.width, height: scene.size.height)
    }
}

extension AUVThemeScene {
    /// The same card, whatever its figures are.
    func isAlike(_ other: Self) -> Bool {
        providerID == other.providerID && kind == other.kind && size == other.size && pose == other.pose && version == other.version && isDark == other.isDark
    }

    var cornerRadius: CGFloat { Self.cornerRadius(theme, height: size.height, isCapsule: kind == .capsule) }

    static func cornerRadius(_ theme: AUVTheme, height: CGFloat, isCapsule: Bool = false) -> CGFloat {
        CGFloat(min(theme.radius, isCapsule ? 15 : 18)) * height / (isCapsule ? 30 : 60)
    }
}

/// The last few cards as they were drawn, so that a view that only asks
/// again costs nothing.
@MainActor
enum AUVThemePictures {
    struct Parts {
        let back, level, front: CGImage
        let edge: UsageFlowEdge
        var figure: AUVThemeFigure?
    }

    private static var kept: [AUVThemeScene: AUVThemeLoan] = [:], order: [AUVThemeScene] = []
    // Three pictures a card, so only the newest of each agent.
    private static var keptParts: [String: (scene: AUVThemeScene, parts: Parts)] = [:]
    static let most = 16

    static func whole(_ scene: AUVThemeScene) -> CGImage? {
        if let image = kept[scene]?.images?.first { return image }
        guard let image = autoreleasepool(invoking: { painter(scene)?.paint().map(AUVThemeOneCopy.image) }) else { return nil }
        // A moving card never looks the same twice.
        guard scene.heat == 0 else { return image }
        for old in order where old == scene || old.isAlike(scene) { kept[old]?.letGo() }
        kept = kept.filter { $0.value.isThere && $0.key != scene }
        order.removeAll { kept[$0] == nil }
        kept[scene] = AUVThemeLoan([image])
        order.append(scene)
        if order.count > most { kept[order.removeFirst()] = nil }
        AUVThemeRest.touched()
        return image
    }

    private static var keptLayers: [AUVThemeScene: AUVThemeLayersLoan] = [:], layerOrder: [AUVThemeScene] = []

    /// The card without its character, and the character; nil where there is none.
    static func layers(_ scene: AUVThemeScene) -> AUVThemeLayers? {
        if let known = keptLayers[scene]?.layers { return known }
        guard let layers = painter(scene)?.paintLayers() else { return nil }
        // What an earlier reading looked like is not asked for again, unless
        // it is still shown: the editor has one state twice.
        for old in layerOrder where old.isAlike(scene) { keptLayers[old]?.loan.letGo() }
        letGoOfGone(scene)
        keptLayers[scene] = AUVThemeLayersLoan(layers)
        layerOrder.append(scene)
        if layerOrder.count > most { keptLayers[layerOrder.removeFirst()] = nil }
        AUVThemeRest.touched()
        return layers
    }

    private static func letGoOfGone(_ scene: AUVThemeScene? = nil) {
        keptLayers = keptLayers.filter { $0.key != scene && $0.value.loan.isThere }
        layerOrder.removeAll { keptLayers[$0] == nil }
    }

    /// How many there are, and how many of them are held from here.
    static var census: String {
        "cards \(kept.count) (\(kept.values.filter(\.isHeld).count) held), layers \(keptLayers.count) (\(keptLayers.values.filter(\.loan.isHeld).count) held)"
            + CommandLine.arguments.filter { $0 == "--preview-census" }.map { _ in "\n" + layerOrder.map { "  \($0.providerID) \($0.kind) \($0.value) pose \($0.pose).\($0.version) \($0.size)" }.joined(separator: "\n") }.joined()
    }

    /// Only what is on the screen stays.
    static func letGo(unused seconds: Double) {
        for loan in kept.values { loan.letGo(unused: seconds) }
        kept = kept.filter { $0.value.isThere }
        order.removeAll { kept[$0] == nil }
        for entry in keptLayers.values { entry.loan.letGo(unused: seconds) }
        letGoOfGone()
        if seconds == 0 { keptParts = [:] }
    }

    /// Nil where the level's end is not one that can flow.
    static func parts(_ scene: AUVThemeScene, apart: Bool = false) -> Parts? {
        if let last = keptParts[scene.providerID], last.scene == scene, (last.parts.figure != nil) == apart { return last.parts }
        let theme = scene.theme
        guard theme.texture == .smooth, theme.edge != .soft, theme.fill == .flat, scene.share ?? 0 < 0.995,
              let painter = painter(scene), let images = painter.paintParts(apart: apart), let end = painter.end,
              let back = images[.back], let level = images[.level], let front = images[.front] else { return nil }
        let strong = Color(cgColor: end.color.cg())
        let parts = Parts(back: back, level: level, front: front, edge: UsageFlowEdge(
            look: .standard, start: end.start, front: end.front, width: scene.size.width, height: end.height, topRadius: end.radius,
            color: strong.opacity(theme.fillOpacity / 100), strong: strong, isSmall: scene.kind == .capsule), figure: painter.figure)
        keptParts[scene.providerID] = (scene, parts)
        return parts
    }

    private struct IconKey: Hashable { let art: String; let part: AUVThemeShelf.Part; let place: AUVTheme.Place; let turned: Bool; let side: Int }
    private static var icons: [IconKey: CGImage] = [:]

    /// The character's face or the person's own picture, small; nil where the
    /// theme keeps the agent's logo.
    static func icon(_ theme: AUVTheme, side: Int, state: Int = 0) -> CGImage? {
        let store = AUVThemeStore.shared
        guard side > 0, theme.avatar != .logo, let info = store.info(theme.art) else { return nil }
        let isFace = theme.avatar == .face, face = isFace ? info.face(state) : nil, pose = info.pose(0)
        // Before avatars had a picture of their own, the card's icon was used.
        guard let part: AUVThemeShelf.Part = isFace ? face.map({ .face($0) }) ?? pose.map({ .pose($0) }) : info.hasAvatar == true ? .avatar : info.hasMark ? .mark : nil else { return nil }
        let place = isFace ? theme.place(part) : .init()
        let key = IconKey(art: theme.art, part: part, place: place, turned: isFace && (face == nil ? theme.isTurned(pose ?? 0) : theme.isTurned(part)), side: side)
        if let known = icons[key] { return known }
        guard let made = AUVThemeStash.images("icon/\(key)", { autoreleasepool {
            guard let image = store.shelf?.image(theme.art, part), let pixels = AUVThemePixels(side, side) else { return [] }
            let c = pixels.context, full = CGFloat(side)
            if isFace { c.addEllipse(in: CGRect(x: 0, y: 0, width: side, height: side)); c.clip() }
            if key.turned { c.translateBy(x: full, y: 0); c.scaleBy(x: -1, y: 1) }
            c.interpolationQuality = .high
            // A face fills the circle; the person's own picture is shown whole.
            let whole = CGFloat(max(image.width, image.height))
            let shown = isFace ? AUVThemeFace.area(face == nil ? AUVThemeFace.head(image) : AUVThemeFace.outer(image), place)
                : CGRect(x: (CGFloat(image.width) - whole) / 2, y: (CGFloat(image.height) - whole) / 2, width: whole, height: whole)
            let scale = full / shown.width, size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            c.draw(image, in: CGRect(x: -shown.minX * scale, y: full - size.height + shown.minY * scale, width: size.width, height: size.height))
            return [pixels.image].compactMap { $0 }
        } }).first else { return nil }
        if icons.count > 32 { icons = [:] }
        icons[key] = made
        return icons[key]
    }

    /// Nothing flows any more.
    static func forgetParts() { keptParts = [:] }

    /// The cards as they were drawn last; the faces beside names stay.
    static func forgetCards() {
        (kept, order, keptLayers, layerOrder, keptParts) = ([:], [], [:], [], [:])
        AUVThemePainter.forgetSprites()
    }

    static func forget() {
        kept = [:]
        icons = [:]
        order = []
        AUVThemePortraits.forget()
        keptLayers = [:]
        layerOrder = []
        keptParts = [:]
        AUVThemePainter.forgetSprites()
    }

    private static func painter(_ scene: AUVThemeScene) -> AUVThemePainter? {
        let store = AUVThemeStore.shared
        return AUVThemePainter(scene, shelf: store.shelf, info: store.info(scene.theme.art))
    }
}
