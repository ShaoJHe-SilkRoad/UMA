import Foundation

/// The pages of the setup guide, in order. Which page is shown is the person's
/// choice; what is done follows from what is true now. So a page done before is
/// never done again, and every page that was reached can be looked at and
/// changed at any time.
enum AUVSetupPage: Int, CaseIterable, Sendable, Comparable {
    /// Which agents, and which browser.
    case choose
    /// What AUV reads and keeps, and what it answers for. Nothing is turned on
    /// before the person has agreed.
    case privacy
    /// How AUV should look; the guide goes on in that look.
    case look
    /// AUV's extension in the browser.
    case browser
    /// Each site: allowed, signed in, read.
    case sites
    case done

    static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }
}

/// What the browser's page shows: the one thing that is missing.
enum AUVSetupBrowserState: Equatable, Sendable {
    /// AUV is putting its helper in place, or asking the browser.
    case preparing
    /// That took too long.
    case stuck
    case helperFailed(ClaudeSafariBridgeInstallError)
    /// AUV has to be in Applications first.
    case moveToApplications
    case chromeMissing
    /// Safari: tick the extension. Chrome: add it.
    case turnOn
    /// The browser doesn't list the extension, or never starts it.
    case reopen
    /// Safari still doesn't after it was opened again.
    case reinstall
    case ready
}

/// What AUV sees, without any history.
struct AUVSetupFacts: Equatable, Sendable {
    enum Helper: Equatable, Sendable {
        case ready, missing, working, notInApplications
        case failed(ClaudeSafariBridgeInstallError)
    }

    enum Extension: Equatable, Sendable {
        case on, off
        /// Safari doesn't list it, or lists it and never starts it.
        case asleep
        /// The browser hasn't said yet.
        case unknown
    }

    enum Site: Equatable, Sendable {
        case waiting, needsAccess, needsSignIn, read
        /// It answered, but brought no figures.
        case later
    }

    struct SiteFact: Equatable, Sendable {
        let agent: ProviderProductID
        var state: Site
    }

    var browser: UsageBrowser = .safari
    var chromeInstalled = true
    /// Since when the browser has been open; nil while it is closed.
    var browserSince: Date? = .distantPast
    var helper: Helper = .ready
    var companion: Extension = .on
    var sites: [SiteFact] = []

    /// A site that has been read proves the extension works.
    var works: Bool { sites.contains { $0.state == .read || $0.state == .needsSignIn } }
}

extension AUVSetupBrowserState {
    /// How long each answer has stood, and what was tried already.
    struct History: Equatable, Sendable {
        /// Since the helper began to be put in place.
        var preparing: TimeInterval = 0
        /// Since the browser last gave the same answer.
        var answer: TimeInterval = 0
        var reopened = false
        /// The person says it is ticked; believed only while Safari is silent.
        var vouched = false
    }

    /// The helper is in place within seconds; this long means it won't be.
    static let preparingLimit: TimeInterval = 25
    /// Safari takes a moment to find a helper just installed.
    static let findingLimit: TimeInterval = 6
    static let answerLimit: TimeInterval = 4

    static func of(_ facts: AUVSetupFacts, _ history: History = History()) -> Self {
        if facts.browser == .chrome, !facts.chromeInstalled { return .chromeMissing }
        switch facts.helper {
        case .notInApplications: return .moveToApplications
        case let .failed(error): return .helperFailed(error)
        case .missing, .working: return history.preparing >= preparingLimit ? .stuck : .preparing
        case .ready: break
        }
        // Safari's own word that it is unticked counts for more than a read before.
        if facts.works, facts.browser == .chrome || facts.companion != .off { return .ready }
        switch facts.companion {
        case .on: return .ready
        case .off: return .turnOn
        case .unknown:
            if history.vouched { return .ready }
            return history.answer >= answerLimit ? .turnOn : .preparing
        case .asleep:
            if history.answer < findingLimit { return .preparing }
            if !history.reopened { return .reopen }
            // Chrome opened again and still nothing: it isn't there any more.
            return facts.browser == .safari ? .reinstall : .turnOn
        }
    }
}

/// What the guide may do, given by the running app; tests give their own.
@MainActor
struct AUVSetupActions {
    /// The privacy notice was agreed to. Until then AUV installs, starts and
    /// reads nothing.
    var agree: () -> Void = {}
    /// Not agreed to: what an earlier copy of AUV left in the browsers goes.
    var withdraw: () async -> Void = {}
    /// Looks which agents' apps are on this Mac.
    var lookAround: () async -> Void = {}
    /// Whether Antigravity, which has no web page, is on this Mac.
    var hasAntigravity: () -> Bool = { false }
    var alreadyOn: () -> Set<ProviderProductID> = { [] }
    var turnOn: (Set<ProviderProductID>) -> Void = { _ in }
    /// Not shown: no longer watched. Its settings stay.
    var turnOff: (Set<ProviderProductID>) -> Void = { _ in }
    /// AUV is in Applications and in use: its installer disk can go.
    var settleIn: () -> Void = {}
    var use: (UsageBrowser) -> Void = { _ in }
    var wear: (AUVLook) -> Void = { _ in }
    /// The Standard look, whatever an earlier copy of AUV wore.
    var wearPlain: () -> Void = {}
    var installHelper: () -> Void = {}
    /// Takes every copy of the helper away and installs it afresh.
    var reinstallHelper: () -> Void = {}
    /// Safari's Extensions settings, or the extension's page in Chrome's store.
    var openExtensionPage: () -> Void = {}
    var openByHand: () -> Void = {}
    /// Whether the browser quit and came back.
    var reopenBrowser: () async -> Bool = { true }
    var openSite: (ProviderProductID) -> Void = { _ in }
    var showBrowser: () -> Void = {}
    var read: (ProviderProductID) -> Void = { _ in }
    /// From now on only what a new read finds counts.
    var beginCheck: () -> Void = {}
    /// Asks again whether the extension is on.
    var look: () -> Void = {}
    var facts: () -> AUVSetupFacts = { AUVSetupFacts() }
    /// The welcome sound.
    var greet: () -> Void = {}
    /// The person is through: every agent is refreshed.
    var finish: () async -> Void = {}
}

@MainActor
public final class AUVSetupGuide: ObservableObject {
    /// The running app's own, for the places that lead to it.
    public static var current: AUVSetupGuide?
    /// Brings its window up.
    public var show: @MainActor () -> Void = {}

    /// The agents read from a web page, in the order they are offered.
    static let webAgents: [ProviderProductID] = [.claude, .gemini, .grok, .jimeng, .libTV, .workBuddy]

    @Published private(set) var page: AUVSetupPage = .choose
    @Published private(set) var browserState: AUVSetupBrowserState = .preparing
    /// The person has something to do in the browser, and reads here what.
    @Published public private(set) var staysInFront = false
    @Published private(set) var facts = AUVSetupFacts()
    @Published private(set) var offered: [ProviderProductID] = [.codex] + webAgents
    @Published var picked: Set<ProviderProductID> = []
    @Published var browser: UsageBrowser = .safari
    @Published private(set) var offersChrome = false
    /// The browser is being opened again.
    @Published private(set) var isReopening = false
    /// It didn't quit: it may be asking the person something.
    @Published private(set) var didNotQuit = false
    /// Safari never says whether the extension is ticked: the person may.
    @Published private(set) var asksThePerson = false
    /// The help under "Something wrong?".
    @Published var showsHelp = false
    /// The guide was left before it was through.
    @Published public private(set) var isUnfinished: Bool
    @Published public private(set) var isOpen = false
    /// The last button was pressed: a greeting, then AUV itself.
    @Published private(set) var isGreeting = false

    /// The agents AUV has on.
    private var on: Set<ProviderProductID> = []
    @Published private var started = false
    @Published private var agreed = false
    @Published private var lookChosen = false
    /// The browser was put off; its page can still be gone back to.
    @Published private(set) var leftOut = false
    /// The extension was seen at work. It stays so until something says no.
    @Published private var browserIsReady = false
    private var history = AUVSetupBrowserState.History()
    private var preparingSince = Date.distantPast, answerSince = Date.distantPast
    /// When the browser's page was last opened for the person.
    private var openedPageAt = Date.distantPast
    /// Asked for once each time the sites' page is come to.
    private var showedSites = false
    /// From when on it opens by itself, once, as soon as there is need.
    private var opensPageAt: Date?
    /// Since when something else than ready is seen from the sites' page.
    private var lostSince: Date?
    /// The browser the sites were last read through.
    private var checkedIn: UsageBrowser?
    private var enteredAt = Date.distantPast
    /// What the check found last; a site being read again keeps it meanwhile.
    private var found: [ProviderProductID: AUVSetupFacts.Site] = [:]
    private var lastReadAt: [ProviderProductID: Date] = [:]
    private var lastOpenedAt: [ProviderProductID: Date] = [:]
    private var lastLookAt = Date.distantPast
    private var clock: Task<Void, Never>?

    private let actions: AUVSetupActions
    private let defaults: UserDefaults
    private let now: () -> Date

    static let unfinishedKey = "AUVSetupGuideUnfinished.v1", shownKey = "AUVSetupGuideShown.v1",
               installKey = "AUVSetupGuideInstall.v1", pendingKey = "AUVSetupGuidePending.v1",
               agreedKey = "AUVPrivacyAgreed.v1", lookKey = "AUVSetupGuideLook.v1",
               /// The build AUV has just updated itself to.
               updatedKey = "AUVUpdatedToBuild.v1"
    /// A page that brought nothing by then has its own button.
    static let readWait: TimeInterval = 20
    /// A site not allowed yet says so at once and opens no page.
    static let askAgain: TimeInterval = 4
    static let lookAgain: TimeInterval = 2
    /// A page opened for the person is not opened again by the next click.
    static let openAgain: TimeInterval = 3
    /// How long a browser may take to come up.
    static let browserStarts: TimeInterval = 20
    /// A site's page stays open that long before a click opens another one.
    static let sitePageLasts: TimeInterval = 60
    /// Something missing this long, seen from the sites' page, leads back.
    static let lostWait: TimeInterval = 3

    init(actions: AUVSetupActions, offersChrome: Bool = false, browser: UsageBrowser = .safari,
         defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.actions = actions
        self.defaults = defaults
        self.now = now
        self.offersChrome = offersChrome
        self.browser = browser
        isUnfinished = defaults.bool(forKey: Self.unfinishedKey)
    }

    deinit { clock?.cancel() }

    /// Asked once at each launch, before any window: whether setting up comes
    /// first. It does on a Mac that has never seen the guide, and each time AUV
    /// is put into Applications anew, whatever an earlier copy left behind,
    /// until the person is through. Only AUV updating itself changes nothing.
    /// `added`: when the app was put there; nil for a copy elsewhere.
    static func comesFirst(build: String, added: Date?, defaults: UserDefaults) -> Bool {
        let last = defaults.string(forKey: installKey)
        let install = added.map { "\(build) \(Int($0.timeIntervalSince1970))" }
        if let install { defaults.set(install, forKey: installKey) }
        let isUpdate = defaults.string(forKey: updatedKey) == build
        defaults.removeObject(forKey: updatedKey)
        if isUpdate { return defaults.bool(forKey: pendingKey) }
        if !defaults.bool(forKey: shownKey) || (install != nil && install != last) {
            defaults.set(true, forKey: pendingKey)
            for key in [unfinishedKey, agreedKey, lookKey] { defaults.set(false, forKey: key) }
        }
        return defaults.bool(forKey: pendingKey)
    }

    public static func comesFirst(app: Bundle = .main, defaults: UserDefaults = .standard) -> Bool {
        let url = app.bundleURL.resolvingSymlinksInPath()
        let values = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey, .addedToDirectoryDateKey])
        let place = AUVInstallPlace.location(bundlePath: url.path, isOnReadOnlyVolume: values?.volumeIsReadOnly ?? false)
        return comesFirst(build: app.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?",
                          added: place == .applications ? values?.addedToDirectoryDate : nil, defaults: defaults)
    }

    /// The privacy notice has been agreed to in this installation.
    public static func hasAgreed(defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: agreedKey) }

    /// Setting up still comes before AUV's own windows.
    var isPending: Bool { defaults.bool(forKey: Self.pendingKey) }
    /// The person is through, or left it: AUV's own windows may come.
    public var ended: @MainActor () -> Void = {}

    /// At launch: from the first page on, or where the person was when AUV quit.
    public func welcome() {
        isWelcome = !isUnfinished
        show()
    }
    private var isWelcome = false
    private var isLeaving = false
    @Published private var triedAgain: Set<ProviderProductID> = []

    // MARK: Coming and going

    /// The window is up. Someone who left halfway goes on where they were.
    public func open() {
        guard !isOpen else { return }
        isOpen = true
        isGreeting = false
        defaults.set(true, forKey: Self.shownKey)
        on = actions.alreadyOn()
        leftOut = false
        lastReadAt = [:]
        lastOpenedAt = [:]
        triedAgain = []
        // Nothing of an earlier copy is taken for the person's choice, and
        // nothing is read for it meanwhile.
        if isWelcome {
            startsAnew()
        } else {
            picked = on
            started = !on.isEmpty
            agreed = defaults.bool(forKey: Self.agreedKey)
            // Someone who has AUV already has it looking as they like.
            lookChosen = isPending ? defaults.bool(forKey: Self.lookKey) : !on.isEmpty
        }
        isWelcome = false
        forgetBrowser()
        offer()
        facts = actions.facts()
        go(to: firstUndone)
        startClock()
        if agreed, !started { lookAround() }
    }

    private func lookAround() {
        Task {
            await actions.lookAround()
            offer()
        }
    }

    /// Every choice made in AUV goes; what was allowed in the browser stays.
    private func startsAnew() {
        actions.wearPlain()
        if !on.isEmpty { actions.turnOff(on) }
        on = []
        picked = []
        started = false
        agreed = false
        lookChosen = false
        for key in [Self.agreedKey, Self.lookKey] { defaults.set(false, forKey: key) }
    }

    /// "Start Over", on the first page.
    func startOver() {
        guard isOpen, canStartOver else { return }
        startsAnew()
        setUnfinished(true)
        // Left here, the next launch begins with the guide.
        defaults.set(true, forKey: Self.pendingKey)
        leftOut = false
        update()
    }
    var canStartOver: Bool { page == .choose && started }

    public func close() {
        guard isOpen else { return }
        isOpen = false
        showsHelp = false
        clock?.cancel()
        clock = nil
        if !isPending { ended() }
    }

    /// Antigravity is only of use where its own program is.
    private func offer() {
        offered = [.codex] + Self.webAgents + (actions.hasAntigravity() || on.contains(.antigravity) ? [.antigravity] : [])
    }

    func toggle(_ agent: ProviderProductID) {
        if picked.remove(agent) == nil { picked.insert(agent) }
    }

    // MARK: Going back and forth

    /// The pages this person has: with no agent of a web page, no browser.
    var pages: [AUVSetupPage] {
        picked.isEmpty || picked.contains(where: Self.webAgents.contains) ? AUVSetupPage.allCases
            : [.choose, .privacy, .look, .done]
    }

    func isDone(_ page: AUVSetupPage) -> Bool {
        switch page {
        case .choose: started && !picked.isEmpty
        case .privacy: agreed
        case .look: lookChosen
        case .browser: browserIsReady
        case .sites: browserIsReady && !facts.sites.isEmpty && facts.sites.allSatisfy { $0.state == .read }
        case .done: false
        }
    }

    /// Every page up to the first thing still to do, and none beyond it.
    func canGo(to page: AUVSetupPage) -> Bool {
        guard pages.contains(page), page != .done, !isGreeting, !isReopening else { return false }
        return pages.prefix { $0 < page }.allSatisfy(isDone)
    }

    private var firstUndone: AUVSetupPage {
        let next = pages.first { !isDone($0) } ?? .done
        if next == .browser, leftOut { return .done }
        // All read: that page has the button to start with.
        return next == .done && pages.contains(.sites) ? .sites : next
    }

    /// A page's name at the top.
    func visit(_ page: AUVSetupPage) {
        guard page != self.page, canGo(to: page) else { return }
        keepChoice()
        update()
        go(to: page)
    }

    var pageBefore: AUVSetupPage? {
        guard !isReopening else { return nil }
        return pages.last { $0 < page && canGo(to: $0) }
    }

    func back() {
        guard let before = pageBefore else { return }
        go(to: before)
    }

    /// "Continue": to the first thing still to do, whatever page this is.
    func proceed() {
        switch page {
        case .choose:
            guard !picked.isEmpty else { return }
            started = true
            keepChoice()
        case .privacy:
            let isFirst = !agreed
            defaults.set(true, forKey: Self.agreedKey)
            agreed = true
            if isFirst {
                actions.agree()
                apply()
                lookAround()
            }
        case .look:
            lookChosen = true
            defaults.set(true, forKey: Self.lookKey)
        case .browser:
            guard browserIsReady else { return }
        case .sites, .done: return finish()
        }
        update()
        go(to: firstUndone)
    }

    /// Leaving the first page by any way keeps what is ticked there.
    private func keepChoice() {
        guard page == .choose, started, agreed, !picked.isEmpty else { return }
        apply()
    }

    private func go(to next: AUVSetupPage) {
        let date = now()
        page = next
        enteredAt = date
        showsHelp = false
        didNotQuit = false
        lostSince = nil
        switch next {
        case .choose, .privacy, .done: break
        case .look, .browser:
            if next == .browser {
                leftOut = false
                opensPageAt = date
                if !browserIsReady { restartHistory(date) }
            }
            // Put in place while the person looks at the looks.
            if pages.contains(.browser) { prepare(date) }
        case .sites:
            showedSites = false
            enterSites(date)
        }
        update()
    }

    // MARK: The person's part

    /// What is ticked is what AUV shows, whatever it showed before.
    private func apply() {
        setUnfinished(true)
        if facts.browser != browser { forgetBrowser() }
        actions.use(browser)
        if picked != on {
            actions.turnOn(picked.subtracting(on))
            actions.turnOff(Set(offered).subtracting(picked))
        }
        for agent in on.subtracting(picked) { found[agent] = nil }
        on = picked
        actions.settleIn()
    }

    /// Worn at once, by the guide too.
    func wear(_ look: AUVLook) { actions.wear(look) }

    /// The other browser. What was done in this one stays as it is.
    func use(_ next: UsageBrowser) {
        guard next != browser, !isReopening else { return }
        browser = next
        guard page == .browser else { return }
        actions.use(next)
        forgetBrowser()
        restartHistory(now())
        // Not opened at once: it may be a click too many.
        opensPageAt = now() + 1.5
        update()
    }

    /// The button on the browser's page.
    func act() {
        guard page == .browser, !isReopening else { return }
        switch browserState {
        case .ready: proceed()
        case .turnOn:
            if asksThePerson {
                history.vouched = true
                update()
            } else {
                openPage()
            }
        case .reopen: reopen()
        case .reinstall:
            restartHistory(now())
            opensPageAt = now()
            actions.reinstallHelper()
            update()
        case .helperFailed, .stuck:
            preparingSince = now()
            actions.installHelper()
            update()
        case .chromeMissing: use(.safari)
        case .preparing, .moveToApplications: break
        }
    }

    /// The step's own page again, for someone who closed it.
    func openAgain() { if page == .browser, browserState == .turnOn { openPage() } }

    /// Where the sites are allowed comes up by itself when it isn't there yet:
    /// with the extension ticked from before, nothing has opened it, and
    /// neither has it survived a Safari that was closed.
    private func showSitesOnce(_ date: Date) {
        guard page == .sites, facts.browser == .safari, !showedSites, let since = facts.browserSince,
              facts.sites.contains(where: { $0.state == .needsAccess }) else { return }
        showedSites = true
        // Opened for the extension, it is still there. That may have been what
        // started Safari.
        guard openedPageAt.addingTimeInterval(Self.browserStarts) < since || openedPageAt == .distantPast else { return }
        openPage()
    }

    private func openPage() {
        guard now().timeIntervalSince(openedPageAt) >= Self.openAgain else { return }
        openedPageAt = now()
        actions.openExtensionPage()
    }

    /// Quits the browser and opens it again, then leads straight to where the
    /// extension is ticked.
    private func reopen() {
        isReopening = true
        didNotQuit = false
        Task {
            let done = await actions.reopenBrowser()
            isReopening = false
            guard isOpen, page == .browser else { return }
            didNotQuit = !done
            guard done else { return }
            history.reopened = true
            history.vouched = false
            answerSince = now()
            update()
            if browserState != .ready, facts.browser == .safari {
                opensPageAt = nil
                openedPageAt = now()
                actions.openExtensionPage()
            }
        }
    }

    func openByHand() { actions.openByHand() }

    /// A site's own button in the check.
    func help(_ agent: ProviderProductID) {
        if facts.sites.first(where: { $0.agent == agent })?.state == .needsAccess { return openPage() }
        if triesAgain(agent) {
            triedAgain.insert(agent)
            return readAnew([agent])
        }
        triedAgain.remove(agent)
        // The page is there already: the browser comes up, and no second page.
        guard now().timeIntervalSince(lastOpenedAt[agent] ?? .distantPast) >= Self.sitePageLasts else { return actions.showBrowser() }
        lastOpenedAt[agent] = now()
        actions.openSite(agent)
    }

    /// Without figures, and nothing known to be missing, a site is read once
    /// more before its page is offered.
    func triesAgain(_ agent: ProviderProductID) -> Bool {
        facts.sites.first { $0.agent == agent }?.state == .later && !triedAgain.contains(agent)
    }

    /// The person does not agree: nothing of AUV's stays in the browsers.
    func disagree(then quit: @escaping @MainActor () -> Void) {
        guard !agreed, !isLeaving else { return }
        isLeaving = true
        Task {
            await actions.withdraw()
            quit()
        }
    }

    /// The browser says the person is signed in there now. Until then no page
    /// is opened again: a read opens one, in front of someone signing in.
    /// Returns whether the guide has taken it.
    func signedIn(_ agent: ProviderProductID) -> Bool {
        guard isOpen, page == .sites, facts.sites.contains(where: { $0.agent == agent }) else { return false }
        guard found[agent] != .read else { return true }
        readAnew([agent])
        return true
    }

    /// The button at the top of the check: every site once more.
    func refreshAll() {
        guard page == .sites, isChecked else { return }
        readAnew(facts.sites.map(\.agent))
    }

    private func readAnew(_ agents: [ProviderProductID]) {
        for agent in agents {
            found[agent] = nil
            lastReadAt[agent] = now()
            actions.read(agent)
        }
        update()
    }

    /// Every site has said something.
    var isChecked: Bool { !facts.sites.contains { $0.state == .waiting } }

    /// The browser later. Its page stays one click away.
    func skip() {
        guard page == .browser, !isReopening else { return }
        leftOut = true
        go(to: .done)
    }

    /// Its window goes over into AUV's main one.
    public var leave: @MainActor () -> Void = {}
    static let greetingLasts: Duration = .milliseconds(1900)

    /// The last button: a greeting, then AUV's own windows may come.
    func finish() {
        defaults.set(false, forKey: Self.pendingKey)
        setUnfinished(false)
        guard !isGreeting else { return }
        isGreeting = true
        clock?.cancel()
        actions.greet()
        Task {
            await actions.finish()
        }
        Task {
            try? await Task.sleep(for: Self.greetingLasts)
            if isOpen { leave() }
        }
    }

    // MARK: Following what is true

    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(300))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    /// Once a second while the window is up.
    func tick() {
        guard started, agreed, !isGreeting, !isReopening else { return }
        let date = now()
        switch page {
        case .look, .browser, .sites:
            guard pages.contains(.browser) else { break }
            if date.timeIntervalSince(lastLookAt) >= Self.lookAgain { prepare(date) }
            if page == .sites {
                // A browser the person has closed stays closed.
                for site in facts.sites where site.state == .needsAccess && facts.browserSince != nil
                    && date.timeIntervalSince(lastReadAt[site.agent] ?? .distantPast) >= Self.askAgain {
                    lastReadAt[site.agent] = date
                    actions.read(site.agent)
                }
            }
        case .choose, .privacy, .done: break
        }
        update()
    }

    /// The helper is put in place, or the browser asked again.
    private func prepare(_ date: Date) {
        lastLookAt = date
        // Not taken the first time if AUV was busy just then.
        if actions.facts().helper == .missing { actions.installHelper() } else { actions.look() }
    }

    private func forgetBrowser() {
        browserIsReady = false
        browserState = .preparing
        history = .init()
        asksThePerson = false
        didNotQuit = false
        found = [:]
        checkedIn = nil
    }

    private func restartHistory(_ date: Date) {
        history = .init()
        preparingSince = date
        answerSince = date
    }

    /// What was read stays read; only what is missing is asked for.
    private func enterSites(_ date: Date) {
        if checkedIn != facts.browser {
            checkedIn = facts.browser
            found = [:]
            actions.beginCheck()
        }
        for index in facts.sites.indices {
            let agent = facts.sites[index].agent
            guard found[agent] != .read else { continue }
            found[agent] = nil
            facts.sites[index].state = .waiting
            lastReadAt[agent] = date
            actions.read(agent)
        }
    }

    func update() {
        let date = now()
        var facts = actions.facts()
        for index in facts.sites.indices {
            let agent = facts.sites[index].agent
            guard checkedIn == facts.browser else { facts.sites[index].state = .waiting; continue }
            if facts.sites[index].state != .waiting {
                found[agent] = facts.sites[index].state
            } else {
                if page == .sites, found[agent] == nil, date.timeIntervalSince(lastReadAt[agent] ?? enteredAt) >= Self.readWait { found[agent] = .later }
                facts.sites[index].state = found[agent] ?? .waiting
            }
        }
        if facts.companion != self.facts.companion { answerSince = date }
        if facts != self.facts { self.facts = facts }
        followBrowser(facts, date)
        showSitesOnce(date)
        showInFront()
    }

    private func followBrowser(_ facts: AUVSetupFacts, _ date: Date) {
        guard started, agreed, pages.contains(.browser) else { return }
        history.preparing = date.timeIntervalSince(preparingSince)
        history.answer = date.timeIntervalSince(answerSince)
        let state = AUVSetupBrowserState.of(facts, history), before = browserState
        if state != before { browserState = state }
        let asks = state == .turnOn && facts.companion == .unknown
        if asks != asksThePerson { asksThePerson = asks }
        if state == .ready { lostSince = nil; if !browserIsReady { browserIsReady = true; arrived() }; return }
        // Silence is no answer: only a clear one takes back what was seen.
        if browserIsReady {
            guard state != .preparing || facts.helper != .ready else { lostSince = nil; return }
            let since = lostSince ?? date
            lostSince = since
            guard date.timeIntervalSince(since) >= Self.lostWait else { return }
            browserIsReady = false
            if page == .sites { go(to: .browser) }
            return
        }
        guard page == .browser, state == .turnOn, let opensPageAt, date >= opensPageAt else { return }
        self.opensPageAt = nil
        openedPageAt = date
        actions.openExtensionPage()
    }

    /// Ticked, while the person was waiting for just that.
    private func arrived() {
        if page == .browser { go(to: .sites) }
    }

    /// Above the browser while the person has something to do there.
    private func showInFront() {
        let elsewhere = switch page {
        case .browser: [.turnOn, .reopen, .chromeMissing, .moveToApplications].contains(browserState)
        case .sites: facts.sites.contains { $0.state == .needsAccess }
        case .choose, .privacy, .look, .done: false
        }
        if staysInFront != elsewhere { staysInFront = elsewhere }
    }

    private func setUnfinished(_ value: Bool) {
        guard isUnfinished != value else { return }
        isUnfinished = value
        defaults.set(value, forKey: Self.unfinishedKey)
    }

    /// A given page, for pictures.
    func show(_ page: AUVSetupPage, _ state: AUVSetupBrowserState, _ facts: AUVSetupFacts, picked: Set<ProviderProductID> = [],
              showsHelp: Bool = false, isGreeting: Bool = false) {
        self.page = page
        self.facts = facts
        self.picked = picked
        self.showsHelp = showsHelp
        self.isGreeting = isGreeting
        browserState = state
        started = page > .choose
        agreed = page > .privacy
        lookChosen = page > .look
        browserIsReady = page > .browser || state == .ready
        enteredAt = now()
    }
}

extension AUVSetupGuide {
    /// One page of the guide with sample findings, for the isolated preview.
    /// It does nothing: no agent, browser or setting is touched.
    public static func preview(_ name: String, chrome: Bool, showsHelp: Bool = false) -> AUVSetupGuide {
        let defaults = UserDefaults(suiteName: "auv.setup-preview") ?? .standard
        let guide = AUVSetupGuide(actions: AUVSetupActions(), offersChrome: true, browser: chrome ? .chrome : .safari, defaults: defaults)
        func sites(_ claude: AUVSetupFacts.Site, _ gemini: AUVSetupFacts.Site, _ grok: AUVSetupFacts.Site) -> [AUVSetupFacts.SiteFact] {
            [.init(agent: .claude, state: claude), .init(agent: .gemini, state: gemini), .init(agent: .grok, state: grok)]
        }
        let new = sites(.waiting, .waiting, .waiting)
        let (page, state, found): (AUVSetupPage, AUVSetupBrowserState, [AUVSetupFacts.SiteFact]) = switch name {
        case "privacy": (.privacy, .preparing, [])
        case "look": (.look, .preparing, new)
        case "preparing": (.browser, .preparing, new)
        case "stuck": (.browser, .stuck, new)
        case "failed": (.browser, .helperFailed(.oldCopyInUse), new)
        case "move": (.browser, .moveToApplications, new)
        case "nochrome": (.browser, .chromeMissing, new)
        case "extension": (.browser, .turnOn, new)
        case "reopen", "noquit": (.browser, .reopen, new)
        case "reinstall": (.browser, .reinstall, new)
        case "ready": (.browser, .ready, new)
        case "allow": (.sites, .ready, sites(.needsAccess, .needsAccess, .needsAccess))
        case "checking": (.sites, .ready, sites(.read, .waiting, .waiting))
        case "check": (.sites, .ready, sites(.read, .needsSignIn, .needsAccess))
        case "read": (.sites, .ready, sites(.read, .read, .read))
        case "done", "later": (.done, .preparing, [])
        default: (.choose, .preparing, [])
        }
        guide.show(page, state, AUVSetupFacts(browser: chrome ? .chrome : .safari, sites: found), picked: [.codex, .claude, .gemini, .grok], showsHelp: showsHelp,
                   isGreeting: name == "greeting")
        guide.didNotQuit = name == "noquit"
        guide.leftOut = name == "later"
        return guide
    }
}
