import AppKit
import ClaudeBrowserBridgeProtocol
import Foundation

extension UsageMonitorRuntime {
    /// The guide of the running app.
    @MainActor
    public func makeSetupGuide() -> AUVSetupGuide {
        let live = AUVSetupLive(runtime: self), browser = UsageBrowserModel.shared
        return AUVSetupGuide(actions: live.actions, offersChrome: browser.offersChrome && live.chromeIsHere,
                             browser: live.likelyBrowser, defaults: .standard)
    }
}

extension UsageMonitorRuntime {
    /// Someone has just signed in at a site AUV could not read: it is read once,
    /// for the guide if that is open.
    @MainActor
    public func followSignIns() {
        let live = AUVSetupLive(runtime: self)
        AUVSignedInSignal.observe { provider in
            Task { @MainActor in
                guard let agent = AUVSetupGuide.webAgents.first(where: { $0.rawValue.lowercased() == provider }),
                      AUVSetupGuide.current?.signedIn(agent) != true else { return }
                live.readAfterSignIn(agent)
            }
        }
    }
}

/// What the guide asks of the running app.
@MainActor
private final class AUVSetupLive {
    private let store: UsageStore
    private let claude: ClaudeBrowserSettingsModel
    private let gemini: GeminiSettingsModel?
    private let preferences: ApplicationPreferences
    private let browser = UsageBrowserModel.shared
    private let health = SafariHelperHealth.shared
    /// Since when the extension is on: what a read found before says nothing.
    private var onSince: Date?
    /// Since when the guide checks the sites, and when each was last asked.
    private var checkSince: Date?
    private var askedAt: [ProviderProductID: Date] = [:]
    /// The request of Claude's that was taken.
    private var claudeTaken: Date?

    init(runtime: UsageMonitorRuntime) {
        store = runtime.store
        claude = runtime.claudeSettings
        gemini = runtime.geminiSettings
        preferences = runtime.preferences
    }

    var chromeIsHere: Bool { Self.isInstalled(.chrome) }

    /// The browser in use; for someone new, Chrome if that is where links open.
    var likelyBrowser: UsageBrowser {
        guard UserDefaults.standard.string(forKey: UsageBrowser.preferenceKey) == nil, browser.offersChrome, chromeIsHere,
              let page = URL(string: "https://example.com"), let usual = NSWorkspace.shared.urlForApplication(toOpen: page)
        else { return browser.browser }
        return Bundle(url: usual)?.bundleIdentifier == UsageBrowser.chrome.bundleIdentifier ? .chrome : browser.browser
    }

    private static func isInstalled(_ browser: UsageBrowser) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleIdentifier) != nil
    }

    var actions: AUVSetupActions {
        AUVSetupActions(
            agree: { AUVConsent.app.give() },
            withdraw: { [self] in
                browser.withdrawChrome()
                await claude.withdrawSafariBridge()
            },
            lookAround: { if self.store.agentSettings?.initialScanCompleted != true { await self.store.searchForAgents() } },
            hasAntigravity: { FileManager.default.isExecutableFile(atPath: AntigravityReadOnlyCLIClient.executablePath) }, alreadyOn: alreadyOn, turnOn: turnOn, turnOff: turnOff, settleIn: AUVInstallerDisk.eject,
            use: { self.browser.choose($0) },
            wear: { [preferences] in
                guard $0 != AUVLook.current || preferences.value(for: UMAApplicationPreferenceKeys.ownLook) else { return }
                preferences.set($0.rawValue, for: UMAApplicationPreferenceKeys.look)
                preferences.set(false, for: UMAApplicationPreferenceKeys.ownLook)
                if let style = AUVWelcomeSound.Style(rawValue: $0.rawValue) { AUVWelcomeSound.playNote(style) }
            },
            wearPlain: { [preferences] in
                preferences.set(AUVLook.standard.rawValue, for: UMAApplicationPreferenceKeys.look)
                preferences.set(false, for: UMAApplicationPreferenceKeys.ownLook)
            },
            installHelper: installHelper,
            reinstallHelper: { self.claude.forceReinstallSafariBridge(quiet: true) },
            openExtensionPage: openExtensionPage,
            openByHand: { self.browser.openExtensionsPageAndFolder() },
            reopenBrowser: reopenBrowser,
            openSite: openSite,
            showBrowser: { [browser] in
                NSRunningApplication.runningApplications(withBundleIdentifier: browser.browser.bundleIdentifier).first?.activate()
            },
            read: read,
            beginCheck: { [self] in (checkSince, askedAt) = (Date(), [:]) },
            look: look, facts: facts,
            greet: { [store] in AUVWelcomeSound.play(store.language) },
            finish: { await self.store.refresh() }
        )
    }

    // MARK: Agents

    private func isOn(_ agent: ProviderProductID) -> Bool {
        guard let id = AgentConnectorID(rawValue: agent.settingsProviderID) else { return false }
        return store.agentSettings?.isMonitoringEnabled(for: id) == true
    }

    private func alreadyOn() -> Set<ProviderProductID> {
        var on = Set(AUVSetupGuide.webAgents.filter { $0 != .claude && isOn($0) })
        if claude.consentGranted, isOn(.claude) { on.insert(.claude) }
        if store.monitorConsentGranted, isOn(.codex) { on.insert(.codex) }
        return on
    }

    /// The person has chosen the agent and agreed to what AUV reads for it.
    private func turnOn(_ agents: Set<ProviderProductID>) {
        for agent in agents {
            guard let id = AgentConnectorID(rawValue: agent.settingsProviderID) else { continue }
            store.agentSettings?.setMonitoringEnabled(true, for: id)
        }
        if agents.contains(.codex) { store.handleLocalAccessDecision(true) }
        if agents.contains(.claude), !claude.consentGranted { claude.connectWithConsent() }
    }

    private func turnOff(_ agents: Set<ProviderProductID>) {
        for agent in agents where isOn(agent) {
            guard let id = AgentConnectorID(rawValue: agent.settingsProviderID) else { continue }
            store.agentSettings?.setMonitoringEnabled(false, for: id)
        }
    }

    // MARK: The browser

    private func installHelper() {
        switch browser.browser {
        case .safari: claude.installSafariBridge(quiet: true)
        case .chrome: browser.connectChrome()
        }
    }

    private func openExtensionPage() {
        switch browser.browser {
        case .safari: claude.openSafariExtensionSettings()
        case .chrome:
            if health.has(.siteAccess) || browser.storePage == nil { browser.openExtensionsPage() } else { browser.openStorePage() }
        }
    }

    private func look() {
        switch browser.browser {
        case .safari: claude.refreshSafariBridgeNotice()
        case .chrome: browser.refresh()
        }
    }

    /// Asks the browser to quit, never forces it, and opens it again. False when
    /// it stays: it may be asking the person about something unsaved.
    private func reopenBrowser() async -> Bool {
        let chosen = browser.browser
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: chosen.bundleIdentifier)
        running.forEach { $0.terminate() }
        for _ in 0..<50 where !running.allSatisfy(\.isTerminated) { try? await Task.sleep(for: .milliseconds(200)) }
        guard running.allSatisfy(\.isTerminated),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: chosen.bundleIdentifier) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        guard (try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)) != nil else { return false }
        // What was found before it quit says nothing about it now.
        onSince = nil
        health.forgetAll()
        try? await Task.sleep(for: .seconds(3))
        look()
        try? await Task.sleep(for: .seconds(1))
        return true
    }

    private func openSite(_ agent: ProviderProductID) {
        guard let site = browser.sites().first(where: { $0.agent == agent }) else { return }
        browser.openSite(site)
    }

    func readAfterSignIn(_ agent: ProviderProductID) {
        guard alreadyOn().contains(agent), browser.browser.isRunning,
              Date().timeIntervalSince(askedAt[agent] ?? .distantPast) >= 10 else { return }
        read(agent)
    }

    /// With the browser closed it is opened first, behind everything else.
    private func read(_ agent: ProviderProductID) {
        guard browser.browser.isRunning else {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.browser.bundleIdentifier) else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            Task {
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                try? await Task.sleep(for: .seconds(4))
                if browser.browser.isRunning { read(agent) }
            }
            return
        }
        let asked = Date()
        askedAt[agent] = asked
        // Right after the other browser was chosen, reads still go to the first.
        Task {
            await browser.settled()
            if agent == .claude { await readClaude(asked) } else { ask(agent) }
        }
    }

    /// Claude's read is refused while something else of Claude's is under way,
    /// so it is asked for until it is taken.
    private func readClaude(_ asked: Date) async {
        while askedAt[.claude] == asked, Date().timeIntervalSince(asked) < AUVSetupGuide.readWait,
              (claude.lastExactAt ?? .distantPast) < asked {
            if claude.readForSetup() { claudeTaken = asked; return }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    private func ask(_ agent: ProviderProductID) {
        // One that is still being read is left to finish.
        switch agent {
        case .gemini: if gemini?.state != .reading { gemini?.readForRefreshAll() }
        case .workBuddy: if WorkBuddyWebSettingsModel.current?.state != .reading { WorkBuddyWebSettingsModel.current?.readForRefreshAll() }
        case .libTV: if LibTVWebSettingsModel.current?.state != .reading { LibTVWebSettingsModel.current?.readForRefreshAll() }
        case .grok, .jimeng:
            let page = WebPageSettingsModel.current[agent == .grok ? .grok : .jimeng]
            if page?.state != .reading { page?.readForRefreshAll() }
        case .claude, .codex, .antigravity: break
        }
    }

    // MARK: What is true now

    private func facts() -> AUVSetupFacts {
        var facts = AUVSetupFacts(browser: browser.browser)
        facts.browserSince = NSRunningApplication.runningApplications(withBundleIdentifier: browser.browser.bundleIdentifier)
            .first.map { $0.launchDate ?? .distantPast }
        switch browser.browser {
        case .safari:
            facts.helper = safariHelper
            facts.companion = claude.managesSafariBridge ? safariExtension : .on
        case .chrome:
            let chrome = browser.chrome
            facts.chromeInstalled = chromeIsHere
            facts.helper = switch chrome.failure {
            case .appNotInApplications: .notInApplications
            case .copyFailed, .notBundled: .failed(.copyFailed)
            case nil: chrome.prepared ? .ready : .missing
            }
            facts.companion = chrome.connected || (chrome.connectedBefore && !chrome.silent) ? .on
                : (chrome.connectedBefore ? .asleep : .off)
        }
        if facts.companion == .on { onSince = onSince ?? Date() } else if facts.companion != .asleep { onSince = nil }
        facts.sites = browser.sites().map { .init(agent: $0.agent, state: state($0)) }
        // Ticked, and still no answer to a read made since.
        if facts.companion == .on, browser.browser == .safari, let onSince,
           health.entries.values.contains(where: { $0.at > onSince.addingTimeInterval(20) && ($0.issue == .extensionSilent || $0.issue == .oldExtension) }) {
            facts.companion = .asleep
        }
        return facts
    }

    private var safariHelper: AUVSetupFacts.Helper {
        if claude.safariBridgeInstalling { return .working }
        switch claude.safariBridgeNoticeStatus {
        case .ready: return .ready
        case .appNotInApplications: return .notInApplications
        case .missing, .outdated, .needsRepair: return claude.safariBridgeFailure.map(AUVSetupFacts.Helper.failed) ?? .missing
        }
    }

    private var safariExtension: AUVSetupFacts.Extension {
        switch claude.safariExtensionState {
        case .on: .on
        case .off: .off
        case .notFound: .asleep
        case .unknown: .unknown
        }
    }

    /// What a read since the check began has found; before that, nothing.
    private func state(_ site: UsageBrowserModel.Site) -> AUVSetupFacts.Site {
        guard let checkSince = checkSince.map({ max($0, askedAt[site.agent] ?? $0) }) else { return .waiting }
        if site.agent == .claude {
            if let read = claude.lastExactAt, read >= checkSince { return .read }
            // It takes a moment from asking until Claude's read is under way.
            guard let asked = askedAt[.claude], claudeTaken == asked, Date().timeIntervalSince(asked) >= 3,
                  claude.browserAccuracyState != .syncing, !claude.actionInProgress else { return .waiting }
            if claude.safariSiteAccessNeeded { return .needsAccess }
            return claude.claudeSignInNeeded ? .needsSignIn : .later
        }
        guard let entry = SafariHelperHealth.Agent.allCases.first(where: { $0.product == site.agent }).flatMap({ health.entries[$0] }),
              entry.at >= checkSince else { return .waiting }
        if entry.issue == .siteAccess { return .needsAccess }
        return switch entry.signIn {
        case .signedIn: .read
        case .signedOut: .needsSignIn
        case .unknown: .later
        }
    }
}
