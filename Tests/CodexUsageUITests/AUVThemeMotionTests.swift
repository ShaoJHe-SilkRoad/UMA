import AppKit
import IOSurface
import Testing
@testable import CodexUsageUI

/// Characters that move: from the picture an AI paints, or from a GIF, to
/// what the system plays.
/// Inside the other suite, since both use the shared store in turns.
extension AUVThemeTests {
@Suite("Theme motion", .serialized)
@MainActor
struct Motion {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("auv-motion-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// An orange figure with a dark line round it and an arm that rises.
    private func figure(_ p: AUVThemePixels, x: Double, y: Double, arm: Double, scale: Double = 1) {
        let c = p.context
        c.setFillColor(CGColor(srgbRed: 0.9, green: 0.43, blue: 0.2, alpha: 1))
        c.fillEllipse(in: CGRect(x: x, y: y + 50 * scale, width: 70 * scale, height: 70 * scale))
        c.fill(CGRect(x: x + 10 * scale, y: y, width: 50 * scale, height: 60 * scale))
        c.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.3, alpha: 1))
        c.fill(CGRect(x: x + 60 * scale, y: y + (10 + arm) * scale, width: 22 * scale, height: 10 * scale))
    }

    /// As an AI paints it: nothing stands quite where it should.
    private func sheet(key: CGColor = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)) throws -> CGImage {
        let p = try #require(AUVThemePixels(1024, 1024))
        p.context.setFillColor(key)
        p.context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        let drift = [(0.0, 0.0), (9, 4), (-7, 2), (5, 6)]
        for row in 0..<4 {
            for column in 0..<4 {
                figure(p, x: 80 + Double(column) * 252 + drift[column].0, y: 1024 - Double(row + 1) * 198 + 14 + drift[column].1, arm: Double(column) * 8, scale: row == 2 ? 0.8 : 1.2)
            }
            figure(p, x: 100 + Double(row) * 252, y: 1024 - 892, arm: 5, scale: 0.65)
        }
        for i in 0..<4 {
            p.context.setFillColor(CGColor(srgbRed: 0.8, green: 0.85, blue: 0.9, alpha: 1))
            p.context.fill(CGRect(x: 302 + i * 120, y: 1024 - 1002, width: 60, height: 60))
        }
        return try #require(p.image)
    }

    @Test("Ground closed in by an arm takes the colour around it; a green figure keeps its own")
    func closedGaps() throws {
        func cut(_ body: (CGFloat, CGFloat, CGFloat)) throws -> AUVThemePixels {
            let p = try #require(AUVThemePixels(120, 120))
            func fill(_ c: (CGFloat, CGFloat, CGFloat), _ r: CGRect) {
                p.context.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
                p.context.fill(r)
            }
            fill((0, 1, 0), CGRect(x: 0, y: 0, width: 120, height: 120))
            fill(body, CGRect(x: 20, y: 0, width: 80, height: 100))
            fill((0.42, 0.72, 0.28), CGRect(x: 58, y: 48, width: 4, height: 4))
            AUVThemeReader.clear(p, .green)
            return p
        }
        func color(_ p: AUVThemePixels, _ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(p.at(x, y)[$0]) } }
        let gap = color(try cut((0.88, 0.42, 0.15)), 60, 70), leaf = color(try cut((0.25, 0.50, 0.22)), 40, 60)
        #expect(gap[3] == 255 && gap[0] > gap[1])
        #expect(leaf[1] > leaf[0] + 40)
    }

    @Test("A sheet of sixteen gives four strips laid over each other, four small ones and the colours")
    func readsMovingSheet() throws {
        let look = try #require(AUVThemeReader.look(try sheet()))
        guard case let .sheet(poses, strips, minis, banner, found) = look.finding else { Issue.record("no sheet"); return }
        #expect(found == 4 && poses.compactMap { $0 }.count == 4 && minis.compactMap { $0 }.count == 4 && banner == nil && look.squares.count == 4)
        let heights = Set(strips.compactMap { $0?.image.height })
        #expect(heights.count == 1, "one scale for all")
        for strip in strips {
            let strip = try #require(strip)
            #expect(strip.count == 4 && strip.image.width % 4 == 0)
            // The head is in the same place in all of them, whatever the drift.
            let tops = try (0..<4).map { index -> (Int, Int) in
                let frame = try #require(strip.frame(index)), p = try #require(AUVThemePixels(frame.width, frame.height, frame))
                for y in 0..<p.height { if let x = (0..<p.width).first(where: { p.at($0, y)[3] > 200 }) { return (x, y) } }
                return (0, 0)
            }
            #expect(tops.allSatisfy { abs($0.0 - tops[0].0) <= 6 && abs($0.1 - tops[0].1) <= 6 }, "\(tops)")
        }
        // The one that has slumped is lower, not larger.
        let low = try #require(strips[2]?.frame(0)), p = try #require(AUVThemePixels(low.width, low.height, low))
        let top = try #require((0..<p.height).first { y in (0..<p.width).contains { p.at($0, y)[3] > 200 } })
        #expect(top > p.height / 5)
    }

    @Test("The template for a moving character is itself such a sheet", arguments: ["", "a harbour"])
    func readsMovingTemplate(scene: String) throws {
        var ask = AUVThemePrompt()
        ask.scene = scene
        let template = try #require(ask.template()), look = try #require(AUVThemeReader.look(template))
        guard case let .sheet(_, strips, minis, banner, found) = look.finding else { Issue.record("no sheet"); return }
        #expect(found == 4 && strips.count == 4 && minis.compactMap { $0 }.count == 4 && (banner != nil) == !scene.isEmpty && look.squares.count == 4)
    }

    @Test("Every agent is busy with something of its own, and one's own idea comes first")
    func asksForActions() {
        var ask = AUVThemePrompt()
        let texts = ["codex", "claude-code", "gemini", "grok"].map { ask.text(.simplifiedChinese, for: $0) }
        for (text, word) in zip(texts, ["笔记本电脑", "特别厚的书", "拇指往上划", "打游戏"]) { #expect(text.contains(word) && text.contains("16 格") && text.contains("迷你版")) }
        ask.actions["codex"] = "弹吉他"
        #expect(ask.text(.simplifiedChinese, for: "codex").contains("弹吉他") && !ask.text(.simplifiedChinese, for: "gemini").contains("弹吉他"))
        ask.moves = false
        #expect(!ask.text(.simplifiedChinese, for: "codex").contains("弹吉他") && ask.text(.simplifiedChinese).contains("四个贴纸"))
    }

    @Test("The ground leaves no shine on orange hair, and violet hair keeps its colour")
    func cutsCleanEdges() throws {
        for (color, name) in [(CGColor(srgbRed: 0.9, green: 0.45, blue: 0.2, alpha: 1), "orange"), (CGColor(srgbRed: 0.62, green: 0.44, blue: 0.78, alpha: 1), "violet")] {
            let p = try #require(AUVThemePixels(400, 400))
            p.context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
            p.context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            p.context.setFillColor(color)
            // Curved, so that the edge is mixed with the ground.
            p.context.fillEllipse(in: CGRect(x: 60, y: 60, width: 280, height: 280))
            let whole = try #require(p.image)
            let cut = try #require(AUVThemeReader.lift(whole, .magenta))
            let q = try #require(AUVThemePixels(cut.width, cut.height, cut)), want = (color.components ?? []).map { Int($0 * 255) }
            var worst = 0, soft = 0
            for y in 0..<q.height {
                for x in 0..<q.width {
                    let c = q.at(x, y), a = Int(c[3])
                    guard a > 40 else { continue }
                    if a < 255 { soft += 1 }
                    worst = max(worst, (0..<3).map { abs(Int(c[$0]) * 255 / a - want[$0]) }.max()!)
                }
            }
            #expect(worst < 26, "\(name): \(worst)")
            #expect(soft > 40, "\(name) keeps a soft edge")
        }
    }

    @Test("A GIF on a plain ground becomes one moving character for every reading")
    func readsGIF() async throws {
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, 20, nil))
        for index in 0..<20 {
            let p = try #require(AUVThemePixels(240, 240))
            p.context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
            p.context.fill(CGRect(x: 0, y: 0, width: 240, height: 240))
            p.context.setFillColor(CGColor(srgbRed: 0.8, green: 0.3, blue: 0.4, alpha: 1))
            p.context.fill(CGRect(x: 60, y: 20, width: 80, height: 120 + index * 3))
            let image = try #require(p.image)
            CGImageDestinationAddImage(target, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 0.1]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(target))
        let reel = try #require(AUVThemeFrames.read(data as Data))
        #expect(reel.frames.count == AUVThemeFrames.most && abs(reel.pace * Double(reel.frames.count) - 2) < 0.05, "as long as before")
        let store = AUVThemeStore()
        store.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.agent = "gemini"
        await editor.take(data as Data)
        #expect(editor.note == .moving)
        let art = try #require(store.themes.agents["gemini"]?.theme.art), info = try #require(store.info(art))
        #expect(info.single == 0 && info.strip(0)?.count == 12 && info.moves)
        // A still picture is no film.
        #expect(AUVThemeFrames.read(try AUVThemeShelf.png(try sheet())) == nil)
    }

    @Test("A moving theme goes into a file and comes back whole; nonsense in it does not")
    func travels() async throws {
        let store = AUVThemeStore(), other = AUVThemeStore()
        store.open(try folder())
        other.open(try folder())
        let editor = AUVThemeEditor(store: store)
        editor.agent = "codex"
        await editor.take(try AUVThemeShelf.jpeg(try sheet()))
        #expect(editor.note == .movingSheet)
        let data = try store.package()
        try other.unpack(data)
        let art = try #require(other.themes.agents["codex"]?.theme.art), info = try #require(other.info(art))
        #expect((0..<4).allSatisfy { info.strip($0)?.count == 4 } && info.mini(2) == 2)
        #expect(other.art(art).strips.compactMap { $0 }.count == 4 && other.art(art).minis.count == 4)
        let odd = AUVThemeShelf.Info(poses: [true, false, false, false], strips: [.init(count: 900, pace: 0.4), .init(count: 4, pace: .infinity), nil])
        #expect(odd.strip(0) == nil && odd.strip(1) == nil && odd.strip(2) == nil && odd.strip(3) == nil && odd.strip(-1) == nil)
    }

    @Test("The character is handed to the system, and the card is the same with it in place")
    func handsOver() async throws {
        let store = AUVThemeStore.shared
        store.open(try folder())
        defer { AUVThemePictures.forget() }
        let editor = AUVThemeEditor(store: store)
        editor.agent = "codex"
        await editor.take(try AUVThemeShelf.jpeg(try sheet()))
        let theme = try #require(store.themes.agents["codex"]?.theme)
        for kind in [AUVThemeScene.Kind.card, .capsule] {
            var scene = AUVThemeScene(kind: kind, theme: theme, size: kind == .card ? CGSize(width: 300, height: 72) : CGSize(width: 82, height: 30))
            scene.providerID = "codex"
            scene.take(UsageGaugeReading.make(fiveHour: UsageGaugeWindow(remainingPercent: 62), sevenDay: UsageGaugeWindow(remainingPercent: 70)), nil)
            let layers = try #require(AUVThemePictures.layers(scene)), figure = layers.figure
            #expect(figure.frames.count == (kind == .card ? 4 : 1), "the small one has no moments of its own")
            #expect(figure.box.minX >= 0 && figure.box.maxX <= scene.size.width && figure.floor <= scene.size.height + 0.5 && figure.box.height > 20)
            // Put together again it is the still card, but for the first moment's drawing.
            let still = try #require(AUVThemePictures.whole(scene)), p = try #require(AUVThemePixels(still.width, still.height, layers.back))
            let s = scene.scale, b = figure.box
            let one = try #require(figure.frames.first)
            p.context.draw(one, in: CGRect(x: b.minX * s, y: CGFloat(still.height) - b.maxY * s, width: b.width * s, height: b.height * s))
            func lay(_ words: [AUVThemeLayers.Sheet], on p: AUVThemePixels) {
                for word in words { p.context.draw(word.image, in: CGRect(x: word.box.minX * s, y: CGFloat(still.height) - word.box.maxY * s, width: word.box.width * s, height: word.box.height * s)) }
            }
            lay(layers.words, on: p)
            // The pieces are all there is over the character, each in its place.
            let whole = try #require(AUVThemePictures.parts(scene, apart: true)?.front), all = try #require(AUVThemePixels(still.width, still.height, whole)), pieces = try #require(AUVThemePixels(still.width, still.height))
            lay(layers.words, on: pieces)
            #expect((0..<all.height).allSatisfy { y in (0..<all.width).allSatisfy { x in (0..<4).allSatisfy { abs(Int(all.at(x, y)[$0]) - Int(pieces.at(x, y)[$0])) <= 1 } } })
            #expect(!layers.words.isEmpty && layers.words.reduce(0) { $0 + $1.image.width * $1.image.height } < still.width * still.height)
            let q = try #require(AUVThemePixels(still.width, still.height, still))
            var far = 0
            for y in 0..<p.height { for x in 0..<p.width where (0..<4).contains(where: { abs(Int(p.at(x, y)[$0]) - Int(q.at(x, y)[$0])) > 90 }) { far += 1 } }
            #expect(far * 50 < p.width * p.height, "\(kind): \(far)")
            #expect(AUVThemePictures.layers(scene)?.figure == figure)
        }
    }

    @Test("A picture that is shown from its own memory keeps every dot, and is not kept twice")
    func oneCopy() throws {
        let p = try #require(AUVThemePixels(200, 160))
        figure(p, x: 20, y: 10, arm: 12)
        p.context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.9, alpha: 0.5))
        p.context.fill(CGRect(x: 120, y: 20, width: 60, height: 60))
        let image = try #require(p.image), one = AUVThemeOneCopy.image(image), q = try #require(AUVThemePixels(200, 160, one))
        #expect(AUVThemeOneCopy.surface(one) != nil && AUVThemeOneCopy.image(one) === one && one.colorSpace?.name == CGColorSpace.sRGB)
        #expect((0..<160).allSatisfy { y in (0..<200).allSatisfy { x in (0..<4).allSatisfy { abs(Int(p.at(x, y)[$0]) - Int(q.at(x, y)[$0])) <= 1 } } })
        // Nobody shows it any more: its memory goes.
        weak var gone: IOSurface?
        autoreleasepool { gone = AUVThemeOneCopy.surface(AUVThemeOneCopy.image(image)) }
        #expect(gone == nil)
        // A print that fell out of the store is not made again while it is shown.
        AUVPosterStore.forget()
        var made = 0
        func print(_ key: String) -> [CGImage] { AUVPosterStore.kept(key) { made += 1; return [image] } }
        autoreleasepool {
            let shown = AUVThemeOneCopy.surface(print("a")[0])
            for other in 0..<20 { _ = print("\(other)") }
            AUVPosterStore.letGo()
            #expect(AUVThemeOneCopy.surface(print("a")[0]) === shown && made == 21)
        }
        autoreleasepool { AUVPosterStore.letGo() }
        _ = print("a")
        #expect(made == 22)
        AUVPosterStore.forget()
        // Small ones are not worth it.
        let small = try #require(image.resized(40, 40))
        #expect(AUVThemeOneCopy.image(small) === small)
        // Let go, they are read again once nothing shows them; without a way
        // to read them they stay.
        var reads = 0
        let moments = autoreleasepool { AUVThemeMoments([AUVThemeOneCopy.image(image)], again: { reads += 1; return [AUVThemeOneCopy.image(image)] }) }
        try autoreleasepool {
            let shown = try #require(moments.images.first)
            moments.letGo()
            let again = try #require(moments.images.first)
            #expect(moments.width == 200 && moments.count == 1 && AUVThemeOneCopy.surface(again) === AUVThemeOneCopy.surface(shown) && reads == 0)
        }
        autoreleasepool { moments.letGo() }
        #expect(moments.images.count == 1 && moments.images.count == 1 && reads == 1)
        let kept = AUVThemeMoments([one])
        kept.letGo()
        #expect(kept.images.count == 1)
    }

    @Test("What the system plays never ends, and does not begin anew when only the figure moves on")
    func playsOn() throws {
        let p = try #require(AUVThemePixels(40, 60)), image = try #require(p.image), layer = AUVThemeFigureLayer()
        func figure(x: CGFloat, cell: CGFloat = 0, count: Int = 4) -> AUVThemeFigure {
            AUVThemeFigure(id: .init(art: "a", part: .strip(0), width: 40, height: 60, cell: Int(cell), count: count), frames: Array(repeating: image, count: count),
                           box: CGRect(x: x, y: 2, width: 20, height: 30), floor: 32, isTurned: false, cell: cell, pace: 0.45, isTired: false)
        }
        layer.show(figure(x: 10), in: CGSize(width: 100, height: 40))
        let body = try #require(layer.sublayers?.first), skin = try #require(body.sublayers?.first)
        let moments = try #require(skin.animation(forKey: "moments") as? CAKeyframeAnimation)
        #expect(moments.repeatCount == .infinity && moments.keyTimes?.count == 5 && moments.keyTimes?.last == 1 && moments.values?.count == 4)
        #expect(body.animationKeys()?.sorted() == ["tall", "wide"])
        layer.show(figure(x: 30), in: CGSize(width: 100, height: 40))
        #expect(skin.animation(forKey: "moments") === moments && body.position.x == 40)
        // On a grid it moves by whole cells only.
        layer.show(figure(x: 30, cell: 2, count: 1), in: CGSize(width: 100, height: 40))
        let breath = try #require(body.animation(forKey: "breath") as? CAKeyframeAnimation)
        #expect(breath.calculationMode == .discrete && breath.values as? [CGFloat] == [0, -2] && skin.animation(forKey: "moments") == nil)
    }
}
}
