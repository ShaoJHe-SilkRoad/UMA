import Foundation

/// What one provider's page gives, for providers whose observation is only a
/// few figures. Grok and Jimeng share the envelope, the decoder and the
/// reader through this.
public protocol BrowserPageObservation: Codable, Equatable, Sendable {
    static var provider: BrowserUsageProvider { get }
    /// Every key a bucket may and must carry.
    static var bucketKeys: Set<String> { get }
    static var requiredBucketKeys: Set<String> { get }

    var planLabel: String? { get }
    var observedAt: String { get }
    var extractorSchemaVersion: Int { get }
    var sourceLayoutVersion: Int { get }
    /// The reset times it carries, to be checked as dates.
    var resetTimes: [String] { get }
    /// Figures, buckets and plan word all within what this provider's page
    /// can show.
    var isWithinBounds: Bool { get }
}

extension BrowserPageObservation {
    public static var messageKind: String { "\(provider.rawValue)UsageObservation" }
    public static var sourceID: String { "\(provider.rawValue)-browser-usage" }
}

public struct BrowserPageEnvelope<Observation: BrowserPageObservation>: Codable, Equatable, Sendable {
    public let kind: String
    public let schemaVersion: Int
    public let sourceID: String
    public let browserFamily: ClaudeBrowserFamily
    public let routeState: ClaudeBrowserRouteState
    public let requestID: String
    public let observationID: String
    public let observation: Observation

    public init(
        observation: Observation,
        browserFamily: ClaudeBrowserFamily = .safari,
        kind: String = Observation.messageKind,
        schemaVersion: Int = 1,
        sourceID: String = Observation.sourceID,
        routeState: ClaudeBrowserRouteState = .verifiedUsage,
        requestID: String = UUID().uuidString.lowercased(),
        observationID: String = UUID().uuidString.lowercased()
    ) {
        self.kind = kind
        self.schemaVersion = schemaVersion
        self.sourceID = sourceID
        self.browserFamily = browserFamily
        self.routeState = routeState
        self.requestID = requestID
        self.observationID = observationID
        self.observation = observation
    }
}

// MARK: - Grok

public enum GrokBrowserContract {
    public static let officialUsageURL = URL(string: "https://grok.com/dashboard/usage")!
    public static let exactUsageHostPermission = "https://grok.com/dashboard/usage*"
}

/// The plan's included usage: one pool for Grok, Grok Bot and Grok Build,
/// weekly or monthly.
public struct GrokBrowserObservation: BrowserPageObservation {
    public enum Period: String, Codable, Sendable { case weekly, monthly }

    public struct Bucket: Codable, Equatable, Sendable {
        public let bucketID: String
        public let period: Period
        public let usedPercentage: Double
        public let resetAt: String?

        public init(period: Period, usedPercentage: Double, resetAt: String?) {
            bucketID = period.rawValue
            self.period = period
            self.usedPercentage = usedPercentage
            self.resetAt = resetAt
        }
    }

    public static let provider = BrowserUsageProvider.grok
    public static let requiredBucketKeys: Set<String> = ["bucketID", "period", "usedPercentage"]
    public static let bucketKeys = requiredBucketKeys.union(["resetAt"])

    public let buckets: [Bucket]
    public let planLabel: String?
    public let observedAt: String
    public let extractorSchemaVersion: Int
    public let sourceLayoutVersion: Int

    public init(bucket: Bucket, observedAt: String) {
        buckets = [bucket]
        planLabel = nil
        self.observedAt = observedAt
        extractorSchemaVersion = 1
        sourceLayoutVersion = 1
    }

    public var resetTimes: [String] { buckets.compactMap(\.resetAt) }
    public var isWithinBounds: Bool {
        // The page's plan word is never read.
        buckets.count == 1 && planLabel == nil && buckets.allSatisfy {
            $0.bucketID == $0.period.rawValue && $0.usedPercentage.isFinite && (0...100).contains($0.usedPercentage)
        }
    }
}

public typealias GrokBrowserObservationEnvelope = BrowserPageEnvelope<GrokBrowserObservation>

// MARK: - Jimeng

public enum JimengBrowserContract {
    public static let officialUsageURL = URL(string: "https://jimeng.jianying.com/ai-tool/home")!
    public static let exactUsageHostPermission = "https://jimeng.jianying.com/ai-tool/home*"
    public static let maximumCredits: Double = 100_000_000
}

/// The credits left in the home page's top bar.
public struct JimengBrowserObservation: BrowserPageObservation {
    public struct Bucket: Codable, Equatable, Sendable {
        public let bucketID: String
        public let remainingCredits: Double

        public init(remainingCredits: Double) {
            bucketID = "available"
            self.remainingCredits = remainingCredits
        }
    }

    public static let provider = BrowserUsageProvider.jimeng
    public static let requiredBucketKeys: Set<String> = ["bucketID", "remainingCredits"]
    public static let bucketKeys = requiredBucketKeys

    public let buckets: [Bucket]
    public let planLabel: String?
    public let observedAt: String
    public let extractorSchemaVersion: Int
    public let sourceLayoutVersion: Int

    public init(remainingCredits: Double, planLabel: String? = nil, observedAt: String) {
        buckets = [Bucket(remainingCredits: remainingCredits)]
        self.planLabel = planLabel
        self.observedAt = observedAt
        extractorSchemaVersion = 1
        sourceLayoutVersion = 1
    }

    public var resetTimes: [String] { [] }
    public var isWithinBounds: Bool {
        buckets.count == 1 && [nil, "free"].contains(planLabel) && buckets.allSatisfy {
            $0.bucketID == "available" && $0.remainingCredits.isFinite
                && (0...JimengBrowserContract.maximumCredits).contains($0.remainingCredits)
        }
    }
}

public typealias JimengBrowserObservationEnvelope = BrowserPageEnvelope<JimengBrowserObservation>

extension ClaudeBrowserTerminalPacket {
    /// Whose page result this packet carries; nil when none.
    public var observedProvider: BrowserUsageProvider? {
        if observation != nil { return .claude }
        if geminiObservation != nil { return .gemini }
        if workbuddyObservation != nil { return .workbuddy }
        if libtvObservation != nil { return .libtv }
        if grokObservation != nil { return .grok }
        return jimengObservation != nil ? .jimeng : nil
    }
}
