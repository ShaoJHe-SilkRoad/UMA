import Foundation

/// What the agents read through the browser last found out about its helper,
/// so one notice in the main window speaks for all of them. Claude reports
/// through its own settings model; the others report here after
/// every read, whether or not Claude is used at all.
@MainActor
public final class SafariHelperHealth: ObservableObject {
    public static let shared = SafariHelperHealth()

    public enum Agent: String, CaseIterable, Sendable {
        case gemini
        case workBuddy
        case libTV
        case grok
        case jimeng

        var product: ProviderProductID {
            switch self {
            case .gemini: .gemini
            case .workBuddy: .workBuddy
            case .libTV: .libTV
            case .grok: .grok
            case .jimeng: .jimeng
            }
        }

        /// The site Safari must allow, as the notice names it.
        var site: String {
            switch self {
            case .gemini: "gemini.google.com"
            case .workBuddy: "workbuddy.cn"
            case .libTV: "liblib.art"
            case .grok: WebPageAgent.grok.site
            case .jimeng: WebPageAgent.jimeng.site
            }
        }
    }

    /// A problem with the helper or the extension, as opposed to one with the
    /// site (signed out) or a passing one (Safari closed, busy, slow page).
    public enum Issue: Equatable, Sendable {
        /// The extension did not answer: not ticked, not loaded, or missing.
        case extensionSilent
        /// The extension answered from another release of the helper.
        case oldExtension
        /// Safari has not allowed the extension on the agent's site.
        case siteAccess
    }

    /// What one read found: the helper worked, a helper problem, or nothing
    /// either way.
    public enum Outcome: Equatable, Sendable {
        case worked
        case issue(Issue)
        /// The helper worked, but the site asked to sign in.
        case signedOut
        /// The helper worked, but the page gave no figures.
        case answered
        case unknown
    }

    struct Entry: Equatable {
        let issue: Issue?
        let at: Date
        var signIn = UsageBrowserModel.Site.SignIn.unknown
    }

    /// A finding older than this no longer counts: the agent was turned off,
    /// or has not read since.
    static let freshFor: TimeInterval = 3_600

    @Published private(set) var entries: [Agent: Entry] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    func record(_ agent: Agent, _ outcome: Outcome) {
        switch outcome {
        case .worked: entries[agent] = Entry(issue: nil, at: now(), signIn: .signedIn)
        case .answered: entries[agent] = Entry(issue: nil, at: now())
        case let .issue(issue): entries[agent] = Entry(issue: issue, at: now())
        case .signedOut: entries[agent] = Entry(issue: nil, at: now(), signIn: .signedOut)
        case .unknown: break
        }
    }

    /// The browser was changed: what the other one's helper did says nothing.
    func forgetAll() { entries.removeAll() }

    /// Whether the agent's site is signed in, as its last read found.
    func signIn(_ agent: Agent) -> UsageBrowserModel.Site.SignIn {
        entries[agent]?.signIn ?? .unknown
    }

    /// Called by the readers, which run off the main actor.
    nonisolated static func report(_ agent: Agent, _ outcome: Outcome) {
        guard outcome != .unknown else { return }
        Task { @MainActor in shared.record(agent, outcome) }
    }

    /// The agents whose last read found this issue.
    public func agents(with issue: Issue) -> [Agent] {
        let cutoff = now().addingTimeInterval(-Self.freshFor)
        return Agent.allCases.filter { agent in
            guard let entry = entries[agent] else { return false }
            return entry.issue == issue && entry.at > cutoff
        }
    }

    public func has(_ issue: Issue) -> Bool { !agents(with: issue).isEmpty }

    /// Some agent other than Claude reads through Safari on this Mac.
    public var anyAgentReads: Bool {
        let cutoff = now().addingTimeInterval(-Self.freshFor)
        return entries.values.contains { $0.at > cutoff }
    }
}

extension GeminiBrowserReadError {
    var helperOutcome: SafariHelperHealth.Outcome {
        switch self {
        case .companionUnavailable: .issue(.extensionSilent)
        case .protocolMismatch: .issue(.oldExtension)
        case .permissionRequired: .issue(.siteAccess)
        // The extension answered; the problem is the site.
        case .signInRequired: .signedOut
        case .usageUnavailable, .tabUnavailable: .answered
        case .browserUnavailable, .busy, .timedOut, .cancelled: .unknown
        }
    }
}
