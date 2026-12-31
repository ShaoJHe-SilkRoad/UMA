import ClaudeBrowserBridgeProtocol
import Foundation
import Testing
@testable import CodexUsageUI

@Suite("WorkBuddy web credits connector")
struct WorkBuddyUsageConnectorTests {
    private static func observation(
        monthly: Bool = true,
        remaining: Double = 19_830,
        total: Double = 20_000
    ) -> WorkBuddyBrowserObservation {
        var buckets: [WorkBuddyBrowserBucket] = []
        if monthly {
            buckets.append(WorkBuddyBrowserBucket(
                bucketID: "monthly", period: .monthly, usedPercentage: 24,
                remainingCredits: 380, totalCredits: 500, resetAt: "2027-01-01T04:00:00.000Z"
            ))
        }
        buckets.append(WorkBuddyBrowserBucket(
            bucketID: "total", period: .unknown, usedPercentage: 0.85,
            remainingCredits: remaining, totalCredits: total
        ))
        return WorkBuddyBrowserObservation(buckets: buckets, planLabel: "trial", observedAt: "2026-12-19T13:00:00.000Z")
    }

    private static func balance(_ snapshot: AgentUsageSnapshot) -> CreditBalance? {
        guard case let .credits(balance)? = snapshot.channels.first?.availability else { return nil }
        return balance
    }

    @Test("The card is the account's available credits, never a percentage band")
    func cardIsAvailableCredits() throws {
        let snapshot = try #require(WorkBuddyUsageConnector.makeSnapshot(Self.observation(), capturedAt: Date()))
        #expect(snapshot.id == WorkBuddyUsageConnector.connectorID)
        #expect(snapshot.state == .ready)
        #expect(snapshot.channels.first?.rateLimitWindows.isEmpty == true)
        #expect(snapshot.channels.first?.accountMetrics?.planLabel == "trial")
        let balance = try #require(Self.balance(snapshot))
        #expect(balance.remaining == 19_830)
        #expect(balance.total == 20_000)
        #expect(balance.used == 170)
        #expect(balance.unit == .credits)
    }

    @Test("Full figure in normal views, k where space is short")
    func creditText() throws {
        let snapshot = try #require(WorkBuddyUsageConnector.makeSnapshot(
            Self.observation(remaining: 20_000), capturedAt: Date()
        ))
        let balance = try #require(Self.balance(snapshot))
        #expect(CreditFormatter.compact(balance.remaining) == "20k")
        #expect(CreditFormatter.exact(balance.remaining, language: .english) == "20,000")
    }

    @Test("Without a plan block the total still makes the card")
    func totalOnly() throws {
        let snapshot = try #require(WorkBuddyUsageConnector.makeSnapshot(
            Self.observation(monthly: false), capturedAt: Date()
        ))
        #expect(Self.balance(snapshot)?.remaining == 19_830)
    }

    @Test("A total that does not add up is no reading")
    func impossibleTotal() {
        #expect(WorkBuddyUsageConnector.makeSnapshot(
            Self.observation(remaining: 300, total: 200), capturedAt: Date()
        ) == nil)
    }

    @Test("Fractional credits add up exactly, and an empty account reads as 0")
    func fractionalAndEmpty() throws {
        let fractional = try #require(WorkBuddyUsageConnector.makeSnapshot(
            Self.observation(remaining: 99.9, total: 100.1), capturedAt: Date()
        ))
        #expect(Self.balance(fractional)?.remaining == Decimal(string: "99.9"))
        let empty = try #require(WorkBuddyUsageConnector.makeSnapshot(
            Self.observation(remaining: 0, total: 0), capturedAt: Date()
        ))
        #expect(Self.balance(empty)?.remaining == 0)
    }

    @Test("A WorkBuddy switch left on from before the web read is turned off once")
    @MainActor
    func consentMigration() throws {
        let suite = "workbuddy-consent-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AgentSettingsCoordinator(
            store: AgentPreferenceStore(preferences: ApplicationPreferences(userDefaults: defaults))
        )
        settings.setMonitoringEnabled(true, for: AgentPreferenceRecord.workBuddyProviderID)
        UsageMonitorRuntime.migrateWorkBuddyWebConsent(defaults: defaults, agentSettings: settings)
        #expect(!settings.isMonitoringEnabled(for: AgentPreferenceRecord.workBuddyProviderID))
        // Turned on again after that, it stays on.
        settings.setMonitoringEnabled(true, for: AgentPreferenceRecord.workBuddyProviderID)
        UsageMonitorRuntime.migrateWorkBuddyWebConsent(defaults: defaults, agentSettings: settings)
        #expect(settings.isMonitoringEnabled(for: AgentPreferenceRecord.workBuddyProviderID))
    }

    @Test("A read waits one deadline per read ahead of it")
    func queueWait() {
        let unit = ClaudeSafariHostClientAdapter.crossProviderWaitDeadline
        #expect(ClaudeSafariHostClientAdapter.waitDeadline(queuedAhead: 0, provider: .claude) == unit)
        #expect(ClaudeSafariHostClientAdapter.waitDeadline(queuedAhead: 1, provider: .workbuddy) == unit * 3)
    }

    @Test("Few credits left reads as low by count, not share")
    func lowByCount() {
        #expect(LowRemainingUsagePolicy.assessment(
            providerID: "workbuddy", admittedPlan: nil, remainingPercent: nil, availableCredits: 300
        ) == .low)
        #expect(LowRemainingUsagePolicy.assessment(
            providerID: "workbuddy", admittedPlan: nil, remainingPercent: nil, availableCredits: 19_830
        ) == .normal)
    }
}

@Suite("Safari helper notice on the main window")
@MainActor
struct SafariBridgeNoticeTests {
    private func notice(_ status: ClaudeSafariBridgeStatus, usesSafari: Bool = true, working: Bool = false,
                        failure: ClaudeSafariBridgeInstallError? = nil) -> SafariBridgeNoticeView.Notice? {
        SafariBridgeNoticeView.notice(status: status, manages: true, usesSafari: usesSafari,
                                      versions: (bundled: "0.15.6", installed: ["0.15.5"]),
                                      working: working, failure: failure)
    }

    @Test("An old Bridge asks for an update with both versions")
    func outdated() {
        #expect(notice(.outdated) == .update(installed: "0.15.5", needed: "0.15.6"))
        #expect(notice(.needsRepair) == .repair)
    }

    @Test("A missing Bridge is mentioned only to someone who reads through Safari")
    func missing() {
        #expect(notice(.missing) == .install)
        #expect(notice(.missing, usesSafari: false) == nil)
    }

    @Test("While AUV fixes the helper it says so; a failed fix says why")
    func workingAndFailed() {
        #expect(notice(.missing, working: true) == .working(restoring: true))
        #expect(notice(.outdated, working: true) == .working(restoring: false))
        #expect(notice(.outdated, failure: .oldCopyInUse) == .failed(.oldCopyInUse))
        // Once the helper is right, an old failure is not shown.
        #expect(notice(.ready, failure: .oldCopyInUse) == nil)
        #expect(notice(.ready, working: true) == nil)
    }

    @Test("Safari's own problems come after the Bridge, one at a time")
    func safariSteps() {
        func n(outdated: Bool = false, restarted: Bool = false, off: Bool = false, sites: Bool = false,
               silent: Bool = false, restored: Bool = false, dismissed: Bool = false) -> SafariBridgeNoticeView.Notice? {
            SafariBridgeNoticeView.notice(status: .ready, manages: true, usesSafari: true,
                                          versions: (bundled: "0.15.6", installed: ["0.15.6"]),
                                          restoredRecently: restored, safariRestarted: restarted,
                                          dismissedOldExtension: dismissed, companionOutdated: outdated,
                                          extensionOff: off, siteAccessNeeded: sites, companionSilent: silent)
        }
        #expect(n(outdated: true, off: true) == .turnOnExtension(restored: false))
        #expect(n(off: true, restored: true) == .turnOnExtension(restored: true))
        // Safari won't say, but the helper was just put back and is silent.
        #expect(SafariBridgeNoticeView.notice(status: .ready, manages: true, usesSafari: true,
                                              versions: (bundled: "0.15.6", installed: ["0.15.6"]),
                                              restoredRecently: true, extensionStateUnknown: true,
                                              companionSilent: true) == .turnOnExtension(restored: true))
        #expect(SafariBridgeNoticeView.notice(status: .ready, manages: true, usesSafari: true,
                                              versions: (bundled: "0.15.6", installed: ["0.15.6"]),
                                              extensionStateUnknown: true, companionSilent: true) == .extensionSilent)
        // Safari doesn't list the extension: there is nothing to tick yet.
        #expect(SafariBridgeNoticeView.notice(status: .ready, manages: true, usesSafari: true,
                                              versions: (bundled: "0.15.6", installed: ["0.15.6"]),
                                              restoredRecently: true, extensionNotFound: true,
                                              companionSilent: true) == .notFoundInSafari)
        #expect(n(outdated: true, sites: true) == .oldExtensionRunning)
        #expect(n(sites: true, silent: true) == .allowSites)
        #expect(n(silent: true) == .extensionSilent)
        #expect(n() == nil)
        // A wrong Bridge still comes first.
        #expect(SafariBridgeNoticeView.notice(status: .outdated, manages: true, usesSafari: true,
                                              versions: (bundled: "0.15.6", installed: ["0.15.5"]),
                                              companionOutdated: true) == .update(installed: "0.15.5", needed: "0.15.6"))
    }

    @Test("An update alone never asks to restart Safari; only a Safari still on the old extension does, until it reopens or is dismissed")
    func noForcedRestart() {
        func n(outdated: Bool, restarted: Bool, dismissed: Bool = false) -> SafariBridgeNoticeView.Notice? {
            SafariBridgeNoticeView.notice(status: .ready, manages: true, usesSafari: true,
                                          versions: (bundled: "0.15.6", installed: ["0.15.6"]),
                                          safariRestarted: restarted, dismissedOldExtension: dismissed,
                                          companionOutdated: outdated)
        }
        #expect(n(outdated: false, restarted: false) == nil)
        #expect(n(outdated: true, restarted: false) == .oldExtensionRunning)
        #expect(n(outdated: true, restarted: true) == nil)
        #expect(n(outdated: true, restarted: false, dismissed: true) == nil)
    }
}

@Suite("One Safari helper status for every agent read through Safari")
@MainActor
struct SafariHelperHealthTests {
    @Test("Gemini's and WorkBuddy's reads tell helper problems apart from site and passing ones")
    func outcomes() {
        #expect(GeminiBrowserReadError.companionUnavailable.helperOutcome == .issue(.extensionSilent))
        #expect(GeminiBrowserReadError.protocolMismatch.helperOutcome == .issue(.oldExtension))
        #expect(WorkBuddyBrowserReadError.permissionRequired.helperOutcome == .issue(.siteAccess))
        #expect(WorkBuddyBrowserReadError.signInRequired.helperOutcome == .signedOut)
        #expect(GeminiBrowserReadError.timedOut.helperOutcome == .unknown)
        #expect(GeminiBrowserReadError.browserUnavailable.helperOutcome == .unknown)
    }

    @Test("A problem one agent found is shown until it reads fine or an hour passes")
    func entries() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let health = SafariHelperHealth(now: { clock })
        #expect(!health.anyAgentReads)
        health.record(.workBuddy, .issue(.extensionSilent))
        health.record(.gemini, .issue(.siteAccess))
        #expect(health.agents(with: .extensionSilent) == [.workBuddy])
        #expect(health.has(.siteAccess))
        #expect(health.anyAgentReads)
        // A passing failure keeps what is known.
        health.record(.workBuddy, .unknown)
        #expect(health.has(.extensionSilent))
        health.record(.workBuddy, .worked)
        #expect(!health.has(.extensionSilent))
        clock += SafariHelperHealth.freshFor + 1
        #expect(!health.has(.siteAccess))
        #expect(!health.anyAgentReads)
    }

    @Test("Without Claude, a WorkBuddy or Gemini finding still raises the same notice")
    func withoutClaude() {
        func n(_ status: ClaudeSafariBridgeStatus, usesSafari: Bool = true, silent: Bool = false,
               outdated: Bool = false, sites: Bool = false) -> SafariBridgeNoticeView.Notice? {
            SafariBridgeNoticeView.notice(status: status, manages: true, usesSafari: usesSafari,
                                          versions: (bundled: "0.15.6", installed: []),
                                          safariRestarted: false, companionOutdated: outdated,
                                          siteAccessNeeded: sites, companionSilent: silent)
        }
        #expect(n(.missing) == .install)
        #expect(n(.ready, silent: true) == .extensionSilent)
        #expect(n(.ready, outdated: true) == .oldExtensionRunning)
        #expect(n(.ready, sites: true) == .allowSites)
    }
}
