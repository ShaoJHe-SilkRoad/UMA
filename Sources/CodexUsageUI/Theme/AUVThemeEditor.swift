import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What the theme editor is working on.
@MainActor
final class AUVThemeEditor: ObservableObject {
    enum Tab: CaseIterable { case library, make, colour, layout, figure }
    enum Note: Equatable {
        case sheet, movingSheet, unsureSheet, single, moving, stillFilm, cutOut, firstOfSeveral, noFigure, notAPicture, onlyALink, notATheme, notSaved, fileNotSaved, opened, copied, copiedTemplate, copiedCorrection
        /// Several pictures, a state each; or one state changed.
        case states(Int), state(Int), notStates
        /// Of a whole theme; and a theme that had pictures nobody could place.
        case pieces(Counts), openedPartly(Int)
        var isProblem: Bool { [.unsureSheet, .notStates, .stillFilm, .noFigure, .notAPicture, .onlyALink, .notATheme, .notSaved, .fileNotSaved].contains(self) }
        /// Something was put on.
        var isAnswer: Bool { ![.notAPicture, .stillFilm, .onlyALink, .notStates, .notATheme, .notSaved, .fileNotSaved, .copied, .copiedTemplate, .copiedCorrection].contains(self) }
    }

    /// Nil is all agents.
    @Published var agent: String? { didSet { if agent != oldValue { note = nil; state = nil; piece = nil } } }
    @Published var tab = Tab.make
    @Published var note: Note? { didSet { keptRest = false; shortfall = nil } }
    /// Goes with the note: what the AI should put right.
    @Published private(set) var shortfall: AUVThemeShortfall?
    /// The new pictures had no small ones or colours: the old ones stayed.
    @Published private(set) var keptRest = false
    /// The one of the four states being changed; nil changes all.
    @Published private(set) var state: Int?
    /// One of its other pictures: a face, a whole figure, one that moves.
    @Published private(set) var piece: AUVThemeShelf.Part?
    /// What the test board shows, and with it which colours are being set.
    @Published var showsDark = false
    /// The readings on the test board.
    @Published var five = 82.0
    @Published var week = 71.0
    @Published var isReading = false
    @Published private(set) var isFilled = false
    let store: AUVThemeStore
    /// The window's language, for what is not a view.
    var isChinese = true
    let keys = AUVArrowKeys()
    private var filling: Task<Void, Never>?

    init(store: AUVThemeStore? = nil) { self.store = store ?? .shared }

    var slot: AUVThemeSet.Slot { slot(for: agent) }

    func slot(for agent: String?) -> AUVThemeSet.Slot {
        guard let agent else { return store.themes.all }
        return store.themes.agents[agent] ?? .init(mode: .follow, theme: store.themes.all.theme)
    }

    func setMode(_ mode: AUVThemeSet.Mode) {
        store.change { themes in
            guard let agent = self.agent else { return themes.all.mode = mode }
            // An agent's first theme starts from everyone's.
            var slot = themes.agents[agent] ?? .init(mode: mode, theme: themes.all.theme)
            slot.mode = mode
            themes.agents[agent] = slot
        }
    }

    /// Any change makes the theme this agent's own.
    func edit(_ name: String = "", _ body: (inout AUVTheme) -> Void) { edit(name, for: agent, body) }

    func edit(_ name: String = "", for agent: String?, _ body: (inout AUVTheme) -> Void) {
        store.change(name) { themes in
            var slot = self.slot(for: agent)
            slot.mode = .own
            body(&slot.theme)
            slot.theme.tidy()
            if let agent { themes.agents[agent] = slot } else { themes.all = slot }
        }
    }

    /// The set of colours being changed: the board's, unless the theme has only one.
    var editsDark: Bool {
        switch slot.theme.shade {
        case .system: showsDark
        case .light: false
        case .dark: true
        }
    }

    func page(isDark: Bool) -> AUVThemePage {
        AUVThemePage(AUVThemePalette(theme: slot.theme, isDark: isDark, hue: store.info(slot.theme.art)?.hue))
    }

    /// Following the system does nothing where a background is deep in light
    /// mode, or pale in dark mode.
    enum Stuck { case tooDeep, tooPale }
    var stuck: Stuck? {
        guard slot.theme.shade == .system else { return nil }
        return page(isDark: false).isDark ? .tooDeep : !page(isDark: true).isDark ? .tooPale : nil
    }

    func binding<Value: Equatable>(_ path: WritableKeyPath<AUVTheme, Value>, _ name: String = "") -> Binding<Value> {
        Binding(get: { self.slot.theme[keyPath: path] }, set: { value in self.edit(name) { $0[keyPath: path] = value } })
    }

    // MARK: One state

    /// The readings that show each state.
    static let samples: [(five: Double, week: Double)] = [(82, 71), (38, 52), (12, 34), (100, 90), (0, 34)]

    /// The board's cards cheer: after filling up, or while that state is changed.
    var cheers: Bool { isFilled || (state.map { $0 % AUVThemeShelf.states } == 3 && five == 100) }

    /// Chosen again, all four are changed together.
    func choose(_ pose: Int?) {
        state = pose == state || pose.map { !(0..<AUVThemeShelf.places).contains($0) } == true ? nil : pose
        piece = nil
        (five, week) = Self.samples[(state ?? 0) % AUVThemeShelf.states]
    }

    func choose(_ part: AUVThemeShelf.Part) {
        if case let .pose(place) = part { return choose(place) }
        state = nil
        piece = part == piece ? nil : part
        if case let .face(index) = part { (five, week) = Self.samples[index % 4 == 3 ? 4 : index % 4] }
    }

    var showsSecond: Bool {
        switch chosen {
        case let .pose(place)?: place > 4
        case let .face(index)?: index > 3
        default: false
        }
    }

    /// What is changed alone: a state's picture or another one.
    var chosen: AUVThemeShelf.Part? { state.map { .pose($0) } ?? piece }

    /// Two pictures change places, with how each was set.
    func swap(_ a: AUVThemeShelf.Part, _ b: AUVThemeShelf.Part) {
        guard a != b else { return }
        var files = store.files(slot.theme.art)
        files.swap(a, b)
        if case let .pose(x) = a, case let .pose(y) = b { files.swap(.strip(x), .strip(y)) }
        guard let id = try? store.keep(files) else { return note = .notSaved }
        edit { theme in
            theme.art = id
            (theme.placed[a.file], theme.placed[b.file]) = (theme.placed[b.file], theme.placed[a.file])
            guard case let .pose(x) = a, case let .pose(y) = b else { return }
            theme.sizes.swapAt(x, y); theme.crops.swapAt(x, y); theme.shifts.swapAt(x, y); theme.turned.swapAt(x, y)
        }
        note = nil
    }

    func remove(_ part: AUVThemeShelf.Part) {
        var files = store.files(slot.theme.art)
        files.put(part, nil)
        if case let .pose(place) = part { files.put(.strip(place), nil) }
        guard let id = try? store.keep(files) else { return note = .notSaved }
        edit { theme in
            theme.art = id
            theme.placed[part.file] = nil
            if case let .pose(place) = part { theme.evenOut(place) }
            if part == .photo { theme.fill = .flat }
        }
        note = nil
    }

    /// The size, or how much is shown: of the state being changed, or of all.
    func value(_ all: WritableKeyPath<AUVTheme, Double>, _ each: WritableKeyPath<AUVTheme, [Double]>) -> Double {
        let theme = slot.theme
        return state.map { theme[keyPath: all] + theme[keyPath: each][$0] } ?? theme[keyPath: all]
    }

    func set(_ all: WritableKeyPath<AUVTheme, Double>, _ each: WritableKeyPath<AUVTheme, [Double]>, _ name: String, to new: Double) {
        let state = state
        edit("\(name) \(state ?? -1)") { theme in
            if let state { theme[keyPath: each][state] = new.rounded() - theme[keyPath: all] } else { theme[keyPath: all] = new.rounded() }
        }
    }

    // MARK: Pictures

    /// A picture or a theme file, whichever button was pressed: neither is
    /// greyed out where the other was meant.
    func choosePicture(_ sheet: AUVThemeReader.Sheet? = nil) {
        var aim = aim
        aim.sheet = sheet
        if sheet != nil { (aim.state, aim.piece) = (nil, nil) }
        let wanted = aim
        Task {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image, .movie] + (UTType(filenameExtension: Self.fileExtension).map { [$0] } ?? []) + [.zip, .folder]
            panel.canChooseDirectories = chosen == nil
            panel.allowsMultipleSelection = chosen == nil
            if await Self.ask(panel) != nil { await take(panel.urls.map { .file($0) }, for: wanted) }
        }
    }

    /// Attached to the window it belongs to, so it is never lost behind it.
    static func ask(_ panel: NSSavePanel) async -> URL? {
        let answer: NSApplication.ModalResponse
        if let window = NSApp.keyWindow, window.attachedSheet == nil { answer = await panel.beginSheetModal(for: window) } else { answer = panel.runModal() }
        return answer == .OK ? panel.url : nil
    }

    func pastePicture() {
        let picture = AUVDraggedPicture(.general), aim = aim
        Task { await take(picture, for: aim) }
    }

    /// Whom a picture is for, and which state: settled when it is handed
    /// over, wherever the person goes while it is read.
    struct Aim {
        var agent: String?, state: Int?
        var piece: AUVThemeShelf.Part?
        var sheet: AUVThemeReader.Sheet?
    }
    var aim: Aim { .init(agent: agent, state: state, piece: piece) }

    /// From another app, however it hands pictures over.
    func take(_ picture: AUVDraggedPicture, for aim: Aim? = nil) async {
        let aim = aim ?? self.aim
        do {
            await take(try await picture.read(), for: aim)
        } catch AUVDraggedPicture.Failure.onlyALink {
            refuse(.onlyALink)
        } catch {
            refuse()
        }
    }

    /// One picture has everything on it; of several, each has one state.
    func take(_ pieces: [AUVDraggedPicture.Piece], for aim: Aim? = nil) async {
        let aim = aim ?? self.aim
        let themes = pieces.compactMap { piece -> URL? in
            if case let .file(url) = piece, url.pathExtension.lowercased() == Self.fileExtension { return url }
            return nil
        }
        if !themes.isEmpty { for url in themes { await take(url) }; return }
        let items = pieces.map { piece -> AUVThemeIntake.Item in
            switch piece {
            case let .file(url): .init(name: url.lastPathComponent, url: url)
            case let .data(data): .init(data: data)
            }
        }
        // A folder or a zip has names of its own.
        for item in items {
            guard let url = item.url else { continue }
            let isFolder = AUVDraggedPicture.isFolder(url)
            guard isFolder || url.pathExtension.lowercased() == "zip" else { continue }
            let bundle = await Task.detached { isFolder ? AUVThemeIntake.bundle(folder: url) : (try? Data(contentsOf: url)).flatMap(AUVThemeIntake.bundle(zip:)) }.value
            guard let bundle else { return refuse(.notATheme) }
            return await take(bundle, named: url.deletingPathExtension().lastPathComponent, for: aim.agent)
        }
        // For one place that the first four states know nothing of.
        if pieces.count == 1, let part = aim.piece ?? aim.state.flatMap({ $0 > 3 ? .pose($0) : nil }) { tab = .make; return await put(items[0], at: part, for: aim.agent) }
        if aim.state == nil, aim.piece == nil, !isReading {
            // Named after their places, or one of the large sheets.
            isReading = true
            let read = await AUVThemeIntake.read(items, as: aim.sheet)
            isReading = false
            let isWhole = aim.sheet != nil || read.named > 0 || read.missed == 0
            if isWhole, !read.pieces.isEmpty, // A film that nobody named is the character itself.
               aim.sheet != nil || read.named > 0 || read.films == 0 {
                tab = .make
                put(read.pieces, missed: read.missed, for: aim.agent)
                if note != .notSaved { shortfall = read.shortfall }
                return
            }
            if aim.sheet != nil {
                refuse(.notStates)
                shortfall = read.shortfall
                return
            }
        }
        if pieces.count == 1, aim.state == nil {
            switch pieces[0] {
            case let .file(url): await take(url, for: aim)
            case let .data(data): await take(data, for: aim)
            }
            return
        }
        guard !isReading else { return }
        isReading = true
        tab = .make
        note = nil
        let target = aim.agent, one = pieces.count == 1 ? aim.state : nil
        // Four at most: there are no more states.
        let pieces = Array(pieces.sorted { Self.name($0).localizedStandardCompare(Self.name($1)) == .orderedAscending }.prefix(4))
        let places = one.map { [$0] } ?? AUVThemeReader.order(pieces.map(Self.name))
        var states = [AUVThemeReader.State?](repeating: nil, count: 4), sheet: Data?
        for (piece, place) in zip(pieces, places) {
            // One after the other: each takes as much memory as a large picture.
            let read = await Self.read(piece)
            states[place] = read.state
            if read.state == nil { sheet = sheet ?? read.data }
        }
        isReading = false
        let found = states.compactMap { $0 }.count
        if found == pieces.count { return put(states, isOne: one != nil, for: target) }
        // A whole sheet, dropped while one state was chosen.
        if one != nil, let sheet {
            if agent == target { state = nil }
            return await take(sheet, for: .init(agent: target, state: nil))
        }
        refuse(found == 0 && sheet == nil ? .notAPicture : .notStates)
    }

    private static func name(_ piece: AUVDraggedPicture.Piece) -> String {
        if case let .file(url) = piece { return url.deletingPathExtension().lastPathComponent }
        return ""
    }

    /// One picture as one state; its data where it is a picture, but not that.
    private static func read(_ piece: AUVDraggedPicture.Piece) async -> (state: AUVThemeReader.State?, data: Data?) {
        await Task.detached(priority: .userInitiated) {
            func still(_ reel: AUVThemeFrames.Reel?) -> AUVThemeReader.State? {
                guard let reel, let cut = AUVThemeReader.lift(reel) else { return nil }
                return .init(frames: [cut.still], tall: Double(cut.still.height), strip: cut.strip)
            }
            if case let .file(url) = piece, AUVThemeFrames.isFilm(url) { return (still(await AUVThemeFrames.read(film: url)), nil) }
            let data: Data? = switch piece { case let .file(url): try? Data(contentsOf: url); case let .data(data): data }
            guard let data else { return (nil, nil) }
            if let reel = AUVThemeFrames.read(data) { return (still(reel), nil) }
            guard let picture = AUVThemeShelf.decode(data, longest: 4096) else { return (nil, nil) }
            return (AUVThemeReader.state(picture), data)
        }.value
    }

    /// Several states at once, or one in the place of the one there was.
    private func put(_ states: [AUVThemeReader.State?], isOne: Bool, for target: String?) {
        let old = slot(for: target).theme, before = store.art(old.art), hasOld = before.poses.contains { $0 != nil }
        let all = states.indices.filter { states[$0] != nil }
        guard let first = all.first else { return refuse() }
        let made = AUVThemeReader.gather(states), figure = made.poses[first]!
        let isSame = hasOld && (isOne || before.poses.compactMap { $0 }.first.map { AUVThemeReader.isSame($0, figure) } == true)
        var art = isSame ? before : AUVThemeArt(photo: before.photo, mark: before.mark, avatar: before.avatar)
        while art.poses.count < 4 { art.poses.append(nil) }
        while art.strips.count < 4 { art.strips.append(nil) }
        // Alone it takes the height of the one it replaces, or of the others.
        let tall = isOne ? before.poses[safe: first].flatMap { $0 }.map(AUVThemeReader.figureHeight) ?? before.poses.compactMap { $0 }.map(AUVThemeReader.figureHeight).max() : nil
        for place in all { (art.poses[place], art.strips[place]) = AUVThemeReader.stood(made.poses[place]!, made.strips[place], tall: tall, in: isOne ? before.poses.compactMap { $0?.height }.max() : nil) }
        let squares = states.compactMap { $0?.squares }.first { !$0.isEmpty } ?? []
        let hadScheme = AUVThemeScheme.automatic.isWorn(by: old) || store.schemes(for: old.art).contains { $0.isWorn(by: old) }
        if !squares.isEmpty { art.squares = squares }
        do {
            // The same character's other pictures stay as they are.
            let id = try store.keep(art, from: old.art) { part in
                switch part {
                case .face, .body, .phone: isSame
                case let .pose(place), let .strip(place): isSame && place > 3
                default: false
                }
            }, scheme = AUVThemeScheme(squares: squares)
            edit(for: target) { theme in
                theme.art = id
                theme.showsCharacter = true
                if !isOne {
                    if !isSame { theme.characterCrop = made.strips.contains { $0 != nil } ? 100 : 72; theme.fill = .flat }
                    theme.flips = false
                    if !hasOld { theme.arrange(.minimal) }
                }
                for place in all { theme.evenOut(place) }
                // Turned as all are, so that it looks the way it was drawn.
                if isOne, theme.flips { theme.turned[first] = true }
                if hadScheme, !isSame || scheme != nil { (scheme ?? .automatic).dress(&theme) }
            }
            note = isOne ? .state(first) : .states(all.count)
            keptRest = !isOne && isSame && (squares.isEmpty && !before.squares.isEmpty || before.minis.contains { $0 != nil })
            store.chooseOwn()
        } catch {
            note = .notSaved
        }
    }

    /// Said where it can be read, whatever was open.
    func refuse(_ why: Note = .notAPicture) {
        tab = .make
        note = why
    }

    /// A picture, or a theme file.
    func take(_ url: URL, for aim: Aim? = nil) async {
        let aim = aim ?? self.aim
        if AUVThemeFrames.isFilm(url) {
            guard !isReading else { return }
            isReading = true
            let reel = await Task.detached(operation: { await AUVThemeFrames.read(film: url) }).value
            isReading = false
            guard let reel else { return refuse() }
            return await take(reel: reel, for: aim)
        }
        guard let data = await Task.detached(operation: { try? Data(contentsOf: url) }).value else { return refuse() }
        if url.pathExtension.lowercased() == Self.fileExtension { return open(data, named: url.deletingPathExtension().lastPathComponent) }
        await take(data, for: aim)
    }

    func useExample() {
        guard let data = Self.example() else { return note = .notAPicture }
        Task { await take(data) }
    }

    static func example() -> Data? {
        let name = "theme-example-cat", bundle = "CodexUsageMonitor_CodexUsageUI.bundle"
        let places = [Bundle.main.resourceURL, Bundle.main.bundleURL, Bundle.main.executableURL?.deletingLastPathComponent()].compactMap { $0 }
        for place in places {
            if let url = Bundle(url: place.appendingPathComponent(bundle))?.url(forResource: name, withExtension: "jpg") {
                return try? Data(contentsOf: url)
            }
        }
        return nil
    }

    private struct Read: @unchecked Sendable {
        let finding: AUVThemeReader.Finding?
        let cutOut: AUVThemeReader.Figure?
        let squares: [String]
    }

    /// A picture that moves by itself: every reading gets it.
    private func take(reel: AUVThemeFrames.Reel, for aim: Aim) async {
        guard !isReading else { return }
        isReading = true
        tab = .make
        note = nil
        struct Moving: @unchecked Sendable { let still: CGImage, strip: AUVThemeStrip }
        let box = Reel(reel: reel)
        let read = await Task.detached(priority: .userInitiated) { AUVThemeReader.lift(box.reel).map { Moving(still: $0.still, strip: $0.strip) } }.value
        isReading = false
        guard let read else { return refuse(.stillFilm) }
        put(.single(read.still, read.strip), squares: [], cutOut: nil, for: aim.agent)
    }

    private struct Reel: @unchecked Sendable { let reel: AUVThemeFrames.Reel }

    func take(_ data: Data, for aim: Aim? = nil) async {
        let aim = aim ?? self.aim
        guard !isReading else { return }
        isReading = true
        tab = .make
        note = nil
        if let reel = await Task.detached(operation: { AUVThemeFrames.read(data).map(Reel.init) }).value {
            isReading = false
            return await take(reel: reel.reel, for: aim)
        }
        let read = await Task.detached(priority: .userInitiated) {
            let look = AUVThemeShelf.decode(data, longest: 4096).flatMap(AUVThemeReader.look), finding = look?.finding, squares = look?.squares ?? []
            if case let .photo(photo) = finding { return Read(finding: finding, cutOut: AUVThemeReader.cutOut(photo), squares: squares) }
            return Read(finding: finding, cutOut: nil, squares: squares)
        }.value
        isReading = false
        guard let finding = read.finding else { return refuse() }
        put(finding, squares: read.squares, cutOut: read.cutOut, for: aim.agent)
    }

    private func put(_ finding: AUVThemeReader.Finding, squares: [String], cutOut: AUVThemeReader.Figure?, for target: String?) {
        var art = store.art(slot(for: target).theme.art)
        let isFirst = art.poses.isEmpty
        // Colours a person chose on their own stay as they are.
        let old = slot(for: target).theme, hadScheme = AUVThemeScheme.automatic.isWorn(by: old) || store.schemes(for: old.art).contains { $0.isWorn(by: old) }
        let before = art, face = before.poses.compactMap { $0 }.first
        art.squares = squares
        art.strips = []
        art.minis = []
        var crop = 100.0, asPicture = false, result: Note
        switch finding {
        case let .sheet(poses, strips, minis, banner, found):
            (art.poses, art.strips, art.minis) = (poses, strips, minis)
            if let banner { art.photo = banner; asPicture = true }
            // What a moving one holds is at its lower end.
            crop = strips.isEmpty ? 72 : 100
            result = found >= 4 && !poses.contains { $0 == nil } ? (strips.isEmpty ? .sheet : .movingSheet) : .unsureSheet
            guard poses.contains(where: { $0 != nil }) else { return refuse() }
        case let .single(figure, strip):
            (art.poses, art.strips) = ([figure], [strip])
            crop = Self.crop(figure)
            result = strip == nil ? .single : .moving
        case let .photo(photo):
            art.photo = photo
            if let figure = cutOut {
                art.poses = [figure.image]
                crop = Self.crop(figure.image)
                result = figure.beside > 0 ? .firstOfSeveral : .cutOut
            } else {
                // Only the picture is new: the character stays as it was.
                art = before
                art.photo = photo
                asPicture = true
                result = .noFigure
            }
        }
        // The same character again: what this picture lacks stays from the old one.
        let isSame = result != .noFigure && face.flatMap { old in art.poses.compactMap { $0 }.first.map { AUVThemeReader.isSame(old, $0) } } == true
        let keepsSquares = isSame && squares.isEmpty && !before.squares.isEmpty, keepsMinis = isSame && art.minis.isEmpty && before.minis.contains { $0 != nil }
        if keepsSquares { art.squares = before.squares }
        if keepsMinis { art.minis = before.minis }
        do {
            let id = try store.keep(art, from: old.art) { part in
                switch part {
                case .face, .body, .phone: isSame || result == .noFigure
                case let .pose(place), let .strip(place): result == .noFigure && place > 3
                default: false
                }
            }
            let isPixel = store.themes.prompt.style == .pixel && [.sheet, .movingSheet, .unsureSheet].contains(result)
            edit(for: target) { theme in
                theme.art = id
                theme.fill = asPicture ? .picture : .flat
                if hadScheme, !keepsSquares, result != .noFigure { (AUVThemeScheme(squares: squares) ?? .automatic).dress(&theme) }
                guard result != .noFigure else { return }
                theme.showsCharacter = true
                theme.characterCrop = crop
                theme.flips = false
                for pose in 0..<4 { theme.evenOut(pose) }
                // The first character gets the room it looks best in.
                if isFirst { theme.arrange(.minimal) }
                if isPixel { theme.texture = .pixel; theme.edge = .pixel }
            }
            note = result
            keptRest = keepsSquares || keepsMinis
            store.chooseOwn()
        } catch {
            note = .notSaved
        }
    }

    /// A figure from head to foot would have a face too small to see on a
    /// card: the taller it is, the less of it is shown.
    static func crop(_ figure: CGImage) -> Double {
        let tall = Double(figure.height) / Double(max(1, figure.width))
        return tall > 1.3 ? max(24, (100 * 0.55 / tall).rounded()) : 100
    }

    /// The card's icon, or the agent's avatar.
    func chooseIcon(isAvatar: Bool = false) {
        Task {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            if let url = await Self.ask(panel) { takeIcon(url, isAvatar: isAvatar) }
        }
    }

    private func takeIcon(_ url: URL, isAvatar: Bool) {
        guard let data = try? Data(contentsOf: url), let mark = AUVThemeShelf.decode(data, longest: 128) else { return note = .notAPicture }
        var art = store.art(slot.theme.art)
        if isAvatar { art.avatar = mark } else { art.mark = mark }
        guard let id = try? store.keep(art, from: slot.theme.art, { _ in true }) else { return note = .notSaved }
        edit {
            $0.art = id
            if isAvatar { $0.avatar = .own } else { $0.icon = .own }
        }
    }

    // MARK: Files

    static let fileExtension = "auvtheme"

    /// The name to keep it under is asked for once.
    @Published var asksForName = false

    /// Keeps what is worn now, over the one it came from.
    func save() {
        guard let saved = worn else { return asksForName = true }
        save(as: saved.name, author: saved.author, over: saved.id)
    }

    /// Its file, if it has one somewhere, is kept up with it.
    func save(as name: String, author: String, over id: String? = nil, to url: URL? = nil) {
        do {
            let saved = try store.saveTheme(as: name, author: author, over: id)
            if let url = url ?? store.places[saved] { write(saved, to: url) }
        } catch { note = .notSaved; tab = .library }
    }

    private func write(_ id: String, to url: URL) {
        do { try store.writeFile(id, to: url) } catch { note = .fileNotSaved; tab = .library }
    }

    /// Asks where to, like any app: the file's name becomes the theme's.
    func saveAs() {
        let maker = AUVThemeMaker(store.themes.author)
        Task {
            let panel = Self.savePanel(Self.fileName(worn ?? AUVSavedTheme(name: isChinese ? "我的主题" : "My theme")), beside: worn.flatMap { store.places[$0.id] })
            panel.accessoryView = AUVThemeMaker.field(maker, zh: isChinese)
            if let url = await Self.ask(panel) { save(to: url, author: maker.name) }
        }
    }

    /// Under the name it has already it stays the same theme.
    func save(to url: URL, author: String) {
        let same = worn.flatMap { Self.fileName($0) == url.lastPathComponent ? $0 : nil }
        save(as: same?.name ?? url.deletingPathExtension().lastPathComponent, author: author, over: same?.id, to: url)
    }

    private static func savePanel(_ name: String, beside file: URL?) -> NSSavePanel {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .json]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        if let file { panel.directoryURL = file.deletingLastPathComponent() }
        return panel
    }

    /// Shows its file in the Finder: the person's, or else AUV's own copy.
    func reveal(_ saved: AUVSavedTheme) {
        store.readPlaces()
        if let url = store.places[saved.id] ?? store.library?.file(saved.id) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    /// The kept theme that is worn, changed since or not.
    var worn: AUVSavedTheme? { store.kept.first { $0.id == store.themes.saved?.id && !$0.isPrevious } }

    func apply(_ saved: AUVSavedTheme, to agent: String? = nil) { attempt { try store.apply(saved.id, to: agent) } }
    func rename(_ saved: AUVSavedTheme, to name: String) {
        attempt { try store.rename(saved, to: name) }
        if note == nil, let url = store.places[saved.id] { write(saved.id, to: url) }
    }
    func remove(_ saved: AUVSavedTheme) { attempt { try store.remove(saved) } }

    private func attempt(_ body: () throws -> Void) {
        do {
            try body()
            note = nil
        } catch AUVThemeStore.Failure.notATheme {
            note = .notATheme
        } catch {
            note = .notSaved
        }
    }

    /// One file, to send to somebody or to put on a website.
    func export(_ saved: AUVSavedTheme) {
        guard store.library?.data(saved.id) != nil else { return note = .notATheme }
        Task {
            if let url = await Self.ask(Self.savePanel(Self.fileName(saved), beside: store.places[saved.id])) { write(saved.id, to: url) }
        }
    }

    static func fileName(_ saved: AUVSavedTheme) -> String {
        let name = saved.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return (name.isEmpty ? "AUV" : name) + "." + fileExtension
    }

    /// The same file, to drag into a chat or a folder.
    func dragged(_ saved: AUVSavedTheme) -> NSItemProvider {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("auv-theme-\(saved.id)", isDirectory: true)
        let file = folder.appendingPathComponent(Self.fileName(saved))
        guard let data = store.library?.data(saved.id), (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              (try? data.write(to: file, options: .atomic)) != nil else { return NSItemProvider() }
        return NSItemProvider(contentsOf: file) ?? NSItemProvider()
    }

    /// Somebody's theme file: into the library, and on.
    func open(_ data: Data, named name: String = "") {
        tab = .library
        // One that somebody put together by hand or had put together.
        if AUVThemePackage(file: data) == nil, AUVThemeZip.isZip(data) {
            Task {
                let bundle = await Task.detached { AUVThemeIntake.bundle(zip: data) }.value
                guard let bundle else { return refuse(.notATheme) }
                await take(bundle, named: name, for: agent)
            }
            return
        }
        do {
            try store.apply(try store.importTheme(data, named: name))
            note = .opened
        } catch AUVThemeStore.Failure.notATheme {
            note = .notATheme
        } catch {
            note = .notSaved
        }
    }

    // MARK: Prompt

    func copyPrompt(_ language: AppLanguage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(store.themes.prompt.text(language, for: agent), forType: .string)
        note = .copied
    }

    func changePrompt(_ body: (inout AUVThemePrompt) -> Void) {
        let before = store.themes.prompt
        store.changePrompt(body)
        guard store.themes.prompt != before else { return }
        // What was copied is no longer what the choices say.
        if note == .copied || note == .copiedTemplate { note = nil }
    }

    func copyCorrection(_ language: AppLanguage) {
        guard let shortfall else { return }
        copy(shortfall.text(store.themes.prompt, language))
        note = .copiedCorrection
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        note = .copied
    }

    func copy(_ template: CGImage?) {
        guard let template, let data = try? AUVThemeShelf.png(template) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
        note = .copiedTemplate
    }

    /// A file to drag into the AI's window beside one's own picture.
    func templateFile(named name: String, _ template: CGImage? = nil) -> NSItemProvider {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".png")
        guard let image = template ?? store.themes.prompt.template(), let data = try? AUVThemeShelf.png(image),
              (try? data.write(to: file, options: .atomic)) != nil else { return NSItemProvider() }
        return NSItemProvider(contentsOf: file) ?? NSItemProvider()
    }

    func copyTemplate() {
        guard let image = store.themes.prompt.template(), let data = try? AUVThemeShelf.png(image) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
        note = .copiedTemplate
    }

    func saveTemplate(named name: String) {
        guard let image = store.themes.prompt.template(), let data = try? AUVThemeShelf.png(image) else { return }
        Task {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = name + ".png"
            guard let url = await Self.ask(panel) else { return }
            do { try data.write(to: url, options: .atomic) } catch { note = .notSaved }
        }
    }

    // MARK: Preview

    /// Fills the examples up, and lets them go back a moment later.
    func playFillUp() {
        filling?.cancel()
        isFilled = true
        filling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.isFilled = false }
        }
    }
}

/// Who made the theme: one field under the save panel's own.
@MainActor
final class AUVThemeMaker: ObservableObject {
    @Published var name: String
    init(_ name: String) { self.name = name }

    private struct Field: View {
        @ObservedObject var maker: AUVThemeMaker
        let zh: Bool

        var body: some View {
            HStack(spacing: 8) {
                Text(zh ? "作者：" : "Made by:")
                TextField(zh ? "可以不填" : "Optional", text: $maker.name).frame(width: 220)
            }
            .padding(12)
        }
    }

    static func field(_ maker: AUVThemeMaker, zh: Bool) -> NSView {
        let view = NSHostingView(rootView: Field(maker: maker, zh: zh))
        view.frame.size = view.fittingSize
        return view
    }
}

extension AUVThemeEditor.Note {
    static func names(_ zh: Bool) -> [String] { zh ? ["充足", "不到一半", "快用完", "刚加满", "用完了"] : ["Plenty", "Under half", "Nearly out", "Just filled up", "Nothing left"] }

    func text(_ zh: Bool) -> String {
        switch self {
        case .sheet: zh ? "已换上。" : "It is on."
        case .unsureSheet: zh ? "四格分得不太清楚，已按位置平分。" : "The four places were not clear, so the picture was divided evenly."
        case .movingSheet: zh ? "已换上，角色会动。" : "It is on, and it moves."
        case .moving: zh ? "认出一个会动的角色，所有读数共用它。" : "One moving character, used for every reading."
        case .stillFilm: zh ? "没能从动图里抠出角色。换成纯色或透明背景的试试。" : "No character could be cut out of this. Try one on a plain or clear ground."
        case .single: zh ? "认出一个角色，所有读数共用它。" : "One character, used for every reading."
        case .cutOut: zh ? "已抠出主角，所有读数共用它。" : "The figure in the photo was cut out."
        case .firstOfSeveral: zh ? "图里并排有几个人物，用了最左边那个。想用别的，先把它单独裁出来。"
            : "Several figures side by side: the first was taken. For another one, crop the picture to it."
        case .noFigure: zh ? "这张照片里没认出主角，已用作剩余部分的图片。" : "No figure found in this photo, so it became the level's picture."
        case .notAPicture: zh ? "这张图片读不了，换成 PNG 或 JPG 试试。" : "This picture could not be read. Try a PNG or JPG."
        case .onlyALink: zh ? "那边只给了网址，没给图片。在那边复制图片，再到这里粘贴。" : "Only a web address came along, not the picture. Copy the picture there and paste it here."
        case let .states(count): zh ? (count == 4 ? "四种状态都换上了。" : "换上了 \(count) 种状态。") : (count == 4 ? "All four states are on." : "\(count) states are on.")
        case let .state(pose): zh ? "已换掉“\(Self.names(true)[pose % 5])”这张。" : "“\(Self.names(false)[pose % 5])” has its new picture."
        case .notStates: zh ? "没认出来。放一张完整的大图，或者几张一起放，每张只画一种状态。" : "Not recognised. Put in one whole sheet, or several pictures with one state on each."
        case let .pieces(counts): counts.text(zh)
        case let .openedPartly(missed): zh ? "已加入主题库，并且换上了。有 \(missed) 张图没认出来。" : "Added to your themes, and on. \(missed) pictures were not recognised."
        case .notATheme: zh ? "这个文件不是 AUV 主题。" : "This is not an AUV theme."
        case .notSaved: zh ? "没能存到磁盘，什么都没改。" : "It could not be saved to disk. Nothing was changed."
        case .fileNotSaved: zh ? "主题存好了，但没能写到那个位置。用“另存为…”换个位置试试。" : "The theme is saved, but its file could not be written there. Choose another place with Save As…."
        case .opened: zh ? "已加入主题库，并且换上了。" : "Added to your themes, and on."
        case .copied: zh ? "提示词已复制。" : "Prompt copied."
        case .copiedCorrection: zh ? "修改要求已复制，贴到刚才和 AI 的对话里。" : "Correction copied. Paste it into the same chat with the AI."
        case .copiedTemplate: zh ? "模板图已复制，贴在第二张。" : "Template copied. Paste it as the second picture."
        }
    }
}
