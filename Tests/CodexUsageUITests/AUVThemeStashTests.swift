import CoreGraphics
import Foundation
import Testing
@testable import CodexUsageUI

/// Pictures on the disk instead of in memory: the same to the last dot, and
/// never more than a help.
@MainActor
@Suite("Theme pictures on the disk", .serialized)
struct AUVThemeStashTests {
    private func picture(_ width: Int, _ height: Int, _ seed: Int = 0) throws -> CGImage {
        let p = try #require(AUVThemePixels(width, height))
        for y in 0..<height { for x in 0..<width {
            let q = p.at(x, y), a = (x * 7 + y * 3 + seed) % 256
            (q[0], q[1], q[2], q[3]) = (UInt8(a * ((x + seed) % 5) / 5), UInt8(a * (y % 7) / 7), UInt8(a / 2), UInt8(a))
        } }
        return try #require(p.image)
    }
    private nonisolated func dots(_ image: CGImage) throws -> Data {
        let p = try #require(AUVThemePixels(image.width, image.height, image))
        return Data(bytes: p.bytes, count: p.row * p.height)
    }
    private func inFolder(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("auv-stash-\(UUID().uuidString)")
        AUVThemeStash.open(in: root)
        defer { AUVThemeStash.close(); try? FileManager.default.removeItem(at: root) }
        try body(try #require(AUVThemeStash.folder))
    }

    @Test("A picture comes back from the disk exactly as it was made, large or small, with its number")
    func roundTrip() throws {
        try inFolder { _ in
            let made = try [picture(301, 207), picture(301, 207, 40), picture(37, 21, 9)]
            AUVThemeStash.save("a", made, extra: 12)
            AUVThemeStash.wait()
            let known = try #require(AUVThemeStash.load("a"))
            #expect(known.extra == 12 && known.images.count == 3)
            for (one, other) in zip(made, known.images) { #expect(try dots(one) == dots(other)) }
            #expect(AUVThemeStash.has("a") && !AUVThemeStash.has("b") && AUVThemeStash.load("b") == nil)
        }
    }

    @Test("It is made once and then read; a file that is broken or cut short is made anew")
    func brokenFiles() throws {
        try inFolder { folder in
            let image = try picture(180, 190)
            var count = 0
            func ask() throws -> Data { try dots(try #require(AUVThemeStash.images("k") { count += 1; return [image] }.first)) }
            let right = try dots(image)
            #expect(try ask() == right)
            AUVThemeStash.wait()
            #expect(try ask() == right && count == 1)
            let file = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first), whole = try Data(contentsOf: file)
            for bad in [Data(), whole.prefix(9), whole.prefix(40), whole.prefix(whole.count / 2), Data(repeating: 0xff, count: 500)] {
                AUVThemeStash.wait()
                try bad.write(to: file)
                let before = count
                #expect(try ask() == right && count == before + 1)
            }
            AUVThemeStash.wait()
            #expect(AUVThemeStash.value("n") { 7 } == 7)
            AUVThemeStash.wait()
            #expect(AUVThemeStash.value("n") { 8 } == 7)
        }
    }

    @Test("Without a folder, as in widgets, everything is simply made")
    func withoutFolder() throws {
        AUVThemeStash.close()
        let image = try picture(150, 150)
        AUVThemeStash.save("a", [image])
        #expect(AUVThemeStash.load("a") == nil && AUVThemeStash.images("a") { [image] }.count == 1 && AUVThemeStash.value("v") { 3 } == 3)
    }

    @Test("Let go, a picture is found again while something shows it, and gone after")
    func loans() throws {
        let image = try picture(200, 200)
        let loan = autoreleasepool { AUVThemeLoan([AUVThemeOneCopy.image(image)]) }
        try autoreleasepool {
            let shown = try #require(loan.images?.first)
            loan.letGo(unused: 60)
            #expect(loan.isHeld)
            loan.letGo()
            #expect(!loan.isHeld && loan.isThere)
            let again = try #require(loan.images?.first)
            #expect(AUVThemeOneCopy.surface(again) === AUVThemeOneCopy.surface(shown))
        }
        #expect(!loan.isThere && loan.images == nil)
    }

    @Test("A card's words in pieces over its ground are the whole card, and take less room")
    func wordsInPieces() throws {
        let p = try #require(AUVThemePixels(400, 100))
        p.context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        // Upside down for Core Graphics: 20 from the bottom is row 70.
        p.context.fill(CGRect(x: 10, y: 20, width: 60, height: 10))
        p.context.fill(CGRect(x: 90, y: 40, width: 10, height: 5))
        p.context.fill(CGRect(x: 300, y: 0, width: 50, height: 30))
        #expect(p.filled(apart: 48) == [CGRect(x: 10, y: 55, width: 90, height: 25), CGRect(x: 300, y: 70, width: 50, height: 30)])
        #expect(try #require(AUVThemePixels(50, 50)).filled().isEmpty)
    }
}
