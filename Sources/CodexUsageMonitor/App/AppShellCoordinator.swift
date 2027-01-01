import AppKit
import CodexUsageUI
import Combine

enum AppShellDiagnosticStage: String, Codable, Sendable {
    case shellCreated
    case statusItemExists
    case statusItemEnabled
    case statusItemButtonExists
    case mouseDownReceived
    case mouseUpReceived
    case targetPresent
    case actionPresent
    case actionInvoked
    case mainActorEntered
    case toggleRequested
    case panelControllerExists
    case panelWindowExists
    case panelWindowOrderedFront
    case panelWindowKeyState
    case panelVisible
    case hitTestingEnabled
    case panelClosed
    case staleGenerationRejected
    case shellTornDown
    case runtimeAttached
    case runtimeAttachmentFailed
    case mainWindowGeometryObserved
}

struct AppShellDiagnosticReceipt: Codable, Sendable {
    let stage: AppShellDiagnosticStage
    let reached: Bool
    let lifecycleGeneration: String
    let statusItemCount: Int
    let panelWindowCount: Int
    let eventMonitorCount: Int
    let mainThreadStallMilliseconds: Int
    let activeModalWindow: Bool
    let activeSheetWindow: Bool
    let eventMonitorOwners: [String]
    let applicationIsHidden: Bool
    let frontmostApplicationBundleIdentifier: String?
    let panelLevel: Int?
    let panelAlpha: Double?
    let panelFrame: String?
    let panelIgnoresMouseEvents: Bool?
    /// Bounded native-window facts for installed-runtime geometry evidence.
    /// They contain no screen image, content, provider, or task data.
    let mainWindowFrame: String?
    let mainWindowContentRect: String?
    let mainWindowBackingScale: Double?
    let mainWindowIsZoomed: Bool?
    let mainWindowIsFullScreen: Bool?
    let detail: String?
    let timestamp: Date
}

struct AppShellMachineDiagnosticResult: Codable, Sendable {
    let requestedToggleCount: Int
    let completedToggleCount: Int
    let statusItemCount: Int
    let panelWindowCount: Int
    let eventMonitorCount: Int
    let applicationIsHidden: Bool
    let finalPanelVisible: Bool
    let providerStartupEnabled: Bool
    let passed: Bool
    let firstFailure: String?
}

struct NativeShellLifecycleDiagnosticResult: Codable, Sendable {
    let activationPolicyRegular: Bool
    let mainWindowSingleton: Bool
    let settingsWindowSingleton: Bool
    let mainWindowReopened: Bool
    let mainWindowStatePreserved: Bool
    let settingsNavigationPreserved: Bool
    let settingsContentReadyOnFirstShow: Bool
    let windowClosePreservedShell: Bool
    let statusItemSurvivedWindowClose: Bool
    let assistantSurvivedWindowClose: Bool
    let sharedRuntimeStore: Bool
    let nativeCommandRoutesPresent: Bool
    let threadOSRuntimeActivityCount: Int
    let requestedMainWindowCycles: Int
    let completedMainWindowCycles: Int
    let requestedSettingsWindowCycles: Int
    let completedSettingsWindowCycles: Int
    let requestedAgentSwitches: Int
    let completedAgentSwitches: Int
    let passed: Bool
}

struct UMA014M1MachineDiagnosticResult: Codable, Sendable {
    let nativeShell: NativeShellLifecycleDiagnosticResult
    let quickPanel: AppShellMachineDiagnosticResult
    let runtimeAttached: Bool
    let passed: Bool
    let firstFailure: String?
}

/// Content-free shell receipts make one physical menu-bar click diagnosable
/// without coupling the shell to any provider or browser subsystem.
final class AppShellDiagnosticRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.silkrd.uma.shell-diagnostics")
    private let destination: URL?
    private var boundedReceipts: [AppShellDiagnosticReceipt] = []

    init(bundleIdentifier: String? = Bundle.main.bundleIdentifier) {
        guard let bundleIdentifier else {
            destination = nil
            return
        }
        destination = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent("ShellDiagnostics", isDirectory: true)
            .appendingPathComponent("latest.json")
    }

    func record(_ receipt: AppShellDiagnosticReceipt) {
        guard let destination else { return }
        queue.async {
            do {
                let directory = destination.deletingLastPathComponent()
                try FileManager.default.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                self.boundedReceipts.append(receipt)
                self.boundedReceipts = Array(self.boundedReceipts.suffix(64))
                let data = try JSONEncoder().encode(self.boundedReceipts)
                try data.write(to: destination, options: .atomic)
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o600],
                    ofItemAtPath: destination.path
                )
            } catch {
                // Diagnostics must never impede the product shell.
            }
        }
    }

    @MainActor
    func recordMainWindowGeometry(
        lifecycleGeneration: UUID,
        geometry: MainWindowGeometrySnapshot
    ) {
        record(
            AppShellDiagnosticReceipt(
                stage: .mainWindowGeometryObserved,
                reached: true,
                lifecycleGeneration: lifecycleGeneration.uuidString,
                statusItemCount: 0,
                panelWindowCount: 0,
                eventMonitorCount: 0,
                mainThreadStallMilliseconds: 0,
                activeModalWindow: NSApp.modalWindow != nil,
                activeSheetWindow: NSApp.windows.contains { $0.attachedSheet != nil },
                eventMonitorOwners: [],
                applicationIsHidden: NSApp.isHidden,
                frontmostApplicationBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                panelLevel: nil,
                panelAlpha: nil,
                panelFrame: nil,
                panelIgnoresMouseEvents: nil,
                mainWindowFrame: NSStringFromRect(geometry.frame),
                mainWindowContentRect: NSStringFromRect(geometry.contentRect),
                mainWindowBackingScale: geometry.backingScaleFactor,
                mainWindowIsZoomed: geometry.isZoomed,
                mainWindowIsFullScreen: geometry.isFullScreen,
                detail: "main-window read-only geometry",
                timestamp: Date()
            )
        )
    }
}

@MainActor
final class AppShellCoordinator {
    private static weak var activeCoordinator: AppShellCoordinator?

    let lifecycleGeneration = UUID()
    private let diagnostics: AppShellDiagnosticRecorder
    private let statusBarController: StatusBarController
    private let mainWindowController: MainWindowController
    private let settingsWindowController: SettingsWindowController
    private let themeEditorWindowController = ThemeEditorWindowController()
    private let setupGuideWindowController = SetupGuideWindowController()
    private let assistantController: DesktopAssistantPanelController
    private var commandRouter: ApplicationMenuController!
    private var runtime: UsageMonitorRuntime?
    private var assistantStoreObserver: AnyCancellable?
    private var simulatorObserver: AnyCancellable?
    private var simulatorRefreshObserver: AnyCancellable?
    private var appearancePreferenceObservation: ApplicationPreferences.Observation?
    private var lifecyclePreferenceObservation: ApplicationPreferences.Observation?
    private var breakCardsObserver: AnyCancellable?
    private var breakReminder: AUVBreakReminderService?
    private var breakPreferenceObservation: ApplicationPreferences.Observation?
    private var breakSleepObservers: [AnyCancellable] = []
    private let breakPanel = BreakReminderPanelController()
    private var windowCloseObservations: [NSObjectProtocol] = []
    private var settingsDockIcon: SettingsDockIcon?
    private var waitingThemes: [URL] = []
    /// Settings or the theme editor, whichever was in front last.
    private var lastSettingsWish = SettingsDockIcon.Wish.settings
    private var hasStarted = false
    private var isTornDown = false

    init(
        diagnostics: AppShellDiagnosticRecorder = AppShellDiagnosticRecorder()
    ) {
        precondition(Self.activeCoordinator == nil, "Only one AppShellCoordinator may be active")
        self.diagnostics = diagnostics
        let statusBarController = StatusBarController(
            lifecycleGeneration: lifecycleGeneration,
            diagnostics: diagnostics
        )
        let assistantController = DesktopAssistantPanelController()
        self.statusBarController = statusBarController
        self.assistantController = assistantController
        mainWindowController = MainWindowController()
        settingsWindowController = SettingsWindowController()
        Self.activeCoordinator = self
        assistantController.setSelectionHandler { [weak self] rawProviderID in
            guard let providerID = ProviderProductID(rawValue: rawProviderID) else { return }
            self?.showAgent(providerID)
        }
        assistantController.setShellActions(
            openMainWindow: { [weak self] in self?.showMainWindow() },
            refreshAll: { [weak self] in self?.refreshAllProviders() }
        )
        statusBarController.bindAssistant(assistantController)
        commandRouter = ApplicationMenuController(coordinator: self)
        statusBarController.recordShellCreated()
        windowCloseObservations = [
            mainWindowController.window,
            settingsWindowController.window,
            themeEditorWindowController.window,
            setupGuideWindowController.window,
        ].compactMap { window in
            guard let window else { return nil }
            return NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    DispatchQueue.main.async { [weak self] in
                        MainActor.assumeIsolated {
                            self?.applicationWindowDidClose()
                        }
                    }
                }
            }
        }
    }

    func start(presentMainWindow: Bool) {
        guard !hasStarted, !isTornDown else { return }
        hasStarted = true
        commandRouter.installMainMenu()
        if presentMainWindow { showMainWindow() }
    }

    func attach(runtime: UsageMonitorRuntime) {
        guard self.runtime == nil, !isTornDown else { return }
        self.runtime = runtime
        AUVThemeStore.shared.open(runtime.dataPaths.themesURL)
        AUVThemeStore.shared.showEditor = { [weak self] in self?.showThemeEditor() }
        AUVThemeStore.shared.chooseOwn = { [weak preferences = runtime.preferences] in preferences?.set(true, for: UMAApplicationPreferenceKeys.ownLook) }
        // Themes made before they were a look of their own stay in use.
        if AUVThemeStore.shared.hasOwn, !runtime.preferences.contains(UMAApplicationPreferenceKeys.ownLook) {
            runtime.preferences.set(true, for: UMAApplicationPreferenceKeys.ownLook)
        }
        // The setup guide reads each site itself, one browser at a time.
        UsageBrowserModel.shared.refreshAll = { [weak self] in
            if AUVSetupGuide.current?.isOpen != true { self?.refreshAllProviders() }
        }
        assistantController.bind(preferences: runtime.preferences)
        let quickActions = QuickPanelActions(
            openMain: { [weak self] in self?.showMainWindow() },
            scanAll: { [weak self] in self?.scanAllProviders() },
            refreshAll: { [weak self] in self?.refreshAllProviders() },
            toggleWizard: { [weak self] in self?.toggleDesktopAssistant() },
            openSettings: { [weak self] in self?.showSettingsWindow() },
            selectAgent: { [weak self] providerID in self?.showAgent(providerID) }
        )
        statusBarController.attach(runtime: runtime, actions: quickActions)
        mainWindowController.attach(
            store: runtime.store,
            openSettings: { [weak self] in self?.showSettingsWindow() },
            scanAll: { [weak self] in self?.scanAllProviders() },
            refreshAll: { [weak self] in self?.refreshAllProviders() },
            connectCodex: { [weak self] in self?.connectCodex() },
            disconnectCodex: { [weak self] in self?.disconnectCodex() },
            claudeControlState: { [weak self] in
                self?.runtime?.claudeSettings.agentControlState ?? .onlineVerificationUnavailable
            },
            connectClaude: { [weak self] in self?.connectClaude() },
            accuracySyncClaude: { [weak self] in self?.accuracySyncClaude() },
            claudeSettings: runtime.claudeSettings,
            geminiSettings: runtime.geminiSettings,
            antigravitySettings: runtime.antigravitySettings
        )
        settingsWindowController.attach(
            store: runtime.store, preferences: runtime.preferences, dataPaths: runtime.dataPaths,
            geminiSettings: runtime.geminiSettings,
            antigravitySettings: runtime.antigravitySettings
        )
        themeEditorWindowController.attach(store: runtime.store)
        let guide = runtime.makeSetupGuide()
        AUVSetupGuide.current = guide
        guide.show = { [weak self] in self?.showSetupGuide() }
        guide.ended = { [weak self] in self?.setupEnded() }
        guide.leave = { [weak self] in
            guard let self else { return }
            // From Settings, with AUV in use, it just closes.
            let isFirst = waitsForSetup
            setupGuideWindowController.growInto(mainWindowController.comingFrame) { if isFirst { AUVMainTour.shared.begin() } }
        }
        setupGuideWindowController.attach(guide: guide, store: runtime.store)
        observeAppearance(in: runtime.preferences)
        observeLifecyclePreference(in: runtime.preferences)
        applyAppearance(from: runtime.preferences)
        observeAssistantCards(in: runtime.store)
        assistantController.useSounds()
        observeSimulator(preferences: runtime.preferences, store: runtime.store)
        updateAssistant(using: runtime.store)
        startBreakReminder(runtime: runtime)
        startSettingsDockIcon()
        let waiting = waitingThemes
        waitingThemes = []
        openThemes(waiting)
    }

    /// Reminders to take a break: off until the person turns them on.
    private func startBreakReminder(runtime: UsageMonitorRuntime) {
        let preferences = runtime.preferences
        let reminder = AUVBreakReminderService(
            preferences: preferences,
            deliver: { [weak self] reminder in self?.remindOfBreak(reminder, preferences: preferences) }
        )
        breakReminder = reminder
        // Before AUV has looked which agents are here, and while it quits,
        // there are no cards.
        let store = runtime.store
        breakCardsObserver = store.$presentationCards
            .removeDuplicates()
            .sink { [weak reminder, weak store] cards in
                Task { @MainActor in
                    guard store?.cardsAreSettled == true else { return }
                    reminder?.cardsChanged(cards)
                }
            }
        typealias Keys = UMAApplicationPreferenceKeys
        let watched: Set<String> = [Keys.breakEvery.name, Keys.breakStyle.name, Keys.automaticBackgroundRefresh.name, Keys.backgroundRefreshInterval.name]
        breakPreferenceObservation = preferences.observe { change in
            guard watched.contains(change.key) else { return }
            Task { @MainActor in
                reminder.settingsChanged()
                // macOS asks once, when notifications are first wanted.
                if reminder.wantsNotifications { await AUVBreakNotifications.shared.prepare() }
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        breakSleepObservers = [
            workspace.publisher(for: NSWorkspace.willSleepNotification).sink { [weak reminder] _ in
                MainActor.assumeIsolated { reminder?.willSleep() }
            },
            workspace.publisher(for: NSWorkspace.didWakeNotification).sink { [weak reminder] _ in
                MainActor.assumeIsolated { reminder?.didWake() }
            },
        ]
        reminder.settingsChanged()
    }

    private func remindOfBreak(_ reminder: AUVBreakReminderService.Reminder, preferences: ApplicationPreferences) {
        let language = AppLanguage.resolveAndPersist(preferences: preferences)
        Task { @MainActor [weak self] in
            if !reminder.onScreenOnly,
               await AUVBreakNotifications.shared.post(worked: reminder.worked, language: language) { return }
            self?.breakPanel.show(worked: reminder.worked, language: language)
        }
    }

    func recordRuntimeAttachmentFailure() {
        statusBarController.recordRuntimeAttachmentFailure()
        setupEnded()
    }

    func runMachineDiagnostic(
        toggleCount: Int,
        runtimeAttached: Bool = true
    ) async -> UMA014M1MachineDiagnosticResult {
        let nativeShell = runNativeLifecycleDiagnostic(
            mainWindowCycleCount: 25,
            settingsWindowCycleCount: 100,
            agentSwitchCount: 100
        )
        let quickPanel = await statusBarController.runMachineDiagnostic(toggleCount: toggleCount)
        return UMA014M1MachineDiagnosticResult(
            nativeShell: nativeShell,
            quickPanel: quickPanel,
            runtimeAttached: runtimeAttached,
            passed: runtimeAttached
                && nativeShell.activationPolicyRegular
                && nativeShell.passed
                && quickPanel.passed,
            firstFailure: runtimeAttached ? nil : "RUNTIME_COMPOSITION_FAILED"
        )
    }

    func runNativeLifecycleDiagnostic(
        mainWindowCycleCount: Int = 1,
        settingsWindowCycleCount: Int = 1,
        agentSwitchCount: Int = 2
    ) -> NativeShellLifecycleDiagnosticResult {
        let coordinatorIdentity = ObjectIdentifier(self)
        let statusIdentity = ObjectIdentifier(statusBarController)
        let assistantIdentity = ObjectIdentifier(assistantController)
        let runtimeStoreIdentity = runtime.map { ObjectIdentifier($0.store) }

        showAgent(.claude)
        let mainWindowIdentity = mainWindowController.windowIdentityForTesting
        let expectedMainAgent = mainWindowController.selectedAgentForTesting
        let expectedMainDestination = mainWindowController.destinationForTesting
        var completedMainWindowCycles = 0
        for _ in 0..<max(0, mainWindowCycleCount) {
            showMainWindow()
            guard mainWindowController.windowIdentityForTesting == mainWindowIdentity,
                  mainWindowController.isVisibleForTesting,
                  mainWindowController.selectedAgentForTesting == expectedMainAgent,
                  mainWindowController.destinationForTesting == expectedMainDestination else { break }
            mainWindowController.closeCanonicalWindow()
            guard !mainWindowController.isVisibleForTesting else { break }
            completedMainWindowCycles += 1
        }
        let mainWindowSingleton = completedMainWindowCycles == max(0, mainWindowCycleCount)
        let mainWindowStatePreserved = mainWindowController.selectedAgentForTesting == expectedMainAgent
            && mainWindowController.destinationForTesting == expectedMainDestination

        settingsWindowController.selectPaneForTesting(.refresh)
        showSettingsWindow()
        let settingsWindowIdentity = settingsWindowController.windowIdentityForTesting
        let requiresAttachedSettingsContent = runtime != nil
        let settingsContentReadyOnFirstShow = !requiresAttachedSettingsContent
            || settingsWindowController.hasReadyContentForTesting
        var completedSettingsWindowCycles = 0
        var settingsNavigationPreserved = true
        for index in 0..<max(0, settingsWindowCycleCount) {
            let expectedPane = GlobalSettingsPane.allCases[index % GlobalSettingsPane.allCases.count]
            settingsWindowController.selectPaneForTesting(expectedPane)
            showSettingsWindow()
            guard settingsWindowController.windowIdentityForTesting == settingsWindowIdentity,
                  settingsWindowController.isVisibleForTesting,
                  settingsWindowController.selectedPaneForTesting == expectedPane,
                  (!requiresAttachedSettingsContent
                    || settingsWindowController.hasReadyContentForTesting) else {
                settingsNavigationPreserved = false
                break
            }
            settingsWindowController.closeCanonicalWindow()
            guard !settingsWindowController.isVisibleForTesting,
                  settingsWindowController.selectedPaneForTesting == expectedPane else {
                settingsNavigationPreserved = false
                break
            }
            completedSettingsWindowCycles += 1
        }
        let settingsWindowSingleton =
            completedSettingsWindowCycles == max(0, settingsWindowCycleCount)

        var completedAgentSwitches = 0
        for index in 0..<max(0, agentSwitchCount) {
            let providerID: ProviderProductID = index.isMultiple(of: 2) ? .codex : .claude
            showAgent(providerID)
            guard mainWindowController.selectedAgentForTesting == providerID,
                  mainWindowController.windowIdentityForTesting == mainWindowIdentity else { break }
            completedAgentSwitches += 1
        }

        mainWindowController.closeCanonicalWindow()
        settingsWindowController.closeCanonicalWindow()
        let windowClosePreservedShell =
            !isTornDown && ObjectIdentifier(self) == coordinatorIdentity
        let statusItemSurvivedWindowClose =
            ObjectIdentifier(statusBarController) == statusIdentity
                && statusBarController.isActiveForDiagnostic
        let assistantSurvivedWindowClose =
            ObjectIdentifier(assistantController) == assistantIdentity

        showMainWindow()
        let mainWindowReopened =
            mainWindowController.windowIdentityForTesting == mainWindowIdentity
                && mainWindowController.isVisibleForTesting
        mainWindowController.closeCanonicalWindow()

        let sharedRuntimeStore = runtimeStoreIdentity != nil
            && mainWindowController.attachedStoreIdentityForTesting == runtimeStoreIdentity
            && settingsWindowController.attachedStoreIdentityForTesting == runtimeStoreIdentity
        let menu = commandRouter.diagnosticState
        let passed = mainWindowSingleton
            && settingsWindowSingleton
            && mainWindowReopened
            && mainWindowStatePreserved
            && settingsNavigationPreserved
            && settingsContentReadyOnFirstShow
            && windowClosePreservedShell
            && statusItemSurvivedWindowClose
            && assistantSurvivedWindowClose
            && completedAgentSwitches == max(0, agentSwitchCount)
            && (runtime == nil || sharedRuntimeStore)
            && menu.requiredRoutesPresent
            && menu.threadOSRuntimeActivityCount == 0

        return NativeShellLifecycleDiagnosticResult(
            activationPolicyRegular: NSApp.activationPolicy() == .regular,
            mainWindowSingleton: mainWindowSingleton,
            settingsWindowSingleton: settingsWindowSingleton,
            mainWindowReopened: mainWindowReopened,
            mainWindowStatePreserved: mainWindowStatePreserved,
            settingsNavigationPreserved: settingsNavigationPreserved,
            settingsContentReadyOnFirstShow: settingsContentReadyOnFirstShow,
            windowClosePreservedShell: windowClosePreservedShell,
            statusItemSurvivedWindowClose: statusItemSurvivedWindowClose,
            assistantSurvivedWindowClose: assistantSurvivedWindowClose,
            sharedRuntimeStore: sharedRuntimeStore,
            nativeCommandRoutesPresent: menu.requiredRoutesPresent,
            threadOSRuntimeActivityCount: menu.threadOSRuntimeActivityCount,
            requestedMainWindowCycles: max(0, mainWindowCycleCount),
            completedMainWindowCycles: completedMainWindowCycles,
            requestedSettingsWindowCycles: max(0, settingsWindowCycleCount),
            completedSettingsWindowCycles: completedSettingsWindowCycles,
            requestedAgentSwitches: max(0, agentSwitchCount),
            completedAgentSwitches: completedAgentSwitches,
            passed: passed
        )
    }

    private var dockWelcomeTaps = AUVWelcomeTapCounter()

    /// A click on AUV's Dock icon. Five quick ones play the welcome sound once,
    /// as on the menu-bar button: the app has both, and either can be the one
    /// a person reaches for.
    func recordDockClick() {
        guard !isTornDown else { return }
        if dockWelcomeTaps.record(at: ProcessInfo.processInfo.systemUptime) {
            AUVWelcomeSound.play(runtime?.store.language ?? .simplifiedChinese)
        }
    }

    func showMainWindow() {
        guard !isTornDown, !showsSetupInstead() else { return }
        resumeMonitoringForWindowPresentation()
        mainWindowController.showCanonicalWindow()
        recordMainWindowGeometry()
    }

    func showAgent(_ providerID: ProviderProductID) {
        guard !isTornDown, !showsSetupInstead() else { return }
        resumeMonitoringForWindowPresentation()
        mainWindowController.showAgent(providerID)
        recordMainWindowGeometry()
    }

    func showMainWindow(destination: MainSurfaceDestination) {
        guard !isTornDown, !showsSetupInstead() else { return }
        resumeMonitoringForWindowPresentation()
        mainWindowController.showDestination(destination)
        recordMainWindowGeometry()
    }

    func showSettingsWindow() {
        guard !isTornDown, !showsSetupInstead() else { return }
        resumeMonitoringForWindowPresentation()
        settingsWindowController.showCanonicalWindow()
        lastSettingsWish = .settings
        settingsDockIcon?.update()
    }

    func showThemeEditor() {
        guard !isTornDown, !showsSetupInstead() else { return }
        resumeMonitoringForWindowPresentation()
        themeEditorWindowController.show()
        lastSettingsWish = .themes
        settingsDockIcon?.update()
    }

    private func startSettingsDockIcon() {
        settingsDockIcon = SettingsDockIcon(
            isOpen: { [weak self] in
                guard let self else { return false }
                return [settingsWindowController.window, themeEditorWindowController.window].contains { $0?.isVisible == true || $0?.isMiniaturized == true }
            },
            show: { [weak self] in self?.show($0) }
        )
        if let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--show=") }), let wish = SettingsDockIcon.Wish(rawValue: String(argument.dropFirst(7))) { show(wish) }
    }

    /// Asked for from Settings' own Dock icon.
    private func show(_ wish: SettingsDockIcon.Wish) {
        switch wish {
        case .themes: showThemeEditor()
        case .settings: showSettingsWindow()
        case .front:
            // The one in front last, unless only the other is still open.
            let isEditorOpen = themeEditorWindowController.window?.isVisible == true || themeEditorWindowController.window?.isMiniaturized == true
            let isEditor = themeEditorWindowController.window?.isKeyWindow == true || (lastSettingsWish == .themes && settingsWindowController.window?.isKeyWindow != true)
            isEditor && isEditorOpen ? showThemeEditor() : showSettingsWindow()
        }
    }

    func dockMenu() -> NSMenu? {
        guard runtime != nil else { return nil }
        let menu = NSMenu(), zh = runtime?.store.language == .simplifiedChinese
        for (title, action) in [(zh ? "设置" : "Settings", #selector(openSettingsFromDock)), (zh ? "主题编辑器" : "Theme Editor", #selector(openThemesFromDock))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }
    @objc private func openSettingsFromDock() { showSettingsWindow() }
    @objc private func openThemesFromDock() { showThemeEditor() }

    /// Files may arrive before AUV is ready for them.
    func openThemes(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard let runtime else { return waitingThemes += files }
        if !AUVThemeStore.shared.open(files: files) {
            let alert = NSAlert(), zh = runtime.store.language == .simplifiedChinese
            alert.messageText = zh ? "有文件不是 AUV 主题，或者已经损坏" : "A file is no AUV theme, or it is damaged"
            alert.runModal()
        }
    }

    private func recordMainWindowGeometry() {
        guard let geometry = mainWindowController.geometryForTesting else { return }
        diagnostics.recordMainWindowGeometry(lifecycleGeneration: lifecycleGeneration, geometry: geometry)
    }

    func showQuickPanel() {
        guard !isTornDown, !showsSetupInstead() else { return }
        statusBarController.showQuickPanel()
    }

    func refreshAll() async {
        guard let runtime, !waitsForSetup, runtime.store.allowsManualRefresh else { return }
        // The agents read from their web pages are asked for first, so they
        // start at once instead of after the local sources. They take turns in
        // the browser helper's queue, Claude first; the scan below then finds
        // them under way or just done and does not read them a second time.
        let providers = runtime.store.orderedWorkspaceProviders.map(\.id)
        // Refresh All is the one way to ask Claude's model for its exact
        // reading, so there is no second button.
        if providers.contains(.claude) { runtime.claudeSettings.accuracySyncForRefreshAll() }
        if providers.contains(.gemini) { runtime.geminiSettings?.readForRefreshAll() }
        if providers.contains(.workBuddy) { WorkBuddyWebSettingsModel.current?.readForRefreshAll() }
        if providers.contains(.libTV) { LibTVWebSettingsModel.current?.readForRefreshAll() }
        for agent in WebPageAgent.allCases where providers.contains(agent.productID) {
            WebPageSettingsModel.current[agent]?.readForRefreshAll()
        }
        await runtime.store.refresh()
        assistantController.handRefreshEnded()
    }

    func refreshAllProviders() {
        Task { [weak self] in await self?.refreshAll() }
    }

    func showSetupGuide() {
        guard !isTornDown else { return }
        setupGuideWindowController.show()
    }

    /// Setting up comes first: no other window of AUV's and no usage anywhere
    /// until the guide ends.
    var waitsForSetup = false {
        didSet { if waitsForSetup { statusBarController.isHeld = true } }
    }
    var showsMainWindowForTesting: Bool { mainWindowController.isVisibleForTesting }

    func welcome() {
        guard !isTornDown, waitsForSetup else { return }
        AUVSetupGuide.current?.welcome()
    }

    private func setupEnded() {
        guard waitsForSetup, !isTornDown else { return }
        waitsForSetup = false
        statusBarController.isHeld = false
        if let store = runtime?.store { updateAssistant(using: store) }
        showMainWindow()
    }

    /// Asked for one of AUV's own windows too early, the guide comes up.
    private func showsSetupInstead() -> Bool {
        guard waitsForSetup else { return false }
        AUVSetupGuide.current?.show()
        return true
    }

    func scanAllProviders() {
        guard let store = runtime?.store else { return }
        Task { await store.searchForAgents() }
    }

    func connectCodex() {
        guard !waitsForSetup, let store = runtime?.store else { return }
        guard store.currentState == .notAuthorizedByMonitor else {
            store.requestReconnect()
            return
        }
        store.handleLocalAccessDecision(NativeLocalCodexAccessConfirmation.action(for: store).request())
    }

    func disconnectCodex() {
        guard let store = runtime?.store else { return }
        Task { await store.disconnectMonitor() }
    }

    func connectClaude() {
        guard !waitsForSetup else { return }
        runtime?.claudeSettings.connectWithConsent()
    }

    func accuracySyncClaude() {
        guard !waitsForSetup else { return }
        runtime?.claudeSettings.accuracySyncForRefreshAll()
    }

    func toggleDesktopAssistant() {
        guard !isTornDown, !showsSetupInstead() else { return }
        if !assistantController.isEnabled {
            assistantController.setEnabled(true)
            return
        }
        assistantController.toggleVisibility()
    }

    var canRefreshAll: Bool {
        !waitsForSetup && runtime?.store.allowsManualRefresh == true
    }

    var assistantIsEnabled: Bool { assistantController.isEnabled }

    private func observeAssistantCards(in store: UsageStore) {
        // The cards come with the publication, not from the store, which
        // still holds the previous inventory while it publishes.
        assistantStoreObserver = store.assistantCardsPublisher
            .combineLatest(store.$language)
            .sink { [weak self] cards, language in
                guard self?.waitsForSetup == false else { return }
                self?.assistantController.update(
                    cards: cards.map { DesktopAssistantCard(shared: $0, language: language) },
                    readAt: Self.readTimes(cards)
                )
            }
    }

    /// The simulator reaches the Desktop Assistant and nothing else.
    private func observeSimulator(preferences: ApplicationPreferences, store: UsageStore) {
        let simulator = UsageSimulator.shared
        simulator.attach(preferences)
        simulatorObserver = simulator.$cards.sink { [weak self] cards in
            self?.assistantController.simulate(cards) { UsageSimulator.shared.start() }
        }
        assistantController.onEndSimulation = { UsageSimulator.shared.setOn(false) }
        simulatorRefreshObserver = simulator.$refreshed.compactMap { $0 }.sink { [weak self] _ in self?.assistantController.answerSimulatedRefresh() }
    }

    private func updateAssistant(using store: UsageStore) {
        guard !waitsForSetup else { return }
        assistantController.update(
            cards: store.assistantPresentationCards.map {
                DesktopAssistantCard(shared: $0, language: store.language)
            },
            readAt: Self.readTimes(store.assistantPresentationCards)
        )
        // Something was just read.
        AUVThemeMemory.giveBackSoon()
    }

    private static func readTimes(_ cards: [SharedUsageCardPresentation]) -> [String: Date] {
        Dictionary(cards.map { ($0.id, $0.readAt ?? $0.capturedAt) }, uniquingKeysWith: { $1 })
    }

    private func observeAppearance(in preferences: ApplicationPreferences) {
        appearancePreferenceObservation = preferences.observe { [weak self, weak preferences] change in
            guard change.key == UMAApplicationPreferenceKeys.appearance.name
                    || change.key == UMAApplicationPreferenceKeys.look.name
                    || change.key == UMAApplicationPreferenceKeys.ownLook.name,
                  let self,
                  let preferences else { return }
            self.applyAppearance(from: preferences, turning: change.key != UMAApplicationPreferenceKeys.appearance.name)
        }
    }

    private func observeLifecyclePreference(in preferences: ApplicationPreferences) {
        lifecyclePreferenceObservation = preferences.observe { [weak self] change in
            guard change.key == UMAApplicationPreferenceKeys.keepMonitoringWhenWindowsClose.name
            else { return }
            self?.reconcileWindowMonitoringPolicy()
        }
    }

    private func applicationWindowDidClose() {
        settingsDockIcon?.update()
        reconcileWindowMonitoringPolicy()
    }

    private func reconcileWindowMonitoringPolicy() {
        guard let runtime else { return }
        let hasVisibleApplicationWindow = mainWindowController.isVisibleForTesting
            || settingsWindowController.isVisibleForTesting
            || themeEditorWindowController.window?.isVisible == true
            || setupGuideWindowController.window?.isVisible == true
        if hasVisibleApplicationWindow
            || runtime.preferences.value(
                for: UMAApplicationPreferenceKeys.keepMonitoringWhenWindowsClose
            ) {
            resumeMonitoringForWindowPresentation()
        } else {
            Task { @MainActor [weak store = runtime.store] in
                await store?.suspendMonitoringForWindowClosure()
            }
        }
    }

    private func resumeMonitoringForWindowPresentation() {
        guard let store = runtime?.store else { return }
        Task { @MainActor [weak store] in
            await store?.resumeMonitoringForWindowPresentation()
        }
    }

    private func applyAppearance(from preferences: ApplicationPreferences, turning: Bool = false) {
        let value = UMAApplicationAppearance(
            rawValue: preferences.value(for: UMAApplicationPreferenceKeys.appearance)
        ) ?? .system
        NSApp.appearance = switch value {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        // The appearance pack: every window's root redraws with it.
        AUVLookState.shared.apply(from: preferences, turning: turning)
    }

    func tearDown() {
        guard !isTornDown else { return }
        isTornDown = true
        assistantStoreObserver?.cancel()
        simulatorObserver?.cancel()
        simulatorRefreshObserver?.cancel()
        appearancePreferenceObservation?.cancel()
        appearancePreferenceObservation = nil
        lifecyclePreferenceObservation?.cancel()
        lifecyclePreferenceObservation = nil
        breakCardsObserver?.cancel()
        breakCardsObserver = nil
        breakPreferenceObservation?.cancel()
        breakPreferenceObservation = nil
        breakSleepObservers = []
        breakReminder?.stop()
        breakReminder = nil
        breakPanel.close()
        for windowCloseObservation in windowCloseObservations {
            NotificationCenter.default.removeObserver(windowCloseObservation)
        }
        windowCloseObservations.removeAll()
        mainWindowController.tearDown()
        settingsWindowController.tearDown()
        AUVThemeStore.shared.showEditor = {}
        AUVThemeStore.shared.chooseOwn = {}
        settingsDockIcon?.tearDown()
        settingsDockIcon = nil
        themeEditorWindowController.tearDown()
        setupGuideWindowController.tearDown()
        assistantController.tearDown()
        statusBarController.tearDown()
        commandRouter.tearDown()
        if Self.activeCoordinator === self {
            Self.activeCoordinator = nil
        }
    }
}
