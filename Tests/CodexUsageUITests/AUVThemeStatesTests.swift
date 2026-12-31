import AppKit
import Testing
@testable import CodexUsageUI

/// A picture for each state, one state changed alone, and small files.
extension AUVThemeTests {
@Suite("Theme states", .serialized)
@MainActor
struct States {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("auv-states-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let orange = CGColor(srgbRed: 0.9, green: 0.43, blue: 0.2, alpha: 1), blue = CGColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1)

    /// A body as tall as asked, a round head and an arm that moves.
    private func figure(_ p: AUVThemePixels, _ x: Double, _ y: Double, tall: Double, arm: Double, _ color: CGColor) {
        let c = p.context
        c.setFillColor(color)
        c.fill(CGRect(x: x + 60, y: y, width: 130, height: tall - 100))
        c.fillEllipse(in: CGRect(x: x + 50, y: y + tall - 150, width: 150, height: 150))
        c.setFillColor(CGColor(srgbRed: 0.35, green: 0.2, blue: 0.15, alpha: 1))
        c.fill(CGRect(x: x + 180, y: y + 40 + arm, width: 70, height: 26))
    }

    /// Four moments of one state on green. `odd` is another pose altogether.
    private func state(tall: Double, color: CGColor = orange, side: Double = 560, odd: Int? = nil) throws -> Data {
        let p = try #require(AUVThemePixels(Int(side), Int(side))), scale = side / 1024
        p.context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        p.context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        p.context.scaleBy(x: scale, y: scale)
        for i in 0..<4 {
            figure(p, Double(i % 2) * 512 + 100, Double(1 - i / 2) * 512 + 20, tall: i == odd ? tall * 0.45 : tall, arm: Double(i) * 9, color)
        }
        return try AUVThemeShelf.png(try #require(p.image))
    }

    /// The whole sheet: sixteen moments, small versions and `share` high squares.
    private func sheet(squares share: Double, color: CGColor = orange) throws -> Data {
        let p = try #require(AUVThemePixels(1024, 1024)), c = p.context
        c.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        for row in 0..<5 {
            for column in 0..<4 {
                c.saveGState()
                c.translateBy(x: Double(column) * 252 + 60, y: row < 4 ? 1024 - Double(row + 1) * 198 + 6 : 130)
                let scale = row < 4 ? 0.42 : 0.2
                c.scaleBy(x: scale, y: scale)
                figure(p, 0, 0, tall: 420, arm: Double(column) * 9, color)
                c.restoreGState()
            }
        }
        for i in 0..<4 {
            c.setFillColor(CGColor(srgbRed: 0.6 + Double(i) * 0.1, green: 0.8, blue: 0.9, alpha: 1))
            c.fill(CGRect(x: 302 + Double(i) * 120, y: 20, width: 1024 * share, height: 1024 * share))
        }
        return try AUVThemeShelf.png(try #require(p.image))
    }

    private func files(_ pictures: [(String, Data)]) throws -> [AUVDraggedPicture.Piece] {
        let place = try folder()
        return try pictures.map { name, data in
            let url = place.appendingPathComponent(name + ".png")
            try data.write(to: url)
            return .file(url)
        }
    }

    private func editor() throws -> AUVThemeEditor {
        let store = AUVThemeStore()
        store.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.agent = "codex"
        return editor
    }

    private func height(_ art: AUVThemeArt, _ pose: Int) throws -> Double { Double(AUVThemeReader.figureHeight(try #require(art.poses[pose]))) }

    @Test("Names say which state a picture is; without numbers their order does")
    func order() {
        #expect(AUVThemeReader.order(["状态3", "状态1", "状态2", "状态4"]) == [2, 0, 1, 3])
        #expect(AUVThemeReader.order(["b", "a"]) == [1, 0])
        #expect(AUVThemeReader.order(["Image 10_12 (2)", "Image 10_11 (2)"]) == [1, 0], "the same number twice says nothing")
        #expect(AUVThemeReader.order(["shot 41", "shot 9"]) == [1, 0])
    }

    @Test("Four pictures put in together become the four states, each moving, in their true sizes")
    func four() async throws {
        let editor = try editor()
        // Two of them twice as fine as the others.
        await editor.take(try files([("4", try state(tall: 460)), ("2", try state(tall: 380, side: 840)), ("3", try state(tall: 250, side: 840)), ("1", try state(tall: 420))]))
        #expect(editor.note == .states(4) && !editor.keptRest)
        let theme = editor.slot.theme, art = editor.store.art(theme.art)
        #expect(art.strips.map { $0?.count } == [4, 4, 4, 4] && theme.characterCrop == 100 && theme.frame == .none)
        let tallest = try height(art, 3)
        for (pose, tall) in [(0, 420.0), (1, 380), (2, 250)] { #expect(abs(try height(art, pose) / tallest - tall / 460) < 0.03, "state \(pose)") }
        #expect(Set(art.poses.map { $0?.height }).count == 1, "all stand on one line")
    }

    @Test("A moment in another pose is left out; a picture that is none changes nothing")
    func oddOnes() async throws {
        let picture = try #require(AUVThemeShelf.decode(try state(tall: 420, odd: 1), longest: 4096))
        #expect(AUVThemeReader.state(picture)?.frames.count == 3)
        let editor = try editor(), before = editor.store.themes
        await editor.take(try files([("1", try state(tall: 420)), ("2", Data("no".utf8))]))
        #expect(editor.note == .notStates && editor.store.themes == before)
        await editor.take(try files([("1", try state(tall: 420)), ("2", try sheet(squares: 0.06))]))
        #expect(editor.note == .notStates && editor.store.themes == before, "a whole sheet is no single state")
    }

    @Test("The same character keeps its small versions and colours, another one does not")
    func keepsTheRest() async throws {
        let editor = try editor()
        await editor.take(try sheet(squares: 0.03))
        let first = editor.store.art(editor.slot.theme.art), colours = editor.slot.theme.light
        #expect(editor.note == .movingSheet && first.minis.count == 4 && first.squares.count == 4, "squares this small are read too")
        #expect(!colours.main.isEmpty)
        await editor.take(try files((1...4).map { ("\($0)", try state(tall: 420)) }))
        let second = editor.store.art(editor.slot.theme.art)
        #expect(editor.keptRest && second.minis.count == 4 && second.squares == first.squares && editor.slot.theme.light == colours)
        await editor.take(try files((1...4).map { ("\($0)", try state(tall: 420, color: Self.blue)) }))
        let third = editor.store.art(editor.slot.theme.art)
        #expect(!editor.keptRest && third.minis.isEmpty && third.squares.isEmpty && editor.slot.theme.light.main.isEmpty)
    }

    @Test("With a state chosen only that one is replaced and changed")
    func one() async throws {
        let editor = try editor()
        await editor.take(try files((1...4).map { ("\($0)", try state(tall: 420)) }))
        let before = editor.store.art(editor.slot.theme.art)
        editor.choose(2)
        #expect(editor.five == 12)
        editor.set(\.characterSize, \.sizes, "Size", to: 100)
        editor.set(\.characterCrop, \.crops, "Crop", to: 60)
        #expect(editor.slot.theme.size(2) == 100 && editor.slot.theme.size(0) == 135 && editor.slot.theme.crop(2) == 60 && editor.slot.theme.crop(0) == 100)
        await editor.take(try files([("anything", try state(tall: 300, color: Self.blue, side: 840))]))
        let theme = editor.slot.theme, after = editor.store.art(theme.art)
        #expect(editor.note == .state(2) && theme.size(2) == 135 && !theme.isTuned(2))
        #expect(abs(try height(after, 2) - height(before, 2)) <= 3, "as tall as the one it replaces")
        #expect(!AUVThemeReader.isSame(after.poses[2]!, before.poses[2]!) && AUVThemeReader.isSame(after.poses[0]!, before.poses[0]!))
        #expect(after.strips.compactMap { $0 }.count == 4)
        // All four together still move the one apart.
        editor.set(\.characterSize, \.sizes, "Size", to: 125)
        editor.choose(nil)
        editor.set(\.characterSize, \.sizes, "Size", to: 105)
        #expect(editor.slot.theme.size(2) == 95 && editor.slot.theme.size(1) == 105)
        editor.choose(1)
        editor.agent = "gemini"
        #expect(editor.state == nil)
    }

    @Test("A state moved to a side moves on the card, and never over the words")
    func shifts() async throws {
        let editor = try editor()
        await editor.take(try files((1...4).map { ("\($0)", try state(tall: 420)) }))
        func box(_ shift: Double) throws -> CGRect {
            var theme = editor.slot.theme
            theme.shifts[0] = shift
            theme.tidy()
            var scene = AUVThemeScene(theme: theme, size: CGSize(width: 300, height: 72))
            scene.providerID = "codex"
            scene.reset = "14:20"
            scene.week = "71%"
            scene.take(.make(fiveHour: .init(remainingPercent: 60), sevenDay: .init(remainingPercent: 71)), nil)
            let painter = try #require(AUVThemePainter(scene, shelf: editor.store.shelf, info: editor.store.info(theme.art)))
            _ = painter.paintParts(apart: true, flat: true)
            return try #require(painter.figure).box
        }
        let middle = try box(0), left = try box(-30), right = try box(30)
        #expect(abs((middle.minX - left.minX) / middle.width - 0.3) < 0.03 && right.minX > middle.minX)
        #expect(try box(-400).minX == box(-40).minX && left.minX > 50)

        let old = try JSONDecoder().decode(AUVTheme.self, from: Data(#"{"characterSize":120,"sizes":[1,2],"shifts":[0,900,0,0]}"#.utf8))
        #expect(old.size(1) == 120 && old.shifts == [0, 40] + AUVTheme.even(0.0).dropFirst(2), "from before there were any, or broken")
    }

    @Test("Large pictures are kept small, and saving and opening again and again does not change them")
    func small() async throws {
        let editor = try editor()
        await editor.take(try files((1...4).map { ("\($0)", try state(tall: 420)) }))
        let store = editor.store, art = editor.slot.theme.art, kept = try #require(store.shelf?.data(art, .strip(0)))
        #expect(AUVThemeShelf.type(kept) == .heic)
        let image = try #require(store.shelf?.image(art, .strip(0))), p = try #require(AUVThemePixels(image.width, image.height, image))
        #expect(p.at(1, 1)[3] == 0, "its ground is still clear")
        for _ in 0..<2 { try store.unpack(try store.package()) }
        let last = editor.slot.theme.art
        #expect(last != art && store.shelf?.data(last, .strip(0)) == kept)

        // From before: PNG on the shelf, small in the file.
        let old = try #require(store.shelf).save(files: [.pose(0): try AUVThemeShelf.png(try #require(image.part(0, 0, image.width / 4, image.height)))], hue: nil)
        editor.edit { $0.art = old }
        let file = try AUVThemeStore.opened(try store.package())
        #expect(AUVThemeShelf.type(try #require(file.pictures[old]?["pose0.png"])) == .heic)
    }
}
}
