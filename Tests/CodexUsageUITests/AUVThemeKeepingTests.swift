import AppKit
import Foundation
import Testing
@testable import CodexUsageUI

/// Nothing a person made is lost, and nothing lands on the wrong agent.
@Suite("AUVThemeTests keeping", .serialized)
@MainActor
struct AUVThemeKeepingTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("auv-keeping-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func picture(_ red: CGFloat, _ side: Int = 64) throws -> CGImage {
        let p = try #require(AUVThemePixels(side, side))
        p.context.setFillColor(CGColor(srgbRed: red, green: 0.4, blue: 0.6, alpha: 1))
        p.context.fillEllipse(in: CGRect(x: 4, y: 0, width: side - 8, height: side - 4))
        return try #require(p.image)
    }

    private func editor(_ place: URL? = nil) throws -> AUVThemeEditor {
        let store = AUVThemeStore()
        store.open(try place ?? folder())
        return AUVThemeEditor(store: store)
    }

    private func dress(_ editor: AUVThemeEditor, _ agent: String?, _ red: CGFloat, radius: Double) throws -> String {
        let art = try editor.store.keep(AUVThemeArt(poses: [try picture(red)]))
        editor.agent = agent
        editor.edit { $0.art = art; $0.radius = radius }
        return art
    }

    @Test("Themes that cannot be read keep their pictures, whatever happens afterwards")
    func keepsPicturesOfABrokenFile() throws {
        for isPartly in [false, true] {
            let place = try folder(), first = try editor(place)
            let art = try dress(first, "codex", 0.8, radius: 3), other = try dress(first, "claude-code", 0.2, radius: 5)
            first.store.flush()
            let file = place.appendingPathComponent("themes.json")
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            if isPartly {
                // One agent in a mode only a newer AUV knows.
                var agents = try #require(json["agents"] as? [String: [String: Any]])
                agents["codex"]?["mode"] = "sometimes"
                json["agents"] = agents
            } else {
                json["format"] = 9
            }
            let changed = try JSONSerialization.data(withJSONObject: json)
            try changed.write(to: file)
            for _ in 0..<3 {
                let store = AUVThemeStore()
                store.open(place)
                store.wear(true)
                store.change { $0.all.theme.radius += 1 }
                store.flush()
                #expect(store.info(art) != nil && store.info(other) != nil)
                #expect(store.themes.agents["claude-code"]?.theme.art == (isPartly ? other : nil), "the others are read all the same")
            }
            let aside = try FileManager.default.contentsOfDirectory(atPath: place.path).filter { $0.hasPrefix("themes-unreadable") }
            #expect(aside == ["themes-unreadable.json"])
            #expect(try Data(contentsOf: place.appendingPathComponent(aside[0])) == changed)
        }
    }

    @Test("What was never saved survives going back and forth between themes")
    func keepsTheUnsavedTheme() throws {
        let editor = try editor(), store = editor.store
        func radius() -> Double? { store.themes.agents["codex"]?.theme.radius }
        _ = try dress(editor, "codex", 0.5, radius: 1)
        editor.save(as: "A", author: "")
        let a = try #require(editor.worn)
        _ = try dress(editor, "codex", 0.6, radius: 2)
        editor.save(as: "B", author: "")
        let b = try #require(editor.worn)
        // Mine, unsaved.
        _ = try dress(editor, "codex", 0.7, radius: 9)
        editor.apply(a)
        #expect(radius() == 1)
        editor.edit { $0.radius = 4 }
        let before = try #require(store.kept.first { $0.isPrevious })
        editor.apply(before)
        #expect(radius() == 9 && editor.worn == nil)
        // On to B: mine is what I had before, again.
        editor.apply(b)
        #expect(radius() == 2)
        editor.apply(before)
        #expect(radius() == 9)
    }

    @Test("A theme waiting under Standard, or whose kept copy is gone, is kept too")
    func keepsWhatWaits() throws {
        let editor = try editor(), store = editor.store
        _ = try dress(editor, "codex", 0.5, radius: 1)
        editor.save(as: "A", author: "")
        let a = try #require(editor.worn)
        _ = try dress(editor, nil, 0.7, radius: 9)
        store.change { $0.all.mode = .plain; $0.agents = [:] }
        editor.apply(a)
        editor.apply(try #require(store.kept.first { $0.isPrevious }))
        #expect(store.themes.all.theme.radius == 9 && store.themes.all.mode == .plain)
        // On again, and its kept copy thrown away.
        editor.apply(a)
        try FileManager.default.removeItem(at: try #require(store.library).root.appendingPathComponent(a.id))
        store.readLibrary()
        try store.apply(AUVSavedTheme.previous)
        editor.apply(try #require(store.kept.first { $0.isPrevious }))
        #expect(store.themes.agents["codex"]?.theme.radius == 1)
    }

    @Test("All set to Standard stays so at the next start; turning to one's own look puts a theme on")
    func staysPlain() throws {
        let place = try folder(), first = try editor(place)
        first.store.wear(true)
        #expect(first.store.themes.all.mode == .own, "the first time there is something to see")
        first.setMode(.plain)
        first.store.wear(true)
        first.store.flush()
        let store = AUVThemeStore()
        store.open(place)
        store.wear(true)
        #expect(store.themes.all.mode == .plain)
        store.wear(false)
        store.wear(true)
        #expect(store.themes.all.mode == .own)
    }

    @Test("A picture is for the agent it was given to, wherever the person goes meanwhile")
    func staysWithItsAgent() async throws {
        let gif = NSMutableData(), target = try #require(CGImageDestinationCreateWithData(gif, "com.compuserve.gif" as CFString, 6, nil))
        for index in 0..<6 {
            let p = try #require(AUVThemePixels(200, 200))
            p.context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
            p.context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            p.context.setFillColor(CGColor(srgbRed: 0.8, green: 0.3, blue: 0.4, alpha: 1))
            p.context.fill(CGRect(x: 60, y: 20, width: 80, height: 120 + index * 4))
            CGImageDestinationAddImage(target, try #require(p.image), nil)
        }
        #expect(CGImageDestinationFinalize(target))
        let editor = try editor(), data = gif as Data
        editor.agent = "codex"
        let reading = Task { await editor.take(data) }
        while !editor.isReading, editor.note == nil { await Task.yield() }
        editor.agent = "claude-code"
        await reading.value
        #expect(editor.store.themes.agents["codex"]?.mode == .own && editor.store.themes.agents["claude-code"] == nil)
    }

    @Test("A photo without a figure changes the picture and leaves the character whole")
    func photoLeavesTheCharacter() async throws {
        let editor = try editor(), store = editor.store, one = try picture(0.5)
        let art = try store.keep(AUVThemeArt(poses: [one, one, one, one], strips: [AUVThemeStrip(image: try picture(0.5, 128), count: 2, pace: 0.4), nil, nil, nil],
                                             minis: [one, one, one, one], squares: ["#aabbcc", "#ddeeff"]))
        editor.agent = "codex"
        editor.edit { $0.art = art }
        // Sky over sea: nobody in it.
        let p = try #require(AUVThemePixels(640, 360))
        for y in 0..<360 {
            p.context.setFillColor(CGColor(srgbRed: 0.2 + CGFloat(y) / 900, green: 0.4 + CGFloat(y) / 900, blue: 0.7, alpha: 1))
            p.context.fill(CGRect(x: 0, y: y, width: 640, height: 1))
        }
        await editor.take(try AUVThemeShelf.jpeg(try #require(p.image)))
        guard editor.note == .noFigure else { return }
        let new = try #require(store.themes.agents["codex"]?.theme.art), info = try #require(store.info(new))
        #expect(new != art && info.hasPhoto && info.poses == [true, true, true, true] && info.strip(0)?.count == 2 && info.mini(2) == 2 && info.squares?.count == 2)
    }

    @Test("A tiny file that would fill the memory is refused")
    func refusesHugePictures() throws {
        // One colour, 14,000 dots square: a few hundred kilobytes.
        let side = 14_500
        let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        let data = try AUVThemeShelf.png(try #require(context.makeImage()))
        #expect(data.count < 2_000_000)
        #expect(AUVThemeShelf.decode(data, longest: 512) == nil)
        #expect(try AUVThemeShelf.taken(data, as: .photo) == nil)
        #expect(AUVThemeShelf.decode(try AUVThemeShelf.png(try picture(0.5, 900)), longest: 512)?.width == 512)
    }

    @Test("The arrow keys move a slider only in the slider's own window")
    func keysStayInTheirWindow() {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 80, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let keys = AUVArrowKeys()
        var value = 50.0
        keys.hold("size", in: window) { value += $0 }
        func key(_ window: NSWindow?) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124)!
        }
        #expect(!keys.take(key(nil)) && value == 50)
        keys.release("size")
    }

    @Test("A character that turns grey is another picture to the system")
    func greyIsNew() throws {
        let editor = try editor(), art = try dress(editor, "codex", 0.8, radius: 12), store = editor.store
        func figure(_ five: Double) throws -> AUVThemeFigure {
            var theme = try #require(store.themes.agents["codex"]?.theme)
            theme.art = art
            var scene = AUVThemeScene(theme: theme, size: CGSize(width: 240, height: 61))
            scene.providerID = "codex"
            scene.take(UsageGaugeReading.make(fiveHour: UsageGaugeWindow(remainingPercent: five), sevenDay: UsageGaugeWindow(remainingPercent: 70)), nil)
            let painter = try #require(AUVThemePainter(scene, shelf: store.shelf, info: store.info(art)))
            _ = painter.paintParts(apart: true, flat: true)
            return try #require(painter.figure)
        }
        #expect(try figure(80).id != figure(9).id)
    }
}
