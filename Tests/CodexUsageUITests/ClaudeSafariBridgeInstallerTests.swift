import Foundation
import Testing
@testable import CodexUsageUI

@Suite("Installing the Safari Bridge AUV carries", .timeLimit(.minutes(1)))
@MainActor
struct ClaudeSafariBridgeInstallerTests {
    nonisolated private static let pinned = ClaudeSafariBridgeIdentity(build: "202611062222", generation: "gen-pinned")

    /// A folder standing in for one Mac: AUV with its Bridge inside, and an
    /// Applications folder for the copy.
    @MainActor
    private final class Disk {
        let root: URL
        let app: URL
        let bundled: URL
        let applications: URL
        var copies: [URL] = []
        var registered: [URL] = []
        var launched: [URL] = []
        var forgotten: [URL] = []
        var quits = 0
        var launchSucceeds = true

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("auv-bridge-\(UUID().uuidString)", isDirectory: true)
            app = root.appendingPathComponent("Applications/AUV.app", isDirectory: true)
            bundled = app.appendingPathComponent(ClaudeSafariBridgeInstaller.bundledRelativePath, isDirectory: true)
            applications = root.appendingPathComponent("home/Applications", isDirectory: true)
            try Self.makeBridge(at: bundled, identity: ClaudeSafariBridgeInstallerTests.pinned)
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        static func makeBridge(at url: URL, identity: ClaudeSafariBridgeIdentity) throws {
            let contents = url.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: NSDictionary = [
                "CFBundleIdentifier": "com.silkrd.uma.safarihost",
                "CFBundleVersion": identity.build,
                "UMARuntimeGenerationID": identity.generation,
            ]
            try info.write(to: contents.appendingPathComponent("Info.plist"))
        }

        func installer(runsFromApplications: Bool = true) -> ClaudeSafariBridgeInstaller {
            var installer = ClaudeSafariBridgeInstaller(
                bundledBridge: bundled,
                expected: ClaudeSafariBridgeInstallerTests.pinned,
                appBundle: app,
                runsFromApplications: runsFromApplications,
                installDirectory: applications,
                // Like Launch Services, only apps that exist on disk are listed.
                installedCopies: { [unowned self] in
                    copies.filter { FileManager.default.fileExists(atPath: $0.path) }
                }
            )
            installer.register = { [unowned self] in registered.append($0) }
            installer.launch = { [unowned self] url in
                launched.append(url)
                return launchSucceeds
            }
            installer.quitRunning = { [unowned self] in quits += 1 }
            installer.discard = { try FileManager.default.removeItem(at: $0) }
            installer.forget = { [unowned self] in forgotten.append($0) }
            return installer
        }
    }

    @Test("With no Bridge installed it is missing, or AUV must move to Applications first")
    func missing() throws {
        let disk = try Disk()
        #expect(disk.installer().status() == .missing)
        #expect(disk.installer(runsFromApplications: false).status() == .appNotInApplications)
    }

    @Test("Only the pinned build and generation count as ready")
    func pinned() throws {
        let disk = try Disk()
        let installed = disk.applications.appendingPathComponent("AUV Safari Bridge.app")
        try Disk.makeBridge(at: installed, identity: Self.pinned)
        disk.copies = [installed]
        #expect(disk.installer().status() == .ready)

        try Disk.makeBridge(at: installed, identity: .init(build: "202611062222", generation: "older"))
        #expect(disk.installer().status() == .outdated)
        try Disk.makeBridge(at: installed, identity: .init(build: "202611060253", generation: "gen-pinned"))
        #expect(disk.installer().status() == .outdated)
    }

    @Test("A pinned copy that still has the download flag needs a repair, and installing clears the flag")
    func quarantinedCopyIsRepaired() async throws {
        let disk = try Disk()
        // The Bridge inside AUV carries the flag, as it does after a download.
        ClaudeSafariBridgeQuarantine.setForTest(disk.bundled)
        let installed = disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true)
        try FileManager.default.createDirectory(at: disk.applications, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: disk.bundled, to: installed)
        disk.copies = [installed]
        #expect(ClaudeSafariBridgeQuarantine.isQuarantined(installed))
        #expect(disk.installer().status() == .needsRepair)

        let target = try await disk.installer().install()
        #expect(target == installed)
        #expect(!ClaudeSafariBridgeQuarantine.isQuarantined(target))
        #expect(!ClaudeSafariBridgeQuarantine.isQuarantined(target.appendingPathComponent("Contents/Info.plist")))
        #expect(disk.installer().status() == .ready)
    }

    /// Safari may load the extension from any copy it knows of. An old copy
    /// left beside the new one is how an update could seem not to take.
    @Test("An older copy beside the pinned one is not ready, and updating removes it")
    func olderCopyBesideThePinnedOne() async throws {
        let disk = try Disk()
        let current = disk.applications.appendingPathComponent("AUV Safari Bridge.app")
        let older = disk.root.appendingPathComponent("Applications/AUV Safari Bridge.app")
        try Disk.makeBridge(at: current, identity: Self.pinned)
        try Disk.makeBridge(at: older, identity: .init(build: "202610282230", generation: "older"))
        disk.copies = [current, older]
        #expect(disk.installer().status() == .outdated)

        _ = try await disk.installer().install()
        #expect(!FileManager.default.fileExists(atPath: older.path))
        #expect(disk.forgotten.contains(older))
        #expect(disk.installer().status() == .ready)
    }

    @Test("Force uninstall quits the Bridge and removes every copy")
    func uninstallRemovesEveryCopy() async throws {
        let disk = try Disk()
        let current = disk.applications.appendingPathComponent("AUV Safari Bridge.app")
        let older = disk.root.appendingPathComponent("Applications/AUV Safari Bridge.app")
        try Disk.makeBridge(at: current, identity: Self.pinned)
        try Disk.makeBridge(at: older, identity: .init(build: "202610282230", generation: "older"))
        disk.copies = [current, older]

        try await disk.installer().uninstall()
        #expect(disk.quits == 1)
        #expect(Set(disk.forgotten) == [current, older])
        #expect(!FileManager.default.fileExists(atPath: current.path))
        #expect(!FileManager.default.fileExists(atPath: older.path))
        #expect(disk.installer().status() == .missing)
        // The Bridge inside AUV is never touched.
        #expect(FileManager.default.fileExists(atPath: disk.bundled.path))
    }

    @Test("Force reinstall puts one fresh copy in ~/Applications and starts it")
    func reinstallLeavesOneFreshCopy() async throws {
        let disk = try Disk()
        let older = disk.root.appendingPathComponent("Applications/AUV Safari Bridge.app")
        try Disk.makeBridge(at: older, identity: .init(build: "202610282230", generation: "older"))
        disk.copies = [older]

        let target = try await disk.installer().reinstall()
        #expect(target == disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true))
        #expect(!FileManager.default.fileExists(atPath: older.path))
        disk.copies = [target]
        #expect(disk.installer().status() == .ready)
        #expect(disk.launched == [target])
    }

    @Test("The copy inside AUV and one in the Trash are not an install")
    func ignoresOwnCopyAndTrash() throws {
        let disk = try Disk()
        let trashed = disk.root.appendingPathComponent("home/.Trash/AUV Safari Bridge.app")
        try Disk.makeBridge(at: trashed, identity: Self.pinned)
        disk.copies = [disk.bundled, trashed]
        #expect(disk.installer().status() == .missing)
    }

    @Test("A copy outside the Applications folders is neither ready nor replaced in place")
    func ignoresCopiesOutsideApplications() async throws {
        let disk = try Disk()
        // Launch Services remembers Bridges inside release packages on a drive.
        let package = disk.root.appendingPathComponent("Volumes/HE/DEV/UMA/Packages/old/AUV Safari Bridge.app")
        try Disk.makeBridge(at: package, identity: .init(build: "1", generation: "old"))
        let pinnedPackage = disk.root.appendingPathComponent("Volumes/HE/DEV/UMA/Packages/new/AUV Safari Bridge.app")
        try Disk.makeBridge(at: pinnedPackage, identity: Self.pinned)
        let current = disk.applications.appendingPathComponent("AUV Safari Bridge.app")
        try Disk.makeBridge(at: current, identity: .init(build: "2", generation: "current"))
        disk.copies = [package, pinnedPackage, current]
        var installer = disk.installer()
        installer.applicationFolders = [disk.root.appendingPathComponent("Applications"), disk.applications]
        #expect(installer.status() == .outdated)
        let target = try await installer.install()
        #expect(target.path == current.path)
        #expect(ClaudeSafariBridgeIdentity.of(app: current) == Self.pinned)
        #expect(ClaudeSafariBridgeIdentity.of(app: package) == .init(build: "1", generation: "old"))
        disk.copies = [package, pinnedPackage]
        #expect(installer.status() == .missing)
    }

    @Test("Installing copies the Bridge to Applications, registers and starts it")
    func installs() async throws {
        let disk = try Disk()
        let installer = disk.installer()
        let target = try await installer.install()
        #expect(target == disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true))
        #expect(ClaudeSafariBridgeIdentity.of(app: target) == Self.pinned)
        #expect(disk.registered == [target])
        #expect(disk.launched == [target])
        #expect(disk.quits == 1)
        disk.copies = [target]
        #expect(installer.status() == .ready)
    }

    @Test("An outdated copy is replaced where it is")
    func replacesInPlace() async throws {
        let disk = try Disk()
        let elsewhere = disk.root.appendingPathComponent("Applications/AUV Safari Bridge.app")
        try Disk.makeBridge(at: elsewhere, identity: .init(build: "1", generation: "old"))
        disk.copies = [elsewhere]
        let target = try await disk.installer().install()
        #expect(target.path == elsewhere.path)
        #expect(ClaudeSafariBridgeIdentity.of(app: elsewhere) == Self.pinned)
        #expect(!FileManager.default.fileExists(atPath: disk.applications.path))
    }

    @Test("A copy still named UMA Safari Bridge is replaced by AUV Safari Bridge in its folder")
    func replacesLegacyName() async throws {
        let disk = try Disk()
        let legacy = disk.applications.appendingPathComponent("UMA Safari Bridge.app", isDirectory: true)
        try Disk.makeBridge(at: legacy, identity: .init(build: "1", generation: "old"))
        disk.copies = [legacy]
        #expect(disk.installer().status() == .outdated)
        let target = try await disk.installer().install()
        #expect(target == disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true))
        #expect(ClaudeSafariBridgeIdentity.of(app: target) == Self.pinned)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(disk.forgotten == [legacy])
        disk.copies = [target]
        #expect(disk.installer().status() == .ready)
    }

    @Test("Nothing is copied while AUV runs from a temporary location")
    func refusesWhenTranslocated() async throws {
        let disk = try Disk()
        await #expect(throws: ClaudeSafariBridgeInstallError.appNotInApplications) {
            _ = try await disk.installer(runsFromApplications: false).install()
        }
        #expect(disk.launched.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: disk.applications.path))
    }

    @Test("A Bridge that will not start is reported")
    func reportsLaunchFailure() async throws {
        let disk = try Disk()
        disk.launchSucceeds = false
        await #expect(throws: ClaudeSafariBridgeInstallError.launchFailed) {
            _ = try await disk.installer().install()
        }
    }

    @Test("Setup goes step by step, and each step's words read in both languages")
    func setupSteps() {
        func setup(_ bridge: ClaudeSafariBridgeStatus, enabled: Bool? = nil, site: Bool = false,
                   signIn: Bool = false, exact: Bool = false) -> ClaudeSafariSetup.Step {
            ClaudeSafariSetup(bridge: bridge, extensionEnabled: enabled, needsSiteAccess: site,
                              needsSignIn: signIn, hasExactReading: exact).nextStep
        }
        #expect(setup(.appNotInApplications) == .moveToApplications)
        #expect(setup(.missing) == .installBridge)
        #expect(setup(.outdated, exact: true) == .updateBridge)
        #expect(setup(.needsRepair) == .repairBridge)
        #expect(setup(.ready, enabled: false) == .enableExtension)
        #expect(setup(.ready, enabled: true, site: true) == .allowSite)
        #expect(setup(.ready, signIn: true) == .signIn)
        #expect(setup(.ready) == .syncOnce)
        #expect(setup(.ready, enabled: true, exact: true) == .done)
        // Safari not saying whether the extension is on is not a reason to stop.
        #expect(setup(.ready, enabled: nil, exact: true) == .done)
        for language in [AppLanguage.english, .simplifiedChinese] {
            for step in [ClaudeSafariSetup.Step.moveToApplications, .installBridge, .updateBridge, .repairBridge,
                         .enableExtension, .allowSite, .signIn, .syncOnce] {
                let copy = ClaudeSafariSetupCopy.step(step, language: language)
                #expect(!copy.title.isEmpty && !copy.message.isEmpty)
            }
            #expect(ClaudeSafariSetupCopy.step(.enableExtension, language: language).message
                .contains("AUV Browser Companion for Claude"))
        }
    }

    @Test("Both alerts and every failure read in both languages")
    func copy() {
        for language in [AppLanguage.english, .simplifiedChinese] {
            let text = ClaudeSafariBridgeCopy.installed(language: language)
            #expect(text.body.contains("claude.ai"))
            #expect(text.body.contains("AUV Browser Companion for Claude"))
            for error in [ClaudeSafariBridgeInstallError.appNotInApplications, .launchFailed, .copyFailed, .notBundled, .oldCopyInUse] {
                let (title, body) = ClaudeSafariBridgeCopy.failed(error, language: language)
                #expect(!title.isEmpty && !body.isEmpty)
            }
        }
    }

    @Test("An old copy that can't be moved to the Trash is reported as in use")
    func oldCopyInUse() async throws {
        let disk = try Disk()
        let current = disk.applications.appendingPathComponent("AUV Safari Bridge.app")
        try Disk.makeBridge(at: current, identity: .init(build: "1", generation: "old"))
        disk.copies = [current]
        var installer = disk.installer()
        installer.discard = { _ in throw CocoaError(.fileWriteNoPermission) }
        await #expect(throws: ClaudeSafariBridgeInstallError.oldCopyInUse) {
            _ = try await installer.install()
        }
    }

    @Test("A copy in the Trash is forgotten by Safari on install and listed as stray")
    func trashedCopyIsForgotten() async throws {
        let disk = try Disk()
        let trashed = disk.root.appendingPathComponent("home/.Trash/AUV Safari Bridge.app")
        try Disk.makeBridge(at: trashed, identity: .init(build: "1", generation: "old"))
        disk.copies = [trashed, disk.bundled]
        #expect(disk.installer().strayCopies == [trashed])
        _ = try await disk.installer().install()
        #expect(disk.forgotten.contains(trashed))
        #expect(FileManager.default.fileExists(atPath: trashed.path))
    }

    private func model(defaults: UserDefaults) -> (ClaudeBrowserSettingsModel, ClaudeBrowserConsentStore) {
        let consent = ClaudeBrowserConsentStore(defaults: defaults)
        let model = ClaudeBrowserSettingsModel(
            connector: BrowserConnectorFixture(consent: false).connector(),
            consentStore: consent,
            safariIsRunning: { true }
        )
        return (model, consent)
    }

    @Test("A helper that worked and then went missing is put back without asking")
    func restoresMissingHelper() async throws {
        let suite = "auv-bridge-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let (model, consent) = model(defaults: defaults)
        let disk = try Disk()
        let target = disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true)
        try Disk.makeBridge(at: target, identity: Self.pinned)
        disk.copies = [target]
        var alerts = 0
        model.useSafariBridge(disk.installer(), alerts: ClaudeSafariBridgeAlerts(
            installed: { alerts += 1; return false }, failed: { _ in alerts += 1 }
        ))
        #expect(model.safariBridgeStatus == .ready)
        #expect(consent.safariBridgeWanted)

        // Moved to the Trash by mistake.
        try FileManager.default.removeItem(at: target)
        model.refreshSafariBridgeStatus()
        try await waitForClaudeValue(model.$safariBridgeStatus, matching: { $0 == .ready })
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        #expect(disk.launched.count == 1)
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(alerts == 0)
        #expect(model.safariBridgeRestoredAt != nil)
        #expect(model.safariBridgeFailure == nil)
    }

    @Test("Someone who had exact Claude readings through Safari before this was kept gets it put back too")
    func restoresForEarlierUsers() async throws {
        let suite = "auv-bridge-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let (model, consent) = model(defaults: defaults)
        consent.consentGranted = true
        consent.safariSetupFinished = true
        #expect(consent.safariBridgeWanted)
        let disk = try Disk()
        let target = disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true)
        disk.copies = [target]
        model.useSafariBridge(disk.installer(), alerts: ClaudeSafariBridgeAlerts(installed: { false }, failed: { _ in }))
        try await waitForClaudeValue(model.$safariBridgeStatus, matching: { $0 == .ready })
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        #expect(disk.launched.count == 1)
        // Removed on purpose, it stays removed.
        consent.safariBridgeWanted = false
        #expect(!consent.safariBridgeWanted)
    }

    @Test("A helper never installed, or removed in AUV's settings, is not put back")
    func leavesUnwantedHelperAlone() async throws {
        let suite = "auv-bridge-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let (model, consent) = model(defaults: defaults)
        let disk = try Disk()
        let target = disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true)
        disk.copies = [target]
        let alerts = ClaudeSafariBridgeAlerts(installed: { false }, failed: { _ in })
        model.useSafariBridge(disk.installer(), alerts: alerts)
        #expect(model.safariBridgeStatus == .missing)
        #expect(!model.actionInProgress)
        #expect(disk.launched.isEmpty)

        // Installed once, then removed on purpose.
        try Disk.makeBridge(at: target, identity: Self.pinned)
        model.refreshSafariBridgeStatus()
        #expect(consent.safariBridgeWanted)
        model.forceUninstallSafariBridge()
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        #expect(model.safariBridgeStatus == .missing)
        #expect(!consent.safariBridgeWanted)
        model.refreshSafariBridgeStatus()
        #expect(!model.actionInProgress)
        #expect(disk.launched.isEmpty)
    }

    @Test("A fix AUV tries by itself that fails is shown, not alerted, and not retried")
    func failedQuietFix() async throws {
        let suite = "auv-bridge-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let (model, _) = model(defaults: defaults)
        let disk = try Disk()
        let current = disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true)
        try Disk.makeBridge(at: current, identity: .init(build: "1", generation: "old"))
        disk.copies = [current]
        var installer = disk.installer()
        installer.discard = { _ in throw CocoaError(.fileWriteNoPermission) }
        var alerts = 0
        model.useSafariBridge(installer, alerts: ClaudeSafariBridgeAlerts(
            installed: { alerts += 1; return false }, failed: { _ in alerts += 1 }
        ))
        try await waitForClaudeValue(model.$safariBridgeFailure, matching: { $0 != nil })
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        #expect(model.safariBridgeFailure == .oldCopyInUse)
        #expect(model.safariBridgeStatus == .outdated)
        #expect(alerts == 0)
        model.refreshSafariBridgeStatus()
        #expect(!model.actionInProgress)
        #expect(disk.quits == 1)
    }

    @Test("Before the Bridge is set up, Claude's page asks for it and no sync runs")
    func modelAsksForBridge() async throws {
        let fixture = BrowserConnectorFixture(consent: true)
        let suite = "auv-bridge-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let consent = ClaudeBrowserConsentStore(defaults: defaults)
        consent.consentGranted = true
        let model = ClaudeBrowserSettingsModel(
            connector: fixture.connector(),
            consentStore: consent,
            safariIsRunning: { true }
        )
        model.connectWithConsent()
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })

        let disk = try Disk()
        var shownInstalled = 0
        model.useSafariBridge(disk.installer(), alerts: ClaudeSafariBridgeAlerts(
            installed: { shownInstalled += 1; return false },
            failed: { _ in Issue.record("install should not fail") }
        ))
        #expect(model.agentControlState == .safariSetupIncomplete(.installBridge))
        #expect(!model.accuracySyncForRefreshAll())

        // The page's one button installs it, and then the page is back to normal.
        disk.copies = [disk.applications.appendingPathComponent("AUV Safari Bridge.app", isDirectory: true)]
        model.connectWithConsent()
        try await waitForClaudeValue(model.$safariBridgeStatus, matching: { $0 == .ready })
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        #expect(disk.launched.count == 1)
        #expect(shownInstalled == 1)
        // With the Bridge in place, the page moves on to the last step.
        #expect(model.agentControlState == .safariSetupIncomplete(.syncOnce))

        // Once an exact reading has arrived, a restart that brings the reading
        // back as stale does not ask to sync once again.
        consent.safariSetupFinished = true
        let restarted = ClaudeBrowserSettingsModel(
            connector: fixture.connector(),
            consentStore: consent,
            safariIsRunning: { true }
        )
        restarted.connectWithConsent()
        try await waitForClaudeValue(restarted.$actionInProgress, matching: { !$0 })
        restarted.useSafariBridge(disk.installer(), alerts: ClaudeSafariBridgeAlerts(
            installed: { false }, failed: { _ in }
        ))
        try await waitForClaudeValue(restarted.$safariBridgeStatus, matching: { $0 == .ready })
        #expect(restarted.safariSetup.nextStep == .done)
        #expect(restarted.agentControlState != .safariSetupIncomplete(.syncOnce))
    }
}

extension ClaudeSafariBridgeQuarantine {
    /// Marks a folder and its contents as downloaded, like Archive Utility does.
    static func setForTest(_ url: URL) {
        let value = Array("0083;00000000;Safari;".utf8)
        setxattr(url.path, attribute, value, value.count, 0, XATTR_NOFOLLOW)
        guard let items = FileManager.default.enumerator(atPath: url.path) else { return }
        for case let item as String in items {
            setxattr(url.appendingPathComponent(item).path, attribute, value, value.count, 0, XATTR_NOFOLLOW)
        }
    }
}

@Suite("SafariServices replies", .timeLimit(.minutes(1)))
@MainActor
struct ClaudeSafariServicesReplyTests {
    /// Asked from the main actor, as the app asks after installing the Bridge.
    /// SafariServices replies on its own XPC queue; builds 2026111502 and
    /// 2026111503 trapped there. Whatever Safari answers here, the app must
    /// get the answer back without quitting.
    @Test("Asking Safari about the extension from the main actor returns instead of trapping")
    func extensionStateReplyIsSafeOffMain() async {
        let enabled = await ClaudeSafariBridgeProcess.extensionEnabled()
        #expect(enabled == nil || enabled == true || enabled == false)
    }
}

@Suite("Quitting a running Safari Bridge before it is replaced")
@MainActor
struct ClaudeSafariBridgeQuitTests {
    /// Copies that quit when asked are never force-quit.
    @Test("A Bridge that quits when asked is not force-quit")
    func politeQuit() async {
        var terminated = [false, false]
        var forced: [Int] = []
        await ClaudeSafariBridgeProcess.stop(
            count: 2,
            terminate: { terminated[$0] = true },
            forceTerminate: { forced.append($0) },
            isTerminated: { terminated[$0] },
            grace: .milliseconds(200), settle: .milliseconds(200), poll: .milliseconds(10)
        )
        #expect(terminated == [true, true])
        #expect(forced.isEmpty)
    }

    /// A copy still running after the grace period is force-quit, so its app
    /// can go to the Trash without the process living on there.
    @Test("A Bridge that ignores the request is force-quit after the grace period")
    func forceQuit() async {
        // The first copy quits; the second ignores the polite request.
        var terminated = [false, false]
        var forced: [Int] = []
        await ClaudeSafariBridgeProcess.stop(
            count: 2,
            terminate: { if $0 == 0 { terminated[0] = true } },
            forceTerminate: { forced.append($0); terminated[$0] = true },
            isTerminated: { terminated[$0] },
            grace: .milliseconds(100), settle: .milliseconds(100), poll: .milliseconds(10)
        )
        #expect(forced == [1])
        #expect(terminated == [true, true])
    }

    /// 2026-12-22: an update put the new Bridge in place, macOS started the old
    /// one from the Trash, and every read was refused until it was quit by hand.
    @Test("A Bridge that comes up from the Trash makes way for the installed one")
    func notFromTheTrash() async {
        let old = URL(fileURLWithPath: "/Users/someone/.Trash/AUV Safari Bridge.app", isDirectory: true)
        var opened = 0
        var stopped: [URL] = []
        let launched = await ClaudeSafariBridgeProcess.launch(
            open: { opened += 1; return opened },
            trashedCopy: { $0 == 1 ? old : nil },
            stop: { _, copy in stopped.append(copy) }
        )
        #expect(launched && opened == 2 && stopped == [old])

        // Never for ever, and a copy that will not open is a failure at once.
        opened = 0
        #expect(await !ClaudeSafariBridgeProcess.launch(
            open: { opened += 1; return opened }, trashedCopy: { _ in old }, stop: { _, _ in }
        ))
        #expect(opened == 3)
        #expect(await !ClaudeSafariBridgeProcess.launch(
            open: { nil as Int? }, trashedCopy: { _ in nil }, stop: { _, _ in }
        ))
    }

    @Test("A helper that runs is found by its program, and not opened a second time")
    func runningHelperIsFoundByItsProgram() {
        let app = URL(fileURLWithPath: "/Users/x/Applications/AUV Safari Bridge.app", isDirectory: true)
        let program = "/Contents/MacOS/UMASafariBridgeHost"
        #expect(ClaudeSafariBridgeProcess.isRunning(app, executablePaths: ["/bin/zsh", app.path + program]))
        // Neither its extension nor another copy is the helper.
        #expect(!ClaudeSafariBridgeProcess.isRunning(app, executablePaths: [
            app.path + "/Contents/PlugIns/ClaudeBrowserCompanion.appex/Contents/MacOS/ClaudeBrowserCompanion",
            "/Users/x/.Trash/AUV Safari Bridge.app" + program,
        ]))
        // The kernel's list has at least this very process.
        let own = ClaudeSafariBridgeProcess.executablePath(of: getpid())
        #expect(own != nil && ClaudeSafariBridgeProcess.runningExecutablePaths().contains(own ?? ""))
    }

    @Test("Only a copy in the Trash counts as one", arguments: [
        ("/Users/someone/.Trash/AUV Safari Bridge.app/Contents/MacOS/UMASafariBridgeHost",
         "/Users/someone/.Trash/AUV Safari Bridge.app"),
        ("/Volumes/Disk/.Trashes/501/AUV Safari Bridge 2.app/Contents/MacOS/UMASafariBridgeHost",
         "/Volumes/Disk/.Trashes/501/AUV Safari Bridge 2.app"),
        ("/Users/someone/Applications/AUV Safari Bridge.app/Contents/MacOS/UMASafariBridgeHost", nil),
    ] as [(String, String?)])
    func trashedApp(executable: String, app: String?) {
        #expect(ClaudeSafariBridgeProcess.trashedApp(executablePath: executable)?.path == app)
    }

    @Test("With nothing running, nothing is asked to quit")
    func nothingRunning() async {
        var calls = 0
        await ClaudeSafariBridgeProcess.stop(
            count: 0,
            terminate: { _ in calls += 1 },
            forceTerminate: { _ in calls += 1 },
            isTerminated: { _ in true }
        )
        #expect(calls == 0)
    }
}
