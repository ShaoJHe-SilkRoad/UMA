import AppKit
@testable import CodexUsageUI
import Foundation
import Testing

@Suite("Install notice")
struct AUVInstallNoticeTests {
    @Test("Where AUV runs from decides the notice")
    func location() {
        let home = "/Users/someone"
        #expect(AUVInstallPlace.location(bundlePath: "/Applications/UMA.app", homeDirectory: home,
                                          isOnReadOnlyVolume: false) == .applications)
        #expect(AUVInstallPlace.location(bundlePath: "\(home)/Applications/UMA.app", homeDirectory: home,
                                          isOnReadOnlyVolume: false) == .applications)
        #expect(AUVInstallPlace.location(bundlePath: "/Volumes/AUV 0.18.9/UMA.app", homeDirectory: home,
                                          isOnReadOnlyVolume: true) == .diskImageOrTemporary)
        #expect(AUVInstallPlace.location(
            bundlePath: "/private/var/folders/x/T/AppTranslocation/ABC/d/UMA.app", homeDirectory: home,
            isOnReadOnlyVolume: false) == .diskImageOrTemporary)
        // A development build or a copy left in Downloads stays quiet.
        #expect(AUVInstallPlace.location(bundlePath: "\(home)/Downloads/UMA.app", homeDirectory: home,
                                          isOnReadOnlyVolume: false) == .elsewhere)
    }

    @Test("Installing raises no alert of AUV's own")
    func installsWithoutAlerts() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for file in ["Sources/CodexUsageUI/Services/AUVInstallNotice.swift", "Sources/CodexUsageMonitor/App/CodexUsageMonitorApp.swift",
                     "Sources/CodexUsageUI/Stores/AUVSetupGuide.swift", "Sources/CodexUsageUI/Stores/AUVSetupGuideLive.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            #expect(!source.contains("NSAlert") && !source.contains("runModal"), "\(file)")
        }
    }

    @Test("Five quick clicks play the welcome sound once")
    func welcomeTaps() {
        func run(_ times: [TimeInterval]) -> [Bool] {
            var taps = AUVWelcomeTapCounter()
            var results: [Bool] = []
            for time in times { results.append(taps.record(at: time)) }
            return results
        }
        #expect(run([0.0, 0.4, 0.8, 1.2, 1.6]) == [false, false, false, false, true])
        // The count starts over after a play.
        #expect(run([0.0, 0.4, 0.8, 1.2, 1.6, 1.8]) == [false, false, false, false, true, false])
        // A pause longer than the window starts the count over.
        #expect(run([0.0, 0.5, 1.0, 1.5, 4.0]) == [false, false, false, false, false])
    }

    @Test("Both welcome sounds are playable; English is the seven tones alone")
    @MainActor
    func welcomeSoundData() throws {
        let zh = try #require(NSSound(data: AUVWelcomeSoundData.zh))
        let en = try #require(NSSound(data: AUVWelcomeSoundData.en))
        // Seven tones at quarter = 80 run about 4 s with their ring-out; the
        // spoken greeting and the drum are not in the English sound.
        #expect(en.duration > 3.5 && en.duration < 5)
        #expect(zh.duration >= en.duration)
    }

    @Test("Wabi-Sabi and Brutalist have their own playable sounds in every language")
    @MainActor
    func themedWelcomeSounds() throws {
        let wabi = try #require(NSSound(data: AUVWelcomeSoundData.wabiSabi))
        let brut = try #require(NSSound(data: AUVWelcomeSoundData.brutalist))
        // Seven tones at quarter = 66 plus a small room; six notes at quarter = 126.
        #expect(wabi.duration > 5.5 && wabi.duration < 8)
        #expect(brut.duration > 3.5 && brut.duration < 5.5)
        for language in [AppLanguage.simplifiedChinese, .english] {
            #expect(AUVWelcomeSound.data(language, style: .wabiSabi) == AUVWelcomeSoundData.wabiSabi)
            #expect(AUVWelcomeSound.data(language, style: .brutalist) == AUVWelcomeSoundData.brutalist)
        }
        #expect(AUVWelcomeSound.data(.english, style: .standard) == AUVWelcomeSoundData.en)
        #expect(AUVWelcomeSound.data(.simplifiedChinese, style: .standard) == AUVWelcomeSoundData.zh)
    }

    @Test("Choosing a look plays one short note of its own; Brutalist is 40 % quieter")
    @MainActor
    func lookNotes() throws {
        for style in AUVWelcomeSound.Style.allCases {
            let note = try #require(NSSound(data: AUVWelcomeSound.note(style)))
            #expect(note.duration > 0.5 && note.duration < 3.5)
        }
        #expect(AUVWelcomeSound.volume(.brutalist) == 0.6 && AUVWelcomeSound.volume(.standard) == 1 && AUVWelcomeSound.volume(.wabiSabi) == 1)
    }

    @Test("The copy on the disk opens the AUV in Applications only once that is whole and not older")
    func diskCopyFindsTheInstalledOne() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("auv-disk-copy-\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let folders = [root.appendingPathComponent("a", isDirectory: true), root.appendingPathComponent("b", isDirectory: true)]
        func found(_ build: Int, isWhole: Bool = true) -> URL? { AUVDiskCopy.installed(atLeast: build, in: folders, isGenuine: { _ in isWhole }) }
        #expect(found(5) == nil)
        let app = folders[1].appendingPathComponent("AUV.app", isDirectory: true)
        try files.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        #expect(found(5) == nil, "still being copied")
        try (["CFBundleVersion": "5"] as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"))
        #expect(found(5, isWhole: false) == nil)
        #expect(found(5) == app && found(4) == app)
        #expect(found(6) == nil, "an old one is not what the person is installing")
    }

    @Test("AUV.app in Applications retires an old UMA.app of the same identity, and only that")
    func legacyCopies() {
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let user = URL(fileURLWithPath: "/Users/x/Applications", isDirectory: true)
        let folders = [system, user]
        let id = "com.silkrd.uma"
        let oldSystem = system.appendingPathComponent("UMA.app", isDirectory: true)
        let oldUser = user.appendingPathComponent("UMA.app", isDirectory: true)
        let ids = [oldSystem.path: id, oldUser.path: "someone.else"]
        let lookup: (URL) -> String? = { ids[$0.path] }

        #expect(AUVLegacyAppCleanup.legacyCopies(
            bundleURL: system.appendingPathComponent("AUV.app"), bundleIdentifier: id,
            applicationFolders: folders, identifierOf: lookup) == [oldSystem])
        // Still running as UMA.app, from a disk image, or from elsewhere: nothing moves.
        #expect(AUVLegacyAppCleanup.legacyCopies(
            bundleURL: oldSystem, bundleIdentifier: id,
            applicationFolders: folders, identifierOf: lookup).isEmpty)
        #expect(AUVLegacyAppCleanup.legacyCopies(
            bundleURL: URL(fileURLWithPath: "/Volumes/Agent Usage Viewer 1.0.3/AUV.app"), bundleIdentifier: id,
            applicationFolders: folders, identifierOf: lookup).isEmpty)
        #expect(AUVLegacyAppCleanup.legacyCopies(
            bundleURL: URL(fileURLWithPath: "/Users/x/Downloads/AUV.app"), bundleIdentifier: id,
            applicationFolders: folders, identifierOf: lookup).isEmpty)
    }
}
