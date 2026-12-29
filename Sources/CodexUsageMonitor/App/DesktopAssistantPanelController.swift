import AppKit
import CodexUsageUI
import SwiftUI

final class DesktopAssistantDragGestureRecognizer: NSGestureRecognizer {
    static let movementThreshold: CGFloat = 4

    private(set) var initialPointerLocationInWindow: NSPoint?
    private(set) var pointerLocationInWindow: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        initialPointerLocationInWindow = event.locationInWindow
        pointerLocationInWindow = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        pointerLocationInWindow = event.locationInWindow
        guard let initialPointerLocationInWindow else {
            state = .failed
            return
        }
        switch state {
        case .possible:
            let deltaX = pointerLocationInWindow.x - initialPointerLocationInWindow.x
            let deltaY = pointerLocationInWindow.y - initialPointerLocationInWindow.y
            if hypot(deltaX, deltaY) >= Self.movementThreshold {
                state = .began
            }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        pointerLocationInWindow = event.locationInWindow
        switch state {
        case .possible:
            state = .failed
        case .began, .changed:
            state = .ended
        default:
            break
        }
    }

    override func reset() {
        super.reset()
        initialPointerLocationInWindow = nil
        pointerLocationInWindow = .zero
    }
}

final class DesktopAssistantPanel: NSPanel {
    private var dragStartPointer: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    /// Told as the person drags the panel, and when they let go.
    var onDragMoved: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var assistantContextMenuProvider: (() -> NSMenu?)?
    var assistantContextMenuPresenter: (NSMenu, NSEvent, NSView) -> Void = {
        NSMenu.popUpContextMenu($0, with: $1, for: $2)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        guard Self.isAssistantContextMenuEvent(event),
              let contentView,
              let menu = assistantContextMenuProvider?() else {
            super.sendEvent(event)
            return
        }

        // A borderless nonactivating panel does not reliably ask its SwiftUI
        // hosting view for a contextual menu. Route secondary clicks at the
        // AppKit window boundary so they cannot be swallowed by SwiftUI hit
        // testing or the primary-button drag recognizer.
        assistantContextMenuPresenter(menu, event, contentView)
    }

    static func isAssistantContextMenuEvent(_ event: NSEvent) -> Bool {
        event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
    }

    @objc func handleAssistantDrag(_ recognizer: DesktopAssistantDragGestureRecognizer) {
        let pointer = convertPoint(toScreen: recognizer.pointerLocationInWindow)
        switch recognizer.state {
        case .began:
            let initialPointer = recognizer.initialPointerLocationInWindow
                .map { convertPoint(toScreen: $0) }
                ?? pointer
            beginAssistantDrag(at: initialPointer)
            continueAssistantDrag(to: pointer)
        case .changed:
            continueAssistantDrag(to: pointer)
        case .ended, .cancelled, .failed:
            endAssistantDrag()
        default:
            break
        }
    }

    func beginAssistantDrag(at pointer: NSPoint) {
        dragStartPointer = pointer
        dragStartWindowOrigin = frame.origin
    }

    func continueAssistantDrag(to pointer: NSPoint) {
        guard isMovable,
              let dragStartPointer,
              let dragStartWindowOrigin else { return }
        setFrameOrigin(
            NSPoint(
                x: dragStartWindowOrigin.x + pointer.x - dragStartPointer.x,
                y: dragStartWindowOrigin.y + pointer.y - dragStartPointer.y
            )
        )
        onDragMoved?()
    }

    func endAssistantDrag() {
        dragStartPointer = nil
        dragStartWindowOrigin = nil
        onDragEnded?()
    }
}

/// Host-owned presentation controller. It receives immutable display cards and
/// owns no provider component, refresh action, timer, scanner, or usage cache.
@MainActor
final class DesktopAssistantPanelController: NSObject, NSMenuDelegate {
    private let panel: DesktopAssistantPanel
    private var preferenceStore: ApplicationPreferences
    private var onSelectProvider: ((String) -> Void)?
    /// The two things people come to the app for most, from the right-click
    /// menu: the main window, and Refresh All.
    private var onOpenMainWindow: (() -> Void)?
    private var onRefreshAll: (() -> Void)?
    private var preferences: DesktopAssistantPreferences
    private var showsStatusIndicator: Bool
    private var showsPercentageRail: Bool
    /// Every agent, and those shown: the person may limit how many.
    private var allCards: [DesktopAssistantCard] = []
    /// Shown instead, while the simulator is on. Readings go on underneath.
    private var simulatedCards: [DesktopAssistantCard]?
    private var onPlaySimulation: (() -> Void)?
    /// Turns the simulator off; set by the app.
    var onEndSimulation: (() -> Void)?
    private var cards: [DesktopAssistantCard] = []
    private var renderedDensity: DesktopAssistantResolvedDensity?
    /// What the panel draws. It outlives a new reading, so that the cards
    /// can move from one to the next.
    private var stage: DesktopAssistantStage?
    /// The liquid in the cards. The system moves it; it makes no sound.
    private let flow = UsageFlow()
    /// Only Fill Up is heard.
    private var sounds: UsageSounds?
    /// Agents that came back and wait to be filled up by hand.
    private var realFillUp = UsageFillUp()
    /// The simulator has its own, so that it never touches the real one.
    private var madeUpFillUp = UsageFillUp()
    private var fillUp: UsageFillUp {
        get { simulatedCards == nil ? realFillUp : madeUpFillUp }
        set { if simulatedCards == nil { realFillUp = newValue } else { madeUpFillUp = newValue } }
    }
    private var allReadAt: [String: Date] = [:]
    private var isFillUpOn: Bool
    private lazy var fillUpPanel = DesktopAssistantFillUpPanel { [weak self] in self?.fill($0) }
    private var moveObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var preferencesObservation: ApplicationPreferences.Observation?
    private var isApplyingFrame = false
    private var shouldBeVisible: Bool
    private var positionSaveTask: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        onSelectProvider: ((String) -> Void)? = nil
    ) {
        let preferenceStore = ApplicationPreferences(userDefaults: defaults)
        self.preferenceStore = preferenceStore
        self.onSelectProvider = onSelectProvider
        preferences = DesktopAssistantPreferences.load(from: preferenceStore)
        showsStatusIndicator = preferenceStore.value(
            for: UMAApplicationPreferenceKeys.assistantShowsStatusIndicator
        )
        showsPercentageRail = preferenceStore.value(
            for: UMAApplicationPreferenceKeys.assistantShowsPercentageRail
        )
        isFillUpOn = preferenceStore.value(for: UMAApplicationPreferenceKeys.assistantFillUp)
        shouldBeVisible = preferences.isEnabled
        panel = DesktopAssistantPanel(
            contentRect: NSRect(
                origin: .zero,
                size: DesktopAssistantMetrics.size(for: .regular)
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        configurePanel()
        installWindowObservers()
        installPreferencesObserver()
    }

    /// Rebinds the Assistant to the application-owned preference authority.
    /// The default initializer remains available for isolated legacy tests, but
    /// production calls this once when the shared runtime is attached.
    func bind(preferences preferenceStore: ApplicationPreferences) {
        guard self.preferenceStore !== preferenceStore else { return }
        preferencesObservation?.cancel()
        self.preferenceStore = preferenceStore
        installPreferencesObserver()
        applyPreferencesFromStore()
        applyFillUpFromStore()
    }

    func setSelectionHandler(_ handler: @escaping (String) -> Void) {
        onSelectProvider = handler
    }

    func setShellActions(openMainWindow: @escaping () -> Void, refreshAll: @escaping () -> Void) {
        onOpenMainWindow = openMainWindow
        onRefreshAll = refreshAll
    }

    var isEnabled: Bool { preferences.isEnabled }
    var isVisible: Bool { panel.isVisible }
    var isAlwaysOnTop: Bool { preferences.isAlwaysOnTop }
    var density: DesktopAssistantDensity { preferences.density }
    var usesWindowBackgroundDragging: Bool { panel.isMovableByWindowBackground }
    var hasWindowShadow: Bool { panel.hasShadow }
    var assistantDragRecognizerCount: Int {
        panel.contentView?.gestureRecognizers.count {
            $0 is DesktopAssistantDragGestureRecognizer
        } ?? 0
    }
    var assistantDragDelaysClicks: Bool {
        panel.contentView?.gestureRecognizers
            .compactMap { $0 as? DesktopAssistantDragGestureRecognizer }
            .first?.delaysPrimaryMouseButtonEvents ?? false
    }
    var hasAssistantContextMenuEventRouter: Bool {
        panel.assistantContextMenuProvider != nil
    }
    var assistantPanelForTesting: DesktopAssistantPanel { panel }

    /// - Parameter readAt: when each agent was read, by the card's id.
    func update(cards all: [DesktopAssistantCard], readAt: [String: Date] = [:]) {
        allCards = all
        allReadAt = readAt
        // Also under a simulation: what waits is there when it ends.
        admitReal()
        showCards()
    }

    /// Only a card that can be seen waits for a click; the others go on, and
    /// their characters cheer at once.
    private func admitReal() {
        realFillUp.admit(allCards, isOn: isFillUpOn && preferences.isEnabled && shouldBeVisible, readAt: allReadAt)
        let shown = Set(DesktopAssistantCard.shown(realFillUp.standing(in: allCards), limit: preferences.maximumShown, lowFirst: preferences.showsLowFirst).map(\.id))
        realFillUp.fill(realFillUp.waiting.keys.filter { !shown.contains($0) })
    }

    /// Fill Up is heard; without this it is silent.
    func useSounds() {
        if sounds == nil { sounds = UsageSounds() }
    }

    /// For the isolated preview: agents that wait are filled up.
    func fillForPreview() async {
        while fillUp.waiting.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(4))
        fill(Array(fillUp.waiting.keys))
        try? await Task.sleep(for: .seconds(3))
        stage?.refreshed = Date()
    }

    /// For the isolated preview: as if dragged to and fro, but the panel stays.
    func flowForPreview() async {
        try? await Task.sleep(for: .seconds(4))
        let begun = Date()
        while case let t = Date().timeIntervalSince(begun), t < 3 {
            flow.moved(to: 160 * sin(t * 3))
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    var waitingAgentIDs: Set<String> { Set(fillUp.waiting.keys) }
    var fillUpPanelForTesting: DesktopAssistantFillUpPanel { fillUpPanel }

    /// The person filled these up: their cards move on to what was read.
    func fill(_ ids: [String]) {
        let known = ids.filter { fillUp.waiting[$0] != nil }
        guard !known.isEmpty else { return }
        fillUp.fill(known)
        // One row answers at once; several take their turns.
        if known.count <= DesktopAssistantMetrics.dialColumns { stage?.filled = Date() }
        showCards()
        if let sounds {
            let look = AUVLook.current
            Task { await sounds.fill(look) }
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    @objc private func fillAllFromContextMenu() { fill(Array(fillUp.waiting.keys)) }

    /// Shows a made-up situation, or with nil what was really read. The panel
    /// comes up for it even where the person keeps the assistant off.
    func simulate(_ cards: [DesktopAssistantCard]?, play: (() -> Void)? = nil) {
        guard cards != simulatedCards else { return }
        let changesOver = (cards == nil) != (simulatedCards == nil)
        simulatedCards = cards
        onPlaySimulation = play
        if changesOver { madeUpFillUp.clear() }
        if let cards { madeUpFillUp.admit(cards, isOn: isFillUpOn) }
        showCards()
        if changesOver, panel.isVisible { stage?.entrance = Date() }
    }

    /// The simulator's "nothing new": the light that answers a refresh.
    func answerSimulatedRefresh() { if simulatedCards != nil { stage?.refreshed = Date() } }

    private var wantsPanel: Bool {
        !cards.isEmpty && (simulatedCards != nil || preferences.isEnabled && shouldBeVisible)
    }

    private func showCards() {
        UsageCheer.shared.set(realFillUp.cheering.keys, simulated: madeUpFillUp.cheering.keys)
        let cards = shownCards()
        let cardsChanged = cards != self.cards
        let previousCount = self.cards.count
        self.cards = cards
        let resolvedDensity = preferences.resolvedDensity(shownCount: cards.count)
        let densityChanged = renderedDensity != resolvedDensity
        if cardsChanged || densityChanged {
            installContent(density: resolvedDensity)
        }
        if densityChanged || previousCount != cards.count {
            repairFrame(for: resolvedDensity, preserveSavedPosition: true)
        }
        if wantsPanel {
            if !panel.isVisible { show() }
        } else {
            if panel.isVisible { hide(savePosition: false) }
        }
        updateFillUp()
    }

    private func shownCards() -> [DesktopAssistantCard] {
        if let simulatedCards { return fillUp.standing(in: simulatedCards) }
        return DesktopAssistantCard.shown(fillUp.standing(in: allCards), limit: preferences.maximumShown, lowFirst: preferences.showsLowFirst)
    }

    /// The Fill Up buttons, beside the cards that wait.
    private func updateFillUp() {
        guard !fillUp.waiting.isEmpty || fillUpPanelIsMade else { return }
        fillUpPanelIsMade = true
        if let sounds, !fillUp.waiting.isEmpty {
            let look = AUVLook.current
            Task { await sounds.prepare(look) }
        }
        let density = resolvedDensity
        fillUpPanel.update(
            rows: DesktopAssistantFillUpModel.rows(cards: cards, waiting: waitingAgentIDs, density: density),
            rowHeight: DesktopAssistantMetrics.size(for: density, valueTexts: cards.map { $0.usageText(for: density) }).height,
            language: cards.first?.language ?? .english, beside: panel
        )
    }
    private var fillUpPanelIsMade = false

    /// A ring has no level to flow.
    private var canFlow: Bool {
        showsPercentageRail && resolvedDensity != .ultraSmall && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    var flowForTesting: UsageFlow { flow }

    var allowsUltraSmall: Bool { preferences.allowsUltraSmall }
    var resolvedDensity: DesktopAssistantResolvedDensity { preferences.resolvedDensity(shownCount: cards.count) }
    var shownAgentIDs: [String] { cards.map(\.id) }

    func setAllowsUltraSmall(_ allows: Bool) {
        guard preferences.allowsUltraSmall != allows else { return }
        preferences.allowsUltraSmall = allows
        persist()
        installContent(density: resolvedDensity)
        repairFrame(for: resolvedDensity, preserveSavedPosition: true)
        updateFillUp()
    }

    func setEnabled(_ isEnabled: Bool) {
        guard preferences.isEnabled != isEnabled else { return }
        preferences.isEnabled = isEnabled
        shouldBeVisible = isEnabled
        persist()
        if !isEnabled { onEndSimulation?() }
        admitReal()
        showCards()
    }

    func toggleVisibility() {
        guard preferences.isEnabled, !cards.isEmpty else { return }
        shouldBeVisible = !panel.isVisible
        if !shouldBeVisible {
            saveCurrentPosition()
            // It would bring the panel back at its next step.
            onEndSimulation?()
        }
        admitReal()
        showCards()
    }

    func setAlwaysOnTop(_ isAlwaysOnTop: Bool) {
        guard preferences.isAlwaysOnTop != isAlwaysOnTop else { return }
        preferences.isAlwaysOnTop = isAlwaysOnTop
        panel.level = isAlwaysOnTop ? .floating : .normal
        updateFillUp()
        persist()
    }

    func setDensity(_ density: DesktopAssistantDensity) {
        guard preferences.density != density else { return }
        preferences.density = density
        persist()
        installContent(density: resolvedDensity)
        repairFrame(for: resolvedDensity, preserveSavedPosition: true)
        updateFillUp()
    }

    func tearDown() {
        flow.stop()
        positionSaveTask?.cancel()
        positionSaveTask = nil
        saveCurrentPosition()
        flow.stop()
        if fillUpPanelIsMade { fillUpPanel.orderOut() }
        panel.orderOut(nil)
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
            self.moveObserver = nil
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        preferencesObservation?.cancel()
        preferencesObservation = nil
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The clipped material boundary is the Assistant's sole contour owner.
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.isMovable = true
        // The hosting view's one AppKit pan recognizer owns drag arbitration.
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .utilityWindow
        panel.level = preferences.isAlwaysOnTop ? .floating : .normal
        panel.onDragMoved = { [weak self] in
            guard let self, canFlow else { return }
            flow.moved(to: panel.frame.minX)
        }
        panel.onDragEnded = { [weak self] in
            guard let self, fillUpPanelIsMade, fillUpPanel.isVisible else { return }
            fillUpPanel.place(beside: panel)
        }
        panel.assistantContextMenuProvider = { [weak self] in
            guard let self else { return nil }
            let menu = self.makeContextMenu()
            self.panel.contentView?.menu = menu
            return menu
        }
    }

    private func installContent(density: DesktopAssistantResolvedDensity) {
        // The same agents in the same form: only what they say is new.
        if let stage, density == renderedDensity, stage.cards.map(\.id) == cards.map(\.id),
           stage.showsStatusIndicator == showsStatusIndicator, stage.showsPercentageRail == showsPercentageRail,
           stage.look == AUVLook.current {
            stage.cards = cards
            panel.contentView?.menu = makeContextMenu()
            return
        }
        renderedDensity = density
        let stage = DesktopAssistantStage(cards: cards, density: density,
                                          showsStatusIndicator: showsStatusIndicator,
                                          showsPercentageRail: showsPercentageRail, flow: flow)
        stage.entrance = self.stage?.entrance
        self.stage = stage
        let hostingView = NSHostingView(
            rootView: DesktopAssistantStageView(stage: stage) { [weak self] providerID in
                self?.handleSelection(providerID: providerID)
            }
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.menu = makeContextMenu()
        let dragRecognizer = DesktopAssistantDragGestureRecognizer(
            target: panel,
            action: #selector(DesktopAssistantPanel.handleAssistantDrag(_:))
        )
        dragRecognizer.delaysPrimaryMouseButtonEvents = true
        hostingView.addGestureRecognizer(dragRecognizer)
        panel.contentView = hostingView
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.identifier?.rawValue == "uma.desktop-wizard.context" else { return }
        menu.removeAllItems()
        populateContextMenu(menu)
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu(title: "Desktop Assistant")
        menu.identifier = NSUserInterfaceItemIdentifier("uma.desktop-wizard.context")
        menu.autoenablesItems = false
        menu.delegate = self
        populateContextMenu(menu)
        return menu
    }

    private func populateContextMenu(_ menu: NSMenu) {
        let language = preferenceStore.value(for: UMAApplicationPreferenceKeys.language)
            .flatMap(AppLanguage.init(rawValue:)) ?? .english
        func localized(_ english: String, _ chinese: String) -> String {
            language == .simplifiedChinese ? chinese : english
        }

        if onOpenMainWindow != nil {
            let openItem = NSMenuItem(
                title: localized("Open AUV", "打开 AUV"),
                action: #selector(openMainWindowFromContextMenu),
                keyEquivalent: ""
            )
            openItem.target = self
            menu.addItem(openItem)
        }
        if onRefreshAll != nil {
            let refreshItem = NSMenuItem(
                title: localized("Refresh All", "全部刷新"),
                action: #selector(refreshAllFromContextMenu),
                keyEquivalent: ""
            )
            refreshItem.target = self
            menu.addItem(refreshItem)
        }
        if !fillUp.waiting.isEmpty {
            let fillItem = NSMenuItem(title: localized("Fill Up All", "全部加满"), action: #selector(fillAllFromContextMenu), keyEquivalent: "")
            fillItem.target = self
            menu.addItem(fillItem)
        }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }

        let visibilityItem = NSMenuItem(
            title: panel.isVisible
                ? localized("Hide Desktop Assistant", "隐藏桌面助手")
                : localized("Show Desktop Assistant", "显示桌面助手"),
            action: #selector(toggleVisibilityFromContextMenu),
            keyEquivalent: ""
        )
        visibilityItem.target = self
        visibilityItem.isEnabled = preferences.isEnabled && !cards.isEmpty
        menu.addItem(visibilityItem)

        let enabledItem = NSMenuItem(
            title: localized("Enabled", "已启用"),
            action: #selector(toggleEnabledFromContextMenu),
            keyEquivalent: ""
        )
        enabledItem.target = self
        enabledItem.state = preferences.isEnabled ? .on : .off
        menu.addItem(enabledItem)

        let alwaysOnTopItem = NSMenuItem(
            title: localized("Always on Top", "始终置顶"),
            action: #selector(toggleAlwaysOnTopFromContextMenu),
            keyEquivalent: ""
        )
        alwaysOnTopItem.target = self
        alwaysOnTopItem.state = preferences.isAlwaysOnTop ? .on : .off
        menu.addItem(alwaysOnTopItem)
        menu.addItem(.separator())

        let densityItem = NSMenuItem(
            title: localized("Display mode", "显示模式"),
            action: nil,
            keyEquivalent: ""
        )
        let densityMenu = NSMenu(title: localized("Display mode", "显示模式"))
        for density in DesktopAssistantDensity.allCases {
            let item = NSMenuItem(
                title: density.contextMenuTitle(language: language),
                action: #selector(selectDensityFromContextMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = density.rawValue
            item.state = preferences.density == density ? .on : .off
            densityMenu.addItem(item)
        }
        densityMenu.addItem(.separator())
        let ultraSmallItem = NSMenuItem(
            title: localized("Ultra Small", "超小"),
            action: #selector(toggleUltraSmallFromContextMenu),
            keyEquivalent: ""
        )
        ultraSmallItem.target = self
        ultraSmallItem.state = preferences.allowsUltraSmall ? .on : .off
        ultraSmallItem.isEnabled = preferences.density != .regular
        densityMenu.autoenablesItems = false
        densityMenu.addItem(ultraSmallItem)
        densityItem.submenu = densityMenu
        menu.addItem(densityItem)
    }

    @objc private func openMainWindowFromContextMenu() {
        onOpenMainWindow?()
    }

    @objc private func refreshAllFromContextMenu() {
        if simulatedCards != nil {
            onPlaySimulation?()
            return
        }
        onRefreshAll?()
    }

    @objc private func toggleVisibilityFromContextMenu() {
        toggleVisibility()
    }

    @objc private func toggleEnabledFromContextMenu() {
        setEnabled(!preferences.isEnabled)
    }

    @objc private func toggleAlwaysOnTopFromContextMenu() {
        setAlwaysOnTop(!preferences.isAlwaysOnTop)
    }

    @objc private func toggleUltraSmallFromContextMenu() {
        setAllowsUltraSmall(!preferences.allowsUltraSmall)
    }

    @objc private func selectDensityFromContextMenu(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let density = DesktopAssistantDensity(rawValue: rawValue) else { return }
        setDensity(density)
    }

    func handleSelection(providerID: String) {
        // A made-up agent has no page to open.
        guard simulatedCards == nil else { return }
        onSelectProvider?(providerID)
    }

    private func show() {
        guard !panel.isVisible else { return }
        let resolvedDensity = preferences.resolvedDensity(shownCount: cards.count)
        repairFrame(for: resolvedDensity, preserveSavedPosition: true)
        // Its levels rise as it comes up.
        stage?.entrance = Date()
        panel.orderFrontRegardless()
        updateFillUp()
    }

    /// A refresh by hand is over: cards that read the same say so with a light.
    func handRefreshEnded() {
        guard panel.isVisible, simulatedCards == nil else { return }
        stage?.refreshed = Date()
        if canFlow { flow.nudge() }
    }

    private func hide(savePosition: Bool = true) {
        guard panel.isVisible else { return }
        if savePosition {
            saveCurrentPosition()
        }
        if fillUpPanelIsMade { fillUpPanel.orderOut() }
        panel.orderOut(nil)
    }

    private func installWindowObservers() {
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isApplyingFrame else { return }
                self.schedulePositionSave()
            }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let density = self.preferences.resolvedDensity(shownCount: self.cards.count)
                self.repairFrame(for: density, preserveSavedPosition: true)
                self.updateFillUp()
            }
        }
    }

    private func installPreferencesObserver() {
        preferencesObservation = preferenceStore.observe { [weak self] change in
            if change.key == UMAApplicationPreferenceKeys.look.name || change.key == UMAApplicationPreferenceKeys.ownLook.name {
                self?.applyLookFromStore()
                return
            }
            if change.key == UMAApplicationPreferenceKeys.assistantFillUp.name {
                self?.applyFillUpFromStore()
                return
            }
            let displayKeys = [
                UMAApplicationPreferenceKeys.assistantShowsStatusIndicator.name,
                UMAApplicationPreferenceKeys.assistantShowsPercentageRail.name,
            ]
            guard DesktopAssistantPreferences.Keys.all.contains(change.key)
                || displayKeys.contains(change.key) else { return }
            self?.applyPreferencesFromStore()
        }
    }

    /// Turned off, nothing goes on waiting.
    private func applyFillUpFromStore() {
        isFillUpOn = preferenceStore.value(for: UMAApplicationPreferenceKeys.assistantFillUp)
        admitReal()
        if let simulatedCards { madeUpFillUp.admit(simulatedCards, isOn: isFillUpOn) }
        showCards()
    }

    /// A new appearance pack draws the Minimalist value in another face, so
    /// the panel is measured again.
    private func applyLookFromStore() {
        AUVLookState.shared.apply(from: preferenceStore, turning: true)
        let density = preferences.resolvedDensity(shownCount: cards.count)
        installContent(density: density)
        repairFrame(for: density, preserveSavedPosition: true)
        updateFillUp()
    }

    private func applyPreferencesFromStore() {
        defer { updateFillUp() }
        let updated = DesktopAssistantPreferences.load(from: preferenceStore)
        let updatedShowsStatusIndicator = preferenceStore.value(
            for: UMAApplicationPreferenceKeys.assistantShowsStatusIndicator
        )
        let updatedShowsPercentageRail = preferenceStore.value(
            for: UMAApplicationPreferenceKeys.assistantShowsPercentageRail
        )
        guard updated != preferences
            || updatedShowsStatusIndicator != showsStatusIndicator
            || updatedShowsPercentageRail != showsPercentageRail else { return }
        let enabledChanged = updated.isEnabled != preferences.isEnabled
        let levelChanged = updated.isAlwaysOnTop != preferences.isAlwaysOnTop
        let densityBefore = resolvedDensity
        let positionChanged = updated.position != preferences.position
        let displayChanged = updatedShowsStatusIndicator != showsStatusIndicator
            || updatedShowsPercentageRail != showsPercentageRail
        preferences = updated
        showsStatusIndicator = updatedShowsStatusIndicator
        showsPercentageRail = updatedShowsPercentageRail
        let shown = shownCards()
        let cardsChanged = shown.map(\.id) != cards.map(\.id)
        cards = shown
        let densityChanged = resolvedDensity != densityBefore

        if enabledChanged {
            shouldBeVisible = updated.isEnabled
            if !updated.isEnabled { onEndSimulation?() }
            admitReal()
            cards = shownCards()
        }
        if levelChanged {
            panel.level = updated.isAlwaysOnTop ? .floating : .normal
        }
        if densityChanged || displayChanged || cardsChanged {
            let density = updated.resolvedDensity(shownCount: cards.count)
            installContent(density: density)
            if densityChanged || cardsChanged {
                repairFrame(for: density, preserveSavedPosition: true)
            }
        } else if positionChanged {
            let density = updated.resolvedDensity(shownCount: cards.count)
            repairFrame(for: density, preserveSavedPosition: true)
        }

        if wantsPanel {
            if !panel.isVisible { show() }
        } else {
            if panel.isVisible { hide(savePosition: false) }
        }
    }

    private func repairFrame(
        for density: DesktopAssistantResolvedDensity,
        preserveSavedPosition: Bool
    ) {
        let targetSize = DesktopAssistantMetrics.stackSize(
            for: density,
            rowCount: max(1, cards.count),
            valueTexts: cards.map { $0.usageText(for: density) }
        )
        let screen = screenForSavedPosition() ?? panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let visible = screen.visibleFrame
        let origin: CGPoint
        if preserveSavedPosition, let position = preferences.position {
            let travelX = max(0, visible.width - targetSize.width)
            let travelY = max(0, visible.height - targetSize.height)
            origin = CGPoint(
                x: visible.minX + travelX * position.horizontalFraction,
                y: visible.minY + travelY * position.verticalFraction
            )
        } else {
            origin = CGPoint(
                x: visible.maxX - targetSize.width - 18,
                y: visible.maxY - targetSize.height - 18
            )
        }
        let proposed = NSRect(origin: origin, size: targetSize)
        let targetFrame = clamped(proposed, to: visible)
        guard !NSEqualRects(panel.frame, targetFrame) else { return }
        isApplyingFrame = true
        panel.setFrame(targetFrame, display: panel.isVisible)
        isApplyingFrame = false
    }

    private func saveCurrentPosition() {
        guard let screen = panel.screen ?? screenContaining(panel.frame) else { return }
        let visible = screen.visibleFrame
        let travelX = max(0, visible.width - panel.frame.width)
        let travelY = max(0, visible.height - panel.frame.height)
        let horizontal = travelX > 0 ? (panel.frame.minX - visible.minX) / travelX : 0.5
        let vertical = travelY > 0 ? (panel.frame.minY - visible.minY) / travelY : 0.5
        let position = DesktopAssistantPosition(
            displayIdentifier: displayIdentifier(for: screen),
            horizontalFraction: horizontal,
            verticalFraction: vertical
        )
        guard preferences.position != position else { return }
        preferences.position = position
        persist()
    }

    private func schedulePositionSave() {
        positionSaveTask?.cancel()
        positionSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.saveCurrentPosition()
            self?.positionSaveTask = nil
        }
    }

    private func screenForSavedPosition() -> NSScreen? {
        guard let identifier = preferences.position?.displayIdentifier else { return nil }
        return NSScreen.screens.first { displayIdentifier(for: $0) == identifier }
    }

    private func screenContaining(_ frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { lhs, rhs in
            lhs.visibleFrame.intersection(frame).area < rhs.visibleFrame.intersection(frame).area
        }
    }

    private func displayIdentifier(for screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value
    }

    private func clamped(_ frame: NSRect, to visible: NSRect) -> NSRect {
        var result = frame
        result.size.width = min(result.width, visible.width)
        result.size.height = min(result.height, visible.height)
        result.origin.x = min(max(result.minX, visible.minX), visible.maxX - result.width)
        result.origin.y = min(max(result.minY, visible.minY), visible.maxY - result.height)
        return result
    }

    private func persist() {
        preferences.save(to: preferenceStore)
    }
}

private extension DesktopAssistantDensity {
    func contextMenuTitle(language: AppLanguage) -> String {
        switch (language, self) {
        case (.english, .automatic): "Automatic"
        case (.english, .regular): "Regular"
        case (.english, .minimalist): "Minimalist"
        case (.simplifiedChinese, .automatic): "自动"
        case (.simplifiedChinese, .regular): "常规"
        case (.simplifiedChinese, .minimalist): "极简"
        }
    }
}

private extension DesktopAssistantPreferences.Keys {
    static let all: Set<String> = [
        isEnabled, isAlwaysOnTop, density, position, allowsUltraSmall, maximumShown, showsLowFirst,
    ]
}

private extension NSRect {
    var area: CGFloat {
        guard !isNull, !isInfinite else { return 0 }
        return max(0, width) * max(0, height)
    }
}
