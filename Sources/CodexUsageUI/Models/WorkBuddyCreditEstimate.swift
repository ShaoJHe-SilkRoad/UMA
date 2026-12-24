import Foundation

/// WorkBuddy counts credits, not a share, so its bar has no level of its own.
/// This is a rough share for the bar only: the credits left over a full scale
/// taken, in order, from the person's own figure, the total the credits page
/// shows ("1,247 / 1,247"), or the credits the plan gives each month. The
/// percentage is shown, marked as an estimate, only in AUV's own window; the
/// desktop cards fill the bar and keep showing the credits.
public struct WorkBuddyCreditEstimate: Equatable, Sendable {
    public enum Source: String, Equatable, Sendable {
        /// The person's own full scale, from WorkBuddy settings.
        case custom
        /// The total on the credits page.
        case page
        /// The credits the plan gives each month.
        case plan
    }

    /// The share left, 0...1.
    public let fraction: Double
    public let fullScale: Decimal
    public let source: Source
    /// More credits are left than the full scale (bonus credits): the bar is
    /// full and says so.
    public let exceedsFullScale: Bool
    /// What is over the full scale was bought, as on LibTV, not a bonus.
    public var extraWasBought = false

    public var percent: Int { Int((fraction * 100).rounded()) }

    public static func make(remaining: Decimal, pageTotal: Decimal?, planTotal: Decimal?, custom: Decimal?) -> Self? {
        let candidates: [(Decimal?, Source)] = [(custom, .custom), (pageTotal, .page), (planTotal, .plan)]
        guard remaining >= 0,
              let (scale, source) = candidates.first(where: { ($0.0 ?? 0) > 0 }).map({ ($0.0!, $0.1) })
        else { return nil }
        let share = NSDecimalNumber(decimal: remaining).doubleValue / NSDecimalNumber(decimal: scale).doubleValue
        guard share.isFinite else { return nil }
        return Self(fraction: min(max(share, 0), 1), fullScale: scale, source: source, exceedsFullScale: remaining > scale)
    }
}

extension SharedAvailabilityPresentation {
    /// The estimated share for this balance, or nil when it isn't credits or
    /// no full scale is known. LibTV's has rules of its own; Jimeng's page
    /// gives no total to take a share of.
    func creditEstimate(
        settings: WorkBuddyCreditSettings = .shared,
        libtv: LibTVCreditSettings = .shared,
        now: Date = Date()
    ) -> WorkBuddyCreditEstimate? {
        guard case let .credits(balance) = value else { return nil }
        if balance.scope.poolIdentity == .liblibCredits { return libtv.estimate() }
        if balance.scope.poolIdentity == .jimengCredits { return nil }
        return settings.estimate(remaining: balance.remaining, pageTotal: balance.total, now: now)
    }
}

extension WorkBuddyCreditEstimate {
    /// "≈62% (estimate)", for AUV's own window only.
    func label(language: AppLanguage) -> String {
        let zh = language == .simplifiedChinese
        if exceedsFullScale, extraWasBought { return zh ? "≈100%（含充值积分）" : "≈100% (with bought credits)" }
        if exceedsFullScale { return zh ? "≈100%（含奖励积分）" : "≈100% (with bonus credits)" }
        return zh ? "≈\(percent)%（估算）" : "≈\(percent)% (estimate)"
    }
}

/// What the credits page said about the plan, and the person's own full
/// scale. Kept in the app's defaults; the connector writes the plan's figures
/// after each read.
public final class WorkBuddyCreditSettings: @unchecked Sendable {
    public static let shared = WorkBuddyCreditSettings(defaults: .standard)

    enum Key {
        static let planTotal = "auv.workbuddy.planMonthlyCredits"
        static let refreshAt = "auv.workbuddy.planRefreshAt"
        static let custom = "auv.workbuddy.fullScale.custom"
        static let keep = "auv.workbuddy.fullScale.keep"
        static let customPlan = "auv.workbuddy.fullScale.setForPlan"
        static let customUntil = "auv.workbuddy.fullScale.until"
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Credits the plan gives each month, from the page's plan block.
    public var planTotal: Decimal? {
        lock.withLock { Self.decimal(defaults.string(forKey: Key.planTotal)) }
    }

    /// The plan's next top-up.
    public var refreshAt: Date? {
        lock.withLock { defaults.object(forKey: Key.refreshAt) as? Date }
    }

    public func recordPlan(total: Decimal?, refreshAt: Date?) {
        lock.withLock {
            if let total, total > 0 { defaults.set(Self.text(total), forKey: Key.planTotal) }
            if let refreshAt { defaults.set(refreshAt, forKey: Key.refreshAt) }
        }
    }

    /// The figure the person typed, whether or not it still applies.
    public var customFullScale: Decimal? {
        lock.withLock { Self.decimal(defaults.string(forKey: Key.custom)) }
    }

    public var keepsCustom: Bool {
        get { lock.withLock { defaults.bool(forKey: Key.keep) } }
        set { lock.withLock { defaults.set(newValue, forKey: Key.keep) } }
    }

    /// Sets or clears the person's full scale. Without "keep", it lasts until
    /// the plan's next top-up; either way a change of plan ends it.
    public func setCustomFullScale(_ value: Decimal?) {
        lock.withLock {
            guard let value, value > 0 else {
                [Key.custom, Key.customPlan, Key.customUntil].forEach(defaults.removeObject(forKey:))
                return
            }
            defaults.set(Self.text(value), forKey: Key.custom)
            if let plan = Self.decimal(defaults.string(forKey: Key.planTotal)) {
                defaults.set(Self.text(plan), forKey: Key.customPlan)
            } else {
                defaults.removeObject(forKey: Key.customPlan)
            }
            if let until = defaults.object(forKey: Key.refreshAt) as? Date {
                defaults.set(until, forKey: Key.customUntil)
            } else {
                defaults.removeObject(forKey: Key.customUntil)
            }
        }
    }

    public enum CustomState: Equatable, Sendable {
        case none
        case active(Decimal)
        /// It lasted until the top-up, which has passed.
        case expired
        /// The plan's monthly credits changed since it was set.
        case planChanged
    }

    public func customState(now: Date = Date()) -> CustomState {
        lock.withLock {
            guard let value = Self.decimal(defaults.string(forKey: Key.custom)) else { return .none }
            if let setFor = Self.decimal(defaults.string(forKey: Key.customPlan)),
               let plan = Self.decimal(defaults.string(forKey: Key.planTotal)), plan != setFor {
                return .planChanged
            }
            if !defaults.bool(forKey: Key.keep),
               let until = defaults.object(forKey: Key.customUntil) as? Date, now >= until {
                return .expired
            }
            return .active(value)
        }
    }

    /// The estimate for a balance, from the full scale that applies now.
    public func estimate(remaining: Decimal, pageTotal: Decimal?, now: Date = Date()) -> WorkBuddyCreditEstimate? {
        var custom: Decimal?
        if case let .active(value) = customState(now: now) { custom = value }
        return .make(remaining: remaining, pageTotal: pageTotal, planTotal: planTotal, custom: custom)
    }

    static func decimal(_ text: String?) -> Decimal? {
        guard let text, let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return value
    }

    static func text(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }
}

/// How fast WorkBuddy's credits go: every five hours the drop since the
/// window began is turned into credits per hour, and only that figure and
/// when it was worked out are kept. The readings themselves are not stored,
/// beyond the first and last of the window still running.
public struct WorkBuddyCreditRate: Codable, Equatable, Sendable {
    public let perHour: Double
    /// When the window ended.
    public let computedAt: Date
    /// How long the window really covered, in hours.
    public let hours: Double
}

public struct WorkBuddyCreditRateTracker: Codable, Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
        let remaining: Double
        let at: Date
    }

    public static let window: TimeInterval = 5 * 3_600
    /// A window cut short (AUV off, a top-up) still counts from an hour on.
    public static let shortest: TimeInterval = 3_600
    public static let kept = 60

    var start: Point?
    var last: Point?
    public private(set) var history: [WorkBuddyCreditRate] = []

    public init() {}

    public var latest: WorkBuddyCreditRate? { history.last }

    /// Takes one reading. Returns the rate when it closes a window.
    @discardableResult
    public mutating func record(remaining: Double, at date: Date) -> WorkBuddyCreditRate? {
        guard remaining.isFinite, remaining >= 0 else { return nil }
        let point = Point(remaining: remaining, at: date)
        guard let start, let last else {
            self.start = point; self.last = point
            return nil
        }
        guard date > last.at else { return nil }
        // Credits went up (a top-up or a refund), or AUV read nothing for
        // longer than a window: close what there is and start again here.
        if remaining > last.remaining + 0.5 || date.timeIntervalSince(last.at) > Self.window {
            let closed = close(from: start, to: last, minimum: Self.shortest)
            self.start = point; self.last = point
            return closed
        }
        self.last = point
        guard date.timeIntervalSince(start.at) >= Self.window else { return nil }
        let closed = close(from: start, to: point, minimum: Self.window)
        self.start = point
        return closed
    }

    private mutating func close(from start: Point, to end: Point, minimum: TimeInterval) -> WorkBuddyCreditRate? {
        let span = end.at.timeIntervalSince(start.at)
        guard span >= minimum else { return nil }
        let hours = span / 3_600
        let rate = WorkBuddyCreditRate(perHour: max(start.remaining - end.remaining, 0) / hours,
                                       computedAt: end.at, hours: hours)
        history.append(rate)
        if history.count > Self.kept { history.removeFirst(history.count - Self.kept) }
        return rate
    }
}

/// The tracker, kept in the app's defaults and fed by every WorkBuddy reading.
public final class WorkBuddyCreditRateStore: @unchecked Sendable {
    public static let shared = WorkBuddyCreditRateStore(defaults: .standard)
    static let key = "auv.workbuddy.creditRate.v1"

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var tracker: WorkBuddyCreditRateTracker {
        lock.withLock { load() }
    }

    public func record(remaining: Decimal, at date: Date) {
        lock.withLock {
            var tracker = load()
            tracker.record(remaining: NSDecimalNumber(decimal: remaining).doubleValue, at: date)
            if let data = try? JSONEncoder().encode(tracker) { defaults.set(data, forKey: Self.key) }
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    public static let didChange = Notification.Name("AUVWorkBuddyCreditRateDidChange")

    private func load() -> WorkBuddyCreditRateTracker {
        guard let data = defaults.data(forKey: Self.key),
              let tracker = try? JSONDecoder().decode(WorkBuddyCreditRateTracker.self, from: data)
        else { return WorkBuddyCreditRateTracker() }
        return tracker
    }
}
