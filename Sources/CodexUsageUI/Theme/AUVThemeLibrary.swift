import AppKit
import SwiftUI

/// One theme kept under a name: everything a person made, for all their
/// agents, to put on again in one go or to hand to somebody else.
struct AUVSavedTheme: Codable, Equatable, Identifiable, Sendable {
    var id = ""
    var name = ""
    var author = ""
    var date = Date()
    /// Whose characters are in it.
    var credits: [AUVThemeCredit]?

    /// What was worn before another theme was put on, unless it was saved.
    static let previous = "previous"
    var isPrevious: Bool { id == Self.previous }

    static func isID(_ id: String) -> Bool { id == previous || (!id.isEmpty && AUVThemeShelf.isName(id)) }

    /// Short and on one line, wherever it came from.
    static func clean(_ text: String) -> String {
        String(text.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(60))
    }
}

/// The folder of kept themes. Each has a folder of its own, so that one that
/// cannot be read never hides the others.
struct AUVThemeLibrary: Sendable {
    let root: URL
    private static let card = "card.json", theme = "theme.auvtheme", picture = "preview.png"

    private func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    /// The newest first; what was worn before comes last.
    func all() -> [AUVSavedTheme] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter(AUVSavedTheme.isID).compactMap { id -> AUVSavedTheme? in
            guard let data = try? Data(contentsOf: folder(id).appendingPathComponent(Self.card)),
                  var saved = try? JSONDecoder().decode(AUVSavedTheme.self, from: data) else { return nil }
            saved.id = id
            return saved
        }
        .sorted { ($0.isPrevious ? 1 : 0, $1.date) < ($1.isPrevious ? 1 : 0, $0.date) }
    }

    func data(_ id: String) -> Data? {
        AUVSavedTheme.isID(id) ? try? Data(contentsOf: folder(id).appendingPathComponent(Self.theme)) : nil
    }

    func preview(_ id: String) -> CGImage? {
        guard AUVSavedTheme.isID(id), let data = try? Data(contentsOf: folder(id).appendingPathComponent(Self.picture)) else { return nil }
        return AUVThemeShelf.decode(data, longest: 800)
    }

    func write(_ saved: AUVSavedTheme, _ data: Data, preview: Data?) throws {
        guard AUVSavedTheme.isID(saved.id) else { throw CocoaError(.fileWriteInvalidFileName) }
        let place = folder(saved.id)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try data.write(to: place.appendingPathComponent(Self.theme), options: .atomic)
        try writeCard(saved)
        try writePreview(saved.id, preview)
    }

    func writeCard(_ saved: AUVSavedTheme) throws {
        try JSONEncoder().encode(saved).write(to: folder(saved.id).appendingPathComponent(Self.card), options: .atomic)
    }

    func writePreview(_ id: String, _ preview: Data?) throws {
        let file = folder(id).appendingPathComponent(Self.picture)
        if let preview { try preview.write(to: file, options: .atomic) } else { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: The file a person put somewhere themself

    private struct Place: Codable { var path: String, mark: Data? }
    private func placeFile(_ id: String) -> URL { folder(id).appendingPathComponent("place.json") }

    /// AUV's own copy.
    func file(_ id: String) -> URL { folder(id).appendingPathComponent(Self.theme) }

    /// Where its file is now, also after it was moved or renamed in the
    /// Finder. Nil when there is none, or it is gone or in the Trash.
    func place(_ id: String) -> URL? {
        guard AUVSavedTheme.isID(id), let data = try? Data(contentsOf: placeFile(id)), let place = try? JSONDecoder().decode(Place.self, from: data) else { return nil }
        var isStale = false
        let moved = place.mark.flatMap { try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) }
        return [moved, URL(fileURLWithPath: place.path)].lazy.compactMap { $0 }
            .first { !$0.pathComponents.contains(".Trash") && FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Kept beside the theme, never in it: nobody else is to see the path.
    func setPlace(_ id: String, _ url: URL?) throws {
        guard AUVSavedTheme.isID(id) else { return }
        guard let url else { try? FileManager.default.removeItem(at: placeFile(id)); return }
        try JSONEncoder().encode(Place(path: url.path, mark: try? url.bookmarkData())).write(to: placeFile(id), options: .atomic)
    }

    /// Into the Trash, from where it can be fetched back.
    func remove(_ id: String) throws {
        guard AUVSavedTheme.isID(id) else { return }
        try FileManager.default.trashItem(at: folder(id), resultingItemURL: nil)
    }
}

extension AUVThemeSet {
    /// Something was changed since it was saved or put on.
    var isChanged: Bool { saved.map { $0.all != all || $0.agents != agents } ?? true }

    /// Somebody worked on it, also where another mode is chosen for now.
    var isMade: Bool { ([all] + agents.values).contains { $0.theme != AUVTheme() } }

    /// Whose theme to show it by: those with one of their own, else anyone.
    var examples: [String] {
        let own = AUVThemeBoard.agents.filter { agents[$0]?.mode == .own }
        return own.isEmpty || all.mode == .own ? ["claude-code"] + own.filter { $0 != "claude-code" } : own
    }

    /// The theme to take for one agent only.
    func theme(toGive agent: String) -> AUVTheme? {
        theme(for: agent) ?? examples.lazy.compactMap { self.theme(for: $0) }.first
    }
}

extension AUVThemeStore {
    /// Keeps what is worn now under a name; `id` writes over that one.
    @discardableResult
    func saveTheme(as name: String, author: String, over id: String? = nil) throws -> String {
        guard let library else { throw Failure.notSaved }
        let saved = AUVSavedTheme(id: id ?? UUID().uuidString, name: AUVSavedTheme.clean(name), author: AUVSavedTheme.clean(author), credits: themes.credits)
        let preview = picture(of: themes)
        do { try library.write(saved, try package(saved, preview: preview), preview: preview) } catch { throw Failure.notSaved }
        noteSaved(saved.id, author: saved.author)
        readLibrary()
        return saved.id
    }

    /// Writes a kept theme's file where the person wants it, and remembers
    /// the place. In place, not by a new file beside it: after the first time
    /// macOS lets AUV have this one file only.
    func writeFile(_ id: String, to url: URL) throws {
        guard let library, let data = library.data(id) else { throw Failure.notSaved }
        do { try data.write(to: url) } catch { throw Failure.notSaved }
        for other in kept where other.id != id && places[other.id]?.path == url.path { try? library.setPlace(other.id, nil) }
        try? library.setPlace(id, url)
        readPlaces()
    }

    /// Puts a kept theme on: all of it, or on one agent only.
    func apply(_ id: String, to agent: String? = nil) throws {
        if agent == nil, themes.saved?.id == id, !themes.isChanged { return chooseOwn() }
        guard let data = library?.data(id) else { throw Failure.notATheme }
        let read = try unpacked(data).themes
        if let agent {
            guard let theme = read.theme(toGive: agent) else { throw Failure.notATheme }
            change { $0.agents[agent] = .init(mode: .own, theme: theme) }
        } else {
            try keepPrevious()
            // What was worn before is no kept theme: it stays unsaved.
            wearAll(read, from: id == AUVSavedTheme.previous ? nil : id)
        }
        chooseOwn()
        // One from somebody else may have come without a picture.
        if agent == nil, library?.preview(id) == nil, let preview = picture(of: themes) {
            try? library?.writePreview(id, preview)
            readLibrary()
        }
    }

    /// Takes a theme file into the library. The same one twice stays one.
    @discardableResult
    func importTheme(_ data: Data, named fallback: String = "") throws -> String {
        guard let library else { throw Failure.notSaved }
        if let known = library.all().first(where: { !$0.isPrevious && library.data($0.id) == data }) { return known.id }
        let package = try Self.opened(data)
        let name = AUVSavedTheme.clean(package.name ?? "")
        let saved = AUVSavedTheme(id: UUID().uuidString, name: name.isEmpty ? AUVSavedTheme.clean(fallback) : name,
                                  author: AUVSavedTheme.clean(package.author ?? ""), credits: package.themes.credits)
        // Drawn again, like every picture from a file.
        let preview = package.preview.flatMap { AUVThemeShelf.decode($0, longest: 800) }.flatMap { try? AUVThemeShelf.png($0) }
        do { try library.write(saved, data, preview: preview) } catch { throw Failure.notSaved }
        readLibrary()
        return saved.id
    }

    func rename(_ saved: AUVSavedTheme, to name: String) throws {
        guard let library, let data = library.data(saved.id) else { return }
        var new = saved
        new.name = AUVSavedTheme.clean(name)
        guard !new.name.isEmpty, var package = try? Self.opened(data) else { return }
        package.name = new.name
        // Its name goes along when it is handed on.
        do {
            try library.write(new, try package.file(), preview: library.preview(saved.id).flatMap { try? AUVThemeShelf.png($0) })
        } catch { throw Failure.notSaved }
        readLibrary()
    }

    func remove(_ saved: AUVSavedTheme) throws {
        do { try library?.remove(saved.id) } catch { throw Failure.notSaved }
        readLibrary()
    }

    /// What is worn now is not lost when another theme is put on.
    private func keepPrevious() throws {
        guard let library, themes.isMade else { return }
        if !themes.isChanged, let id = themes.saved?.id, id != AUVSavedTheme.previous, library.data(id) != nil { return }
        let saved = AUVSavedTheme(id: AUVSavedTheme.previous), preview = picture(of: themes)
        do { try library.write(saved, try package(saved, preview: preview), preview: preview) } catch { throw Failure.notSaved }
        readLibrary()
    }

    /// Two cards on the theme's page: of two agents, or of one with plenty
    /// and with little.
    func picture(of themes: AUVThemeSet) -> Data? {
        guard self === AUVThemeStore.shared, let agent = themes.examples.first else { return nil }
        let other = themes.examples.dropFirst().first { themes.theme(for: $0) != themes.theme(for: agent) }
        let view = AUVThemePreview(themes: themes, cards: [(agent, 82), (other ?? agent, other == nil ? 12 : 64)], hue: { self.info($0)?.hue })
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.cgImage.flatMap { try? AUVThemeShelf.png($0) }
    }
}

private struct AUVThemePreview: View {
    let themes: AUVThemeSet
    let cards: [(agent: String, five: Double)]
    let hue: (String) -> Double?

    var body: some View {
        let first = themes.theme(for: cards[0].agent) ?? AUVTheme()
        let isDark = first.shade == .dark
        let page = AUVThemePage(AUVThemePalette(theme: first, isDark: isDark, hue: hue(first.art)))
        VStack(spacing: 10) {
            ForEach(cards.indices, id: \.self) { index in
                let card = cards[index]
                let reading = UsageGaugeReading.make(fiveHour: UsageGaugeWindow(remainingPercent: card.five), sevenDay: UsageGaugeWindow(remainingPercent: 70))
                AUVThemedCard(theme: themes.theme(for: card.agent) ?? AUVTheme(), reading: reading, providerID: card.agent, size: CGSize(width: 262, height: 63),
                              title: nil, primaryResetText: "14:20", secondaryText: "", statusColor: nil, showsLogo: true)
            }
        }
        .padding(14)
        .background(page.ground.color)
        .environment(\.auvThemeCardGround, page.panel)
        .environment(\.colorScheme, isDark ? .dark : .light)
        .environment(\.displayScale, 2)
        .environment(\.auvThemeMoves, false)
    }
}
