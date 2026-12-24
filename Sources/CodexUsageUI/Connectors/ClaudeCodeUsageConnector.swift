import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeStatusLineCore
import Foundation

enum ClaudeConnectorLifecycleState: Equatable, Sendable {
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

enum ClaudeBrowserCompanionHealth: Equatable, Sendable {
    case ready
    case disabled
    case outdated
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
}

extension ClaudeBrowserCompanionHealth {
    var allowsAuthoritativeHandshakeAttempt: Bool {
        switch self {
        case .ready, .inventoryRestartRequired, .inventoryLoading:
            return true
        case .disabled, .outdated, .unsupportedBrowser, .browserUnavailable,
             .nativeHostMissing, .nativeHostMismatched, .extensionNotInstalled,
             .companionStarting, .protocolMismatch, .companionUnavailable:
            return false
        }
    }
}

enum ClaudeBrowserInboundEvent: Sendable {
    case observation(Result<ClaudeBrowserObservationEnvelope, ClaudeBrowserBridgeError>)
    case automation(ClaudeBrowserAutomationEvent)
    /// A mutable-app classification of a terminal Host IPC failure. This is
    /// deliberately outside the browser protocol so Host/Companion bytes do
    /// not need to change merely to preserve an exact product-state reason.
    case dispatchFailure(ClaudeBrowserAutomaticDispatchResult)
}

enum ClaudeBrowserAutomaticDispatchResult: Equatable, Sendable {
    case dispatched
    case browserUnavailable
    case unsupportedBrowser
    case companionUnavailable
    case companionStarting
    case protocolMismatch
    case workDispatchFailed
}

/// Local Smart and Browser Accuracy are independent product channels. These
/// states intentionally do not share a failure case or a single connection
/// boolean: a degraded browser companion cannot erase healthy local truth.
enum ClaudeLocalSmartState: Equatable, Sendable {
    case exactLocal(Date)
    case estimated(Date)
    case staleUnsupported(Date?)
    case unavailable
    case error
}

enum ClaudeBrowserAccuracyState: Equatable, Sendable {
    case notConfigured
    case consentRequired
    case ready
    case companionUnavailable
    case updatePendingRestart
    case syncing
    case exactAnchorAvailable(Date)
    case error
}

enum ClaudeLiveLinkStageReason: String, Equatable, Sendable {
    case localStatusLinePending
    case localStatusLineRejected
    case localActivityDetectedAwaitingExactAnchor
    case localCodeActivityDetectedDesktopUnavailable
    case localCallbackWithoutQuotaWindows
    case localExactReceived
    case desktopActivitySignalUnavailable
    case accuracyHandshakeUnavailable
    case accuracyInventoryRestartRequired
    case accuracyInventoryLoading
    case accuracyCompanionStarting
    case accuracyProtocolMismatch
    case accuracyCompanionUnavailable
    case accuracyBrowserUnavailable
    case accuracyWorkDispatchFailed
    case accuracyRequestMismatch
    case accuracyPermissionRequired
    case accuracySignInRequired
    case accuracyRouteRejected
    case accuracyUsageUnavailable
    case accuracyTabUnavailable
    case accuracyOwnedTabLost
    case accuracyExactReceived

    var isAccuracyFailure: Bool {
        switch self {
        case .accuracyHandshakeUnavailable,
             .accuracyInventoryRestartRequired,
             .accuracyInventoryLoading,
             .accuracyCompanionStarting,
             .accuracyProtocolMismatch,
             .accuracyCompanionUnavailable,
             .accuracyBrowserUnavailable,
             .accuracyWorkDispatchFailed,
             .accuracyRequestMismatch,
             .accuracyPermissionRequired,
             .accuracySignInRequired,
             .accuracyRouteRejected,
             .accuracyUsageUnavailable,
             .accuracyTabUnavailable,
             .accuracyOwnedTabLost:
            true
        case .localStatusLinePending,
             .localStatusLineRejected,
             .localActivityDetectedAwaitingExactAnchor,
             .localCodeActivityDetectedDesktopUnavailable,
             .localCallbackWithoutQuotaWindows,
             .localExactReceived,
             .desktopActivitySignalUnavailable,
             .accuracyExactReceived:
            false
        }
    }
}

/// Tells one Claude account from another by its weekly reset, never by who
/// the account belongs to. An account's seven-day window ends at one moment
/// that claude.ai and Claude Code's status line report alike, so two readings
/// whose weekly windows are both still open but end at different moments come
/// from different accounts. No name, address or identifier is read or kept.
enum ClaudeAccountContinuity {
    /// Two readings from one source. Safari's reset is minute-precise text.
    static let sameSourceTolerance: TimeInterval = 5 * 60
    /// Safari's minute-precise text against the status line's exact seconds.
    static let crossSourceTolerance: TimeInterval = 10 * 60
    /// How long the card says earlier readings were cleared.
    static let switchNoticeDuration: TimeInterval = 30 * 60

    /// The newest weekly reading from `sources` whose window is still open
    /// at `moment`. A closed window says nothing about the account that comes
    /// after it.
    static func openWeeklyAnchor(
        in anchors: [ClaudeSmartWindowAnchor],
        sources: Set<ClaudeSmartSourceKind>,
        at moment: Date
    ) -> ClaudeSmartWindowAnchor? {
        anchors
            .filter {
                $0.windowKind == .sevenDay
                    && sources.contains($0.source)
                    && ($0.resetsAt.map { $0 > moment } ?? false)
            }
            .max { $0.observedAt < $1.observedAt }
    }

    static func openWeeklyReset(
        in anchors: [ClaudeSmartWindowAnchor],
        sources: Set<ClaudeSmartSourceKind>,
        at moment: Date
    ) -> Date? {
        openWeeklyAnchor(in: anchors, sources: sources, at: moment)?.resetsAt
    }

    static func isDifferentAccount(
        open: Date?,
        observed: Date?,
        tolerance: TimeInterval
    ) -> Bool {
        guard let open, let observed else { return false }
        return abs(open.timeIntervalSince(observed)) > tolerance
    }
}

/// What the Claude card says about accounts. Content-free: it never carries
/// the accounts themselves.
public enum ClaudeAccountNotice: String, Equatable, Sendable {
    /// The weekly reset moved while its window was open: readings from the
    /// earlier account were cleared.
    case accountSwitched
    /// Claude Code is signed in to a different account than Safari's
    /// claude.ai, so its readings are left out of the card.
    case claudeCodeOtherAccount
}

/// Claude Desktop's authorized plan cache is a quota estimate, not a
/// per-response event stream. This contract prevents an estimate-only Desktop
/// installation from being presented as though UMA can detect Desktop actions.
enum ClaudeDesktopActivityContract: Equatable, Sendable {
    case notApplicable
    case estimateOnlyNoActivitySignal
}

struct ClaudeBrowserProductionIntegration: Sendable {
    typealias MessageHandler = @Sendable (ClaudeBrowserInboundEvent) async -> Void

    let startListening: @Sendable (@escaping MessageHandler) async -> Void
    let stopListening: @Sendable () async -> Void
    let checkHealth: @Sendable () async -> ClaudeBrowserCompanionHealth
    let openUsagePage: @Sendable () async -> Bool
    let repairCompanion: @Sendable () async -> ClaudeBrowserCompanionHealth
    let verifyHandshake: @Sendable () async -> ClaudeBrowserCompanionVerification
    let requestAutomaticRefresh: @Sendable (String, Bool) async -> ClaudeBrowserAutomaticDispatchResult
    let closeOwnedUsageTab: @Sendable (String) async -> Void

    init(
        startListening: @escaping @Sendable (@escaping MessageHandler) async -> Void,
        stopListening: @escaping @Sendable () async -> Void,
        checkHealth: @escaping @Sendable () async -> ClaudeBrowserCompanionHealth,
        openUsagePage: @escaping @Sendable () async -> Bool,
        repairCompanion: @escaping @Sendable () async -> ClaudeBrowserCompanionHealth,
        verifyHandshake: @escaping @Sendable () async -> ClaudeBrowserCompanionVerification = { .unavailable },
        requestAutomaticRefresh: @escaping @Sendable (String, Bool) async -> ClaudeBrowserAutomaticDispatchResult = { _, _ in .unsupportedBrowser },
        closeOwnedUsageTab: @escaping @Sendable (String) async -> Void = { _ in }
    ) {
        self.startListening = startListening
        self.stopListening = stopListening
        self.checkHealth = checkHealth
        self.openUsagePage = openUsagePage
        self.repairCompanion = repairCompanion
        self.verifyHandshake = verifyHandshake
        self.requestAutomaticRefresh = requestAutomaticRefresh
        self.closeOwnedUsageTab = closeOwnedUsageTab
    }

    static func unavailable() -> Self {
        Self(
            startListening: { _ in },
            stopListening: {},
            checkHealth: { .nativeHostMissing },
            openUsagePage: { false },
            repairCompanion: { .nativeHostMissing },
            verifyHandshake: { .unavailable },
            requestAutomaticRefresh: { _, _ in .companionUnavailable },
            closeOwnedUsageTab: { _ in }
        )
    }
}

struct ClaudeBrowserConnectorDiagnostics: Equatable, Sendable {
    let acceptedObservationCount: Int
    let rejectedObservationCount: Int
    let pageOpenCount: Int
    let coalescedActionCount: Int
    let listenerStartCount: Int
    let automaticDispatchCount: Int
    let scheduledCycleCount: Int
    let automaticRefreshInFlight: Bool
    let schedulerActive: Bool
    /// Counts explicit Local Smart metadata projections. Accuracy callbacks do
    /// not increment this counter.
    let localActivityReaderInvocationCount: Int
    /// Counts bounded Local Smart reader invocations that may inspect the
    /// Claude-owned projects directory before immediate aggregate projection.
    let claudeProjectsAccessCount: Int
    /// Counts reads of the one exact Founder-authorized Claude Desktop cache.
    let desktopPlanUsageReadCount: Int
    /// Counts strict v2 cache samples accepted after all integrity gates.
    let desktopPlanUsageAcceptedCount: Int
    /// Content-free, bounded stage evidence for Local Smart and one-shot
    /// Accuracy Sync. It never includes provider values or page/session data.
    let lastLiveLinkStage: ClaudeLiveLinkStageReason?
    /// True only while the published exact account window set includes a
    /// still-current one-shot Safari Accuracy anchor. This is source metadata,
    /// not evidence that a new local status-line callback was received.
    let currentQuotaIncludesSafariAccuracy: Bool
    /// Independent Local Smart quota state. Browser health never mutates it.
    let localSmartState: ClaudeLocalSmartState
    /// Independent one-shot Browser Accuracy state. Local input failures never
    /// mutate it or invalidate an already admitted browser anchor.
    let browserAccuracyState: ClaudeBrowserAccuracyState
    let localSmartStage: ClaudeLiveLinkStageReason?
    let browserAccuracyStage: ClaudeLiveLinkStageReason?
    var accountNotice: ClaudeAccountNotice? = nil
}

actor ClaudeCodeUsageConnector: AgentUsageConnector {
    /// The plan claude.ai shows beside "Your usage", read by Accuracy Sync and
    /// kept across launches, so Claude's bars can be coloured for it without
    /// the person having to state it.
    static let detectedPlanDefaultsKey = "claude.detectedPlan"
    private var detectedPlan: String? = UserDefaults.standard.string(
        forKey: ClaudeCodeUsageConnector.detectedPlanDefaultsKey
    )

    private var detectedPlanMetrics: AgentAccountMetrics? {
        Self.planMetrics(detectedPlan)
    }

    static func planMetrics(_ plan: String?) -> AgentAccountMetrics? {
        guard let plan else { return nil }
        return AgentAccountMetrics(planLabel: plan, availableResets: nil, lifetimeTokens: nil, sevenDayTokens: nil)
    }

    typealias ConsentReader = @Sendable () async -> Bool
    typealias ConsentClearer = @Sendable () async -> Void
    typealias CacheReader = @Sendable () async -> Data?
    typealias CacheWriter = @Sendable (Data) async -> Void
    typealias CacheClearer = @Sendable () async -> Void
    typealias Now = @Sendable () -> Date
    typealias PreferenceReader = @Sendable () async -> Bool
    typealias Sleeper = @Sendable (TimeInterval) async throws -> Void

    static let connectorID = AgentConnectorID(rawValue: "claude.browserSync")!
    static let freshnessInterval: TimeInterval = 5 * 60
    /// Historical M5-AUTO cadence retained only so superseded fixtures compile.
    /// Local Smart Mode never schedules this interval.
    static let automaticRefreshInterval: TimeInterval = 5 * 60
    static let minimumAutomaticRefreshInterval: TimeInterval = 3 * 60
    static let automaticRefreshTimeout: TimeInterval = 45
    static let maximumRetainedAge: TimeInterval = 30 * 60
    static let maximumFutureSkew: TimeInterval = 30
    /// The least time between two full reads of local activity that file
    /// changes start. Claude Code appends to its transcript many times a
    /// second while it works, and each full read costs about two seconds of
    /// CPU on a busy machine, so reads that followed every change kept a core
    /// busy. Explicit refreshes are not held back by this.
    static let minimumObservedLocalReadInterval: TimeInterval = 4

    private static let capabilities: Set<AgentConnectorCapability> = [
        .connect,
        .reconnect,
        .refresh,
        .disconnect,
        .localActivity,
        .rateLimits,
        .passiveLocalAvailability,
    ]

    nonisolated let id = connectorID
    nonisolated let descriptor = AgentConnectorDescriptor(
        id: connectorID,
        providerName: "Claude Code",
        officialSource: "Claude Local Smart Mode · official status line · version-pinned Desktop estimate · on-demand Accuracy Sync",
        sourceTier: .officialStructuredHook,
        sourceVersion: "smart-1",
        supportedScopes: [.account, .session],
        capabilities: capabilities,
        configurationRequirements: [
            .userAuthorization,
            .officialManagedSession,
            .privacySafeLocalMetadataAccess,
        ],
        privacyAllowlist: [
            "fiveHourUsedPercentage",
            "fiveHourResetAt",
            "sevenDayUsedPercentage",
            "sevenDayResetAt",
            "observedAt",
            "localActivityTotalTokens",
            "localActivityLatestActivityAt",
            "localActivityModelFamilyKey",
            "localActivityCoveragePercent",
            // Aggregate local API-equivalent estimate, derived from the token
            // total already published above and public list prices. Not billing
            // data, and never per task: `localActivityTokenCounts`,
            // `localActivityTimestamp` and `localActivityModelIdentifier`
            // remain off this list.
            "localActivitySevenDayCostEstimate",
            "localActivityLifetimeCostEstimate",
            "desktopPlanFiveHourRemainingEstimate",
            "desktopPlanSevenDayRemainingEstimate",
            "desktopPlanObservedAt",
        ],
        supportsRestore: false,
        supportsUninstall: false,
        unsupportedFields: [
            "accountIdentity",
            "billing",
            "payment",
            "credentials",
            "tokens",
            "cookies",
            "browserSession",
            "prompt",
            "response",
            "transcript",
            "project",
            "sourceCode",
            "rawHTML",
            "rawDOM",
            "rawJSON",
        ],
        expectedRuntime: .none,
        localSourceClass: .admittedStructuredLocal,
        authenticationMethod: .officialApplicationOwnedSession,
        usageReadContract: .currentStructuredLocalRead,
        loginAssistance: .none
    )!

    private let integration: ClaudeBrowserProductionIntegration
    private let hasConsent: ConsentReader
    private let clearConsent: ConsentClearer
    private let clearCache: CacheClearer
    private let now: Now
    private let sleep: Sleeper
    private let statusStateStore: ClaudeStatusLineStateStore?
    private let statusStateMonitor: ClaudeStatusLineStateMonitor?
    private let localActivityReader: (any ClaudeLocalActivityReading)?
    private let desktopPlanUsageReader: (any ClaudeDesktopPlanUsageReading)?
    private let desktopActivityContract: ClaudeDesktopActivityContract
    private let anchorStore: (any ClaudeSmartAnchorStoring)?
    private let observedLocalReadInterval: TimeInterval
    private var localActivityObserver: CodexLocalActivityObserver?
    private var desktopPlanUsageMonitor: ClaudeDesktopPlanUsageMonitor?
    private var observedLocalReadTask: Task<Void, Never>?
    private var observedLocalReadPending = false
    private var observedLocalReadGeneration: UInt64 = 0
    private var lastLocalInputsReadAt: ContinuousClock.Instant?

    private var snapshot: AgentUsageSnapshot
    private var lastGood: AgentUsageSnapshot?
    private var lifecycle: ClaudeConnectorLifecycleState = .disconnected
    private var safariExactCurrentWindow = ClaudeSmartSourceSelector.exactFreshnessInterval
    private var snapshotContinuations: [UUID: AsyncStream<AgentUsageSnapshot>.Continuation] = [:]
    private var snapshotRemovalObserver: (@Sendable () -> Void)?
    private var snapshotPublicationRevision: UInt64 = 0
    private var listenerStarted = false
    private var localSmartStarted = false
    private var actionInFlight = false
    private var retentionTask: Task<Void, Never>?
    private var automaticTimeoutTask: Task<Void, Never>?
    private var automaticRequestID: String?
    private var automaticRefreshInFlight = false
    /// The last read through the browser brought no figures, or could not start.
    private var browserReadFailed = false
    private var acceptedObservationCount = 0
    private var acceptedObservationIDs: Set<String> = []
    private var acceptedObservationIDOrder: [String] = []
    private var rejectedObservationCount = 0
    private var pageOpenCount = 0
    private var coalescedActionCount = 0
    private var listenerStartCount = 0
    private var automaticDispatchCount = 0
    private var anchors: [ClaudeSmartWindowAnchor] = []
    private var anchorsLoaded = false
    private var latestActivity: ClaudeSanitizedLocalActivity?
    private var latestDesktopPlanUsage: ClaudeDesktopPlanUsageSnapshot?
    private var previousEstimates: [AgentRateLimitWindow.Kind: Double] = [:]
    private var continuityGeneration: [AgentRateLimitWindow.Kind: UInt64] = [
        .fiveHour: 0,
        .sevenDay: 0,
    ]
    private var localActivityReaderInvocationCount = 0
    private var claudeProjectsAccessCount = 0
    private var desktopPlanUsageReadCount = 0
    private var desktopPlanUsageAcceptedCount = 0
    private var lastLiveLinkStage: ClaudeLiveLinkStageReason?
    private var currentQuotaIncludesSafariAccuracy = false
    private var localSmartState: ClaudeLocalSmartState = .unavailable
    private var browserAccuracyState: ClaudeBrowserAccuracyState = .notConfigured
    private var localSmartStage: ClaudeLiveLinkStageReason?
    private var browserAccuracyStage: ClaudeLiveLinkStageReason?
    private var localSmartReadError = false
    /// Claude Code's status line reports a different account than Safari.
    private var claudeCodeAccountDiffers = false
    private var accountSwitchDetectedAt: Date?

    private var accountNotice: ClaudeAccountNotice? {
        if claudeCodeAccountDiffers { return .claudeCodeOtherAccount }
        if let accountSwitchDetectedAt,
           now().timeIntervalSince(accountSwitchDetectedAt)
               < ClaudeAccountContinuity.switchNoticeDuration {
            return .accountSwitched
        }
        return nil
    }

    init(
        integration: ClaudeBrowserProductionIntegration,
        hasConsent: @escaping ConsentReader,
        clearConsent: @escaping ConsentClearer = {},
        readCache: @escaping CacheReader = { nil },
        writeCache: @escaping CacheWriter = { _ in },
        clearCache: @escaping CacheClearer = {},
        now: @escaping Now = Date.init,
        autoRefreshEnabled: @escaping PreferenceReader = { false },
        allowSafariLaunch: @escaping PreferenceReader = { false },
        sleep: @escaping Sleeper = { interval in
            try await Task.sleep(for: .seconds(interval))
        },
        statusStateStore: ClaudeStatusLineStateStore? = nil,
        statusStateMonitor: ClaudeStatusLineStateMonitor? = nil,
        localActivityReader: (any ClaudeLocalActivityReading)? = nil,
        desktopPlanUsageReader: (any ClaudeDesktopPlanUsageReading)? = nil,
        desktopActivityContract: ClaudeDesktopActivityContract = .notApplicable,
        anchorStore: (any ClaudeSmartAnchorStoring)? = nil,
        observedLocalReadInterval: TimeInterval = minimumObservedLocalReadInterval
    ) {
        self.integration = integration
        self.observedLocalReadInterval = observedLocalReadInterval
        self.hasConsent = hasConsent
        self.clearConsent = clearConsent
        // Legacy Browser Sync cache reads/writes are intentionally retired.
        // Keep these arguments source-compatible for historical fixtures;
        // Disconnect still clears the old cache through `clearCache`.
        _ = readCache
        _ = writeCache
        self.clearCache = clearCache
        self.now = now
        _ = autoRefreshEnabled
        _ = allowSafariLaunch
        self.sleep = sleep
        self.statusStateStore = statusStateStore
        self.statusStateMonitor = statusStateMonitor
        self.localActivityReader = localActivityReader
        self.desktopActivityContract = desktopActivityContract
        self.desktopPlanUsageReader = desktopActivityContract == .estimateOnlyNoActivitySignal
            ? desktopPlanUsageReader
            : nil
        self.anchorStore = anchorStore
        snapshot = Self.unavailableSnapshot(
            state: .authenticationRequired,
            failure: .authorizationRequired,
            capturedAt: now()
        )
    }

    static func production(
        integration: ClaudeBrowserProductionIntegration = .unavailable(),
        hasConsent: @escaping ConsentReader = { false },
        clearConsent: @escaping ConsentClearer = {},
        readCache: @escaping CacheReader = { nil },
        writeCache: @escaping CacheWriter = { _ in },
        clearCache: @escaping CacheClearer = {},
        autoRefreshEnabled: @escaping PreferenceReader = { false },
        allowSafariLaunch: @escaping PreferenceReader = { false },
        statusStateURL: URL? = nil,
        localActivityReader: (any ClaudeLocalActivityReading)? = nil,
        desktopPlanUsageReader: (any ClaudeDesktopPlanUsageReading)? = nil,
        desktopActivityContract: ClaudeDesktopActivityContract = .notApplicable,
        anchorStore: (any ClaudeSmartAnchorStoring)? = nil
    ) -> ClaudeCodeUsageConnector {
        let stateStore = statusStateURL.map(ClaudeStatusLineStateStore.init(stateURL:))
        let stateMonitor = statusStateURL.map {
            ClaudeStatusLineStateMonitor(directoryURL: $0.deletingLastPathComponent())
        }
        return ClaudeCodeUsageConnector(
            integration: integration,
            hasConsent: hasConsent,
            clearConsent: clearConsent,
            readCache: readCache,
            writeCache: writeCache,
            clearCache: clearCache,
            autoRefreshEnabled: autoRefreshEnabled,
            allowSafariLaunch: allowSafariLaunch,
            statusStateStore: stateStore,
            statusStateMonitor: stateMonitor,
            localActivityReader: localActivityReader,
            desktopPlanUsageReader: desktopPlanUsageReader,
            desktopActivityContract: desktopActivityContract,
            anchorStore: anchorStore
        )
    }

    func permitsRead(for trigger: ProviderEligibilityScanTrigger) async -> Bool {
        _ = trigger
        return await hasConsent()
    }

    func probe() async -> AgentConnectorProbe {
        guard await hasConsent() else {
            return AgentConnectorProbe(
                state: .authenticationRequired,
                safeFailure: .authorizationRequired
            )
        }
        await loadSmartStateIfNeeded()
        await refreshLocalInputs()
        return AgentConnectorProbe(
            state: snapshot.hasValidData
                ? snapshot.state
                : (desktopActivityContract == .estimateOnlyNoActivitySignal
                    ? .unsupported
                    : .waitingForFirstResponse),
            safeFailure: snapshot.safeFailure
        )
    }

    /// Explicitly starts Local Smart observation. Browser-only actions use the
    /// narrower listener boundary below and must never reach local project or
    /// Desktop inputs as an incidental side effect.
    func start() async {
        guard await hasConsent() else { return }
        guard !localSmartStarted else { return }
        localSmartStarted = true
        if let statusStateMonitor {
            try? statusStateMonitor.start {
                Task { await self.statusStateChanged() }
            }
        }
        startLocalActivityObservationIfNeeded()
        startDesktopPlanUsageObservationIfNeeded()
        await refreshLocalInputs()
    }

    func refresh() async { await syncNow() }

    func refresh(trigger: CodexRefreshTrigger) async {
        switch trigger {
        case .timer, .wake:
            await refreshLocalInputs()
        case .providerEvent, .reconnect, .manual:
            await syncNow()
        }
    }

    func perform(_ command: AgentConnectorCommand) async {
        switch command {
        case .connect:
            await connect(openUsagePage: false)
        case .reconnect:
            await connect(openUsagePage: true)
        case .refresh:
            await syncNow()
        case .disconnect:
            await disconnect()
        }
    }

    func checkCompanion() async {
        // Companion qualification is content-free and deliberately precedes
        // the provider-consent boundary. Accuracy Sync remains consent-gated.
        await startBrowserListenerIfNeeded()
        lifecycle = .checking
        let health = await integration.checkHealth()
        guard health.allowsAuthoritativeHandshakeAttempt else {
            apply(health)
            return
        }
        switch await integration.verifyHandshake() {
        case .verified:
            browserAccuracyStage = nil
            browserAccuracyState = currentSafariAccuracyState(or: .ready)
            lifecycle = lifecycleForCurrentSnapshot()
        case .disabled:
            apply(.disabled)
        case .companionStarting:
            apply(.companionStarting)
        case .protocolMismatch:
            apply(.protocolMismatch)
        case .browserUnavailable:
            apply(.browserUnavailable)
        case .unavailable:
            // An advisory inventory result is allowed one authoritative
            // handshake attempt. If that attempt cannot prove the companion,
            // retain the more specific inventory state instead of collapsing
            // it into a generic Browser Accuracy failure.
            switch health {
            case .inventoryRestartRequired, .inventoryLoading:
                apply(health)
            default:
                apply(.companionUnavailable)
            }
        }
    }

    func connect(openUsagePage: Bool) async {
        guard await hasConsent() else {
            transitionToDisconnected()
            return
        }
        if openUsagePage {
            await accuracySync()
        } else {
            await start()
        }
    }

    func syncNow() async {
        guard await hasConsent() else {
            transitionToDisconnected()
            return
        }
        await start()
        await refreshLocalInputs()
    }

    /// A single explicitly requested account-truth correction. No timer,
    /// automatic retry, or persistent browser ownership can reach this path.
    func accuracySync() async {
        guard await hasConsent() else {
            browserAccuracyState = .consentRequired
            transitionToDisconnected()
            return
        }
        await startBrowserListenerIfNeeded()
        await requestBrowserRefresh()
    }

    func openUsagePage() async {
        guard await hasConsent() else {
            transitionToDisconnected()
            return
        }
        await startBrowserListenerIfNeeded()
        await runCoalescedAction(openUsagePage: true, repairing: false)
    }

    func repairCompanion() async {
        guard await hasConsent() else {
            transitionToDisconnected()
            return
        }
        await startBrowserListenerIfNeeded()
        await runCoalescedAction(openUsagePage: false, repairing: true)
    }

    func disconnect() async {
        await disconnectInternal(clearStoredConsent: true)
    }

    /// Stops every UMA-owned Claude source and clears sanitized state while
    /// retaining consent/configuration metadata until exact statusLine restore
    /// succeeds. Settings uses this transactional boundary for Disconnect.
    func prepareForConfigurationRestore() async {
        await disconnectInternal(clearStoredConsent: false)
    }

    private func disconnectInternal(clearStoredConsent: Bool) async {
        automaticTimeoutTask?.cancel()
        automaticTimeoutTask = nil
        if let automaticRequestID {
            await integration.closeOwnedUsageTab(automaticRequestID)
        }
        automaticRequestID = nil
        automaticRefreshInFlight = false
        retentionTask?.cancel()
        retentionTask = nil
        await integration.stopListening()
        listenerStarted = false
        localSmartStarted = false
        statusStateMonitor?.stop()
        localActivityObserver?.stop()
        desktopPlanUsageMonitor?.stop()
        cancelObservedLocalRead()
        lastGood = nil
        await clearCache()
        try? await anchorStore?.clear()
        anchors.removeAll()
        anchorsLoaded = false
        latestActivity = nil
        latestDesktopPlanUsage = nil
        previousEstimates.removeAll()
        lastLiveLinkStage = nil
        currentQuotaIncludesSafariAccuracy = false
        localSmartState = .unavailable
        browserAccuracyState = .notConfigured
        localSmartStage = nil
        browserAccuracyStage = nil
        localSmartReadError = false
        claudeCodeAccountDiffers = false
        accountSwitchDetectedAt = nil
        browserReadFailed = false
        if clearStoredConsent { await clearConsent() }
        transitionToDisconnected()
    }

    func stop() async {
        automaticTimeoutTask?.cancel()
        automaticTimeoutTask = nil
        if let automaticRequestID {
            await integration.closeOwnedUsageTab(automaticRequestID)
        }
        automaticRequestID = nil
        automaticRefreshInFlight = false
        retentionTask?.cancel()
        retentionTask = nil
        await integration.stopListening()
        listenerStarted = false
        localSmartStarted = false
        statusStateMonitor?.stop()
        localActivityObserver?.stop()
        desktopPlanUsageMonitor?.stop()
        cancelObservedLocalRead()
    }

    func currentSnapshot() async -> AgentUsageSnapshot {
        await publishSmartSnapshot()
        return snapshot
    }

    func snapshots() async -> AsyncStream<AgentUsageSnapshot> {
        let subscriptionID = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            snapshotContinuations[subscriptionID] = continuation
            continuation.yield(snapshot)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeSnapshotSubscription(subscriptionID) }
            }
        }
    }

    // Observation lifetime is independent of the application-owned connector.
    private func removeSnapshotSubscription(_ id: UUID) {
        snapshotContinuations.removeValue(forKey: id)
        snapshotRemovalObserver?()
    }

    /// Internal lifecycle diagnostic: signals after actor-owned detach completes.
    func observeSnapshotRemoval(_ observer: @escaping @Sendable () -> Void) {
        snapshotRemovalObserver = observer
    }

    func snapshotPublicationCount() -> UInt64 { snapshotPublicationRevision }

    func lifecycleState() async -> ClaudeConnectorLifecycleState {
        return lifecycle
    }

    func diagnostics() -> ClaudeBrowserConnectorDiagnostics {
        ClaudeBrowserConnectorDiagnostics(
            acceptedObservationCount: acceptedObservationCount,
            rejectedObservationCount: rejectedObservationCount,
            pageOpenCount: pageOpenCount,
            coalescedActionCount: coalescedActionCount,
            listenerStartCount: listenerStartCount,
            automaticDispatchCount: automaticDispatchCount,
            scheduledCycleCount: 0,
            automaticRefreshInFlight: automaticRefreshInFlight,
            schedulerActive: false,
            localActivityReaderInvocationCount: localActivityReaderInvocationCount,
            claudeProjectsAccessCount: claudeProjectsAccessCount,
            desktopPlanUsageReadCount: desktopPlanUsageReadCount,
            desktopPlanUsageAcceptedCount: desktopPlanUsageAcceptedCount,
            lastLiveLinkStage: lastLiveLinkStage,
            currentQuotaIncludesSafariAccuracy: currentQuotaIncludesSafariAccuracy,
            localSmartState: localSmartState,
            browserAccuracyState: browserAccuracyState,
            localSmartStage: localSmartStage,
            browserAccuracyStage: browserAccuracyStage,
            accountNotice: accountNotice
        )
    }

    /// `nil` while automatic refresh is off.
    func setAutomaticAccuracySyncInterval(_ interval: TimeInterval?) {
        safariExactCurrentWindow = ClaudeSmartSourceSelector.safariCurrentWindow(
            automaticSyncInterval: interval
        )
    }

    func automationPreferenceChanged() async {
        // Legacy preference callback retained for source compatibility only.
        // Recurring Safari automation is retired and cannot be restarted here.
    }

    private func requestBrowserRefresh() async {
        guard !actionInFlight, !automaticRefreshInFlight else {
            coalescedActionCount += 1
            return
        }
        actionInFlight = true
        defer { actionInFlight = false }
        browserAccuracyState = .syncing
        browserAccuracyStage = nil
        lifecycle = .checking
        let health = await integration.checkHealth()
        guard health.allowsAuthoritativeHandshakeAttempt else {
            apply(health)
            await finishAccuracySync()
            return
        }

        let requestID = UUID().uuidString.lowercased()
        automaticRequestID = requestID
        automaticRefreshInFlight = true
        let result = await integration.requestAutomaticRefresh(
            requestID,
            true
        )
        switch result {
        case .dispatched:
            automaticDispatchCount += 1
            scheduleAutomaticTimeout(for: requestID)
        case .browserUnavailable:
            setBrowserAccuracyStage(.accuracyBrowserUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            lifecycle = snapshot.hasValidData
                ? lifecycleForCurrentSnapshot()
                : .waitingForSafari
            await finishAccuracySync()
        case .unsupportedBrowser:
            apply(.unsupportedBrowser)
            await finishAccuracySync()
        case .companionUnavailable:
            apply(.companionUnavailable)
            await finishAccuracySync()
        case .companionStarting:
            apply(.companionStarting)
            await finishAccuracySync()
        case .protocolMismatch:
            apply(.protocolMismatch)
            await finishAccuracySync()
        case .workDispatchFailed:
            setBrowserAccuracyStage(.accuracyWorkDispatchFailed)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .failed
            await finishAccuracySync()
        }
    }

    private func scheduleAutomaticTimeout(for requestID: String) {
        automaticTimeoutTask?.cancel()
        let connector = self
        automaticTimeoutTask = Task {
            do {
                try await sleep(Self.automaticRefreshTimeout)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await connector.automaticRefreshTimedOut(requestID: requestID)
        }
    }

    private func automaticRefreshTimedOut(requestID: String) async {
        guard automaticRefreshInFlight, automaticRequestID == requestID else { return }
        await integration.closeOwnedUsageTab(requestID)
        setBrowserAccuracyStage(.accuracyHandshakeUnavailable)
        browserAccuracyState = currentSafariAccuracyState(or: .error)
        lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .failed
        await finishAccuracySync()
    }

    /// Someone asked for a new reading and there is no browser to read it
    /// through. An account that was never read in a browser is left alone.
    func noteBrowserReadUnavailable() async {
        guard !browserReadFailed, !automaticRefreshInFlight, !actionInFlight,
              anchors.contains(where: { $0.source == .exactSafariAccuracy }),
              await hasConsent()
        else { return }
        browserReadFailed = true
        await publishSmartSnapshot()
    }

    /// Only a reading that arrived ends a sync well. Every other end leaves
    /// the figures as they were, so the card has to say that it failed.
    private func finishAccuracySync(readFailed: Bool = true) async {
        automaticTimeoutTask?.cancel()
        automaticTimeoutTask = nil
        automaticRequestID = nil
        automaticRefreshInFlight = false
        // Settings reloads diagnostics when a snapshot is published. Every
        // one-shot terminal path must notify it without changing retained
        // provider data or its original successful-update timestamp.
        if readFailed, !browserReadFailed, !anchors.isEmpty {
            browserReadFailed = true
            await publishSmartSnapshot()
        } else {
            browserReadFailed = readFailed
            replace(snapshot)
        }
    }

    private func runCoalescedAction(openUsagePage: Bool, repairing: Bool) async {
        guard !actionInFlight else {
            coalescedActionCount += 1
            return
        }
        actionInFlight = true
        defer { actionInFlight = false }
        lifecycle = .checking
        let health = repairing
            ? await integration.repairCompanion()
            : await integration.checkHealth()
        guard health.allowsAuthoritativeHandshakeAttempt else {
            apply(health)
            return
        }
        guard openUsagePage else {
            lifecycle = snapshot.hasValidData
                ? lifecycleForCurrentSnapshot()
                : .waitingForUsagePage
            return
        }
        if await integration.openUsagePage() {
            pageOpenCount += 1
            browserAccuracyState = currentSafariAccuracyState(or: .ready)
            lifecycle = snapshot.hasValidData
                ? lifecycleForCurrentSnapshot()
                : .waitingForUsagePage
        } else {
            apply(.browserUnavailable)
        }
    }

    private func receive(_ event: ClaudeBrowserInboundEvent) async {
        switch event {
        case let .observation(result):
            await receiveObservation(result)
        case let .automation(event):
            await receiveAutomation(event)
        case let .dispatchFailure(result):
            await receiveDispatchFailure(result)
        }
    }

    private func receiveDispatchFailure(
        _ result: ClaudeBrowserAutomaticDispatchResult
    ) async {
        guard await hasConsent(), automaticRefreshInFlight else { return }
        switch result {
        case .protocolMismatch:
            setBrowserAccuracyStage(.accuracyProtocolMismatch)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .protocolMismatch
        case .browserUnavailable:
            setBrowserAccuracyStage(.accuracyBrowserUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .waitingForSafari
        case .companionUnavailable, .companionStarting:
            setBrowserAccuracyStage(
                result == .companionStarting
                    ? .accuracyCompanionStarting
                    : .accuracyCompanionUnavailable
            )
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            lifecycle = snapshot.hasValidData
                ? lifecycleForCurrentSnapshot()
                : (result == .companionStarting ? .companionStarting : .companionUnavailable)
        case .unsupportedBrowser:
            apply(.unsupportedBrowser)
        case .workDispatchFailed, .dispatched:
            setBrowserAccuracyStage(.accuracyWorkDispatchFailed)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .failed
        }
        await finishAccuracySync()
    }

    private func receiveObservation(
        _ result: Result<ClaudeBrowserObservationEnvelope, ClaudeBrowserBridgeError>
    ) async {
        guard await hasConsent(), automaticRefreshInFlight else {
            rejectedObservationCount += 1
            return
        }
        switch result {
        case let .success(envelope):
            do {
                try ClaudeBrowserMessageDecoder.validate(envelope)
                guard envelope.requestID == automaticRequestID else {
                    setBrowserAccuracyStage(.accuracyRequestMismatch)
                    throw ClaudeBrowserBridgeError.invalidContract
                }
                guard acceptedObservationIDs.insert(envelope.observationID).inserted else {
                    throw ClaudeBrowserBridgeError.invalidContract
                }
                acceptedObservationIDOrder.append(envelope.observationID)
                if acceptedObservationIDOrder.count > 64 {
                    acceptedObservationIDs.remove(acceptedObservationIDOrder.removeFirst())
                }
                guard let observedAt = Self.parseTimestamp(envelope.observation.observedAt),
                      now().timeIntervalSince(observedAt) >= -Self.maximumFutureSkew,
                      now().timeIntervalSince(observedAt) <= Self.freshnessInterval
                else {
                    throw ClaudeBrowserBridgeError.invalidTimestamp
                }
                browserReadFailed = false
                try await acceptSafariAccuracy(envelope, observedAt: observedAt)
                acceptedObservationCount += 1
                setBrowserAccuracyStage(.accuracyExactReceived)
                browserAccuracyState = .exactAnchorAvailable(observedAt)
                await finishAccuracySync(readFailed: false)
            } catch {
                rejectedObservationCount += 1
                if browserAccuracyStage != .accuracyRequestMismatch {
                    setBrowserAccuracyStage(.accuracyRouteRejected)
                }
                browserAccuracyState = currentSafariAccuracyState(or: .error)
                lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .routeChanged
                await finishAccuracySync()
            }
        case let .failure(error):
            rejectedObservationCount += 1
            switch error {
            case .socketUnavailable,
                 .socketConnectionFailed,
                 .socketWriteFailed,
                 .socketReadFailed:
                // A local-listener start failure must be recoverable on the
                // next explicit action; do not leave a phantom started flag.
                listenerStarted = false
                setBrowserAccuracyStage(.accuracyCompanionUnavailable)
                browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
                lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .failed
                await finishAccuracySync()
            case .messageEmpty,
                 .messageTooLarge,
                 .malformedJSON,
                 .invalidTopLevel,
                 .unexpectedField,
                 .missingField,
                 .invalidContract,
                 .invalidPercentage,
                 .invalidReset,
                 .invalidTimestamp,
                 .noAccountWindow,
                 .invalidBrowserOrigin,
                 .nativeMessagingFrameMalformed,
                 .socketUnsafe:
                setBrowserAccuracyStage(.accuracyRouteRejected)
                browserAccuracyState = currentSafariAccuracyState(or: .error)
                lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .routeChanged
                await finishAccuracySync()
            }
        }
    }

    private func receiveAutomation(_ event: ClaudeBrowserAutomationEvent) async {
        guard await hasConsent(),
              automaticRefreshInFlight,
              event.requestID == automaticRequestID
        else { return }
        switch event.status {
        case .extensionBackgroundReady, .nativeHandlerEntered,
             .nativeRequestDecoded, .runtimeGenerationValidated,
             .nativeResponseCreated, .nativeResponseSent,
             .extensionResponseReceived, .bridgeReady, .refreshStarted:
            return
        case .refreshCompleted:
            await finishAccuracySync()
        case .permissionRequired:
            setBrowserAccuracyStage(.accuracyPermissionRequired)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .websiteAccessRequired
            await finishAccuracySync()
        case .signInRequired:
            setBrowserAccuracyStage(.accuracySignInRequired)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .signInRequired
            await finishAccuracySync()
        case .routeRejected:
            setBrowserAccuracyStage(.accuracyRouteRejected)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .routeChanged
            await finishAccuracySync()
        case .browserUnavailable:
            setBrowserAccuracyStage(.accuracyBrowserUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .waitingForSafari
            await finishAccuracySync()
        case .usageUnavailable:
            setBrowserAccuracyStage(.accuracyUsageUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .failed
            await finishAccuracySync()
        case .tabUnavailable, .ownedTabClosed:
            setBrowserAccuracyStage(.accuracyTabUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .failed
            await finishAccuracySync()
        case .ownedTabOwnershipLost:
            setBrowserAccuracyStage(.accuracyOwnedTabLost)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            lifecycle = snapshot.hasValidData ? lifecycleForCurrentSnapshot() : .routeChanged
            await finishAccuracySync()
        }
    }

    func receiveEncodedStatusLinePacket(_ data: Data) async {
        guard let packet = try? ClaudeStatusLinePacket.decodePacket(data) else {
            rejectedObservationCount += 1
            return
        }
        await acceptStatusLine(packet)
    }

    /// The status line is one small file. Its change does not mean the
    /// project transcripts changed; when they did, their own observer says so.
    private func statusStateChanged() async {
        guard await hasConsent() else { return }
        await loadSmartStateIfNeeded()
        localSmartReadError = false
        await applyStatusAndPublish()
    }

    /// One lane for the reads that file changes start. A change while the lane
    /// is idle reads at once; changes during a read, or within
    /// `minimumObservedLocalReadInterval` of the last read, collapse into one
    /// read when the interval has passed.
    private func scheduleObservedLocalRead() {
        guard localSmartStarted else { return }
        observedLocalReadPending = true
        guard observedLocalReadTask == nil else { return }
        let generation = observedLocalReadGeneration
        observedLocalReadTask = Task { await self.drainObservedLocalReads(generation: generation) }
    }

    private func drainObservedLocalReads(generation: UInt64) async {
        defer {
            // A lane cancelled by stop must not clear the one a later start made.
            if generation == observedLocalReadGeneration { observedLocalReadTask = nil }
        }
        while observedLocalReadPending, !Task.isCancelled, localSmartStarted {
            if let last = lastLocalInputsReadAt {
                let elapsed = last.duration(to: .now)
                let interval = Duration.seconds(observedLocalReadInterval)
                if elapsed < interval {
                    let wait = interval - elapsed
                    try? await sleep(
                        Double(wait.components.seconds)
                            + Double(wait.components.attoseconds) / 1e18
                    )
                    guard !Task.isCancelled, localSmartStarted else { break }
                }
            }
            observedLocalReadPending = false
            await refreshLocalInputs()
        }
    }

    private func cancelObservedLocalRead() {
        observedLocalReadGeneration &+= 1
        observedLocalReadTask?.cancel()
        observedLocalReadTask = nil
        observedLocalReadPending = false
    }

    /// Starts only the sanitized Browser Accuracy callback boundary. This is
    /// deliberately independent from Local Smart observers/readers so a cold
    /// Companion check or Accuracy Sync cannot touch Claude project sessions.
    private func startBrowserListenerIfNeeded() async {
        guard await hasConsent() else { return }
        await loadSmartStateIfNeeded()
        guard !listenerStarted else { return }
        listenerStarted = true
        listenerStartCount += 1
        if !snapshot.hasValidData {
            lifecycle = .waitingForUsagePage
            replace(Self.unavailableSnapshot(
                state: desktopActivityContract == .estimateOnlyNoActivitySignal
                    ? .unsupported
                    : .waitingForFirstResponse,
                failure: nil,
                capturedAt: now()
            ))
        }
        let connector = self
        await integration.startListening { event in
            await connector.receive(event)
        }
    }

    private func startLocalActivityObservationIfNeeded() {
        if let localActivityObserver {
            localActivityObserver.start()
            return
        }
        guard let provider = localActivityReader
            as? any ClaudeLocalActivityObservationProviding
        else { return }
        let observer = provider.makeLocalActivityObserver { [weak self] in
            Task { await self?.scheduleObservedLocalRead() }
        }
        localActivityObserver = observer
        observer.start()
    }

    private func startDesktopPlanUsageObservationIfNeeded() {
        if let desktopPlanUsageMonitor {
            desktopPlanUsageMonitor.start()
            return
        }
        guard let provider = desktopPlanUsageReader
            as? any ClaudeDesktopPlanUsageObservationProviding
        else { return }
        let monitor = provider.makeMonitor { [weak self] in
            Task { await self?.scheduleObservedLocalRead() }
        }
        desktopPlanUsageMonitor = monitor
        monitor.start()
    }

    private func loadSmartStateIfNeeded() async {
        guard !anchorsLoaded else { return }
        anchorsLoaded = true
        if let anchorStore {
            anchors = await anchorStore.load()
            for kind in [AgentRateLimitWindow.Kind.fiveHour, .sevenDay] {
                continuityGeneration[kind] = anchors
                    .filter { $0.windowKind == kind }
                    .map(\.continuityGeneration)
                    .max() ?? 0
            }
        }
    }

    private func refreshLocalInputs() async {
        guard await hasConsent() else { return }
        await loadSmartStateIfNeeded()
        localSmartReadError = false
        lastLocalInputsReadAt = .now
        if let localActivityReader {
            localActivityReaderInvocationCount += 1
            claudeProjectsAccessCount += 1
            latestActivity = ClaudeSanitizedLocalActivity.project(
                localActivityReader.read(now: now())
            )
        }
        if let desktopPlanUsageReader {
            desktopPlanUsageReadCount += 1
            latestDesktopPlanUsage = desktopPlanUsageReader.read(now: now())
            if latestDesktopPlanUsage != nil {
                desktopPlanUsageAcceptedCount += 1
            }
        }
        await applyStatusAndPublish()
    }

    private func applyStatusAndPublish() async {
        if let statusStateStore {
            do {
                if let packet = try statusStateStore.read() {
                    await acceptStatusLine(packet, publish: false)
                } else if latestActivity != nil {
                    setLocalSmartStage(desktopActivityContract == .estimateOnlyNoActivitySignal
                        ? .localCodeActivityDetectedDesktopUnavailable
                        : .localActivityDetectedAwaitingExactAnchor)
                } else if desktopActivityContract == .estimateOnlyNoActivitySignal {
                    setLocalSmartStage(.desktopActivitySignalUnavailable)
                } else if localSmartStage == nil {
                    setLocalSmartStage(.localStatusLinePending)
                }
            } catch {
                // Unsafe or malformed state is rejected without replacing the
                // failure with private filesystem or provider detail.
                rejectedObservationCount += 1
                localSmartReadError = true
                setLocalSmartStage(.localStatusLineRejected)
            }
        }
        if desktopActivityContract == .estimateOnlyNoActivitySignal {
            if latestActivity != nil,
               localSmartStage == nil || localSmartStage == .localStatusLinePending
                    || localSmartStage == .desktopActivitySignalUnavailable {
                setLocalSmartStage(.localCodeActivityDetectedDesktopUnavailable)
            } else if latestActivity == nil,
                      localSmartStage == nil || localSmartStage == .localStatusLinePending {
                setLocalSmartStage(.desktopActivitySignalUnavailable)
            }
        }
        await publishSmartSnapshot()
    }

    private func acceptStatusLine(
        _ packet: ClaudeStatusLinePacket,
        publish: Bool = true
    ) async {
        let current = now()
        guard packet.observedAt <= current.addingTimeInterval(Self.maximumFutureSkew) else {
            rejectedObservationCount += 1
            return
        }
        guard packet.fiveHour != nil || packet.sevenDay != nil else {
            // The official callback ran, but this response did not expose
            // Pro/Max rate-limit fields. This is valid content-free receipt
            // evidence, not a malformed or rejected provider observation.
            acceptedObservationCount += 1
            setLocalSmartStage(.localCallbackWithoutQuotaWindows)
            if publish { await publishSmartSnapshot() }
            return
        }
        // The card follows Safari's account. While a Safari weekly window is
        // open, a status line whose weekly reset differs comes from another
        // account signed in to Claude Code, and none of its windows count.
        let reportedWeeklyReset = packet.sevenDay.map {
            Date(timeIntervalSince1970: TimeInterval($0.resetsAtEpochSeconds))
        }
        let safariWeek = ClaudeAccountContinuity.openWeeklyAnchor(
            in: anchors, sources: [.exactSafariAccuracy], at: packet.observedAt
        )
        var switchedAccount = false
        if let safariWeek {
            // The two weeks are compared only if both were open at one
            // moment. The stored status line is read again at every refresh,
            // so after a weekly reset it is often last week's: its week ended
            // before Safari's reading was taken, and that says nothing about
            // the account. The last verdict then stands.
            if let reportedWeeklyReset, reportedWeeklyReset > safariWeek.observedAt {
                claudeCodeAccountDiffers = ClaudeAccountContinuity.isDifferentAccount(
                    open: safariWeek.resetsAt,
                    observed: reportedWeeklyReset,
                    tolerance: ClaudeAccountContinuity.crossSourceTolerance
                )
            }
            if claudeCodeAccountDiffers {
                if publish { await publishSmartSnapshot() }
                return
            }
        } else {
            claudeCodeAccountDiffers = false
            switchedAccount = ClaudeAccountContinuity.isDifferentAccount(
                open: ClaudeAccountContinuity.openWeeklyReset(
                    in: anchors, sources: [.exactLocalStatusLine], at: packet.observedAt
                ),
                observed: reportedWeeklyReset,
                tolerance: ClaudeAccountContinuity.sameSourceTolerance
            )
        }
        let priorAnchors = anchors
        let priorContinuityGeneration = continuityGeneration
        if switchedAccount { forgetEarlierAccount() }
        if let window = packet.fiveHour {
            addExactAnchor(
                kind: .fiveHour,
                usedPercent: window.usedPercentage,
                resetsAt: Date(timeIntervalSince1970: TimeInterval(window.resetsAtEpochSeconds)),
                observedAt: packet.observedAt,
                source: .exactLocalStatusLine,
                schema: "status-\(packet.schemaVersion)"
            )
        }
        if let window = packet.sevenDay {
            addExactAnchor(
                kind: .sevenDay,
                usedPercent: window.usedPercentage,
                resetsAt: Date(timeIntervalSince1970: TimeInterval(window.resetsAtEpochSeconds)),
                observedAt: packet.observedAt,
                source: .exactLocalStatusLine,
                schema: "status-\(packet.schemaVersion)"
            )
        }
        let requiredCommit = anchors.filter { !priorAnchors.contains($0) }
        do {
            try await commitAnchors(required: requiredCommit)
        } catch {
            anchors = priorAnchors
            continuityGeneration = priorContinuityGeneration
            rejectedObservationCount += 1
            localSmartReadError = true
            setLocalSmartStage(.localStatusLineRejected)
            if publish { await publishSmartSnapshot() }
            return
        }
        if switchedAccount {
            accountSwitchDetectedAt = current
            forgetDetectedPlan()
        }
        acceptedObservationCount += 1
        setLocalSmartStage(.localExactReceived)
        if publish { await publishSmartSnapshot() }
    }

    private func acceptSafariAccuracy(
        _ envelope: ClaudeBrowserObservationEnvelope,
        observedAt: Date
    ) async throws {
        let priorAnchors = anchors
        let priorContinuityGeneration = continuityGeneration
        // A weekly reset that moved while its window was still open means
        // Safari is now signed in to another account: nothing of the earlier
        // one may stand in for a window this reading lacks.
        let reportedWeeklyReset = try envelope.observation.weeklyAllModels
            .flatMap { try Self.resetDate($0.resetAt) }
        // Both resets are validated before anything is forgotten.
        _ = try envelope.observation.fiveHour.flatMap { try Self.resetDate($0.resetAt) }
        let switchedAccount = ClaudeAccountContinuity.isDifferentAccount(
            open: ClaudeAccountContinuity.openWeeklyReset(
                in: anchors, sources: [.exactSafariAccuracy], at: observedAt
            ),
            observed: reportedWeeklyReset,
            tolerance: ClaudeAccountContinuity.sameSourceTolerance
        )
        if switchedAccount { forgetEarlierAccount() }
        var admitted = 0
        if let window = envelope.observation.fiveHour {
            let reset = try Self.resetDate(window.resetAt)
            addExactAnchor(
                kind: .fiveHour,
                usedPercent: window.usedPercentage,
                resetsAt: reset,
                observedAt: observedAt,
                source: .exactSafariAccuracy,
                schema: "safari-2"
            )
            admitted += 1
        }
        if let window = envelope.observation.weeklyAllModels {
            let reset = try Self.resetDate(window.resetAt)
            addExactAnchor(
                kind: .sevenDay,
                usedPercent: window.usedPercentage,
                resetsAt: reset,
                observedAt: observedAt,
                source: .exactSafariAccuracy,
                schema: "safari-2"
            )
            admitted += 1
        }
        guard admitted > 0 else {
            anchors = priorAnchors
            continuityGeneration = priorContinuityGeneration
            throw ClaudeBrowserBridgeError.noAccountWindow
        }
        // Claude Code readings from another account never stand beside
        // Safari's. With no open Claude Code week to compare, the last
        // verdict stands until its next status line.
        var claudeCodeDiffers = switchedAccount ? false : claudeCodeAccountDiffers
        if let reportedWeeklyReset {
            let statusWeeklyReset = ClaudeAccountContinuity.openWeeklyReset(
                in: anchors, sources: [.exactLocalStatusLine], at: observedAt
            )
            if statusWeeklyReset != nil {
                claudeCodeDiffers = ClaudeAccountContinuity.isDifferentAccount(
                    open: statusWeeklyReset,
                    observed: reportedWeeklyReset,
                    tolerance: ClaudeAccountContinuity.crossSourceTolerance
                )
                if claudeCodeDiffers {
                    anchors.removeAll { $0.source == .exactLocalStatusLine }
                }
            }
        }
        if switchedAccount, envelope.observation.planLabel == nil { forgetDetectedPlan() }
        // A reading without a plan, from an older companion or a page that
        // didn't show one, keeps the plan already known.
        if let plan = envelope.observation.planLabel,
           ClaudeBrowserObservation.allowedPlanLabels.contains(plan), plan != detectedPlan {
            detectedPlan = plan
            UserDefaults.standard.set(plan, forKey: Self.detectedPlanDefaultsKey)
        }
        let requiredCommit = anchors.filter { !priorAnchors.contains($0) }
        do {
            // Optional-reset Safari observations are sanitized exact state and
            // survive app relaunch. Estimation independently requires a real
            // reset, so durability never turns them into calibration anchors.
            try await commitAnchors(required: requiredCommit)
        } catch {
            anchors = priorAnchors
            continuityGeneration = priorContinuityGeneration
            throw error
        }
        claudeCodeAccountDiffers = claudeCodeDiffers
        if switchedAccount { accountSwitchDetectedAt = now() }
        await publishSmartSnapshot()
    }

    /// Exact truth is visible only after the owner-only store has atomically
    /// replaced its prior generation and a fresh read proves that the exact
    /// records being acknowledged are present. Production never treats a
    /// missing store or a write-only test double as a successful commit.
    private func commitAnchors(
        required: [ClaudeSmartWindowAnchor]
    ) async throws {
        guard let anchorStore else {
            throw ClaudeSmartAnchorStore.StoreError.commitVerificationFailed
        }
        try await anchorStore.save(anchors)
        let committed = await anchorStore.load()
        guard required.allSatisfy(committed.contains) else {
            throw ClaudeSmartAnchorStore.StoreError.commitVerificationFailed
        }
        anchors = committed
        for kind in [AgentRateLimitWindow.Kind.fiveHour, .sevenDay] {
            continuityGeneration[kind] = committed
                .filter { $0.windowKind == kind }
                .map(\.continuityGeneration)
                .max() ?? 0
        }
    }

    /// Drops every reading of the account that came before, so none of its
    /// windows can fill a gap in the new account's card.
    private func forgetEarlierAccount() {
        anchors.removeAll()
        for kind in [AgentRateLimitWindow.Kind.fiveHour, .sevenDay] {
            continuityGeneration[kind, default: 0] &+= 1
            previousEstimates[kind] = nil
        }
    }

    private func forgetDetectedPlan() {
        detectedPlan = nil
        UserDefaults.standard.removeObject(forKey: Self.detectedPlanDefaultsKey)
    }

    private func addExactAnchor(
        kind: AgentRateLimitWindow.Kind,
        usedPercent: Double,
        resetsAt: Date?,
        observedAt: Date,
        source: ClaudeSmartSourceKind,
        schema: String
    ) {
        if anchors.contains(where: {
            $0.windowKind == kind
                && $0.source == source
                && $0.observedAt == observedAt
                && $0.usedPercent == usedPercent
                && $0.resetsAt == resetsAt
        }) { return }

        let latest = anchors
            .filter { $0.windowKind == kind && $0.resetsAt != nil }
            .max { $0.observedAt < $1.observedAt }
        var generation = continuityGeneration[kind, default: 0]
        let modelChanged = latest.map {
            $0.modelFamilyKey == nil
                || latestActivity?.modelFamilyKey == nil
                || $0.modelFamilyKey != latestActivity?.modelFamilyKey
        } ?? false
        let sourceContractChanged = latest.map {
            $0.source != source || $0.sourceSchema != schema
        } ?? false
        let discontinuity = resetsAt != nil && (latest.map {
            $0.resetsAt != resetsAt
                || (observedAt >= $0.observedAt && usedPercent + 0.000_001 < $0.usedPercent)
                || modelChanged
                || sourceContractChanged
        } ?? false)
        if discontinuity {
            generation &+= 1
            continuityGeneration[kind] = generation
            previousEstimates[kind] = nil
        }
        guard let anchor = ClaudeSmartWindowAnchor(
            windowKind: kind,
            usedPercent: usedPercent,
            resetsAt: resetsAt,
            observedAt: observedAt,
            activityTotalTokens: resetsAt == nil ? nil : latestActivity?.totalTokens,
            source: source,
            modelFamilyKey: resetsAt == nil ? nil : latestActivity?.modelFamilyKey,
            sourceSchema: schema,
            continuityGeneration: generation
        ) else { return }
        anchors.append(anchor)
        anchors = Array(anchors.sorted { $0.observedAt < $1.observedAt }.suffix(24))
    }

    private func publishSmartSnapshot() async {
        let current = now()
        if let desktop = latestDesktopPlanUsage {
            // A qualified read does not grant an indefinitely current estimate.
            // Revalidate retained metadata without accessing the provider again.
            let age = current.timeIntervalSince(desktop.observedAt)
            if !age.isFinite
                || age < -ClaudeDesktopPlanUsageReader.Contract.maximumFutureSkew
                || age > ClaudeDesktopPlanUsageReader.Contract.maximumSampleAge {
                latestDesktopPlanUsage = nil
            }
        }
        var values: [ClaudeSmartWindowValue] = []
        var localEstimateDates: [Date] = []
        for kind in [AgentRateLimitWindow.Kind.fiveHour, .sevenDay] {
            // Local activity is Claude Code's. When Claude Code is another
            // account, it says nothing about the account on the card.
            let estimate = claudeCodeAccountDiffers ? nil : ClaudeSmartUsageEstimator.estimate(
                windowKind: kind,
                anchors: anchors,
                activity: latestActivity,
                previousEstimatedRemaining: previousEstimates[kind],
                now: current
            )
            if let estimate {
                previousEstimates[kind] = estimate.remainingPercent
                localEstimateDates.append(estimate.observedAt)
            }
            let matching = anchors.filter { $0.windowKind == kind }
            let selected = ClaudeSmartSourceSelector.select(
                windowKind: kind,
                statusLineAnchors: matching.filter { $0.source == .exactLocalStatusLine },
                safariAnchors: matching.filter { $0.source == .exactSafariAccuracy },
                estimate: estimate,
                desktopEstimate: latestDesktopPlanUsage?.value(for: kind),
                staleExact: matching.max { $0.observedAt < $1.observedAt },
                safariCurrentWindow: safariExactCurrentWindow,
                now: current
            )
            if let selected { values.append(selected) }
        }

        currentQuotaIncludesSafariAccuracy = values.contains {
            $0.source == .exactSafariAccuracy
        }
        refreshIndependentSourceStates(
            now: current,
            localEstimateDates: localEstimateDates
        )

        guard !values.isEmpty else {
            lifecycle = .waitingForUsagePage
            if let activity = latestActivity {
                // Local usage was safely projected even though no exact quota
                // anchor exists yet. Publish that truthful channel without
                // manufacturing a remaining percentage or claiming that no
                // Claude response has been observed.
                let activityDate = activity.latestActivityAt ?? activity.observedAt
                let activityFreshness = Self.localActivityFreshness(
                    observedAt: activityDate,
                    now: current
                )
                lifecycle = activityFreshness == .fresh
                    ? .fresh(activityDate)
                    : (activityFreshness == .cached
                        ? .cached(activityDate)
                        : .stale(activityDate))
                replace(AgentUsageSnapshot(
                    id: Self.connectorID,
                    providerName: "Claude Code",
                    state: activityFreshness == .stale ? .stale : .ready,
                    capturedAt: current,
                    lastSuccessfulAt: activityDate,
                    freshness: activityFreshness,
                    channels: [localActivityChannel(activity, now: current)],
                    capabilities: Self.capabilities,
                    safeFailure: nil
                ))
                return
            }
            if localSmartStage == .localCallbackWithoutQuotaWindows {
                // The official callback ran, but exact Pro/Max windows were
                // absent. Keep quota empty while distinguishing this verified
                // receipt from a never-invoked status-line integration.
                replace(AgentUsageSnapshot(
                    id: Self.connectorID,
                    providerName: "Claude Code",
                    state: .ready,
                    capturedAt: current,
                    lastSuccessfulAt: nil,
                    freshness: .unavailable,
                    channels: [],
                    capabilities: Self.capabilities,
                    safeFailure: nil
                ))
                return
            }
            replace(Self.unavailableSnapshot(
                state: desktopActivityContract == .estimateOnlyNoActivitySignal
                    ? .unsupported
                    : .waitingForFirstResponse,
                failure: nil,
                capturedAt: current
            ))
            return
        }
        let containsEstimate = values.contains(where: \.isEstimated)
        let containsCurrentExact = values.contains {
            $0.source == .exactLocalStatusLine || $0.source == .exactSafariAccuracy
        }
        let containsOnlyStale = values.allSatisfy { $0.source == .staleExact }
        // The last browser read brought nothing. Figures from Claude Code's own
        // status line don't depend on it; any other is only the last one known.
        let readFailed = browserReadFailed
            && !values.contains { $0.source == .exactLocalStatusLine }
        let freshness: AgentConnectorFreshness = readFailed
            ? .cached
            : containsCurrentExact
            ? .fresh
            : (containsOnlyStale ? .stale : .cached)
        let estimatedValues = values.filter(\.isEstimated)
        let containsDesktopEstimate = values.contains {
            $0.source == .estimatedDesktopCache
        }
        let confidence = estimatedValues.map(\.confidence).min(by: {
            Self.confidenceRank($0) < Self.confidenceRank($1)
        }) ?? .high
        let lastExactAt = values.filter {
            $0.source == .exactLocalStatusLine || $0.source == .exactSafariAccuracy
        }.map(\.observedAt).max()
        let sourceKinds = Set(values.map(\.source))
        let sourceVersion: String
        switch sourceKinds {
        case [.estimatedDesktopCache]:
            sourceVersion = "smart-1-desktop-estimate"
        case [.estimatedLocal]:
            sourceVersion = "smart-1-local-estimate"
        case [.exactLocalStatusLine]:
            sourceVersion = "smart-1-local-exact"
        case [.exactSafariAccuracy]:
            sourceVersion = "smart-1-safari-exact"
        case [.staleExact]:
            sourceVersion = "smart-1-stale"
        default:
            sourceVersion = "smart-1-mixed"
        }
        let account = AgentUsageChannel(
            id: .account,
            sourceTier: containsEstimate
                ? .authorizedLocalEstimate
                : .officialStructuredHook,
            sourceVersion: sourceVersion,
            scopes: [.account],
            provenance: containsEstimate ? .locallyEstimated : .providerReported,
            freshness: freshness,
            capturedAt: values.map(\.observedAt).max(),
            coverageNote: containsDesktopEstimate
                ? "Claude Desktop plan usage · estimated"
                : "Claude Local Smart Mode",
            sourceConfidence: containsEstimate ? confidence.rawValue : "exact",
            lastExactAt: lastExactAt,
            rateLimitWindows: values.map {
                AgentRateLimitWindow(
                    id: $0.windowKind == .fiveHour ? "five-hour" : "seven-day",
                    kind: $0.windowKind,
                    usedPercent: nil,
                    remainingPercent: $0.remainingPercent,
                    isEstimated: $0.isEstimated,
                    isUnlimited: false,
                    resetsAt: $0.resetsAt
                )
            },
            accountMetrics: detectedPlanMetrics,
            localActivityMetrics: nil,
            safeFailure: readFailed || freshness == .stale ? .unavailable : nil
        )
        var channels = [account]
        if let activity = latestActivity {
            channels.append(localActivityChannel(activity, now: current))
        }
        let next = AgentUsageSnapshot(
            id: Self.connectorID,
            providerName: "Claude Code",
            state: freshness == .stale ? .stale : .ready,
            capturedAt: current,
            lastSuccessfulAt: values.map(\.observedAt).max(),
            freshness: freshness,
            channels: channels,
            capabilities: Self.capabilities,
            safeFailure: readFailed || freshness == .stale ? .unavailable : nil
        )
        lastGood = next
        lifecycle = freshness == .fresh
            ? .fresh(next.lastSuccessfulAt ?? current)
            : (freshness == .cached
                ? .cached(next.lastSuccessfulAt ?? current)
                : .stale(next.lastSuccessfulAt ?? current))
        replace(next)
    }

    private func refreshIndependentSourceStates(
        now current: Date,
        localEstimateDates: [Date]
    ) {
        let currentLocalExact = anchors.filter {
            $0.source == .exactLocalStatusLine
                && ($0.resetsAt.map { $0 > current } ?? false)
                && current.timeIntervalSince($0.observedAt) >= 0
                && current.timeIntervalSince($0.observedAt)
                    <= ClaudeSmartSourceSelector.exactFreshnessInterval
        }.max { $0.observedAt < $1.observedAt }
        let latestLocalAnchor = anchors.filter {
            $0.source == .exactLocalStatusLine
        }.max { $0.observedAt < $1.observedAt }

        if let currentLocalExact {
            localSmartState = .exactLocal(currentLocalExact.observedAt)
        } else if let estimatedAt = (
            localEstimateDates + [latestDesktopPlanUsage?.observedAt].compactMap { $0 }
        ).max() {
            localSmartState = .estimated(estimatedAt)
        } else if localSmartReadError {
            localSmartState = .error
        } else if let latestLocalAnchor {
            localSmartState = .staleUnsupported(latestLocalAnchor.observedAt)
        } else if desktopActivityContract == .estimateOnlyNoActivitySignal {
            localSmartState = .staleUnsupported(nil)
        } else {
            localSmartState = .unavailable
        }

        guard browserAccuracyState != .syncing else { return }
        if let exactAt = currentSafariAccuracyObservedAt() {
            browserAccuracyState = .exactAnchorAvailable(exactAt)
        } else if case .exactAnchorAvailable = browserAccuracyState {
            browserAccuracyState = .ready
        }
    }

    private func localActivityChannel(
        _ activity: ClaudeSanitizedLocalActivity,
        now: Date
    ) -> AgentUsageChannel {
        let surfaces = activity.observedSurfaces.map(\.displayName)
        let coverageNote = surfaces.isEmpty
            ? "Sanitized local usage metadata"
            : "Observed surfaces: " + surfaces.joined(separator: ", ")
        return AgentUsageChannel(
            id: .localActivity,
            sourceTier: .officialCLIOrMetadata,
            sourceVersion: "local-sanitized-1",
            scopes: [.session],
            provenance: .locallyEstimated,
            freshness: Self.localActivityFreshness(
                observedAt: activity.latestActivityAt ?? activity.observedAt,
                now: now
            ),
            capturedAt: activity.latestActivityAt ?? activity.observedAt,
            coverageNote: coverageNote,
            sourceConfidence: activity.deduplicationConfidence == .exact
                ? "medium" : "low",
            rateLimitWindows: [],
            accountMetrics: nil,
            localActivityMetrics: AgentLocalActivityMetrics(
                recentTaskCount: nil,
                recentTaskTokens: [],
                recentTaskCapturedAt: [],
                sessionTokens: activity.totalTokens,
                estimatedSevenDayUSD: activity.sevenDayCostUSD,
                estimatedLifetimeUSD: activity.lifetimeCostUSD,
                coveragePercent: activity.coveragePercent,
                // The key already carries every recognized family, so a flat
                // 0-or-1 under-reported a count that cost nothing to read.
                recognizedModelCount: activity.modelFamilyCount
            ),
            safeFailure: nil
        )
    }

    private static func localActivityFreshness(
        observedAt: Date,
        now: Date
    ) -> AgentConnectorFreshness {
        let age = now.timeIntervalSince(observedAt)
        if age < 0 || age >= maximumRetainedAge { return .stale }
        if age >= freshnessInterval { return .cached }
        return .fresh
    }

    private static func confidenceRank(_ value: ClaudeSmartConfidence) -> Int {
        switch value {
        case .high: 3
        case .medium: 2
        case .low: 1
        case .insufficient: 0
        }
    }

    private func refreshAge() async {
        guard let lastGood, let lastSuccessfulAt = lastGood.lastSuccessfulAt else { return }
        let age = now().timeIntervalSince(lastSuccessfulAt)
        if age >= Self.maximumRetainedAge {
            self.lastGood = nil
            await clearCache()
            lifecycle = .failed
            replace(Self.unavailableSnapshot(
                state: .failed,
                failure: .unavailable,
                capturedAt: now()
            ))
        } else if age >= Self.freshnessInterval, snapshot.freshness != .stale {
            let stale = Self.retained(lastGood, freshness: .stale, failure: .unavailable, now: now())
            self.lastGood = stale
            lifecycle = .stale(lastSuccessfulAt)
            replace(stale)
            scheduleRetention(from: lastSuccessfulAt)
        }
    }

    private func scheduleRetention(from observedAt: Date) {
        retentionTask?.cancel()
        let connector = self
        let age = max(0, now().timeIntervalSince(observedAt))
        let nextBoundary = age < Self.freshnessInterval
            ? Self.freshnessInterval
            : Self.maximumRetainedAge
        let delay = max(0, nextBoundary - age)
        retentionTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await connector.retentionTimerFired()
        }
    }

    private func retentionTimerFired() async {
        retentionTask = nil
        await refreshAge()
    }

    private func setLocalSmartStage(_ stage: ClaudeLiveLinkStageReason) {
        localSmartStage = stage
        lastLiveLinkStage = stage
    }

    private func setBrowserAccuracyStage(_ stage: ClaudeLiveLinkStageReason) {
        browserAccuracyStage = stage
        lastLiveLinkStage = stage
    }

    private func currentSafariAccuracyObservedAt() -> Date? {
        let current = now()
        return anchors.filter {
            $0.source == .exactSafariAccuracy
                && ($0.resetsAt.map { $0 > current } ?? true)
                && current.timeIntervalSince($0.observedAt) >= 0
                && current.timeIntervalSince($0.observedAt) <= safariExactCurrentWindow
        }.map(\.observedAt).max()
    }

    private func currentSafariAccuracyState(
        or fallback: ClaudeBrowserAccuracyState
    ) -> ClaudeBrowserAccuracyState {
        currentSafariAccuracyObservedAt().map(ClaudeBrowserAccuracyState.exactAnchorAvailable)
            ?? fallback
    }

    /// Browser health is source-scoped. It updates only the one-shot Accuracy
    /// state and a compatibility lifecycle used by older settings surfaces;
    /// it never clears anchors, Local Smart inputs, or the effective snapshot.
    private func apply(_ health: ClaudeBrowserCompanionHealth) {
        let unavailableLifecycle: ClaudeConnectorLifecycleState
        switch health {
        case .ready:
            browserAccuracyStage = nil
            browserAccuracyState = currentSafariAccuracyState(or: .ready)
            unavailableLifecycle = .waitingForUsagePage
        case .inventoryRestartRequired:
            setBrowserAccuracyStage(.accuracyInventoryRestartRequired)
            browserAccuracyState = .updatePendingRestart
            unavailableLifecycle = .inventoryRestartRequired
        case .inventoryLoading:
            setBrowserAccuracyStage(.accuracyInventoryLoading)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .inventoryLoading
        case .companionStarting:
            setBrowserAccuracyStage(.accuracyCompanionStarting)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .companionStarting
        case .protocolMismatch:
            setBrowserAccuracyStage(.accuracyProtocolMismatch)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            unavailableLifecycle = .protocolMismatch
        case .companionUnavailable:
            setBrowserAccuracyStage(.accuracyCompanionUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .companionUnavailable
        case .browserUnavailable:
            setBrowserAccuracyStage(.accuracyBrowserUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .browserUnavailable
        case .disabled:
            setBrowserAccuracyStage(.accuracyCompanionUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .companionDisabled
        case .outdated:
            setBrowserAccuracyStage(.accuracyProtocolMismatch)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            unavailableLifecycle = .companionOutdated
        case .unsupportedBrowser:
            setBrowserAccuracyStage(.accuracyCompanionUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .unsupportedBrowser
        case .nativeHostMissing:
            setBrowserAccuracyStage(.accuracyCompanionUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .nativeHostMissing
        case .nativeHostMismatched:
            setBrowserAccuracyStage(.accuracyProtocolMismatch)
            browserAccuracyState = currentSafariAccuracyState(or: .error)
            unavailableLifecycle = .nativeHostMismatched
        case .extensionNotInstalled:
            setBrowserAccuracyStage(.accuracyCompanionUnavailable)
            browserAccuracyState = currentSafariAccuracyState(or: .companionUnavailable)
            unavailableLifecycle = .extensionNotInstalled
        }
        lifecycle = snapshot.hasValidData
            ? lifecycleForCurrentSnapshot()
            : unavailableLifecycle
    }

    private func probeState(for health: ClaudeBrowserCompanionHealth) -> AgentConnectorState {
        switch health {
        case .ready: .waitingForFirstResponse
        case .disabled, .outdated, .nativeHostMissing, .nativeHostMismatched,
             .extensionNotInstalled, .inventoryRestartRequired, .inventoryLoading,
             .companionStarting, .protocolMismatch, .companionUnavailable:
            .waitingForFirstResponse
        case .unsupportedBrowser: .unsupported
        case .browserUnavailable: .inactive
        }
    }

    private func lifecycleForCurrentSnapshot() -> ClaudeConnectorLifecycleState {
        let date = snapshot.lastSuccessfulAt ?? snapshot.capturedAt
        return switch snapshot.freshness {
        case .fresh: .fresh(date)
        case .cached: .cached(date)
        case .stale: .stale(date)
        case .unavailable: .failed
        }
    }

    private func transitionToDisconnected() {
        acceptedObservationIDs.removeAll(keepingCapacity: false)
        acceptedObservationIDOrder.removeAll(keepingCapacity: false)
        lifecycle = .disconnected
        replace(Self.unavailableSnapshot(
            state: .authenticationRequired,
            failure: .authorizationRequired,
            capturedAt: now()
        ))
    }

    private func replace(_ next: AgentUsageSnapshot) {
        snapshot = next
        snapshotPublicationRevision &+= 1
        for continuation in snapshotContinuations.values {
            continuation.yield(next)
        }
    }

    private static func snapshot(
        from envelope: ClaudeBrowserObservationEnvelope,
        observedAt: Date,
        freshness: AgentConnectorFreshness = .fresh
    ) throws -> AgentUsageSnapshot {
        var windows: [AgentRateLimitWindow] = []
        if let five = envelope.observation.fiveHour {
            windows.append(AgentRateLimitWindow(
                id: "five-hour",
                kind: .fiveHour,
                usedPercent: five.usedPercentage,
                isUnlimited: false,
                resetsAt: try resetDate(five.resetAt)
            ))
        }
        if let seven = envelope.observation.weeklyAllModels {
            windows.append(AgentRateLimitWindow(
                id: "seven-day",
                kind: .sevenDay,
                usedPercent: seven.usedPercentage,
                isUnlimited: false,
                resetsAt: try resetDate(seven.resetAt)
            ))
        }
        guard !windows.isEmpty else { throw ClaudeBrowserBridgeError.noAccountWindow }
        let failure: AgentSafeFailure? = freshness == .fresh ? nil : .unavailable
        let channel = AgentUsageChannel(
            id: .account,
            sourceTier: .authorizedReadOnlyRemote,
            sourceVersion: "browser-2",
            scopes: [.account],
            provenance: .providerReported,
            freshness: freshness,
            capturedAt: observedAt,
            coverageNote: "Claude official Usage page · one-shot Accuracy Sync",
            rateLimitWindows: windows,
            accountMetrics: planMetrics(envelope.observation.planLabel),
            localActivityMetrics: nil,
            safeFailure: failure
        )
        return AgentUsageSnapshot(
            id: connectorID,
            providerName: "Claude Code",
            state: freshness == .stale ? .stale : .ready,
            capturedAt: observedAt,
            lastSuccessfulAt: observedAt,
            freshness: freshness,
            channels: [channel],
            capabilities: capabilities,
            safeFailure: failure
        )
    }

    private static func retained(
        _ snapshot: AgentUsageSnapshot,
        freshness: AgentConnectorFreshness,
        failure: AgentSafeFailure,
        now: Date
    ) -> AgentUsageSnapshot {
        AgentUsageSnapshot(
            id: snapshot.id,
            providerName: snapshot.providerName,
            state: freshness == .stale ? .stale : .ready,
            capturedAt: now,
            lastSuccessfulAt: snapshot.lastSuccessfulAt,
            freshness: freshness,
            channels: snapshot.channels.map { channel in
                AgentUsageChannel(
                    id: channel.id,
                    sourceTier: channel.sourceTier,
                    sourceVersion: channel.sourceVersion,
                    scopes: channel.scopes,
                    provenance: channel.provenance,
                    freshness: freshness,
                    capturedAt: channel.capturedAt,
                    coverageNote: channel.coverageNote,
                    rateLimitWindows: channel.rateLimitWindows,
                    accountMetrics: channel.accountMetrics,
                    localActivityMetrics: channel.localActivityMetrics,
                    safeFailure: failure,
                    availability: channel.availability,
                    accountCreditSnapshot: channel.accountCreditSnapshot
                )
            },
            capabilities: snapshot.capabilities,
            safeFailure: failure,
            selectedWindowID: snapshot.selectedWindowID
        )
    }

    private static func unavailableSnapshot(
        state: AgentConnectorState,
        failure: AgentSafeFailure?,
        capturedAt: Date
    ) -> AgentUsageSnapshot {
        AgentUsageSnapshot(
            id: connectorID,
            providerName: "Claude Code",
            state: state,
            capturedAt: capturedAt,
            lastSuccessfulAt: nil,
            freshness: .unavailable,
            channels: [],
            capabilities: capabilities,
            safeFailure: failure
        )
    }

    private static func resetDate(_ raw: String?) throws -> Date? {
        guard let raw else { return nil }
        guard let date = parseTimestamp(raw) else { throw ClaudeBrowserBridgeError.invalidReset }
        return date
    }

    private static func parseTimestamp(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }
}
