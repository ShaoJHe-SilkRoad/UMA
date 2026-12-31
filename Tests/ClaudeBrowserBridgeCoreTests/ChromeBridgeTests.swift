import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import Foundation
import Testing
@testable import AUVChromeBridgeCore

private let generation = ChromeBridgeContract.runtimeGenerationID
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private final class Harness {
    var commands: [[String: Any]] = []
    var answers: [ClaudeSafariHostIPCResponse] = []
    var accepted = 0
    var seen: [String] = []
    var traces: [String] = []
    var timers: [(seconds: TimeInterval, run: () -> Void, live: Bool)] = []
    var installed: String? = ChromeBridgeContract.companionVersion
    private(set) var session: ChromeBridgeSession!

    init(connected: Bool = true, source: ChromeBridgeContract.Source = .folder) {
        session = ChromeBridgeSession(source: source, output: .init(
            toExtension: { [unowned self] in commands.append((try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] ?? [:]) },
            toAUV: { [unowned self] in answers.append($0) },
            extensionAccepted: { [unowned self] in accepted += 1 },
            extensionSeen: { [unowned self] in seen.append($0) },
            trace: { [unowned self] in traces.append($0) },
            after: { [unowned self] seconds, run in
                timers.append((seconds, run, true))
                let index = timers.count - 1
                return { [unowned self] in timers[index].live = false }
            },
            installedExtensionVersion: { [unowned self] in installed }
        ))
        if connected { hello(ChromeBridgeContract.companionVersion) }
    }
    func hello(_ version: String) {
        say(["kind": "auvCompanionHello", "schemaVersion": 1, "companionVersion": version, "runtimeGenerationID": generation])
    }
    func say(_ message: [String: Any]) {
        session.receive(fromExtension: try! JSONSerialization.data(withJSONObject: message))
    }
    func ask(
        _ operation: ClaudeSafariHostIPCOperation, provider: BrowserUsageProvider? = nil, target: String? = nil,
        placement: ClaudeSafariHostIPCProviderPlacement? = nil, generation id: String = generation
    ) -> String {
        let request = ClaudeSafariHostIPCRequest(
            runtimeGenerationID: id, operation: operation, targetRequestID: target, providerPlacement: placement, provider: provider
        )
        session.receive(request)
        return request.requestID
    }
    func terminal(
        _ id: String, _ status: String, target: String? = nil, reason: String? = nil,
        family: String = "chromium", more: [String: Any] = [:]
    ) {
        var packet: [String: Any] = [
            "kind": "claudeBrowserTerminalPacket", "schemaVersion": 2, "sourceID": "claude-browser-usage",
            "browserFamily": family, "requestID": id, "targetRequestID": target ?? NSNull(),
            "runtimeGenerationID": generation, "status": status, "occurredAt": "2026-12-22T09:00:00.000Z",
            "observation": NSNull(), "providerFailureReason": reason ?? NSNull(),
        ]
        more.forEach { packet[$0.key] = $0.value }
        say(packet)
    }
    func expire(_ seconds: TimeInterval) {
        // As a real clock would: one that ends on its own is over.
        for index in timers.indices where timers[index].live && timers[index].seconds == seconds { timers[index].run() }
    }
    static func grokFigures(_ id: String) -> [String: Any] {
        ["grokObservation": [
            "kind": "grokUsageObservation", "schemaVersion": 1, "sourceID": "grok-browser-usage",
            "browserFamily": "chromium", "routeState": "verifiedUsage", "requestID": id,
            "observationID": UUID().uuidString.lowercased(),
            "observation": [
                "buckets": [["bucketID": "weekly", "period": "weekly", "usedPercentage": 12.5, "resetAt": NSNull()]],
                "planLabel": NSNull(), "observedAt": "2026-12-22T09:00:00.000Z",
                "extractorSchemaVersion": 1, "sourceLayoutVersion": 1,
            ],
        ]]
    }
}

@Suite("Chrome bridge")
struct ChromeBridgeTests {
    @Test("The contract matches the extension that ships")
    func contractMatchesExtension() throws {
        let folder = repository.appendingPathComponent("BrowserExtension/Chrome")
        #expect(ChromeBridgeFolder.extensionVersion(in: folder) == ChromeBridgeContract.companionVersion)
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) as? [String: Any])
        #expect(manifest["permissions"] as? [String] == ["nativeMessaging", "storage", "alarms", "offscreen"])
        let loader = try String(contentsOf: folder.appendingPathComponent("background-loader.js"), encoding: .utf8)
        for value in [ChromeBridgeContract.nativeHostName, ChromeBridgeContract.companionVersion, generation] {
            #expect(loader.contains("\"\(value)\""))
        }
        // The same pages and page scripts as the Safari extension.
        let safari = try #require(JSONSerialization.jsonObject(with: Data(contentsOf:
            repository.appendingPathComponent("BrowserExtension/Safari/manifest.json"))) as? [String: Any])
        #expect((manifest["content_scripts"] as? NSArray) == (safari["content_scripts"] as? NSArray))
    }

    @Test("The extension is told whether AUV uses it: once accepted, and only when it changes")
    func use() throws {
        let bridge = Harness(connected: false)
        bridge.session.note(inUse: true)
        #expect(bridge.commands.isEmpty)
        bridge.hello(ChromeBridgeContract.companionVersion)
        for inUse in [false, false, true, true, false] { bridge.session.note(inUse: inUse) }
        #expect(bridge.commands.map { $0["inUse"] as? Bool } == [false, true, false])
        #expect(bridge.commands.allSatisfy { $0["kind"] as? String == "auvCompanionUse" && $0.count == 3 })

        let folder = ChromeBridgeFolder(root: FileManager.default.temporaryDirectory.appendingPathComponent("auv-use-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: folder.root) }
        #expect(!folder.isInUse)
        var mark = folder.markInUse()
        #expect(mark != nil && folder.isInUse && folder.markInUse() == nil && !folder.isConnected)
        mark = nil
        #expect(!folder.isInUse)
    }

    @Test("The companion's own checks pass")
    func companionChecks() throws {
        let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first(where: FileManager.default.isExecutableFile)
        guard let node else { return }
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: node)
        process.arguments = [repository.appendingPathComponent("script/test_chrome_companion.mjs").path]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(text)")
    }

    @Test("Requests are taken only once an extension of this release has reported in")
    func helloGate() {
        let old = Harness(connected: false)
        old.installed = "0.9.0"
        old.hello("0.9.0")
        #expect(old.accepted == 0 && old.seen == ["0.9.0"] && old.commands.isEmpty)
        // AUV has since put its release into the folder: the next ping reloads it.
        old.installed = ChromeBridgeContract.companionVersion
        old.say(["kind": "auvCompanionPing", "schemaVersion": 1, "pingID": UUID().uuidString.lowercased()])
        #expect(old.commands.map { $0["kind"] as? String } == ["auvCompanionPong", "auvCompanionCommand"])
        #expect(old.commands.last?["command"] as? String == "umaClaudeReloadCompanion")
        let current = Harness()
        current.hello(ChromeBridgeContract.companionVersion)
        #expect(current.accepted == 1)
    }

    @Test("The store's copy may be ahead of AUV, never behind, and is asked to update by itself")
    func storeCopy() throws {
        let ahead = Harness(connected: false, source: .store)
        ahead.hello("99.0.10")
        #expect(ahead.accepted == 1 && ahead.commands.isEmpty)
        let id = ahead.ask(.verifyCompanion)
        ahead.say(["kind": "auvCompanionReady", "schemaVersion": 1, "requestID": id,
                   "companionVersion": "99.0.10", "runtimeGenerationID": generation])
        #expect(ahead.answers.last?.outcome == .companionVerified)

        // The store's copy waits for a review, so an older one still works.
        let waiting = Harness(connected: false, source: .store)
        waiting.hello(ChromeBridgeContract.oldestStoreVersion)
        #expect(waiting.accepted == 1 && waiting.commands.isEmpty)

        let behind = Harness(connected: false, source: .store)
        behind.installed = nil
        behind.hello("1.2.9")
        #expect(behind.accepted == 0)
        #expect(behind.commands.last?["command"] as? String == "umaClaudeReloadCompanion")

        // AUV's own folder holds exactly AUV's release.
        let folder = Harness(connected: false)
        folder.hello("99.0.10")
        #expect(folder.accepted == 0)

        typealias Contract = ChromeBridgeContract
        let store = String(repeating: "a", count: 32)
        #expect(Contract.source(ofOrigin: Contract.extensionOrigin, store: store) == .folder)
        #expect(Contract.source(ofOrigin: "chrome-extension://\(store)/", store: store) == .store)
        #expect(Contract.source(ofOrigin: "chrome-extension://\(store)/", store: nil) == nil)
        #expect(Contract.source(ofOrigin: nil, store: store) == nil)
        // Chrome's IDs are 32 letters from a to p.
        let storeID = try #require(Contract.storeExtensionIdentifier)
        #expect(storeID.count == 32 && storeID.allSatisfy { ("a"..."p").contains($0) } && storeID != Contract.extensionIdentifier)
        #expect(Contract.extensionOrigins == [Contract.extensionOrigin, "chrome-extension://\(storeID)/"])
        #expect(Contract.source(ofOrigin: "chrome-extension://\(storeID)/") == .store)
    }

    @Test("A check is answered with a descriptor AUV accepts, and fails when the extension is silent")
    func check() throws {
        let harness = Harness()
        let id = harness.ask(.verifyCompanion)
        #expect(harness.commands.last?["command"] as? String == "umaClaudeRuntimeQualification")
        harness.say(["kind": "auvCompanionReady", "schemaVersion": 1, "requestID": id,
                     "companionVersion": ChromeBridgeContract.companionVersion, "runtimeGenerationID": generation])
        let answer = try #require(harness.answers.first)
        #expect(answer.outcome == .companionVerified && answer.requestID == id && answer.isStructurallyValid)
        #expect(harness.session.isIdle && harness.timers.allSatisfy { !$0.live })
        _ = harness.ask(.verifyCompanion)
        harness.expire(ChromeBridgeSession.checkLimit)
        #expect(harness.answers.last?.failureReason == .extensionBackgroundNotAcknowledged)
    }

    @Test("A read asks for its page and passes the figures on")
    func read() throws {
        let harness = Harness()
        let id = harness.ask(.accuracySync, provider: .grok, placement: .temporaryWindow)
        #expect(harness.commands.last?["provider"] as? String == "grok")
        #expect(harness.commands.last?["placement"] as? String == "temporaryWindow")
        harness.say(["kind": "claudeBrowserAutomationEvent", "schemaVersion": 2, "sourceID": "claude-browser-usage",
                     "browserFamily": "chromium", "requestID": id, "status": "refreshStarted", "occurredAt": "2026-12-22T09:00:00.000Z"])
        #expect(harness.answers.isEmpty)
        harness.terminal(id, "refreshCompleted", more: Harness.grokFigures(id))
        let answer = try #require(harness.answers.first)
        #expect(answer.outcome == .completed && answer.isStructurallyValid)
        #expect(answer.grokObservation?.observation.buckets.first?.usedPercentage == 12.5)
        #expect(answer.automationEvent?.browserFamily == .chromium)
        // A second copy of the same answer changes nothing.
        harness.terminal(id, "refreshCompleted", more: Harness.grokFigures(id))
        #expect(harness.answers.count == 1)
    }

    @Test("Figures of another page, of another browser or for another read are not passed on")
    func foreignFigures() {
        let harness = Harness()
        let id = harness.ask(.accuracySync)
        #expect(harness.commands.last?["provider"] as? String == "claude")
        harness.terminal(id, "refreshCompleted", family: "safari", more: Harness.grokFigures(id))
        let other = UUID().uuidString.lowercased()
        harness.terminal(other, "refreshCompleted", more: Harness.grokFigures(other))
        #expect(harness.answers.isEmpty)
        harness.terminal(id, "refreshCompleted", more: Harness.grokFigures(id))
        #expect(harness.answers.map(\.failureReason) == [.protocolMismatch])
    }

    @Test("A read that could not finish says why")
    func failures() {
        let harness = Harness()
        let signIn = harness.ask(.automaticRefresh, provider: .gemini)
        harness.terminal(signIn, "signInRequired", reason: "PROVIDER_SESSION_UNAVAILABLE")
        #expect(harness.answers.last?.automationEvent?.status == .signInRequired)
        #expect(harness.answers.last?.providerFailureReason == .providerSessionUnavailable)
        let busy = harness.ask(.automaticRefresh)
        #expect(harness.ask(.automaticRefresh) != busy)
        #expect(harness.answers.last?.failureReason == .requestInFlight)
        harness.expire(ChromeBridgeSession.readLimit)
        #expect(harness.commands.last?["command"] as? String == "umaClaudeCloseOwnedUsageTab")
        #expect(harness.commands.last?["targetRequestID"] as? String == busy)
        #expect(harness.answers.last?.failureReason == .providerOperationTimedOut)
        _ = harness.ask(.automaticRefresh, generation: UUID().uuidString)
        #expect(harness.answers.last?.failureReason == .runtimeGenerationMismatch)
        _ = harness.ask(.automaticRefresh)
        harness.session.extensionLeft()
        #expect(harness.answers.last?.failureReason == .extensionUnavailable)
        #expect(harness.answers.allSatisfy(\.isStructurallyValid) && harness.session.isIdle)
    }

    @Test("A read called off is over, and the next of the same site waits for its tab to close")
    func close() {
        let harness = Harness()
        let read = harness.ask(.accuracySync)
        let close = harness.ask(.closeOwnedTab, target: read)
        #expect(harness.commands.last?["requestID"] as? String == close)
        let next = harness.ask(.accuracySync)
        #expect(harness.commands.last?["requestID"] as? String == close && harness.answers.isEmpty)
        harness.terminal(close, "ownedTabClosed", target: read)
        #expect(harness.answers.map(\.requestID) == [close])
        #expect(harness.answers.first?.isStructurallyValid == true)
        #expect(harness.commands.last?["requestID"] as? String == next)
        let late = harness.ask(.closeOwnedTab, target: next)
        harness.expire(ChromeBridgeSession.closeLimit)
        #expect(harness.answers.last?.requestID == late && harness.session.isIdle)
    }

    @Test("Three sites are read at once, beside a check; the same site twice, or a fourth, is refused")
    func readsSideBySide() {
        let harness = Harness()
        let ids = [BrowserUsageProvider.claude, .grok, .libtv].map { harness.ask(.accuracySync, provider: $0) }
        #expect(harness.commands.suffix(3).map { $0["requestID"] as? String } == ids)
        let check = harness.ask(.verifyCompanion)
        #expect(harness.commands.last?["requestID"] as? String == check && harness.answers.isEmpty)
        for provider in [BrowserUsageProvider.grok, .gemini] {
            let refused = harness.ask(.accuracySync, provider: provider)
            #expect(harness.answers.last?.requestID == refused && harness.answers.last?.failureReason == .requestInFlight)
        }
        harness.terminal(ids[1], "refreshCompleted", more: Harness.grokFigures(ids[1]))
        #expect(harness.answers.last?.requestID == ids[1] && harness.answers.last?.outcome == .completed)
        // One called off keeps its place until its tab is gone.
        let close = harness.ask(.closeOwnedTab, target: ids[2])
        let gemini = harness.ask(.accuracySync, provider: .gemini)
        #expect(harness.commands.last?["requestID"] as? String == gemini)
        let again = harness.ask(.accuracySync, provider: .libtv)
        #expect(harness.commands.last?["requestID"] as? String == gemini)
        harness.terminal(close, "ownedTabClosed", target: ids[2])
        #expect(harness.commands.last?["requestID"] as? String == again)
        harness.session.extensionLeft()
        #expect(Set(harness.answers.suffix(4).map(\.requestID)) == [ids[0], check, gemini, again])
        #expect(harness.session.isIdle && harness.timers.allSatisfy { !$0.live })
    }

    @Test("Only plain step names reach the log")
    func traces() {
        let harness = Harness()
        harness.say(["kind": "umaCompanionPageTraceV1", "trace": "provider=grok status=refreshCompleted steps=tabOpened+80,pageProven+900"])
        harness.say(["kind": "umaCompanionPageTraceV1", "trace": "https://claude.ai/chat/private"])
        #expect(harness.traces.count == 1)
    }

    @Test("Chrome's stream is split into messages however it arrives")
    func stream() throws {
        let one = try ClaudeBrowserNativeMessagingFrame.encode(Data("{\"a\":1}".utf8))
        let two = try ClaudeBrowserNativeMessagingFrame.encode(Data("{\"b\":2}".utf8))
        var stream = ChromeMessageStream()
        var got: [String] = []
        for byte in one + two { got += (stream.append(Data([byte])) ?? []).map { String(decoding: $0, as: UTF8.self) } }
        #expect(got == ["{\"a\":1}", "{\"b\":2}"])
        let both = stream.append(one + two)
        let tooLong = stream.append(Data([0xff, 0xff, 0xff, 0x7f]))
        var fresh = ChromeMessageStream()
        let empty = fresh.append(Data([0, 0, 0, 0]))
        #expect(both?.count == 2 && tooLong == nil && empty == nil)
    }

    @Test("The bridge counts as connected only while it holds its lock")
    func connection() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
            .appendingPathComponent("auv-chrome-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = ChromeBridgeFolder(root: root)
        #expect(!folder.isConnected && folder.lastSeenExtensionVersion == nil && folder.installedExtensionVersion == nil)
        folder.noteExtension(version: "0.9.0")
        #expect(folder.lastSeenExtensionVersion == "0.9.0" && !folder.isConnected)
        try folder.holdConnection()
        #expect(folder.isConnected && folder.isConnected)
        let mode = try FileManager.default.attributesOfItem(atPath: root.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }
}
