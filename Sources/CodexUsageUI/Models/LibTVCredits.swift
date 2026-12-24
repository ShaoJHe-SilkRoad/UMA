import Foundation

extension CreditPoolIdentity {
    /// The credits of a LiblibAI account, which LibTV spends.
    public static let liblibCredits = CreditPoolIdentity(rawValue: "liblib.credits")!
}

extension CreditScope {
    public static let liblib = CreditScope(kind: .other, poolIdentity: .liblibCredits)!
}

/// LibTV's plans and the subscription credits each gives a month, from
/// libtv.com's membership page (2026-12-21). Advanced and Supreme each come
/// in more than one size, and the page's badge does not say which.
public enum LibTVPlan: String, CaseIterable, Sendable {
    case standard, plus, advanced, deluxe, supreme, team

    public var monthlyCredits: [Decimal] {
        switch self {
        case .standard: [1_500]
        case .plus: [4_600]
        case .advanced: [11_700, 16_300]
        case .deluxe: [32_800]
        case .supreme: [50_500, 66_000, 92_000]
        case .team: []
        }
    }

    public func name(chinese: Bool) -> String {
        switch self {
        case .standard: chinese ? "标准版" : "Standard"
        case .plus: chinese ? "进阶版" : "Plus"
        case .advanced: chinese ? "高级版" : "Advanced"
        case .deluxe: chinese ? "豪华版" : "Deluxe"
        case .supreme: chinese ? "至尊版" : "Supreme"
        case .team: chinese ? "团队版" : "Team"
        }
    }

    /// Which size of plan a subscription balance read just after a reset
    /// means: the largest whose monthly credits are no more than it. Nil
    /// when the balance is below every size, as after some spending.
    public func size(forFreshBalance balance: Decimal) -> Decimal? {
        monthlyCredits.filter { $0 <= balance }.max()
    }
}

/// The full scale of LibTV's bar: the subscription credits a month gives.
/// In order: the size the person chose, the size read just after a reset,
/// the plan's only size, and, failing those, the most subscription credits
/// seen since the last reset.
public final class LibTVCreditSettings: @unchecked Sendable {
    public static let shared = LibTVCreditSettings(defaults: .standard)

    enum Key {
        static let plan = "auv.libtv.plan"
        static let resetAt = "auv.libtv.resetAt"
        static let subscription = "auv.libtv.subscription"
        static let total = "auv.libtv.total"
        static let peak = "auv.libtv.peak"
        static let peakFor = "auv.libtv.peakFor"
        static let chosen = "auv.libtv.size.chosen"
        static let chosenFor = "auv.libtv.size.chosenFor"
        static let detected = "auv.libtv.size.detected"
        static let detectedFor = "auv.libtv.size.detectedFor"
    }

    /// A reading this long after a reset still shows the month's full grant.
    public static let detectionWindow: TimeInterval = 24 * 3_600

    public enum Source: Equatable, Sendable {
        case chosen
        case detected
        case plan
        case peak
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var plan: LibTVPlan? {
        lock.withLock { defaults.string(forKey: Key.plan).flatMap(LibTVPlan.init(rawValue:)) }
    }

    /// When the subscription credits next start over.
    public var resetAt: Date? {
        lock.withLock { defaults.object(forKey: Key.resetAt) as? Date }
    }

    public var subscription: Decimal? {
        lock.withLock { Self.decimal(defaults.string(forKey: Key.subscription)) }
    }

    public var total: Decimal? {
        lock.withLock { Self.decimal(defaults.string(forKey: Key.total)) }
    }

    /// Takes one reading. A reading after the reset the last one named, and
    /// within a day of it, shows the month's whole grant, and so the size.
    public func record(
        plan: LibTVPlan?, subscription: Decimal, total: Decimal, resetAt: Date?, at now: Date
    ) {
        lock.withLock {
            let previousReset = defaults.object(forKey: Key.resetAt) as? Date
            if let plan, let previousReset, now >= previousReset,
               now.timeIntervalSince(previousReset) <= Self.detectionWindow,
               let size = plan.size(forFreshBalance: subscription) {
                let before = defaults.string(forKey: Key.detectedFor) == plan.rawValue
                    ? Self.decimal(defaults.string(forKey: Key.detected)) : nil
                if before == nil || size >= before! {
                    defaults.set(Self.text(size), forKey: Key.detected)
                    defaults.set(plan.rawValue, forKey: Key.detectedFor)
                }
            }
            // The most seen since the last reset.
            let period = resetAt.map { String(Int($0.timeIntervalSince1970)) } ?? ""
            let peak = defaults.string(forKey: Key.peakFor) == period
                ? Self.decimal(defaults.string(forKey: Key.peak)) : nil
            defaults.set(Self.text(max(peak ?? 0, subscription)), forKey: Key.peak)
            defaults.set(period, forKey: Key.peakFor)
            // The badge can arrive after the figures; a reading without it
            // keeps the plan already known.
            if let plan { defaults.set(plan.rawValue, forKey: Key.plan) }
            if let resetAt { defaults.set(resetAt, forKey: Key.resetAt) }
            defaults.set(Self.text(subscription), forKey: Key.subscription)
            defaults.set(Self.text(total), forKey: Key.total)
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    public static let didChange = Notification.Name("AUVLibTVCreditSettingsDidChange")

    /// The size the person chose for the plan they had then; nil to clear.
    public func choose(_ size: Decimal?) {
        lock.withLock {
            guard let size, size > 0 else {
                defaults.removeObject(forKey: Key.chosen)
                defaults.removeObject(forKey: Key.chosenFor)
                return
            }
            defaults.set(Self.text(size), forKey: Key.chosen)
            defaults.set(defaults.string(forKey: Key.plan) ?? "", forKey: Key.chosenFor)
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The person's choice, while the plan is the one it was made for.
    public var chosen: Decimal? {
        lock.withLock {
            guard defaults.string(forKey: Key.chosenFor) == (defaults.string(forKey: Key.plan) ?? "") else { return nil }
            return Self.decimal(defaults.string(forKey: Key.chosen))
        }
    }

    public var detected: Decimal? {
        lock.withLock {
            guard let plan = defaults.string(forKey: Key.plan),
                  defaults.string(forKey: Key.detectedFor) == plan else { return nil }
            return Self.decimal(defaults.string(forKey: Key.detected))
        }
    }

    /// The plan comes in more than one size and AUV does not know which.
    public var needsChoice: Bool {
        guard let plan, plan.monthlyCredits.count > 1 else { return false }
        return chosen == nil && detected == nil
    }

    public func fullScale() -> (Decimal, Source)? {
        if let chosen { return (chosen, .chosen) }
        if let detected { return (detected, .detected) }
        if let only = plan?.monthlyCredits, only.count == 1 { return (only[0], .plan) }
        let peak = lock.withLock { Self.decimal(defaults.string(forKey: Key.peak)) }
        if let peak, peak > 0 { return (peak, .peak) }
        return nil
    }

    /// Every credit that can be spent, bought ones too, over a month's grant,
    /// for the bar: full once there are as many as a month gives, or more.
    public func estimate() -> WorkBuddyCreditEstimate? {
        guard let (scale, source) = fullScale(), let left = total ?? subscription else { return nil }
        let share = NSDecimalNumber(decimal: left).doubleValue / NSDecimalNumber(decimal: scale).doubleValue
        guard share.isFinite else { return nil }
        return WorkBuddyCreditEstimate(
            fraction: min(max(share, 0), 1),
            fullScale: scale,
            source: source == .chosen ? .custom : source == .peak ? .page : .plan,
            exceedsFullScale: left > scale,
            extraWasBought: true
        )
    }

    /// Low when the whole balance, bought credits included, is under a tenth
    /// of a month's grant; before that is known, under 500.
    public func isLow(total: Decimal) -> Bool {
        guard let (scale, _) = fullScale() else { return total < 500 }
        return total < scale / 10
    }

    static func decimal(_ text: String?) -> Decimal? {
        guard let text, let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return value
    }

    static func text(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }
}
