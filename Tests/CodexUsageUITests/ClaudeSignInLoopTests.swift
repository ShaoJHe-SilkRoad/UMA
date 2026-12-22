import ClaudeBrowserBridgeProtocol
import Foundation
import Testing
@testable import CodexUsageUI

/// Signed out of claude.ai in Safari, every timed sync used to open claude.ai,
/// land on its sign-in page and close it again, and the Claude page offered
/// nowhere to sign in. Now AUV says so, offers the sign-in, checks seldom
/// while signed out, and checks often for a while after the person chose to
/// sign in.
@Suite("Claude signed out in Safari", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct ClaudeSignInLoopTests {
    private actor Ticker {
        private var waiters: [CheckedContinuation<Void, Never>] = []
        func sleep() async { await withCheckedContinuation { waiters.append($0) } }
        func tick() {
            let resumed = waiters
            waiters = []
            resumed.forEach { $0.resume() }
        }
        var hasSleeper: Bool { !waiters.isEmpty }
    }

    @MainActor
    private final class Rig {
        let fixture = BrowserConnectorFixture(consent: true)
        let relaunched = BrowserConnectorFixture(consent: true)
        let watchTicker = Ticker()
        let suite = "auv-sign-in-\(UUID().uuidString)"
        var now = Date(timeIntervalSince1970: 1_900_000_000)
        var model: ClaudeBrowserSettingsModel!

        init() throws {
            let defaults = try #require(UserDefaults(suiteName: suite))
            let consent = ClaudeBrowserConsentStore(defaults: defaults)
            consent.consentGranted = true
            let watchTicker = watchTicker
            model = ClaudeBrowserSettingsModel(
                connector: fixture.connector(),
                consentStore: consent,
                // The timer never fires on its own here; the test runs it.
                periodicSleep: { _ in try await Task.sleep(for: .seconds(3_600)) },
                safariIsRunning: { true },
                automaticRetrySleep: { _ in await watchTicker.sleep() },
                now: { [weak self] in self?.now ?? Date() }
            )
        }

        deinit { UserDefaults().removePersistentDomain(forName: suite) }

        func connect() async throws {
            model.connectWithConsent()
            try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        }

        /// AUV quits and opens again: a new model over the same saved settings.
        func relaunch() throws {
            let watchTicker = watchTicker
            model = ClaudeBrowserSettingsModel(
                connector: relaunched.connector(),
                consentStore: ClaudeBrowserConsentStore(
                    defaults: try #require(UserDefaults(suiteName: suite))
                ),
                periodicSleep: { _ in try await Task.sleep(for: .seconds(3_600)) },
                safariIsRunning: { true },
                automaticRetrySleep: { _ in await watchTicker.sleep() },
                now: { [weak self] in self?.now ?? Date() }
            )
        }

        var requests: Int {
            get async { await fixture.bridge.automaticRequests.count }
        }

        /// Answers the newest read as claude.ai's sign-in page.
        func answerSignedOut() async throws {
            let requestID = try #require(await fixture.bridge.automaticRequests.last?.requestID)
            await fixture.bridge.sendAutomation(requestID: requestID, status: .signInRequired)
            try await waitForClaudeValue(model.$claudeSignInNeeded, matching: { $0 })
            try await settle()
        }

        func settle() async throws {
            let deadline = Date().addingTimeInterval(30)
            while model.actionInProgress, Date() < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            try await Task.sleep(for: .milliseconds(50))
        }

        func waitForRequests(_ count: Int) async throws {
            let deadline = Date().addingTimeInterval(30)
            while await requests < count, Date() < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(await requests == count)
        }
    }

    @Test("Signed out, the Claude page asks to sign in, even with an older reading kept")
    func signedOutAsksToSignIn() async throws {
        let rig = try Rig()
        try await rig.connect()
        rig.model.accuracySync()
        try await rig.waitForRequests(1)
        try await rig.answerSignedOut()

        #expect(rig.model.safariSetup.needsSignIn)
        #expect(rig.model.safariSetup.nextStep == .signIn)
        let copy = ClaudeSafariSetupCopy.step(.signIn, language: .simplifiedChinese)
        #expect(copy.button == "在 Safari 登录 Claude")
        // A sync can still run: it is how AUV notices the person signed in.
        #expect(rig.model.offersAccuracySync)
    }

    @Test("Signed out, timed syncs check only every 30 minutes")
    func signedOutTimedSyncsAreRare() async throws {
        let rig = try Rig()
        try await rig.connect()
        rig.model.setAutomaticAccuracySync(every: 300)
        rig.model.accuracySync()
        try await rig.waitForRequests(1)
        try await rig.answerSignedOut()

        rig.model.runPeriodicAccuracySyncIfDue()
        try await rig.waitForRequests(2)
        try await rig.answerSignedOut()

        // Five minutes on, the next timed sync does not open claude.ai.
        rig.now.addTimeInterval(300)
        rig.model.runPeriodicAccuracySyncIfDue()
        try await rig.settle()
        #expect(await rig.requests == 2)

        rig.now.addTimeInterval(ClaudeBrowserSettingsModel.signedOutCheckInterval)
        rig.model.runPeriodicAccuracySyncIfDue()
        try await rig.waitForRequests(3)
    }

    @Test("After choosing to sign in, AUV checks again by itself until signed in")
    func watchChecksAfterSignIn() async throws {
        let rig = try Rig()
        try await rig.connect()
        rig.model.accuracySync()
        try await rig.waitForRequests(1)
        try await rig.answerSignedOut()

        rig.model.startSignInWatch()
        for expected in 2...3 {
            while await !rig.watchTicker.hasSleeper { try await Task.sleep(for: .milliseconds(5)) }
            await rig.watchTicker.tick()
            try await rig.waitForRequests(expected)
            try await rig.answerSignedOut()
        }
    }

    @Test("Signed in again, the checks stop")
    func watchStopsWhenSignedIn() async throws {
        let rig = try Rig()
        try await rig.connect()
        // Not signed out: there is nothing to watch for.
        rig.model.startSignInWatch()
        try await Task.sleep(for: .milliseconds(50))
        #expect(await !rig.watchTicker.hasSleeper)
        #expect(await rig.requests == 0)
    }

    @Test("Signed out stays known when AUV opens again, until exact figures arrive")
    func signedOutSurvivesRelaunch() async throws {
        let rig = try Rig()
        try await rig.connect()
        rig.model.accuracySync()
        try await rig.waitForRequests(1)
        try await rig.answerSignedOut()

        try rig.relaunch()
        try await rig.connect()
        #expect(rig.model.claudeSignInNeeded)
        #expect(rig.model.safariSetup.needsSignIn)
        #expect(rig.model.offersAccuracySync)
        try await rig.settle()
        #expect(await rig.relaunched.bridge.automaticRequests.isEmpty)

        // A sync made at the Mac still reads, and exact figures end it for
        // good: the next start finds Claude signed in.
        rig.model.accuracySync()
        try await rig.relaunched.bridge.waitForAutomaticRequest()
        await rig.relaunched.bridge.send(browserEnvelope(five: 22, seven: 44))
        try await waitForClaudeValue(rig.model.$claudeSignInNeeded, matching: { !$0 })
        try rig.relaunch()
        #expect(!rig.model.claudeSignInNeeded)
    }

    @Test("The Safari Bridge's forced actions show only while it is not the version AUV needs")
    func forcedActionsFollowTheStatus() {
        #expect(!SafariBridgeSettingsSection.showsForceActions(.ready))
        #expect(SafariBridgeSettingsSection.showsForceActions(.outdated))
        #expect(SafariBridgeSettingsSection.showsForceActions(.needsRepair))
        #expect(SafariBridgeSettingsSection.showsForceActions(.missing))
        #expect(SafariBridgeSettingsSection.statusText(
            .outdated, bundled: "0.15.2", installed: ["0.15.1"], language: .simplifiedChinese
        ) == "版本不对：已装 0.15.1，需要 0.15.2。")
        #expect(SafariBridgeSettingsSection.statusText(
            .ready, bundled: "0.15.2", installed: ["0.15.2"], language: .english
        ) == "Up to date (0.15.2).")
    }
}
