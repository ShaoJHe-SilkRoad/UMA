import AppKit
import CodexUsageUI
import Combine
import SwiftUI

enum MainWindowFramePolicy {
    /// The recommended working area.  This is content size, not the frame
    /// reported by AppKit (which also includes title-bar chrome).
    static let normalContentSize = NSSize(width: 1_040, height: 760)
    static let titlebarRecommendedOuterSize = NSSize(width: 1_040, height: 762)
    private static let visibleIntersection = NSSize(width: 120, height: 80)

    static func initialFrame(visibleFrames: [NSRect], outerSize: NSSize) -> NSRect {
        guard let visibleFrame = visibleFrames.first else {
            return NSRect(origin: .zero, size: outerSize)
        }

        let size = NSSize(
            width: min(outerSize.width, visibleFrame.width),
            height: min(outerSize.height, visibleFrame.height)
        )
        return NSRect(
            x: visibleFrame.midX - (size.width / 2),
            y: visibleFrame.midY - (size.height / 2),
            width: size.width,
            height: size.height
        )
    }

    static func titlebarToggleFrame(currentFrame: NSRect, visibleFrame: NSRect) -> NSRect {
        let recommended = initialFrame(visibleFrames: [visibleFrame], outerSize: titlebarRecommendedOuterSize)
        return isAppKitRoundedRecommendedFrame(currentFrame, recommended: recommended) ? visibleFrame : recommended
    }

    /// AppKit may round a half-point centered origin to the nearest rendered
    /// window coordinate. Treat only that bounded representation difference as
    /// the recommended frame, so the next titlebar double-click can fill the
    /// usable screen rather than repeating the recommendation.
    private static func isAppKitRoundedRecommendedFrame(_ frame: NSRect, recommended: NSRect) -> Bool {
        let roundingTolerance: CGFloat = 0.5
        return abs(frame.origin.x - recommended.origin.x) <= roundingTolerance
            && abs(frame.origin.y - recommended.origin.y) <= roundingTolerance
            && abs(frame.size.width - recommended.size.width) <= roundingTolerance
            && abs(frame.size.height - recommended.size.height) <= roundingTolerance
    }

    /// Returns nil when the restored frame is already a valid user choice.
    static func repairedFrame(
        for savedFrame: NSRect,
        visibleFrames: [NSRect],
        fallbackOuterSize: NSSize = normalContentSize
    ) -> NSRect? {
        guard !visibleFrames.isEmpty else { return nil }
        guard savedFrame.width > 0, savedFrame.height > 0 else {
            return initialFrame(visibleFrames: visibleFrames, outerSize: fallbackOuterSize)
        }

        let visibleFrame = visibleFrames.max { lhs, rhs in
            intersectionArea(lhs, savedFrame) < intersectionArea(rhs, savedFrame)
        }!
        let intersection = savedFrame.intersection(visibleFrame)
        let hasUsableIntersection = intersection.width >= visibleIntersection.width
            && intersection.height >= visibleIntersection.height
        let titlebar = NSRect(x: savedFrame.minX, y: savedFrame.maxY - 28, width: savedFrame.width, height: 28)
        let hasReachableTitlebar = titlebar.intersection(visibleFrame).width >= visibleIntersection.width
            && titlebar.intersection(visibleFrame).height >= 12
        let isOversized = savedFrame.width > visibleFrame.width * 1.05
            || savedFrame.height > visibleFrame.height * 1.05
        guard !hasUsableIntersection || !hasReachableTitlebar || isOversized else { return nil }

        let size = NSSize(
            width: min(savedFrame.width, visibleFrame.width),
            height: min(savedFrame.height, visibleFrame.height)
        )
        return NSRect(
            x: min(max(savedFrame.minX, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(savedFrame.minY, visibleFrame.minY), visibleFrame.maxY - size.height),
            width: size.width,
            height: size.height
        )
    }

    private static func intersectionArea(_ lhs: NSRect, _ rhs: NSRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return max(0, intersection.width) * max(0, intersection.height)
    }
}

enum MainWindowTitlebarDoubleClickPolicy {
    static func shouldHandle(
        clickCount: Int,
        isFullScreen: Bool,
        point: NSPoint,
        contentLayoutRect: NSRect,
        excludedControlFrames: [NSRect]
    ) -> Bool {
        clickCount == 2
            && !isFullScreen
            && point.y >= contentLayoutRect.maxY
            && !excludedControlFrames.contains(where: { $0.contains(point) })
    }
}

@MainActor
final class MainWindow: NSWindow, AUVTitlebarDoubleClickHandling {
    var titlebarBackgroundDoubleClick: (() -> Void)?
    var delegatedEventObserver: ((NSEvent) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 48,
           event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           let responder = firstResponder as? NSView,
           isPromptRouteControl(responder) {
            if event.modifierFlags.contains(.shift) {
                selectPreviousKeyView(nil)
            } else {
                selectNextKeyView(nil)
            }
            return
        }
        guard event.type == .leftMouseUp,
              event.window === self,
              MainWindowTitlebarDoubleClickPolicy.shouldHandle(
                clickCount: event.clickCount,
                isFullScreen: styleMask.contains(.fullScreen),
                point: event.locationInWindow,
                contentLayoutRect: contentLayoutRect,
                excludedControlFrames: standardWindowButtons.map { $0.convert($0.bounds, to: nil) }
              ),
              // The bar is drawn inside the title bar: a double-click on one
              // of its controls is that control's, not the title bar's.
              !isOnControl(event.locationInWindow)
        else {
            delegatedEventObserver?(event)
            super.sendEvent(event)
            return
        }
        titlebarBackgroundDoubleClick?()
    }

    private func isPromptRouteControl(_ view: NSView) -> Bool {
        let identifier = view.accessibilityIdentifier()
        guard identifier == "uma.main.navigation" || identifier == "uma.main.settings"
                || identifier.hasPrefix("uma.threados.prompt.role.")
                || identifier == "uma.threados.prompt.generate-copy" else { return false }
        func containsCopy(_ candidate: NSView) -> Bool {
            candidate.accessibilityIdentifier() == "uma.threados.prompt.generate-copy"
                || candidate.subviews.contains(where: containsCopy)
        }
        return contentView.map(containsCopy) ?? false
    }

    private func isOnControl(_ point: NSPoint) -> Bool {
        guard let contentView, let hit = contentView.hitTest(contentView.convert(point, from: nil)) else {
            return false
        }
        var view: NSView? = hit
        while let candidate = view, candidate !== contentView {
            if candidate is NSControl { return true }
            view = candidate.superview
        }
        return false
    }

    private var standardWindowButtons: [NSButton] {
        [.closeButton, .miniaturizeButton, .zoomButton].compactMap { standardWindowButton($0) }
    }
}

/// A window's content exists while it is of use: built when the window is
/// first shown, and let go some time after it closes. Kept behind a closed
/// window it held some 18 MB and was laid out again at every new reading.
@MainActor
final class WindowContentLifetime {
    /// Long enough that closing and opening again finds everything as it was.
    static let staysAfterClosing: Duration = .seconds(30)

    private weak var window: NSWindow?
    private let staysAfterClosing: Duration
    private var make: (() -> NSViewController)?
    /// Whether closing would lose something, such as a prompt being written.
    private var mustStay: () -> Bool = { false }
    nonisolated(unsafe) private var observer: NSObjectProtocol?
    private var release: Task<Void, Never>?
    private(set) var isInstalled = false

    init(window: NSWindow, staysAfterClosing: Duration = WindowContentLifetime.staysAfterClosing) {
        self.window = window
        self.staysAfterClosing = staysAfterClosing
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowWillClose() }
        }
    }

    deinit {
        release?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func setContent(mustStay: @escaping () -> Bool = { false }, _ make: @escaping () -> NSViewController) {
        self.make = make
        self.mustStay = mustStay
        if window?.isVisible == true { install() }
    }

    /// Called before the window is shown.
    func install() {
        release?.cancel()
        release = nil
        guard !isInstalled, let window, let make else { return }
        // A hosting controller sizes the window to its content as it is
        // installed; the frame belongs to the person.
        let frame = window.frame
        window.contentViewController = make()
        window.setFrame(frame, display: false)
        isInstalled = true
    }

    func tearDown() {
        release?.cancel()
        release = nil
        make = nil
        isInstalled = false
    }

    private func windowWillClose() {
        guard isInstalled else { return }
        release?.cancel()
        release = Task { [weak self, staysAfterClosing] in
            try? await Task.sleep(for: staysAfterClosing)
            guard !Task.isCancelled else { return }
            self?.letGo()
        }
    }

    private func letGo() {
        release = nil
        guard isInstalled, make != nil, let window, !window.isVisible, !window.isMiniaturized, !mustStay() else { return }
        let frame = window.frame
        window.contentViewController = NSViewController(view: NSView())
        window.setFrame(frame, display: false)
        isInstalled = false
        // Its views go with this turn of the loop, and their pictures with
        // them; the screen is told so now, and not when it is next opened.
        Task {
            try? await Task.sleep(for: .seconds(1))
            AUVThemeMemory.tidy()
            window.displayIfNeeded()
            CATransaction.flush()
        }
    }
}

private extension NSViewController {
    convenience init(view: NSView) {
        self.init(nibName: nil, bundle: nil)
        self.view = view
    }
}

struct MainWindowGeometrySnapshot: Equatable {
    let frame: NSRect
    let contentRect: NSRect
    let minimumOuterSize: NSSize
    let isZoomed: Bool
    let isFullScreen: Bool
    let backingScaleFactor: Double
}

@MainActor
final class MainWindowController: NSWindowController {
    private enum Layout {
        // With the compact toolbar AppKit raises this to 528 pt tall.
        static let minimumOuterSize = NSSize(width: 760, height: 520)
        static let autosaveName = "UMA014.MainWindow"
    }

    private var attachedStore: UsageStore?
    private let navigation = MainSurfaceNavigationState()
    private let sectoriumStoreLifetime = MainSectoriumStoreLifetime()
    private let content: WindowContentLifetime

    init(
        autosaveName: String = Layout.autosaveName,
        restoresSavedFrame: Bool = true,
        contentStaysAfterClosing: Duration = WindowContentLifetime.staysAfterClosing
    ) {
        let window = MainWindow(
            contentRect: NSRect(origin: .zero, size: MainWindowFramePolicy.normalContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AUV"
        // The bar is drawn beside the traffic lights, in the window's colour.
        AUVWindowChrome.unify(window)
        window.minSize = Layout.minimumOuterSize
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        let restoredSavedFrame = restoresSavedFrame && window.setFrameUsingName(autosaveName)
        if restoresSavedFrame {
            window.setFrameAutosaveName(autosaveName)
        }
        if !restoredSavedFrame {
            window.setFrame(
                MainWindowFramePolicy.initialFrame(
                    visibleFrames: NSScreen.screens.map(\.visibleFrame),
                    outerSize: window.frameRect(
                        forContentRect: NSRect(
                            origin: .zero,
                            size: MainWindowFramePolicy.normalContentSize
                        )
                    ).size
                ),
                display: false
            )
        }
        // The starting host may negotiate its minimum content size as it is
        // installed. Keep the selected default or restored outer frame intact
        // before the ready host replaces it during attachment.
        let frameBeforeStartingHost = window.frame
        window.contentViewController = AUVWindowChrome.adopt(NSHostingController(
            rootView: NativeShellStartingView(title: "AUV")
        ))
        window.setFrame(frameBeforeStartingHost, display: false)
        content = WindowContentLifetime(window: window, staysAfterClosing: contentStaysAfterClosing)
        super.init(window: window)
        window.titlebarBackgroundDoubleClick = { [weak self, weak window] in
            guard let self, let window else { return }
            self.toggleTitlebarFrame(window)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func attach(
        store: UsageStore,
        openSettings: @escaping () -> Void,
        scanAll: @escaping () -> Void,
        refreshAll: @escaping () -> Void,
        connectCodex: @escaping () -> Void,
        disconnectCodex: @escaping () -> Void,
        claudeControlState: @escaping () -> ClaudeAgentControlState,
        connectClaude: @escaping () -> Void,
        accuracySyncClaude: @escaping () -> Void,
        hesectoriumStore: HESectoriumStore? = nil,
        promptClipboard: (any ThreadOSSettingsClipboard)? = nil,
        promptPreferences: ApplicationPreferences = .production,
        appStorageDefaults: UserDefaults = .standard,
        claudeSettings: ClaudeBrowserSettingsModel? = nil,
        geminiSettings: GeminiSettingsModel? = nil,
        antigravitySettings: AntigravitySettingsModel? = nil
    ) {
        guard attachedStore == nil else { return }
        attachedStore = store
        let root = MainWindowRootView(
            store: store,
            navigation: navigation,
            openSettings: openSettings,
            scanAll: scanAll,
            refreshAll: refreshAll,
            connectCodex: connectCodex,
            disconnectCodex: disconnectCodex,
            claudeControlState: claudeControlState,
            connectClaude: connectClaude,
            accuracySyncClaude: accuracySyncClaude,
            hesectoriumStore: hesectoriumStore,
            promptClipboard: promptClipboard,
            promptPreferences: promptPreferences,
            claudeSettings: claudeSettings,
            geminiSettings: geminiSettings,
            antigravitySettings: antigravitySettings,
            sectoriumStoreLifetime: sectoriumStoreLifetime
        )
        // Only the Agents page can go: the others hold what is being typed.
        content.setContent(mustStay: { [navigation] in navigation.destination != .agents }) {
            if appStorageDefaults === UserDefaults.standard {
                // Preserve the production hosting type and its existing diagnostics.
                AUVWindowChrome.adopt(NSHostingController(rootView: root))
            } else {
                AUVWindowChrome.adopt(NSHostingController(
                    rootView: root.defaultAppStorage(appStorageDefaults)
                ))
            }
        }
    }

    func showAgent(_ providerID: ProviderProductID) {
        navigation.destination = .agents
        navigation.selectedAgent = providerID
        showCanonicalWindow()
    }

    func showDestination(_ destination: MainSurfaceDestination) {
        navigation.destination = destination
        showCanonicalWindow()
    }

    func showCanonicalWindow() {
        guard let window else { return }
        repairFrameIfNeeded(window)
        content.install()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func tearDown() {
        content.tearDown()
        window?.orderOut(nil)
        window?.contentViewController = nil
        close()
    }

    func closeCanonicalWindow() {
        window?.close()
    }

    var windowIdentityForTesting: ObjectIdentifier? {
        window.map(ObjectIdentifier.init)
    }

    var attachedStoreIdentityForTesting: ObjectIdentifier? {
        attachedStore.map(ObjectIdentifier.init)
    }

    var isVisibleForTesting: Bool { window?.isVisible == true }

    /// Where the window will be, on a screen that is there.
    var comingFrame: NSRect? {
        guard let window else { return nil }
        repairFrameIfNeeded(window)
        return window.frame
    }

    var selectedAgentForTesting: ProviderProductID { navigation.selectedAgent }

    var destinationForTesting: MainSurfaceDestination { navigation.destination }

    var hasReadyContentForTesting: Bool {
        attachedStore != nil
            && window?.contentViewController is NSHostingController<MainWindowRootView>
    }

    var frameForTesting: NSRect? { window?.frame }

    private func toggleTitlebarFrame(_ window: NSWindow) {
        let visibleFrame = window.screen?.visibleFrame ?? window.frame
        window.setFrame(MainWindowFramePolicy.titlebarToggleFrame(currentFrame: window.frame, visibleFrame: visibleFrame), display: true)
    }

    /// Read-only native-window facts for focused lifecycle tests and bounded
    /// diagnostics.  It does not alter frame autosave or user preferences.
    var geometryForTesting: MainWindowGeometrySnapshot? {
        guard let window else { return nil }
        return MainWindowGeometrySnapshot(
            frame: window.frame,
            contentRect: window.contentRect(forFrameRect: window.frame),
            minimumOuterSize: window.minSize,
            isZoomed: window.isZoomed,
            isFullScreen: window.styleMask.contains(.fullScreen),
            backingScaleFactor: window.backingScaleFactor
        )
    }

    private func repairFrameIfNeeded(_ window: NSWindow) {
        guard let repairedFrame = MainWindowFramePolicy.repairedFrame(
            for: window.frame,
            visibleFrames: NSScreen.screens.map(\.visibleFrame),
            fallbackOuterSize: window.frameRect(
                forContentRect: NSRect(
                    origin: .zero,
                    size: MainWindowFramePolicy.normalContentSize
                )
            ).size
        ) else { return }
        window.setFrame(repairedFrame, display: false)
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    enum Layout {
        static let defaultFrame = NSRect(x: 0, y: 0, width: 640, height: 460)
        static let minimumSize = NSSize(width: 560, height: 400)
        static let autosaveName = "UMA014.SettingsWindow"
    }

    private var attachedStore: UsageStore?
    private var preferences: ApplicationPreferences?
    private let navigation = GlobalSettingsNavigationState()
    private let content: WindowContentLifetime

    init(
        autosaveName: String = Layout.autosaveName,
        contentStaysAfterClosing: Duration = WindowContentLifetime.staysAfterClosing
    ) {
        let window = NSWindow(
            contentRect: Layout.defaultFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AUV Settings"
        AUVWindowChrome.unify(window)
        window.minSize = Layout.minimumSize
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.setFrameUsingName(autosaveName)
        window.setFrameAutosaveName(autosaveName)
        // Installing a hosting controller sizes the window to its content,
        // and the autosave name then records that size: the starting view
        // collapsed the window to its minimum, or below it before the window
        // was shown (released builds saved 32 x 76). Keep the frame across
        // it, as the main window does.
        let frameBeforeStartingHost = window.frame
        window.contentViewController = Self.hostingController(
            rootView: NativeShellStartingView(title: "Settings")
        )
        window.setFrame(frameBeforeStartingHost, display: false)
        content = WindowContentLifetime(window: window, staysAfterClosing: contentStaysAfterClosing)
        super.init(window: window)
        // The window controller applies the saved frame once more, without
        // the minimum that `setFrameUsingName` enforces, so this is where an
        // undersized saved frame is corrected; the correction is then saved.
        window.setFrame(
            Self.restorableFrame(
                window.frame,
                minimum: Layout.minimumSize,
                fallback: window.frameRect(forContentRect: Layout.defaultFrame)
            ),
            display: false
        )
    }

    /// A restored frame smaller than the minimum is one the window was
    /// forced into, never one a user chose, since `minSize` stops a user
    /// going smaller. `NSWindowController` restores it as saved, so the
    /// installed 0.17.7 brought back its 32 x 76 frame on every launch. Such a frame is
    /// replaced by the default size, kept at the saved position.
    static func restorableFrame(_ frame: NSRect, minimum: NSSize, fallback: NSRect) -> NSRect {
        guard frame.width < minimum.width || frame.height < minimum.height else { return frame }
        return NSRect(
            x: frame.minX,
            y: frame.maxY - fallback.height,
            width: fallback.width,
            height: fallback.height
        )
    }

    /// The window's size belongs to the user. Without this the hosting
    /// controller resized it to each pane's ideal size, so opening Privacy &
    /// Data grew the window from 640 x 460 to 1055 x 576, and it stayed.
    private static func hostingController<Content: View>(
        rootView: Content
    ) -> NSHostingController<Content> {
        let controller = AUVWindowChrome.adopt(NSHostingController(rootView: rootView))
        controller.sizingOptions = []
        return controller
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func attach(
        store: UsageStore,
        preferences: ApplicationPreferences,
        dataPaths: ApplicationDataPaths = .current(),
        geminiSettings: GeminiSettingsModel? = nil,
        antigravitySettings: AntigravitySettingsModel? = nil
    ) {
        guard attachedStore == nil else { return }
        attachedStore = store
        self.preferences = preferences
        content.setContent { [navigation] in
            Self.hostingController(
                rootView: SettingsWindowRootView(
                    preferences: preferences,
                    store: store,
                    navigation: navigation,
                    dataPaths: dataPaths,
                    geminiSettings: geminiSettings,
                    antigravitySettings: antigravitySettings
                )
            )
        }
    }

    func showCanonicalWindow() {
        guard let window else { return }
        repairFrameIfNeeded(window)
        content.install()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func tearDown() {
        content.tearDown()
        window?.orderOut(nil)
        window?.contentViewController = nil
        close()
    }

    func closeCanonicalWindow() {
        window?.close()
    }

    var windowIdentityForTesting: ObjectIdentifier? {
        window.map(ObjectIdentifier.init)
    }

    var attachedStoreIdentityForTesting: ObjectIdentifier? {
        attachedStore.map(ObjectIdentifier.init)
    }

    var isVisibleForTesting: Bool { window?.isVisible == true }

    var selectedPaneForTesting: GlobalSettingsPane { navigation.pane }

    var hasReadyContentForTesting: Bool {
        attachedStore != nil
            && preferences != nil
            && window?.contentViewController is NSHostingController<SettingsWindowRootView>
    }

    func selectPaneForTesting(_ pane: GlobalSettingsPane) {
        navigation.pane = pane
    }

    private func repairFrameIfNeeded(_ window: NSWindow) {
        let intersectsVisibleScreen = NSScreen.screens.contains { screen in
            window.frame.intersection(screen.visibleFrame).width >= 120
                && window.frame.intersection(screen.visibleFrame).height >= 80
        }
        guard !intersectsVisibleScreen else { return }
        window.setFrame(Layout.defaultFrame, display: false)
        window.center()
    }
}

/// The theme editor: a window of its own, beside whatever it changes.
@MainActor
final class ThemeEditorWindowController: NSWindowController {
    static let size = NSSize(width: 1020, height: 700), minimum = NSSize(width: 880, height: 520)
    private let content: WindowContentLifetime
    private var languageObserver: AnyCancellable?

    init(autosaveName: String = "AUV.ThemeEditorWindow", contentStaysAfterClosing: Duration = WindowContentLifetime.staysAfterClosing) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
        window.contentMinSize = Self.minimum
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()
        window.setFrameUsingName(autosaveName)
        window.setFrameAutosaveName(autosaveName)
        // Its pictures go soon after it closes.
        content = WindowContentLifetime(window: window, staysAfterClosing: contentStaysAfterClosing)
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func attach(store: UsageStore) {
        languageObserver = store.$language.removeDuplicates().sink { [weak self] in self?.window?.title = AUVThemeEditorSurface.title($0) }
        content.setContent { [weak store] in
            guard let store else { return NSViewController() }
            let controller = NSHostingController(rootView: AUVThemeEditorSurface(language: store.language, languages: store.$language.eraseToAnyPublisher()))
            controller.sizingOptions = []
            return controller
        }
    }

    func show() {
        content.install()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func tearDown() {
        languageObserver = nil
        content.tearDown()
        window?.orderOut(nil)
        window?.contentViewController = nil
        close()
    }
}

/// The setup guide's own window: narrow, at the right of the screen, so that
/// what it asks for in the browser stays in sight beside it.
@MainActor
final class SetupGuideWindowController: NSWindowController, NSWindowDelegate {
    private var guide: AUVSetupGuide?
    private var observers: [AnyCancellable] = []

    init() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: AUVSetupGuideView.size), styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        Self.dress(window)
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static func dress(_ window: NSWindow) {
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
    }

    func attach(guide: AUVSetupGuide, store: UsageStore) {
        self.guide = guide
        observers = [
            store.$language.removeDuplicates().sink { [weak self] in self?.window?.title = AUVSetupGuideView.title($0) },
            // Above the browser only while the person has something to do there.
            guide.$staysInFront.removeDuplicates().sink { [weak self] in self?.window?.level = $0 ? .floating : .normal },
        ]
        contentStore = store
    }
    private weak var contentStore: UsageStore?

    func show() {
        guard let window, let guide, let contentStore else { return }
        if window.contentView is NSHostingView<AUVSetupGuideView> == false {
            // The head runs under the title bar.
            let view = NSHostingView(rootView: AUVSetupGuideView(guide: guide, store: contentStore))
            view.sizingOptions = []
            view.safeAreaRegions = []
            window.contentView = view
            window.setContentSize(AUVSetupGuideView.size)
        }
        if !window.isVisible, let screen = (window.screen ?? NSScreen.main)?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: screen.maxX - window.frame.width - 24, y: screen.midY - window.frame.height / 2))
        }
        window.alphaValue = 1
        guide.open()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The guide's window grows to where the main one will be, which then
    /// comes up beneath it as it fades.
    func growInto(_ frame: NSRect?, then arrived: @escaping @MainActor () -> Void) {
        guard let window, let guide, let frame, window.isVisible, !window.isMiniaturized,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window?.close()
            return arrived()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.6
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            window.animator().setFrame(frame, display: true)
        } completionHandler: {
            MainActor.assumeIsolated {
                window.level = .floating
                guide.close()
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    window.animator().alphaValue = 0
                } completionHandler: {
                    MainActor.assumeIsolated {
                        window.level = .normal
                        window.close()
                        arrived()
                    }
                }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        guide?.close()
        // Its page goes with it; the next opening makes a new one.
        DispatchQueue.main.async { [weak window] in
            MainActor.assumeIsolated { if window?.isVisible == false { window?.contentView = NSView() } }
        }
    }

    func tearDown() {
        observers = []
        close()
        window?.contentView = nil
        guide = nil
    }
}

struct NativeShellStartingView: View {
    let title: String

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("\(title) is starting…")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
