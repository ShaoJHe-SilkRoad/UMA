import ClaudeBrowserBridgeProtocol
import ClaudeStatusLineCore
import Foundation
import Testing
@testable import CodexUsageUI

/// A refresh that brings no new figures is said everywhere, never passed over
/// with the old figures shown as current.
@Suite("A failed read is reported on every card")
struct FailedReadReportingTests {
    private static func card(_ snapshot: AgentUsageSnapshot, now: Date) -> SharedUsageCardPresentation {
        SharedUsagePresentationPolicy.makeCard(
            snapshot: snapshot, previous: nil, language: .simplifiedChinese, now: now
        )
    }

    private static func status(_ card: SharedUsageCardPresentation, _ id: ProviderProductID) -> AgentGlanceStatus? {
        ProviderProductStatePolicy.previewInventory(cards: [card], language: .english)
            .provider(id).map(AgentGlancePresentationPolicy.status(for:))
    }

    @Test("Claude: a failed browser read is an error with the old figures' own time, until one works")
    @MainActor func claudeFailure() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        await connector.accuracySync()
        await fixture.bridge.send(browserEnvelope(five: 20, seven: 40))
        let readAt = fixture.clock.now()
        #expect(!(await connector.currentSnapshot()).lastReadFailed)

        fixture.clock.advance(60)
        await connector.accuracySync()
        let requestID = try #require(await fixture.bridge.automaticRequests.last?.requestID)
        await fixture.bridge.sendAutomation(requestID: requestID, status: .usageUnavailable)
        await fixture.bridge.waitUntil { (await connector.currentSnapshot()).lastReadFailed }

        let failed = await connector.currentSnapshot()
        #expect(failed.lastReadFailed)
        let card = Self.card(failed, now: fixture.clock.now())
        #expect(card.windows.map(\.remaining) == [.finite(80), .finite(60)])
        #expect(Self.status(card, .claude) == .readFailed)
        #expect(card.lastReadFailed == true && card.readAt == readAt)

        await connector.accuracySync()
        await fixture.bridge.send(browserEnvelope(
            five: 25, seven: 41, observedAt: "2030-03-01T12:01:00Z"
        ))
        await fixture.bridge.waitUntil { !(await connector.currentSnapshot()).lastReadFailed }
        let recovered = await connector.currentSnapshot()
        #expect(recovered.freshness == .fresh && recovered.safeFailure == nil)
        #expect(Self.status(Self.card(recovered, now: fixture.clock.now()), .claude) == .connected)
    }

    @Test("Claude: a refresh with no browser to read through is an error too, once it has been read in one")
    func claudeWithoutBrowser() async {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        await connector.noteBrowserReadUnavailable()
        #expect(!(await connector.currentSnapshot()).lastReadFailed)

        await connector.accuracySync()
        await fixture.bridge.send(browserEnvelope(five: 20, seven: 40))
        #expect(!(await connector.currentSnapshot()).lastReadFailed)
        await connector.noteBrowserReadUnavailable()
        #expect((await connector.currentSnapshot()).lastReadFailed)
    }

    @Test("Claude Code's own exact figures don't depend on the browser")
    func statusLineStands() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        await connector.accuracySync()
        await fixture.bridge.send(browserEnvelope(five: 20, seven: 40))
        let reset = fixture.clock.now().addingTimeInterval(3_600)
        let packet = try ClaudeStatusLinePacket(
            claudeVersion: "2.1.0",
            fiveHour: try ClaudeStatusLineWindowPacket(
                usedPercentage: 21, resetsAtEpochSeconds: Int64(reset.timeIntervalSince1970)
            ),
            sevenDay: nil,
            observedAt: fixture.clock.now()
        )
        await connector.receiveEncodedStatusLinePacket(try packet.encoded())
        await connector.noteBrowserReadUnavailable()
        #expect(!(await connector.currentSnapshot()).lastReadFailed)
    }

    @Test("A page's agent: a failed read is an error; busy is fine only for a new figure")
    @MainActor func pageAgents() async throws {
        let clock = Lock(Date(timeIntervalSince1970: 1_795_000_000))
        let results = Lock<[GeminiBrowserReadError?]>([nil, .busy, .busy, nil, .companionUnavailable])
        let connector = GeminiUsageConnector(
            readUsage: {
                if let error = results.change({ $0.removeFirst() }) { throw error }
                return GeminiBrowserObservation(
                    buckets: [GeminiBrowserBucket(
                        bucketID: "weekly", period: .weekly, usedPercentage: 4,
                        resetAt: "2026-11-26T01:18:00.000Z"
                    )],
                    planLabel: nil,
                    observedAt: ISO8601DateFormatter().string(from: clock.value)
                )
            },
            hasConsent: { true },
            now: { clock.value }
        )
        await connector.start()
        await connector.perform(.refresh)
        clock.change { $0 += 60 }
        await connector.perform(.refresh)
        #expect(!(await connector.currentSnapshot()).lastReadFailed)
        clock.change { $0 += 600 }
        await connector.perform(.refresh)
        #expect((await connector.currentSnapshot()).lastReadFailed)
        await connector.perform(.refresh)
        let readAt = clock.value
        #expect(!(await connector.currentSnapshot()).lastReadFailed)

        clock.change { $0 += 120 }
        await connector.perform(.refresh)
        let card = Self.card(await connector.currentSnapshot(), now: clock.value)
        #expect(Self.status(card, .gemini) == .readFailed)
        #expect(card.lastReadFailed == true)
        #expect(abs(try #require(card.readAt).timeIntervalSince(readAt)) < 1)
    }

    private final class Lock<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value { lock.withLock { stored } }
        @discardableResult func change<Result>(_ body: (inout Value) -> Result) -> Result {
            lock.withLock { body(&stored) }
        }
    }
}

private extension BrowserTestBridge {
    nonisolated func waitUntil(_ condition: @Sendable () async -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !(await condition()), Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }
}
