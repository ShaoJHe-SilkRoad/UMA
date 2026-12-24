import ClaudeBrowserBridgeProtocol
import Foundation

/// What Settings asks of a web-page connector, whatever its page gives.
protocol WebPageConnecting: AgentUsageConnector {
    func lastReadError() async -> GeminiBrowserReadError?
}

/// Usage read from one official web page through the Safari Bridge, in the
/// person's own signed-in Safari: Grok's included usage as a share, Jimeng's
/// credits as a count.
actor WebPageUsageConnector<Observation: WebPageObservation>: WebPageConnecting {
    typealias UsageReader = @Sendable () async throws -> Observation
    typealias PreferenceReader = @Sendable () async -> Bool
    typealias Now = @Sendable () -> Date
    typealias Stopper = @Sendable () async -> Void

    static var connectorID: AgentConnectorID { Observation.agent.connectorID }
    static var providerName: String { Observation.agent.productID.displayName }
    static var sourceVersion: String { "\(Observation.agent.rawValue)-web-1" }
    static var freshnessInterval: TimeInterval { 5 * 60 }
    static var staleInterval: TimeInterval { 30 * 60 }
    /// Timer reads follow AUV's own automatic refresh; this only keeps them
    /// from opening Safari tabs more often than every five minutes.
    static var minimumTimerReadSpacing: TimeInterval { 5 * 60 }
    /// A timer tick that comes a moment early still reads, so the card is
    /// not left showing a cached value for a second five minutes.
    static var timerGrace: TimeInterval { 30 }

    static var capabilities: Set<AgentConnectorCapability> {
        let common: Set<AgentConnectorCapability> = [
            .connect, .reconnect, .refresh, .disconnect, .sanitizedLastValidRestore, .automaticRefresh,
        ]
        return Observation.countsCredits ? common : common.union([.rateLimits])
    }

    nonisolated let id = connectorID
    nonisolated let descriptor = AgentConnectorDescriptor(
        id: connectorID,
        providerName: providerName,
        officialSource: "\(Observation.agent.site) · Safari Bridge",
        sourceTier: .authorizedReadOnlyRemote,
        sourceVersion: sourceVersion,
        supportedScopes: [.account],
        capabilities: capabilities,
        configurationRequirements: [.userAuthorization],
        privacyAllowlist: Observation.fields.union(["planLabel", "observedAt", "sourceVersion", "freshness"]),
        supportsRestore: false,
        supportsUninstall: false,
        unsupportedFields: [
            "accountIdentity",
            "credentials",
            "tokens",
            "cookies",
            "conversation",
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
        let task: Task<Result<Observation, GeminiBrowserReadError>, Never>
    }

    private let readUsage: UsageReader
    private let hasConsent: PreferenceReader
    private let stopReader: Stopper
    private let now: Now

    private var snapshot: AgentUsageSnapshot
    private var lastGood: AgentUsageSnapshot?
    private var lastError: GeminiBrowserReadError?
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
        integration: WebPageIntegration<Observation>,
        hasConsent: @escaping PreferenceReader
    ) -> WebPageUsageConnector {
        let reader = WebPageReader(integration: integration)
        return WebPageUsageConnector(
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
            if let lastReadStartedAt,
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
    func lastReadError() -> GeminiBrowserReadError? {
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
        let task = Task<Result<Observation, GeminiBrowserReadError>, Never> {
            do {
                return .success(try await reader())
            } catch let error as GeminiBrowserReadError {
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

    private func apply(_ result: Result<Observation, GeminiBrowserReadError>) {
        switch result {
        case let .success(observation):
            lastError = nil
            automaticRefreshSuspended = false
            guard let next = Self.makeSnapshot(observation, capturedAt: now()) else {
                apply(.failure(.usageUnavailable))
                return
            }
            lastGood = next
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

    static func makeSnapshot(
        _ observation: Observation,
        capturedAt: Date
    ) -> AgentUsageSnapshot? {
        let observedAt = WebPageTime.date(observation.observedAt) ?? capturedAt
        var windows: [AgentRateLimitWindow] = []
        var availability: AgentAvailabilityValue?
        switch observation.reading(observedAt: observedAt) {
        case let .windows(read): windows = read
        case let .credits(balance): availability = .credits(balance)
        case nil: return nil
        }
        let account = AgentUsageChannel(
            id: .account,
            sourceTier: .authorizedReadOnlyRemote,
            sourceVersion: sourceVersion,
            scopes: [.account],
            provenance: .providerReported,
            freshness: .fresh,
            capturedAt: observedAt,
            coverageNote: nil,
            rateLimitWindows: windows,
            accountMetrics: observation.planLabel.map {
                AgentAccountMetrics(
                    planLabel: $0, availableResets: nil, lifetimeTokens: nil, sevenDayTokens: nil
                )
            },
            localActivityMetrics: nil,
            safeFailure: nil,
            availability: availability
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

    private static func safeFailure(for error: GeminiBrowserReadError) -> AgentSafeFailure {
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
