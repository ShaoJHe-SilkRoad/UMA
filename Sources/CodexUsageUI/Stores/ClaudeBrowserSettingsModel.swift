import AppKit
import Combine
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import ClaudeStatusLineCore
import Foundation

enum ClaudeSettingsPresentationState: Equatable, Sendable {
    case disconnected
    case checking
    case waitingForUsagePage
    case websiteAccessRequired
    case signInRequired
    case waitingForSafari
    case fresh(Date)
    case cached(Date)
    case stale(Date)
    case companionDisabled
    case companionOutdated
    case unsupportedBrowser
    case browserUnavailable
    case nativeHostMissing
    case nativeHostMismatched
    case extensionNotInstalled
    case inventoryRestartRequired
    case inventoryLoading
    case companionStarting
    case protocolMismatch
    case companionUnavailable
    case routeChanged
    case failed
}

enum ClaudeSettingsAction: Equatable, Sendable {
    case checking
    case connecting
    case refreshing
    case checkingCompanion
    case repairing
    case requestingSiteAccess
    case retryingSiteAccess
    case disconnecting
}

enum ClaudeSettingsSafeError: Equatable, Sendable {
    case routeChanged
    case timedOut
    case ambiguousUsagePage
}

struct ClaudeSourceTransparency: Equatable, Sendable {
    let source = "Claude Local Smart Mode · official status line · version-pinned Desktop estimate · one-shot Safari exact"
    let login = "Claude Code provider-owned session"
    let passwordAccessed = false
    let apiKeyRequired = false
    let keychainAccessed = false
    let cookiesReadOrExported = false
    let pageData = "Sanitized rate-limit fields, current Desktop estimates, and local usage aggregates only"
    let privateContentAccessed = false
    let storedLocally = "Owner-only exact anchors and sanitized calibration metadata"
}

/// Provider-specific state projected into the shared Agent workspace without
/// leaking browser/runtime implementation types into the application shell.
public enum ClaudeAgentControlState: Equatable, Sendable {
    case consentRequired
    case localSmartRepairRequired
    case statusLineConfigurationUnavailable(ClaudeStatusLineConfigurationIssue)
    case accuracyReady
    case accuracyInProgress
    case companionStarting
    case companionUpdateRequired
    case onlineVerificationUnavailable
    /// Claude's exact sync through Safari is not set up yet; this is the next
    /// step, and the page's button takes it.
    case safariSetupIncomplete(ClaudeSafariSetup.Step)

    static func classify(
        consentGranted: Bool,
        localSmartState: ClaudeLocalSmartState,
        companionRuntime: ClaudeCompanionRuntimeState,
        browserAccuracyState: ClaudeBrowserAccuracyState
    ) -> Self {
        guard consentGranted else { return .consentRequired }
        switch localSmartState {
        case .unavailable, .error:
            return .localSmartRepairRequired
        case .exactLocal, .estimated, .staleUnsupported:
            break
        }
        switch companionRuntime {
        case .ready:
            return browserAccuracyState == .syncing ? .accuracyInProgress : .accuracyReady
        case .starting:
            return .companionStarting
        case .updatePendingSafariRestart, .protocolMismatch:
            return .companionUpdateRequired
        case .notConfigured, .unavailable:
            return .onlineVerificationUnavailable
        }
    }
}

extension ClaudeAgentControlState {
    /// The companion's state is learned only by talking to it, which nothing
    /// does at launch, so until a sync it reads as not configured and the page
    /// had no Accuracy Sync button at all. Wherever the timer or Refresh All
    /// would sync, the button is offered too.
    func offeringSync(when syncWouldRun: Bool) -> Self {
        self == .onlineVerificationUnavailable && syncWouldRun ? .accuracyReady : self
    }
}

/// A statusLine installation limitation does not withdraw Desktop estimates or
/// independently authorized one-shot Accuracy Sync.
public enum ClaudeStatusLineConfigurationIssue: Equatable, Sendable {
    case requiresInstalledApp
    case developmentIsolation
}

/// How far Claude's exact sync through Safari is set up, one step at a time.
public struct ClaudeSafariSetup: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case moveToApplications
        case installBridge
        case updateBridge
        case repairBridge
        /// The helper is installed, but Safari does not list its extension.
        case reopenSafari
        case enableExtension
        case allowSite
        case signIn
        case syncOnce
        case done
    }

    public let bridge: ClaudeSafariBridgeStatus
    /// nil when Safari would not say.
    public let extensionEnabled: Bool?
    public let needsSiteAccess: Bool
    public let needsSignIn: Bool
    public let hasExactReading: Bool
    /// Safari was asked and does not list the extension.
    public var extensionNotFound = false
    /// The last read got no answer from the extension.
    public var extensionSilent = false

    /// Installed is not enough: Safari has to have found it too.
    public var bridgeDone: Bool { bridge == .ready && !extensionNotFound }
    public var extensionDone: Bool? { bridgeDone ? extensionEnabled : false }
    public var siteDone: Bool { bridgeDone && !needsSiteAccess && !needsSignIn }

    public var nextStep: Step {
        switch bridge {
        case .appNotInApplications: return .moveToApplications
        case .missing: return .installBridge
        case .outdated: return .updateBridge
        case .needsRepair: return .repairBridge
        case .ready: break
        }
        if extensionNotFound { return .reopenSafari }
        if extensionEnabled == false || (extensionEnabled == nil && extensionSilent) { return .enableExtension }
        if needsSiteAccess { return .allowSite }
        if needsSignIn { return .signIn }
        return hasExactReading ? .done : .syncOnce
    }
}

@MainActor
final class ClaudeBrowserConsentStore {
    private enum Key {
        static let consent = "ClaudeLocalSmartModeConsent.v1"
        static let autoRefresh = "ClaudeBrowserSyncAutoRefresh.v1"
        static let allowSafariLaunch = "ClaudeBrowserSyncAllowSafariLaunch.v1"
        static let periodicAccuracySync = "ClaudeBrowserPeriodicAccuracySync.v1"
        static let automaticSafariPromptsOff = "ClaudeSafariAutomaticPromptsOff.v1"
        static let safariSetupFinished = "ClaudeSafariSetupFinished.v1"
        static let safariSignInNeeded = "ClaudeSafariSignInNeeded.v1"
        static let safariBridgeWanted = "AUVSafariBridgeWanted.v1"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var consentGranted: Bool {
        get { defaults.bool(forKey: Key.consent) }
        set { defaults.set(newValue, forKey: Key.consent) }
    }

    var autoRefreshEnabled: Bool {
        get { false }
        set { defaults.set(false, forKey: Key.autoRefresh) }
    }

    var allowSafariLaunch: Bool {
        get { false }
        set { defaults.set(false, forKey: Key.allowSafariLaunch) }
    }

    /// The retired "Accuracy Sync every 10 minutes" choice. Claude now follows
    /// the app's automatic refresh, so the key is only read once, to carry a
    /// user's "on" over to that setting, and is then removed.
    var legacyPeriodicAccuracySyncEnabled: Bool {
        get { defaults.bool(forKey: Key.periodicAccuracySync) }
        set { defaults.set(newValue, forKey: Key.periodicAccuracySync) }
    }

    /// The person chose not to be asked about Safari by the timer. Refresh All
    /// and the Accuracy Sync button still ask.
    var automaticSafariPromptsOff: Bool {
        get { defaults.bool(forKey: Key.automaticSafariPromptsOff) }
        set { defaults.set(newValue, forKey: Key.automaticSafariPromptsOff) }
    }

    /// An exact reading has arrived since consent was given. After a restart
    /// the last reading comes back as stale, which is not a reason to ask for
    /// "sync once" again.
    var safariSetupFinished: Bool {
        get { defaults.bool(forKey: Key.safariSetupFinished) }
        set { defaults.set(newValue, forKey: Key.safariSetupFinished) }
    }

    /// Whether the last Safari read that could tell found claude.ai signed
    /// out. It is kept across a restart, so that AUV asks for the sign-in at once.
    var safariSignInNeeded: Bool {
        get { defaults.bool(forKey: Key.safariSignInNeeded) }
        set { defaults.set(newValue, forKey: Key.safariSignInNeeded) }
    }

    /// The Safari helper has been working on this Mac and was not removed
    /// from AUV's settings: if it goes missing, AUV puts it back by itself.
    /// Before AUV kept this, an exact Claude reading through Safari is the
    /// proof it had worked; removing it in AUV's settings stores false.
    var safariBridgeWanted: Bool {
        get { defaults.object(forKey: Key.safariBridgeWanted) as? Bool ?? (consentGranted && safariSetupFinished) }
        set { defaults.set(newValue, forKey: Key.safariBridgeWanted) }
    }

    func clearLegacyPeriodicAccuracySync() {
        defaults.removeObject(forKey: Key.periodicAccuracySync)
    }

    func retirePersistentBrowserAutomation() {
        defaults.set(false, forKey: Key.autoRefresh)
        defaults.set(false, forKey: Key.allowSafariLaunch)
    }
}

@MainActor
public final class ClaudeBrowserSettingsModel: ObservableObject {
    @Published private(set) var state: ClaudeSettingsPresentationState
    @Published private(set) var actionInProgress = false
    @Published private(set) var activeAction: ClaudeSettingsAction?
    @Published private(set) var safeError: ClaudeSettingsSafeError?
    @Published private(set) var consentGranted: Bool
    @Published private(set) var autoRefreshEnabled: Bool
    @Published private(set) var allowSafariLaunch: Bool
    /// How often Accuracy Sync repeats, taken from the app's automatic
    /// refresh. `nil` while automatic refresh is off.
    @Published private(set) var automaticAccuracySyncInterval: TimeInterval?
    @Published private(set) var estimateConfidence: String?
    @Published private(set) var lastExactAt: Date?
    @Published private(set) var safariSetupFinished: Bool
    @Published private(set) var liveLinkStage: ClaudeLiveLinkStageReason?
    /// What the Claude card says about accounts, if anything.
    @Published public private(set) var accountNotice: ClaudeAccountNotice?
    @Published private(set) var currentQuotaIncludesSafariAccuracy: Bool
    @Published private(set) var localSmartState: ClaudeLocalSmartState
    @Published private(set) var browserAccuracyState: ClaudeBrowserAccuracyState
    @Published private(set) var localSmartStage: ClaudeLiveLinkStageReason?
    @Published private(set) var browserAccuracyStage: ClaudeLiveLinkStageReason?

    let sourceTransparency = ClaudeSourceTransparency()

    /// Product surfaces may use this to distinguish first-time consent from a
    /// recoverable Local Smart startup failure. The consent value remains owned
    /// by this model; views must still route mutations through its actions.
    public var hasLocalSmartConsent: Bool { consentGranted }

    public let statusLineConfigurationIssue: ClaudeStatusLineConfigurationIssue?
    private let permitsDesktopLocalSmart: Bool
    public var canConnectLocalSmartMode: Bool {
        statusLineConfigurationIssue == nil || permitsDesktopLocalSmart
    }
    public var canRepairStatusLineConfiguration: Bool {
        statusLineConfigurationIssue == nil
    }

    public var agentControlState: ClaudeAgentControlState {
        let control = ClaudeAgentControlState.classify(
            consentGranted: consentGranted,
            localSmartState: localSmartState,
            companionRuntime: productState.companionRuntime,
            browserAccuracyState: browserAccuracyState
        )
        if !canConnectLocalSmartMode, let statusLineConfigurationIssue,
           control == .consentRequired || control == .localSmartRepairRequired {
            return .statusLineConfigurationUnavailable(statusLineConfigurationIssue)
        }
        // Once Claude is allowed, the Bridge comes before a Local Smart
        // repair: someone who uses claude.ai without Claude Code has no Local
        // Smart to repair, and the Bridge is all their exact figures need.
        if consentGranted, safariBridge != nil {
            let step = safariSetup.nextStep
            if step != .done { return .safariSetupIncomplete(step) }
        }
        // With Chrome, the setup is told by the notice and in Settings; only
        // signing in to claude.ai is Claude's own.
        if consentGranted, browser == .chrome, claudeSignInNeeded || state == .signInRequired {
            return .safariSetupIncomplete(.signIn)
        }
        return control.offeringSync(when: consentGranted && offersAccuracySync)
    }

    var productState: ClaudeProductStateMatrix {
        ClaudeProductStateMatrix.classify(
            presentationState: state,
            consentGranted: consentGranted,
            localSmartState: localSmartState,
            browserAccuracyState: browserAccuracyState,
            browserAccuracyStage: browserAccuracyStage
        )
    }

    private let connector: ClaudeCodeUsageConnector
    private let consentStore: ClaudeBrowserConsentStore
    private let configurationManager: ClaudeStatusLineConfigurationManager?
    private let refreshAdmissions: @MainActor @Sendable () async -> Void
    private var observationTask: Task<Void, Never>?
    private var periodicAccuracySyncTask: Task<Void, Never>?
    private let periodicSleep: @Sendable (TimeInterval) async throws -> Void
    private let safariIsRunning: @MainActor () -> Bool
    /// The browser Claude's exact figures are read through. Everything about
    /// the Safari helper rests while it is Chrome.
    @Published private(set) var browser: UsageBrowser = .safari
    /// Set by the running app: whether Chrome can be read through now.
    private var chromeState: @MainActor () -> (running: Bool, setUp: Bool) = { (false, false) }
    /// When the browser was last changed; an older reading says nothing about
    /// whether this one is signed in.
    private var browserChangedAt: Date?
    private var openingSafariSettings = false
    private var configurationRestoreFailure: ClaudeSettingsPresentationState?
    /// Only the running app can ask; a model made for a test or a preview,
    /// and the command-line verifier, never shows a prompt.
    private var safariRecovery: ClaudeSafariRecovery?
    private var safariPromptPolicy = ClaudeSafariPromptPolicy()
    private var safariPromptOpen = false
    private var automaticRetryTask: Task<Void, Never>?
    private let automaticRetrySleep: @Sendable (TimeInterval) async throws -> Void
    /// Only the running app carries a Bridge to install; elsewhere this stays
    /// nil and the Bridge reads as ready, as before.
    private var installedSafariBridge: ClaudeSafariBridgeInstaller?
    /// Nothing is installed, started or read before the person has agreed.
    var consent = AUVConsent.app
    private var safariBridge: ClaudeSafariBridgeInstaller? {
        browser == .safari ? installedSafariBridge : nil
    }
    private var safariBridgeAlerts: ClaudeSafariBridgeAlerts?
    @Published private(set) var safariBridgeStatus: ClaudeSafariBridgeStatus = .ready
    /// When AUV last replaced the Bridge: Safari keeps the old extension
    /// until it is quit and opened again, so the main window says so.
    @Published public private(set) var safariBridgeUpdatedAt: Date?
    /// What Safari last said about the extension, asked by the helper.
    @Published private(set) var safariExtensionState: ClaudeSafariExtensionState = .unknown
    var safariExtensionEnabled: Bool? {
        switch safariExtensionState {
        case .on: true
        case .off: false
        case .notFound, .unknown: nil
        }
    }
    /// Safari's Settings did not come up when asked for, so the notice says
    /// how to get there by hand.
    @Published public private(set) var safariSettingsNotShown = false
    private var extensionQuestionTask: Task<Void, Never>?
    private var extensionWatchTask: Task<Void, Never>?
    /// The installed copy Safari was already asked to look for again.
    private var registeredAgainFor: Date?
    /// Why the last install, update or repair failed; nil once one works.
    @Published public private(set) var safariBridgeFailure: ClaudeSafariBridgeInstallError?
    /// When AUV last put back a helper that had gone missing.
    @Published public private(set) var safariBridgeRestoredAt: Date?
    /// AUV is installing, updating or reinstalling the helper right now.
    @Published public private(set) var safariBridgeInstalling = false
    /// The state AUV already tried to fix by itself, so a fix that fails is
    /// not retried every time the window comes forward.
    private var safariBridgeAutoFixTried: ClaudeSafariBridgeStatus?
    /// Safari is signed out of claude.ai: the last Safari read was sent to its
    /// sign-in page. It stays set through reads that fail for other reasons
    /// and through a restart of AUV, and clears when a Safari read brings exact
    /// figures again.
    @Published private(set) var claudeSignInNeeded = false
    /// After "Sign in to Claude in Safari", AUV checks now and then until the
    /// person has signed in, so the figures arrive without another click.
    /// When a read last checked whether Safari is signed in again.
    private var lastSignInCheckAt: Date?
    private let now: @MainActor () -> Date

    /// Where Claude's Safari setup stands. Only meaningful in the running app,
    /// which carries a Bridge; elsewhere it reads as done.
    public var safariSetup: ClaudeSafariSetup {
        var exact = lastExactAt != nil || safariSetupFinished
        if case .exactAnchorAvailable = browserAccuracyState { exact = true }
        return ClaudeSafariSetup(
            bridge: safariBridge == nil ? .ready : safariBridgeStatus,
            extensionEnabled: safariExtensionEnabled,
            needsSiteAccess: state == .websiteAccessRequired,
            needsSignIn: state == .signInRequired || claudeSignInNeeded,
            hasExactReading: safariBridge == nil || exact,
            extensionNotFound: safariExtensionNotFound,
            extensionSilent: safariBridge != nil && safariCompanionSilent
        )
    }
    private var bridgeActivationObserver: AnyCancellable?

    /// The first run comes shortly after launch rather than a whole refresh
    /// interval in, so Claude is not left without a reading after every start.
    static let periodicAccuracySyncFirstDelay: TimeInterval = 15

    /// A timed sync that brought no reading is tried once more after this long:
    /// past the connector's own 45-second limit, well before the next interval.
    static let automaticRetryDelay: TimeInterval = 20

    /// While Safari is signed out, timed syncs check this seldom instead of
    /// opening claude.ai at every interval.
    static let signedOutCheckInterval: TimeInterval = 30 * 60

    /// Coming back to AUV checks again, but not more often than this.
    static let signInCheckOnReturnSpacing: TimeInterval = 15

    init(
        connector: ClaudeCodeUsageConnector,
        consentStore: ClaudeBrowserConsentStore,
        configurationManager: ClaudeStatusLineConfigurationManager? = nil,
        statusLineConfigurationIssue: ClaudeStatusLineConfigurationIssue? = nil,
        permitsDesktopLocalSmart: Bool = false,
        refreshAdmissions: @escaping @MainActor @Sendable () async -> Void = {},
        periodicSleep: @escaping @Sendable (TimeInterval) async throws -> Void = { interval in
            try await Task.sleep(for: .seconds(interval))
        },
        safariIsRunning: @escaping @MainActor () -> Bool = {
            !NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.Safari"
            ).isEmpty
        },
        automaticRetrySleep: @escaping @Sendable (TimeInterval) async throws -> Void = { interval in
            try await Task.sleep(for: .seconds(interval))
        },
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.now = now
        self.automaticRetrySleep = automaticRetrySleep
        self.connector = connector
        self.periodicSleep = periodicSleep
        self.safariIsRunning = safariIsRunning
        self.consentStore = consentStore
        self.configurationManager = configurationManager
        self.statusLineConfigurationIssue = statusLineConfigurationIssue
        self.permitsDesktopLocalSmart = permitsDesktopLocalSmart
        self.refreshAdmissions = refreshAdmissions
        consentGranted = consentStore.consentGranted
        autoRefreshEnabled = false
        allowSafariLaunch = false
        automaticAccuracySyncInterval = nil
        estimateConfidence = nil
        lastExactAt = nil
        safariSetupFinished = consentStore.safariSetupFinished
        claudeSignInNeeded = consentStore.consentGranted && consentStore.safariSignInNeeded
        liveLinkStage = nil
        accountNotice = nil
        currentQuotaIncludesSafariAccuracy = false
        localSmartState = .unavailable
        browserAccuracyState = .notConfigured
        localSmartStage = nil
        browserAccuracyStage = nil
        consentStore.retirePersistentBrowserAutomation()
        state = consentStore.consentGranted ? .checking : .disconnected
        observationTask = Task { [weak self] in
            let stream = await connector.snapshots()
            for await snapshot in stream {
                guard !Task.isCancelled, let self else { return }
                self.updatePresentation(
                    lifecycle: await connector.lifecycleState(),
                    snapshot: snapshot,
                    diagnostics: await connector.diagnostics()
                )
            }
        }
    }

    deinit {
        observationTask?.cancel()
        periodicAccuracySyncTask?.cancel()
        automaticRetryTask?.cancel()
    }

    func checkCompanion() {
        guard let configurationManager else {
            run(.checking) { connector in await connector.syncNow() }
            return
        }
        let check = configurationManager.check()
        switch check.state {
        case .installed:
            switch state {
            case .fresh, .cached, .stale:
                state = snapshotReadyState()
            default:
                run(.checking) { connector in await connector.checkCompanion() }
            }
        case .ready, .unconfigured:
            state = .disconnected
        case .repairRequired:
            state = .companionOutdated
        case .unsupported:
            state = .unsupportedBrowser
        case .failed:
            state = .failed
        }
    }

    public func connectWithConsent() {
        // With consent given and Local Smart working, what is left to connect
        // is the Safari Bridge, so the page's one button installs it.
        if case .safariSetupIncomplete(let step) = agentControlState {
            takeSafariSetupStep(step)
            return
        }
        // Safari still runs the extension from before the Bridge changed:
        // reopening Safari is the fix, in one click.
        if agentControlState == .companionUpdateRequired, browser == .safari {
            restartSafari(then: { [weak self] in _ = self?.accuracySyncForRefreshAll() })
            return
        }
        // The extension gave no answer: what is left is in Safari's settings.
        if agentControlState == .companionStarting, safariBridge != nil {
            openSafariExtensionSettings()
            return
        }
        guard !actionInProgress, canConnectLocalSmartMode else { return }
        actionInProgress = true
        activeAction = .connecting
        safeError = nil
        let connector = connector
        let manager = configurationManager
        Task {
            do {
                if let manager {
                    switch manager.check().state {
                    case .installed: break
                    case .repairRequired: try manager.repair()
                    default: try manager.enable()
                    }
                }
                configurationRestoreFailure = nil
                consentStore.retirePersistentBrowserAutomation()
                consentStore.consentGranted = true
                consentGranted = true
                await connector.connect(openUsagePage: false)
                let snapshot = await connector.currentSnapshot()
                updatePresentation(
                    lifecycle: await connector.lifecycleState(),
                    snapshot: snapshot,
                    diagnostics: await connector.diagnostics()
                )
            } catch {
                state = .failed
            }
            activeAction = nil
            actionInProgress = false
            await refreshAdmissions()
        }
    }

    public func syncNow() {
        run(.refreshing) { connector in await connector.syncNow() }
    }

    public func accuracySync() {
        accuracySync(trigger: .user)
    }

    private func accuracySync(trigger: ClaudeSafariPromptTrigger, scansAgentsAfter: Bool = true) {
        run(.refreshing, scansAgentsAfter: scansAgentsAfter, completion: { [weak self] in
            self?.noteSyncOutcome(trigger: trigger)
        }) { connector in
            await connector.accuracySync()
        }
    }

    func useSafariRecovery(_ recovery: ClaudeSafariRecovery) {
        safariRecovery = recovery
    }

    /// Turns on the real prompts. Only the app itself calls this, because the
    /// alerts are modal: a runtime made anywhere else must never block on one.
    public func enableSafariPrompts(language: @escaping @MainActor () -> AppLanguage) {
        languageProvider = language
        useSafariRecovery(.live(language: language, browser: { [weak self] in self?.browser ?? .safari }))
        if let bridge = ClaudeSafariBridgeInstaller.live() {
            useSafariBridge(bridge, alerts: .live(language: language))
        }
    }

    func useSafariBridge(_ bridge: ClaudeSafariBridgeInstaller, alerts: ClaudeSafariBridgeAlerts) {
        installedSafariBridge = bridge
        safariBridgeAlerts = alerts
        refreshSafariBridgeStatus()
        updateSafariBridgeIfOutdated()
        // The person may install, move or delete it while AUV runs.
        bridgeActivationObserver = NotificationCenter.default
            .publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshSafariBridgeStatus()
                    self?.checkSignInOnReturn()
                }
            }
    }

    /// Claude follows the browser chosen for every web agent. Whether claude.ai
    /// was signed in in the other browser says nothing about this one.
    func use(
        _ next: UsageBrowser,
        startsWith: Bool = false,
        chromeState: @escaping @MainActor () -> (running: Bool, setUp: Bool)
    ) {
        self.chromeState = chromeState
        guard next != browser else { return }
        browser = next
        // At launch nothing has changed: what was found before still holds.
        guard !startsWith else { return }
        browserChangedAt = now()
        automaticRetryTask?.cancel()
        automaticRetryTask = nil
        lastSignInCheckAt = nil
        if claudeSignInNeeded { setClaudeSignInNeeded(false) }
        safariPromptPolicy = ClaudeSafariPromptPolicy()
        refreshSafariBridgeStatus()
    }

    private func browserIsRunning() -> Bool {
        browser == .safari ? safariIsRunning() : chromeState().running
    }

    /// The helper in the chosen browser is there to read through.
    private var helperIsReady: Bool {
        browser == .safari ? safariBridgeStatus == .ready : chromeState().setUp
    }

    /// Whether claude.ai is signed in in the chosen browser, as reads found.
    var claudeSignIn: UsageBrowserModel.Site.SignIn {
        if claudeSignInNeeded { return .signedOut }
        guard let lastExactAt, lastExactAt > browserChangedAt ?? .distantPast else { return .unknown }
        return .signedIn
    }

    func refreshSafariBridgeStatus() {
        let status = safariBridge?.status() ?? .ready
        if status != safariBridgeStatus { safariBridgeStatus = status }
        if safariBridge != nil, status == .ready {
            consentStore.safariBridgeWanted = true
            safariBridgeAutoFixTried = nil
            if safariBridgeFailure != nil { safariBridgeFailure = nil }
        }
        refreshSafariExtensionState()
        fixSafariBridgeIfNeeded()
    }

    /// Puts the helper right without asking when the person already had it:
    /// a copy of the wrong build is replaced, and one that went missing (moved
    /// to the Trash by mistake, or lost with a cleanup) is installed again.
    /// Each state is tried once; if that fails, the main window says why and
    /// how to fix it by hand.
    private func fixSafariBridgeIfNeeded() {
        guard consent.isGiven, safariBridge != nil, !actionInProgress, safariBridgeAutoFixTried != safariBridgeStatus else { return }
        let wanted = consentStore.safariBridgeWanted
        switch safariBridgeStatus {
        case .outdated, .needsRepair:
            break
        case .missing where wanted:
            break
        default:
            return
        }
        safariBridgeAutoFixTried = safariBridgeStatus
        installSafariBridge(quiet: true)
    }

    /// Looks at the installed copies again without fixing anything, so a helper
    /// removed in the Finder is not shown as installed until AUV is used next.
    public func recheckSafariBridgeFiles() {
        guard !actionInProgress, let status = safariBridge?.status(), status != safariBridgeStatus else { return }
        safariBridgeStatus = status
        if status != .ready { safariExtensionState = .unknown }
    }

    private func refreshSafariExtensionState() {
        // Asking Safari starts the helper.
        guard consent.isGiven, safariBridge != nil, safariBridgeStatus == .ready else {
            if safariExtensionState != .unknown { safariExtensionState = .unknown }
            return
        }
        guard extensionQuestionTask == nil else { return }
        extensionQuestionTask = Task { [weak self] in
            await self?.askSafariAboutExtension()
            self?.extensionQuestionTask = nil
        }
    }

    /// Asks once. When Safari does not list the extension, the installed copy
    /// is registered again, once for each install, before the person is asked
    /// to reopen Safari.
    private func askSafariAboutExtension() async {
        guard let safariBridge, safariBridgeStatus == .ready else { return }
        var answer = await safariBridge.extensionState()
        if answer == .notFound {
            let installedAt = safariBridgeInstalledAt ?? .distantPast
            if registeredAgainFor != installedAt {
                registeredAgainFor = installedAt
                await safariBridge.listAgain()
                answer = await safariBridge.extensionState()
            }
        }
        guard safariBridgeStatus == .ready else { return }
        note(extensionState: answer)
    }

    /// The person has just ticked the extension: read at once, so the figures
    /// arrive without going back to AUV.
    private func note(extensionState answer: ClaudeSafariExtensionState) {
        let before = safariExtensionState
        if answer != before { safariExtensionState = answer }
        guard answer == .on else { return }
        if safariSettingsNotShown { safariSettingsNotShown = false }
        extensionWatchTask?.cancel()
        extensionWatchTask = nil
        guard before != .on, before != .unknown || safariCompanionSilent,
              browserIsRunning(), accuracySyncCanRun else { return }
        accuracySync(trigger: .automatic)
    }

    /// How often, and how long, AUV looks whether the extension was ticked
    /// after Safari's Settings were opened for it.
    static let extensionWatchInterval: TimeInterval = 3
    static let extensionWatchChecks = 60

    private func watchForExtension() {
        extensionWatchTask?.cancel()
        let sleep = automaticRetrySleep
        extensionWatchTask = Task { [weak self] in
            for _ in 0..<Self.extensionWatchChecks {
                guard (try? await sleep(Self.extensionWatchInterval)) != nil, !Task.isCancelled,
                      let self, self.safariBridgeStatus == .ready else { return }
                if self.extensionQuestionTask == nil { await self.askSafariAboutExtension() }
                if self.safariExtensionState == .on { return }
            }
        }
    }

    /// What the page's button and each line of the setup list do.
    public func takeSafariSetupStep(_ step: ClaudeSafariSetup.Step) {
        if step == .signIn { return signInToClaudeInSafari() }
        guard safariBridge != nil else { return }
        switch step {
        case .installBridge, .updateBridge, .repairBridge:
            installSafariBridge()
        case .enableExtension, .allowSite:
            openSafariExtensionSettings()
        case .reopenSafari:
            restartSafari()
        case .syncOnce:
            accuracySyncForRefreshAll()
        case .signIn, .moveToApplications, .done:
            break
        }
    }

    /// Copies the Bridge AUV carries into Applications, starts it, and then
    /// asks the person to turn the extension on in Safari.
    public func installSafariBridge() {
        installSafariBridge(quiet: false)
    }

    /// `quiet` is AUV fixing the helper by itself: no alert either way, and a
    /// failure is shown in the main window instead.
    func installSafariBridge(quiet: Bool) {
        guard consent.isGiven, let safariBridge, let safariBridgeAlerts, !actionInProgress else { return }
        let restoring = safariBridgeStatus == .missing
        safariBridgeInstalling = true
        actionInProgress = true
        activeAction = .connecting
        // An update or a repair keeps the extension as Safari had it, so only
        // a first install ends with the step that is left in Safari. Replacing
        // a copy under its old name ("UMA Safari Bridge") counts as a first
        // install: Safari may treat the renamed app as a new extension.
        let firstInstall = safariBridgeStatus == .missing
            || safariBridge.installed.contains {
                $0.lastPathComponent != ClaudeSafariBridgeInstaller.applicationName
            }
        Task {
            do {
                _ = try await safariBridge.install()
                safariBridgeUpdatedAt = Date()
                if restoring, consentStore.safariBridgeWanted { safariBridgeRestoredAt = Date() }
                safariBridgeFailure = nil
                safariBridgeInstalling = false
                actionInProgress = false
                activeAction = nil
                refreshSafariBridgeStatus()
                if !quiet, firstInstall, safariBridgeAlerts.installed() {
                    openSafariExtensionSettings()
                }
            } catch {
                let failure = error as? ClaudeSafariBridgeInstallError ?? .copyFailed
                safariBridgeFailure = failure
                safariBridgeInstalling = false
                actionInProgress = false
                activeAction = nil
                refreshSafariBridgeStatus()
                if !quiet { safariBridgeAlerts.failed(failure) }
            }
        }
    }

    /// When the installed Bridge was put in its folder, by AUV or by hand:
    /// a Safari that started before then still runs the old extension.
    public var safariBridgeInstalledAt: Date? {
        let added = safariBridge?.installed.compactMap {
            try? $0.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
        }.max()
        return [added, safariBridgeUpdatedAt].compactMap { $0 }.max()
    }

    private var languageProvider: (@MainActor () -> AppLanguage)?
    private var consentLanguageIsChinese: Bool { languageProvider?() == .simplifiedChinese }

    /// Safari's extension answers but says it is from an older Bridge, or
    /// did not answer at all on the last read.
    public var safariCompanionNeedsAttention: Bool {
        guard consentGranted else { return false }
        let runtime = productState.companionRuntime
        return runtime == .updatePendingSafariRestart || runtime == .protocolMismatch
    }
    public var safariCompanionSilent: Bool {
        consentGranted && productState.companionRuntime == .starting
    }
    public var safariExtensionTurnedOff: Bool { safariExtensionEnabled == false }
    /// Safari was asked and does not list the extension at all.
    public var safariExtensionNotFound: Bool {
        safariBridge != nil && safariBridgeStatus == .ready && safariExtensionState == .notFound
    }
    /// Claude's last read stopped at Safari's website permission.
    public var safariSiteAccessNeeded: Bool {
        consentGranted && state == .websiteAccessRequired
    }
    /// Copies of the helper outside the Applications folders (Trash, install
    /// disk, another drive), which can make Safari list two extensions.
    public var safariBridgeStrayCopies: [URL] { safariBridge?.strayCopies ?? [] }
    /// The person has had the helper working on this Mac.
    public var safariBridgeWanted: Bool { consentStore.safariBridgeWanted }
    /// The copies in use, for "Show in Finder".
    public var safariBridgeInstalledCopies: [URL] { safariBridge?.installed ?? [] }

    /// Shows the helper in the Finder: the installed copy, or the folder it
    /// goes in.
    public func revealSafariBridge(_ copies: [URL]? = nil) {
        let urls = copies ?? safariBridgeInstalledCopies
        if urls.isEmpty {
            let folder = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications", isDirectory: true)
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    /// Opens Activity Monitor, where a helper that will not quit can be
    /// force-quit by hand.
    public func openActivityMonitor() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Opens Safari's Extensions settings, where the AUV extension is ticked
    /// and allowed on the sites it reads.
    /// Pressed again while Safari is still being asked, it counts once.
    public func openSafariExtensionSettings() {
        guard let safariBridge, !openingSafariSettings else { return }
        openingSafariSettings = true
        Task {
            let shown = await safariBridge.openSafariExtensionSettings()
            openingSafariSettings = false
            if safariSettingsNotShown == shown { safariSettingsNotShown = !shown }
            watchForExtension()
        }
    }

    /// Quits Safari politely and opens it again, so it loads the extension
    /// from the Bridge now installed; then `then` runs (a refresh). Safari
    /// restores its windows itself; if it asks something before quitting,
    /// nothing is forced and Safari is left as it is.
    /// `asks` is off where the button itself already said all this.
    public func restartSafari(asks: Bool = true, then: (@MainActor () -> Void)? = nil) {
        guard !actionInProgress else { return }
        if asks, !confirmsRestart() { return }
        actionInProgress = true
        activeAction = .connecting
        Task { @MainActor in
            defer { actionInProgress = false; activeAction = nil }
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari")
            running.forEach { $0.terminate() }
            for _ in 0..<75 where !running.allSatisfy(\.isTerminated) {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard running.allSatisfy(\.isTerminated),
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")
            else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            try? await Task.sleep(for: .seconds(4))
            refreshSafariBridgeStatus()
            then?()
        }
    }

    private func confirmsRestart() -> Bool {
        let alert = NSAlert()
        let zh = consentLanguageIsChinese
        alert.messageText = zh ? "退出并重新打开 Safari？" : "Quit and reopen Safari?"
        alert.informativeText = zh
            ? "Safari 要重新打开一次，才会用新安装的 AUV 扩展。Safari 会恢复您的窗口；网页里还没提交的内容可能丢失。"
            : "Safari loads the newly installed AUV extension only once it opens again. Safari restores your windows; anything not yet submitted on a page may be lost."
        alert.addButton(withTitle: zh ? "重新打开 Safari" : "Reopen Safari")
        alert.addButton(withTitle: zh ? "取消" : "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// The Bridge's state for the main window's notice.
    public var safariBridgeNoticeStatus: ClaudeSafariBridgeStatus { safariBridgeStatus }
    public var safariBridgeActionInProgress: Bool { actionInProgress }

    /// Re-reads the Bridge's state, for the main window when it comes forward.
    public func refreshSafariBridgeNotice() { refreshSafariBridgeStatus() }

    /// Whether this AUV carries a Bridge at all (not in a development build).
    public var managesSafariBridge: Bool { safariBridge != nil }

    /// The Bridge AUV carries, and the installed copies, by version.
    public var safariBridgeVersions: (bundled: String?, installed: [String]) {
        (safariBridge?.bundledVersion, safariBridge?.installedVersions ?? [])
    }

    /// Removes every installed copy and installs the Bridge AUV carries afresh,
    /// for when an update did not take. Offered only while the Bridge is not
    /// the one AUV is pinned to.
    public func forceReinstallSafariBridge() { forceReinstallSafariBridge(quiet: false) }

    /// `quiet` is the setup guide's: it says itself how it went.
    func forceReinstallSafariBridge(quiet: Bool) {
        guard consent.isGiven, let safariBridge, let safariBridgeAlerts, !actionInProgress else { return }
        safariBridgeInstalling = true
        actionInProgress = true
        activeAction = .connecting
        Task {
            do {
                _ = try await safariBridge.reinstall()
                safariBridgeUpdatedAt = Date()
                safariBridgeFailure = nil
                safariBridgeInstalling = false
                refreshSafariBridgeStatus()
                actionInProgress = false
                activeAction = nil
                // Safari may turn the extension off when its app is replaced;
                // if so, the setup list's next step says to turn it back on.
                if !quiet, await safariBridge.extensionState() == .off, safariBridgeAlerts.installed() {
                    openSafariExtensionSettings()
                }
            } catch {
                let failure = error as? ClaudeSafariBridgeInstallError ?? .copyFailed
                safariBridgeFailure = failure
                safariBridgeInstalling = false
                actionInProgress = false
                activeAction = nil
                refreshSafariBridgeStatus()
                if !quiet { safariBridgeAlerts.failed(failure) }
            }
        }
    }

    /// The person does not agree: a helper an earlier copy of AUV left goes too.
    func withdrawSafariBridge() async {
        consentStore.safariBridgeWanted = false
        guard let safariBridge, !safariBridge.installed.isEmpty else { return }
        try? await safariBridge.uninstall()
        safariBridgeStatus = safariBridge.status()
    }

    /// Removes every installed copy, after the person confirms.
    public func forceUninstallSafariBridge() {
        guard let safariBridge, let safariBridgeAlerts, !actionInProgress,
              safariBridgeAlerts.confirmUninstall() else { return }
        actionInProgress = true
        activeAction = .disconnecting
        Task {
            do {
                // Removed on purpose: AUV must not put it back by itself.
                consentStore.safariBridgeWanted = false
                safariBridgeAutoFixTried = .missing
                try await safariBridge.uninstall()
            } catch {
                safariBridgeAlerts.failed(error as? ClaudeSafariBridgeInstallError ?? .removeFailed)
            }
            refreshSafariBridgeStatus()
            actionInProgress = false
            activeAction = nil
        }
    }

    /// An installed Bridge that is not the one this AUV is pinned to is
    /// replaced at launch without asking: the person already chose to install
    /// it, and an old Bridge only leaves Claude and Gemini without readings.
    /// A Bridge that was never installed is left for the person to install.
    func updateSafariBridgeIfOutdated() {
        guard safariBridge != nil,
              safariBridgeStatus == .outdated || safariBridgeStatus == .needsRepair
        else { return }
        installSafariBridge()
    }

    /// Whether a sync nobody pressed for, from the timer or Refresh All, may
    /// run in this state. `.failed` is included because it is where a reading
    /// lands once it is 30 minutes old: leaving it out meant one missed sync
    /// (Safari closed, the Mac asleep) stopped every later one, and Claude
    /// stayed without a reading until Accuracy Sync was pressed by hand.
    var offersAccuracySync: Bool {
        switch state {
        case .waitingForUsagePage, .fresh, .cached, .stale, .failed:
            true
        // Signed out, a sync is how AUV finds out the person has signed in.
        case .signInRequired:
            true
        // Looking for Chrome's extension opens nothing, so these heal by
        // themselves once it is back.
        case .browserUnavailable, .waitingForSafari, .companionUnavailable, .companionDisabled,
             .companionStarting, .protocolMismatch:
            browser == .chrome
        default:
            false
        }
    }

    /// Claude follows the app's automatic refresh: Accuracy Sync repeats at
    /// its interval while it is on, and stops when it is off (`nil`). Each run
    /// is the same one-shot sync as Refresh All. When Safari is not running it
    /// is skipped, not queued, and automatic refresh opens Safari only if the
    /// person agrees when asked. The runtime calls this at launch and on every
    /// change; a model made for a test or a preview never runs a timer.
    public func setAutomaticAccuracySync(every interval: TimeInterval?) {
        // An unrelated preference change must not push the next run back.
        guard interval != automaticAccuracySyncInterval else { return }
        automaticAccuracySyncInterval = interval
        let connector = connector
        Task { await connector.setAutomaticAccuracySyncInterval(interval) }
        automaticRetryTask?.cancel()
        automaticRetryTask = nil
        schedulePeriodicAccuracySync()
    }

    var periodicAccuracySyncIsDue: Bool {
        automaticAccuracySyncInterval != nil
            && accuracySyncCanRun
            && browserIsRunning()
    }

    /// Where Accuracy Sync may run at all: consent, nothing else in flight,
    /// and a state that offers it.
    private var accuracySyncCanRun: Bool {
        canReadNow && offersAccuracySync
    }

    private var canReadNow: Bool {
        consent.isGiven && consentGranted && helperIsReady && !actionInProgress && !safariPromptOpen
    }

    /// The setup guide's read. It asks whatever the last one ended in, because
    /// the person has just changed something. False when it can't be asked now.
    func readForSetup() -> Bool {
        refreshSafariBridgeStatus()
        guard canReadNow else { return false }
        accuracySync(trigger: .user, scansAgentsAfter: false)
        return true
    }

    /// Refresh All includes Accuracy Sync when Claude is in the list, so one
    /// refresh also brings the exact figures. It is the user's own action, so
    /// with Safari closed it asks to open it. Returns whether it went ahead.
    @discardableResult
    public func accuracySyncForRefreshAll() -> Bool {
        refreshSafariBridgeStatus()
        guard accuracySyncCanRun else {
            noteReadUnavailable()
            return false
        }
        if safariRecovery != nil, !browserIsRunning() {
            noteReadUnavailable()
            offerToStartSafari(.launch, trigger: .user)
        } else {
            // Refresh All scans every agent itself; one more scan after
            // Claude's read would only read the others again.
            accuracySync(trigger: .user, scansAgentsAfter: false)
            scheduleAutomaticRetry(evenWithAutomaticRefreshOff: true)
        }
        return true
    }

    func runPeriodicAccuracySyncIfDue() {
        refreshSafariBridgeStatus()
        guard automaticAccuracySyncInterval != nil else { return }
        guard accuracySyncCanRun else {
            noteReadUnavailable()
            return
        }
        if claudeSignInNeeded {
            // Signed out, every timed sync would only show claude.ai's sign-in
            // page; the Claude page asks the person to sign in instead.
            guard browserIsRunning(), signedOutCheckIsDue else { return }
            lastSignInCheckAt = now()
            accuracySync(trigger: .automatic)
            return
        }
        if browserIsRunning() {
            safariPromptPolicy.safariWasRunning()
            accuracySync(trigger: .automatic)
            scheduleAutomaticRetry()
        } else {
            noteReadUnavailable()
            offerToStartSafari(.launch, trigger: .automatic)
        }
    }

    /// A refresh that can't even start is said on the card, like one that
    /// failed; one already under way will say its own result.
    private func noteReadUnavailable() {
        guard consentGranted, !actionInProgress, !safariPromptOpen else { return }
        let connector = connector
        Task { await connector.noteBrowserReadUnavailable() }
    }

    private var signedOutCheckIsDue: Bool {
        guard let lastSignInCheckAt else { return true }
        return now().timeIntervalSince(lastSignInCheckAt) >= Self.signedOutCheckInterval
    }

    /// Opens claude.ai's sign-in page in the chosen browser, in front, in a tab
    /// that is the person's own: AUV never closes it. The browser helper says when
    /// the person has signed in, and the figures arrive by themselves.
    public func signInToClaudeInSafari() {
        if browser == .chrome {
            if let page = ClaudeSafariBridgeProcess.claudeSignInPage { browser.open(page) }
        } else if let safariBridge {
            Task { await safariBridge.openClaudeInSafari() }
        } else {
            Task { await ClaudeSafariBridgeProcess.openClaudeInSafari() }
        }
    }

    /// Someone who has just signed in in Safari often comes back to AUV.
    func checkSignInOnReturn() {
        // The setup guide is told when the person is signed in.
        guard claudeSignInNeeded, accuracySyncCanRun, browserIsRunning(), AUVSetupGuide.current?.isOpen != true else { return }
        if let lastSignInCheckAt,
           now().timeIntervalSince(lastSignInCheckAt) < Self.signInCheckOnReturnSpacing { return }
        lastSignInCheckAt = now()
        accuracySync(trigger: .automatic)
    }

    /// A read now and then ends because Safari suspended its page, which left the
    /// last reading to age for a whole interval.
    private func scheduleAutomaticRetry(evenWithAutomaticRefreshOff: Bool = false) {
        automaticRetryTask?.cancel()
        let connector = connector
        let sleep = automaticRetrySleep
        automaticRetryTask = Task { [weak self] in
            let readingsBefore = await connector.diagnostics().acceptedObservationCount
            do {
                try await sleep(Self.automaticRetryDelay)
            } catch {
                return
            }
            guard !Task.isCancelled,
                  await connector.diagnostics().acceptedObservationCount == readingsBefore,
                  let self,
                  evenWithAutomaticRefreshOff || self.automaticAccuracySyncInterval != nil,
                  !self.claudeSignInNeeded,
                  self.accuracySyncCanRun,
                  self.browserIsRunning()
            else { return }
            self.accuracySync(trigger: .automatic)
        }
    }

    /// A handshake that gets no answer while Safari runs leaves this stage, and
    /// the sync never reaches Safari. Once that has lasted, the page has had its
    /// chance to recover by itself and only a Safari restart is left.
    private func noteSyncOutcome(trigger: ClaudeSafariPromptTrigger) {
        // Only Safari needs a restart for that; Chrome's extension comes back
        // by itself.
        guard browser == .safari, browserAccuracyStage == .accuracyCompanionStarting else {
            safariPromptPolicy.companionAnswered()
            return
        }
        guard let safariRecovery, safariIsRunning() else { return }
        let now = safariRecovery.now()
        safariPromptPolicy.companionWasSilent(at: now)
        offerToStartSafari(.restart, trigger: trigger, at: now)
    }

    private func offerToStartSafari(
        _ prompt: ClaudeSafariPrompt,
        trigger: ClaudeSafariPromptTrigger,
        at date: Date = Date()
    ) {
        guard let safariRecovery, !safariPromptOpen else { return }
        // The guide is AUV's only window while it is open, and has its own page
        // for a browser to reopen. One that is closed simply starts.
        if AUVSetupGuide.current?.isOpen == true {
            if prompt == .launch, trigger == .user { startSafariThenSync(prompt, using: safariRecovery) }
            return
        }
        let promptsOff = consentStore.automaticSafariPromptsOff
        switch prompt {
        case .launch:
            safariPromptPolicy.safariWasClosed()
            guard safariPromptPolicy.asksToLaunch(trigger: trigger, automaticPromptsOff: promptsOff)
            else { return }
        case .restart:
            guard safariPromptPolicy.asksToRestart(
                at: date, trigger: trigger, automaticPromptsOff: promptsOff
            ) else { return }
        }
        safariPromptPolicy.didAsk(prompt)
        safariPromptOpen = true
        let answer = safariRecovery.ask(prompt, trigger)
        safariPromptOpen = false
        if answer.stopAskingDuringAutomaticRefresh {
            consentStore.automaticSafariPromptsOff = true
        }
        guard answer.accepted else { return }
        if prompt == .restart { safariPromptPolicy.restartAttempted() }
        startSafariThenSync(prompt, using: safariRecovery)
    }

    private func startSafariThenSync(
        _ prompt: ClaudeSafariPrompt,
        using recovery: ClaudeSafariRecovery
    ) {
        guard !actionInProgress else { return }
        actionInProgress = true
        activeAction = .refreshing
        safeError = nil
        let connector = connector
        Task {
            let started = switch prompt {
            case .launch: await recovery.launch()
            case .restart: await recovery.restart()
            }
            if started {
                // The first read after Safari starts has failed with no answer
                // from the page. The person just agreed to this, so a figure
                // should not have to wait for the next timed sync.
                scheduleAutomaticRetry(evenWithAutomaticRefreshOff: true)
                for attempt in 0..<ClaudeSafariRecovery.syncAttemptsAfterStart {
                    if attempt > 0 {
                        await recovery.sleep(ClaudeSafariRecovery.delayBetweenAttemptsAfterStart)
                    }
                    await connector.accuracySync()
                    updatePresentation(
                        lifecycle: await connector.lifecycleState(),
                        snapshot: await connector.currentSnapshot(),
                        diagnostics: await connector.diagnostics()
                    )
                    guard browserAccuracyStage == .accuracyCompanionStarting else {
                        safariPromptPolicy.companionAnswered()
                        break
                    }
                }
            }
            activeAction = nil
            actionInProgress = false
            await refreshAdmissions()
        }
    }

    private func schedulePeriodicAccuracySync() {
        periodicAccuracySyncTask?.cancel()
        periodicAccuracySyncTask = nil
        guard let interval = automaticAccuracySyncInterval else { return }
        let sleep = periodicSleep
        periodicAccuracySyncTask = Task { [weak self] in
            var delay = Self.periodicAccuracySyncFirstDelay
            while !Task.isCancelled {
                do {
                    try await sleep(delay)
                } catch {
                    return
                }
                delay = interval
                guard !Task.isCancelled, let self else { return }
                self.runPeriodicAccuracySyncIfDue()
            }
        }
    }

    func runOneShotAccuracySyncDiagnostic(
        maximumTerminalPolls: Int = 400,
        maximumCleanupPolls: Int = 50,
        sleep: @escaping @Sendable () async -> Void = {
            try? await Task.sleep(for: .milliseconds(100))
        },
        receiptProbe: @escaping @Sendable () -> Bool? =
            ClaudeAccuracySyncMachineVerifier.hostOwnedTabReceiptAbsent
    ) async -> ClaudeAccuracySyncMachineResult {
        let initial = await connector.diagnostics()
        guard consentStore.consentGranted else {
            return ClaudeAccuracySyncMachineResult(
                status: .consentRequired,
                exactAnchorReceived: false,
                tempTabReceiptAbsent: receiptProbe(),
                localSmartState: .classify(initial.localSmartState)
            )
        }

        await connector.accuracySync()
        var terminal = await connector.diagnostics()
        var remaining = maximumTerminalPolls
        while remaining > 0,
              terminal.automaticRefreshInFlight
                || terminal.browserAccuracyState == .syncing {
            remaining -= 1
            await sleep()
            terminal = await connector.diagnostics()
        }

        let timedOut = terminal.automaticRefreshInFlight
            || terminal.browserAccuracyState == .syncing
        let exactAnchorReceived = terminal.acceptedObservationCount
                > initial.acceptedObservationCount
            && terminal.currentQuotaIncludesSafariAccuracy
            && terminal.browserAccuracyState.isExactAnchorAvailable

        var receiptAbsent = receiptProbe()
        var cleanupRemaining = maximumCleanupPolls
        while exactAnchorReceived,
              receiptAbsent == false,
              cleanupRemaining > 0 {
            cleanupRemaining -= 1
            await sleep()
            receiptAbsent = receiptProbe()
        }

        await connector.stop()
        return ClaudeAccuracySyncMachineResult(
            status: ClaudeAccuracySyncMachineResult.Status.classify(
                diagnostics: terminal,
                exactAnchorReceived: exactAnchorReceived,
                timedOut: timedOut,
                receiptAbsent: receiptAbsent
            ),
            exactAnchorReceived: exactAnchorReceived,
            tempTabReceiptAbsent: receiptAbsent,
            localSmartState: .classify(terminal.localSmartState)
        )
    }

    func verifyCompanion() {
        run(.checkingCompanion) { connector in await connector.checkCompanion() }
    }

    func repairCompanion() {
        guard canRepairStatusLineConfiguration else { return }
        guard let configurationManager else {
            run(.repairing) { connector in await connector.syncNow() }
            return
        }
        guard !actionInProgress else { return }
        actionInProgress = true
        activeAction = .repairing
        Task {
            do {
                try configurationManager.repair()
                configurationRestoreFailure = nil
                await connector.syncNow()
            } catch {
                state = .failed
            }
            activeAction = nil
            actionInProgress = false
        }
    }

    func requestSafariSiteAccess() {
        run(.requestingSiteAccess) { connector in await connector.accuracySync() }
    }

    func retrySafariSiteAccess() {
        run(.retryingSiteAccess) { connector in await connector.accuracySync() }
    }

    func setAutoRefreshEnabled(_ enabled: Bool) {
        _ = enabled
        autoRefreshEnabled = false
        consentStore.autoRefreshEnabled = false
    }

    func setAllowSafariLaunch(_ allowed: Bool) {
        _ = allowed
        allowSafariLaunch = false
        consentStore.allowSafariLaunch = false
    }

    public func disconnect() {
        guard !actionInProgress else { return }
        actionInProgress = true
        activeAction = .disconnecting
        Task {
            await connector.prepareForConfigurationRestore()
            do {
                try configurationManager?.disable()
                configurationRestoreFailure = nil
                consentStore.consentGranted = false
                consentGranted = false
                consentStore.safariSetupFinished = false
                safariSetupFinished = false
                setClaudeSignInNeeded(false)
                state = .disconnected
            } catch {
                consentGranted = consentStore.consentGranted
                let failureState: ClaudeSettingsPresentationState = configurationManager?.check().state == .repairRequired
                    ? .companionOutdated
                    : .failed
                configurationRestoreFailure = failureState
                state = failureState
            }
            activeAction = nil
            actionInProgress = false
            await refreshAdmissions()
        }
    }

    private func setClaudeSignInNeeded(_ needed: Bool) {
        claudeSignInNeeded = needed
        consentStore.safariSignInNeeded = needed
    }

    private func snapshotReadyState() -> ClaudeSettingsPresentationState {
        switch state {
        case let .fresh(date): .fresh(date)
        case let .cached(date): .cached(date)
        case let .stale(date): .stale(date)
        default: .checking
        }
    }

    private func run(
        _ action: ClaudeSettingsAction,
        scansAgentsAfter: Bool = true,
        completion: (@MainActor () -> Void)? = nil,
        _ operation: @escaping @Sendable (ClaudeCodeUsageConnector) async -> Void
    ) {
        guard !actionInProgress else { return }
        actionInProgress = true
        activeAction = action
        safeError = nil
        let connector = self.connector
        Task {
            await operation(connector)
            consentGranted = consentStore.consentGranted
            let snapshot = await connector.currentSnapshot()
            updatePresentation(
                lifecycle: await connector.lifecycleState(),
                snapshot: snapshot,
                diagnostics: await connector.diagnostics()
            )
            activeAction = nil
            actionInProgress = false
            if scansAgentsAfter { await refreshAdmissions() }
            completion?()
        }
    }

    private func updatePresentation(
        lifecycle: ClaudeConnectorLifecycleState,
        snapshot: AgentUsageSnapshot,
        diagnostics: ClaudeBrowserConnectorDiagnostics
    ) {
        if let configurationRestoreFailure {
            state = configurationRestoreFailure
            return
        }
        let account = snapshot.channels.first(where: { $0.id == .account })
        estimateConfidence = account?.sourceConfidence
        lastExactAt = account?.lastExactAt
        if lastExactAt != nil, !safariSetupFinished {
            consentStore.safariSetupFinished = true
            safariSetupFinished = true
        }
        liveLinkStage = diagnostics.lastLiveLinkStage
        if accountNotice != diagnostics.accountNotice { accountNotice = diagnostics.accountNotice }
        currentQuotaIncludesSafariAccuracy = diagnostics.currentQuotaIncludesSafariAccuracy
        localSmartState = diagnostics.localSmartState
        browserAccuracyState = diagnostics.browserAccuracyState
        localSmartStage = diagnostics.localSmartStage
        browserAccuracyStage = diagnostics.browserAccuracyStage
        switch diagnostics.browserAccuracyStage {
        case .accuracySignInRequired:
            if !claudeSignInNeeded { setClaudeSignInNeeded(true) }
        case .accuracyExactReceived:
            if claudeSignInNeeded {
                setClaudeSignInNeeded(false)
            }
        default:
            break
        }
        safeError = nil
        state = switch lifecycle {
        case .disconnected: .disconnected
        case .checking: .checking
        case .waitingForUsagePage: .waitingForUsagePage
        case .websiteAccessRequired: .websiteAccessRequired
        case .signInRequired: .signInRequired
        case .waitingForSafari: .waitingForSafari
        case let .fresh(date): .fresh(date)
        case let .cached(date): .cached(date)
        case let .stale(date): .stale(date)
        case .companionDisabled: .companionDisabled
        case .companionOutdated: .companionOutdated
        case .unsupportedBrowser: .unsupportedBrowser
        case .browserUnavailable: .browserUnavailable
        case .nativeHostMissing: .nativeHostMissing
        case .nativeHostMismatched: .nativeHostMismatched
        case .extensionNotInstalled: .extensionNotInstalled
        case .inventoryRestartRequired: .inventoryRestartRequired
        case .inventoryLoading: .inventoryLoading
        case .companionStarting: .companionStarting
        case .protocolMismatch: .protocolMismatch
        case .companionUnavailable: .companionUnavailable
        case .routeChanged: .routeChanged
        case .failed: .failed
        }
        if lifecycle == .routeChanged {
            safeError = .routeChanged
        } else if snapshot.safeFailure == .timedOut {
            safeError = .timedOut
        } else if snapshot.safeFailure == .malformedResponse {
            safeError = .ambiguousUsagePage
        }
    }
}

private extension ClaudeBrowserAccuracyState {
    var isExactAnchorAvailable: Bool {
        if case .exactAnchorAvailable = self { return true }
        return false
    }
}

public struct ClaudeAccuracySyncMachineResult: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Equatable, Sendable {
        case exactAnchorReceived
        case consentRequired
        case browserUnavailable
        case companionUnavailable
        case updatePendingRestart
        case protocolMismatch
        case permissionRequired
        case signInRequired
        case routeRejected
        case usageUnavailable
        case tabCleanupFailed
        case timedOut
        case failed

        fileprivate static func classify(
            diagnostics: ClaudeBrowserConnectorDiagnostics,
            exactAnchorReceived: Bool,
            timedOut: Bool,
            receiptAbsent: Bool?
        ) -> Self {
            if timedOut { return .timedOut }
            if exactAnchorReceived {
                return receiptAbsent == false ? .tabCleanupFailed : .exactAnchorReceived
            }
            switch diagnostics.browserAccuracyStage {
            case .accuracyInventoryRestartRequired: return .updatePendingRestart
            case .accuracyProtocolMismatch: return .protocolMismatch
            case .accuracyPermissionRequired: return .permissionRequired
            case .accuracySignInRequired: return .signInRequired
            case .accuracyRequestMismatch, .accuracyRouteRejected: return .routeRejected
            case .accuracyUsageUnavailable: return .usageUnavailable
            case .accuracyTabUnavailable, .accuracyOwnedTabLost: return .tabCleanupFailed
            case .accuracyBrowserUnavailable: return .browserUnavailable
            case .accuracyHandshakeUnavailable, .accuracyInventoryLoading,
                 .accuracyCompanionStarting, .accuracyCompanionUnavailable,
                 .accuracyWorkDispatchFailed:
                return .companionUnavailable
            case .accuracyExactReceived:
                return .failed
            case .none, .localStatusLinePending, .localStatusLineRejected,
                 .localActivityDetectedAwaitingExactAnchor,
                 .localCodeActivityDetectedDesktopUnavailable,
                 .localCallbackWithoutQuotaWindows, .localExactReceived,
                 .desktopActivitySignalUnavailable:
                return .failed
            }
        }
    }

    public enum LocalSmartState: String, Codable, Equatable, Sendable {
        case exact
        case estimated
        case staleUnsupported
        case unavailable
        case error

        fileprivate static func classify(_ state: ClaudeLocalSmartState) -> Self {
            switch state {
            case .exactLocal: .exact
            case .estimated: .estimated
            case .staleUnsupported: .staleUnsupported
            case .unavailable: .unavailable
            case .error: .error
            }
        }
    }

    public let schemaVersion: Int
    public let status: Status
    public let exactAnchorReceived: Bool
    public let tempTabReceiptAbsent: Bool?
    public let localSmartState: LocalSmartState

    init(
        status: Status,
        exactAnchorReceived: Bool,
        tempTabReceiptAbsent: Bool?,
        localSmartState: LocalSmartState
    ) {
        schemaVersion = 1
        self.status = status
        self.exactAnchorReceived = exactAnchorReceived
        self.tempTabReceiptAbsent = tempTabReceiptAbsent
        self.localSmartState = localSmartState
    }

    public var processExitCode: Int32 {
        switch status {
        case .exactAnchorReceived: 0
        case .consentRequired: 2
        case .browserUnavailable: 13
        case .companionUnavailable: 3
        case .updatePendingRestart: 4
        case .protocolMismatch: 5
        case .permissionRequired: 6
        case .signInRequired: 7
        case .routeRejected: 8
        case .usageUnavailable: 9
        case .tabCleanupFailed: 10
        case .timedOut: 11
        case .failed: 12
        }
    }

    public func encodedJSONLine() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(0x0A)
        return data
    }
}

public enum ClaudeAccuracySyncMachineVerifier {
    public static let launchArgument = "--qualify-claude-accuracy-sync"

    @MainActor
    public static func runLive(
        bundleIdentifier: String?,
        environment: [String: String]
    ) async -> ClaudeAccuracySyncMachineResult {
        guard let runtime = try? UsageMonitorRuntime.live(
            bundleIdentifier: bundleIdentifier,
            environment: environment,
            startProviders: false
        ) else {
            return ClaudeAccuracySyncMachineResult(
                status: .failed,
                exactAnchorReceived: false,
                tempTabReceiptAbsent: hostOwnedTabReceiptAbsent(),
                localSmartState: .unavailable
            )
        }
        return await runtime.claudeSettings.runOneShotAccuracySyncDiagnostic()
    }

    static func hostOwnedTabReceiptAbsent() -> Bool? {
        guard let context = ClaudeBrowserRuntimeContext.current(),
              let endpoint = try? ClaudeSafariHostIPCEndpoint.appGroup(
                identifier: context.appGroupIdentifier
              ) else {
            return nil
        }
        let containerPath = URL(fileURLWithPath: endpoint.rootDirectoryPath)
            .deletingLastPathComponent().path
        do {
            return try ClaudeBrowserOwnedTabReceiptStore.isEmpty(
                endpoint: .safariHostOwnedTab(
                    containerDirectoryPath: containerPath
                )
            )
        } catch {
            return nil
        }
    }
}
