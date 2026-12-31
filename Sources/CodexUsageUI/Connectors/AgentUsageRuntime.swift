import AppKit
import ClaudeStatusLineCore
import ClaudeBrowserBridgeProtocol
import Foundation

enum UsageMonitorRuntimeError: Error, Equatable {
    case invalidM2WDBGStoreConfiguration
    case invalidM2WDBGR1StoreConfiguration
}

struct UsageMonitorStoreConfiguration: Equatable {
    let workBuddyStoreURL: URL?
    let snapshotStoreURL: URL?
}

/// Composition root for the built-in providers. Adding a future connector
/// changes this registration list, not the shared store, UI, or Codex files.
enum AgentUsageRuntime {
    static func makeCodexRegistry(
        snapshotStore: AgentConnectorSnapshotStore? = AgentConnectorSnapshotStore(),
        client: any CodexUsageClient = CodexAppServerClient(),
        localActivityReader: any CodexLocalActivityReading = CodexLocalActivityReader(),
        threadOSAttributionSource: any ThreadOSHistoricalAttributionReading = UnavailableThreadOSHistoricalAttributionSource(),
        additionalConnectors: [any AgentUsageConnector] = []
    ) -> AgentConnectorRegistry {
        let connector = CodexUsageConnector(
            client: client,
            localActivityReader: localActivityReader,
            threadOSAttributionSource: threadOSAttributionSource
        )
        // The composition is static and internally controlled, so duplicate
        // registration here is a programmer error rather than runtime input.
        return try! AgentConnectorRegistry(
            connectors: [connector] + additionalConnectors,
            snapshotStore: snapshotStore
        )
    }
}

@MainActor
public struct UsageMonitorRuntime {
    static let productionConnectorIDs: Set<AgentConnectorID> = [
        CodexUsageConnector.connectorID,
        ClaudeCodeUsageConnector.connectorID,
        GoogleAntigravityUsageConnector.connectorID,
        GeminiUsageConnector.connectorID,
        WorkBuddyUsageConnector.connectorID,
        LibTVUsageConnector.connectorID,
        WebPageAgent.grok.connectorID,
        WebPageAgent.jimeng.connectorID,
    ]

    public let preferences: ApplicationPreferences
    public let dataPaths: ApplicationDataPaths
    public let store: UsageStore
    public let claudeSettings: ClaudeBrowserSettingsModel
    /// Nil only for runtimes built without the Gemini connector.
    public let geminiSettings: GeminiSettingsModel?
    /// Nil only for runtimes built without the Antigravity connector.
    public let antigravitySettings: AntigravitySettingsModel?
    private let startupTask: Task<Void, Never>?
    private let threadOSAttributionPreferenceObservation: ApplicationPreferences.Observation?
    private let claudeAutomaticSyncObservation: ApplicationPreferences.Observation?

    init(
        preferences: ApplicationPreferences,
        store: UsageStore,
        claudeSettings: ClaudeBrowserSettingsModel,
        startupTask: Task<Void, Never>? = nil,
        threadOSAttributionPreferenceObservation: ApplicationPreferences.Observation? = nil,
        claudeAutomaticSyncObservation: ApplicationPreferences.Observation? = nil,
        geminiSettings: GeminiSettingsModel? = nil,
        antigravitySettings: AntigravitySettingsModel? = nil,
        dataPaths: ApplicationDataPaths = .current()
    ) {
        self.preferences = preferences
        self.dataPaths = dataPaths
        self.store = store
        self.claudeSettings = claudeSettings
        self.geminiSettings = geminiSettings
        self.antigravitySettings = antigravitySettings
        self.startupTask = startupTask
        self.threadOSAttributionPreferenceObservation = threadOSAttributionPreferenceObservation
        self.claudeAutomaticSyncObservation = claudeAutomaticSyncObservation
    }

    /// Ties the choice of browser to what follows it: the connection every web
    /// agent reads through, and Claude's own state. Only the running app calls
    /// this; it is also what puts AUV's part for Chrome in place.
    public func startUsageBrowser() {
        let model = UsageBrowserModel.shared
        let claudeSettings = claudeSettings
        let chromeState: @MainActor () -> (running: Bool, setUp: Bool) = {
            model.refresh()
            return (model.chrome.chromeRunning, model.chrome.canRead)
        }
        model.sites = { [weak store] in
            UsageBrowserModel.sites(claude: claudeSettings, agentSettings: store?.agentSettings)
        }
        // Claude's page also starts AUV looking for the sign-in by itself.
        model.openSite = { site in
            if site.agent == .claude {
                claudeSettings.signInToClaudeInSafari()
            } else {
                model.browser.open(site.page)
            }
        }
        model.browserChanged = { browser in
            claudeSettings.use(browser, chromeState: chromeState)
            await SafariBridgeSharedClient.current?.use(browser)
        }
        claudeSettings.use(model.browser, startsWith: true, chromeState: chromeState)
        model.follow(claudeSettings)
        model.start(.live())
    }

    /// The Accuracy Sync interval automatic refresh asks of Claude, or `nil`
    /// while automatic refresh is off.
    static func claudeAutomaticSyncInterval(
        preferences: ApplicationPreferences
    ) -> TimeInterval? {
        guard preferences.value(
            for: UMAApplicationPreferenceKeys.automaticBackgroundRefresh
        ) else { return nil }
        let interval = UMABackgroundRefreshInterval(
            rawValue: preferences.value(
                for: UMAApplicationPreferenceKeys.backgroundRefreshInterval
            )
        ) ?? .fiveMinutes
        return interval.seconds
    }

    /// Someone who had turned on Claude's own "every 10 minutes" keeps a
    /// repeating sync: that choice now lives in automatic refresh.
    static func migrateLegacyClaudePeriodicSync(
        consent: ClaudeBrowserConsentStore,
        preferences: ApplicationPreferences
    ) {
        guard consent.legacyPeriodicAccuracySyncEnabled else { return }
        preferences.set(true, for: UMAApplicationPreferenceKeys.automaticBackgroundRefresh)
        consent.clearLegacyPeriodicAccuracySync()
    }

    static let workBuddyWebConsentKey = "uma.workbuddy.webRead.consentMigrated"

    /// WorkBuddy was monitored by default before its credits came from a web
    /// page in Safari. A switch left on from then is not consent to that
    /// read, so it is turned off once; the person turns it on in Settings.
    static func migrateWorkBuddyWebConsent(defaults: UserDefaults, agentSettings: AgentSettingsCoordinator) {
        guard !defaults.bool(forKey: workBuddyWebConsentKey) else { return }
        if agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.workBuddyProviderID) {
            agentSettings.setMonitoringEnabled(false, for: AgentPreferenceRecord.workBuddyProviderID)
        }
        defaults.set(true, forKey: workBuddyWebConsentKey)
    }

    /// Drain application-owned startup before stopping connectors. A late
    /// admission scan must never restart monitoring after termination.
    public func shutdown() async {
        startupTask?.cancel()
        await startupTask?.value
        await store.stopAllConnectors()
    }

    public static func live(
        workBuddyStoreURL: URL? = nil,
        snapshotStoreURL: URL? = nil,
        startProviders: Bool = true,
        preferenceDefaults: UserDefaults = .standard,
        dataPaths: ApplicationDataPaths = .current()
    ) -> UsageMonitorRuntime {
        _ = workBuddyStoreURL
        let dataPaths = dataPaths.overridingSnapshotURL(snapshotStoreURL)
        let preferences = ApplicationPreferences(userDefaults: preferenceDefaults)
        let snapshotStore = AgentConnectorSnapshotStore(
            url: dataPaths.snapshotURL
        )
        let claudeConsent = ClaudeBrowserConsentStore(defaults: preferenceDefaults)
        let claudeCache = ClaudeBrowserSanitizedCacheStore(url: dataPaths.browserCacheURL)
        let claudeIntegration: ClaudeBrowserProductionIntegration = startProviders
            ? .make() : .unavailable()
        let claudeSurfaceDetector = ClaudeLocalSurfaceDetector()
        // A diagnostic/fixture runtime must not inspect installed provider
        // surfaces or establish an immutable-Host connection.
        let statusLineSurfaceInstalled = startProviders
            && claudeSurfaceDetector.statusLineCapableSurfaceInstalled
        let desktopInstalled = startProviders && claudeSurfaceDetector.claudeDesktopInstalled
        let claudePaths = dataPaths.statusLinePaths
        let relayURL = dataPaths.supportsProviderConfiguration && statusLineSurfaceInstalled
            ? BundledClaudeRelay.executableURL() : nil
        let claudeConfiguration = relayURL.map { relay in
            ClaudeStatusLineConfigurationManager(
                paths: claudePaths,
                relayCommand: BundledClaudeRelay.command(executableURL: relay, paths: claudePaths)
            )
        }
        let claudeLocalActivityReader: (any ClaudeLocalActivityReading)? =
            statusLineSurfaceInstalled ? ClaudeLocalActivityReader() : nil
        let claudeDesktopPlanUsageReader: (any ClaudeDesktopPlanUsageReading)? =
            desktopInstalled ? ClaudeDesktopPlanUsageReader() : nil
        let claudeConnector = ClaudeCodeUsageConnector.production(
            integration: claudeIntegration,
            hasConsent: { @MainActor in claudeConsent.consentGranted },
            clearConsent: { @MainActor in
                claudeConsent.consentGranted = false
            },
            readCache: { await claudeCache.load() },
            writeCache: { data in try? await claudeCache.save(data) },
            clearCache: { try? await claudeCache.clear() },
            statusStateURL: claudePaths.stateURL,
            localActivityReader: claudeLocalActivityReader,
            desktopPlanUsageReader: claudeDesktopPlanUsageReader,
            desktopActivityContract: desktopInstalled
                ? .estimateOnlyNoActivitySignal
                : .notApplicable,
            anchorStore: ClaudeSmartAnchorStore(
                url: dataPaths.smartAnchorsURL,
                allowsOwnedDirectoryPermissionMigration: true
            )
        )
        let agentSettings = AgentSettingsCoordinator(
            store: AgentPreferenceStore(preferences: preferences)
        )
        Self.migrateWorkBuddyWebConsent(defaults: preferenceDefaults, agentSettings: agentSettings)
        // Gemini reads share the Claude integration's Safari Bridge client.
        // Its monitoring switch is the consent: it starts off, and nothing is
        // read until the person turns it on.
        let geminiConnector = GeminiUsageConnector.production(
            integration: startProviders ? .shared() : .unavailable(),
            hasConsent: { @MainActor in
                agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.geminiProviderID)
            }
        )
        // WorkBuddy's credits page is read the same way, with the same consent.
        let workBuddyConnector = WorkBuddyUsageConnector.production(
            integration: startProviders ? .shared() : .unavailable(),
            hasConsent: { @MainActor in
                agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.workBuddyProviderID)
            }
        )
        // LibTV's credits are on LiblibAI's credit-details page, read the same way.
        let libTVConnector = LibTVUsageConnector.production(
            integration: startProviders ? .shared() : .unavailable(),
            hasConsent: { @MainActor in
                agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.libTVProviderID)
            }
        )
        // Grok's usage and Jimeng's credits are each one page, read the same way.
        let grokConnector = WebPageUsageConnector<GrokBrowserObservation>.production(
            integration: startProviders ? .shared() : .unavailable(),
            hasConsent: { @MainActor in agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.grokProviderID) }
        )
        let jimengConnector = WebPageUsageConnector<JimengBrowserObservation>.production(
            integration: startProviders ? .shared() : .unavailable(),
            hasConsent: { @MainActor in agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.jimengProviderID) }
        )
        // Antigravity is read from its official CLI (`agy /usage`), which
        // runs no model and submits no work. Scan Agents admits it once a
        // Google-signed `agy` is found, like any other local agent.
        let antigravityRefresh = AntigravityAutoRefreshPreference(preferences: preferences)
        let antigravityConnector = GoogleAntigravityUsageConnector(
            client: AntigravityReadOnlyCLIClient(),
            autoRefreshEnabled: { @MainActor in antigravityRefresh.isEnabled }
        )
        let threadOSAttributionSource = ReloadableThreadOSHistoricalAttributionSource(
            ThreadOSHistoricalAttributionPreferences.source(from: preferences)
        )
        let threadOSAttributionPreferenceObservation = preferences.observe { change in
            guard change.key == ThreadOSHistoricalAttributionPreferences.binding.name else { return }
            threadOSAttributionSource.replace(with: ThreadOSHistoricalAttributionPreferences.source(from: preferences))
        }
        let registry = AgentUsageRuntime.makeCodexRegistry(
            snapshotStore: snapshotStore,
            localActivityReader: CodexLocalActivityReader(ledgerURL: dataPaths.codexLedgerURL),
            threadOSAttributionSource: threadOSAttributionSource,
            additionalConnectors: [
                claudeConnector, antigravityConnector, geminiConnector, workBuddyConnector, libTVConnector,
                grokConnector, jimengConnector,
            ]
        )
        let claudeSettings = ClaudeBrowserSettingsModel(
            connector: claudeConnector,
            consentStore: claudeConsent,
            // Claude Desktop's hosted agent uses an isolated per-session
            // configuration root. Only a detected terminal/IDE surface may be
            // configured through the supported user-level statusLine scope.
            configurationManager: claudeConfiguration,
            statusLineConfigurationIssue: statusLineSurfaceInstalled && claudeConfiguration == nil
                ? (dataPaths.supportsProviderConfiguration ? .requiresInstalledApp : .developmentIsolation)
                : nil,
            permitsDesktopLocalSmart: desktopInstalled,
            refreshAdmissions: { @MainActor in
                let descriptors = await registry.orderedDescriptors()
                let excluded = agentSettings.disabledConnectorIDs(
                    from: descriptors.map(\.id)
                )
                _ = await registry.scanSurfaceAdmissions(
                    trigger: .manualRefresh,
                    excludedProviderIDs: excluded
                )
            }
        )
        let geminiSettings = GeminiSettingsModel(
            connector: geminiConnector,
            agentSettings: agentSettings,
            refreshAdmissions: { @MainActor in
                let descriptors = await registry.orderedDescriptors()
                let excluded = agentSettings.disabledConnectorIDs(
                    from: descriptors.map(\.id)
                )
                _ = await registry.scanSurfaceAdmissions(
                    trigger: .manualRefresh,
                    excludedProviderIDs: excluded
                )
            }
        )
        // Settings reaches this one through `WorkBuddyWebSettingsModel.current`.
        let workBuddySettings = WorkBuddyWebSettingsModel(
            connector: workBuddyConnector,
            agentSettings: agentSettings,
            refreshAdmissions: { @MainActor in
                let descriptors = await registry.orderedDescriptors()
                let excluded = agentSettings.disabledConnectorIDs(
                    from: descriptors.map(\.id)
                )
                _ = await registry.scanSurfaceAdmissions(
                    trigger: .manualRefresh,
                    excludedProviderIDs: excluded
                )
            }
        )
        _ = workBuddySettings // kept alive by WorkBuddyWebSettingsModel.current
        let libTVSettings = LibTVWebSettingsModel(
            connector: libTVConnector,
            agentSettings: agentSettings,
            refreshAdmissions: { @MainActor in
                let descriptors = await registry.orderedDescriptors()
                let excluded = agentSettings.disabledConnectorIDs(
                    from: descriptors.map(\.id)
                )
                _ = await registry.scanSurfaceAdmissions(
                    trigger: .manualRefresh,
                    excludedProviderIDs: excluded
                )
            }
        )
        _ = libTVSettings // kept alive by LibTVWebSettingsModel.current
        // Kept alive by `WebPageSettingsModel.current`.
        for (agent, connector) in [
            (WebPageAgent.grok, grokConnector as any WebPageConnecting), (.jimeng, jimengConnector),
        ] {
            _ = WebPageSettingsModel(
                agent: agent,
                connector: connector,
                agentSettings: agentSettings,
                refreshAdmissions: { @MainActor in
                    let descriptors = await registry.orderedDescriptors()
                    _ = await registry.scanSurfaceAdmissions(
                        trigger: .manualRefresh,
                        excludedProviderIDs: agentSettings.disabledConnectorIDs(from: descriptors.map(\.id))
                    )
                }
            )
        }
        let refreshAntigravityAdmissions:
            @MainActor @Sendable (ProviderEligibilityScanTrigger) async -> AntigravitySettingsObservation = {
                trigger in
                let descriptors = await registry.orderedDescriptors()
                let excluded = agentSettings.disabledConnectorIDs(
                    from: descriptors.map(\.id)
                )
                _ = await registry.scanSurfaceAdmissions(
                    trigger: trigger,
                    excludedProviderIDs: excluded
                )
                return Self.antigravityObservation(
                    await antigravityConnector.currentSnapshot()
                )
            }
        let antigravitySettings = AntigravitySettingsModel(
            initialState: .checking,
            autoRefreshEnabled: antigravityRefresh.isEnabled,
            checkAgain: { await refreshAntigravityAdmissions(.checkAgain) },
            syncNow: { await refreshAntigravityAdmissions(.syncNow) },
            disable: {
                antigravityRefresh.isEnabled = false
                await antigravityConnector.setAutomaticRefreshEnabled(false)
                try? await registry.perform(
                    .disconnect,
                    for: GoogleAntigravityUsageConnector.connectorID
                )
                agentSettings.setMonitoringEnabled(
                    false,
                    for: GoogleAntigravityUsageConnector.connectorID
                )
            },
            setAutoRefresh: { enabled in
                antigravityRefresh.isEnabled = enabled
                await antigravityConnector.setAutomaticRefreshEnabled(enabled)
            },
            openOfficialSetup: {
                if let url = URL(string: "https://antigravity.google/docs/cli/install") {
                    NSWorkspace.shared.open(url)
                }
                return await refreshAntigravityAdmissions(.checkAgain)
            },
            openProvider: {
                if let url = URL(string: "https://antigravity.google/docs/cli/install") {
                    NSWorkspace.shared.open(url)
                }
                return AntigravitySettingsObservation(state: .loginRequired)
            }
        )
        if startProviders {
            antigravitySettings.observe(
                from: antigravityConnector,
                map: Self.antigravityObservation
            )
        }
        // Claude's Accuracy Sync repeats with the app's automatic refresh,
        // at its interval, and never while it is off.
        var claudeAutomaticSyncObservation: ApplicationPreferences.Observation?
        if startProviders {
            migrateLegacyClaudePeriodicSync(consent: claudeConsent, preferences: preferences)
            claudeSettings.setAutomaticAccuracySync(
                every: claudeAutomaticSyncInterval(preferences: preferences)
            )
            claudeAutomaticSyncObservation = preferences.observe { [weak claudeSettings] change in
                guard change.key == UMAApplicationPreferenceKeys.automaticBackgroundRefresh.name
                        || change.key == UMAApplicationPreferenceKeys.backgroundRefreshInterval.name
                else { return }
                claudeSettings?.setAutomaticAccuracySync(
                    every: claudeAutomaticSyncInterval(preferences: preferences)
                )
            }
        }
        let usageStore = UsageStore(
            autoRefresh: startProviders,
            registry: startProviders ? registry : nil,
            primaryConnectorID: CodexUsageConnector.connectorID,
            consentDefaults: preferenceDefaults,
            preferences: preferences,
            agentSettings: agentSettings
        )
        let startupTask: Task<Void, Never>?
        if startProviders {
            startupTask = Task { @MainActor in
                await AUVConsent.app.wait()
                guard !Task.isCancelled else { return }
                let shouldStartClaude = claudeConsent.consentGranted
                // Local Smart Mode owns one local file monitor and no recurring
                // browser scheduler. Start it before passive admission so the next
                // official Claude Code status-line write is observed immediately.
                if shouldStartClaude {
                    await claudeConnector.start()
                }
                guard !Task.isCancelled else { return }
                await registry.startPassiveConnectors()
                guard !Task.isCancelled else { return }
                let descriptors = await registry.orderedDescriptors()
                guard !Task.isCancelled else { return }
                var excluded = agentSettings.disabledConnectorIDs(
                    from: descriptors.map(\.id)
                )
                if !usageStore.monitorConsentGranted {
                    excluded.insert(CodexUsageConnector.connectorID)
                }
                if !shouldStartClaude {
                    excluded.insert(ClaudeCodeUsageConnector.connectorID)
                }
                _ = await registry.scanSurfaceAdmissions(
                    trigger: .applicationLaunch,
                    excludedProviderIDs: excluded
                )
            }
        } else {
            startupTask = nil
        }
        return UsageMonitorRuntime(
            preferences: preferences,
            store: usageStore,
            claudeSettings: claudeSettings,
            startupTask: startupTask,
            threadOSAttributionPreferenceObservation: threadOSAttributionPreferenceObservation,
            claudeAutomaticSyncObservation: claudeAutomaticSyncObservation,
            geminiSettings: geminiSettings,
            antigravitySettings: antigravitySettings,
            dataPaths: dataPaths
        )
    }

    nonisolated static func antigravityObservation(
        _ snapshot: AgentUsageSnapshot
    ) -> AntigravitySettingsObservation {
        let observedAt = snapshot.lastSuccessfulAt ?? snapshot.capturedAt
        let state: AntigravitySettingsPresentationState = switch (
            snapshot.state,
            snapshot.freshness,
            snapshot.safeFailure
        ) {
        case (.inactive, _, _): .disabled
        case (.authenticationRequired, _, _): .loginRequired
        case (.waitingForFirstResponse, _, _): .refreshing(nil)
        case (.ready, .fresh, _): .fresh(observedAt)
        case (.ready, .cached, _): .cached(observedAt)
        case (.stale, _, _), (.ready, .stale, _): .stale(observedAt)
        case (.unsupported, _, .unavailable): .notInstalled
        case (.unsupported, _, _), (.failed, _, _): .failed
        default: .failed
        }
        let safeError: AntigravitySettingsSafeError? = switch (
            snapshot.state,
            snapshot.safeFailure
        ) {
        case (.unsupported, .unavailable): .executableMissing
        case (_, .authorizationRequired): .authenticationRequired
        case (_, .timedOut): .timedOut
        case (_, .unsupported): .unsupportedVersion
        case (_, .malformedResponse): .unsupportedSchema
        case (_, .unavailable), (_, .processExited), (_, .unknown): .unavailable
        case (_, nil): nil
        }
        return AntigravitySettingsObservation(
            state: state,
            safeError: safeError
        )
    }

    /// Production uses the ordinary stores. A task-owned M2WDBG bundle must
    /// provide both valid isolated stores or startup fails before either
    /// ordinary user store is constructed. The R1 review lane keeps the
    /// production bundle identity and ordinary Codex snapshot environment,
    /// while allowing only WorkBuddy's manual record to use a task-owned path.
    public static func live(
        bundleIdentifier: String?,
        environment: [String: String],
        startProviders: Bool = true,
        preferenceDefaults: UserDefaults = .standard
    ) throws -> UsageMonitorRuntime {
        let configuration = try storeConfiguration(
            bundleIdentifier: bundleIdentifier,
            environment: environment,
            m2wdbgAllowedRoot: URL(
                fileURLWithPath: "/private/tmp/uma-m2wdbg-runtime",
                isDirectory: true
            ),
            r1AllowedRoot: URL(
                fileURLWithPath: "/private/tmp/uma-m2wdbg-r1-runtime",
                isDirectory: true
            )
        )
        return live(
            workBuddyStoreURL: configuration.workBuddyStoreURL,
            snapshotStoreURL: configuration.snapshotStoreURL,
            startProviders: startProviders,
            preferenceDefaults: preferenceDefaults,
            dataPaths: .current(bundleIdentifier: bundleIdentifier)
        )
    }

    nonisolated static func storeConfiguration(
        bundleIdentifier: String?,
        environment: [String: String],
        m2wdbgAllowedRoot: URL,
        r1AllowedRoot: URL
    ) throws -> UsageMonitorStoreConfiguration {
        if environment.keys.contains("UMA_M2WDBG_R1_MANUAL_STORE") {
            guard bundleIdentifier == "com.silkrd.uma",
                  let workBuddyStoreURL = r1ManualStoreURL(
                bundleIdentifier: bundleIdentifier,
                environment: environment,
                allowedRoot: r1AllowedRoot
            ) else {
                throw UsageMonitorRuntimeError.invalidM2WDBGR1StoreConfiguration
            }
            return UsageMonitorStoreConfiguration(
                workBuddyStoreURL: workBuddyStoreURL,
                snapshotStoreURL: nil
            )
        }

        guard bundleIdentifier?.hasPrefix(
            "com.silkrd.uma.m2wdbg."
        ) == true
        else {
            return UsageMonitorStoreConfiguration(
                workBuddyStoreURL: nil,
                snapshotStoreURL: nil
            )
        }
        guard let workBuddyStoreURL = m2wdbgStoreURL(
            bundleIdentifier: bundleIdentifier,
            environment: environment,
            variable: "UMA_M2WDBG_MANUAL_STORE",
            allowedRoot: m2wdbgAllowedRoot
        ),
              let snapshotStoreURL = m2wdbgStoreURL(
                bundleIdentifier: bundleIdentifier,
                environment: environment,
                variable: "UMA_M2WDBG_SNAPSHOT_STORE",
                allowedRoot: m2wdbgAllowedRoot
              )
        else {
            throw UsageMonitorRuntimeError.invalidM2WDBGStoreConfiguration
        }
        return UsageMonitorStoreConfiguration(
            workBuddyStoreURL: workBuddyStoreURL,
            snapshotStoreURL: snapshotStoreURL
        )
    }

    static func live(
        bundleIdentifier: String?,
        environment: [String: String],
        allowedRoot: URL,
        startProviders: Bool = true,
        preferenceDefaults: UserDefaults = .standard
    ) throws -> UsageMonitorRuntime {
        let configuration = try storeConfiguration(
            bundleIdentifier: bundleIdentifier,
            environment: environment,
            m2wdbgAllowedRoot: allowedRoot,
            r1AllowedRoot: allowedRoot
        )
        return live(
            workBuddyStoreURL: configuration.workBuddyStoreURL,
            snapshotStoreURL: configuration.snapshotStoreURL,
            startProviders: startProviders,
            preferenceDefaults: preferenceDefaults,
            dataPaths: .current(
                bundleIdentifier: bundleIdentifier,
                applicationSupportDirectory: allowedRoot.appendingPathComponent("Library/Application Support", isDirectory: true),
                homeDirectory: allowedRoot
            )
        )
    }

    /// A packaged debug candidate may opt into isolated synthetic stores.
    /// Paths outside the task-owned root are deliberately ignored.
    nonisolated public static func m2wdbgStoreURL(
        bundleIdentifier: String?,
        environment: [String: String],
        variable: String = "UMA_M2WDBG_MANUAL_STORE"
    ) -> URL? {
        m2wdbgStoreURL(
            bundleIdentifier: bundleIdentifier,
            environment: environment,
            variable: variable,
            allowedRoot: URL(
                fileURLWithPath: "/private/tmp/uma-m2wdbg-runtime",
                isDirectory: true
            )
        )
    }

    nonisolated static func m2wdbgStoreURL(
        bundleIdentifier: String?,
        environment: [String: String],
        variable: String,
        allowedRoot: URL
    ) -> URL? {
        guard bundleIdentifier?.hasPrefix(
            "com.silkrd.uma.m2wdbg."
        ) == true,
              let rawPath = environment[variable],
              rawPath.hasPrefix("/")
        else {
            return nil
        }
        return validatedJSONStoreURL(rawPath: rawPath, allowedRoot: allowedRoot)
    }

    nonisolated public static func r1ManualStoreURL(
        bundleIdentifier: String?,
        environment: [String: String]
    ) -> URL? {
        r1ManualStoreURL(
            bundleIdentifier: bundleIdentifier,
            environment: environment,
            allowedRoot: URL(
                fileURLWithPath: "/private/tmp/uma-m2wdbg-r1-runtime",
                isDirectory: true
            )
        )
    }

    nonisolated static func r1ManualStoreURL(
        bundleIdentifier: String?,
        environment: [String: String],
        allowedRoot: URL
    ) -> URL? {
        guard bundleIdentifier == "com.silkrd.uma",
              let rawPath = environment["UMA_M2WDBG_R1_MANUAL_STORE"],
              rawPath.hasPrefix("/")
        else {
            return nil
        }
        return validatedJSONStoreURL(rawPath: rawPath, allowedRoot: allowedRoot)
    }

    nonisolated private static func validatedJSONStoreURL(
        rawPath: String,
        allowedRoot: URL
    ) -> URL? {
        let fileManager = FileManager.default
        let lexicalRoot = allowedRoot.standardizedFileURL
        var rootIsDirectory: ObjCBool = false
        guard fileManager.fileExists(
            atPath: lexicalRoot.path,
            isDirectory: &rootIsDirectory
        ),
              rootIsDirectory.boolValue,
              (try? fileManager.destinationOfSymbolicLink(
                atPath: lexicalRoot.path
              )) == nil
        else {
            return nil
        }

        let lexicalURL = URL(fileURLWithPath: rawPath).standardizedFileURL
        let url = lexicalURL.deletingLastPathComponent()
            .resolvingSymlinksInPath()
            .appendingPathComponent(lexicalURL.lastPathComponent)
        let resolvedRoot = lexicalRoot.resolvingSymlinksInPath()
        let allowedPrefix = resolvedRoot.path.hasSuffix("/")
            ? resolvedRoot.path
            : resolvedRoot.path + "/"
        guard url.path.hasPrefix(allowedPrefix),
              url.pathExtension == "json",
              (try? fileManager.destinationOfSymbolicLink(
                atPath: url.path
              )) == nil
        else {
            return nil
        }
        return url
    }
}

@MainActor
private final class AntigravityAutoRefreshPreference {
    private let preferences: ApplicationPreferences

    init(preferences: ApplicationPreferences = .production) {
        self.preferences = preferences
    }

    var isEnabled: Bool {
        get { preferences.value(for: UMAApplicationPreferenceKeys.antigravityAutoRefresh) }
        set { preferences.set(newValue, for: UMAApplicationPreferenceKeys.antigravityAutoRefresh) }
    }
}
