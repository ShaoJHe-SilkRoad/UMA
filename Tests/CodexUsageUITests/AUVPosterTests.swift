import AppKit
import SwiftUI
import Testing
@testable import CodexUsageUI

@Suite("Posters: settings, places and colours", .serialized)
@MainActor
struct AUVPosterTests {
    private static let sizes = [CGSize(width: 864, height: 661), CGSize(width: 1400, height: 800), CGSize(width: 560, height: 500), CGSize(width: 402, height: 874), CGSize(width: 874, height: 402)]
    /// "7%", "47" and "20k": narrow, usual and wide figures.
    private static let ratios: [CGFloat] = [0.45, 0.95, 1.5]

    private func theme(_ change: (inout AUVTheme) -> Void) -> AUVTheme { var theme = AUVTheme(); change(&theme); return theme }
    private func reread(_ theme: AUVTheme) throws -> AUVTheme { try JSONDecoder().decode(AUVTheme.self, from: JSONEncoder().encode(theme)) }

    /// Filled everywhere: the worst there is for a number behind it.
    private func block(isCut: Bool) -> AUVPosterPlan.Shape {
        .init(ratio: isCut ? 1 : 0.45, head: isCut ? CGRect(x: 0.3, y: 0, width: 0.4, height: 0.4) : CGRect(x: 0.35, y: 0, width: 0.3, height: 0.15),
              foot: 0.5, isCut: isCut, filled: Array(repeating: true, count: 32 * 32))
    }

    private func picture(_ color: CGColor, _ w: Int = 80, _ h: Int = 160) throws -> CGImage {
        let p = try #require(AUVThemePixels(w, h))
        p.context.setFillColor(color)
        p.context.fill(CGRect(x: 10, y: 10, width: w - 20, height: h - 20))
        return try #require(p.image)
    }

    // MARK: Settings

    @Test func everyPlaceOfTheCharacterIsKept() throws {
        for portrait in AUVTheme.Portrait.allCases {
            #expect(try reread(theme { $0.portrait = portrait }).portrait == portrait)
        }
        #expect([AUVTheme.Portrait.side, .top, .back, .none].allSatisfy { $0.poster == nil })
        // Kept in themes by these names.
        #expect(AUVPosterStyle.allCases.map(\.rawValue) == ["big", "double", "panels", "cover", "quiet", "echo", "strips", "pop", "build", "tube", "versus", "window", "moon"])
        for style in AUVPosterStyle.allCases { #expect(AUVTheme.Portrait(rawValue: style.rawValue)?.poster == style) }
        for isChinese in [true, false] { #expect(Set(AUVPosterStyle.allCases.map { $0.title(isChinese: isChinese) }).count == AUVPosterStyle.allCases.count) }
    }

    @Test func changesToAPosterAreKeptAndNothingIsWrittenWithoutThem() throws {
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(theme { $0.portrait = .big })) as? [String: Any]
        #expect(plain?["poster"] == nil)
        let changed = theme {
            $0.portrait = .double
            $0.poster.zoom = 130; $0.poster.x = -12; $0.poster.tilt = 6
            $0.poster.main = "#2050ff"; $0.poster.back = .rays; $0.poster.isNumberInFront = true; $0.poster.rival = "grok"
        }
        #expect(try reread(changed).poster == changed.poster)
    }

    @Test func valuesFromAFileStayWithinWhatThePageCanShow() throws {
        let file = Data(##"{"zoom": 9000, "x": -500, "tilt": 90, "numberSize": 1, "main": "blue", "ground": "#101010", "back": "stars", "isNumberInFront": 3}"##.utf8)
        var poster = try JSONDecoder().decode(AUVTheme.Poster.self, from: file)
        poster.tidy()
        #expect(poster.zoom == 180 && poster.x == -40 && poster.tilt == 20 && poster.numberSize == 60)
        #expect(poster.main.isEmpty && poster.ground == "#101010")
        #expect(poster.back == .own && !poster.isNumberInFront)
        poster.zoom = .nan
        poster.tidy()
        #expect(poster.zoom == 100)
    }

    // MARK: Places

    @Test func theNumberCanAlwaysBeRead() {
        for size in Self.sizes { for ratio in Self.ratios { for isCut in [true, false] {
            let shape = block(isCut: isCut)
            let plan = AUVPosterPlan(.big, size: size, ratio: ratio, percentRatio: 0.9, shape: shape, own: .init())
            #expect(plan.covered(by: shape) <= AUVPosterPlan.mostCovered, "\(size) \(ratio) cut \(isCut)")
            #expect(plan.covered(by: shape, from: 0.55) <= AUVPosterPlan.mostOfEnd, "\(size) \(ratio) cut \(isCut)")
        } } }
    }

    @Test func aHeadFoundTooLowDoesNotHideTheNumber() {
        // What once happened: a hand was taken for the face.
        var shape = block(isCut: false)
        shape.head = CGRect(x: 0.34, y: 0.19, width: 0.27, height: 0.135)
        for size in Self.sizes { for ratio in Self.ratios {
            let plan = AUVPosterPlan(.big, size: size, ratio: ratio, percentRatio: 0.9, shape: shape, own: .init())
            #expect(plan.covered(by: shape) <= AUVPosterPlan.mostCovered, "\(size) \(ratio)")
        } }
    }

    /// Skin with two dark eyes at that height, in parts of the picture.
    private func face(eyesAt y: Double) throws -> CGImage {
        let p = try #require(AUVThemePixels(200, 200)), top = 200 * (1 - y)
        p.context.setFillColor(CGColor(srgbRed: 1, green: 0.9, blue: 0.86, alpha: 1))
        p.context.fill(CGRect(x: 60, y: top - 35, width: 100, height: 70))
        p.context.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.3, alpha: 1))
        for x in [80.0, 125] { p.context.fill(CGRect(x: x, y: top - 5, width: 16, height: 10)) }
        return try #require(p.image)
    }

    @Test func aFaceThatWasMistakenFollowsTheCharactersOthers() throws {
        let usual = try face(eyesAt: 0.56), odd = try face(eyesAt: 0.8), others = [odd, usual, usual, usual]
        let right = AUVPosterHead.find(usual, isFace: true)
        #expect(abs(AUVPosterHead.find(odd, isFace: true).midY - right.midY) > 20)
        #expect(abs(AUVPosterHead.agreed(odd, others).midY - right.midY) < 3)
        #expect(AUVPosterHead.agreed(usual, others) == right)
        // Too few to say which of them is right.
        #expect(AUVPosterHead.agreed(odd, [odd, usual]) == AUVPosterHead.find(odd, isFace: true))
    }

    @Test func theNumberAndItsSignStayOnThePage() {
        for style in AUVPosterStyle.allCases { for size in Self.sizes { for ratio in Self.ratios { for large in [60.0, 100, 130] {
            var own = AUVTheme.Poster()
            own.numberSize = large
            let plan = AUVPosterPlan(style, size: size, ratio: ratio, percentRatio: 0.9, shape: nil, own: own), page = CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1)
            #expect(page.contains(plan.number), "\(style) \(size) \(ratio) \(large)")
            #expect(plan.percent.map(page.contains) != false, "\(style) \(size) \(ratio) \(large) sign")
        } } } }
    }

    @Test func dragsAndSlantsMoveTheCharacterOnly() {
        let shape = block(isCut: false), size = Self.sizes[0]
        var own = AUVTheme.Poster()
        own.x = 10; own.y = -5; own.tilt = 7
        let before = AUVPosterPlan(.double, size: size, ratio: 0.95, percentRatio: 0.9, shape: shape, own: .init())
        let after = AUVPosterPlan(.double, size: size, ratio: 0.95, percentRatio: 0.9, shape: shape, own: own)
        #expect(after.number == before.number)
        #expect(abs(after.figure.minX - before.figure.minX - 86.4) < 0.01 && abs(after.figure.minY - before.figure.minY + 33.05) < 0.01)
        #expect(after.tilt == before.tilt + 7)
    }

    /// From head to sole within the page, and its face clear of a number in front of it.
    @Test func wholeFiguresStandWithinAnUprightPage() {
        let size = CGSize(width: 393, height: 852), n = AUVPosterPlan.Shape.grid
        for (ratio, from) in [(CGFloat(0.42), 4), (0.62, 0), (0.9, 0)] {
            let filled = (0..<n * n).map { $0 % n >= from && $0 % n < n - from }
            let shape = AUVPosterPlan.Shape(ratio: ratio, head: CGRect(x: 0.4, y: 0, width: 0.2, height: 0.13), foot: 0.5, isCut: false, filled: filled)
            for style in [AUVPosterStyle.big, .double, .panels, .echo, .moon, .quiet] { for isInFront in [false, true] {
                var own = AUVTheme.Poster()
                own.isNumberInFront = isInFront
                let plan = AUVPosterPlan(style, size: size, top: 59, ratio: 1.3, percentRatio: 0.9, shape: shape, own: own), clear = plan.figure.width * shape.span.left
                #expect(plan.figure.minY >= 0.1 * size.height && plan.figure.maxY <= size.height - 10, "\(style)")
                #expect(plan.figure.minX + clear >= 0.04 * size.width && plan.figure.maxX - clear <= 0.96 * size.width, "\(style)")
                #expect(abs(plan.figure.width / plan.figure.height - ratio) < 0.001 && plan.tilt == 0)
                if style == .big, isInFront { #expect(plan.figure.minY + 0.07 * plan.figure.height > plan.number.maxY) }
            } }
        }
    }

    /// Whatever size the window has, and whether the picture is whole or ends at the waist.
    @Test func aNumberInFrontLeavesTheFaceFree() {
        var own = AUVTheme.Poster()
        own.isNumberInFront = true
        for isCut in [true, false] { for wide in stride(from: 390.0, through: 1400, by: 90) { for tall in stride(from: 430.0, through: 1100, by: 90) { for ratio in Self.ratios {
            let shape = block(isCut: isCut), plan = AUVPosterPlan(.big, size: CGSize(width: wide, height: tall), ratio: ratio, percentRatio: 0.9, shape: shape, own: own)
            #expect(plan.hiddenFace(shape) <= AUVPosterPlan.mostOfFace, "\(isCut) \(wide) \(tall) \(ratio)")
            #expect(plan.number.height > 0.1 * tall)
        } } } }
        // Where a person put the character, it stays.
        let shape = block(isCut: false), size = CGSize(width: 565, height: 633), set = AUVPosterPlan(.big, size: size, ratio: 1.3, percentRatio: 0.9, shape: shape, own: own)
        own.x = -20
        #expect(AUVPosterPlan(.big, size: size, ratio: 1.3, percentRatio: 0.9, shape: shape, own: own).figure.midX < set.figure.midX - 0.15 * size.width)
        #expect(AUVPosterPlan.isWide(.big, size) && !AUVPosterPlan.isWide(.double, size) && !AUVPosterPlan.isWide(.big, CGSize(width: 393, height: 852)))
    }

    @Test func theColourGrowsWithWhatIsLeft() {
        for isWide in [true, false] {
            let edges = stride(from: 0.0, through: 1, by: 0.1).map { AUVPosterPlan.edge($0, isWide: isWide) }
            #expect(zip(edges, edges.dropFirst()).allSatisfy { $0.0 > $1.0 && $0.1 > $1.1 })
            #expect(AUVPosterPlan.edge(4, isWide: isWide) == AUVPosterPlan.edge(1, isWide: isWide))
        }
    }

    @Test func theSheetsKeepTheNumberOnThePageAtEveryLevel() {
        for style in AUVPosterStyle.allCases where style.isWhole { for size in Self.sizes { for ratio in Self.ratios + [2.4] { for share in [0, 0.07, 0.5, 1] { for large in [60.0, 100, 130] { for isRival in style == .versus ? [false, true] : [false] {
            var own = AUVTheme.Poster()
            own.numberSize = large
            let plan = AUVPosterPlan(style, size: size, top: size.height > size.width ? 62 : 0, ratio: ratio, percentRatio: 0.9, shape: block(isCut: true), own: own, share: share, isRival: isRival)
            let page = CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1)
            #expect(page.contains(plan.number) && plan.number.width > 10, "\(style) \(size) \(ratio) \(share) \(large)")
            #expect(plan.percent.map(page.contains) != false, "\(style) \(size) \(ratio) \(share) \(large) sign")
            if style != .pop { #expect(plan.figure.width > 20 && plan.figure.intersects(page), "\(style) \(size)") }
        } } } } } }
    }

    @Test func twoNumbersStandApart() {
        for size in Self.sizes { for ratio in Self.ratios {
            let boxes = [false, true].map { AUVPosterPlan(.versus, size: size, ratio: ratio, percentRatio: nil, shape: nil, own: .init(), isRival: $0).number }
            #expect(!boxes[0].intersects(boxes[1]), "\(size) \(ratio)")
        } }
    }

    @Test func whatIsLeftIsWhatIsLit() {
        // Steps: together they are the share.
        for count in [8, 10] { for share in [0, 0.07, 0.47, 1] {
            let lit = (0..<count).reduce(0) { $0 + AUVPosterPlan.step(share, $1, of: count) }
            #expect(abs(lit / Double(count) - share) < 0.0001)
        } }
        #expect(AUVPosterPlan.popCells(isWide: true).count == 10 && AUVPosterPlan.popCells(isWide: false).count == 8)
        // The moon: as much of its disc.
        let disc = CGRect(x: 0, y: 0, width: 200, height: 200)
        for share in [0.1, 0.47, 0.82] {
            let path = AUVPosterPhase(share: share).path(in: disc)
            var hits = 0
            for y in 0..<100 { for x in 0..<100 where path.contains(CGPoint(x: Double(x) * 2 + 1, y: Double(y) * 2 + 1)) { hits += 1 } }
            #expect(abs(Double(hits) / 7854 - share) < 0.02, "\(share)")
        }
    }

    @Test func figuresStandOverEachOtherOnlyUpright() {
        #expect(AUVPosterStack.rows("47", isWide: false) == ["4", "7"] && AUVPosterStack.rows("100", isWide: false) == ["1", "0", "0"])
        #expect(AUVPosterStack.rows("47", isWide: true) == ["47"] && AUVPosterStack.rows("7", isWide: false) == ["7"])
        #expect(AUVPosterStack.rows("12,480", isWide: false).joined() == "12,480")
    }

    // MARK: Prints

    @Test func printsHaveOnlyTheirInksAndKeepTheOutline() throws {
        let image = try face(eyesAt: 0.56), whole = CGRect(x: 0, y: 0, width: 200, height: 200)
        let (print, pad) = try #require(AUVPosterStore.treat(image, whole, 200, 200, .inks(["#000000", "#ff0000", "#ffffff"]), isTurned: false, top: 0, high: 200))
        let p = try #require(AUVThemePixels(200, 200, print))
        #expect(pad == 0 && print.width == 200)
        #expect(p.at(5, 5)[3] == 0 && p.at(110, 90)[3] == 255)
        // Skin is the lightest ink, the eyes the darkest.
        #expect(p.at(110, 90)[2] > 240 && p.at(88, 112)[0] < 15)
    }

    @Test func aCloseUpIsMadeOnlyOfWhatIsOnThePage() throws {
        let image = try picture(CGColor(srgbRed: 0.3, green: 0.5, blue: 0.9, alpha: 1), 400, 1200)
        let picture = AUVPosterPicture(id: .init(art: "test", part: .body(0), width: 400, height: 1200, cell: 0, count: 1), frames: [image], isCut: false, isTurned: false)
        var plan = AUVPosterPlan(.strips, size: CGSize(width: 864, height: 661), ratio: 1, percentRatio: nil, shape: nil, own: .init())
        plan.figure = CGRect(x: 200, y: -100, width: 800, height: 2400)
        let made = try #require(AUVPosterStore.close(picture, plan, density: 1.5, .own))
        #expect(made.box.height < 1200 && made.box.minY <= 0 && made.box.maxY >= 661)
        #expect(CGFloat(made.picture.id.width * made.picture.id.height) < 1_750_000)
        // The same pixels to a point across and down.
        #expect(abs(CGFloat(made.picture.id.width) / made.box.width - CGFloat(made.picture.id.height) / made.box.height) < 0.02)
    }

    // MARK: Colours

    @Test func theColourComesFromTheCharacterAndWhiteOnesGetATintedNumber() throws {
        let red = try AUVPosterTone(picture(CGColor(srgbRed: 0.8, green: 0.05, blue: 0.1, alpha: 1)))
        #expect(red.chroma > 0.05 && !red.isPale)
        let white = try AUVPosterTone(picture(CGColor(srgbRed: 0.96, green: 0.95, blue: 0.99, alpha: 1)))
        #expect(white.isPale)
        let ink = AUVPosterInk(AUVTheme(), tone: white)
        #expect(ink.number != ink.paper && ink.plain == ink.paper)
    }

    @Test func nearlyOutIsRedAndOldHasNoColour() {
        let blue = AUVPosterTone(hue: -1.6, chroma: 0.12), theme = AUVTheme()
        let low = AUVPosterInk(theme, tone: blue, isLow: true).main
        #expect(low.r > low.g * 2 && low.r > low.b * 2)
        let old = AUVPosterInk(theme, tone: blue, isLow: true, isOld: true).main.lab
        #expect(hypot(old.a, old.b) < 0.02)
    }

    @Test func paperStylesAreLightAndTheirWordsDark() {
        for hue in stride(from: -3.0, through: 3, by: 0.75) { for style in AUVPosterStyle.allCases {
            let ink = AUVPosterInk(AUVTheme(), tone: .init(hue: hue, chroma: 0.1), style: style)
            #expect((ink.ground.lab.l > 0.88) == style.isPaper, "\(style)")
            #expect(AUVThemeColor.contrast(ink.words.luminance, ink.ground.luminance) >= 7, "\(style)")
        } }
    }

    @Test func aColourThatWasChosenIsUsedAndWordsStayReadable() {
        for (main, ground) in [("#ffe600", "#ffffff"), ("#101080", "#000000"), ("#808080", "#7a7a7a")] {
            let ink = AUVPosterInk(theme { $0.poster.main = main; $0.poster.ground = ground }, tone: .init(hue: 0, chroma: 0.1))
            #expect(ink.main.hex.lowercased() == main && ink.ground.hex.lowercased() == ground)
            #expect(AUVThemeColor.contrast(ink.words.luminance, ink.ground.luminance) >= 4)
        }
    }
}
