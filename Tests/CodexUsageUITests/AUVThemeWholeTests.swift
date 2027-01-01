import AppKit
import SwiftUI
import Testing
@testable import CodexUsageUI

@Suite("A whole theme: sheets, names, files and turns", .serialized)
@MainActor
struct AUVThemeWholeTests {
    private let ground = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)

    private func canvas(_ w: Int, _ h: Int, ground: CGColor? = nil, _ draw: (CGContext) -> Void) throws -> CGImage {
        let p = try #require(AUVThemePixels(w, h))
        if let ground { p.context.setFillColor(ground); p.context.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
        // From the top left corner, as one thinks of a sheet.
        p.context.translateBy(x: 0, y: CGFloat(h)); p.context.scaleBy(x: 1, y: -1)
        draw(p.context)
        return try #require(p.image)
    }

    /// Somebody of a head and a body, standing on `foot`.
    private func figure(_ c: CGContext, _ x: Double, _ foot: Double, _ wide: Double, _ tall: Double, _ tone: Double = 0.3) {
        c.setFillColor(CGColor(srgbRed: 0.95, green: 0.8, blue: 0.7, alpha: 1))
        c.fillEllipse(in: CGRect(x: x - wide * 0.3, y: foot - tall, width: wide * 0.6, height: wide * 0.6))
        c.setFillColor(CGColor(srgbRed: 0.1, green: tone, blue: 0.4, alpha: 1))
        c.fill(CGRect(x: x - wide / 2, y: foot - tall + wide * 0.5, width: wide, height: tall - wide * 0.5))
    }

    private func squares(_ c: CGContext, _ y: Double) {
        for (i, tone) in [0.2, 0.4, 0.6, 0.8].enumerated() {
            c.setFillColor(CGColor(srgbRed: tone, green: 0.7, blue: 0.3, alpha: 1))
            c.fill(CGRect(x: 300 + Double(i) * 110, y: y, width: 60, height: 60))
        }
    }

    private func idleSheet(_ versions: Int = 2) throws -> CGImage {
        try canvas(1024, versions == 2 ? 1024 : 560, ground: ground) { c in
            for v in 0..<versions { for i in 0..<4 { figure(c, 128 + Double(i) * 256, 420 + Double(v) * 450, 150, [330, 300, 210, 150][i], 0.2 + Double(v) * 0.4) } }
            if versions == 2 { squares(c, 940) }
        }
    }
    private func bodySheet(_ count: Int = 2) throws -> CGImage {
        try canvas(1024, 1024, ground: ground) { c in for i in 0..<count { figure(c, count == 1 ? 512 : 256 + Double(i) * 512, 1000, 300, 960) } }
    }
    private func extrasSheet() throws -> CGImage {
        try canvas(1024, 1024, ground: ground) { c in
            for i in 0..<2 { figure(c, 256 + Double(i) * 512, 440, 200, 400) }
            for i in 0..<4 { figure(c, 128 + Double(i) * 256, 800, 160, 200) }
            squares(c, 920)
        }
    }
    private func phoneSheet() throws -> CGImage {
        try canvas(1024, 1024, ground: ground) { c in for i in 0..<8 { figure(c, 128 + Double(i % 4) * 256 + Double(i % 3), 490 + Double(i / 4) * 510, 150, 440) } }
    }

    private func fresh() -> AUVThemeStore {
        let store = AUVThemeStore()
        store.open(FileManager.default.temporaryDirectory.appendingPathComponent("auv-whole-\(UUID().uuidString)", isDirectory: true))
        return store
    }

    // MARK: Sheets

    @Test("Two whole figures that reach over each other's columns are still two")
    func overlapping() throws {
        let sheet = try canvas(1024, 1024, ground: ground) { c in
            for i in 0..<2 { figure(c, 270 + Double(i) * 484, 1000, 300, 960) }
            // A hem to the right below, a sleeve to the left above it.
            c.fill(CGRect(x: 300, y: 900, width: 260, height: 60))
            c.fill(CGRect(x: 480, y: 500, width: 260, height: 60))
        }
        let body = try #require(AUVThemeReader.pieces(sheet))
        #expect(body.parts == [.body(0), .body(1)])
        #expect(try #require(body.images[.body(0)]).height > 900 && #require(body.images[.body(1)]).height > 900)
        // One that is broad stays one.
        let one = try canvas(1024, 1024, ground: ground) { c in figure(c, 512, 1000, 800, 960) }
        #expect(try #require(AUVThemeReader.pieces(one, as: .body)).parts == [.body(0)])
    }

    @Test("Each large picture is known by its layout and cut into its places")
    func sheets() throws {
        let idle = try #require(AUVThemeReader.pieces(try idleSheet()))
        #expect(idle.parts == Set([0, 1, 2, 4, 5, 6, 7, 9].map { .pose($0) }) && idle.squares.count == 4 && idle.isIdle)
        // One that is worn out is lower in the same frame.
        let plenty = try #require(idle.images[.pose(0)]), none = try #require(idle.images[.pose(4)])
        #expect(plenty.height == none.height && AUVThemeReader.figureHeight(none) * 2 < AUVThemeReader.figureHeight(plenty))

        let body = try #require(AUVThemeReader.pieces(try bodySheet()))
        #expect(body.parts == [.body(0), .body(1)])
        #expect(Double(try #require(body.images[.body(0)]).height) > 900)
        #expect(try #require(AUVThemeReader.pieces(try bodySheet(1))).parts == [.body(0)])

        let extras = try #require(AUVThemeReader.pieces(try extrasSheet()))
        #expect(extras.parts == [.pose(3), .pose(8), .face(0), .face(1), .face(2), .face(3)] && extras.squares.count == 4 && !extras.isIdle)
        #expect(Set((0..<4).compactMap { extras.images[.face($0)]?.width }).count == 1)

        let phone = try #require(AUVThemeReader.pieces(try phoneSheet()))
        #expect(phone.parts == [.phone(0)] && phone.strips[.phone(0)]?.count == 8)
    }

    @Test("Sheets from before are left to the old reading, unless a place was named")
    func oldSheets() throws {
        #expect(AUVThemeReader.pieces(try idleSheet(1)) == nil)
        #expect(try #require(AUVThemeReader.pieces(try idleSheet(1), as: .idle)).parts == [.pose(0), .pose(1), .pose(2), .pose(4)])
        let banner = try canvas(1024, 1024, ground: ground) { c in
            c.setFillColor(CGColor(srgbRed: 0.6, green: 0.8, blue: 0.9, alpha: 1)); c.fill(CGRect(x: 30, y: 30, width: 960, height: 250))
            for i in 0..<4 { figure(c, 128 + Double(i) * 256, 800, 160, 300) }
        }
        #expect(AUVThemeReader.pieces(banner) == nil)
    }

    @Test("The templates are read as the sheets they stand for, so what is drawn over them is too")
    func templates() throws {
        for versions in [1, 2] {
            var ask = AUVThemePrompt()
            ask.versions = versions
            for sheet in AUVThemeReader.Sheet.allCases {
                let image = try #require(ask.template(sheet)).limited(to: 768), found = AUVThemeReader.pieces(image, as: sheet == .idle && versions == 1 ? .idle : nil)
                let wanted: Set<AUVThemeShelf.Part> = switch sheet {
                case .idle: Set([0, 1, 2, 4].flatMap { versions == 2 ? [.pose($0), .pose($0 + 5)] : [.pose($0)] })
                case .body: Set((0..<versions).map { .body($0) })
                case .extras: Set((0..<versions).map { .pose(3 + $0 * 5) } + (0..<versions * 4).map { .face($0) })
                case .phone: [.phone(0)]
                }
                #expect(found?.parts == wanted, "\(sheet) \(versions)")
                for language in [AppLanguage.simplifiedChinese, .english] { #expect(ask.text(sheet, language, for: "codex").count > 450) }
            }
        }
    }

    @Test("A large picture that is not as asked comes with the words that put it right")
    func shortfall() async throws {
        typealias Sheet = AUVThemeReader.Sheet
        func lack(_ picture: CGImage, _ sheet: Sheet) -> AUVThemeShortfall? { .of(picture, as: sheet, read: AUVThemeReader.pieces(picture, as: sheet)) }
        // As asked, with one version or two, and the templates themselves.
        for (picture, sheet) in [(try idleSheet(), Sheet.idle), (try idleSheet(1), .idle), (try bodySheet(), .body), (try bodySheet(1), .body), (try extrasSheet(), .extras), (try phoneSheet(), .phone)] {
            #expect(lack(picture, sheet) == nil, "\(sheet)")
        }
        for versions in [1, 2] {
            var ask = AUVThemePrompt()
            ask.versions = versions
            for sheet in Sheet.allCases { #expect(lack(try #require(ask.template(sheet)), sheet) == nil, "\(sheet) \(versions)") }
        }
        // One is missing below, and there are no squares.
        let seven = try canvas(1024, 1024, ground: ground) { c in
            for i in 0..<4 { figure(c, 128 + Double(i) * 256, 440, 150, 330) }
            for i in 0..<3 { figure(c, 170 + Double(i) * 340, 940, 150, 330) }
        }
        let idle = try #require(lack(seven, .idle))
        #expect(idle.rows == [4, 3])
        let zh = idle.text(AUVThemePrompt(), .simplifiedChinese), en = idle.text(AUVThemePrompt(), .english)
        #expect(zh.contains("2 行，从上到下每行 4、3 个") && zh.contains("共 8 个角色") && zh.contains("#FF00FF"))
        #expect(en.contains("2 rows, from top to bottom 4, 3") && en.contains("8 figures in all"))
        let bare = try canvas(1024, 1024, ground: ground) { c in
            for i in 0..<2 { figure(c, 256 + Double(i) * 512, 440, 200, 400) }
            for i in 0..<4 { figure(c, 128 + Double(i) * 256, 800, 160, 200) }
        }
        let extras = try #require(lack(bare, .extras))
        #expect(extras.rows == [2, 4] && extras.squares == 0 && extras.text(AUVThemePrompt(), .simplifiedChinese).contains("色块 0 个"))
        // A room behind the figures.
        let room = try canvas(800, 800, ground: CGColor(srgbRed: 0.8, green: 0.75, blue: 0.7, alpha: 1)) { c in figure(c, 400, 780, 200, 700) }
        #expect(try #require(lack(room, .body)).rows == nil)

        // In the editor: what was made out is put in, the words are offered, and go with the next picture.
        let editor = AUVThemeEditor(store: fresh())
        await editor.take([.data(try AUVThemeShelf.png(seven))], for: .init(agent: "codex", sheet: .idle))
        #expect(editor.shortfall == idle && editor.store.files(editor.slot(for: "codex").theme.art).hasPose)
        await editor.take([.data(try AUVThemeShelf.png(try idleSheet()))], for: .init(agent: "codex", sheet: .idle))
        #expect(editor.shortfall == nil && editor.note != nil)
        await editor.take([.data(try AUVThemeShelf.png(room))], for: .init(agent: "codex", sheet: .idle))
        #expect(editor.note == .notStates && editor.shortfall?.rows == nil && editor.shortfall != nil)
    }

    @Test("Every large picture's words end with what can be counted, and a changed choice takes back Copied")
    func checkAndCopied() throws {
        for sheet in AUVThemeReader.Sheet.allCases {
            let ask = AUVThemePrompt()
            #expect(ask.text(sheet, .simplifiedChinese).components(separatedBy: "\n\n").last == ask.check(sheet, true))
            #expect(ask.text(sheet, .english).components(separatedBy: "\n\n").last == ask.check(sheet, false))
        }
        let editor = AUVThemeEditor(store: fresh())
        editor.note = .copied
        editor.changePrompt { $0.versions = 2 }
        #expect(editor.note == .copied)
        editor.changePrompt { $0.mood = .cool }
        #expect(editor.note == nil)
    }

    @Test("Two figures in a picture called whole are both taken")
    func namedSheets() async throws {
        let read = await AUVThemeIntake.read([.init(name: "全身立绘.png", data: try AUVThemeShelf.png(try bodySheet()))])
        #expect(read.pieces.parts == [.body(0), .body(1)] && read.missed == 0)
    }

    @Test("Whose character it is goes into the file and comes back out of it")
    func credit() throws {
        var theme = AUVTheme(), themes = AUVThemeSet()
        #expect(!String(decoding: try JSONEncoder().encode(theme), as: UTF8.self).contains("credit"))
        theme.credit = .init(artist: "Somebody\nElse", source: "https://example.com/art", terms: "Non-commercial use only")
        theme.tidy()
        #expect(theme.credit.artist == "Somebody Else" && theme.credit.link != nil)
        themes.agents["codex"] = .init(mode: .own, theme: theme)
        themes.agents["grok"] = .init(mode: .own, theme: theme)
        #expect(themes.credits == [theme.credit])
        let file = try AUVThemePackage(name: "T", author: nil, preview: nil, themes: themes, pictures: [:], hues: nil, squares: nil, strips: nil).file()
        #expect(AUVThemePackage(file: file)?.themes.credits == [theme.credit])
        let page = try #require(AUVThemeZip.open(file)?.first { $0.name == "CREDITS.txt" })
        #expect(String(decoding: page.data, as: UTF8.self).contains("https://example.com/art"))
        for source in ["javascript:alert(1)", "file:///etc/hosts", "somewhere", ""] { #expect(AUVThemeCredit(artist: "A", source: source).link == nil) }
    }

    @Test("A face or a whole figure can be turned round alone")
    func turnedAlone() throws {
        var theme = AUVTheme()
        theme.turn(.face(1)); theme.turn(.pose(4))
        #expect(theme.isTurned(.face(1)) && theme.isTurned(.pose(4)) && !theme.isTurned(.body(0)) && !theme.isTurned(.face(0)))
        theme.flips = true
        #expect(!theme.isTurned(.face(1)) && theme.isTurned(.body(0)))
        let back = try JSONDecoder().decode(AUVTheme.self, from: JSONEncoder().encode(theme))
        #expect(back == theme)
        // Placed before pictures could be turned alone.
        #expect(try JSONDecoder().decode(AUVTheme.Place.self, from: Data(#"{"zoom":120,"x":3,"y":0}"#.utf8)) == .init(zoom: 120, x: 3))
        theme.turn(.face(1))
        #expect(theme.placed.isEmpty)
    }

    // MARK: Names

    @Test("Every name AUV writes is read back, and the Chinese ones too")
    func names() {
        for part in AUVThemeShelf.Part.all { #expect(AUVThemeNames.part(AUVThemeNames.name(part) + ".heic") == .part(part), "\(part)") }
        let said: [(String, AUVThemeNames.Found?)] = [
            ("待机-多-1.png", .part(.pose(0))), ("待机_无_2.png", .part(.pose(9))), ("加满2.png", .part(.pose(8))), ("全身立绘-2.jpg", .part(.body(1))),
            ("头像-少.png", .part(.face(2))), ("头像 无 2.png", .part(.face(7))), ("用量条背景.png", .part(.photo)), ("手机-1-3.png", .moment(version: 0, index: 2)),
            ("phone-2-8.png", .moment(version: 1, index: 7)), ("手机动图.gif", .part(.phone(0))), ("idle-half.png", .part(.pose(1))), ("full-body.png", .part(.body(0))),
            ("状态1.jpg", nil), ("无题.png", nil), ("Screenshot 2026-12-30.png", nil), ("1.png", nil), ("中文名字.png", nil),
        ]
        for (name, found) in said { #expect(AUVThemeNames.part(name) == found, "\(name)") }
    }

    // MARK: Files

    @Test("A zip comes back as it went in, also one from another program")
    func zip() throws {
        let long = Data(repeating: 65, count: 90_000), entries = [AUVThemeZip.Entry(name: "a/待机-多.png", data: Data([1, 2, 3])), .init(name: "theme.json", data: long)]
        let packed = AUVThemeZip.pack(entries), read = try #require(AUVThemeZip.open(packed))
        #expect(read.map(\.name) == entries.map(\.name) && read.map(\.data) == entries.map(\.data) && AUVThemeZip.pack(entries) == packed)
        // Changed or cut off, it is no longer taken.
        var broken = packed
        broken[30 + "a/待机-多.png".utf8.count] ^= 0xFF
        #expect(AUVThemeZip.open(broken) == nil && AUVThemeZip.open(packed.prefix(packed.count / 2)) == nil && AUVThemeZip.open(Data()) == nil)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("auv-zip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("主题/claude"), withIntermediateDirectories: true)
        try long.write(to: folder.appendingPathComponent("主题/claude/idle-plenty.png"))
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); tool.currentDirectoryURL = folder; tool.arguments = ["-q", "-r", "out.zip", "主题"]
        try tool.run(); tool.waitUntilExit()
        let theirs = try #require(AUVThemeZip.open(try Data(contentsOf: folder.appendingPathComponent("out.zip"))))
        #expect(theirs.map(\.data) == [long] && AUVThemePackage.tidied(theirs).map(\.name) == ["claude/idle-plenty.png"])
    }

    @Test("A whole theme is saved as folders and opens the same, every picture in its place")
    func package() async throws {
        let store = fresh(), editor = AUVThemeEditor(store: store)
        editor.agent = "claude-code"
        for sheet in [try idleSheet(), try bodySheet(), try extrasSheet(), try phoneSheet()] { await editor.take([.data(try AUVThemeShelf.png(sheet))]) }
        let theme = try #require(store.theme(for: "claude-code")), info = try #require(store.info(theme.art))
        #expect((0..<10).allSatisfy(info.has) && info.body(1) == 1 && info.face(4) == 3 && info.phone()?.strip.count == 8 && info.squares?.count == 4)
        #expect(theme.avatar == .face && theme.showsCharacter && theme.portrait == .side)

        let file = try store.package()
        let names = try #require(AUVThemeZip.open(file)).map(\.name)
        #expect(names.contains("theme.json") && names.contains("claude/idle-none-2.heic") && names.contains("claude/portrait-1.heic") && names.contains("claude/phone-1-moving.heic"))
        let other = fresh()
        try other.unpack(file)
        let back = try #require(other.theme(for: "claude-code")), its = try #require(other.info(back.art))
        #expect(its == info)
        for part in info.parts { #expect(other.shelf?.data(back.art, part) == store.shelf?.data(theme.art, part), "\(part)") }
        // The one page of before still opens.
        var old = try AUVThemeStore.opened(file)
        old.auvTheme = 1
        old.pictures = old.pictures.mapValues { $0.filter { $0.key.hasPrefix("pose") } }
        #expect(AUVThemePackage(file: try JSONEncoder().encode(old))?.pictures.count == 1)
    }

    @Test("A folder an AI put together becomes a theme with each agent's own")
    func folder() async throws {
        let store = fresh(), editor = AUVThemeEditor(store: store)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("auv-folder-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for agent in ["claude", "Codex"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(agent), withIntermediateDirectories: true) }
        for (index, name) in ["idle-plenty-1", "idle-half-1", "idle-low-1", "idle-none-1", "full-1"].enumerated() {
            let one = try canvas(500, 500, ground: ground) { c in figure(c, 250, 490, 200, [470, 420, 300, 200, 480][index]) }
            try AUVThemeShelf.png(one).write(to: root.appendingPathComponent("claude/\(name).png"))
        }
        try AUVThemeShelf.png(try bodySheet(1)).write(to: root.appendingPathComponent("Codex/全身.png"))
        try Data("no picture".utf8).write(to: root.appendingPathComponent("Codex/头像-多.png"))
        try Data(##"{"name":"测试主题","author":"AI","agents":{"claude":{"colours":["#80C0A0","#F5F5F5","#E8F0EC","#206040"]}}}"##.utf8).write(to: root.appendingPathComponent("theme.json"))
        await editor.take([.file(root)])
        #expect(store.kept.first?.name == "测试主题" && store.kept.first?.author == "AI" && editor.note == .openedPartly(1))
        let claude = try #require(store.theme(for: "claude-code").flatMap { store.info($0.art) }), codex = try #require(store.theme(for: "codex").flatMap { store.info($0.art) })
        #expect((0..<5).allSatisfy(claude.has) && !claude.has(5) && claude.squares?.first?.lowercased() == "#80c0a0")
        // Of the whole figure its upper half serves on the cards.
        #expect(codex.body() == 0 && codex.has(0) && store.theme(for: "gemini") == nil)
    }

    @Test("A second character takes the first one's other pictures away, the same one keeps them")
    func another() async throws {
        let store = fresh(), editor = AUVThemeEditor(store: store)
        await editor.take([.data(try AUVThemeShelf.png(try idleSheet())), .data(try AUVThemeShelf.png(try extrasSheet()))])
        var info = try #require(store.info(editor.slot.theme.art))
        #expect(info.has(3) && info.face(0) == 0 && info.has(9))
        await editor.take([.data(try AUVThemeShelf.png(try idleSheet()))])
        info = try #require(store.info(editor.slot.theme.art))
        #expect(info.has(3) && info.face(0) == 0)
        // Put in one place alone it changes nothing else.
        editor.choose(.face(2))
        let one = try canvas(300, 300, ground: ground) { c in figure(c, 150, 290, 200, 280, 0.9) }
        await editor.take([.data(try AUVThemeShelf.png(one))])
        let after = try #require(store.info(editor.slot.theme.art))
        #expect(after == info)
        store.undo()
        #expect(store.info(editor.slot.theme.art) == info)
        editor.swap(.pose(0), .pose(5))
        editor.remove(.face(1))
        #expect(store.info(editor.slot.theme.art)?.faces?[1] == false)
    }

    // MARK: Which one is shown

    private func reading(_ percent: Double) -> UsageGaugeReading { .make(fiveHour: UsageGaugeWindow(remainingPercent: percent), sevenDay: UsageGaugeWindow(remainingPercent: 50)) }

    @Test("Two pictures of a state take turns; with one, the calm states do; nothing left has its own")
    func turns() {
        var one = AUVThemeShelf.Info(poses: [true, true, true, true]), two = one
        two.more = [true, true, true, true, true, true]
        func pick(_ percent: Double, _ info: AUVThemeShelf.Info, cheers: Bool = false, _ turn: Int? = 1) -> AUVThemeShelf.Info.Pick {
            AUVThemeScene.pick(reading(percent), cheers: cheers, turn: turn.map { turn in { turn } }, info: info)
        }
        #expect(pick(80, two) == .init(state: 0, version: 1, turns: true) && two.pose(0, 1) == 5)
        #expect(pick(10, two) == .init(state: 2, version: 1, turns: true) && pick(0, two).state == 4 && two.pose(4, 1) == 9)
        #expect(pick(100, two, cheers: true) == .init(state: 3, version: 1, turns: true))
        #expect(pick(80, one) == .init(state: 1, turns: true) && pick(10, one) == .init(state: 2))
        #expect(pick(80, two, nil) == .init(state: 0) && pick(0, one).state == 4 && one.pose(4) == 2)
        one.poses = [true, false, false, false]
        #expect(one.pose(4) == 0 && one.single == 0)
    }

    @Test("A theme with nothing new is written as before; what is new comes back")
    func written() throws {
        var theme = AUVTheme()
        theme.sizes[2] = 10
        let plain = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(theme)) as? [String: Any])
        #expect((plain["sizes"] as? [Double])?.count == 4 && plain["placed"] == nil)
        theme.turned[7] = true
        theme.placed["face1.png"] = .init(zoom: 900, x: 12, y: -5)
        theme.placed["../x"] = .init(zoom: 120)
        var back = try JSONDecoder().decode(AUVTheme.self, from: JSONEncoder().encode(theme))
        #expect(back.turned[7] && back.sizes[2] == 10 && back.placed == ["face1.png": .init(zoom: 300, x: 12, y: -5)])
        // Every setting is written: one left out would come back even.
        for key in Mirror(reflecting: theme).children.compactMap(\.label) where !["placed", "credit", "poster"].contains(key) { #expect(plain[key] != nil, "\(key)") }
        back.placed = [:]
        #expect(back != theme)
    }

    @Test("A whole figure stands in the sidebar while there is room, else its upper half")
    func whole() {
        #expect(AUVThemePortraitPlan.side(width: 220, height: 900, listEnd: 200, shape: 0.45) == 420)
        #expect(AUVThemePortraitPlan.side(width: 220, height: 560, listEnd: 200, shape: 0.45) == 352)
        #expect(AUVThemePortraitPlan.side(width: 220, height: 420, listEnd: 200, shape: 0.45) == 210)
        #expect(AUVThemeWhole.isWhole(0.45, in: CGSize(width: 220, height: 420)) && !AUVThemeWhole.isWhole(0.45, in: CGSize(width: 196, height: 196)))
    }
}
