import SwiftUI

/// An agent's character large in the main window: at the foot of the sidebar,
/// at the head of its page, or behind it. The small one on the page's card and
/// the face beside the name then stay away, so that it is there only once.
struct AUVThemePortrait: View {
    @ObservedObject private var store = AUVThemeStore.shared
    @ObservedObject private var cheer = UsageCheer.shared
    @ObservedObject private var turns = AUVThemeTurns.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auvThemeMoves) private var moves
    @Environment(\.displayScale) private var displayScale
    let providerID: String
    let reading: UsageGaugeReading?
    let size: CGSize
    /// Drawn looking to the right; on the right side it looks back at the page.
    var looksBack = false

    var body: some View {
        if let theme = store.theme(for: providerID), let figure = figure(theme) {
            AUVThemeFigureView(figure: figure.figure, size: size)
                .frame(width: size.width, height: size.height)
                // A picture that ends in a straight cut fades; one standing on its feet does not.
                .mask {
                    if figure.isWhole { Color.black } else {
                        LinearGradient(stops: [.init(color: .black, location: 0.92), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .opacity(isOld ? 0.5 : 1)
                .saturation(isOld ? 0.35 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// What it shows is old, or there is nothing to show.
    private var isOld: Bool { reading?.isOutdated ?? true }

    private func figure(_ theme: AUVTheme) -> (figure: AUVThemeFigure, isWhole: Bool)? {
        let isAlive = moves && theme.moves && !reduceMotion && !isOld, info = store.info(theme.art)
        let turn = isAlive ? { turns.state(providerID) } : nil
        let pick = reading.map { AUVThemeScene.pick($0, cheers: cheer.holds(providerID), turn: turn, info: info) } ?? .init(state: 2)
        // The whole figure stands there, but for the moment it cheers.
        if case let .body(body)? = info?.large(pick, body: turn?() ?? 0, onPhone: false, moves: isAlive), let shape = AUVThemePortraits.shape(theme.art, body) {
            let isWhole = AUVThemeWhole.isWhole(shape, in: size)
            guard let drawn = AUVThemePortraits.body(theme, body, isWhole: isWhole, scale: displayScale, tall: size.height), let first = drawn.frames.first else { return nil }
            let box = AUVThemeWhole.stand(CGSize(width: first.width, height: first.height), theme.place(.body(body)), in: size)
            return (AUVThemeFigure(id: .init(art: theme.art, part: drawn.part, width: first.width, height: first.height, cell: drawn.cell, count: 1, extra: isWhole ? 1 : 0),
                                   frames: [first], box: box, floor: size.height, isTurned: theme.isTurned(.body(body)) != looksBack,
                                   cell: drawn.cell > 0 ? box.height / CGFloat(first.height) : 0, pace: 1, isTired: reading?.primaryTier == .low), isWhole)
        }
        guard let drawn = AUVThemePortraits.drawn(theme, pose: pick.state, version: pick.version, scale: displayScale, tall: size.height), let first = drawn.frames.first else { return nil }
        let box = theme.stand(CGSize(width: first.width, height: first.height), pose: drawn.pose, in: size)
        return (AUVThemeFigure(
            id: .init(art: theme.art, part: drawn.part, width: first.width, height: first.height, cell: drawn.cell, count: isAlive ? drawn.frames.count : 1),
            frames: isAlive ? drawn.frames : [first], box: box, floor: size.height,
            isTurned: theme.isTurned(drawn.pose) != looksBack,
            cell: drawn.cell > 0 ? box.height / CGFloat(first.height) : 0, pace: drawn.pace, isTired: reading?.primaryTier == .low), false)
    }
}

/// Where the main window shows it, as far as there is room.
public enum AUVThemePortraitPlan {
    /// As high as the pictures are still sharp.
    static let tallest: CGFloat = 210, least: CGFloat = 120
    /// A whole figure is no higher than this.
    static let tallestWhole: CGFloat = 420
    /// So wide a page can carry it beside its modules.
    static let wide: CGFloat = 720

    /// How high in the sidebar, below a list that ends at `end`; nil without room.
    /// `shape` is the width of a whole figure to its height.
    public static func side(width: CGFloat, height: CGFloat, listEnd end: CGFloat, shape: CGFloat? = nil) -> CGFloat? {
        if let shape {
            let tall = min(tallestWhole, (width / shape).rounded(.down), height - end - 8)
            if tall >= AUVThemeWhole.least { return tall }
        }
        let tall = min(tallest, (width * 1.06).rounded(.down), height - end - 8)
        return tall >= least ? tall : nil
    }

    /// What a page does with its width; a narrow one has it at its head.
    static func place(_ wanted: AUVTheme.Portrait, width: CGFloat) -> AUVTheme.Portrait {
        wanted == .back && width < wide ? .top : wanted
    }

    /// How high it stands behind a page: a whole figure nearly fills it.
    @MainActor static func behind(_ height: CGFloat, _ providerID: String) -> CGFloat {
        let store = AUVThemeStore.shared, hasBody = store.theme(for: providerID).flatMap { store.info($0.art)?.body() } != nil
        return min((height * 0.9).rounded(), hasBody ? 900 : 480)
    }

    /// The modules' column with the character on their right.
    static func column(_ width: CGFloat) -> CGFloat { min(520, max(360, (width * 0.54).rounded())) }
}

/// The large figures that were shown last.
@MainActor
enum AUVThemePortraits {
    struct Drawn { let moments: AUVThemeMoments; @MainActor var frames: [CGImage] { moments.images }; let part: AUVThemeShelf.Part; let pose, cell: Int; let pace: Double }
    private struct Key: Hashable { let art: String; let part: AUVThemeShelf.Part; let cell: Int; var tall = 0; var isWhole = false }
    private static var shapes: [String: CGFloat] = [:]

    /// The width of a whole figure to its height, without opening the picture.
    static func shape(_ art: String, _ body: Int) -> CGFloat? {
        let key = "\(art)/\(body)"
        if let known = shapes[key] { return known }
        guard let size = AUVThemeStore.shared.shelf?.size(art, .body(body)), size.height > 0 else { return nil }
        shapes[key] = size.width / size.height
        return shapes[key]
    }

    /// A whole figure, or the upper half of it, no finer than it is shown.
    static func body(_ theme: AUVTheme, _ index: Int, isWhole: Bool, scale: CGFloat, tall: CGFloat) -> Drawn? {
        let cell = theme.texture == .pixel ? max(1, Int((theme.cell.side * 1.6 * scale).rounded())) : 0
        // In steps, so that a window being resized does not draw it anew each time.
        let high = Int((tall * scale / 200).rounded(.up)) * 200, key = Key(art: theme.art, part: .body(index), cell: cell, tall: high, isWhole: isWhole)
        if let drawn = known[key] { return drawn }
        let shelf = AUVThemeStore.shared.shelf, art = theme.art
        guard let moments = read(key, {
            guard var image = shelf?.image(art, .body(index)) else { return [] }
            if !isWhole { image = AUVThemeWhole.upper(image) }
            if image.height > high { image = image.resized(image.width * high / image.height, high) ?? image }
            return finished(image, cell: cell, scale: scale, tall: tall).map { [$0] } ?? []
        }) else { return nil }
        return keep(Drawn(moments: moments, part: .body(index), pose: 0, cell: cell, pace: 1), key)
    }

    private static func read(_ key: Key, _ make: @escaping @MainActor () -> [CGImage]) -> AUVThemeMoments? {
        let name = "portrait/\(key.art)/\(key.part.file)/\(key.cell)/\(key.tall)/\(key.isWhole)"
        func once() -> [CGImage] { autoreleasepool { AUVThemeStash.images(name) { make().map(AUVThemeOneCopy.image) } } }
        let images = once()
        return images.isEmpty ? nil : AUVThemeMoments(images, again: once)
    }

    private static func keep(_ made: Drawn, _ key: Key) -> Drawn {
        known[key] = made
        order.append(key)
        while order.count > most { known[order.removeFirst()] = nil }
        AUVThemeRest.touched()
        return made
    }
    private static var known: [Key: Drawn] = [:], order: [Key] = []

    /// Where this agent's character stands in the main window; `none` for one
    /// that has no character.
    static func place(_ providerID: String) -> AUVTheme.Portrait {
        let store = AUVThemeStore.shared
        guard let theme = store.theme(for: providerID), theme.showsCharacter, let info = store.info(theme.art), info.hasCharacter || info.body() != nil else { return .none }
        return theme.portrait
    }

    /// `tall` is how high the place is where it is shown, in points.
    static func drawn(_ theme: AUVTheme, pose wanted: Int, version: Int = 0, scale: CGFloat, tall: CGFloat = 1024) -> Drawn? {
        let store = AUVThemeStore.shared
        guard let info = store.info(theme.art), let pose = info.pose(wanted, version), let shelf = store.shelf else { return nil }
        let cell = theme.texture == .pixel ? max(1, Int((theme.cell.side * 1.6 * scale).rounded())) : 0
        let high = max(200, Int((tall * scale / 100).rounded(.up)) * 100), key = Key(art: theme.art, part: .pose(pose), cell: cell, tall: cell > 0 ? 0 : high)
        if let drawn = known[key] { return drawn }
        let art = theme.art
        func small(_ image: CGImage) -> CGImage? {
            finished(cell == 0 && image.height > high ? image.resized(image.width * high / image.height, high) ?? image : image, cell: cell, scale: scale)
        }
        if let strip = info.strip(pose), let moments = read(key, {
            guard let whole = shelf.image(art, .strip(pose)) else { return [] }
            let all = AUVThemeStrip(image: whole, count: strip.count, pace: strip.pace)
            return (0..<strip.count).compactMap { all.frame($0).flatMap(small) }
        }) { return keep(Drawn(moments: moments, part: .strip(pose), pose: pose, cell: cell, pace: strip.pace), key) }
        return read(key) { shelf.image(art, .pose(pose)).flatMap(small).map { [$0] } ?? [] }
            .map { keep(Drawn(moments: $0, part: .pose(pose), pose: pose, cell: cell, pace: 1), key) }
    }

    private static let most = 8
    static func forget() { (known, order, shapes) = ([:], [], [:]); AUVPosterStore.forget() }
    /// What is on the screen has its own hold on its pictures, and is found again.
    static func letGo(unused seconds: Double) { for drawn in known.values { drawn.moments.letGo(unused: seconds) } }

    private static func finished(_ frame: CGImage, cell: Int, scale: CGFloat, tall: CGFloat = AUVThemePortraitPlan.tallest) -> CGImage? {
        guard cell > 0 else {
            guard let p = AUVThemePixels(frame.width, frame.height, frame) else { return nil }
            cleanEdges(p)
            return p.image
        }
        let tall = max(8, Int(tall * scale) / cell)
        guard let p = AUVThemePixels(max(1, frame.width * tall / max(1, frame.height)), tall, frame) else { return nil }
        p.forEach { p in
            p.r = (p.r + 8) / 17 * 17; p.g = (p.g + 8) / 17 * 17; p.b = (p.b + 8) / 17 * 17
            p.a = p.a > 118 ? 255 : 0
        }
        return p.image
    }

    /// Pictures come on magenta, and a little of it stays between strands of
    /// hair: unseen on a card, but not at this size. Taken out beside clear
    /// ground only, and never from a character that is itself pink or violet.
    static func cleanEdges(_ p: AUVThemePixels, reach: Int = 5) {
        let w = p.width, h = p.height
        func excess(_ q: UnsafeMutablePointer<UInt8>) -> Int { min(Int(q[0]), Int(q[2])) - Int(q[1]) }
        // How far from clear ground, up to `reach`.
        var far = [UInt8](repeating: UInt8(reach + 1), count: w * h)
        for y in 0..<h { for x in 0..<w where p.at(x, y)[3] < 40 { far[y * w + x] = 0 } }
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x
            if x > 0 { far[i] = min(far[i], far[i - 1] + 1) }
            if y > 0 { far[i] = min(far[i], far[i - w] + 1) }
        } }
        for y in stride(from: h - 1, through: 0, by: -1) { for x in stride(from: w - 1, through: 0, by: -1) {
            let i = y * w + x
            if x < w - 1 { far[i] = min(far[i], far[i + 1] + 1) }
            if y < h - 1 { far[i] = min(far[i], far[i + w] + 1) }
        } }
        var inside = 0, own = 0
        for y in 0..<h { for x in 0..<w where far[y * w + x] > reach {
            inside += 1
            if excess(p.at(x, y)) > 14 { own += 1 }
        } }
        guard inside > 0, Double(own) / Double(inside) < 0.03 else { return }
        // From the edge on into each strand, as far as the tint goes.
        var front: [(at: Int, left: Int)] = []
        var isDone = [Bool](repeating: false, count: w * h)
        func take(_ i: Int, _ left: Int) {
            guard !isDone[i], far[i] > 0, excess(p.at(i % w, i / w)) > 8 else { return }
            isDone[i] = true
            front.append((i, left))
        }
        for i in far.indices where (1...UInt8(reach)).contains(far[i]) { take(i, 26) }
        while let (i, left) = front.popLast() {
            if left > 0 {
                if i % w > 0 { take(i - 1, left - 1) }
                if i % w < w - 1 { take(i + 1, left - 1) }
                if i >= w { take(i - w, left - 1) }
                if i + w < far.count { take(i + w, left - 1) }
            }
            let q = p.at(i % w, i / w), much = excess(q)
            q[0] = UInt8(Int(q[0]) - much / 4)
            q[2] = UInt8(Int(q[2]) - much)
        }
    }
}

extension EnvironmentValues {
    /// The character stands large beside this page, so its card has none.
    @Entry var auvPortraitIsShown = false
    /// The editor shows a state's second picture.
    @Entry var auvThemeSecond = false
}

/// At the foot of the main window's list of agents.
public struct AUVSidePortrait: View {
    @ObservedObject private var store: UsageStore
    @ObservedObject private var themes = AUVThemeStore.shared
    private let providerID: ProviderProductID
    private let room: CGSize
    private let listEnd: CGFloat

    public init(store: UsageStore, providerID: ProviderProductID, room: CGSize, listEnd: CGFloat) {
        (self.store, self.providerID, self.room, self.listEnd) = (store, providerID, room, listEnd)
    }

    @MainActor public static func height(_ providerID: ProviderProductID, room: CGSize, listEnd: CGFloat) -> CGFloat? {
        // Before the list has been measured there is nothing to stand below.
        guard listEnd > 0, AUVThemePortraits.place(providerID.rawValue) == .side else { return nil }
        let art = AUVThemeStore.shared.theme(for: providerID.rawValue)?.art ?? ""
        let shape = AUVThemeStore.shared.info(art)?.body().flatMap { AUVThemePortraits.shape(art, $0) }
        return AUVThemePortraitPlan.side(width: room.width, height: room.height, listEnd: listEnd, shape: shape)
    }

    public var body: some View {
        if let tall = Self.height(providerID, room: room, listEnd: listEnd) {
            AUVThemePortrait(providerID: providerID.rawValue,
                             reading: store.productInventory.provider(providerID).flatMap { UsageGaugeReading.from(provider: $0, language: store.language) },
                             size: CGSize(width: room.width, height: tall))
        }
    }
}

extension View {
    /// Tells an agent's page whether its character stands in the sidebar.
    public func auvPortraitAside(_ isShown: Bool) -> some View { environment(\.auvPortraitIsShown, isShown) }
}
