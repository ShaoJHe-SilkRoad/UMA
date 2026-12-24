import AppKit
import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import Foundation
import SwiftUI
import Testing
@testable import CodexUsageUI

private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// A folder without a symlink in its path, which the mailbox insists on.
private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    let real = folder.path.hasPrefix("/var/") ? URL(fileURLWithPath: "/private" + folder.path) : folder
    let made = real.appendingPathComponent("auv-browser-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
    return made
}

@Suite("Putting AUV's part for Chrome in place")
struct ChromeCompanionInstallerTests {
    private func installer(in root: URL, runsFromApplications: Bool = true) throws -> ChromeCompanionInstaller {
        let app = root.appendingPathComponent("AUV.app")
        let bundled = app.appendingPathComponent(ChromeCompanionInstaller.bundledExtensionPath)
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        try Data(#"{"version":"1.0.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))
        let program = app.appendingPathComponent(ChromeCompanionInstaller.bridgeProgramPath)
        try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("program".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        return ChromeCompanionInstaller(
            bundledExtension: bundled, bridgeProgram: program,
            folder: ChromeBridgeFolder(root: root.appendingPathComponent("Support")),
            manifestDirectory: root.appendingPathComponent("Chrome/NativeMessagingHosts"),
            runsFromApplications: runsFromApplications
        )
    }

    @Test("Installing writes the extension and one file for Chrome, and brings an old extension up to date")
    func install() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let installer = try installer(in: root)
        #expect(!installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)
        #expect(installer.folder.installedExtensionVersion == "1.0.0")
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: installer.manifestFile)) as? [String: Any])
        #expect(manifest["path"] as? String == installer.bridgeProgram.path)
        #expect(manifest["name"] as? String == "com.silkrd.auv.chrome_bridge")
        #expect(manifest["type"] as? String == "stdio")
        #expect(manifest["allowed_origins"] as? [String] == ChromeBridgeContract.extensionOrigins)

        // The Finder's own file, there once the person has opened the folder.
        try Data("finder".utf8).write(to: installer.folder.extensionFolder.appendingPathComponent(".DS_Store"))
        #expect(installer.isInstalled)
        // A changed or missing file does count.
        let copied = installer.folder.extensionFolder.appendingPathComponent("manifest.json")
        try Data("changed".utf8).write(to: copied)
        #expect(!installer.isInstalled)
        try FileManager.default.removeItem(at: copied)
        #expect(!installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)

        // Another program's file in the same folder is not touched.
        let other = installer.manifestDirectory.appendingPathComponent("com.example.other.json")
        try Data("other".utf8).write(to: other)
        try Data(#"{"version":"1.0.1"}"#.utf8)
            .write(to: installer.bundledExtension.appendingPathComponent("manifest.json"))
        #expect(!installer.isInstalled)
        try installer.install()
        #expect(installer.folder.installedExtensionVersion == "1.0.1")
        #expect(try FileManager.default.contentsOfDirectory(atPath: installer.folder.root.path)
            == [ChromeBridgeContract.extensionFolderName])

        installer.disconnect()
        #expect(!installer.isInstalled)
        #expect(try Data(contentsOf: other) == Data("other".utf8))
        #expect(installer.folder.installedExtensionVersion == "1.0.1")
    }

    @Test("Nothing is written when AUV runs from a temporary place or carries no extension")
    func refuses() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let translocated = try installer(in: root, runsFromApplications: false)
        #expect(throws: ChromeCompanionInstallError.appNotInApplications) { try translocated.install() }
        try FileManager.default.removeItem(at: translocated.bundledExtension)
        #expect(throws: ChromeCompanionInstallError.notBundled) { try translocated.install() }
        #expect(!FileManager.default.fileExists(atPath: translocated.manifestDirectory.path))
    }

    @Test("The assembled extension has every file it names")
    func assembled() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let made = root.appendingPathComponent("extension")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-B", repository.appendingPathComponent("script/chrome_extension.py").path, repository.path, made.path]
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(ChromeBridgeFolder.extensionVersion(in: made) == ChromeBridgeContract.companionVersion)
        let shared = try FileManager.default.contentsOfDirectory(atPath: made.appendingPathComponent("Shared").path)
        for name in shared {
            #expect(try Data(contentsOf: made.appendingPathComponent("Shared/\(name)"))
                == Data(contentsOf: repository.appendingPathComponent("BrowserExtension/Shared/\(name)")))
        }
        #expect(shared.count == 9)
    }

    @Test("The store's package is the same extension without its key, and always the same bytes")
    func storePackage() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        func run(_ program: String, _ arguments: [String]) throws -> Data {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: program)
            process.arguments = arguments
            process.standardOutput = output
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            return data
        }
        let script = repository.appendingPathComponent("script/chrome_extension.py").path
        let packages = ["one.zip", "two.zip"].map { root.appendingPathComponent($0) }
        for package in packages { _ = try run("/usr/bin/python3", ["-B", script, "--store", repository.path, package.path]) }
        #expect(try Data(contentsOf: packages[0]) == Data(contentsOf: packages[1]))
        let manifest = try #require(JSONSerialization.jsonObject(
            with: run("/usr/bin/unzip", ["-p", packages[0].path, "manifest.json"])) as? [String: Any])
        #expect(manifest["key"] == nil && manifest["version"] as? String == ChromeBridgeContract.companionVersion)
        // The store's own limit for the summary.
        for language in ["en", "zh_CN"] {
            let messages = try #require(JSONSerialization.jsonObject(
                with: run("/usr/bin/unzip", ["-p", packages[0].path, "_locales/\(language)/messages.json"])) as? [String: [String: String]])
            let summary = try #require(messages["description"]?["message"])
            #expect(!summary.isEmpty && summary.count <= 132)
        }
    }
}

@MainActor
@Suite("Choosing the browser", .serialized)
struct UsageBrowserModelTests {
    private func model(_ name: String, running: Bool = false) -> (UsageBrowserModel, UserDefaults) {
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (UsageBrowserModel(defaults: defaults, chromeIsInstalled: { true }, chromeIsRunning: { running }), defaults)
    }

    @Test("Safari until the person chooses, and Chrome only where AUV carries it")
    func choice() {
        let (model, defaults) = model("auv.tests.browser.choice")
        #expect(model.browser == .safari)
        #expect(!model.offersChrome)
        model.choose(.chrome)
        #expect(model.browser == .safari)
        #expect(defaults.string(forKey: UsageBrowser.preferenceKey) == nil)
    }

    @Test("The connection follows the choice before anything is read, and going back removes Chrome's file")
    func follows() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("AUV.app")
        let bundled = app.appendingPathComponent(ChromeCompanionInstaller.bundledExtensionPath)
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        try Data(#"{"version":"1.0.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))
        let installer = ChromeCompanionInstaller(
            bundledExtension: bundled, bridgeProgram: URL(fileURLWithPath: "/usr/bin/true"),
            folder: ChromeBridgeFolder(root: root.appendingPathComponent("Support")),
            manifestDirectory: root.appendingPathComponent("Hosts"), runsFromApplications: true
        )
        let (model, defaults) = model("auv.tests.browser.follow", running: true)
        var events: [String] = []
        model.browserChanged = { events.append("to \($0.rawValue)") }
        model.refreshAll = { events.append("read") }
        model.start(installer)
        #expect(!FileManager.default.fileExists(atPath: installer.manifestFile.path))
        model.choose(.chrome)
        await model.follow?.value
        #expect(events == ["to chrome"])
        #expect(model.chrome.prepared && !model.chrome.connected && !model.chrome.canRead)
        #expect(defaults.string(forKey: UsageBrowser.preferenceKey) == "chrome")
        model.choose(.safari)
        await model.follow?.value
        #expect(events == ["to chrome", "to safari", "read"])
        #expect(!FileManager.default.fileExists(atPath: installer.manifestFile.path))
    }

    @Test("Each step is next until it is done")
    func steps() {
        typealias Step = UsageBrowserModel.ChromeStep
        let page = URL(string: "https://gemini.google.com/usage")!
        func next(_ setup: UsageBrowserModel.ChromeSetup, _ signIn: UsageBrowserModel.Site.SignIn = .unknown) -> Step? {
            ChromeSetupChecklist.nextStep(setup, sites: [.init(agent: .gemini, page: page, signIn: signIn)])
        }
        var setup = UsageBrowserModel.ChromeSetup()
        #expect(next(setup) == .connect)
        setup.prepared = true
        #expect(next(setup) == .loadExtension)
        setup.chromeRunning = true
        setup.connected = true
        #expect(next(setup) == .signIn)
        #expect(next(setup, .signedOut) == .signIn)
        #expect(next(setup, .signedIn) == nil)
        // Chrome was quit: what the extension did before still counts.
        setup.connected = false
        setup.connectedBefore = true
        #expect(next(setup, .signedIn) == .loadExtension)
        setup.chromeRunning = false
        #expect(next(setup, .signedIn) == nil)
    }

    @Test("The choice is kept, and what Chrome's extension did before counts")
    func choiceAndHelper() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("AUV.app")
        let bundled = app.appendingPathComponent(ChromeCompanionInstaller.bundledExtensionPath)
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        try Data(#"{"version":"1.0.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))
        let folder = ChromeBridgeFolder(root: root.appendingPathComponent("Support"))
        var running = true
        var time = Date(timeIntervalSince1970: 1_000)
        let name = "auv.tests.browser.shared"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let model = UsageBrowserModel(
            defaults: defaults, chromeIsInstalled: { true }, chromeIsRunning: { running }, now: { time }
        )
        // An AUV without the extension offers only Safari.
        model.choose(.chrome)
        #expect(model.browser == .safari && !model.offersChrome)
        model.start(ChromeCompanionInstaller(
            bundledExtension: bundled, bridgeProgram: URL(fileURLWithPath: "/usr/bin/true"), folder: folder,
            manifestDirectory: root.appendingPathComponent("Hosts"), runsFromApplications: true
        ))
        #expect(model.offersChrome && model.browser == .safari)
        model.choose(.chrome)
        await model.follow?.value
        #expect(model.browser == .chrome && !model.chrome.isSetUp)
        #expect(defaults.string(forKey: UsageBrowser.preferenceKey) == "chrome")
        // The mark the extension's icon goes by.
        #expect(folder.isInUse)

        folder.noteExtension(version: "1.0.0")
        running = false
        model.refresh()
        #expect(!model.chrome.silent && model.chrome.isSetUp)
        running = true
        model.refresh()
        #expect(!model.chrome.silent && model.chrome.isSetUp)
        time += 20
        model.refresh()
        #expect(model.chrome.silent && !model.chrome.isSetUp)
        model.choose(.safari)
        await model.follow?.value
        #expect(!folder.isInUse && model.browser == .safari)
    }

    @Test("The main window speaks up only for Chrome, and only when an agent needs it")
    func notices() {
        func notice(_ setup: UsageBrowserModel.ChromeSetup, browser: UsageBrowser = .chrome,
                    reads: Bool = true, blocked: [String] = []) -> ChromeNoticeView.Notice? {
            ChromeNoticeView.notice(browser: browser, setup: setup, readsAnything: reads, blockedSites: blocked)
        }
        var setup = UsageBrowserModel.ChromeSetup()
        #expect(notice(setup, browser: .safari) == nil)
        #expect(notice(setup, reads: false) == nil)
        #expect(notice(setup) == .setUp(.connect))
        setup.prepared = true
        #expect(notice(setup) == .setUp(.loadExtension))
        setup.connectedBefore = true
        #expect(notice(setup) == nil)
        setup.silent = true
        #expect(notice(setup) == .extensionSilent)
        setup.silent = false
        #expect(notice(setup, blocked: ["claude.ai"]) == .allowSites(["claude.ai"]))
    }

    @Test("Chrome is asked about in its own words, and never asked to restart")
    func prompt() {
        let text = ClaudeSafariPromptCopy.text(for: .launch, language: .simplifiedChinese, browser: .chrome)
        #expect(text.title.contains("Chrome") && !text.body.contains("Safari"))
        #expect(ClaudeSafariPromptCopy.text(for: .launch, language: .english).title.contains("Safari"))
    }
}

@Suite("Reading through the chosen browser")
struct BrowserConnectionTests {
    private func unusedSafari(_ root: URL) -> BrowserBridgeConnection {
        BrowserBridgeConnection(
            browser: .safari,
            client: ClaudeSafariHostIPCClient(endpoint: .init(rootDirectoryPath: root.appendingPathComponent("Safari").path)),
            generation: UUID().uuidString.lowercased(),
            ready: { .hostUnavailable },
            hasWindowOnCurrentDesktop: { true }
        )
    }

    @Test("Chrome closed, or without the extension, ends a check and a read at once and says which")
    func unavailable() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = ChromeBridgeFolder(root: root.appendingPathComponent("Chrome"))
        for (runs, verification, dispatch) in [
            (false, ClaudeBrowserCompanionVerification.browserUnavailable, ClaudeBrowserAutomaticDispatchResult.browserUnavailable),
            (true, .disabled, .companionUnavailable),
        ] {
            let adapter = ClaudeSafariHostClientAdapter(
                safari: unusedSafari(root),
                chrome: { .chrome(folder: folder, connectDeadline: .milliseconds(50), browserRuns: { runs }) },
                browser: .chrome
            )
            #expect(await adapter.verify() == verification)
            #expect(await adapter.submit(requestID: UUID().uuidString, oneShot: false, provider: .gemini) == dispatch)
            await adapter.stop()
        }
    }

    @Test("Changing the browser changes whose helper is asked")
    func switching() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = ChromeBridgeFolder(root: root.appendingPathComponent("Chrome"))
        let adapter = ClaudeSafariHostClientAdapter(
            safari: unusedSafari(root),
            chrome: { .chrome(folder: folder, browserRuns: { false }) },
            browser: .safari
        )
        #expect(await adapter.verify() == .unavailable)
        await adapter.use(.chrome)
        #expect(await adapter.verify() == .browserUnavailable)
        await adapter.use(.safari)
        #expect(await adapter.verify() == .unavailable)
        await adapter.stop()
    }
}

/// The built bridge program between the real adapter and a stand-in for
/// Chrome's extension on its pipes.
private final class ExtensionOnPipes: @unchecked Sendable {
    static let program = repository.appendingPathComponent(".build/debug/AUVChromeBridge")
    private let process = Process()
    private let toBridge = Pipe()
    private let fromBridge = Pipe()

    init(home: URL, answer: @escaping @Sendable ([String: Any]) -> [String: Any]?) throws {
        process.executableURL = Self.program
        process.arguments = [ChromeBridgeContract.extensionOrigin]
        process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path]
        process.standardInput = toBridge
        process.standardOutput = fromBridge
        try process.run()
        say(["kind": "auvCompanionHello", "schemaVersion": 1,
             "companionVersion": ChromeBridgeContract.companionVersion,
             "runtimeGenerationID": ChromeBridgeContract.runtimeGenerationID])
        Thread.detachNewThread { [self] in
            while let message = hear() {
                if let reply = answer(message) { say(reply) }
            }
        }
    }
    func say(_ message: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: message),
              let frame = try? ClaudeBrowserNativeMessagingFrame.encode(body) else { return }
        try? toBridge.fileHandleForWriting.write(contentsOf: frame)
    }
    private func hear() -> [String: Any]? {
        guard let head = try? fromBridge.fileHandleForReading.read(upToCount: 4), head.count == 4 else { return nil }
        let length = head.enumerated().reduce(0) { $0 + Int($1.element) << (8 * $1.offset) }
        guard let body = try? fromBridge.fileHandleForReading.read(upToCount: length) else { return nil }
        return try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    }
    func leave() {
        // Ended, not only its pipe closed: a process another test starts at
        // this moment may hold a copy of the pipe.
        process.terminate()
        process.waitUntilExit()
    }
}

private actor Figures {
    private(set) var claude: [Int] = []
    func note(_ value: Int) { claude.append(value) }
}

@Suite("From AUV to Chrome and back")
struct ChromeRoundTripTests {
    @Test("A check and a Claude read go through the bridge program, and Chrome's leaving is noticed",
          .enabled(if: FileManager.default.isExecutableFile(atPath: ExtensionOnPipes.program.path)), .timeLimit(.minutes(1)))
    func roundTrip() async throws {
        // Not in the temporary folder: the bridge program sees that one
        // through the symlink /var, which the mailbox refuses.
        let home = repository.appendingPathComponent(".build/auv-chrome-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = ChromeBridgeFolder(root: home.appendingPathComponent("Library/Application Support/AUV Chrome Bridge"))
        let chrome = try ExtensionOnPipes(home: home) { message in
            guard let id = message["requestID"] as? String else { return nil }
            if message["command"] as? String == "umaClaudeRuntimeQualification" {
                return ["kind": "auvCompanionReady", "schemaVersion": 1, "requestID": id,
                        "companionVersion": ChromeBridgeContract.companionVersion,
                        "runtimeGenerationID": ChromeBridgeContract.runtimeGenerationID]
            }
            guard message["provider"] as? String == "claude" else { return nil }
            let time = ISO8601DateFormatter.string(from: .now, timeZone: .gmt, formatOptions: [.withInternetDateTime, .withFractionalSeconds])
            let window: (Int) -> [String: Any] = { ["usedPercentage": $0, "resetAt": NSNull()] }
            return [
                "kind": "claudeBrowserTerminalPacket", "schemaVersion": 2, "sourceID": "claude-browser-usage",
                "browserFamily": "chromium", "requestID": id, "targetRequestID": NSNull(),
                "runtimeGenerationID": ChromeBridgeContract.runtimeGenerationID, "status": "refreshCompleted",
                "occurredAt": time, "providerFailureReason": NSNull(),
                "observation": [
                    "kind": "claudeUsageObservation", "schemaVersion": 2, "sourceID": "claude-browser-usage",
                    "browserFamily": "chromium", "routeState": "verifiedUsage", "requestID": id,
                    "observationID": UUID().uuidString.lowercased(),
                    "observation": ["fiveHour": window(8), "weeklyAllModels": window(41), "modelSpecificWeekly": NSNull(),
                                    "observedAt": time, "extractorSchemaVersion": 2, "sourceLayoutVersion": 1],
                ] as [String: Any],
            ]
        }
        let adapter = ClaudeSafariHostClientAdapter(
            safari: BrowserBridgeConnection(
                browser: .safari,
                client: ClaudeSafariHostIPCClient(endpoint: .init(rootDirectoryPath: home.appendingPathComponent("Safari").path)),
                generation: UUID().uuidString.lowercased(), ready: { .hostUnavailable }, hasWindowOnCurrentDesktop: { true }
            ),
            chrome: { .chrome(folder: folder, browserRuns: { true }) },
            browser: .chrome
        )
        let figures = Figures()
        #expect(await adapter.start { message in
            if case let .observation(.success(envelope)) = message, let used = envelope.observation.fiveHour?.usedPercentage {
                await figures.note(Int(used))
            }
        })
        for _ in 0..<100 where !folder.isConnected { try await Task.sleep(for: .milliseconds(50)) }
        #expect(await adapter.verify() == .verified)
        #expect(folder.lastSeenExtensionVersion == ChromeBridgeContract.companionVersion)
        #expect(await adapter.submit(requestID: UUID().uuidString.lowercased(), oneShot: false, provider: .claude) == .dispatched)
        for _ in 0..<100 where await figures.claude.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(await figures.claude == [8])
        chrome.leave()
        #expect(!folder.isConnected)
        await adapter.stop()
    }
}

@MainActor
@Suite("Pictures of the Chrome setup")
struct UsageBrowserPictureTests {
    /// Set AUV_PICTURES to a folder to look at them.
    @Test("Every state draws") func draw() throws {
        let page = URL(string: "https://claude.ai/login")!
        let gemini = URL(string: "https://gemini.google.com/usage")!
        let sites: [UsageBrowserModel.Site] = [
            .init(agent: .claude, page: page, signIn: .signedIn),
            .init(agent: .gemini, page: gemini, signIn: .signedOut),
            .init(agent: .grok, page: WebPageAgent.grok.pageURL, signIn: .unknown),
        ]
        var load = UsageBrowserModel.ChromeSetup(); load.prepared = true; load.chromeRunning = true
        var signIn = load; signIn.connected = true; signIn.connectedBefore = true
        var silent = signIn; silent.connected = false; silent.silent = true
        for (language, tag) in [(AppLanguage.simplifiedChinese, "zh"), (.english, "en")] {
            for (name, setup) in [("connect", .init()), ("load", load), ("signin", signIn), ("silent", silent)] {
                let model = UsageBrowserModel.showing(.chrome, setup, sites: sites)
                let view = VStack(spacing: 0) {
                    ChromeNoticeView(model: model, health: SafariHelperHealth(), language: language)
                    Form {
                        UsageBrowserPane(model: model, language: language)
                    }.formStyle(.grouped)
                }
                .frame(width: 620, height: 470)
                let host = NSHostingView(rootView: view)
                host.frame = NSRect(x: 0, y: 0, width: 620, height: 470)
                let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                #expect(png.count > 5_000)
                if let folder = ProcessInfo.processInfo.environment["AUV_PICTURES"] {
                    try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("chrome-\(name)-\(tag).png"))
                }
            }
        }
    }
}
