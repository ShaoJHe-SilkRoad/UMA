import ClaudeBrowserBridgeProtocol
import Foundation
import Testing
@testable import CodexUsageUI

@Suite("Grok and Jimeng, from their pages to their cards")
@MainActor
struct WebPageAgentTests {
    private let now = Date(timeIntervalSince1970: 1_797_944_400) // 2026-12-22 13:00Z

    private func grok(_ period: GrokBrowserObservation.Period, used: Double) -> GrokBrowserObservation {
        .init(
            bucket: .init(period: period, usedPercentage: used, resetAt: "2026-12-28T00:00:00.000Z"),
            observedAt: "2026-12-22T13:00:00Z"
        )
    }

    private func connector<Observation: WebPageObservation>(
        _ read: @escaping @Sendable () async throws -> Observation, consent: Bool = true
    ) -> WebPageUsageConnector<Observation> {
        WebPageUsageConnector(readUsage: read, hasConsent: { consent }, now: { [now] in now })
    }

    private func reduce(_ snapshot: AgentUsageSnapshot, _ agent: WebPageAgent, _ language: AppLanguage) -> (
        card: SharedUsageCardPresentation, provider: ProviderProductState?
    ) {
        let reduction = ProviderProductStatePolicy.reduce(
            snapshots: [snapshot], admissions: [], monitoringEnabledIDs: [agent.connectorID],
            previousCards: [], language: language, publicationRevision: 1, now: now
        )
        return (
            SharedUsagePresentationPolicy.makeCard(snapshot: snapshot, previous: nil, language: language, now: now),
            reduction.inventory.provider(agent.productID)
        )
    }

    @Test("Grok's weekly pool is its 7D window; a monthly one says 30D")
    func grokWindows() throws {
        let weekly = try #require(WebPageUsageConnector.makeSnapshot(grok(.weekly, used: 42.4), capturedAt: now))
        let window = try #require(weekly.channels.first?.rateLimitWindows.first)
        #expect(window.kind == .sevenDay)
        #expect(abs((window.normalizedRemainingPercent ?? 0) - 57.6) < 0.001)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_798_416_000))

        let monthly = try #require(WebPageUsageConnector.makeSnapshot(grok(.monthly, used: 90), capturedAt: now))
        let shown = reduce(monthly, .grok, .simplifiedChinese)
        #expect(shown.card.windows.map(\.compactLabel) == ["30D"])
        #expect(shown.card.providerName == "Grok")
        #expect(shown.provider?.primaryQuota?.compactLabel == "30D")
        #expect(shown.provider?.sourceSummary == .webPage(.grok))
    }

    @Test("On the day of Grok's reset the card claims no reset that may not have come", arguments: [
        ("2026-12-31T23:59:00Z", true), ("2027-01-01T00:00:00Z", false), ("2027-01-01T02:14:00Z", false),
    ])
    func grokResetDay(read: String, showsReset: Bool) throws {
        let reset = "2027-01-01T00:00:00.000Z", at = try #require(WebPageTime.date(read))
        let snapshot = try #require(WebPageUsageConnector.makeSnapshot(GrokBrowserObservation(
            bucket: .init(period: .weekly, usedPercentage: 10, resetAt: reset), observedAt: read
        ), capturedAt: at))
        let window = try #require(snapshot.channels.first?.rateLimitWindows.first)
        #expect(window.usedPercent == 10)
        #expect(window.resetsAt == (showsReset ? WebPageTime.date(reset) : nil))
    }

    @Test("Grok reads as low under 20% whatever the plan")
    func grokLow() {
        func assess(_ left: Double) -> LowRemainingAssessment {
            LowRemainingUsagePolicy.assessment(providerID: "grok.browserUsage", admittedPlan: nil, remainingPercent: left)
        }
        #expect(assess(19.9) == .low)
        #expect(assess(20) == .normal)
    }

    @Test("Jimeng's card is a count without a share, named in the app's language, low under 100")
    func jimengCredits() throws {
        func shown(_ credits: Double) throws -> CreditsShown {
            let snapshot = try #require(WebPageUsageConnector.makeSnapshot(
                JimengBrowserObservation(remainingCredits: credits, observedAt: "2026-12-22T13:00:00Z"), capturedAt: now
            ))
            let shown = reduce(snapshot, .jimeng, .simplifiedChinese)
            #expect(shown.card.providerName == "即梦")
            #expect(reduce(snapshot, .jimeng, .english).card.providerName == "Jimeng")
            #expect(shown.provider?.primaryQuota?.value == .remainingCredits(Decimal(credits), unit: .credits))
            let availability = try #require(shown.card.availability)
            guard case let .credits(balance) = availability.value else { throw CocoaError(.featureUnsupported) }
            let low = LowRemainingUsagePolicy.assessment(
                providerID: shown.card.id, admittedPlan: nil, remainingPercent: nil, availableCredits: balance.remaining
            ) == .low
            return .init(
                text: CreditFormatter.exact(balance.remaining, language: .english),
                compact: CreditFormatter.compact(balance.remaining), low: low,
                share: availability.creditEstimate()?.fraction
            )
        }
        #expect(try shown(12_000) == .init(text: "12,000", compact: "12k", low: false, share: nil))
        #expect(try shown(99) == .init(text: "99", compact: "99", low: true, share: nil))
    }

    private struct CreditsShown: Equatable {
        let text: String, compact: String, low: Bool, share: Double?
    }

    @Test("Nothing is read without consent, and both start off")
    func consent() async {
        let page = connector({ () async throws -> JimengBrowserObservation in
            Issue.record("Read without consent")
            throw GeminiBrowserReadError.cancelled
        }, consent: false)
        await page.perform(.connect)
        #expect(await page.currentSnapshot().hasValidData == false)
        for agent in WebPageAgent.allCases {
            #expect(!AgentProviderSettingsPayload.defaults(for: agent.providerID).monitoring.monitoringEnabled)
        }
    }

    @Test("Signed out asks for a sign-in; a slow page keeps the last value")
    func failures() async {
        let answers = Answers([
            .success(grok(.weekly, used: 10)), .failure(.timedOut), .failure(.signInRequired),
        ])
        let page = connector { try await answers.next() }
        await page.perform(.connect)
        #expect(await page.currentSnapshot().freshness == .fresh)
        await page.refresh()
        #expect(await page.currentSnapshot().freshness == .cached)
        await page.refresh()
        let last = await page.currentSnapshot()
        #expect(last.state == .authenticationRequired)
        #expect(WebPageSettingsModel.state(for: last, lastError: await page.lastReadError(), enabled: true) == .needsSignIn)
        // The timer leaves a signed-out page alone.
        await page.refresh(trigger: .timer)
        #expect(await answers.asked == 3)
    }

    private actor Answers {
        private var left: [Result<GrokBrowserObservation, GeminiBrowserReadError>]
        private(set) var asked = 0
        init(_ answers: [Result<GrokBrowserObservation, GeminiBrowserReadError>]) { left = answers }
        func next() throws -> GrokBrowserObservation {
            asked += 1
            return try left.removeFirst().get()
        }
    }

    @Test("The Safari notice names every agent and its own site")
    func helperNames() {
        #expect(SafariHelperHealth.Agent.allCases.map { $0.product.displayName(in: .simplifiedChinese) }
            == ["Gemini", "WorkBuddy", "LibTV", "Grok", "即梦"])
        #expect(SafariHelperHealth.Agent.allCases.map(\.site)
            == ["gemini.google.com", "workbuddy.cn", "liblib.art", "grok.com", "jimeng.jianying.com"])
    }
}
