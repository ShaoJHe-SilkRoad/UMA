import AppKit
import ClaudeBrowserBridgeProtocol
import Combine
import Foundation

/// Which browser AUV reads the web agents' usage through, and, for Chrome, how
/// far it is set up. The Safari side is `ClaudeBrowserSettingsModel`'s.
@MainActor
public final class UsageBrowserModel: ObservableObject {
    public static let shared = UsageBrowserModel()

    /// The three steps, in order.
    enum ChromeStep: Int, CaseIterable, Sendable {
        /// AUV puts its extension and its bridge in place.
        case connect
        /// The person loads the extension in Chrome.
        case loadExtension
        /// The person signs in to the sites in Chrome.
        case signIn
    }

    struct ChromeSetup: Equatable, Sendable {
        var chromeInstalled = true
        var chromeRunning = false
        /// The extension's folder and the file for Chrome are in place.
        var prepared = false
        var failure: ChromeCompanionInstallError?
        /// The extension answers AUV now.
        var connected = false
        /// It has answered AUV before, on this Mac.
        var connectedBefore = false
        /// The release that last answered; one from the store may be ahead.
        var extensionVersion: String?
        /// Chrome has been running for a while and the extension stays away.
        var silent = false

        /// With Chrome closed the extension cannot answer, so what it did last
        /// time counts.
        var extensionLoaded: Bool { connected || (!chromeRunning && connectedBefore) }
        /// Reads can be tried.
        var canRead: Bool { chromeInstalled && prepared && extensionLoaded }
        /// The person's steps are done. Chrome that has just opened gets a
        /// moment for its extension before the steps are shown again.
        var isSetUp: Bool { chromeInstalled && prepared && connectedBefore && !silent }
    }

    /// One site AUV reads for an agent the person has turned on.
    struct Site: Equatable, Identifiable, Sendable {
        enum SignIn: Equatable, Sendable { case unknown, signedIn, signedOut }
        let agent: ProviderProductID
        let page: URL
        let signIn: SignIn
        var id: ProviderProductID { agent }
    }

    @Published public private(set) var browser: UsageBrowser
    @Published private(set) var chrome = ChromeSetup()

    /// Asked for whenever the sites are shown.
    var sites: @MainActor () -> [Site] = { [] }
    /// Step 3, for one site: its page in the chosen browser, in front.
    var openSite: @MainActor (Site) -> Void = { UsageBrowser.current.open($0.page) }
    /// The chosen browser has just become ready to read through.
    public var refreshAll: @MainActor () -> Void = {}
    /// The choice changed: the connection and Claude's own state follow.
    var browserChanged: @MainActor (UsageBrowser) async -> Void = { _ in }

    /// Claude's own settings, which hold its sign-in and the Safari helper.
    private(set) var claude: ClaudeBrowserSettingsModel?
    private var claudeChanges: AnyCancellable?
    /// The sites as last shown; a change draws them again.
    @Published private(set) var knownSites: [Site] = []

    func follow(_ claude: ClaudeBrowserSettingsModel) {
        self.claude = claude
        // Announced before they happen, so looked at a moment later.
        claudeChanges = claude.objectWillChange
            .merge(with: SafariHelperHealth.shared.objectWillChange)
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] in
                guard let self else { return }
                let next = self.sites()
                if next != self.knownSites { self.knownSites = next }
            }
    }

    private let defaults: UserDefaults
    private var installer: ChromeCompanionInstaller?
    /// Held while AUV reads through Chrome: the extension's icon is then in
    /// colour.
    private var chromeUse: ChromeBridgeFolder.Use?
    private var watch: Task<Void, Never>?
    /// The connection following the choice; one change at a time.
    private(set) var follow: Task<Void, Never>?
    /// Since when Chrome has run without the extension answering.
    private var awaySince: Date?
    /// Chrome's extensions start a moment after Chrome does.
    static let silentAfter: TimeInterval = 15
    private let now: @MainActor () -> Date
    private let chromeIsInstalled: @MainActor () -> Bool
    private let chromeIsRunning: @MainActor () -> Bool

    init(
        defaults: UserDefaults = .standard,
        chromeIsInstalled: @escaping @MainActor () -> Bool = {
            NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: ChromeBridgeContract.browserBundleIdentifier
            ) != nil
        },
        chromeIsRunning: @escaping @MainActor () -> Bool = { UsageBrowser.chrome.isRunning },
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.defaults = defaults
        self.now = now
        self.chromeIsInstalled = chromeIsInstalled
        self.chromeIsRunning = chromeIsRunning
        browser = defaults.string(forKey: UsageBrowser.preferenceKey).flatMap(UsageBrowser.init(rawValue:)) ?? .safari
    }

    /// Chrome can be offered: this AUV carries the extension.
    var offersChrome: Bool { installer != nil || previewsChrome }
    private var previewsChrome = false

    /// The running app calls this once; elsewhere nothing is installed or
    /// watched, and only Safari is offered.
    func start(_ installer: ChromeCompanionInstaller?) {
        self.installer = installer
        guard installer != nil else { return }
        consent.whenGiven { [weak self] in
            if let self, self.browser == .chrome { self.connectChrome() }
        }
    }

    /// Nothing is put in place for Chrome before the person has agreed.
    var consent = AUVConsent.app

    /// The person does not agree.
    func withdrawChrome() { installer?.disconnect() }

    /// The browser last chosen is the one every read goes through now.
    func settled() async { await follow?.value }

    func choose(_ next: UsageBrowser) {
        guard next != browser, next == .safari || offersChrome else { return }
        defaults.set(next.rawValue, forKey: UsageBrowser.preferenceKey)
        browser = next
        watch?.cancel()
        watch = nil
        chromeUse = nil
        chrome = ChromeSetup()
        awaySince = nil
        SafariHelperHealth.shared.forgetAll()
        let followed = follow
        follow = Task {
            await followed?.value
            await browserChanged(next)
            guard browser == next else { return }
            switch next {
            case .safari:
                // Chrome's extension stays connected and is simply not asked.
                // Cut off, it took up to a minute to come back, and AUV said
                // meanwhile that it had to be added again.
                refreshAll()
            case .chrome:
                connectChrome()
            }
        }
    }

    /// Step 1. AUV also does it at every start, so an update of AUV brings the
    /// extension up to date.
    func connectChrome() {
        guard consent.isGiven, let installer else { return }
        do {
            try installer.install()
            chrome.failure = nil
        } catch {
            chrome.failure = error as? ChromeCompanionInstallError ?? .copyFailed
        }
        refresh()
        startWatching()
    }

    /// Looks again. When the extension has just started to answer, everything
    /// is read once, so the figures come without another click.
    func refresh() {
        guard consent.isGiven, browser == .chrome, let installer else { return }
        if chromeUse == nil { chromeUse = installer.folder.markInUse() }
        var next = chrome
        next.chromeInstalled = chromeIsInstalled()
        next.chromeRunning = chromeIsRunning()
        next.connected = installer.folder.isConnected
        // Compares every file of the extension, so not at each look while it
        // is there and answering.
        next.prepared = (next.connected && chrome.connected && chrome.prepared) || installer.isInstalled
        next.extensionVersion = installer.folder.lastSeenExtensionVersion
        next.connectedBefore = next.extensionVersion != nil
        if next.chromeRunning, !next.connected {
            let since = awaySince ?? now()
            awaySince = since
            next.silent = now().timeIntervalSince(since) >= Self.silentAfter
        } else {
            awaySince = nil
            next.silent = false
        }
        let becameReady = next.connected && !chrome.connected
        if next != chrome { chrome = next }
        if becameReady { refreshAll() }
    }

    private func startWatching() {
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                // Often while the person may be loading the extension.
                let settled = self?.chrome.connected ?? true
                try? await Task.sleep(for: .seconds(settled ? 15 : 3), tolerance: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.refresh()
            }
        }
    }

    deinit { watch?.cancel() }

    // MARK: The person's steps

    /// Step 2, once the extension is in the Chrome Web Store: its page there.
    var storePage: URL? = ChromeBridgeContract.storeListingIsOpen
        ? ChromeBridgeContract.storeExtensionIdentifier.flatMap(ChromeBridgeContract.storePage) : nil

    func openStorePage() {
        guard let storePage else { return }
        UsageBrowser.chrome.open(storePage)
    }

    /// Step 2 by hand: Chrome's extensions page in front, and the folder to drag onto
    /// it shown in the Finder beside it.
    func openExtensionsPageAndFolder() {
        openExtensionsPage()
        revealExtensionFolder()
    }

    func openExtensionsPage() {
        guard let page = URL(string: "chrome://extensions") else { return }
        UsageBrowser.chrome.open(page)
    }

    func revealExtensionFolder() {
        guard let folder = installer?.folder.extensionFolder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

}

extension UsageBrowserModel {
    /// The sites of the agents that are turned on and read from a web page.
    static func sites(
        claude: ClaudeBrowserSettingsModel,
        agentSettings: AgentSettingsCoordinator?,
        health: SafariHelperHealth = .shared
    ) -> [Site] {
        var sites: [Site] = []
        if claude.consentGranted, agentSettings?.isMonitoringEnabled(for: AgentPreferenceRecord.claudeProviderID) ?? true,
           let page = ClaudeSafariBridgeProcess.claudeSignInPage {
            sites.append(Site(agent: .claude, page: page, signIn: claude.claudeSignIn))
        }
        for agent in SafariHelperHealth.Agent.allCases {
            let (id, page): (AgentConnectorID, URL) = switch agent {
            case .gemini: (AgentPreferenceRecord.geminiProviderID, GeminiSettingsModel.usagePageURL)
            case .workBuddy: (AgentPreferenceRecord.workBuddyProviderID, WorkBuddyWebSettingsModel.usagePageURL)
            case .libTV: (AgentPreferenceRecord.libTVProviderID, LibTVWebSettingsModel.usagePageURL)
            case .grok: (WebPageAgent.grok.providerID, WebPageAgent.grok.pageURL)
            case .jimeng: (WebPageAgent.jimeng.providerID, WebPageAgent.jimeng.pageURL)
            }
            guard agentSettings?.isMonitoringEnabled(for: id) == true else { continue }
            sites.append(Site(agent: agent.product, page: page, signIn: health.signIn(agent)))
        }
        return sites
    }
}

extension UsageBrowserModel {
    /// The isolated preview's sample: Chrome chosen, with the first steps
    /// done. Nothing is written, and nothing is asked of Chrome.
    public func showPreview(extensionLoaded: Bool, inStore: Bool = false) {
        if inStore { storePage = ChromeBridgeContract.storePage(String(repeating: "a", count: 32)) }
        previewsChrome = true
        browser = .chrome
        chrome.prepared = true
        chrome.chromeRunning = true
        chrome.connected = extensionLoaded
        chrome.connectedBefore = extensionLoaded
        sites = {
            [Site(agent: .claude, page: URL(string: "https://claude.ai/login")!, signIn: .signedIn),
             Site(agent: .gemini, page: URL(string: "https://gemini.google.com/usage")!, signIn: .signedOut),
             Site(agent: .grok, page: WebPageAgent.grok.pageURL, signIn: .unknown)]
        }
    }
}

#if DEBUG
extension UsageBrowserModel {
    /// A model that shows a given state, for pictures and tests.
    static func showing(_ browser: UsageBrowser, _ chrome: ChromeSetup, sites: [Site] = []) -> UsageBrowserModel {
        let model = UsageBrowserModel(defaults: UserDefaults(suiteName: "auv.browser.preview")!)
        model.browser = browser
        model.chrome = chrome
        model.sites = { sites }
        return model
    }
}
#endif
