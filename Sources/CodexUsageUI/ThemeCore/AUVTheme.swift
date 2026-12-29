import Foundation

/// How a person wants a card drawn: plain data, its pictures kept apart.
/// Anything unknown or out of range in a file becomes the default, so a
/// theme from a newer or broken file never spoils a card.
public struct AUVTheme: Codable, Hashable, Sendable {
    public enum Texture: String, Codable, CaseIterable, Sendable { case smooth, pixel }
    public enum Cell: String, Codable, CaseIterable, Sendable {
        case fine, medium, coarse
        var side: Double { switch self { case .fine: 1; case .medium: 1.5; case .coarse: 2 } }
    }
    public enum Fill: String, Codable, CaseIterable, Sendable { case flat, picture }
    public enum Shade: String, Codable, CaseIterable, Sendable { case system, light, dark }
    public enum Frame: String, Codable, CaseIterable, Sendable { case wrap, bar, line, none }
    public enum Icon: String, Codable, CaseIterable, Sendable { case logo, face, own, none }
    public enum Edge: String, Codable, CaseIterable, Sendable { case round, flat, wave, cloud, saw, pixel, soft }
    public enum FigurePlace: String, Codable, CaseIterable, Sendable { case follow, right }
    public enum FigureFont: String, Codable, CaseIterable, Sendable { case system, serif, heavy, round, own }
    public enum TextFont: String, Codable, CaseIterable, Sendable { case system, serif, round, mono }
    /// The agent's picture in lists and on its page, apart from the card's icon.
    public enum Avatar: String, Codable, CaseIterable, Sendable { case logo, face, own }

    /// One set of colours, "#rrggbb"; empty is chosen by AUV.
    public struct Inks: Codable, Hashable, Sendable {
        /// The card: its level, its empty part, 7D's band, and its words.
        public var main = "", ground = "", frame = "", figure = ""
        /// The page around it: background, panels, words, and icons and buttons.
        public var page = "", panel = "", text = "", accent = ""

        public init() {}

        static let all: [WritableKeyPath<Inks, String> & Sendable] = [\.main, \.ground, \.frame, \.figure, \.page, \.panel, \.text, \.accent]

        enum CodingKeys: String, CodingKey { case main, ground, frame, figure, page, panel, text, accent }

        public init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            func read(_ key: CodingKeys) -> String { (try? box.decode(String.self, forKey: key)) ?? "" }
            (main, ground, frame, figure) = (read(.main), read(.ground), read(.frame), read(.figure))
            (page, panel, text, accent) = (read(.page), read(.panel), read(.text), read(.accent))
        }
    }
    public enum Legibility: String, Codable, CaseIterable, Sendable { case automatic, outline, plate, plain }

    /// The folder of its pictures; empty has none.
    public var art = ""

    public var texture = Texture.smooth
    public var cell = Cell.fine

    public var fill = Fill.flat
    public var light = Inks()
    public var dark = Inks()
    /// Amber under half, red under a fifth.
    public var warns = true
    public var fillOpacity = 100.0
    public var groundOpacity = 100.0
    public var frameOpacity = 100.0
    public var shade = Shade.system

    public var frame = Frame.wrap
    public var icon = Icon.logo
    public var avatar = Avatar.logo
    public var edge = Edge.round
    public var radius = 14.0
    public var showsReset = true
    public var showsWeek = true

    public var showsCharacter = true
    public var characterSize = 100.0
    /// How much of the character is shown, from the head down.
    public var characterCrop = 100.0
    public var flips = false
    /// Which of the four poses are turned round on their own.
    public var turned = [false, false, false, false]
    /// How one state differs from what is set for all four, so that a change
    /// for all still moves every one: size, what is shown, and its place to
    /// the left or right in parts of its own width.
    public var sizes = [0.0, 0, 0, 0]
    public var crops = [0.0, 0, 0, 0]
    public var shifts = [0.0, 0, 0, 0]
    public var sticker = true
    /// It breathes, and does what its pictures show it doing.
    public var moves = true

    public var figurePlace = FigurePlace.follow
    public var figureSize = 100.0
    public var figureFont = FigureFont.system
    /// One of this Mac's own typefaces, for `FigureFont.own`.
    public var figureFamily = ""
    public var textFont = TextFont.system
    public var legibility = Legibility.automatic

    public init() {}

    public func inks(_ isDark: Bool) -> Inks { isDark ? dark : light }

    /// One colour for both light and dark.
    public var mainColor: String { get { light.main } set { light.main = newValue; dark.main = newValue } }
    public var groundColor: String { get { light.ground } set { light.ground = newValue; dark.ground = newValue } }
    public var frameColor: String { get { light.frame } set { light.frame = newValue; dark.frame = newValue } }

    /// What a state has in the end.
    public func size(_ pose: Int) -> Double { min(142, max(60, characterSize + sizes[pose])) }
    public func crop(_ pose: Int) -> Double { min(100, max(20, characterCrop + crops[pose])) }
    /// Where a figure stands that fills its place: sized and moved only by
    /// what its state has of its own.
    func stand(_ figure: CGSize, pose: Int, in room: CGSize) -> CGRect {
        let share = figure.width / max(1, figure.height), full = min(room.height, room.width / share)
        let tall = min(room.height, full * CGFloat(size(pose) / characterSize)), wide = tall * share
        return CGRect(x: (room.width - wide) / 2 + wide * CGFloat(shifts[pose]) / 100, y: room.height - tall, width: wide, height: tall)
    }

    public static let shiftRange = -40.0...40.0

    /// Back to what all four have.
    public mutating func evenOut(_ pose: Int) { (sizes[pose], crops[pose], shifts[pose], turned[pose]) = (0, 0, 0, false) }
    public func isTuned(_ pose: Int) -> Bool { sizes[pose] != 0 || crops[pose] != 0 || shifts[pose] != 0 || turned[pose] }

    static let ranges: [(path: WritableKeyPath<AUVTheme, Double> & Sendable, range: ClosedRange<Double>)] = [
        (\.fillOpacity, 0...100), (\.groundOpacity, 0...100), (\.frameOpacity, 0...100), (\.radius, 0...18),
        (\.characterSize, 60...142), (\.characterCrop, 20...100), (\.figureSize, 80...150),
    ]

    enum CodingKeys: String, CodingKey {
        case art, texture, cell, fill, light, dark, warns, fillOpacity, groundOpacity, frameOpacity, shade
        case frame, icon, avatar, edge, radius, showsReset, showsWeek
        case showsCharacter, characterSize, characterCrop, flips, turned, sizes, crops, shifts, sticker, moves
        case figurePlace, figureSize, figureFont, figureFamily, textFont, legibility
    }

    /// How the first themes were saved: one colour for light and dark.
    private enum OldKeys: String, CodingKey { case mainColor, groundColor, frameColor }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ path: WritableKeyPath<AUVTheme, Value>) {
            if let value = try? box.decode(Value.self, forKey: key) { self[keyPath: path] = value }
        }
        read(.art, \.art); read(.texture, \.texture); read(.cell, \.cell); read(.fill, \.fill)
        read(.light, \.light); read(.dark, \.dark)
        if !box.contains(.light), !box.contains(.dark), let old = try? decoder.container(keyedBy: OldKeys.self) {
            mainColor = (try? old.decode(String.self, forKey: .mainColor)) ?? ""
            groundColor = (try? old.decode(String.self, forKey: .groundColor)) ?? ""
            frameColor = (try? old.decode(String.self, forKey: .frameColor)) ?? ""
        }
        read(.warns, \.warns); read(.fillOpacity, \.fillOpacity); read(.groundOpacity, \.groundOpacity)
        read(.frameOpacity, \.frameOpacity); read(.shade, \.shade)
        read(.frame, \.frame); read(.icon, \.icon); read(.avatar, \.avatar); read(.edge, \.edge); read(.radius, \.radius)
        read(.showsReset, \.showsReset); read(.showsWeek, \.showsWeek)
        read(.showsCharacter, \.showsCharacter); read(.characterSize, \.characterSize); read(.characterCrop, \.characterCrop)
        read(.flips, \.flips); read(.turned, \.turned); read(.sizes, \.sizes); read(.crops, \.crops); read(.shifts, \.shifts)
        read(.sticker, \.sticker); read(.moves, \.moves)
        read(.figurePlace, \.figurePlace); read(.figureSize, \.figureSize); read(.figureFont, \.figureFont)
        read(.figureFamily, \.figureFamily); read(.textFont, \.textFont)
        read(.legibility, \.legibility)
        // The icon used to stand for both.
        if !box.contains(.avatar) { avatar = icon == .face ? .face : icon == .own ? .own : .logo }
        tidy()
    }

    /// Everything back within what a card can draw.
    public mutating func tidy() {
        for (path, range) in Self.ranges {
            let value = self[keyPath: path]
            self[keyPath: path] = value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : AUVTheme()[keyPath: path]
        }
        for set in [\AUVTheme.light, \.dark] {
            for ink in Inks.all where AUVThemeColor(hex: self[keyPath: set][keyPath: ink]) == nil { self[keyPath: set][keyPath: ink] = "" }
        }
        if figureFamily.count > 120 { figureFamily = "" }
        if turned.count != 4 { turned = [false, false, false, false] }
        for (path, range) in [(\AUVTheme.sizes, -82.0...82.0), (\.crops, -80...80), (\.shifts, Self.shiftRange)] {
            let list = self[keyPath: path]
            self[keyPath: path] = list.count == 4 ? list.map { $0.isFinite ? min(range.upperBound, max(range.lowerBound, $0)) : 0 } : [0, 0, 0, 0]
        }
        if !AUVThemeShelf.isName(art) { art = "" }
    }

    /// Whole arrangements to start from; every part can still be changed.
    public enum Layout: CaseIterable, Sendable { case standard, minimal }

    public mutating func arrange(_ layout: Layout) {
        figurePlace = .follow
        switch layout {
        case .standard: frame = .wrap; icon = .logo; characterSize = 100
        case .minimal: frame = .none; icon = .none; characterSize = 135
        }
    }
}

/// Every theme a person has: one for all agents, and agents with their own.
public struct AUVThemeSet: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable {
        /// An agent does what "all agents" does.
        case follow
        /// AUV's own look, no theme.
        case plain
        case own
    }

    public struct Slot: Codable, Equatable, Sendable {
        public var mode: Mode
        /// Kept while another mode is chosen, to come back to.
        public var theme: AUVTheme
        public init(mode: Mode, theme: AUVTheme = AUVTheme()) {
            self.mode = mode
            self.theme = theme
        }
    }

    /// Which kept theme this came from, and what it was then.
    public struct Saved: Codable, Equatable, Sendable {
        var id: String
        var all: Slot
        var agents: [String: Slot]
    }

    public static let format = 1
    public var format = Self.format
    public var all = Slot(mode: .plain)
    /// By the agent's key, as `AUVThemeSet.key` gives it.
    public var agents: [String: Slot] = [:]
    public var prompt = AUVThemePrompt()
    /// The kept theme it came from.
    public var saved: Saved?
    /// The name a person signs their themes with.
    public var author = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case format, all, agents, prompt, saved, author }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        format = try box.decode(Int.self, forKey: .format)
        guard format == Self.format else {
            throw DecodingError.dataCorruptedError(forKey: .format, in: box, debugDescription: "unknown format")
        }
        all = try box.decode(Slot.self, forKey: .all)
        if all.mode == .follow { all.mode = .plain }
        // One by one: an agent that cannot be read never takes the others along.
        agents = (try? box.decode([String: Maybe].self, forKey: .agents))?.compactMapValues(\.slot) ?? [:]
        prompt = (try? box.decode(AUVThemePrompt.self, forKey: .prompt)) ?? AUVThemePrompt()
        saved = try? box.decodeIfPresent(Saved.self, forKey: .saved)
        author = (try? box.decode(String.self, forKey: .author)) ?? ""
    }

    private struct Maybe: Decodable {
        let slot: Slot?
        init(from decoder: Decoder) throws { slot = try? Slot(from: decoder) }
    }

    /// One key per agent, whichever of its sources a card names.
    public static func key(_ providerID: String) -> String {
        DesktopAgentLogoAsset.resolve(providerID: providerID)?.rawValue ?? providerID
    }

    /// The theme a card wears, or nil for AUV's own look.
    public func theme(for providerID: String) -> AUVTheme? {
        let slot = agents[Self.key(providerID)]
        switch slot?.mode ?? .follow {
        case .own: return slot?.theme
        case .plain: return nil
        case .follow: return all.mode == .own ? all.theme : nil
        }
    }

    var arts: Set<String> { Set(([all] + agents.values).map(\.theme.art)).subtracting([""]) }
}
