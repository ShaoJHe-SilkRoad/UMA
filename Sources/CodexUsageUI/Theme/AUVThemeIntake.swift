import AppKit
import CoreGraphics
import Foundation

/// Pictures for a whole theme, however they come: large sheets, single ones
/// named after their place, a folder of them or a zip an AI put together.
struct AUVThemeIntake: Sendable {
    /// One file, with its name, as it was handed over.
    struct Item: Sendable {
        var name = ""
        var url: URL?
        var data: Data?
        func read() -> Data? { data ?? url.flatMap { try? Data(contentsOf: $0) } }
    }

    struct Result: Sendable {
        var pieces = AUVThemeReader.Pieces()
        /// Said by their names, and not made out at all.
        var named = 0, missed = 0
        /// Moved by itself.
        var films = 0
        /// What the one large picture that was asked for lacks.
        var shortfall: AUVThemeShortfall?
    }

    /// One after the other: each takes as much memory as a large picture.
    static func read(_ items: [Item], as sheet: AUVThemeReader.Sheet? = nil) async -> Result {
        await Task.detached(priority: .userInitiated) {
            var out = Result(), states = [AUVThemeReader.State?](repeating: nil, count: AUVThemeShelf.places), moments: [Int: [Int: CGImage]] = [:]
            func add(_ new: AUVThemeReader.Pieces) {
                // A second sheet of the same kind is the second version.
                out.pieces.add(out.pieces.parts.isDisjoint(with: new.parts) ? new : new.second)
            }
            for item in items.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                let found = sheet == nil ? AUVThemeNames.part(item.name) : nil
                if found != nil { out.named += 1 }
                if let reel = await reel(item) {
                    out.films += 1
                    var part = AUVThemeShelf.Part.phone(0)
                    if case let .part(wanted) = found { part = wanted }
                    guard let cut = AUVThemeReader.lift(reel, height: phoneHeight) else { out.missed += 1; continue }
                    var new = AUVThemeReader.Pieces()
                    switch part {
                    case let .pose(place), let .strip(place): new.images[.pose(place)] = cut.still; new.strips[.strip(place)] = cut.strip
                    case let .phone(version): new.strips[.phone(version)] = cut.strip
                    default: new.images[part] = cut.still
                    }
                    add(new)
                    continue
                }
                guard let data = item.read(), let picture = AUVThemeShelf.decode(data, longest: 4096) else { out.missed += 1; continue }
                // "全身.png" may well hold both figures, "头像.png" all the faces.
                if case let .part(part)? = found, let several = AUVThemeReader.several(picture, of: part) { add(several); continue }
                switch found {
                case let .moment(version, index)?: moments[version, default: [:]][index] = picture.limited(to: 1600)
                case let .part(.phone(version))?:
                    // Eight moments on one picture.
                    guard let strip = AUVThemeReader.pieces(picture, as: .phone)?.strips[.phone(0)] else { out.missed += 1; continue }
                    out.pieces.strips[.phone(version)] = strip
                case let .part(.pose(place))?, let .part(.strip(place))?:
                    if let state = AUVThemeReader.state(picture) { states[place] = state } else { out.missed += 1 }
                case let .part(part)?:
                    if let new = AUVThemeReader.piece(picture, for: part) { out.pieces.add(new) } else { out.missed += 1 }
                case nil:
                    let new = AUVThemeReader.pieces(picture, as: sheet)
                    if let new { add(new) } else { out.missed += 1 }
                    if let sheet, items.count == 1 { out.shortfall = AUVThemeShortfall.of(picture, as: sheet, read: new) }
                }
            }
            if states.contains(where: { $0 != nil }) {
                let made = AUVThemeReader.gather(states)
                for place in states.indices {
                    out.pieces.images[.pose(place)] = made.poses[place] ?? out.pieces.images[.pose(place)]
                    out.pieces.strips[.strip(place)] = made.strips[place] ?? out.pieces.strips[.strip(place)]
                }
                if out.pieces.squares.isEmpty { out.pieces.squares = states.compactMap { $0?.squares }.first { !$0.isEmpty } ?? [] }
            }
            for (version, frames) in moments where version < AUVThemeShelf.versions {
                let reel = AUVThemeFrames.Reel(frames: frames.keys.sorted().prefix(AUVThemeFrames.most).map { frames[$0]! }, pace: AUVThemeReader.phonePace)
                if let cut = AUVThemeReader.lift(reel, height: phoneHeight) { out.pieces.strips[.phone(version)] = cut.strip } else { out.missed += frames.count }
            }
            return out
        }.value
    }

    static let phoneHeight = 1100

    private static func reel(_ item: Item) async -> AUVThemeFrames.Reel? {
        if let url = item.url, AUVThemeFrames.isFilm(url) { return await AUVThemeFrames.read(film: url) }
        return item.read().flatMap(AUVThemeFrames.read)
    }

    // MARK: A folder or a zip

    /// Pictures by agent, "" for everyone's, and what a page beside them says.
    struct Bundle: Sendable {
        var groups: [String: [Item]] = [:]
        var name: String?, author: String?
        var colours: [String: [String]] = [:]
        var credits: [String: AUVThemeCredit] = [:]
        /// Nothing in it says for whom it is.
        var isPlain: Bool { groups.keys.allSatisfy(\.isEmpty) && name == nil }
    }

    private struct Page: Decodable {
        struct Agent: Decodable { var colours: [String]?; var colors: [String]?; var credit: AUVThemeCredit? }
        var name: String?, author: String?, colours: [String]?, colors: [String]?, credit: AUVThemeCredit?
        var agents: [String: Agent]?
    }

    static func bundle(zip data: Data) -> Bundle? {
        AUVThemeZip.open(data).map { bundle(AUVThemePackage.tidied($0).map { ($0.name, Item(data: $0.data)) }) }
    }

    /// Two folders deep at most, and no more than a theme can hold.
    static func bundle(folder: URL) -> Bundle? {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        let depth = folder.standardizedFileURL.pathComponents.count
        var files: [(String, Item)] = []
        while let url = all.nextObject() as? URL, files.count < AUVThemeZip.mostEntries {
            let parts = Array(url.standardizedFileURL.pathComponents.dropFirst(depth))
            if parts.count > 3 { all.skipDescendants(); continue }
            let facts = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard facts?.isRegularFile == true, facts?.fileSize ?? 0 < AUVThemeZip.mostInOne else { continue }
            files.append((parts.joined(separator: "/"), Item(url: url)))
        }
        return bundle(files)
    }

    private static func bundle(_ files: [(name: String, item: Item)]) -> Bundle {
        var out = Bundle()
        for (path, item) in files {
            let parts = path.split(separator: "/").map(String.init), file = parts.last ?? path
            if file == AUVThemePackage.page {
                guard parts.count == 1, let page = item.read().flatMap({ try? JSONDecoder().decode(Page.self, from: $0) }) else { continue }
                (out.name, out.author) = (page.name, page.author)
                out.colours[""] = page.colours ?? page.colors
                out.credits[""] = page.credit
                for (agent, its) in page.agents ?? [:] { if let key = AUVThemeNames.agent(agent) { (out.colours[key], out.credits[key]) = (its.colours ?? its.colors, its.credit) } }
                continue
            }
            guard file != "preview.png", isPicture(file) else { continue }
            var item = item
            item.name = file
            out.groups[parts.dropLast().lazy.compactMap(AUVThemeNames.agent).first ?? "", default: []].append(item)
        }
        return out
    }

    private static func isPicture(_ name: String) -> Bool { ["png", "jpg", "jpeg", "webp", "heic", "gif", "tiff", "mov", "mp4", "m4v"].contains((name as NSString).pathExtension.lowercased()) }
}

extension AUVThemeReader.Pieces {
    /// All moved to the second version.
    var second: Self {
        func moved(_ part: AUVThemeShelf.Part) -> AUVThemeShelf.Part {
            switch part {
            case let .pose(place) where place < AUVThemeShelf.states: .pose(place + AUVThemeShelf.states)
            case let .strip(place) where place < AUVThemeShelf.states: .strip(place + AUVThemeShelf.states)
            case let .face(index) where index < 4: .face(index + 4)
            case .body(0): .body(1)
            case .phone(0): .phone(1)
            default: part
            }
        }
        var out = self
        out.images = Dictionary(images.map { (moved($0), $1) }) { a, _ in a }
        out.strips = Dictionary(strips.map { (moved($0), $1) }) { a, _ in a }
        return out
    }
}

extension AUVThemeShelf.Files {
    /// Puts new pictures in their places. A whole set takes the place of the
    /// one there was; `isOne` changes nothing but its own.
    mutating func take(_ pieces: AUVThemeReader.Pieces, isOne: Bool = false) throws {
        typealias Part = AUVThemeShelf.Part
        func image(_ part: Part) -> CGImage? { parts[part].flatMap { AUVThemeShelf.decode($0, longest: 400) } }
        func drop(_ isGone: (Part) -> Bool) { for part in Set(parts.keys).filter(isGone) { put(part, nil) } }
        if !isOne {
            func isCheer(_ place: Int) -> Bool { place % AUVThemeShelf.states == 3 }
            if pieces.isIdle, let new = pieces.images[.pose(0)] ?? pieces.images.values.first {
                let old = image(.pose(0))
                drop { part in
                    switch part {
                    case let .pose(place), let .strip(place): if !isCheer(place) { return true }
                    case .mini: return true
                    case .face, .body, .phone: break
                    case .photo, .mark, .avatar: return false
                    }
                    // Somebody else's go too, but not those that were put in just before.
                    guard let old, let its = image(part), !AUVThemeReader.isSame(old, new) else { return false }
                    return AUVThemeReader.likeness(old, its) > AUVThemeReader.likeness(new, its)
                }
            }
            if pieces.images.keys.contains(where: { if case let .pose(place) = $0 { isCheer(place) } else { false } }) {
                drop { if case let .pose(place) = $0 { isCheer(place) } else if case let .strip(place) = $0 { isCheer(place) } else { false } }
            }
            if pieces.images[.face(0)] != nil { drop { if case .face = $0 { true } else { false } } }
            if pieces.images[.body(0)] != nil { drop { if case .body = $0 { true } else { false } } }
            if pieces.strips[.phone(0)] != nil { drop { if case .phone = $0 { true } else { false } } }
        }
        for (part, image) in pieces.images {
            put(part, try AUVThemeShelf.data(image, for: part))
            if case let .pose(place) = part { put(.strip(place), nil) }
        }
        for (part, strip) in pieces.strips { put(part, try AUVThemeShelf.compact(strip.image), .init(count: strip.count, pace: strip.pace)) }
        // Only the whole figure: its upper half serves on the cards.
        if !parts.keys.contains(where: { if case .pose = $0 { true } else { false } }), let body = pieces.images[.body(0)],
           let bust = body.part(0, 0, body.width, body.height / 2).flatMap({ AUVThemeReader.level([$0])[0] }) {
            put(.pose(0), try AUVThemeShelf.data(bust, for: .pose(0)))
        }
        if !pieces.squares.isEmpty { squares = pieces.squares }
        if pieces.isIdle || hue == nil { hue = (pieces.images[.pose(0)] ?? pieces.images[.body(0)]).map(AUVThemeScheme.hue) ?? hue }
    }

    var hasPose: Bool { parts.keys.contains { if case .pose = $0 { true } else { false } } }
}

extension AUVThemeShelf {
    static func data(_ image: CGImage, for part: Part) throws -> Data {
        switch part {
        case .photo: try jpeg(image)
        case .mini, .mark, .avatar: try png(image)
        default: try compact(image)
        }
    }
}

extension AUVTheme {
    /// What new pictures ask of the settings.
    mutating func suit(_ pieces: AUVThemeReader.Pieces, isFirst: Bool, isOne: Bool = false) {
        let parts = pieces.parts
        for part in parts {
            if case let .pose(place) = part { evenOut(place) }
            placed[part.file] = nil
        }
        if pieces.images.keys.contains(where: { $0 != .photo && $0 != .mark && $0 != .avatar }) || !pieces.strips.isEmpty { showsCharacter = true }
        if pieces.isIdle, !isOne { characterCrop = 100; flips = false }
        if parts.contains(where: { if case .face = $0 { true } else { false } }), !isOne { avatar = .face }
        if parts.contains(where: { if case .body = $0 { true } else { false } }), portrait == .none { portrait = .side }
        if parts.contains(.photo) { fill = .picture }
        // Cut from a whole figure, the face needs to come closer.
        if isFirst, !parts.contains(where: { if case .pose = $0 { true } else { false } }), pieces.images[.body(0)] != nil { characterCrop = 55; flips = false }
        if isFirst { arrange(.minimal) }
    }
}

extension AUVThemeEditor {
    /// How many of each came in, for the line that says so.
    struct Counts: Equatable {
        var idle = 0, full = 0, body = 0, face = 0, phone = 0, bar = 0, missed = 0

        init(_ pieces: AUVThemeReader.Pieces, missed: Int = 0) {
            self.missed = missed
            for part in pieces.parts {
                switch part {
                case let .pose(place): if place % AUVThemeShelf.states == 3 { full += 1 } else { idle += 1 }
                case .body: body += 1
                case .face: face += 1
                case .phone: phone += 1
                case .photo: bar += 1
                case .strip, .mini, .mark, .avatar: break
                }
            }
        }

        func text(_ zh: Bool) -> String {
            let all = [(idle, "待机表情", "expressions"), (full, "加满表情", "filled up"), (body, "全身立绘", "whole figures"), (face, "头像", "faces"),
                       (phone, "动图", "moving"), (bar, "用量条背景", "bar picture")].filter { $0.0 > 0 }
            let list = all.map { zh ? "\($0.1) \($0.0) 张" : "\($0.0) \($0.2)" }.joined(separator: zh ? "、" : ", ")
            return (zh ? "已放入：\(list)。" : "Put in: \(list).") + (missed == 0 ? "" : zh ? "有 \(missed) 张没认出来。" : " \(missed) not recognised.")
        }
    }

    /// Into the theme being worked on. One step to take back.
    func put(_ pieces: AUVThemeReader.Pieces, missed: Int = 0, isOne: Bool = false, for target: String?) {
        let old = slot(for: target).theme
        var files = store.files(old.art)
        let isFirst = !files.hasPose, hadScheme = AUVThemeScheme.automatic.isWorn(by: old) || store.schemes(for: old.art).contains { $0.isWorn(by: old) }
        do {
            try files.take(pieces, isOne: isOne)
            let id = try store.keep(files), scheme = AUVThemeScheme(squares: pieces.squares)
            edit(for: target) { theme in
                theme.art = id
                theme.suit(pieces, isFirst: isFirst, isOne: isOne)
                if hadScheme, let scheme { scheme.dress(&theme) } else if hadScheme, pieces.isIdle, files.squares.isEmpty { AUVThemeScheme.automatic.dress(&theme) }
            }
            note = .pieces(Counts(pieces, missed: missed))
            store.chooseOwn()
        } catch {
            note = .notSaved
        }
    }

    /// For the place that was chosen, whatever the picture is called.
    func put(_ item: AUVThemeIntake.Item, at part: AUVThemeShelf.Part, for target: String?) async {
        guard !isReading else { return }
        isReading = true
        note = nil
        let read = await Task.detached(priority: .userInitiated) { () -> AUVThemeReader.Pieces? in
            if case let .phone(version) = part {
                let all = await AUVThemeIntake.read([item], as: .phone).pieces
                guard let strip = all.strips[.phone(0)] else { return nil }
                return AUVThemeReader.Pieces(strips: [.phone(version): strip])
            }
            return item.read().flatMap { AUVThemeShelf.decode($0, longest: 4096) }.flatMap { AUVThemeReader.piece($0, for: part) }
        }.value
        isReading = false
        guard var read else { return refuse(part.isPhone ? .stillFilm : .notAPicture) }
        read.squares = []
        put(read, isOne: true, for: target)
    }

    /// A folder or zip. For nobody in particular it goes into the theme being
    /// worked on; one with agents' names becomes a theme of its own.
    func take(_ bundle: AUVThemeIntake.Bundle, named fallback: String, for target: String?) async {
        guard !isReading else { return }
        guard !bundle.groups.isEmpty else { return refuse(.notATheme) }
        isReading = true
        note = nil
        var read: [String: AUVThemeIntake.Result] = [:]
        for (agent, items) in bundle.groups {
            read[agent] = await AUVThemeIntake.read(items)
            if let colours = bundle.colours[agent] ?? bundle.colours[""], read[agent]!.pieces.squares.isEmpty { read[agent]!.pieces.squares = Array(colours.filter { AUVThemeColor(hex: $0) != nil }.prefix(6)) }
        }
        isReading = false
        let missed = read.values.reduce(0) { $0 + $1.missed }
        read = read.filter { !$0.value.pieces.isEmpty }
        guard !read.isEmpty else { return refuse(.notStates) }
        if bundle.isPlain, let only = read[""] { return put(only.pieces, missed: missed, for: target) }
        do {
            var themes = AUVThemeSet(), package = AUVThemePackage(name: bundle.name ?? fallback, author: bundle.author, preview: nil, themes: themes, pictures: [:], hues: [:], squares: [:], strips: [:], phones: [:])
            var all = AUVThemeReader.Pieces()
            for (agent, result) in read {
                var files = AUVThemeShelf.Files(), theme = AUVTheme()
                let id = UUID().uuidString
                try files.take(result.pieces)
                theme.art = id
                theme.credit = bundle.credits[agent] ?? bundle.credits[""] ?? .init()
                theme.suit(result.pieces, isFirst: true)
                (AUVThemeScheme(squares: result.pieces.squares) ?? .automatic).dress(&theme)
                if agent.isEmpty { themes.all = .init(mode: .own, theme: theme) } else { themes.agents[agent] = .init(mode: .own, theme: theme) }
                package.pictures[id] = Dictionary(uniqueKeysWithValues: files.parts.map { ($0.key.file, $0.value) })
                package.hues?[id] = files.hue
                package.squares?[id] = files.squares
                package.strips?[id] = (0..<AUVThemeShelf.places).map { files.strips[.strip($0)] }
                package.phones?[id] = (0..<AUVThemeShelf.versions).map { files.strips[.phone($0)] }
                all.add(result.pieces)
            }
            package.themes = themes
            open(try package.file(), named: fallback)
            if note == .opened, missed > 0 { note = .openedPartly(missed) }
        } catch {
            note = .notSaved
        }
    }
}

extension AUVThemeShelf.Part {
    var isPhone: Bool { if case .phone = self { true } else { false } }
}
