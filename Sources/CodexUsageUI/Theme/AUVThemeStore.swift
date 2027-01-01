import AppKit
import SwiftUI

/// The themes in use, saved by themselves after every change. Until a folder
/// is opened there are none, so previews and tests never meet a person's own.
@MainActor
public final class AUVThemeStore: ObservableObject {
    public static let shared = AUVThemeStore()

    public enum Failure: Error { case notATheme, notAPicture, notSaved }

    @Published public private(set) var themes = AUVThemeSet()
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// The last save did not reach the disk.
    @Published private(set) var saveFailed = false
    /// Off while one of AUV's own three looks is chosen; the themes wait.
    @Published public private(set) var isWorn = true
    /// Themes kept under a name.
    @Published private(set) var kept = [AUVSavedTheme]()
    /// Where the files are that the person saved somewhere, by theme.
    @Published private(set) var places = [String: URL]()
    /// Turns the person's own look on; set by the app.
    public var chooseOwn: () -> Void = {}
    /// Shows the editor's window; set by the app.
    public var showEditor: () -> Void = {}
    /// Where the pictures are kept, in English and Chinese, if not only on
    /// this Mac; set by the app.
    public var placeNote: () -> (String, String)? = { nil }
    /// What the editor should turn to when it is shown next.
    enum Wanted: Equatable { case agent(String), library }
    /// One more thing to show a theme on, under the others on the test board.
    struct MoreBoard {
        let title: (String, String)
        /// What it calls the moving whole figure.
        var motion = ("Motion", "动图")
        let view: (BoardSample) -> AnyView
    }
    struct BoardSample { let theme: AUVTheme, agent, name: String, reading: UsageGaugeReading, cheers: Bool, reset, weekReset: String }
    var moreBoard: MoreBoard?

    @Published var wanted: Wanted?

    public func showEditorFor(_ agent: String) {
        wanted = .agent(agent)
        showEditor()
    }

    /// Theme files opened from the Finder: all are kept, the last one is put
    /// on. False where one was no theme.
    public func open(files: [URL]) -> Bool {
        var last: String?, isWhole = true
        for file in files {
            guard let data = try? Data(contentsOf: file), let id = try? importTheme(data, named: file.deletingPathExtension().lastPathComponent) else {
                isWhole = false
                continue
            }
            last = id
        }
        if let last {
            if (try? apply(last)) == nil { isWhole = false }
            wanted = .library
            showEditor()
        }
        return isWhole
    }

    private(set) var shelf: AUVThemeShelf?
    private(set) var library: AUVThemeLibrary?
    private var folder: URL?
    private var infos: [String: AUVThemeShelf.Info] = [:]
    var knownSchemes: [String: [AUVThemeScheme]] = [:]
    private var past: [AUVThemeSet] = [], future: [AUVThemeSet] = []
    private var lastChange: (name: String, date: Date)?
    private var saving: Task<Void, Never>?
    private var quitting: NSObjectProtocol?

    public init() {}

    private static let fileName = "themes.json", picturesName = "Pictures", libraryName = "Library"

    /// Reads what is there. A file that cannot be read is kept beside the
    /// new one rather than written over.
    public func open(_ folder: URL) {
        flush()
        self.folder = folder
        let shelf = AUVThemeShelf(root: folder.appendingPathComponent(Self.picturesName, isDirectory: true))
        self.shelf = shelf
        library = AUVThemeLibrary(root: folder.appendingPathComponent(Self.libraryName, isDirectory: true))
        readLibrary()
        infos = [:]
        knownSchemes = [:]
        past = []
        future = []
        lastChange = nil
        themes = AUVThemeSet()
        noteHistory()
        let file = folder.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: file) {
            isNew = false
            let read = try? JSONDecoder().decode(AUVThemeSet.self, from: data)
            // Every agent in the file, or it is not read whole.
            let agents = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["agents"] as? [String: Any]
            if let read { themes = read }
            if read == nil || read!.agents.count != agents?.count ?? 0 {
                isNew = read == nil
                Self.putAside(data, in: folder)
            }
            // What was put aside may be mended, and still needs its pictures.
            if !Self.hasAside(folder) { shelf.keepOnly(themes.arts) }
        } else {
            isNew = true
        }
        if quitting == nil {
            quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.flush() }
            }
        }
    }

    private static let asideName = "themes-unreadable"

    private static func hasAside(_ folder: URL) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasPrefix(asideName) }
    }

    /// Once, and never in the place of another one.
    private static func putAside(_ data: Data, in folder: URL) {
        for name in [asideName + ".json", "\(asideName)-\(Int(Date().timeIntervalSince1970)).json"] {
            let place = folder.appendingPathComponent(name)
            if let there = try? Data(contentsOf: place) {
                if there == data { return }
            } else {
                try? data.write(to: place, options: .atomic)
                return
            }
        }
    }

    /// There was no file of themes yet.
    private var isNew = true

    public func theme(for providerID: String) -> AUVTheme? { isWorn ? themes.theme(for: providerID) : nil }

    /// Anyone has a theme of their own.
    public var hasOwn: Bool { ([themes.all] + themes.agents.values).contains { $0.mode == .own } }

    /// The first time, everyone gets a theme to start from; and so they do
    /// when a person turns to their own look and has none on. Who set all to
    /// Standard since then is left alone.
    public func wear(_ isOn: Bool) {
        if isOn, !hasOwn, isNew || !isWorn { change { $0.all.mode = .own } }
        if isWorn != isOn { isWorn = isOn }
    }

    func info(_ art: String) -> AUVThemeShelf.Info? {
        if let known = infos[art] { return known }
        guard let read = shelf?.info(art) else { return nil }
        infos[art] = read
        return read
    }

    // MARK: Changes

    /// Changes under the same name close together are one step back.
    func change(_ name: String = "", _ body: (inout AUVThemeSet) -> Void) {
        var new = themes
        body(&new)
        guard new != themes else { return }
        let isSameMove = !name.isEmpty && lastChange?.name == name && Date().timeIntervalSince(lastChange!.date) < 1
        if !isSameMove {
            past.append(themes)
            if past.count > 60 { past.removeFirst() }
        }
        lastChange = (name, Date())
        isNew = false
        future = []
        themes = new
        noteHistory()
        saveSoon()
    }

    func undo() {
        guard let last = past.popLast() else { return }
        future.append(themes)
        goTo(last)
    }

    func redo() {
        guard let next = future.popLast() else { return }
        past.append(themes)
        goTo(next)
    }

    private func goTo(_ step: AUVThemeSet) {
        var next = step
        // Words typed since are not taken back with a colour.
        next.prompt = themes.prompt
        next.author = themes.author
        themes = next
        lastChange = nil
        noteHistory()
        saveSoon()
    }

    /// Saving is no step to take back: what is worn stays as it is, and the
    /// steps before it count from what was saved.
    func noteSaved(_ id: String, author: String) {
        let old = themes.saved?.id, saved = AUVThemeSet.Saved(id: id, all: themes.all, agents: themes.agents)
        for index in past.indices where past[index].saved?.id == old { past[index].saved = saved }
        for index in future.indices where future[index].saved?.id == old { future[index].saved = saved }
        themes.saved = saved
        themes.author = author
        lastChange = nil
        saveSoon()
    }

    func wearAll(_ read: AUVThemeSet, from id: String?) {
        change { themes in
            themes.all = read.all
            themes.agents = read.agents
            themes.saved = id.map { .init(id: $0, all: read.all, agents: read.agents) }
        }
    }

    func readLibrary() {
        let all = library?.all() ?? []
        if all != kept { kept = all }
        readPlaces()
    }

    /// Files are moved and deleted in the Finder, too.
    func readPlaces() {
        let all = Dictionary(uniqueKeysWithValues: kept.compactMap { saved in library?.place(saved.id).map { (saved.id, $0) } })
        if all != places { places = all }
    }

    private func noteHistory() {
        if canUndo == past.isEmpty { canUndo = !past.isEmpty }
        if canRedo == future.isEmpty { canRedo = !future.isEmpty }
    }

    /// The prompt is saved but is no step to take back: its text field has
    /// its own undo.
    func changePrompt(_ body: (inout AUVThemePrompt) -> Void) {
        var new = themes.prompt
        body(&new)
        guard new != themes.prompt else { return }
        themes.prompt = new
        saveSoon()
    }

    // MARK: Saving

    private func saveSoon() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// Writes at once what still waits.
    public func flush() {
        // One that failed is tried once more.
        guard saving != nil || saveFailed else { return }
        saving?.cancel()
        save()
    }

    private func save() {
        saving = nil
        guard let folder else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            try encoder.encode(themes).write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
            if saveFailed { saveFailed = false }
        } catch {
            saveFailed = true
        }
    }

    // MARK: Pictures

    /// Keeps the pictures and hands back their name.
    func keep(_ art: AUVThemeArt) throws -> String {
        guard let shelf else { throw Failure.notSaved }
        return try shelf.save(art)
    }

    /// The same, with what the new pictures say nothing about taken along.
    func keep(_ art: AUVThemeArt, from old: String, _ parts: (AUVThemeShelf.Part) -> Bool) throws -> String {
        guard let shelf else { throw Failure.notSaved }
        return try shelf.save(art, from: old, parts)
    }

    func keep(_ files: AUVThemeShelf.Files) throws -> String {
        guard let shelf else { throw Failure.notSaved }
        return try shelf.save(files)
    }

    func files(_ id: String) -> AUVThemeShelf.Files { shelf?.files(id) ?? .init() }

    /// The pictures of a theme as they are, to change one of them.
    func art(_ id: String) -> AUVThemeArt {
        guard let shelf, let info = info(id) else { return AUVThemeArt() }
        return AUVThemeArt(poses: info.hasCharacter ? (0..<4).map { info.poses[$0] ? shelf.image(id, .pose($0)) : nil } : [],
                           strips: (0..<4).map { index in
                               info.strip(index).flatMap { strip in shelf.image(id, .strip(index)).map { AUVThemeStrip(image: $0, count: strip.count, pace: strip.pace) } }
                           },
                           minis: info.mini(0) == nil ? [] : (0..<4).map { shelf.image(id, .mini($0)) },
                           photo: info.hasPhoto ? shelf.image(id, .photo) : nil, mark: info.hasMark ? shelf.image(id, .mark) : nil,
                           avatar: info.hasAvatar == true ? shelf.image(id, .avatar) : nil, squares: info.squares ?? [])
    }

    // MARK: Files

    typealias Package = AUVThemePackage

    /// Every theme with its pictures in one file. What a person wrote for
    /// their AI stays with them.
    func package(_ saved: AUVSavedTheme? = nil, preview: Data? = nil) throws -> Data {
        var pictures: [String: [String: Data]] = [:], hues: [String: Double] = [:], squares: [String: [String]] = [:], strips: [String: [AUVThemeShelf.Info.Strip?]] = [:], phones: [String: [AUVThemeShelf.Info.Strip?]] = [:]
        for id in themes.arts {
            guard let shelf else { break }
            pictures[id] = Dictionary(uniqueKeysWithValues: AUVThemeShelf.Part.all.compactMap { part in
                // Pictures from before they were kept small.
                shelf.data(id, part).map { data in (part.file, part.isLarge && AUVThemeShelf.type(data) != .heic ? (try? AUVThemeShelf.taken(data, as: part)) ?? data : data) }
            })
            hues[id] = info(id)?.hue
            squares[id] = info(id)?.squares
            strips[id] = info(id)?.strips
            phones[id] = info(id)?.phones
        }
        var worn = AUVThemeSet()
        worn.all = themes.all
        worn.agents = themes.agents
        return try Package(name: saved?.name, author: saved?.author, preview: preview, themes: worn, pictures: pictures, hues: hues, squares: squares, strips: strips.isEmpty ? nil : strips, phones: phones.isEmpty ? nil : phones).file()
    }

    static func opened(_ data: Data) throws -> Package {
        guard let package = AUVThemePackage(file: data) else { throw Failure.notATheme }
        return package
    }

    /// A file's themes with their pictures on this Mac, whole or not at all.
    func unpacked(_ data: Data) throws -> Package {
        let package = try Self.opened(data)
        guard let shelf else { throw Failure.notSaved }
        return try package.kept(on: shelf)
    }

    /// Puts a file on without keeping it. It can be undone.
    func unpack(_ data: Data) throws { wearAll(try unpacked(data).themes, from: nil) }
}
