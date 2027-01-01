import ClaudeBrowserBridgeProtocol
import ClaudeSafariHostIPC
import Foundation

/// The agents whose usage is a few figures on one web page, read through the
/// Safari Bridge by one shared reader, connector and settings model.
public enum WebPageAgent: String, CaseIterable, Sendable {
    case grok
    case jimeng

    var providerID: AgentConnectorID {
        switch self {
        case .grok: AgentPreferenceRecord.grokProviderID
        case .jimeng: AgentPreferenceRecord.jimengProviderID
        }
    }

    var connectorID: AgentConnectorID {
        switch self {
        case .grok: AgentConnectorID(rawValue: "grok.browserUsage")!
        case .jimeng: AgentConnectorID(rawValue: "jimeng.browserCredits")!
        }
    }

    public var productID: ProviderProductID {
        switch self {
        case .grok: .grok
        case .jimeng: .jimeng
        }
    }

    var helperAgent: SafariHelperHealth.Agent {
        switch self {
        case .grok: .grok
        case .jimeng: .jimeng
        }
    }

    /// The official page AUV reads, and opens for the person to sign in.
    var pageURL: URL {
        switch self {
        case .grok: GrokBrowserContract.officialUsageURL
        case .jimeng: JimengBrowserContract.officialUsageURL
        }
    }

    var site: String { pageURL.host()! }

    /// Both cards from made-up readings, through the code that makes real ones.
    public static func sampleCards(language: AppLanguage, now: Date) -> [SharedUsageCardPresentation] {
        let time = ISO8601DateFormatter()
        let grok = GrokBrowserObservation(
            bucket: .init(period: .monthly, usedPercentage: 42.4, resetAt: time.string(from: now + 12 * 86_400)),
            observedAt: time.string(from: now)
        )
        let jimeng = JimengBrowserObservation(remainingCredits: 12_000, observedAt: time.string(from: now))
        return [
            WebPageUsageConnector.makeSnapshot(grok, capturedAt: now),
            WebPageUsageConnector.makeSnapshot(jimeng, capturedAt: now),
        ].compactMap { $0 }.map {
            SharedUsagePresentationPolicy.makeCard(snapshot: $0, previous: nil, language: language, now: now)
        }
    }

    init?(providerID: AgentConnectorID) {
        guard let agent = Self.allCases.first(where: { $0.providerID == providerID }) else { return nil }
        self = agent
    }
}

/// What a page's figures become on the card: share windows, or a balance of
/// credits.
enum WebPageReading: Equatable, Sendable {
    case windows([AgentRateLimitWindow])
    case credits(CreditBalance)
}

/// An observation the shared reader and connector can carry to a card.
protocol WebPageObservation: BrowserPageObservation {
    static var agent: WebPageAgent { get }
    static var countsCredits: Bool { get }
    /// What the connector's privacy list names besides the plan and times.
    static var fields: Set<String> { get }

    static func envelope(in response: ClaudeSafariHostIPCResponse) -> BrowserPageEnvelope<Self>?
    /// Nil when nothing usable was read.
    func reading(observedAt: Date) -> WebPageReading?
}

extension GrokBrowserObservation: WebPageObservation {
    static let agent = WebPageAgent.grok
    static let countsCredits = false
    static let fields: Set<String> = ["bucketID", "usedPercent", "bucketResetAt"]

    static func envelope(in response: ClaudeSafariHostIPCResponse) -> GrokBrowserObservationEnvelope? {
        response.grokObservation
    }

    /// One pool, weekly on some plans and monthly on others. The page gives
    /// the day of the reset and no hour, which arrives as that day's start in
    /// UTC. Once the day has begun it can't be told whether the reset has
    /// come, so no time is shown rather than one that looks passed.
    func reading(observedAt: Date) -> WebPageReading? {
        let windows = buckets.map { bucket in
            AgentRateLimitWindow(
                id: bucket.bucketID,
                kind: bucket.period == .weekly ? .sevenDay : .other,
                displayLabel: bucket.period == .weekly ? nil : "30D",
                usedPercent: bucket.usedPercentage,
                isUnlimited: false,
                resetsAt: bucket.resetAt.flatMap(WebPageTime.date).flatMap { $0 > observedAt ? $0 : nil }
            )
        }
        return windows.isEmpty ? nil : .windows(windows)
    }
}

extension CreditPoolIdentity {
    /// The credits of a Jimeng account.
    public static let jimengCredits = CreditPoolIdentity(rawValue: "jimeng.credits")!
}

extension CreditScope {
    public static let jimeng = CreditScope(kind: .other, poolIdentity: .jimengCredits)!
}

extension JimengBrowserObservation: WebPageObservation {
    static let agent = WebPageAgent.jimeng
    static let countsCredits = true
    static let fields: Set<String> = ["remainingCredits"]

    static func envelope(in response: ClaudeSafariHostIPCResponse) -> JimengBrowserObservationEnvelope? {
        response.jimengObservation
    }

    /// The page shows what is left, and neither a total nor a reset.
    func reading(observedAt: Date) -> WebPageReading? {
        guard let left = buckets.first?.remainingCredits, left.isFinite, left >= 0,
              let remaining = Decimal(string: String(left), locale: Locale(identifier: "en_US_POSIX")),
              let balance = try? CreditBalance(
                  validatingDecimalRemaining: remaining,
                  used: nil,
                  total: nil,
                  scope: .jimeng,
                  planTier: .personal,
                  nextExpiryAt: nil,
                  observedAt: observedAt,
                  provenance: .authenticatedAccountWeb(observedAt: observedAt)
              )
        else { return nil }
        return .credits(balance)
    }
}

enum WebPageTime {
    static func date(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}
