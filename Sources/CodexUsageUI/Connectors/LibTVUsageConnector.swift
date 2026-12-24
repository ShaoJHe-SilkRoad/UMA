import ClaudeBrowserBridgeProtocol
import Foundation

/// LibTV credits read from LiblibAI's official credit-details page through
/// the Safari Bridge, in the person's own signed-in Safari. LibTV spends the
/// credits of the LiblibAI account, so the card is that account's balance.
///
/// The card is the credits the account can spend now, a count rather than a
/// share of a window, with the subscription's next reset. The bar is that
/// count over a month's grant, full at most (see `LibTVCreditSettings`).
actor LibTVUsageConnector: AgentUsageConnector {
    typealias UsageReader = @Sendable () async throws -> LibTVBrowserObservation
    typealias PreferenceReader = @Sendable () async -> Bool
    typealias Now = @Sendable () -> Date
    typealias Stopper = @Sendable () async -> Void

    static let connectorID = AgentConnectorID(rawValue: "libtv.browserCredits")!
    static let providerName = "LibTV"
    static let sourceVersion = "libtv-web-credits-1"
    static let freshnessInterval: TimeInterval = 5 * 60
    static let staleInterval: TimeInterval = 30 * 60
    /// Timer reads follow AUV's own automatic refresh; this only keeps them
    /// from opening Safari tabs more often than every five minutes.
    static let minimumTimerReadSpacing: TimeInterval = 5 * 60
    /// A timer tick that comes a moment early still reads, so the card is
    /// not left showing a cached value for a second five minutes.
    static let timerGrace: TimeInterval = 30

    static let capabilities: Set<AgentConnectorCapability> = [
        .connect,
        .reconnect,
        .refresh,
        .disconnect,
        .sanitizedLastValidRestore,
        .automaticRefresh,
    ]

    nonisolated let id = connectorID
    nonisolated let descriptor = AgentConnectorDescriptor(
        id: connectorID,
        providerName: providerName,
        officialSource: "liblib.art credit details page · Safari Bridge",
        sourceTier: .authorizedReadOnlyRemote,
        sourceVersion: sourceVersion,
        supportedScopes: [.account],
        capabilities: capabilities,
        configurationRequirements: [.userAuthorization],
        privacyAllowlist: [
            "totalCredits",
            "subscriptionCredits",
            "rechargeCredits",
            "modelCardCredits",
            "freeCredits",
            "subscriptionResetAt",
            "planLabel",
            "projectName",
            "projectCredits",
            "observedAt",
            "sourceVersion",
            "freshness",
        ],
        supportsRestore: false,
        supportsUninstall: false,
        unsupportedFields: [
            "accountIdentity",
            "credentials",
            "tokens",
            "cookies",
            "task",
            "taskID",
            "model",
            "prompt",
            "response",
            "pageText",
            "url",
        ],
        expectedRuntime: .none,
        localSourceClass: .browserCompanionUsage,
        authenticationMethod: .systemBrowserSession,
        usageReadContract: .currentBrowserCompanionUsageRead,
        loginAssistance: .existingSessionOnly
    )!

    private struct ActiveRead {
        let generation: UInt64
        let task: Task<Result<LibTVBrowserObservation, LibTVBrowserReadError>, Never>
    }

    private let readUsage: UsageReader
    private let hasConsent: PreferenceReader
    private let stopReader: Stopper
    private let now: Now

    private var snapshot: AgentUsageSnapshot
    private var lastGood: AgentUsageSnapshot?
    private var lastError: LibTVBrowserReadError?
    private var continuations: [UUID: AsyncStream<AgentUsageSnapshot>.Continuation] = [:]
    private var started = false
    private var activeRead: ActiveRead?
    private var readGeneration: UInt64 = 0
    private var lastReadStartedAt: Date?
    private var automaticRefreshSuspended = false

    init(
        readUsage: @escaping UsageReader,
        hasConsent: @escaping PreferenceReader,
        stopReader: @escaping Stopper = {},
        now: @escaping Now = Date.init
    ) {
        self.readUsage = readUsage
        self.hasConsent = hasConsent
        self.stopReader = stopReader
        self.now = now
        snapshot = Self.unavailableSnapshot(state: .inactive, failure: nil, capturedAt: now())
    }

    static func production(
        integration: LibTVBrowserIntegration,
        hasConsent: @escaping PreferenceReader
    ) -> LibTVUsageConnector {
        let reader = LibTVBrowserReader(integration: integration)
        return LibTVUsageConnector(
            readUsage: { try await reader.read() },
            hasConsent: hasConsent,
            stopReader: { await reader.stop() }
        )
    }

    func permitsRead(for trigger: ProviderEligibilityScanTrigger) async -> Bool {
        _ = trigger
        return await hasConsent()
    }

    func probe() async -> AgentConnectorProbe {
        guard await hasConsent() else {
            return AgentConnectorProbe(state: .authenticationRequired, safeFailure: .authorizationRequired)
        }
        refreshAge()
        return AgentConnectorProbe(
            state: snapshot.hasValidData ? snapshot.state : .inactive,
            safeFailure: snapshot.safeFailure
        )
    }

    func start() async {
        guard !started else { return }
        started = true
        automaticRefreshSuspended = false
        if !snapshot.hasValidData {
            replace(Self.unavailableSnapshot(
                state: .waitingForFirstResponse, failure: nil, capturedAt: now()
            ))
        }
    }

    func refresh() async {
        await refresh(trigger: .manual)
    }

    func refresh(trigger: CodexRefreshTrigger) async {
        switch trigger {
        case .wake:
            refreshAge()
        case .timer:
            // A page that needs the person to act in Safari is not asked
            // again by the timer, and reads stay spaced out.
            guard !automaticRefreshSuspended else { return }
            // At the subscription's reset the page shows the month's whole
            // grant, which tells the plan's size: read then, whatever the spacing.
            let resetPassed = LibTVCreditSettings.shared.resetAt.map { reset in
                now() >= reset && (lastReadStartedAt ?? .distantPast) < reset
            } ?? false
            if !resetPassed, let lastReadStartedAt,
               now().timeIntervalSince(lastReadStartedAt) < Self.minimumTimerReadSpacing - Self.timerGrace {
                refreshAge()
                return
            }
            await requestRead()
        case .providerEvent, .reconnect, .manual:
            automaticRefreshSuspended = false
            await requestRead()
        }
    }

    func perform(_ command: AgentConnectorCommand) async {
        switch command {
        case .connect, .reconnect:
            automaticRefreshSuspended = false
            if !started { await start() }
            await requestRead()
        case .refresh:
            if !started { await start() }
            await requestRead()
        case .disconnect:
            await disconnect()
        }
    }

    func stop() async {
        await disconnect()
    }

    func currentSnapshot() async -> AgentUsageSnapshot {
        refreshAge()
        return snapshot
    }

    func snapshots() async -> AsyncStream<AgentUsageSnapshot> {
        let subscriptionID = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            continuations[subscriptionID] = continuation
            continuation.yield(snapshot)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(subscriptionID) }
            }
        }
    }

    /// The last read's failure, for Settings to say what to do next; nil
    /// after a successful read.
    func lastReadError() -> LibTVBrowserReadError? {
        lastError
    }

    private func requestRead() async {
        guard started, await hasConsent() else { return }
        if let activeRead {
            _ = await activeRead.task.value
            return
        }
        readGeneration &+= 1
        let generation = readGeneration
        let reader = readUsage
        let task = Task<Result<LibTVBrowserObservation, LibTVBrowserReadError>, Never> {
            do {
                return .success(try await reader())
            } catch let error as LibTVBrowserReadError {
                return .failure(error)
            } catch {
                return .failure(.cancelled)
            }
        }
        activeRead = ActiveRead(generation: generation, task: task)
        lastReadStartedAt = now()
        let result = await task.value
        guard activeRead?.generation == generation else { return }
        activeRead = nil
        apply(result)
    }

    private func apply(_ result: Result<LibTVBrowserObservation, LibTVBrowserReadError>) {
        switch result {
        case let .success(observation):
            lastError = nil
            automaticRefreshSuspended = false
            guard let next = Self.makeSnapshot(observation, capturedAt: now()) else {
                apply(.failure(.usageUnavailable))
                return
            }
            lastGood = next
            Self.remember(observation, capturedAt: now())
            replace(next)
        case let .failure(error):
            // Held off by another read of the Safari Bridge: the page itself
            // is fine, so the card keeps what it just read, as current. An older
            // figure is no answer to a refresh, and the card says so.
            if error == .busy, let readAt = lastGood?.lastSuccessfulAt,
               now().timeIntervalSince(readAt) <= Self.freshnessInterval {
                refreshAge()
                return
            }
            lastError = error
            switch error {
            case .permissionRequired, .signInRequired:
                // Nothing changes until the person acts in Safari, so the
                // timer stops asking; a manual refresh starts it again.
                automaticRefreshSuspended = true
                lastGood = nil
                replace(Self.unavailableSnapshot(
                    state: .authenticationRequired,
                    failure: .authorizationRequired,
                    capturedAt: now()
                ))
            case .protocolMismatch:
                automaticRefreshSuspended = true
                lastGood = nil
                replace(Self.unavailableSnapshot(
                    state: .unsupported, failure: .unsupported, capturedAt: now()
                ))
            default:
                let failure = Self.safeFailure(for: error)
                if let lastGood {
                    replace(Self.retainedSnapshot(lastGood, at: now(), failure: failure))
                } else {
                    replace(Self.unavailableSnapshot(
                        state: .failed, failure: failure, capturedAt: now()
                    ))
                }
            }
        }
    }

    private func refreshAge() {
        guard let lastGood else { return }
        let retained = Self.retainedSnapshot(lastGood, at: now(), failure: snapshot.safeFailure)
        if retained.freshness != snapshot.freshness { replace(retained) }
    }

    private func disconnect() async {
        started = false
        automaticRefreshSuspended = false
        lastReadStartedAt = nil
        activeRead?.task.cancel()
        await stopReader()
        if let task = activeRead?.task { _ = await task.value }
        activeRead = nil
        lastGood = nil
        lastError = nil
        replace(Self.unavailableSnapshot(state: .inactive, failure: nil, capturedAt: now()))
    }

    private func replace(_ next: AgentUsageSnapshot) {
        snapshot = next
        for continuation in continuations.values { continuation.yield(next) }
    }

    private func removeContinuation(_ subscriptionID: UUID) {
        continuations[subscriptionID] = nil
    }

    // MARK: - Snapshots

    /// The account's whole balance, the figure LibTV's card shows: a count
    /// (20,000 in full, 20k where space is short), never a percentage.
    static func balance(for observation: LibTVBrowserObservation, observedAt: Date) -> CreditBalance? {
        guard let remaining = exact(observation.totalCredits) else { return nil }
        return try? CreditBalance(
            validatingDecimalRemaining: remaining,
            used: nil,
            total: nil,
            scope: .liblib,
            planTier: .personal,
            nextExpiryAt: observation.subscriptionResetAt.flatMap(ISO8601DateFormatter.libTVObservedAt),
            observedAt: observedAt,
            provenance: .authenticatedAccountWeb(observedAt: observedAt)
        )
    }

    /// Counted in Decimal from the page's own figures.
    private static func exact(_ value: Double) -> Decimal? {
        guard value.isFinite, value >= 0 else { return nil }
        return Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Keeps the plan, the reset and the subscription balance for the bar,
    /// and the spending by project for the full views.
    static func remember(
        _ observation: LibTVBrowserObservation,
        capturedAt: Date,
        settings: LibTVCreditSettings = .shared,
        spending: LibTVSpendingStore = .shared
    ) {
        let observedAt = ISO8601DateFormatter.libTVObservedAt(observation.observedAt) ?? capturedAt
        if let subscription = exact(observation.subscriptionCredits), let total = exact(observation.totalCredits) {
            settings.record(
                plan: observation.planLabel.flatMap(LibTVPlan.init(rawValue:)),
                subscription: subscription,
                total: total,
                resetAt: observation.subscriptionResetAt.flatMap(ISO8601DateFormatter.libTVObservedAt),
                at: observedAt
            )
        }
        if let read = observation.spending { spending.record(read) }
    }

    static func makeSnapshot(
        _ observation: LibTVBrowserObservation,
        capturedAt: Date
    ) -> AgentUsageSnapshot? {
        let observedAt = ISO8601DateFormatter.libTVObservedAt(observation.observedAt) ?? capturedAt
        guard let balance = balance(for: observation, observedAt: observedAt) else { return nil }
        let account = AgentUsageChannel(
            id: .account,
            sourceTier: .authorizedReadOnlyRemote,
            sourceVersion: sourceVersion,
            scopes: [.account],
            provenance: .providerReported,
            freshness: .fresh,
            capturedAt: observedAt,
            coverageNote: nil,
            rateLimitWindows: [],
            accountMetrics: observation.planLabel.map {
                AgentAccountMetrics(
                    planLabel: $0, availableResets: nil, lifetimeTokens: nil, sevenDayTokens: nil
                )
            },
            localActivityMetrics: nil,
            safeFailure: nil,
            availability: .credits(balance)
        )
        return AgentUsageSnapshot(
            id: connectorID,
            providerName: providerName,
            state: .ready,
            capturedAt: capturedAt,
            lastSuccessfulAt: observedAt,
            freshness: .fresh,
            channels: [account],
            capabilities: capabilities,
            safeFailure: nil
        )
    }

    private static func retainedSnapshot(
        _ lastGood: AgentUsageSnapshot,
        at now: Date,
        failure: AgentSafeFailure?
    ) -> AgentUsageSnapshot {
        let age = now.timeIntervalSince(lastGood.lastSuccessfulAt ?? .distantPast)
        let freshness: AgentConnectorFreshness
        let state: AgentConnectorState
        if failure != nil, age <= staleInterval {
            // A failed read may keep the last value, never as current.
            freshness = .cached
            state = .ready
        } else if age <= freshnessInterval {
            freshness = .fresh
            state = .ready
        } else if age <= staleInterval {
            freshness = .cached
            state = .ready
        } else {
            freshness = .stale
            state = .stale
        }
        let channels = lastGood.channels.map {
            AgentUsageChannel(
                id: $0.id,
                sourceTier: $0.sourceTier,
                sourceVersion: $0.sourceVersion,
                scopes: $0.scopes,
                provenance: $0.provenance,
                freshness: freshness,
                capturedAt: $0.capturedAt,
                coverageNote: $0.coverageNote,
                rateLimitWindows: $0.rateLimitWindows,
                accountMetrics: $0.accountMetrics,
                localActivityMetrics: nil,
                safeFailure: failure,
                availability: $0.availability
            )
        }
        return AgentUsageSnapshot(
            id: connectorID,
            providerName: providerName,
            state: state,
            capturedAt: now,
            lastSuccessfulAt: lastGood.lastSuccessfulAt,
            freshness: freshness,
            channels: channels,
            capabilities: capabilities,
            safeFailure: failure,
            selectedWindowID: lastGood.selectedWindowID
        )
    }

    private static func unavailableSnapshot(
        state: AgentConnectorState,
        failure: AgentSafeFailure?,
        capturedAt: Date
    ) -> AgentUsageSnapshot {
        AgentUsageSnapshot(
            id: connectorID,
            providerName: providerName,
            state: state,
            capturedAt: capturedAt,
            lastSuccessfulAt: nil,
            freshness: .unavailable,
            channels: [],
            capabilities: capabilities,
            safeFailure: failure
        )
    }

    private static func safeFailure(for error: LibTVBrowserReadError) -> AgentSafeFailure {
        switch error {
        case .permissionRequired, .signInRequired: .authorizationRequired
        case .timedOut: .timedOut
        case .protocolMismatch: .unsupported
        case .usageUnavailable: .malformedResponse
        case .companionUnavailable, .browserUnavailable, .busy, .tabUnavailable, .cancelled:
            .unavailable
        }
    }
}

private extension ISO8601DateFormatter {
    static func libTVObservedAt(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}
