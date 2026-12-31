import Foundation
import Testing
@testable import CodexUsageUI

@MainActor
@Suite("AUV's own update")
struct AUVUpdaterTests {
    private static let sum = String(repeating: "ab", count: 32)

    private func item(_ tag: String, draft: Bool = false, test: Bool = false, name: String = "AUV_Mac_1.0.8_Universal.zip",
                      host: String? = nil, digest: String? = "sha256:\(AUVUpdaterTests.sum)") -> [String: Any] {
        var asset: [String: Any] = ["name": name, "size": 26_000_000,
                                    "browser_download_url": "https://\(host ?? AUVEdition.downloadHosts.first!)/a/\(tag)/\(name)"]
        asset["digest"] = digest
        return ["tag_name": tag, "draft": draft, "prerelease": test, "assets": [asset]]
    }

    private func newest(_ items: [[String: Any]]) throws -> AUVRelease? {
        try AUVRelease.newest(in: JSONSerialization.data(withJSONObject: items))
    }

    @Test("Only the newest stable Mac release with a checksum, from the official host")
    func list() throws {
        let found = try newest([
            item("v1.0.7-2026122906"), item("v1.0.8-2027010203"), item("v1.0.8-2027010101"),
            item("v1.0.9", draft: true), item("v1.0.9", test: true), item("windows-v1.2.0"),
            item("v1.1.0", name: "AUV_Windows_1.1.0.zip"), item("v1.2.0", host: "example.com"), item("v1.3.0", digest: nil),
        ])
        #expect(found?.version == "1.0.8" && found?.build == 2_027_010_203 && found?.sha256 == Self.sum)
        #expect(try newest([]) == nil)
        #expect(throws: (any Error).self) { try AUVRelease.newest(in: Data("<html>".utf8)) }
        let release = try #require(found)
        #expect(release.isNewer(than: "1.0.7", build: 9_999_999_999) && release.isNewer(than: "1.0.8", build: 2_027_010_101))
        #expect(!release.isNewer(than: "1.0.8", build: 2_027_010_203) && !release.isNewer(than: "1.0.10", build: 1))
    }

    @Test("The real release list reads", .enabled(if: ProcessInfo.processInfo.environment["AUV_LIVE_RELEASES"] != nil))
    func liveList() async throws {
        let release = try #require(try AUVRelease.newest(in: await AUVUpdateModel.fetch(AUVEdition.releases)))
        print("LIVE", release)
    }

    @Test("A check says what it found; one nobody asked for keeps quiet about a failure")
    func check() async throws {
        let list = try JSONSerialization.data(withJSONObject: [item("v1.0.8-2027010203")])
        let defaults = try #require(UserDefaults(suiteName: "auv.update.tests"))
        func model(_ version: String, _ fetch: @escaping @Sendable (URL) async throws -> Data) -> AUVUpdateModel {
            AUVUpdateModel(version: version, build: 1, defaults: defaults, fetch: fetch)
        }
        let old = model("1.0.7") { _ in list }
        await old.check()
        #expect(old.release?.version == "1.0.8")
        let current = model("1.0.9") { _ in list }
        await current.check()
        #expect(current.state == .upToDate)
        let offline = model("1.0.7") { _ in throw AUVUpdateError.offline }
        await offline.check(quietly: true)
        #expect(offline.state == .idle && offline.checkedAt != nil)
        await offline.check()
        #expect(offline.state == .failed(.offline))
    }

    /// An archive with a small stand-in for AUV.
    private func archive(in folder: URL, version: String, build: String) throws -> URL {
        let contents = folder.appendingPathComponent("made/AUV.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try #require((["CFBundleShortVersionString": version, "CFBundleVersion": build, "CFBundleIdentifier": "com.silkrd.uma"] as NSDictionary)
            .write(to: contents.appendingPathComponent("Info.plist"), atomically: true))
        let archive = folder.appendingPathComponent("AUV.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--keepParent", folder.appendingPathComponent("made/AUV.app").path, archive.path]
        try zip.run()
        zip.waitUntilExit()
        return archive
    }

    @Test("Nothing is put in place that isn't what was promised or isn't signed by the developer")
    func genuine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("auv-update-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try archive(in: folder, version: "1.0.8", build: "2027010203")
        func release(_ version: String = "1.0.8", build: Int? = 2_027_010_203, sum: String? = nil) throws -> AUVRelease {
            AUVRelease(version: version, build: build, archive: file, sha256: try sum ?? AUVUpdateWork.checksum(of: file), size: 1)
        }
        let good = try release()
        let app = try AUVUpdateWork.unpack(file, for: good, newerThan: 1) { _ in true }
        #expect(FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/Info.plist").path))
        #expect(throws: AUVUpdateError.notGenuine) { try AUVUpdateWork.unpack(file, for: good, newerThan: 1) }
        #expect(throws: AUVUpdateError.notGenuine) { try AUVUpdateWork.unpack(file, for: good, newerThan: 2_027_010_203) { _ in true } }
        for wrong in [try release(sum: Self.sum), try release("1.0.9"), try release(build: 2_027_010_204)] {
            #expect(throws: AUVUpdateError.notGenuine) { try AUVUpdateWork.unpack(file, for: wrong, newerThan: 1) { _ in true } }
        }
        // One step: the old app is there until the new one is.
        let old = folder.appendingPathComponent("AUV.app")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        #expect(AUVUpdateWork.replace(old, with: app))
        #expect(FileManager.default.fileExists(atPath: old.appendingPathComponent("Contents/Info.plist").path))
        #expect(!FileManager.default.fileExists(atPath: app.path))
    }

    @Test("A released AUV carries the marks an update asks for; another developer's app doesn't",
          .enabled(if: ProcessInfo.processInfo.environment["AUV_RELEASED_APP"] != nil))
    func marks() throws {
        #expect(AUVUpdateWork.isGenuine(URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["AUV_RELEASED_APP"]))))
        #expect(!AUVUpdateWork.isGenuine(URL(fileURLWithPath: "/System/Applications/Calculator.app")))
    }
}
