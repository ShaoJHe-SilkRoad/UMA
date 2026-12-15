import ClaudeBrowserBridgeProtocol
import ClaudeStatusLineCore
import Foundation
import Testing
@testable import CodexUsageUI

/// Accounts are told apart by their weekly reset alone: no name, address or
/// identifier is read. The fixture clock starts at 2030-03-01T12:00:00Z.
@Suite("Telling Claude accounts apart by their weekly reset")
struct ClaudeAccountContinuityTests {
    private static let weekA = "2030-03-08T12:00:00Z"
    private static let weekB = "2030-03-05T09:30:00Z"

    // MARK: The rule

    @Test("An open weekly window that ends at another moment is another account")
    func ruleComparesOpenWeeklyWindows() throws {
        let now = Date(timeIntervalSince1970: 1_898_596_800)
        let open = try #require(ClaudeSmartWindowAnchor(
            windowKind: .sevenDay, usedPercent: 10, resetsAt: now.addingTimeInterval(86_400),
            observedAt: now, activityTotalTokens: nil, source: .exactSafariAccuracy,
            modelFamilyKey: nil, sourceSchema: "safari-2", continuityGeneration: 0
        ))
        let closed = try #require(ClaudeSmartWindowAnchor(
            windowKind: .sevenDay, usedPercent: 10, resetsAt: now.addingTimeInterval(-60),
            observedAt: now.addingTimeInterval(-3_600), activityTotalTokens: nil,
            source: .exactSafariAccuracy, modelFamilyKey: nil, sourceSchema: "safari-2",
            continuityGeneration: 0
        ))
        let reset = ClaudeAccountContinuity.openWeeklyReset(
            in: [closed, open], sources: [.exactSafariAccuracy], at: now
        )
        #expect(reset == open.resetsAt)
        #expect(ClaudeAccountContinuity.openWeeklyReset(
            in: [closed], sources: [.exactSafariAccuracy], at: now
        ) == nil)
        #expect(ClaudeAccountContinuity.openWeeklyReset(
            in: [open], sources: [.exactLocalStatusLine], at: now
        ) == nil)

        let tolerance = ClaudeAccountContinuity.sameSourceTolerance
        #expect(!ClaudeAccountContinuity.isDifferentAccount(
            open: reset, observed: reset?.addingTimeInterval(60), tolerance: tolerance))
        #expect(ClaudeAccountContinuity.isDifferentAccount(
            open: reset, observed: reset?.addingTimeInterval(3_600), tolerance: tolerance))
        #expect(!ClaudeAccountContinuity.isDifferentAccount(
            open: nil, observed: reset, tolerance: tolerance))
        #expect(!ClaudeAccountContinuity.isDifferentAccount(
            open: reset, observed: nil, tolerance: tolerance))
    }

    // MARK: Safari

    @Test("Safari on another account: the earlier account's windows are cleared")
    func safariAccountSwitchClearsEarlierReadings() async throws {
        let store = BrowserTestAnchorStore()
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector(anchorStore: store)
        try await sync(fixture, connector, five: (20, "2030-03-01T15:00:00Z"), seven: (30, Self.weekA))
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 80, .sevenDay: 70])
        #expect((await connector.diagnostics()).accountNotice == nil)

        // The new account's page showed no 5-hour row. Account A's 5-hour
        // reading must not stand in for it.
        fixture.clock.advance(10 * 60)
        try await sync(fixture, connector, five: nil, seven: (5, Self.weekB))
        #expect(windows(await connector.currentSnapshot()) == [.sevenDay: 95])
        #expect((await connector.diagnostics()).accountNotice == .accountSwitched)
        #expect(await store.load().allSatisfy {
            $0.resetsAt == Self.date(Self.weekB) && $0.windowKind == .sevenDay
        })

        // The notice is news, not a state: it fades.
        fixture.clock.advance(ClaudeAccountContinuity.switchNoticeDuration + 1)
        #expect((await connector.diagnostics()).accountNotice == nil)
    }

    @Test("Safari on the same account: nothing is cleared")
    func safariSameAccountKeepsReadings() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        try await sync(fixture, connector, five: (20, "2030-03-01T15:00:00Z"), seven: (30, Self.weekA))
        fixture.clock.advance(10 * 60)
        try await sync(fixture, connector, five: (25, "2030-03-01T15:00:00Z"), seven: (31, Self.weekA))
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 75, .sevenDay: 69])
        #expect((await connector.diagnostics()).accountNotice == nil)
    }

    // MARK: Claude Code beside Safari

    @Test("Claude Code on another account is left out; on the same account it counts")
    func claudeCodeOnAnotherAccountIsLeftOut() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        try await sync(fixture, connector, five: (20, "2030-03-01T15:00:00Z"), seven: (30, Self.weekA))

        await connector.receiveEncodedStatusLinePacket(try packet(
            five: 60, fiveReset: "2030-03-01T14:00:00Z",
            seven: 90, sevenReset: Self.weekB,
            at: fixture.clock.now()
        ).encoded())
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 80, .sevenDay: 70])
        #expect((await connector.diagnostics()).accountNotice == .claudeCodeOtherAccount)

        // Seconds-exact status line against Safari's minute-precise text.
        fixture.clock.advance(60)
        await connector.receiveEncodedStatusLinePacket(try packet(
            five: 24, fiveReset: "2030-03-01T15:00:00Z",
            seven: 33, sevenReset: "2030-03-08T12:00:41Z",
            at: fixture.clock.now()
        ).encoded())
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 76, .sevenDay: 67])
        #expect((await connector.diagnostics()).accountNotice == nil)
    }

    @Test("A Safari reading drops Claude Code readings from another account")
    func safariReadingDropsOtherAccountStatusLine() async throws {
        let store = BrowserTestAnchorStore()
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector(anchorStore: store)
        await connector.start()
        await connector.receiveEncodedStatusLinePacket(try packet(
            five: 60, fiveReset: "2030-03-01T14:00:00Z",
            seven: 90, sevenReset: Self.weekB,
            at: fixture.clock.now()
        ).encoded())
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 40, .sevenDay: 10])

        fixture.clock.advance(60)
        try await sync(fixture, connector, five: (20, "2030-03-01T15:00:00Z"), seven: (30, Self.weekA))
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 80, .sevenDay: 70])
        #expect((await connector.diagnostics()).accountNotice == .claudeCodeOtherAccount)
        #expect(await store.load().allSatisfy { $0.source == .exactSafariAccuracy })
    }

    /// The stored status line is read again at every refresh. After a weekly
    /// reset it is last week's until Claude Code is next used, and it must
    /// not read as another account beside Safari's new week.
    @Test("A status line left from a week that has ended is not another account")
    func lastWeeksStatusLineIsNotAnotherAccount() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        let lastWeek = try packet(
            five: 60, fiveReset: "2030-03-01T13:00:00Z",
            seven: 90, sevenReset: "2030-03-01T13:30:00Z",
            at: fixture.clock.now()
        ).encoded()
        await connector.receiveEncodedStatusLinePacket(lastWeek)

        fixture.clock.advance(2 * 3_600)
        try await sync(
            fixture, connector,
            five: (3, "2030-03-01T19:00:00Z"), seven: (1, "2030-03-08T14:00:00Z")
        )
        #expect((await connector.diagnostics()).accountNotice == nil)

        await connector.receiveEncodedStatusLinePacket(lastWeek)
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 97, .sevenDay: 99])
        #expect((await connector.diagnostics()).accountNotice == nil)
    }

    // MARK: Claude Code alone

    @Test("Claude Code alone: a moved weekly reset clears the earlier account")
    func statusLineAccountSwitchClearsEarlierReadings() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        await connector.receiveEncodedStatusLinePacket(try packet(
            five: 60, fiveReset: "2030-03-01T14:00:00Z",
            seven: 90, sevenReset: Self.weekA,
            at: fixture.clock.now()
        ).encoded())
        fixture.clock.advance(60)
        await connector.receiveEncodedStatusLinePacket(try packet(
            five: nil, fiveReset: nil,
            seven: 12, sevenReset: Self.weekB,
            at: fixture.clock.now()
        ).encoded())
        #expect(windows(await connector.currentSnapshot()) == [.sevenDay: 88])
        #expect((await connector.diagnostics()).accountNotice == .accountSwitched)
    }

    @Test("A week that ended and a new one begun is not a new account")
    func newWeekIsNotAnAccountSwitch() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let connector = fixture.connector()
        await connector.start()
        await connector.receiveEncodedStatusLinePacket(try packet(
            five: 60, fiveReset: "2030-03-01T13:00:00Z",
            seven: 90, sevenReset: "2030-03-01T13:30:00Z",
            at: fixture.clock.now()
        ).encoded())
        fixture.clock.advance(2 * 3_600)
        await connector.receiveEncodedStatusLinePacket(try packet(
            five: 3, fiveReset: "2030-03-01T19:00:00Z",
            seven: 1, sevenReset: "2030-03-08T14:00:00Z",
            at: fixture.clock.now()
        ).encoded())
        #expect(windows(await connector.currentSnapshot()) == [.fiveHour: 97, .sevenDay: 99])
        #expect((await connector.diagnostics()).accountNotice == nil)
    }

    // MARK: Helpers

    private func sync(
        _ fixture: BrowserConnectorFixture,
        _ connector: ClaudeCodeUsageConnector,
        five: (Double, String?)?,
        seven: (Double, String?)?
    ) async throws {
        await connector.accuracySync()
        let requestID = try #require(await fixture.bridge.automaticRequests.last?.requestID)
        let observedAt = ISO8601DateFormatter().string(from: fixture.clock.now())
        await fixture.bridge.send(ClaudeBrowserObservationEnvelope(
            browserFamily: .safari,
            observation: .init(
                fiveHour: five.map { .init(usedPercentage: $0.0, resetAt: $0.1) },
                weeklyAllModels: seven.map { .init(usedPercentage: $0.0, resetAt: $0.1) },
                observedAt: observedAt
            )
        ))
        await fixture.bridge.sendAutomation(
            requestID: requestID, status: .refreshCompleted, occurredAt: observedAt
        )
    }

    private func packet(
        five: Double?, fiveReset: String?,
        seven: Double, sevenReset: String,
        at observedAt: Date
    ) throws -> ClaudeStatusLinePacket {
        try ClaudeStatusLinePacket(
            claudeVersion: "2.1.0",
            fiveHour: try five.map {
                try ClaudeStatusLineWindowPacket(
                    usedPercentage: $0,
                    resetsAtEpochSeconds: Int64(Self.date(fiveReset!).timeIntervalSince1970)
                )
            },
            sevenDay: try ClaudeStatusLineWindowPacket(
                usedPercentage: seven,
                resetsAtEpochSeconds: Int64(Self.date(sevenReset).timeIntervalSince1970)
            ),
            observedAt: observedAt
        )
    }

    private func windows(_ snapshot: AgentUsageSnapshot) -> [AgentRateLimitWindow.Kind: Double] {
        Dictionary(
            snapshot.channels.flatMap(\.rateLimitWindows).map {
                ($0.kind, $0.normalizedRemainingPercent ?? -1)
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private static func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }
}
