import Foundation

/// Every theme with its pictures in one file: a zip with a folder for each
/// character and `theme.json` beside them. Themes from before that are one
/// page of JSON, and still open.
struct AUVThemePackage: Codable {
    var auvTheme = 2
    var name: String?
    var author: String?
    /// What it looks like, for lists and web pages.
    var preview: Data?
    var themes: AUVThemeSet
    var pictures: [String: [String: Data]]
    var hues: [String: Double]?
    var squares: [String: [String]]?
    var strips: [String: [AUVThemeShelf.Info.Strip?]]?
    var phones: [String: [AUVThemeShelf.Info.Strip?]]?
    /// Which folder holds whose pictures.
    var folders: [String: String]?

    static let page = "theme.json", most = 120_000_000

    /// Nil for anything else than a whole theme.
    init?(file data: Data) {
        guard data.count < Self.most else { return nil }
        guard AUVThemeZip.isZip(data) else {
            guard let read = try? JSONDecoder().decode(Self.self, from: data), read.auvTheme == 1 else { return nil }
            self = read
            return
        }
        guard let entries = AUVThemeZip.open(data) else { return nil }
        self.init(entries: entries)
    }

    init?(entries: [AUVThemeZip.Entry]) {
        let entries = Self.tidied(entries)
        guard let page = entries.first(where: { $0.name == Self.page }), var read = try? JSONDecoder().decode(Self.self, from: page.data), read.auvTheme == 2 else { return nil }
        read.preview = entries.first { $0.name == "preview.png" }?.data
        for (id, folder) in read.folders ?? [:] {
            var pictures: [String: Data] = [:]
            for entry in entries where entry.name.hasPrefix(folder + "/") {
                if case let .part(part) = AUVThemeNames.part(String(entry.name.dropFirst(folder.count + 1))), pictures[part.file] == nil { pictures[part.file] = entry.data }
            }
            read.pictures[id] = pictures
        }
        self = read
    }

    /// Without what the Finder adds, and without a folder round everything.
    static func tidied(_ entries: [AUVThemeZip.Entry]) -> [AUVThemeZip.Entry] {
        var entries = entries.filter { entry in !entry.name.split(separator: "/").contains { $0.hasPrefix(".") || $0 == "__MACOSX" } }
        while !entries.contains(where: { !$0.name.contains("/") }), let first = entries.first?.name.split(separator: "/").first,
              AUVThemeNames.agent(String(first)) == nil, entries.allSatisfy({ $0.name.hasPrefix(first + "/") }) {
            entries = entries.map { .init(name: String($0.name.dropFirst(first.count + 1)), data: $0.data) }
        }
        return entries
    }

    init(name: String?, author: String?, preview: Data?, themes: AUVThemeSet, pictures: [String: [String: Data]],
         hues: [String: Double]?, squares: [String: [String]]?, strips: [String: [AUVThemeShelf.Info.Strip?]]?, phones: [String: [AUVThemeShelf.Info.Strip?]]? = nil) {
        (self.name, self.author, self.preview, self.themes, self.pictures) = (name, author, preview, themes, pictures)
        (self.hues, self.squares, self.strips, self.phones) = (hues, squares, strips, phones)
    }

    enum CodingKeys: String, CodingKey { case auvTheme, name, author, preview, themes, pictures, hues, squares, strips, phones, folders }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        auvTheme = try box.decode(Int.self, forKey: .auvTheme)
        name = try? box.decodeIfPresent(String.self, forKey: .name)
        author = try? box.decodeIfPresent(String.self, forKey: .author)
        preview = try? box.decodeIfPresent(Data.self, forKey: .preview)
        themes = try box.decode(AUVThemeSet.self, forKey: .themes)
        pictures = try auvTheme == 1 ? box.decode([String: [String: Data]].self, forKey: .pictures) : [:]
        hues = try? box.decodeIfPresent([String: Double].self, forKey: .hues)
        squares = try? box.decodeIfPresent([String: [String]].self, forKey: .squares)
        strips = try? box.decodeIfPresent([String: [AUVThemeShelf.Info.Strip?]].self, forKey: .strips)
        phones = try? box.decodeIfPresent([String: [AUVThemeShelf.Info.Strip?]].self, forKey: .phones)
        folders = try? box.decodeIfPresent([String: String].self, forKey: .folders)
    }

    /// As it is kept and handed on.
    func file() throws -> Data {
        var page = self, folders: [String: String] = [:], used: Set<String> = []
        for id in pictures.keys.sorted() {
            // Named after the first agent that wears it.
            let agent = themes.all.theme.art == id ? "" : themes.agents.keys.sorted().first { themes.agents[$0]?.theme.art == id } ?? id
            var folder = AUVThemeNames.folder(agent), count = 2
            while !used.insert(folder).inserted { folder = "\(AUVThemeNames.folder(agent))-\(count)"; count += 1 }
            folders[id] = folder
        }
        (page.auvTheme, page.pictures, page.preview, page.folders) = (2, [:], nil, folders)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        var entries = [AUVThemeZip.Entry(name: Self.page, data: try encoder.encode(page))]
        if !themes.credits.isEmpty { entries.append(.init(name: AUVThemeCredit.page, data: Data(AUVThemeCredit.text(themes.credits).utf8))) }
        if let preview { entries.append(.init(name: "preview.png", data: preview)) }
        for id in folders.keys.sorted(by: { folders[$0]! < folders[$1]! }) {
            for part in AUVThemeShelf.Part.all {
                guard let data = pictures[id]?[part.file] else { continue }
                let ending = AUVThemeShelf.type(data)?.preferredFilenameExtension ?? "png"
                entries.append(.init(name: "\(folders[id]!)/\(AUVThemeNames.name(part)).\(ending)", data: data))
            }
        }
        return AUVThemeZip.pack(entries)
    }

    /// With its pictures on the shelf, under names of their own.
    func kept(on shelf: AUVThemeShelf) throws -> Self {
        var package = self, names: [String: String] = [:]
        // More agents than there are would only fill the disk.
        if themes.agents.count > 40 { throw CocoaError(.fileReadCorruptFile) }
        for id in themes.arts {
            var files: [AUVThemeShelf.Part: Data] = [:]
            for part in AUVThemeShelf.Part.all {
                // Only pictures get in.
                guard let data = pictures[id]?[part.file], let picture = try AUVThemeShelf.taken(data, as: part) else { continue }
                files[part] = picture
            }
            guard !files.isEmpty else { continue }
            let hue = hues?[id].flatMap { $0.isFinite ? $0 : nil }
            names[id] = try shelf.save(files: files, hue: hue, squares: (squares?[id] ?? []).prefix(6).filter { AUVThemeColor(hex: $0) != nil },
                                       strips: strips?[id] ?? [], phones: phones?[id] ?? [])
        }
        package.themes.all.theme.art = names[themes.all.theme.art] ?? ""
        for key in themes.agents.keys { package.themes.agents[key]!.theme.art = names[themes.agents[key]!.theme.art] ?? "" }
        package.themes.saved = nil
        return package
    }
}
