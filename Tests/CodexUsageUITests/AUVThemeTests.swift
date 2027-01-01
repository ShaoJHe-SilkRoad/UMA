import AppKit
import SwiftUI
import Testing
@testable import CodexUsageUI

/// A person's own card themes: what a file may hold, how a picture is taken
/// apart, that nothing is lost on disk, and that every choice draws.
@MainActor
@Suite("Card themes", .serialized)
struct AUVThemeTests {
    // MARK: Helpers

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("auv-themes-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func find(_ image: CGImage) throws -> AUVThemeReader.Finding { try #require(AUVThemeReader.read(image)) }

    private enum Ground { case magenta, green, clear, white }

    /// Four figures, each lower than the last one, on a flat ground.
    private func sheet(_ ground: Ground, columns: Int = 2, banner: Bool = false, table: Bool = false, side: Int = 480) throws -> CGImage {
        let p = try #require(AUVThemePixels(side, side))
        let c = p.context
        switch ground {
        case .magenta: c.setFillColor(CGColor(srgbRed: 0.98, green: 0.02, blue: 0.97, alpha: 1))
        case .green: c.setFillColor(CGColor(srgbRed: 0.02, green: 0.98, blue: 0.03, alpha: 1))
        case .white: c.setFillColor(CGColor(gray: 1, alpha: 1))
        case .clear: c.setFillColor(CGColor(gray: 0, alpha: 0))
        }
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.translateBy(x: 0, y: CGFloat(side))
        c.scaleBy(x: 1, y: -1)
        let rows = 4 / columns, cell = CGFloat(side / columns), top: CGFloat = banner ? CGFloat(side) * 0.4 : 0
        let tall = banner || columns == 4 ? CGFloat(side) * 0.25 : cell
        if banner {
            c.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.7, alpha: 1))
            c.fill(CGRect(x: 10, y: 10, width: side - 20, height: side / 4))
        }
        for i in 0..<4 {
            let x = CGFloat(i % columns) * cell, y = top + CGFloat(i / columns) * (rows == 1 ? 0 : cell)
            let h = tall * (0.8 - CGFloat(i) * 0.1), w = cell * 0.6
            c.setFillColor(CGColor(srgbRed: 0.5, green: 0.42, blue: 0.2 + 0.05 * Double(i), alpha: 1))
            c.fill(CGRect(x: x + cell * 0.2, y: y + tall * 0.9 - h, width: w, height: h))
            if table { c.fill(CGRect(x: x + cell * 0.08, y: y + tall * 0.9 - 2, width: cell * 0.84, height: 2)) }
        }
        return try #require(p.image)
    }

    private func reading(_ five: Double, _ seven: Double = 71) -> UsageGaugeReading {
        .make(fiveHour: UsageGaugeWindow(remainingPercent: five), sevenDay: UsageGaugeWindow(remainingPercent: seven))
    }

    private func scene(_ theme: AUVTheme, _ five: Double = 62, size: CGSize = CGSize(width: 240, height: 61)) -> AUVThemeScene {
        var scene = AUVThemeScene(theme: theme, size: size)
        scene.providerID = "claude"
        scene.take(reading(five), nil)
        scene.reset = "14:20"
        scene.secondReset = "1月2日"
        return scene
    }

    private func storeWithCharacter() throws -> (AUVThemeStore, String) {
        let store = AUVThemeStore()
        store.open(try folder())
        guard case let .sheet(poses, _, _, _, _) = try find(try sheet(.magenta)) else { throw CocoaError(.fileReadCorruptFile) }
        return (store, try store.keep(AUVThemeArt(poses: poses)))
    }

    // MARK: The data

    @Test("A theme file with nonsense in it becomes a theme a card can draw")
    func tidiesWhatItReads() throws {
        let text = ##"{"art":"../../etc","texture":"velvet","cell":"coarse","mainColor":"red","groundColor":"#12345g","frameColor":"#A1b2C3","fillOpacity":900,"groundOpacity":-4,"radius":"x","turned":[true],"characterSize":130,"frame":"line","unknown":1}"##
        let theme = try JSONDecoder().decode(AUVTheme.self, from: Data(text.utf8))
        #expect(theme.art.isEmpty && theme.texture == .smooth && theme.cell == .coarse)
        #expect(theme.mainColor.isEmpty && theme.groundColor.isEmpty && theme.frameColor == "#A1b2C3")
        #expect(theme.fillOpacity == 100 && theme.groundOpacity == 0 && theme.radius == 14 && theme.characterSize == 130)
        #expect(theme.turned == AUVTheme.even(false) && theme.frame == .line)
        #expect(try JSONDecoder().decode(AUVTheme.self, from: JSONEncoder().encode(theme)) == theme)
    }

    @Test("An agent follows all, keeps AUV's look, or has its own")
    func resolvesThemes() {
        var set = AUVThemeSet()
        #expect(set.theme(for: "claude.browserSync") == nil)
        set.all.theme.radius = 3
        #expect(set.theme(for: "codex") == nil, "a theme that is not in use must not show")
        set.all.mode = .own
        #expect(set.theme(for: "codex.local")?.radius == 3 && set.theme(for: "made-up:Zed")?.radius == 3)
        set.agents["claude-code"] = .init(mode: .plain)
        #expect(set.theme(for: "claude") == nil && set.theme(for: "claude.browserSync") == nil && set.theme(for: "claude-code") == nil)
        var own = AUVTheme()
        own.radius = 9
        set.agents["claude-code"] = .init(mode: .own, theme: own)
        #expect(set.theme(for: "claude")?.radius == 9 && set.theme(for: "gemini")?.radius == 3)
        for agent in ProviderProductID.allCases { #expect(AUVThemeBoard.agents.contains(AUVThemeSet.key(agent.rawValue))) }
    }

    // MARK: Pictures

    @Test("Sheets on magenta, green and nothing are cut into four")
    func readsSheets() throws {
        for ground in [Ground.magenta, .green, .clear] {
            for columns in [2, 4] {
                guard case let .sheet(poses, _, _, banner, found) = try find(try sheet(ground, columns: columns)) else {
                    Issue.record("not seen as a sheet: \(ground) \(columns)")
                    continue
                }
                let heights = poses.compactMap { $0?.height }
                #expect(found == 4 && banner == nil && heights.count == 4)
                // One scale and one floor for all: the canvas is the same height.
                #expect(Set(heights).count == 1)
                let last = try #require(poses[3]), pixels = try #require(AUVThemePixels(last.width, last.height, last))
                #expect(pixels.at(last.width / 2, 1)[3] == 0, "the lowest pose is not blown up")
                #expect(pixels.at(last.width / 2, last.height - 2)[3] == 255, "and stands on the floor")
            }
        }
    }

    @Test("A banner above four stickers becomes the background")
    func readsBanner() throws {
        guard case let .sheet(poses, _, _, banner, found) = try find(try sheet(.magenta, columns: 4, banner: true)) else {
            Issue.record("not seen as a sheet")
            return
        }
        #expect(poses.compactMap { $0 }.count == 4 && found == 4)
        let picture = try #require(banner)
        #expect(picture.width > picture.height * 3)
    }

    @Test("A table line under a figure is erased")
    func erasesTableLine() throws {
        guard case let .sheet(plain, _, _, _, _) = try find(try sheet(.magenta)),
              case let .sheet(lined, _, _, _, _) = try find(try sheet(.magenta, table: true)) else { return }
        for (a, b) in zip(plain, lined) { #expect(abs((a?.width ?? 0) - (b?.width ?? 99)) <= 2) }
    }

    @Test("One character alone and an ordinary photo are told apart")
    func readsOthers() throws {
        let p = try #require(AUVThemePixels(200, 200))
        p.context.setFillColor(CGColor(srgbRed: 0.3, green: 0.5, blue: 0.4, alpha: 1))
        p.context.fillEllipse(in: CGRect(x: 60, y: 20, width: 80, height: 140))
        guard case let .single(figure, _) = try find(try #require(p.image)) else {
            Issue.record("a cut-out was not seen as one character")
            return
        }
        #expect(abs(figure.width - 80) <= 2 && abs(figure.height - 140) <= 2)
        guard case .photo = try find(try sheet(.white)) else {
            Issue.record("a photo was not seen as one")
            return
        }
        #expect(AUVThemeShelf.decode(Data("no picture".utf8), longest: 100) == nil)
    }

    @Test("AUV's example is a sheet AUV can read")
    func readsExample() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CodexUsageUI/Resources/Theme/theme-example-cat.jpg")
        let image = try #require(AUVThemeShelf.decode(try Data(contentsOf: url), longest: 2048))
        guard case let .sheet(poses, _, _, _, found) = try find(image) else {
            Issue.record("not a sheet")
            return
        }
        #expect(found == 4 && !poses.contains { $0 == nil })
    }

    @Test("Red and orange characters never colour a card like a warning")
    func avoidsWarningHues() throws {
        for (r, g, b) in [(0.95, 0.3, 0.1), (0.9, 0.7, 0.1), (0.8, 0.1, 0.1), (0.2, 0.4, 0.9), (0.5, 0.5, 0.5)] {
            let p = try #require(AUVThemePixels(50, 50))
            p.context.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
            p.context.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
            let hue = AUVThemeScheme.hue(try #require(p.image))
            #expect(!(hue > -0.15 && hue < 2), "\(r) \(g) \(b)")
        }
    }

    // MARK: The store

    @Test("Themes and their pictures come back after a restart; unused pictures go")
    func savesAndReads() throws {
        let place = try folder()
        let store = AUVThemeStore()
        store.open(place)
        guard case let .sheet(poses, _, _, _, _) = try find(try sheet(.green)) else { return }
        let first = try store.keep(AUVThemeArt(poses: poses)), second = try store.keep(AUVThemeArt(poses: poses))
        store.change { $0.all.theme.art = first; $0.all.mode = .own }
        store.change { $0.all.theme.art = second }
        store.changePrompt { $0.wishes = "保留尾巴" }
        store.flush()
        let foreign = place.appendingPathComponent("Pictures/notes")
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)

        let again = AUVThemeStore()
        again.open(place)
        #expect(again.themes == store.themes && again.themes.prompt.wishes == "保留尾巴")
        #expect(again.info(second)?.poses == [true, true, true, true] && again.shelf?.image(second, .pose(3)) != nil)
        #expect(again.info(first) == nil, "a picture no theme uses is removed")
        #expect(FileManager.default.fileExists(atPath: foreign.path), "what AUV did not make stays")
    }

    @Test("A broken file is kept aside and not written over")
    func keepsBrokenFile() throws {
        for text in ["{", #"{"format":7,"all":{"mode":"own","theme":{}}}"#] {
            let place = try folder(), broken = Data(text.utf8)
            try broken.write(to: place.appendingPathComponent("themes.json"))
            let store = AUVThemeStore()
            store.open(place)
            #expect(store.themes == AUVThemeSet())
            store.change { $0.all.mode = .own }
            store.flush()
            #expect(try Data(contentsOf: place.appendingPathComponent("themes-unreadable.json")) == broken)
        }
    }

    @Test("Undo and redo go step by step; one pull of a slider is one step")
    func undoes() throws {
        let store = AUVThemeStore()
        store.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.setMode(.own)
        for size in stride(from: 100.0, through: 130, by: 1) { editor.edit("size") { $0.characterSize = size } }
        editor.agent = "codex"
        editor.edit { $0.radius = 2 }
        #expect(store.themes.agents["codex"]?.mode == .own && store.themes.agents["codex"]?.theme.characterSize == 130)
        store.changePrompt { $0.wishes = "x" }
        store.undo()
        #expect(store.themes.agents["codex"] == nil && store.themes.all.theme.characterSize == 130 && store.themes.prompt.wishes == "x")
        store.undo()
        #expect(store.themes.all.theme.characterSize == 100 && store.themes.all.mode == .own)
        store.undo()
        #expect(store.themes.all.mode == .plain && !store.canUndo)
        store.redo(); store.redo(); store.redo()
        #expect(store.themes.agents["codex"]?.theme.radius == 2 && !store.canRedo)
        store.undo()
        editor.edit { $0.radius = 5 }
        #expect(!store.canRedo)
    }

    @Test("Without a folder nothing is kept and nothing is written")
    func hasNoFolder() {
        let store = AUVThemeStore()
        #expect(throws: AUVThemeStore.Failure.self) { try store.keep(AUVThemeArt()) }
        store.change { $0.all.mode = .own }
        store.flush()
        #expect(store.shelf == nil)
    }

    @Test("A theme file carries everything to another Mac; a bad one changes nothing")
    func packs() throws {
        let (store, art) = try storeWithCharacter()
        store.change { $0.all = .init(mode: .own, theme: { var t = AUVTheme(); t.art = art; t.edge = .cloud; return t }()) }
        let file = try store.package()

        let other = AUVThemeStore()
        other.open(try folder())
        try other.unpack(file)
        #expect(other.themes.all.theme.edge == .cloud && other.themes.all.theme.art != art)
        #expect(other.info(other.themes.all.theme.art)?.hasCharacter == true && other.info(other.themes.all.theme.art)?.hue != nil)

        let before = other.themes
        for bad in [Data(), Data("{}".utf8), Data(#"{"auvTheme":9}"#.utf8), file.prefix(file.count / 2)] {
            #expect(throws: AUVThemeStore.Failure.self) { try other.unpack(Data(bad)) }
        }
        #expect(other.themes == before)

        // Pictures that are none are left out, the rest is taken.
        let loose = try #require(AUVThemeZip.open(file)).map { $0.name.hasSuffix(".json") ? $0 : AUVThemeZip.Entry(name: $0.name, data: Data("junk".utf8)) }
        try other.unpack(AUVThemeZip.pack(loose))
        #expect(other.themes.all.theme.art.isEmpty && other.themes.all.theme.edge == .cloud)
        other.undo()
        #expect(other.themes == before)
    }

    @Test("Putting in a picture sets the theme up for it")
    func takesPictures() async throws {
        let store = AUVThemeStore()
        store.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.agent = "gemini"
        await editor.take(try AUVThemeShelf.png(try sheet(.magenta)))
        var theme = try #require(store.themes.theme(for: "gemini"))
        #expect(editor.note == .sheet && theme.characterCrop == 72 && theme.frame == .none && theme.icon == .none)
        #expect(store.themes.theme(for: "codex") == nil, "only the agent it was meant for")

        // The next one keeps the person's own layout.
        editor.edit { $0.arrange(.standard); $0.turned[1] = true }
        store.changePrompt { $0.style = .pixel }
        await editor.take(try AUVThemeShelf.png(try sheet(.green)))
        theme = editor.slot.theme
        #expect(theme.frame == .wrap && theme.texture == .pixel && theme.edge == .pixel && theme.turned == AUVTheme.even(false))

        let before = store.themes
        await editor.take(Data("no picture".utf8))
        #expect(editor.note == .notAPicture && store.themes == before)
        editor.open(Data("no theme".utf8))
        #expect(editor.note == .notATheme && store.themes == before)
    }

    // MARK: Drawing

    @Test("Every edge, frame, icon, font and texture draws at every size")
    func drawsEverything() throws {
        let (store, art) = try storeWithCharacter()
        let info = store.info(art)
        func draw(_ scene: AUVThemeScene) {
            let image = AUVThemePainter(scene, shelf: store.shelf, info: info)?.paint()
            #expect(image?.width == Int(scene.size.width * scene.scale) && image?.height == Int(scene.size.height * scene.scale))
        }
        var theme = AUVTheme()
        theme.art = art
        for texture in AUVTheme.Texture.allCases {
            theme.texture = texture
            for edge in AUVTheme.Edge.allCases { theme.edge = edge; for five in [0.0, 1, 34, 99, 100] { draw(scene(theme, five)) } }
            for frame in AUVTheme.Frame.allCases { theme.frame = frame; for icon in AUVTheme.Icon.allCases { theme.icon = icon; draw(scene(theme)) } }
            for font in AUVTheme.FigureFont.allCases { theme.figureFont = font; draw(scene(theme)) }
            for help in AUVTheme.Legibility.allCases { theme.legibility = help; theme.groundOpacity = help == .plain ? 0 : 100; draw(scene(theme)) }
            for cell in AUVTheme.Cell.allCases { theme.cell = cell; draw(scene(theme)) }
        }
        for size in [CGSize(width: 246, height: 72), CGSize(width: 300, height: 72), CGSize(width: 900, height: 88)] {
            var wide = scene(theme, size: size)
            wide.title = "Antigravity · A plan with a very long name"
            draw(wide)
        }
        for lead in [UsageGaugeReading.make(fiveHour: nil, sevenDay: UsageGaugeWindow(remainingPercent: 47), isOutdated: true, isEstimate: true),
                     .make(fiveHour: nil, sevenDay: nil, isUnlimited: true), .make(fiveHour: nil, sevenDay: nil),
                     .credits(text: "7,152", unit: "积分", isLow: true, refreshesAt: nil)] {
            var other = scene(theme)
            other.take(lead, nil)
            draw(other)
            other.kind = .capsule
            other.size = CGSize(width: 69, height: 30)
            draw(other)
        }
        #expect(AUVThemePainter(scene(theme, size: .zero), shelf: nil, info: nil) == nil)
    }

    @Test("A pixel theme has one density: every cell is one colour")
    func keepsOneGrid() throws {
        let (store, art) = try storeWithCharacter()
        var theme = AUVTheme()
        theme.art = art
        theme.texture = .pixel
        theme.edge = .pixel
        theme.icon = .none
        theme.showsReset = false
        theme.showsWeek = false
        for (cell, side) in [(AUVTheme.Cell.fine, 2), (.medium, 3), (.coarse, 4)] {
            theme.cell = cell
            var plain = scene(theme, 62, size: CGSize(width: 240, height: 60))
            // Small text stays sharp by intention, so there is none here.
            plain.unit = ""
            plain.value = "62"
            let image = try #require(AUVThemePainter(plain, shelf: store.shelf, info: store.info(art))?.paint())
            let p = try #require(AUVThemePixels(image.width, image.height, image))
            var uneven = 0
            for y in stride(from: 0, to: image.height - side, by: side) {
                for x in stride(from: 0, to: image.width - side, by: side) {
                    let first = p.at(x, y)
                    for dy in 0..<side { for dx in 0..<side where memcmp(first, p.at(x + dx, y + dy), 4) != 0 { uneven += 1 } }
                }
            }
            #expect(uneven == 0, "\(cell)")
        }
    }

    @Test("The figure reads on any colour a person picks")
    func staysReadable() throws {
        for color in ["#000000", "#ffffff", "#777777", "#ff0000", "#ffe000", "#1030ff"] {
            var theme = AUVTheme()
            theme.mainColor = color
            theme.groundColor = color
            theme.warns = false
            theme.icon = .none
            theme.figurePlace = .right
            let image = try #require(AUVThemePainter(scene(theme, 100), shelf: nil, info: nil)?.paint())
            let p = try #require(AUVThemePixels(image.width, image.height, image))
            var lights: [Double] = []
            // Where the figure stands.
            for y in 30..<64 { for x in 370..<450 {
                let c = p.at(x, y)
                lights.append(AUVThemeColor(Double(c[0]) / 255, Double(c[1]) / 255, Double(c[2]) / 255).luminance)
            } }
            #expect(AUVThemeColor.contrast(lights.min() ?? 1, lights.max() ?? 1) >= 4.5, "\(color)")
        }
    }

    @Test("A lost connection shows in every theme")
    func showsTrouble() throws {
        for icon in AUVTheme.Icon.allCases {
            var theme = AUVTheme()
            theme.icon = icon
            var well = scene(theme), lost = well
            well.trouble = .none
            lost.trouble = .failed
            // No logo files here, so only the ones that draw a dot can differ.
            guard icon == .none else { continue }
            let a = AUVThemePainter(well, shelf: nil, info: nil)?.paint()?.dataProvider?.data, b = AUVThemePainter(lost, shelf: nil, info: nil)?.paint()?.dataProvider?.data
            #expect(a != b)
        }
        #expect(AUVThemeScene.Trouble(statusColor: .red, isDark: false) == .failed && AUVThemeScene.Trouble(statusColor: .orange, isDark: false) == .waiting)
        #expect(AUVThemeScene.Trouble(statusColor: .secondary, isDark: false) == .off && AUVThemeScene.Trouble(statusColor: nil, isDark: false) == .none)
        #expect(AUVThemeScene.Trouble(statusColor: AgentConnectionIndicatorPalette.connected(isDark: true, increasedLightContrast: true), isDark: true) == .none)
    }

    @Test("Poses and colours change at the same readings")
    func posesFollowColours() {
        for percent in stride(from: 0.0, through: 100, by: 0.5) {
            let pose = AUVThemeScene.pick(reading(percent)).state
            switch UsageGaugeTier.forRemaining(percent) {
            case .low: #expect(pose == (percent < 0.5 ? 4 : 2))
            case .caution: #expect(pose == 1)
            // Full is everyday too: it cheers only when it has just come back.
            default: #expect(pose == 0)
            }
            #expect(AUVThemeScene.pick(reading(percent), cheers: true).state == 3)
        }
        #expect(AUVThemeScene.pick(.credits(text: "3", unit: "", isLow: true, refreshesAt: nil)).state == 2)
    }

    @Test("While dragged only a plain level flows, and still cards are drawn once")
    func flowsAndKeeps() throws {
        AUVThemePictures.forget()
        var theme = AUVTheme()
        #expect(AUVThemePictures.parts(scene(theme)) != nil && AUVThemePictures.parts(scene(theme, 100)) == nil)
        theme.texture = .pixel
        #expect(AUVThemePictures.parts(scene(theme)) == nil)
        theme.texture = .smooth
        theme.edge = .soft
        #expect(AUVThemePictures.parts(scene(theme)) == nil)
        let first = AUVThemePictures.whole(scene(theme)), second = AUVThemePictures.whole(scene(theme))
        #expect(first != nil && first === second)
        AUVThemePictures.forget()
    }

    @Test("Hand-drawn figures cover what a card can say")
    func hasPixelFigures() throws {
        for set in [AUVPixelFigures.ten, .seven] {
            for text in (0...100).map({ "\($0)%" }) + ["7,152", "1.2k", "3.4M", "∞", "—", "≈47%"] {
                let layout = try #require(set.layout(text), "\(text)")
                #expect(layout.places.count == text.count && layout.width > 0)
            }
            for digit in "0123456789" {
                let cells = set.cells(digit)
                #expect(cells.map(\.y).min() == 0 && cells.map(\.y).max() == set.rows - 1, "\(digit)")
            }
            #expect(set.layout("7万") == nil, "and give way to a typeface for the rest")
        }
        #expect(AUVPixelFigures.fitting(14) == nil && AUVPixelFigures.fitting(9)?.rows == 10 && AUVPixelFigures.fitting(7)?.rows == 7)
    }

    // MARK: The prompt

    @Test("Every choice gives a whole prompt in both languages")
    func writesPrompts() {
        for language in [AppLanguage.english, .simplifiedChinese] {
            for change in 0...5 {
                for style in AUVThemePrompt.Style.allCases {
                    for scene in ["", "a quiet harbour"] {
                        var ask = AUVThemePrompt()
                        ask.change = change
                        ask.style = style
                        ask.scene = scene
                        ask.wishes = "WISH"
                        let text = ask.text(language)
                        #expect(text.contains("\(change)/5") && text.contains("WISH") && text.contains("#FF00FF") && !text.contains("Optional"))
                        #expect(text.contains("a quiet harbour") == !scene.isEmpty)
                        #expect(text.contains("④") && text.count < 5_000)
                    }
                }
            }
        }
        var ask = AUVThemePrompt()
        ask.key = .green
        #expect(ask.text(.english).contains("#00FF00") && !ask.text(.english).contains("#FF00FF"))
        ask.rewritten = "mine"
        ask.change = 0
        #expect(ask.text(.english) == "mine")
    }

    @Test("The template is itself a sheet AUV can read")
    func readsTemplate() throws {
        for key in AUVThemePrompt.Key.allCases {
            for place in ["", "a harbour"] {
                var ask = AUVThemePrompt()
                ask.key = key
                ask.scene = place
                ask.moves = false
                guard case let .sheet(poses, _, _, banner, found) = try find(try #require(ask.template())) else {
                    Issue.record("\(key) \(place)")
                    continue
                }
                #expect(found == 4 && poses.compactMap { $0 }.count == 4 && (banner != nil) == !place.isEmpty)
            }
        }
    }

    // MARK: Colours that come with the picture

    /// The template with these colours where its white squares were.
    private func painted(_ colors: [String], _ ask: AUVThemePrompt = AUVThemePrompt()) throws -> CGImage {
        var ask = ask
        ask.moves = false
        let template = try #require(ask.template())
        let p = try #require(AUVThemePixels(1024, 1024, template))
        for (i, hex) in colors.enumerated() {
            p.context.setFillColor(try #require(AUVThemeColor(hex: hex)).cg())
            // Core Graphics counts from below.
            p.context.fill(CGRect(x: 272 + i * 133, y: 1024 - 916 - 82, width: 82, height: 82))
        }
        return try #require(p.image)
    }

    @Test("The row of squares under a sheet is read, and the four poses are still cut", arguments: ["", "a harbour"])
    func readsSquares(scene: String) throws {
        let colors = ["#d8c8ee", "#fbfaff", "#f3eefb", "#6a45a0"]
        for key in AUVThemePrompt.Key.allCases {
            var ask = AUVThemePrompt()
            ask.key = key
            ask.scene = scene
            // As a JPEG, which is how the pictures come.
            let data = try AUVThemeShelf.jpeg(try painted(colors, ask))
            let picture = try #require(AUVThemeShelf.decode(data, longest: 2048))
            let look = try #require(AUVThemeReader.look(picture))
            guard case let .sheet(poses, _, _, banner, found) = look.finding else { Issue.record("no sheet"); continue }
            #expect(found == 4 && poses.compactMap { $0 }.count == 4 && (banner != nil) == !scene.isEmpty)
            #expect(look.squares.count == 4)
            for (read, meant) in zip(look.squares, colors) {
                let a = try #require(AUVThemeColor(hex: read)), b = try #require(AUVThemeColor(hex: meant))
                #expect(abs(a.r - b.r) < 0.03 && abs(a.g - b.g) < 0.03 && abs(a.b - b.b) < 0.03, "\(read) for \(meant)")
            }
        }
        // Without the squares nothing is made up.
        let bare = try #require(AUVThemeReader.look(try sheet(.magenta)))
        #expect(bare.squares.isEmpty)
    }

    @Test("Whatever colours an AI paints, the page and the card can be read")
    func paintedColoursStayReadable() throws {
        let some = ["#ffffff", "#000000", "#ffe000", "#ff2010", "#808080", "#1b1030", "#d8c8ee", "#00c060"]
        for main in some { for card in some { for page in some { for mark in some {
            let scheme = try #require(AUVThemeScheme(squares: [main, card, page, mark]))
            var theme = AUVTheme()
            scheme.dress(&theme)
            for isDark in [false, true] {
                let palette = AUVThemePalette(theme: theme, isDark: isDark, hue: nil), shown = AUVThemePage(palette)
                #expect(!shown.isHardToRead && shown.isDark == isDark, "\(main) \(card) \(page) \(mark) \(isDark)")
                #expect(AUVThemeColor.contrast(palette.main.luminance, palette.ink.luminance) > 4.5, "\(main) \(isDark)")
            }
        } } } }
        #expect(AUVThemeScheme(squares: ["#ffffff", "#ffffff", "#ffffff"]) == nil)
        #expect(AUVThemeScheme(squares: ["#ffffff", "junk", "#ffffff", "#ffffff"]) == nil)
    }

    @Test("Painted colours are put on, but never over the ones a person chose")
    func dressesFromThePicture() async throws {
        let store = AUVThemeStore()
        store.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.agent = "codex"
        await editor.take(try AUVThemeShelf.png(try painted(["#d8c8ee", "#fbfaff", "#f3eefb", "#6a45a0"])))
        #expect(editor.note == .sheet && !editor.slot.theme.light.page.isEmpty)
        let choices = store.schemes(for: editor.slot.theme.art)
        #expect(choices.first?.source == .picture && choices.first?.isWorn(by: editor.slot.theme) == true)
        #expect(choices.contains(.automatic))

        // A better picture brings its own colours along.
        let first = editor.slot.theme.light
        await editor.take(try AUVThemeShelf.png(try painted(["#c8e6d0", "#fafffb", "#eefaf1", "#1f7a45"])))
        #expect(editor.slot.theme.light != first && !editor.slot.theme.light.main.isEmpty)

        editor.edit { $0.light.page = "#ffeedd" }
        let own = editor.slot.theme.light
        await editor.take(try AUVThemeShelf.png(try painted(["#d8c8ee", "#fbfaff", "#f3eefb", "#6a45a0"])))
        #expect(editor.slot.theme.light == own)
        #expect(store.schemes(for: editor.slot.theme.art).first?.source == .picture, "still there to choose")

        // They travel with the theme's file.
        let other = AUVThemeStore()
        other.open(try folder())
        try other.unpack(try store.package())
        let art = try #require(other.themes.agents["codex"]?.theme.art)
        #expect(other.info(art)?.squares?.count == 4)
    }

    @Test("A character's own colours are found, the most of it first, and always a grey")
    func findsTones() throws {
        func figure(_ parts: [(String, CGRect)]) throws -> CGImage {
            let p = try #require(AUVThemePixels(100, 100))
            for (hex, box) in parts {
                let color = try #require(AUVThemeColor(hex: hex))
                p.context.setFillColor(color.cg())
                p.context.fill(box)
            }
            return try #require(p.image)
        }
        let two = AUVThemeScheme.tones(of: try figure([("#3b82f6", CGRect(x: 0, y: 0, width: 100, height: 60)), ("#22a050", CGRect(x: 0, y: 60, width: 100, height: 40))]))
        #expect(two.map { AUVThemeScheme.name($0, false) } == ["Blue", "Green", "Grey"])
        let grey = AUVThemeScheme.tones(of: try figure([("#c0c0c0", CGRect(x: 0, y: 0, width: 100, height: 100))]))
        #expect(grey.map { AUVThemeScheme.name($0, true) } == ["灰"])
        #expect(AUVThemeScheme.tones(of: try figure([])).isEmpty)
    }

    // MARK: The page around the cards

    @Test("A page reads well in any colour a person picks, light or dark")
    func pageStaysReadable() {
        for isDark in [false, true] {
            for main in ["", "#ffe000", "#ff0000", "#00ff66", "#1030ff", "#777777", "#000000", "#ffffff"] {
                for ground in ["", "#ffd0e0", "#1b1030", "#808080", "#ffffff", "#000000", "#e02020"] {
                    var theme = AUVTheme()
                    theme.mainColor = main
                    theme.groundColor = ground
                    let page = AUVThemePage(AUVThemePalette(theme: theme, isDark: isDark, hue: nil))
                    // The system's own text: black or white, supporting text at half.
                    let ink = AUVThemeColor(page.isDark ? 1 : 0, page.isDark ? 1 : 0, page.isDark ? 1 : 0)
                    for back in [page.ground, page.panel] {
                        #expect(AUVThemeColor.contrast(ink.luminance, back.luminance) >= 12, "\(main) \(ground)")
                        #expect(AUVThemeColor.contrast(back.mixed(with: ink, 0.55).luminance, back.luminance) >= 3.4, "\(main) \(ground)")
                        #expect(AUVThemeColor.contrast(page.accent.luminance, back.luminance) >= 4.5, "\(main) \(ground) \(isDark)")
                    }
                    #expect(AUVThemeColor.contrast(page.button.luminance, 1) >= 4.5)
                    if ground == "#1b1030" || ground == "#000000" { #expect(page.isDark) }
                    if ground == "#ffd0e0" || ground == "#ffffff" { #expect(!page.isDark) }
                }
            }
        }
    }

    @Test("Each agent's page follows its own theme, shared places the one for all")
    func pagesFollowThemes() throws {
        let store = AUVThemeStore()
        store.open(try folder())
        #expect(store.page(for: "codex", isDark: false) == nil && store.page(for: nil, isDark: false) == nil)
        store.change {
            $0.agents["codex"] = .init(mode: .own, theme: { var t = AUVTheme(); t.shade = .dark; t.radius = 3; t.texture = .pixel; return t }())
        }
        let own = try #require(store.page(for: "codex.local", isDark: false))
        #expect(own.isDark && own.radius == 3 && own.cell == 1)
        #expect(store.page(for: "codex", isDark: false, keepsShade: true)?.isDark == false, "a mark on another agent's page fits that page")
        #expect(store.page(for: "claude", isDark: false) == nil && store.page(for: nil, isDark: false) == nil)
        store.change { $0.all.mode = .own; $0.agents["gemini"] = .init(mode: .plain) }
        #expect(store.page(for: "claude", isDark: false) != nil && store.page(for: nil, isDark: false) != nil)
        #expect(store.page(for: "gemini", isDark: false) == nil)
    }

    @Test("Panels keep inside their frame, in steps for pixels")
    func shapesPanels() {
        let box = CGRect(x: 5, y: 7, width: 120, height: 40)
        for radius in [0.0, 3, 14, 18, 60] {
            for cell in [0.0, 1, 1.5, 2] {
                for inset in [0.0, 0.5] {
                    let path = AUVThemePanelShape(radius: radius, cell: cell).inset(by: inset).path(in: box), bounds = path.boundingRect
                    #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(bounds) && bounds.width > 116 && bounds.height > 36, "\(radius) \(cell)")
                    #expect(path.contains(CGPoint(x: box.midX, y: box.midY)))
                    #expect(radius < 14 || !path.contains(CGPoint(x: box.minX + 0.6, y: box.minY + 0.6)))
                }
            }
        }
    }

    @Test("A JPEG dropped anywhere on the editor is taken, also by an agent that has no theme yet", arguments: [nil, "codex", "claude-code"] as [String?])
    func takesADrop(agent: String?) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("auv-drop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AUVThemeStore()
        store.open(folder)
        let editor = AUVThemeEditor(store: store)
        editor.agent = agent
        editor.tab = .layout
        let drawn = try #require(AUVThemePixels(300, 300))
        drawn.context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
        drawn.context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        drawn.context.setFillColor(CGColor(gray: 0.3, alpha: 1))
        drawn.context.fill(CGRect(x: 110, y: 40, width: 80, height: 220))
        let file = folder.appendingPathComponent("Pasted 2026-12-28 at 4.16.02 PM.jpeg")
        let image = try #require(drawn.image)
        let jpeg = try #require(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try jpeg.write(to: file)
        await editor.take(AUVDraggedPicture(board([file as NSURL])))
        // From head to foot, it is the whole figure; its upper half goes on the cards.
        let info = try #require(store.info(editor.slot.theme.art))
        #expect(info.body() == 0 && info.has(0) && editor.slot.mode == .own && editor.note != .notAPicture)
        #expect(editor.tab == .make, "where the answer is written")
        #expect(editor.slot.theme.characterCrop < 60, "a tall figure shows its face, not its feet")

        let words = AUVDraggedPicture(board(["words" as NSString]))
        #expect(!words.isPromising)
        await editor.take(words)
        #expect(editor.note == .notAPicture, "and never in silence")
    }

    private func board(_ objects: [any NSPasteboardWriting]) -> NSPasteboard {
        let board = NSPasteboard(name: .init("auv-test-\(UUID().uuidString)"))
        board.clearContents()
        board.writeObjects(objects)
        return board
    }

    @Test("What an AI's app or web page hands over is found: the picture itself, a picture in a page, or only a link")
    func readsOtherApps() async throws {
        let drawn = try #require(AUVThemePixels(40, 40))
        drawn.context.setFillColor(CGColor(srgbRed: 0.6, green: 0.3, blue: 0.8, alpha: 1))
        drawn.context.fill(CGRect(x: 10, y: 0, width: 20, height: 40))
        let image = try #require(drawn.image)
        let png = try AUVThemeShelf.png(image), jpeg = try AUVThemeShelf.jpeg(image)

        let both = NSPasteboardItem()
        both.setData(jpeg, forType: .init("public.jpeg"))
        both.setData(png, forType: .png)
        let first = try await AUVDraggedPicture(board([both])).read()
        #expect(first == [.data(png)], "PNG keeps the clear ground")

        let page = NSPasteboardItem()
        page.setString("<img alt=\"x\" src=\"data:image/png;base64,\(png.base64EncodedString())\">", forType: .html)
        let second = try await AUVDraggedPicture(board([page])).read()
        #expect(second == [.data(png)])

        let link = NSPasteboardItem()
        link.setString("https://example.com/a.png", forType: .URL)
        let third = AUVDraggedPicture(board([link]))
        #expect(third.isPromising)
        await #expect(throws: AUVDraggedPicture.Failure.onlyALink) { _ = try await third.read() }
    }

    @Test("A PNG with a clear ground is cut along its own alpha: violet hair stays whole")
    func keepsVioletOnClear() throws {
        let sheet = try #require(AUVThemePixels(800, 800))
        sheet.context.setFillColor(CGColor(srgbRed: 0.75, green: 0.2, blue: 0.85, alpha: 1))
        for (x, y) in [(120, 100), (520, 100), (120, 500), (520, 500)] { sheet.context.fill(CGRect(x: x, y: y, width: 160, height: 220)) }
        let whole = try #require(sheet.image)
        let picture = try #require(AUVThemeShelf.decode(try AUVThemeShelf.png(whole), longest: 2048))
        let look = try #require(AUVThemeReader.look(picture))
        guard case let .sheet(poses, _, _, _, found) = look.finding else { Issue.record("no sheet"); return }
        #expect(found == 4)
        for pose in poses {
            let pose = try #require(pose)
            let p = try #require(AUVThemePixels(pose.width, pose.height, pose))
            let middle = p.at(p.width / 2, p.height / 2)
            #expect(middle[3] == 255 && abs(Int(middle[0]) - 191) < 4 && abs(Int(middle[2]) - 217) < 4)
        }
    }

    // MARK: Kept themes

    @Test("A theme is saved whole, put on again in one go, and what was worn before is not lost")
    func keepsThemes() throws {
        let store = AUVThemeStore()
        let place = try folder()
        store.open(place)
        let editor = AUVThemeEditor(store: store)
        editor.agent = "codex"
        editor.edit { $0.edge = .wave }
        editor.agent = "claude-code"
        editor.edit { $0.edge = .saw }
        #expect(editor.worn == nil && store.themes.isChanged)
        editor.save()
        #expect(editor.asksForName, "the first time it wants a name")
        editor.save(as: "  Waves \n", author: "Kim")
        let waves = try #require(editor.worn)
        #expect(waves.name == "Waves" && waves.author == "Kim" && !store.themes.isChanged)

        // Changed, then saved over without another question.
        editor.asksForName = false
        editor.edit { $0.radius = 4 }
        #expect(store.themes.isChanged)
        store.undo()
        #expect(!store.themes.isChanged, "back to what was saved")
        editor.edit { $0.radius = 6 }
        editor.save()
        #expect(!editor.asksForName && store.kept.count == 1 && !store.themes.isChanged)

        editor.save(as: "Second", author: "")
        editor.edit { $0.edge = .cloud }
        let changed = store.themes
        editor.apply(waves)
        #expect(store.themes.agents["claude-code"]?.theme.edge == .saw && store.themes.agents["claude-code"]?.theme.radius == 6)
        #expect(store.themes.agents["codex"]?.theme.edge == .wave && editor.worn?.id == waves.id && !store.themes.isChanged)
        let before = try #require(store.kept.last)
        #expect(before.isPrevious && store.kept.count == 3)
        store.undo()
        #expect(store.themes.agents == changed.agents && store.themes.isChanged)
        store.redo()
        editor.apply(before)
        #expect(store.themes.agents["claude-code"]?.theme.edge == .cloud)

        // For one agent only, the others stay.
        editor.apply(waves, to: "gemini")
        #expect(store.themes.agents["gemini"]?.theme.edge == .saw || store.themes.agents["gemini"]?.theme.edge == .wave)
        #expect(store.themes.agents["claude-code"]?.theme.edge == .cloud)

        editor.rename(waves, to: "Sea")
        store.flush()
        let again = AUVThemeStore()
        again.open(place)
        #expect(Set(again.kept.map(\.name)) == ["Sea", "Second", ""])
        #expect(again.themes == store.themes)
    }

    @Test("Saved somewhere, a theme's file is known, kept up, found again after a move, and given up once it is gone")
    func knowsWhereAThemeIs() throws {
        let store = AUVThemeStore(), home = try folder(), desk = try folder()
        store.open(home)
        let editor = AUVThemeEditor(store: store)
        editor.agent = "codex"
        editor.edit { $0.edge = .wave }
        let first = desk.appendingPathComponent("Waves.auvtheme")
        editor.save(to: first, author: "Kim")
        let waves = try #require(editor.worn)
        #expect(waves.name == "Waves" && waves.author == "Kim" && store.places[waves.id]?.lastPathComponent == "Waves.auvtheme" && editor.note == nil)
        #expect(try Data(contentsOf: first) == store.library?.data(waves.id))
        #expect(!String(decoding: try Data(contentsOf: first), as: UTF8.self).contains(desk.lastPathComponent), "nobody else sees the path")

        // Save goes to both; the same name elsewhere is the same theme.
        editor.edit { $0.radius = 6 }
        editor.save()
        #expect(try Data(contentsOf: first) == store.library?.data(waves.id) && store.kept.count == 1)
        let inner = desk.appendingPathComponent("inner", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        editor.save(to: inner.appendingPathComponent("Waves.auvtheme"), author: "Kim")
        #expect(store.kept.count == 1 && store.places[waves.id]?.deletingLastPathComponent().lastPathComponent == "inner")

        // Another name is another theme, and the first stays as it is.
        editor.save(to: desk.appendingPathComponent("Sea.auvtheme"), author: "")
        #expect(store.kept.count == 2 && editor.worn?.name == "Sea" && store.places.count == 2)

        // Moved in the Finder, and after AUV was opened again.
        let sea = try #require(editor.worn), moved = inner.appendingPathComponent("Ocean.auvtheme")
        try FileManager.default.moveItem(at: desk.appendingPathComponent("Sea.auvtheme"), to: moved)
        store.flush()
        let again = AUVThemeStore()
        again.open(home)
        #expect(again.places[sea.id]?.lastPathComponent == "Ocean.auvtheme")

        // Gone: saving goes on, and no file comes back by itself.
        try FileManager.default.removeItem(at: moved)
        store.readPlaces()
        #expect(store.places[sea.id] == nil)
        editor.edit { $0.radius = 9 }
        editor.save()
        #expect(!store.themes.isChanged && editor.note == nil && !FileManager.default.fileExists(atPath: moved.path))

        // A place that cannot be written says so; the theme is kept.
        editor.save(to: desk.appendingPathComponent("no such folder/Lost.auvtheme"), author: "")
        #expect(editor.note == .fileNotSaved && editor.worn?.name == "Lost" && store.places[editor.worn?.id ?? ""] == nil)
    }

    @Test("A friend's file goes into the library and on, keeps its maker, brings no prompt, and is not kept twice")
    func takesAFriendsTheme() async throws {
        let friend = AUVThemeStore()
        friend.open(try folder())
        let theirs = AUVThemeEditor(store: friend)
        theirs.agent = "codex"
        await theirs.take(try AUVThemeShelf.png(try painted(["#d8c8ee", "#fbfaff", "#f3eefb", "#6a45a0"])))
        friend.changePrompt { $0.wishes = "something private" }
        theirs.save(as: "Dragon", author: "Kai")
        let dragon = try #require(theirs.worn)
        let file = try #require(friend.library?.data(dragon.id))
        #expect(!String(decoding: file, as: UTF8.self).contains("something private"))

        let mine = AUVThemeStore()
        let place = try folder()
        mine.open(place)
        mine.changePrompt { $0.wishes = "mine" }
        var turnedOn = 0, shown = 0
        mine.chooseOwn = { turnedOn += 1 }
        mine.showEditor = { shown += 1 }
        let sent = place.appendingPathComponent("from a chat.auvtheme")
        try file.write(to: sent)
        #expect(mine.open(files: [sent]))
        #expect(mine.open(files: [sent]))
        #expect(mine.kept.count == 1 && mine.kept[0].name == "Dragon" && mine.kept[0].author == "Kai")
        #expect(turnedOn == 2 && shown == 2 && mine.wanted == .library)
        let worn = try #require(mine.themes.agents["codex"])
        #expect(mine.info(worn.theme.art)?.poses == [true, true, true, true])
        #expect(mine.themes.prompt.wishes == "mine")

        try Data("nothing".utf8).write(to: sent)
        let before = mine.themes
        #expect(!mine.open(files: [sent]) && mine.themes == before && mine.kept.count == 1)
    }

    @Test("Names from a file cannot leave the library's folder")
    func staysInItsFolder() throws {
        let library = AUVThemeLibrary(root: try folder())
        for id in ["..", "../../x", "", "a/b", "Previous"] {
            #expect(throws: (any Error).self) { try library.write(AUVSavedTheme(id: id), Data(), preview: nil) }
            #expect(library.data(id) == nil)
        }
        #expect(!AUVThemeEditor.fileName(AUVSavedTheme(name: "../a:b")).contains("/"))
    }

    // MARK: Notches

    @Test("Ten notches to drag between, and the arrow keys for the rest")
    func notches() {
        #expect(AUVNotchedSlider.snapped(47, 0...100) == 50 && AUVNotchedSlider.snapped(3, 0...100) == 0 && AUVNotchedSlider.snapped(100, 0...100) == 100)
        #expect(AUVNotchedSlider.notches(60...142) == 60...140 && AUVNotchedSlider.step(0...18) == 2)
        for (_, range) in AUVTheme.ranges {
            let notches = AUVNotchedSlider.notches(range), count = (notches.upperBound - notches.lowerBound) / AUVNotchedSlider.step(range)
            #expect((7...10).contains(count))
        }
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        let keys = AUVArrowKeys()
        var value = 50.0
        #expect(!keys.take(key(124)))
        keys.hold("a") { value += $0 }
        #expect(keys.take(key(124)) && value == 51)
        #expect(keys.take(key(123)) && keys.take(key(123)) && value == 49)
        #expect(!keys.take(key(124, .command)) && !keys.take(key(36)) && value == 49)
        keys.release("another")
        #expect(keys.held == "a")
        keys.release("a")
        #expect(!keys.take(key(124)) && value == 49)
    }

    @Test("Of a character drawn from several sides, the first is taken; people in a photo stay together")
    func takesTheFrontView() throws {
        func page(_ boxes: [CGRect], ground: Bool) throws -> AUVThemePixels {
            let p = try #require(AUVThemePixels(300, 200))
            if ground {
                p.context.setFillColor(CGColor(gray: 1, alpha: 1))
                p.context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            }
            p.context.setFillColor(CGColor(gray: 0.4, alpha: 1))
            boxes.forEach { p.context.fill($0) }
            return p
        }
        let three = [10, 110, 210].map { CGRect(x: $0, y: 10, width: 70, height: 180) }
        let all = CGRect(x: 10, y: 10, width: 270, height: 180)
        #expect(AUVThemeReader.sideBySide(try page(three, ground: false), all) == [10..<80, 110..<180, 210..<280])
        // A small thing next to a figure is no second figure.
        let toy = [three[0], CGRect(x: 110, y: 10, width: 60, height: 40)]
        #expect(AUVThemeReader.sideBySide(try page(toy, ground: false), CGRect(x: 10, y: 10, width: 160, height: 180)).isEmpty)
        let sheet = try #require(try page(three, ground: true).image)
        #expect(AUVThemeReader.hasFlatGround(sheet))
        let busy = try #require(try page([CGRect(x: 0, y: 0, width: 120, height: 200)], ground: true).image)
        #expect(!AUVThemeReader.hasFlatGround(busy))
    }

    @Test("One lying down is not cut off at the eyes; one standing starts at its head")
    func showsLowPoses() throws {
        func pose(top: Int) throws -> CGImage {
            let pixels = try #require(AUVThemePixels(100, 200))
            // Core Graphics counts from below.
            pixels.context.setFillColor(CGColor(gray: 0.4, alpha: 1))
            pixels.context.fill(CGRect(x: 20, y: 0, width: 60, height: 200 - top))
            return try #require(pixels.image)
        }
        let standing = try pose(top: 0), low = try pose(top: 60)
        #expect(AUVThemePainter.start(standing, 144) == 0)
        #expect((45...52).contains(AUVThemePainter.start(low, 144)), "\(AUVThemePainter.start(low, 144))")
        #expect(AUVThemePainter.start(low, 190) == 10 && AUVThemePainter.start(low, 200) == 0, "never past its lower end")
    }

    @Test("Small icons are the face or the person's picture, else the logo")
    func drawsIcons() throws {
        let shared = AUVThemeStore.shared
        shared.open(try folder())
        guard case let .sheet(poses, _, _, _, _) = try find(try sheet(.magenta)) else { return }
        var theme = AUVTheme()
        theme.art = try shared.keep(AUVThemeArt(poses: poses))
        #expect(AUVThemePictures.icon(theme, side: 36) == nil)
        theme.avatar = .own
        #expect(AUVThemePictures.icon(theme, side: 36) == nil, "no picture of their own yet")
        theme.avatar = .face
        let face = try #require(AUVThemePictures.icon(theme, side: 36))
        #expect(face.width == 36 && face === AUVThemePictures.icon(theme, side: 36))
        AUVThemePictures.forget()
    }

    @Test("An avatar is set apart from the card's icon, with a picture of its own")
    func setsAvatar() throws {
        let store = AUVThemeStore()
        store.open(try folder())
        guard case let .sheet(poses, _, _, _, _) = try find(try sheet(.magenta)) else { return }
        let mark = try #require(poses[0]), id = try store.keep(AUVThemeArt(poses: poses, avatar: mark))
        #expect(store.info(id)?.hasAvatar == true && store.info(id)?.hasMark == false && store.art(id).avatar != nil)
        // Files from before: the icon stood for both.
        let old = try JSONDecoder().decode(AUVTheme.self, from: Data(#"{"icon":"face"}"#.utf8))
        #expect(old.avatar == .face && old.icon == .face)
        #expect(try JSONDecoder().decode(AUVThemeShelf.Info.self, from: Data(#"{"poses":[true,false,false,false],"hasPhoto":false,"hasMark":true}"#.utf8)).hasAvatar == nil)
    }

    // MARK: A look of one's own

    @Test("Light and dark keep colours of their own; an older theme's one colour goes to both")
    func keepsTwoSets() throws {
        let old = try JSONDecoder().decode(AUVTheme.self, from: Data(##"{"mainColor":"#aabbcc","groundColor":"nope"}"##.utf8))
        #expect(old.light.main == "#aabbcc" && old.dark.main == "#aabbcc" && old.light.ground.isEmpty)
        var theme = AUVTheme()
        theme.light.page = "#fff1d6"
        theme.dark.text = "#ffe9c9"
        theme.dark.accent = "red"
        theme.tidy()
        #expect(theme.dark.accent.isEmpty)
        let again = try JSONDecoder().decode(AUVTheme.self, from: JSONEncoder().encode(theme))
        #expect(again == theme && again.dark.page.isEmpty && again.light.text.isEmpty)
        let light = AUVThemePage(AUVThemePalette(theme: theme, isDark: false, hue: nil)), dark = AUVThemePage(AUVThemePalette(theme: theme, isDark: true, hue: nil))
        #expect(light.ground.hex == "#fff1d6" && light.text == nil && dark.text?.hex == "#ffe9c9" && dark.isDark && !light.isDark)
    }

    @Test("The editor says when a background stops light and dark from switching, and when words get lost")
    func warns() throws {
        let store = AUVThemeStore()
        store.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.setMode(.own)
        #expect(editor.stuck == nil && !editor.page(isDark: false).isHardToRead && !editor.page(isDark: true).isHardToRead)
        editor.edit { $0.light.page = "#201040" }
        #expect(editor.stuck == .tooDeep && editor.page(isDark: false).isDark)
        editor.edit { $0.shade = .dark }
        #expect(editor.stuck == nil && editor.editsDark, "nothing to switch any more")
        editor.edit { $0.shade = .system; $0.light.page = ""; $0.dark.page = "#ffffff" }
        #expect(editor.stuck == .tooPale)
        editor.edit { $0.dark.page = "#202020"; $0.dark.text = "#303030" }
        #expect(editor.stuck == nil && editor.page(isDark: true).isHardToRead)
        // White words on a filled button stay readable whatever was chosen.
        editor.edit { $0.light.accent = "#ffee88" }
        #expect(AUVThemeColor.contrast(editor.page(isDark: false).button.luminance, 1) >= 4.4)
    }

    @Test("“Me” stands beside the three looks: themes wait while another look is on")
    func isALookOfItsOwn() throws {
        let store = AUVThemeStore()
        store.open(try folder())
        store.wear(false)
        #expect(!store.hasOwn && store.theme(for: "codex") == nil)
        store.wear(true)
        #expect(store.hasOwn && store.theme(for: "codex") != nil && store.page(for: nil, isDark: false) != nil)
        store.change { $0.all.mode = .plain; $0.agents["codex"] = .init(mode: .own) }
        store.wear(false)
        #expect(store.theme(for: "codex") == nil && store.page(for: "codex", isDark: false) == nil && store.themes.agents["codex"]?.mode == .own)
        store.wear(true)
        #expect(store.theme(for: "codex") != nil && store.themes.all.mode == .plain, "what was set up is left as it was")
    }

    @Test("Choosing “Me” leaves the look alone; choosing a look ends “Me”")
    func choosesMe() {
        let preferences = ApplicationPreferences.inMemory()
        let model = GlobalSettingsViewModel(preferences: preferences, store: .preview(language: .english))
        let second = GlobalSettingsViewModel(preferences: preferences, store: .preview(language: .english))
        model.setLook(.brutalist)
        model.setOwnLook()
        #expect(model.ownLook && second.ownLook && preferences.value(for: UMAApplicationPreferenceKeys.ownLook))
        #expect(preferences.value(for: UMAApplicationPreferenceKeys.look) == "brutalist")
        second.setLook(.brutalist)
        #expect(!model.ownLook && model.look == .brutalist && !preferences.value(for: UMAApplicationPreferenceKeys.ownLook))
    }

    // MARK: The editor

    @Test("Every tab lays out in the narrowest editor window, in both languages")
    func laysOut() throws {
        let (store, art) = try storeWithCharacter()
        store.change { $0.all = .init(mode: .own, theme: { var t = AUVTheme(); t.art = art; t.icon = .own; t.texture = .pixel; return t }()) }
        store.changePrompt { $0.style = .own }
        for language in [AppLanguage.english, .simplifiedChinese] {
            for tab in AUVThemeEditor.Tab.allCases {
                let editor = AUVThemeEditor(store: store)
                editor.tab = tab
                editor.showsDark = tab == .colour
                let host = NSHostingView(rootView: HStack(spacing: 0) {
                    AUVThemeBoard(editor: editor, language: language)
                    AUVThemePane(editor: editor, language: language).frame(width: 436)
                })
                host.frame = NSRect(x: 0, y: 0, width: 880, height: 1400)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                func check(_ view: NSView) {
                    if view is NSControl {
                        let place = view.convert(view.bounds, to: host)
                        #expect(place.minX >= -1 && place.maxX <= 881, "\(language) \(tab): \(type(of: view)) \(place)")
                    }
                    view.subviews.forEach(check)
                }
                check(host)
            }
        }
    }
}
