import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import Foundation
import Testing
@testable import CodexUsageUI

/// The shipped background page with several sites' reads under way, against
/// the stand-in for Safari in background-harness.js.
@Suite("Three sites at a time through the Safari companion")
struct SafariCompanionConcurrentReadTests {
    private struct Site {
        let provider: String
        let read: String
        let page: String
        let tab: Int
    }
    /// Tabs are numbered in the order they open.
    private static let sites = [
        Site(provider: "claude", read: "11111111-1111-4111-8111-111111111111", page: "https://claude.ai/new", tab: 71),
        Site(provider: "gemini", read: "22222222-2222-4222-8222-222222222222", page: "https://gemini.google.com/usage", tab: 72),
        Site(provider: "grok", read: "33333333-3333-4333-8333-333333333333", page: "https://grok.com/dashboard/usage", tab: 73),
        Site(provider: "jimeng", read: "44444444-4444-4444-8444-444444444444", page: "https://jimeng.jianying.com/ai-tool/home", tab: 74),
    ]
    private static let nonce = "uma-v2-\(String(repeating: "a", count: 43))"

    private func startedPage(_ count: Int = 3) throws -> CompanionPage {
        let page = try CompanionPage(packagedWithGemini: true)
        for site in Self.sites.prefix(count) { page.dispatchRead(site.read, provider: site.provider) }
        return page
    }
    private func prove(_ site: Site, in page: CompanionPage) {
        page.connectProvider(tabID: site.tab, url: site.page)
        page.providerSend(#"{ type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: "\#(Self.nonce)" }"#, from: site.tab)
        page.providerSend(message("umaClaudeProviderReadyV2", site), from: site.tab)
    }
    private func message(_ type: String, _ site: Site, _ more: String = "") -> String {
        "{ type: \"\(type)\", requestID: \"\(site.read)\", runtimeGenerationID: UMA_BROWSER_CONFIG.runtimeGenerationID\(more) }"
    }
    private func finish(_ site: Site, in page: CompanionPage) {
        let buckets = site.provider == "jimeng"
            ? #"[{ bucketID: "available", remainingCredits: 12000 }]"#
            : #"[{ bucketID: "\#(site.provider == "grok" ? "monthly" : "weekly")", period: "\#(site.provider == "grok" ? "monthly" : "weekly")", usedPercentage: 42, resetAt: null }]"#
        let figures = site.provider == "claude"
            ? "fiveHour: { usedPercentage: 25, resetAt: null }, weeklyAllModels: null, modelSpecificWeekly: null"
            : "buckets: \(buckets), planLabel: null"
        page.providerSend(message("umaClaudeProviderResultV2", site, """
        , status: "success", observation: { \(figures),
          observedAt: new Date().toISOString(), extractorSchemaVersion: \(site.provider == "claude" ? 2 : 1), sourceLayoutVersion: 1 }
        """), from: site.tab)
    }
    private func status(_ site: Site, in page: CompanionPage) -> String? {
        page.terminals.last { $0["requestID"] as? String == site.read }?["status"] as? String
    }

    @Test("Three open together, a fourth and a second of one site do not, and each brings its own figures")
    func threeAtOnce() throws {
        let page = try startedPage(4)
        #expect(page.createdURLs.count == 3)
        #expect(page.log.filter { $0 == "automation refreshStarted" }.count == 3)
        #expect(page.log.filter { $0 == "automation usageUnavailable" }.count == 1)
        page.dispatchRead(UUID().uuidString.lowercased(), provider: "gemini")
        #expect(page.createdURLs.count == 3)

        for site in Self.sites.prefix(3) { prove(site, in: page) }
        // Neither order nor another site's page mixes anything up.
        for site in [Self.sites[2], Self.sites[1]] {
            finish(site, in: page)
            #expect(status(site, in: page) == "refreshCompleted")
            let packet = try ClaudeBrowserTerminalPacketDecoder.decode(
                JSONSerialization.data(withJSONObject: #require(page.terminals.last)))
            #expect(packet.observedProvider?.rawValue == site.provider)
            #expect(page.log.contains("tabs.remove \(site.tab)"))
        }
        #expect(status(Self.sites[0], in: page) == nil)
        #expect(!page.log.contains("tabs.remove 71"))

        // A place is free: the fourth starts now, asked for again.
        page.dispatchRead(UUID().uuidString.lowercased(), provider: "jimeng")
        #expect(page.createdURLs.count == 4)
    }

    @Test("One read closed, silent, signed out or not allowed leaves the others reading")
    func independent() throws {
        // Closed by AUV.
        var page = try startedPage()
        for site in Self.sites.prefix(3) { prove(site, in: page) }
        let command = UUID().uuidString.lowercased()
        page.dispatch(#"{ command: "umaClaudeCloseOwnedUsageTab", requestID: "\#(command)", targetRequestID: "\#(Self.sites[1].read)" }"#)
        #expect(page.terminals.last?["status"] as? String == "ownedTabClosed")
        #expect(page.terminals.last?["targetRequestID"] as? String == Self.sites[1].read)
        #expect(page.log.filter { $0.hasPrefix("tabs.remove") } == ["tabs.remove 72"])
        finish(Self.sites[2], in: page)
        #expect(status(Self.sites[2], in: page) == "refreshCompleted")

        // Silent: only that one ends early.
        page = try startedPage()
        for site in Self.sites.prefix(3) { prove(site, in: page) }
        for _ in 0..<8 {
            page.advance(milliseconds: 1_000)
            for site in [Self.sites[0], Self.sites[2]] {
                page.providerSend(message("umaClaudeProviderAliveV2", site), from: site.tab)
            }
        }
        #expect(status(Self.sites[1], in: page) == "tabUnavailable")
        #expect(page.log.filter { $0.hasPrefix("tabs.remove") } == ["tabs.remove 72"])
        finish(Self.sites[2], in: page)
        #expect(status(Self.sites[2], in: page) == "refreshCompleted")

        // Signed out of claude.ai.
        page = try startedPage()
        page.signInPage(tabID: 71)
        #expect(status(Self.sites[0], in: page) == "signInRequired")
        prove(Self.sites[1], in: page)
        finish(Self.sites[1], in: page)
        #expect(status(Self.sites[1], in: page) == "refreshCompleted")

        // One site not allowed.
        page = try CompanionPage(packagedWithGemini: true)
        page.denyOrigin("https://claude.ai/new*")
        for site in Self.sites.prefix(3) { page.dispatchRead(site.read, provider: site.provider) }
        #expect(status(Self.sites[0], in: page) == "permissionRequired")
        #expect(page.createdURLs.count == 2)
    }

    /// On a new Mac nobody is signed in yet. Claude's page proved itself before
    /// it was sent away, and Grok's went to another site: both waited out
    /// their time, and each new try opened another page.
    @Test("Signed out is known within two seconds, also after the page proved itself or on another site")
    func signedOutIsQuick() throws {
        let page = try startedPage()
        prove(Self.sites[0], in: page)
        page.signInPage(tabID: 71)
        #expect(status(Self.sites[0], in: page) == "signInRequired")
        #expect(page.log.contains("tabs.remove 71"))

        // Another tab's page, and one still on Grok's own address, say nothing.
        page.pageLoaded(tabID: 5)
        page.pageLoaded(tabID: 73, url: Self.sites[2].page)
        page.advance(milliseconds: 2_000)
        #expect(status(Self.sites[2], in: page) == nil)
        page.pageLoaded(tabID: 73)
        page.advance(milliseconds: 2_000)
        #expect(status(Self.sites[2], in: page) == "signInRequired")
        #expect(page.log.contains("tabs.remove 73"))
        // Nothing is left to hold the next read, and the third went on.
        page.dispatchRead(UUID().uuidString.lowercased(), provider: "grok")
        #expect(page.createdURLs.count == 4)
        prove(Self.sites[1], in: page)
        finish(Self.sites[1], in: page)
        #expect(status(Self.sites[1], in: page) == "refreshCompleted")
    }

    @Test("A page that shows the person signed in is passed on once, by name, and only after a failed read")
    func signedInIsPassedOn() throws {
        let page = try startedPage()
        func passed() -> [String] { page.log.filter { $0.hasPrefix("signedIn") } }
        page.signedInPage(tabID: 9, url: Self.sites[0].page)
        #expect(passed().isEmpty, "its read is still under way")
        page.signInPage(tabID: 71)
        prove(Self.sites[1], in: page)
        finish(Self.sites[1], in: page)
        page.signedInPage(tabID: 9, url: "https://claude.ai/login")
        page.signedInPage(tabID: 9, url: Self.sites[1].page)
        #expect(passed().isEmpty)
        page.signedInPage(tabID: 9, url: Self.sites[0].page)
        page.signedInPage(tabID: 9, url: Self.sites[0].page)
        #expect(passed() == ["signedIn 2 claude"])
        #expect(AUVSignedInSignal.provider(from: ["kind": "umaProviderSignedInV1", "provider": "claude"]) == "claude")
        #expect(AUVSignedInSignal.provider(from: ["kind": "umaProviderSignedInV1", "provider": "x"]) == nil)
        #expect(AUVSignedInSignal.provider(from: ["kind": "umaProviderSignedInV1", "provider": "claude", "more": 1]) == nil)
        #expect(AUVSignedInSignal.providers.allSatisfy { name in ProviderProductID.allCases.contains { $0.rawValue.lowercased() == name } })
    }

    /// Its receipt is unsettled, so this site waits; the others need not.
    @Test("An unsettled receipt holds back its own site only")
    func receiptHoldsItsOwnSite() throws {
        let page = try startedPage(1)
        page.advance(milliseconds: 31_000)
        page.clearLog()
        page.dispatchRead(UUID().uuidString.lowercased(), provider: "claude")
        #expect(page.log.contains("automation ownedTabOwnershipLost"))
        page.dispatchRead(Self.sites[1].read, provider: "gemini")
        #expect(page.log.contains("tabs.create background"))
    }

    @Test("Several receipts left behind are each settled for themselves")
    func recoversSeveral() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.plantReceipt(Self.sites[0].read, state: "FAILED", tabID: 11, provider: "claude")
        page.plantReceipt(Self.sites[1].read, state: "EXTRACTING", tabID: 12, provider: "gemini")
        page.plantUnreadableReceipt(provider: "grok")
        page.plantReceipt(Self.sites[3].read, state: "EXTRACTING", tabID: 14, provider: "jimeng",
                          generation: "9d0c7b1e-52a4-4f6d-8c33-0b6a5f1e2d47")
        page.advance(milliseconds: 60_000)
        // Claude's needed only removing, Gemini's still waits for its page.
        #expect(page.log.filter { $0.hasPrefix("receipt-removed") } == ["receipt-removed FAILED"])
        for (site, reads) in zip(Self.sites, [true, false, false, false]) {
            page.clearLog()
            page.dispatchRead(UUID().uuidString.lowercased(), provider: site.provider)
            #expect(page.log.contains("tabs.create background") == reads, "\(site.provider)")
            #expect(page.log.contains("automation ownedTabOwnershipLost") == !reads, "\(site.provider)")
        }
        // Nothing of an earlier companion is closed.
        #expect(!page.log.contains { $0.hasPrefix("tabs.remove") })
        page.advance(milliseconds: 31_000)
        // The native side clears away another build's receipt once it expired.
        page.removePlantedReceipt(provider: "jimeng")
        page.removePlantedReceipt(provider: "grok")
        page.advance(milliseconds: 120_000)
        page.clearLog()
        for site in Self.sites.dropFirst() { page.dispatchRead(UUID().uuidString.lowercased(), provider: site.provider) }
        #expect(page.log.filter { $0 == "tabs.create background" }.count == 3)
    }

    @Test("A check is answered while three pages are being read")
    func checkDuringReads() throws {
        let page = try startedPage()
        for site in Self.sites.prefix(3) { prove(site, in: page) }
        page.clearLog()
        let check = UUID().uuidString.lowercased()
        page.dispatchWake(check)
        #expect(page.log.contains("automation extensionBackgroundReady"))
        for site in Self.sites[1...2] { finish(site, in: page) }
        #expect(page.terminals.count == 2)
    }

    /// Safari numbers ports per page process, so pages opened together can get
    /// each other's messages, and a message can be lost. Seen with three real
    /// pages in the system's web engine.
    @Test("Another page's messages are not taken, and a repeated hello is answered without a second start")
    func crossedAndRepeatedMessages() throws {
        let page = try startedPage(2)
        for site in Self.sites.prefix(2) { page.connectProvider(tabID: site.tab, url: site.page) }
        let hello = #"{ type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: "\#(Self.nonce)" }"#
        let (claude, gemini) = (Self.sites[0], Self.sites[1])
        page.providerSend(hello, from: claude.tab)
        page.providerSend(hello, from: claude.tab)
        page.providerSend(message("umaClaudeProviderReadyV2", gemini), from: claude.tab)
        #expect(!page.providerPosted(in: claude.tab).contains("umaClaudeExtractProviderUsageV2"))
        for _ in 0..<2 { page.providerSend(message("umaClaudeProviderReadyV2", claude), from: claude.tab) }
        page.providerSend(hello, from: claude.tab)
        #expect(page.providerPosted(in: claude.tab).filter { $0 == "umaClaudeProviderOwnershipAcceptedV2" }.count == 3)
        #expect(page.providerPosted(in: claude.tab).filter { $0 == "umaClaudeExtractProviderUsageV2" }.count == 1)
        page.providerSend(hello, from: gemini.tab)
        page.providerSend(message("umaClaudeProviderReadyV2", gemini), from: gemini.tab)
        for site in Self.sites.prefix(2) { finish(site, in: page) }
        for site in Self.sites.prefix(2) { #expect(status(site, in: page) == "refreshCompleted") }
    }

    /// Safari can close this port only because one read's tab closed, so the
    /// other reads must not end with it.
    @Test("When the way to AUV breaks, it is restored at once and the reads carry on")
    func lostPort() throws {
        let page = try startedPage()
        for site in Self.sites.prefix(3) { prove(site, in: page) }
        page.disconnectNewestPort()
        #expect(page.portCount == 2)
        #expect(page.terminals.isEmpty)
        for site in Self.sites.prefix(3) { finish(site, in: page) }
        for site in Self.sites.prefix(3) { #expect(status(site, in: page) == "refreshCompleted") }
        #expect(page.log.filter { $0.hasPrefix("tabs.remove") }.count == 3)
    }

    @Test("Each read's window in the Dock closes with it, and no tab lands in another read's window")
    func ownWindows() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.setPersonsWindows(["minimized"])
        page.dispatch(#"{ command: "umaClaudeAutomaticRefresh", requestID: "\#(Self.sites[0].read)", placement: "temporaryWindow" }"#)
        page.dispatchRead(Self.sites[1].read, provider: "gemini")
        #expect(page.openOwnWindows == 1)
        #expect(page.log.contains("tabs.create window=1"))
        page.dispatch(#"{ command: "umaClaudeAutomaticRefresh", requestID: "\#(Self.sites[2].read)", placement: "temporaryWindow", provider: "grok" }"#)
        #expect(page.openOwnWindows == 2)
        page.advance(milliseconds: 31_000)
        #expect(page.openOwnWindows == 0)
    }
}

@Suite("What the Safari Bridge takes on at a time")
struct SafariHostReadPolicyTests {
    private typealias Policy = ClaudeSafariHostReadPolicy

    @Test("Three sites start; more wait; a site already read is refused")
    func admission() {
        #expect(Policy.admission(of: .claude, active: []) == .start)
        #expect(Policy.admission(of: .grok, active: [.claude, .gemini]) == .start)
        #expect(Policy.admission(of: .jimeng, active: [.claude, .gemini, .grok]) == .wait)
        #expect(Policy.admission(of: .claude, active: [.claude]) == .refuse)
        #expect(Policy.admission(of: .jimeng, active: [.claude, .gemini, .grok], waiting: [.jimeng]) == .refuse)
        // Its page is still being closed: the next read of it waits for that.
        #expect(Policy.admission(of: .claude, active: [.claude], closing: [.claude]) == .wait)
        #expect(Policy.admission(of: .grok, active: [.claude, .gemini, .libtv], closing: [.claude]) == .wait)
        #expect(Policy.admitsCheck(active: 0) && !Policy.admitsCheck(active: 3))
    }

    private static let generation = "3828ea01-d15a-47dc-8d2b-9ee20967da71"
    private static func descriptor(_ reads: Int?) -> ClaudeSafariHostIPCRuntimeDescriptor {
        .init(
            hostApplicationIdentifier: ClaudeSafariHostIPCContract.hostApplicationIdentifier,
            extensionIdentifier: ClaudeSafariHostIPCContract.hostExtensionIdentifier,
            teamIdentifier: ClaudeBrowserBridgeContract.expectedTeamIdentifier,
            hostVersion: "0.1.0", hostBuild: "1", runtimeGenerationID: generation,
            bridgeProtocolVersion: ClaudeBrowserBridgeContract.schemaVersion, concurrentReads: reads
        )
    }

    @Test("The count travels in the Bridge's own description, and an older one leaves it out")
    func descriptorCarriesCount() throws {
        let old = try JSONEncoder().encode(Self.descriptor(nil))
        #expect(!String(decoding: old, as: UTF8.self).contains("concurrentReads"))
        #expect(try JSONDecoder().decode(ClaudeSafariHostIPCRuntimeDescriptor.self, from: old).isStructurallyValid)
        let new = try JSONDecoder().decode(
            ClaudeSafariHostIPCRuntimeDescriptor.self, from: JSONEncoder().encode(Self.descriptor(3)))
        #expect(new.isStructurallyValid && new.concurrentReads == 3)
        #expect(!Self.descriptor(0).isStructurallyValid)
    }

    /// A stand-in for the Bridge at the real mailbox, which notes the requests
    /// it holds and answers only when told to.
    private final class Bridge: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [ClaudeSafariHostIPCRequest] = []
        private var server: ClaudeSafariHostIPCRequestServer?
        private let responder: ClaudeSafariHostIPCResponder
        private let reads: Int?

        init(_ endpoint: ClaudeSafariHostIPCEndpoint, reads: Int?) throws {
            self.reads = reads
            responder = ClaudeSafariHostIPCResponder(endpoint: endpoint)
            try endpoint.prepareOwnerOnlyRoot()
            let server = ClaudeSafariHostIPCRequestServer(endpoint: endpoint) { [weak self] request in
                guard let self else { return }
                if request.operation == .verifyCompanion {
                    try? self.responder.send(.init(
                        requestID: request.requestID, runtimeGenerationID: generation, outcome: .companionVerified,
                        verificationStage: .companionVerified, runtimeDescriptor: descriptor(self.reads)
                    ))
                } else {
                    self.lock.withLock { self.held.append(request) }
                }
            }
            try server.start()
            self.server = server
        }
        var providers: Set<BrowserUsageProvider> {
            lock.withLock { Set(held.filter { $0.operation != .closeOwnedTab }.map(\.readProvider)) }
        }
        func end(_ provider: BrowserUsageProvider, _ status: ClaudeBrowserAutomationStatus) throws {
            let request = lock.withLock { () -> ClaudeSafariHostIPCRequest? in
                guard let index = held.firstIndex(where: { $0.readProvider == provider }) else { return nil }
                return held.remove(at: index)
            }
            let id = try #require(request).requestID
            try responder.send(.init(
                requestID: id, runtimeGenerationID: generation, outcome: .automation,
                automationEvent: .init(requestID: id, status: status, occurredAt: ISO8601DateFormatter().string(from: .now)),
                runtimeDescriptor: descriptor(reads)
            ))
        }
        func stop() { server?.stop() }
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(condition())
    }

    /// As Refresh All asks: every site at once, after Claude's check.
    private func refreshAll(bridgeReads: Int?, _ body: (Bridge, ClaudeSafariHostClientAdapter) async throws -> Void) async throws {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        let root = URL(fileURLWithPath: base.hasPrefix("/var/") ? "/private" + base : base)
            .appendingPathComponent("auv-reads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = ClaudeSafariHostIPCEndpoint(rootDirectoryPath: root.appendingPathComponent("Bridge").path)
        let bridge = try Bridge(endpoint, reads: bridgeReads)
        defer { bridge.stop() }
        let adapter = ClaudeSafariHostClientAdapter(
            safari: BrowserBridgeConnection(
                browser: .safari, client: ClaudeSafariHostIPCClient(endpoint: endpoint), generation: Self.generation,
                ready: { .ready }, hasWindowOnCurrentDesktop: { true }
            ),
            chrome: { .chrome(folder: ChromeBridgeFolder(root: root.appendingPathComponent("Chrome")), browserRuns: { false }) },
            browser: .safari
        )
        #expect(await adapter.start { _ in })
        #expect(await adapter.verify() == .verified)
        let asked = [BrowserUsageProvider.claude, .gemini, .grok, .jimeng].map { provider in
            Task { await adapter.submit(requestID: UUID().uuidString, oneShot: false, provider: provider) }
        }
        try await body(bridge, adapter)
        for task in asked { #expect(await task.value == .dispatched) }
        await adapter.stop()
    }

    @Test("Refresh All through Safari starts three sites; the fourth follows the first to end", .timeLimit(.minutes(1)))
    func refreshAllStartsThree() async throws {
        try await refreshAll(bridgeReads: 3) { bridge, adapter in
            try await until { bridge.providers.count == 3 }
            // The check asks the Bridge while all three are being read.
            #expect(await adapter.verify() == .verified)
            try await Task.sleep(for: .milliseconds(200))
            let first = bridge.providers
            #expect(first.count == 3)
            try bridge.end(#require(first.first), .usageUnavailable)
            try await until { bridge.providers.count == 3 && bridge.providers != first }
        }
    }

    @Test("A Bridge that does not say how many it reads gets one site at a time", .timeLimit(.minutes(1)))
    func olderBridgeReadsOne() async throws {
        try await refreshAll(bridgeReads: nil) { bridge, _ in
            var seen: [BrowserUsageProvider] = []
            for _ in 0..<4 {
                try await until { bridge.providers.count == 1 }
                try await Task.sleep(for: .milliseconds(150))
                #expect(bridge.providers.count == 1)
                let now = try #require(bridge.providers.first)
                seen.append(now)
                try bridge.end(now, .usageUnavailable)
                try await until { !bridge.providers.contains(now) }
            }
            #expect(Set(seen).count == 4)
        }
    }
}
