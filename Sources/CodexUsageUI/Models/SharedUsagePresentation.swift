import Foundation

/// A read-only, content-safe summary for reuse outside the primary provider
/// surface. It intentionally projects only the already-normalized snapshot and
/// product state; it does not start collection, access attribution, or expose
/// task content beyond the allowlisted local activity labels already shown by
/// the agent workspace.
public struct BasicSharedUsagePresentation: Sendable {
    struct Window: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let remainingText: String
        let remainingPercent: Int?
        let isUnlimited: Bool
        let isEstimated: Bool
        let resetText: String
        /// The admitted provider kind, retained so compact consumers do not
        /// guess a quota's period from its display order or localized title.
        let isFiveHour: Bool?
        let kind: UsagePeriodKind?
    }

    enum AccountStripQuotaState: Equatable, Sendable {
        case finite(Int)
        case unlimited
        case stale(Int?)
        case estimated(Int?)
        case unavailable
    }

    struct Metric: Identifiable, Equatable, Sendable {
        let id: String
        let value: String
        let label: String
    }

    struct Activity: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let timestamp: String
        let tokenText: String
    }

    struct APIEquivalentEstimate: Equatable, Sendable {
        let sevenDayUSD: Double
        let lifetimeUSD: Double
        let coveragePercent: Int
        let isPartialCoverage: Bool
    }

    let providerName: String
    let planLabel: String?
    let windows: [Window]
    let metrics: [Metric]
    let recentActivity: [Activity]
    let apiEquivalentEstimate: APIEquivalentEstimate?
    let providerSource: UsageSourceStatus?
    let localSource: UsageSourceStatus?
    let updatedAt: Date

    static func make(snapshot: UsageSnapshot, provider: ProviderProductState?) -> Self {
        let windows = snapshot.periods.map {
            Window(
                id: $0.id,
                title: $0.title,
                remainingText: $0.isUnlimited ? "∞" : "\($0.remainingPercent)%",
                remainingPercent: $0.isUnlimited ? nil : $0.remainingPercent,
                isUnlimited: $0.isUnlimited,
                isEstimated: $0.isEstimated == true,
                resetText: $0.resetText,
                isFiveHour: $0.isFiveHour,
                kind: $0.kind
            )
        }
        let metrics = snapshot.metrics
            .filter { $0.value != "—" }
            .map { Metric(id: $0.id, value: $0.value, label: $0.label) }
        let activity = snapshot.recentTasks.map {
            Activity(id: $0.id, title: $0.title, timestamp: $0.time, tokenText: $0.tokenText)
        }
        let estimate = snapshot.apiCostEstimate.map {
            APIEquivalentEstimate(
                sevenDayUSD: $0.sevenDayUSD,
                lifetimeUSD: $0.lifetimeUSD,
                coveragePercent: $0.coveragePercent,
                isPartialCoverage: $0.coveragePercent < 100
            )
        }
        return Self(
            providerName: provider?.displayName ?? "Codex",
            planLabel: provider?.planLabel ?? (snapshot.planLabel == "—" ? nil : snapshot.planLabel),
            windows: windows,
            metrics: metrics,
            recentActivity: activity,
            apiEquivalentEstimate: estimate,
            providerSource: snapshot.providerSource,
            localSource: snapshot.localSource,
            updatedAt: snapshot.updatedAt
        )
    }

    /// The ThreadOS strip has exactly two semantic slots. Extra provider
    /// windows never become a positional fallback for either quota.
    static func accountStripWindows(from windows: [Window]) -> [Window] {
        [.fiveHour, .sevenDay].map { kind in
            windows.first(where: { $0.kind == kind }) ?? Window(
                id: "missing-\(kind.rawValue)",
                title: kind == .fiveHour ? "5H remaining" : "7D remaining",
                remainingText: "—",
                remainingPercent: nil,
                isUnlimited: false,
                isEstimated: false,
                resetText: "Unavailable",
                isFiveHour: kind == .fiveHour,
                kind: kind
            )
        }
    }

    static func accountStripQuotaState(_ window: Window, source: UsageSourceStatus?) -> AccountStripQuotaState {
        guard let source, source.freshness != .unavailable else {
            return .unavailable
        }
        if window.isUnlimited { return source.freshness == .stale ? .stale(nil) : .unlimited }
        guard let percent = window.remainingPercent, (0...100).contains(percent) else { return .unavailable }
        if source.freshness == .stale { return .stale(percent) }
        if window.isEstimated { return .estimated(window.isUnlimited ? nil : percent) }
        return .finite(percent)
    }
}

public enum SharedConnectionStatus: String, Codable, Sendable {
    case connected
    case transitional
    case authenticationRequired
    case stale
    case disconnected
    case unavailable
    case failed

    public var isHealthy: Bool { self == .connected }
}

public enum SharedUsageFreshness: String, Codable, Sendable {
    case fresh
    case cached
    case stale
    case unavailable
}

public enum SharedUsageSeverity: String, Codable, Sendable {
    case normal
    case warning
    case critical
    case neutral
}

public enum SharedAvailabilityLifecycle: String, Codable, Equatable, Sendable {
    case configured
    case unconfigured
    case invalid
    case unavailable
}

public enum SharedRemainingValue: Codable, Equatable, Sendable {
    case finite(Double)
    case unlimited
    case unavailable

    public var finitePercent: Double? {
        guard case let .finite(value) = self else { return nil }
        return value
    }

    public var displayPercent: Int? {
        finitePercent.map { Int($0.rounded()) }
    }

    public var tintFraction: Double? {
        finitePercent.map { $0 / 100 }
    }

    public var displayText: String {
        switch self {
        case .finite: "\(displayPercent ?? 0)%"
        case .unlimited: "∞"
        case .unavailable: "—"
        }
    }
}

public struct SharedAvailabilityPresentation: Codable, Equatable, Sendable {
    public let value: AgentAvailabilityValue
    public let displayUnit: CreditUnit?
    public let exactCreditValue: Decimal?
    public let normalizedRemainingFraction: Double?
    public let severity: AgentAvailabilitySeverity
    public let provenance: AvailabilityProvenance?
    public let scope: CreditScope?
    public let planTier: CreditPlanTier?
    public let nextExpiryAt: Date?
    public let compactText: String
    public let accessibilityText: String

    public var sourceState: AgentAvailabilitySourceState {
        value.sourceState
    }

    public init(
        value: AgentAvailabilityValue,
        displayUnit: CreditUnit?,
        exactCreditValue: Decimal?,
        normalizedRemainingFraction: Double?,
        severity: AgentAvailabilitySeverity,
        provenance: AvailabilityProvenance?,
        scope: CreditScope?,
        planTier: CreditPlanTier?,
        nextExpiryAt: Date?,
        compactText: String,
        accessibilityText: String
    ) {
        self.value = value
        self.displayUnit = displayUnit
        self.exactCreditValue = exactCreditValue
        self.normalizedRemainingFraction = normalizedRemainingFraction
        self.severity = severity
        self.provenance = provenance
        self.scope = scope
        self.planTier = planTier
        self.nextExpiryAt = nextExpiryAt
        self.compactText = compactText
        self.accessibilityText = accessibilityText
    }
}

public enum SharedUsageWindowKind: String, Codable, Sendable {
    case fiveHour
    case sevenDay
    case other
}

public struct SharedUsageWindowPresentation: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let kind: SharedUsageWindowKind
    public let compactLabel: String
    public let accessibilityLabel: String
    public let remaining: SharedRemainingValue
    public let isEstimated: Bool?
    public let remainingAccessibilityText: String?
    public let resetsAt: Date?
    public let resetText: String

    public init(
        id: String,
        kind: SharedUsageWindowKind,
        compactLabel: String,
        accessibilityLabel: String,
        remaining: SharedRemainingValue,
        isEstimated: Bool = false,
        remainingAccessibilityText: String? = nil,
        resetsAt: Date?,
        resetText: String
    ) {
        self.id = id
        self.kind = kind
        self.compactLabel = compactLabel
        self.accessibilityLabel = accessibilityLabel
        self.remaining = remaining
        self.isEstimated = isEstimated
        self.remainingAccessibilityText = remainingAccessibilityText
        self.resetsAt = resetsAt
        self.resetText = resetText
    }
}

public struct SharedAccountCreditBreakdown: Codable, Equatable, Sendable {
    public let subscriptionRemaining: Decimal
    public let addOnRemaining: Decimal
    public let benefitGiftRemaining: Decimal
    public let calculatedTotalRemaining: Decimal
    public let observedAt: Date

    public init(
        subscriptionRemaining: Decimal,
        addOnRemaining: Decimal,
        benefitGiftRemaining: Decimal,
        calculatedTotalRemaining: Decimal,
        observedAt: Date
    ) {
        self.subscriptionRemaining = subscriptionRemaining
        self.addOnRemaining = addOnRemaining
        self.benefitGiftRemaining = benefitGiftRemaining
        self.calculatedTotalRemaining = calculatedTotalRemaining
        self.observedAt = observedAt
    }

    private enum CodingKeys: String, CodingKey {
        case subscriptionRemaining
        case addOnRemaining
        case benefitGiftRemaining
        case calculatedTotalRemaining
        case observedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func decimal(_ key: CodingKeys) throws -> Decimal {
            let text = try container.decode(String.self, forKey: key)
            guard let value = WorkBuddyAccountCreditRules.parseCanonical(text)
            else {
                throw DecodingError.dataCorruptedError(
                    forKey: key,
                    in: container,
                    debugDescription: "Invalid canonical Credit value."
                )
            }
            return value
        }
        let subscription = try decimal(.subscriptionRemaining)
        let addOn = try decimal(.addOnRemaining)
        let benefitGift = try decimal(.benefitGiftRemaining)
        let total = try decimal(.calculatedTotalRemaining)
        guard subscription + addOn + benefitGift == total else {
            throw DecodingError.dataCorruptedError(
                forKey: .calculatedTotalRemaining,
                in: container,
                debugDescription: "Inconsistent Credit breakdown."
            )
        }
        self.init(
            subscriptionRemaining: subscription,
            addOnRemaining: addOn,
            benefitGiftRemaining: benefitGift,
            calculatedTotalRemaining: total,
            observedAt: try container.decode(Date.self, forKey: .observedAt)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(
            CreditDecimalCodec.canonicalString(subscriptionRemaining),
            forKey: .subscriptionRemaining
        )
        try container.encode(
            CreditDecimalCodec.canonicalString(addOnRemaining),
            forKey: .addOnRemaining
        )
        try container.encode(
            CreditDecimalCodec.canonicalString(benefitGiftRemaining),
            forKey: .benefitGiftRemaining
        )
        try container.encode(
            CreditDecimalCodec.canonicalString(calculatedTotalRemaining),
            forKey: .calculatedTotalRemaining
        )
        try container.encode(observedAt, forKey: .observedAt)
    }
}

public struct SharedUsageCardPresentation: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let providerName: String
    public let planLabel: String?
    public let connectionStatus: SharedConnectionStatus
    public let freshness: SharedUsageFreshness
    public let windows: [SharedUsageWindowPresentation]
    public let selectedWindowID: String?
    public let remaining: SharedRemainingValue
    public let isEstimated: Bool?
    public let availability: SharedAvailabilityPresentation?
    public let accountCreditBreakdown: SharedAccountCreditBreakdown?
    public let availabilityLifecycle: SharedAvailabilityLifecycle?
    public let sourceDescription: String?
    public let isVisibleInDesktopAssistant: Bool
    public let severity: SharedUsageSeverity
    public let isRetainingLastValidValue: Bool
    public let capturedAt: Date
    /// True when the last read failed and the figures are from the one before.
    public let lastReadFailed: Bool?
    /// When the figures themselves were read; `capturedAt` also moves when a
    /// read fails. Nil when the source doesn't say.
    public let readAt: Date?

    public init(
        id: String,
        providerName: String,
        planLabel: String? = nil,
        connectionStatus: SharedConnectionStatus,
        freshness: SharedUsageFreshness,
        windows: [SharedUsageWindowPresentation],
        selectedWindowID: String?,
        remaining: SharedRemainingValue,
        isEstimated: Bool = false,
        availability: SharedAvailabilityPresentation? = nil,
        accountCreditBreakdown: SharedAccountCreditBreakdown? = nil,
        availabilityLifecycle: SharedAvailabilityLifecycle? = nil,
        sourceDescription: String? = nil,
        isVisibleInDesktopAssistant: Bool = true,
        severity: SharedUsageSeverity,
        isRetainingLastValidValue: Bool = false,
        capturedAt: Date = Date(),
        lastReadFailed: Bool? = nil,
        readAt: Date? = nil
    ) {
        self.lastReadFailed = lastReadFailed
        self.readAt = readAt
        self.id = id
        self.providerName = providerName
        self.planLabel = planLabel
        self.connectionStatus = connectionStatus
        self.freshness = freshness
        self.windows = windows
        self.selectedWindowID = selectedWindowID
        self.remaining = remaining
        self.isEstimated = isEstimated
        self.availability = availability
        self.accountCreditBreakdown = accountCreditBreakdown
        self.availabilityLifecycle = availabilityLifecycle
        self.sourceDescription = sourceDescription
        self.isVisibleInDesktopAssistant = isVisibleInDesktopAssistant
        self.severity = severity
        self.isRetainingLastValidValue = isRetainingLastValidValue
        self.capturedAt = capturedAt
    }

    /// The same card with a plan filled in where the provider reported none,
    /// such as the plan chosen in Claude's settings.
    func fillingPlanLabel(_ fallback: String?) -> Self {
        guard planLabel == nil, let fallback else { return self }
        return Self(
            id: id, providerName: providerName, planLabel: fallback,
            connectionStatus: connectionStatus, freshness: freshness,
            windows: windows, selectedWindowID: selectedWindowID,
            remaining: remaining, isEstimated: isEstimated ?? false,
            availability: availability,
            accountCreditBreakdown: accountCreditBreakdown,
            availabilityLifecycle: availabilityLifecycle,
            sourceDescription: sourceDescription,
            isVisibleInDesktopAssistant: isVisibleInDesktopAssistant,
            severity: severity,
            isRetainingLastValidValue: isRetainingLastValidValue,
            capturedAt: capturedAt,
            lastReadFailed: lastReadFailed,
            readAt: readAt
        )
    }

    public var selectedWindow: SharedUsageWindowPresentation? {
        guard let selectedWindowID else { return nil }
        return windows.first(where: { $0.id == selectedWindowID })
    }

    public var selectedWindowCompactLabel: String? {
        selectedWindow?.compactLabel
    }

    public var remainingDisplayText: String {
        isEstimated == true && remaining.finitePercent != nil
            ? "≈\(remaining.displayText)"
            : remaining.displayText
    }

    public var tooltipText: String {
        if let availability {
            if availability.sourceState == .authenticatedAccountWeb {
                return "\(providerName), \(connectionStatus.accessibilityText), "
                    + "\(availability.accessibilityText), "
                    + "\(sourceDescription ?? "Account web sync")."
            }
            return availability.accessibilityText
        }
        let window = selectedWindow?.accessibilityLabel ?? "usage window unavailable"
        let value = selectedWindow?.remainingAccessibilityText ?? {
            switch remaining {
            case .finite:
                return isEstimated == true
                    ? "approximately \(remaining.displayPercent ?? 0) percent remaining"
                    : "\(remaining.displayPercent ?? 0) percent remaining"
            case .unlimited: return "unlimited"
            case .unavailable: return "usage unavailable"
            }
        }()
        let sourceState = switch freshness {
        case .fresh: ""
        case .cached: "cached, "
        case .stale: "stale, "
        case .unavailable: ""
        }
        return "\(providerName), \(connectionStatus.accessibilityText), \(sourceState)\(window), \(value)."
    }

    public var accessibilityLabel: String { tooltipText }
}

public enum SharedUsagePresentationPolicy {
    private enum RemainingThresholdBand {
        case available
        case warning
        case critical
        case exhausted
    }

    public static func severity(for remaining: SharedRemainingValue) -> SharedUsageSeverity {
        switch remaining {
        case let .finite(percent):
            switch thresholdBand(forPercent: percent) {
            case .available: .normal
            case .warning: .warning
            case .critical, .exhausted: .critical
            }
        case .unlimited, .unavailable:
            .neutral
        }
    }

    public static func availabilitySeverity(
        for value: AgentAvailabilityValue
    ) -> AgentAvailabilitySeverity {
        switch value {
        case let .percentage(percentage):
            return availabilitySeverity(forFraction: percentage.value / 100)
        case let .credits(balance):
            if let fraction = balance.normalizedRemainingFraction {
                return availabilitySeverity(forFraction: fraction)
            }
            return balance.isExhausted ? .exhausted : .neutral
        case .unlimited, .unavailable:
            return .neutral
        case .invalid:
            return .invalid
        }
    }

    public static func makeAvailabilityPresentation(
        value: AgentAvailabilityValue,
        language: AppLanguage
    ) -> SharedAvailabilityPresentation {
        let compactText: String
        let accessibilityText: String
        let displayUnit: CreditUnit?
        let exactCreditValue: Decimal?
        let provenance: AvailabilityProvenance?
        let scope: CreditScope?
        let planTier: CreditPlanTier?
        let nextExpiryAt: Date?

        switch value {
        case let .percentage(percentage):
            let rounded = Int(percentage.value.rounded())
            compactText = "\(rounded)%"
            accessibilityText = language == .english
                ? "\(rounded) percent remaining"
                : "剩余 \(rounded)%"
            displayUnit = nil
            exactCreditValue = nil
            provenance = nil
            scope = nil
            planTier = nil
            nextExpiryAt = nil
        case let .credits(balance):
            compactText = CreditFormatter.compact(balance.remaining)
            if case .authenticatedAccountWeb = balance.provenance {
                accessibilityText = CreditFormatter.accessibilityAvailable(
                    balance.remaining,
                    language: language
                )
            } else {
                accessibilityText = CreditFormatter.accessibilityRemaining(
                    balance.remaining,
                    language: language
                )
            }
            displayUnit = balance.unit
            exactCreditValue = balance.remaining
            provenance = balance.provenance
            scope = balance.scope
            planTier = balance.planTier
            nextExpiryAt = balance.nextExpiryAt
        case .unlimited:
            compactText = "∞"
            accessibilityText = language == .english ? "unlimited" : "无限"
            displayUnit = nil
            exactCreditValue = nil
            provenance = nil
            scope = nil
            planTier = nil
            nextExpiryAt = nil
        case .unavailable:
            compactText = "—"
            accessibilityText = language == .english ? "usage unavailable" : "额度不可用"
            displayUnit = nil
            exactCreditValue = nil
            provenance = nil
            scope = nil
            planTier = nil
            nextExpiryAt = nil
        case .invalid:
            compactText = "—"
            accessibilityText = language == .english ? "invalid usage data" : "额度数据无效"
            displayUnit = nil
            exactCreditValue = nil
            provenance = nil
            scope = nil
            planTier = nil
            nextExpiryAt = nil
        }

        return SharedAvailabilityPresentation(
            value: value,
            displayUnit: displayUnit,
            exactCreditValue: exactCreditValue,
            normalizedRemainingFraction: value.normalizedRemainingFraction,
            severity: availabilitySeverity(for: value),
            provenance: provenance,
            scope: scope,
            planTier: planTier,
            nextExpiryAt: nextExpiryAt,
            compactText: compactText,
            accessibilityText: accessibilityText
        )
    }

    private static func availabilitySeverity(
        forFraction fraction: Double
    ) -> AgentAvailabilitySeverity {
        switch thresholdBand(forPercent: fraction * 100) {
        case .available: .available
        case .warning: .warning
        case .critical: .critical
        case .exhausted: .exhausted
        }
    }

    private static func thresholdBand(forPercent percent: Double) -> RemainingThresholdBand {
        switch max(0, min(100, percent)) {
        case 0: .exhausted
        case 0...10: .critical
        case 10..<26: .warning
        default: .available
        }
    }

    static func makeCards(
        snapshots: [AgentUsageSnapshot],
        previousCards: [SharedUsageCardPresentation],
        language: AppLanguage,
        now: Date = Date()
    ) -> [SharedUsageCardPresentation] {
        let previousByID = Dictionary(uniqueKeysWithValues: previousCards.map { ($0.id, $0) })
        return snapshots
            .filter(isVisibleInMainPanel)
            .map {
                makeCard(
                    snapshot: $0,
                    previous: previousByID[$0.id.rawValue],
                    language: language,
                    now: now
                )
            }
            .sorted {
                AgentProviderOrder.precedes(raw: $0.id, $1.id)
            }
    }

    /// Desktop Assistant order is a presentation-identity contract. It never
    /// depends on quota value, source state, confirmation age, tier, or
    /// failure. The roadmap priority is Codex, Claude Code, WorkBuddy, Manus,
    /// Cursor, Kimi+, then Doubao without creating empty placeholders.
    public static func assistantCards(
        from cards: [SharedUsageCardPresentation]
    ) -> [SharedUsageCardPresentation] {
        cards
            .filter(\.isVisibleInDesktopAssistant)
            .sorted { lhs, rhs in
                AgentProviderOrder.precedes(raw: lhs.id, rhs.id)
            }
    }

    private static func isVisibleInMainPanel(_ snapshot: AgentUsageSnapshot) -> Bool {
        guard !snapshot.capabilities.contains(.hiddenFromProviderSurfaces) else {
            return false
        }
        let permitsRetainedValue = ProviderUsageSurfacePolicy.permitsRetainedValue(
            snapshot: snapshot,
            capabilities: snapshot.capabilities
        )
        if permitsRetainedValue,
           (snapshot.state == .ready || snapshot.state == .stale),
           [.cached, .stale].contains(snapshot.freshness),
           let account = snapshot.channels.first(where: { $0.id == .account }),
           ProviderUsageSurfacePolicy.hasAdmissibleAccountProvenance(
                snapshot: snapshot,
                account: account
           ),
           account.freshness == snapshot.freshness,
           ProviderUsageSurfacePolicy.validatesUsage(account),
           ProviderUsageSurfacePolicy.isAdmissibleRetainedFailure(
               snapshot.safeFailure,
               providerID: snapshot.id
           ),
           ProviderUsageSurfacePolicy.isAdmissibleRetainedFailure(
               account.safeFailure,
               providerID: snapshot.id
           ) {
            return true
        }
        guard snapshot.state == .ready,
              snapshot.freshness == .fresh,
              snapshot.safeFailure == nil,
              let account = snapshot.channels.first(where: { $0.id == .account }),
              account.sourceTier != .manualUserConfirmed,
              ProviderUsageSurfacePolicy.hasAdmissibleAccountProvenance(
                snapshot: snapshot,
                account: account
              ),
              account.freshness == .fresh,
              account.safeFailure == nil,
              ProviderUsageSurfacePolicy.validatesUsage(account)
        else { return false }
        if account.availabilitySourceState == .officialStructured
            || account.availabilitySourceState == .authenticatedAccountWeb {
            return true
        }
        return !account.rateLimitWindows.isEmpty
    }

    static func makeCard(
        snapshot: AgentUsageSnapshot,
        previous: SharedUsageCardPresentation?,
        language: AppLanguage,
        now: Date = Date()
    ) -> SharedUsageCardPresentation {
        if let previous, snapshot.capturedAt < previous.capturedAt {
            return previous
        }
        let accountChannel = snapshot.channels.first(where: { $0.id == .account })
        let freshWindows = accountChannel?.rateLimitWindows.map {
            makeWindow($0, language: language, now: now)
        } ?? []
        let sourceIsCached = snapshot.freshness == .cached
            || accountChannel?.freshness == .cached
        let sourceIsStale = snapshot.freshness == .stale
            || accountChannel?.freshness == .stale
            || snapshot.state == .stale
        let sourceIsRetained = sourceIsCached || sourceIsStale
        let usesSanitizedLastValid = ProviderUsageSurfacePolicy.permitsRetainedValue(
            snapshot: snapshot,
            capabilities: snapshot.capabilities
        ) && sourceIsRetained
        let sourceIsUnavailable = accountChannel == nil
            || accountChannel?.freshness == .unavailable

        let windows: [SharedUsageWindowPresentation]
        let retainedWindows: Bool
        if usesSanitizedLastValid {
            windows = freshWindows
            retainedWindows = true
        } else if sourceIsRetained, let previous, !previous.windows.isEmpty {
            windows = previous.windows
            retainedWindows = true
        } else if sourceIsUnavailable,
                  freshWindows.allSatisfy({ $0.remaining == .unavailable }),
                  let previous,
                  !previous.windows.isEmpty {
            windows = previous.windows
            retainedWindows = true
        } else {
            windows = freshWindows
            retainedWindows = sourceIsRetained
        }

        let freshAvailability = accountChannel?.availability.map {
            makeAvailabilityPresentation(value: $0, language: language)
        }
        let availabilityLifecycle: SharedAvailabilityLifecycle? = {
            guard accountChannel?.provenance == .manualConfirmed else { return nil }
            if freshAvailability?.sourceState == .manualConfirmed {
                return .configured
            }
            switch accountChannel?.safeFailure ?? snapshot.safeFailure {
            case .malformedResponse:
                return .invalid
            case .unavailable:
                return .unconfigured
            case nil:
                return .unavailable
            default:
                return .unavailable
            }
        }()
        let receivedManualConfirmation =
            freshAvailability?.sourceState == .manualConfirmed
        let availability: SharedAvailabilityPresentation?
        let retainedAvailability: Bool
        if receivedManualConfirmation {
            availability = freshAvailability
            retainedAvailability = false
        } else if (
            sourceIsRetained
                || (sourceIsUnavailable && availabilityLifecycle == nil)
        ),
                  let previousAvailability = previous?.availability {
            availability = previousAvailability
            retainedAvailability = true
        } else {
            availability = freshAvailability
            retainedAvailability = false
        }
        let retained = retainedWindows || retainedAvailability
        let hasOnlyManualAvailability = freshWindows.isEmpty
            && availability?.sourceState == .manualConfirmed

        let selectedID = selectedWindowID(
            windows: windows,
            previous: previous,
            preferredID: snapshot.selectedWindowID,
            isStale: sourceIsRetained,
            now: now
        )
        let remaining: SharedRemainingValue
        if let selected = windows.first(where: { $0.id == selectedID }) {
            remaining = selected.remaining
        } else if retained, let previous {
            remaining = previous.remaining
        } else {
            remaining = .unavailable
        }
        let planLabel = accountChannel?.accountMetrics?.planLabel
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? (retainedAvailability ? previous?.planLabel : nil)
        let presentedConnectionStatus = connectionStatus(snapshot.state)
        let presentedFreshness = freshness(snapshot.freshness)

        return SharedUsageCardPresentation(
            id: snapshot.id.rawValue,
            providerName: snapshot.id == WebPageAgent.jimeng.connectorID
                ? ProviderProductID.jimeng.displayName(in: language) : snapshot.providerName,
            planLabel: planLabel,
            connectionStatus: hasOnlyManualAvailability && presentedConnectionStatus.isHealthy
                ? .disconnected
                : presentedConnectionStatus,
            freshness: hasOnlyManualAvailability && presentedFreshness == .fresh
                ? .unavailable
                : presentedFreshness,
            windows: windows,
            selectedWindowID: selectedID,
            remaining: remaining,
            isEstimated: windows.first(where: { $0.id == selectedID })?.isEstimated == true,
            availability: availability,
            accountCreditBreakdown: accountChannel?.accountCreditSnapshot.map {
                SharedAccountCreditBreakdown(
                    subscriptionRemaining: $0.subscriptionRemaining,
                    addOnRemaining: $0.addOnRemaining,
                    benefitGiftRemaining: $0.benefitGiftRemaining,
                    calculatedTotalRemaining: $0.calculatedTotalRemaining,
                    observedAt: $0.observedAt
                )
            },
            availabilityLifecycle: availabilityLifecycle,
            sourceDescription: snapshot.id == LibTVUsageConnector.connectorID
                ? language.libTVWebSourceLabel
                : snapshot.id == WebPageAgent.grok.connectorID ? language.webPageSourceLabel(.grok)
                : snapshot.id == WebPageAgent.jimeng.connectorID ? language.webPageSourceLabel(.jimeng)
                : availability?.sourceState == .authenticatedAccountWeb
                ? language.workBuddyAccountWebSource
                : snapshot.id == GoogleAntigravityUsageConnector.connectorID
                    ? language.antigravitySourceLabel
                    : snapshot.id == ClaudeCodeUsageConnector.connectorID
                        ? claudeSourceDescription(
                            channel: accountChannel,
                            language: language
                        )
                        : snapshot.capabilities.contains(.sanitizedLastValidRestore)
                            ? accountChannel?.coverageNote
                            : nil,
            isVisibleInDesktopAssistant: !snapshot.capabilities.contains(
                .hiddenFromDesktopAssistant
            ),
            severity: sourceIsRetained ? .neutral : severity(for: remaining),
            isRetainingLastValidValue: retained || sourceIsRetained,
            capturedAt: snapshot.capturedAt,
            lastReadFailed: snapshot.lastReadFailed ? true : nil,
            readAt: accountChannel?.capturedAt ?? snapshot.lastSuccessfulAt
        )
    }

    private static func remainingAccessibilityText(
        _ remaining: SharedRemainingValue,
        isEstimated: Bool,
        language: AppLanguage
    ) -> String {
        switch (language, remaining) {
        case let (.english, .finite(value)):
            let rounded = Int(value.rounded())
            return isEstimated
                ? "approximately \(rounded) percent remaining"
                : "\(rounded) percent remaining"
        case (.english, .unlimited): return "unlimited"
        case (.english, .unavailable): return "usage unavailable"
        case let (.simplifiedChinese, .finite(value)):
            let rounded = Int(value.rounded())
            return isEstimated ? "预计剩余 \(rounded)%" : "剩余 \(rounded)%"
        case (.simplifiedChinese, .unlimited): return "无限额度"
        case (.simplifiedChinese, .unavailable): return "额度不可用"
        }
    }

    private static func makeWindow(
        _ window: AgentRateLimitWindow,
        language: AppLanguage,
        now: Date
    ) -> SharedUsageWindowPresentation {
        let labels: (kind: SharedUsageWindowKind, compact: String, accessibility: String)
        switch window.kind {
        case .fiveHour:
            labels = (.fiveHour, "5H", language == .english ? "five-hour window" : "五小时额度窗口")
        case .sevenDay:
            labels = (.sevenDay, "7D", language == .english ? "seven-day window" : "七天额度窗口")
        case .other:
            if let displayLabel = window.displayLabel {
                labels = (
                    .other,
                    displayLabel,
                    language == .english
                        ? "\(displayLabel) usage window"
                        : "\(displayLabel) 额度窗口"
                )
            } else {
                labels = (.other, "—", language == .english ? "usage window" : "额度窗口")
            }
        }

        let remaining: SharedRemainingValue
        if window.isUnlimited {
            remaining = .unlimited
        } else if let normalized = window.normalizedRemainingPercent {
            remaining = .finite(normalized)
        } else {
            remaining = .unavailable
        }

        return SharedUsageWindowPresentation(
            id: window.id,
            kind: labels.kind,
            compactLabel: labels.compact,
            accessibilityLabel: labels.accessibility,
            remaining: remaining,
            isEstimated: window.isEstimated == true,
            remainingAccessibilityText: remainingAccessibilityText(
                remaining,
                isEstimated: window.isEstimated == true,
                language: language
            ),
            resetsAt: window.resetsAt,
            resetText: language.resetDescription(for: window.resetsAt, now: now)
        )
    }

    private static func claudeSourceDescription(
        channel: AgentUsageChannel?,
        language: AppLanguage
    ) -> String {
        switch channel?.sourceVersion {
        case "smart-1-desktop-estimate":
            language.claudeDesktopEstimateSourceLabel
        case "smart-1-local-estimate":
            language.claudeLocalSmartEstimateSourceLabel
        case "smart-1-local-exact":
            language.claudeLocalExactSourceLabel
        case "smart-1-safari-exact":
            language.claudeBrowserSourceLabel
        case "smart-1-mixed", "smart-1-stale":
            language.claudeCombinedSourceLabel
        default:
            channel?.provenance == .locallyEstimated
                ? language.claudeLocalSmartEstimateSourceLabel
                : language.claudeCombinedSourceLabel
        }
    }

    private static func selectedWindowID(
        windows: [SharedUsageWindowPresentation],
        previous: SharedUsageCardPresentation?,
        preferredID: String?,
        isStale: Bool,
        now: Date
    ) -> String? {
        let previousID = previous?.selectedWindowID
        // Keep obsolete windows in `windows` for truthful detail disclosure,
        // but never allow an already-ended quota epoch to drive the compact
        // card, status item, or Desktop Assistant selection.
        let eligibleWindows = windows.filter { window in
            window.resetsAt.map { $0 > now } ?? true
        }
        let finite = eligibleWindows.compactMap { window -> (SharedUsageWindowPresentation, Double)? in
            guard case let .finite(value) = window.remaining else { return nil }
            return (window, value)
        }

        if isStale,
           let preferredID,
           eligibleWindows.contains(where: { $0.id == preferredID }) {
            return preferredID
        }

        if isStale,
           let previousID,
           eligibleWindows.contains(where: { $0.id == previousID }) {
            return previousID
        }

        // Most-changeable rule. A spent window leads, because nothing runs
        // until it resets. Otherwise the window that fell furthest since the
        // last reading of the same epoch leads; with nothing to compare, the
        // shortest window does, since it moves most for the same use: five
        // hours before seven days. A low but still window no longer jumps
        // ahead of one that is moving.
        if let depleted = finite
            .filter({ $0.1 == 0 })
            .sorted(by: deterministicWindowOrder)
            .first {
            return depleted.0.id
        }

        if let previous {
            let previousPairs: [(String, (Double, Date?))] = previous.windows.compactMap {
                guard case let .finite(value) = $0.remaining else { return nil }
                return ($0.id, (value, $0.resetsAt))
            }
            let previousValues: [String: (Double, Date?)] = Dictionary(
                uniqueKeysWithValues: previousPairs
            )
            let positiveDecrements = finite.compactMap {
                current -> (window: SharedUsageWindowPresentation, decrement: Double, remaining: Double)? in
                guard let old = previousValues[current.0.id] else { return nil }
                guard sameEpoch(old.1, current.0.resetsAt) else { return nil }
                let decrement = max(0, old.0 - current.1)
                return decrement > 0 ? (current.0, decrement, current.1) : nil
            }
            if let winner = positiveDecrements.sorted(by: { lhs, rhs in
                if lhs.decrement != rhs.decrement {
                    return lhs.decrement > rhs.decrement
                }
                return deterministicWindowOrder((lhs.window, 0), (rhs.window, 0))
            }).first {
                return winner.window.id
            }
            if let previousID,
               eligibleWindows.contains(where: { window in
                   guard window.id == previousID else { return false }
                   if case .finite = window.remaining { return true }
                   return false
               }) {
                return previousID
            }
        }

        // Windows of one length (provider buckets that are not time windows)
        // have no rate to compare, so the lowest of them leads.
        if let shortest = finite.sorted(by: { lhs, rhs in
            let lhsRank = windowLengthRank(lhs.0), rhsRank = windowLengthRank(rhs.0)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs.1 == rhs.1 ? deterministicWindowOrder(lhs, rhs) : lhs.1 < rhs.1
        }).first {
            return shortest.0.id
        }
        if let unlimited = eligibleWindows.first(where: { $0.remaining == .unlimited }) {
            return unlimited.id
        }
        return eligibleWindows.first?.id
    }

    /// Two readings belong to one quota epoch when their resets agree to
    /// within ten minutes, so the same reset restated with other rounding, or
    /// by Claude's other source, still compares as one epoch. A real reset
    /// moves the time by hours.
    private static func sameEpoch(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): true
        case let (lhs?, rhs?): abs(lhs.timeIntervalSince(rhs)) <= 10 * 60
        default: false
        }
    }

    /// Shortest window first: it is the one that changes most for the same
    /// use, so it wins every otherwise-equal comparison.
    private static func deterministicWindowOrder(
        _ lhs: (SharedUsageWindowPresentation, Double),
        _ rhs: (SharedUsageWindowPresentation, Double)
    ) -> Bool {
        let lhsRank = windowLengthRank(lhs.0)
        let rhsRank = windowLengthRank(rhs.0)
        return lhsRank == rhsRank ? lhs.0.id < rhs.0.id : lhsRank < rhsRank
    }

    private static func windowLengthRank(_ window: SharedUsageWindowPresentation) -> Int {
        switch window.kind {
        case .fiveHour: 0
        case .sevenDay: 1
        default: 2
        }
    }

    private static func connectionStatus(_ state: AgentConnectorState) -> SharedConnectionStatus {
        switch state {
        case .ready: .connected
        case .waitingForFirstResponse: .transitional
        case .authenticationRequired: .authenticationRequired
        case .stale: .stale
        case .inactive: .disconnected
        case .unsupported: .unavailable
        case .failed: .failed
        }
    }

    private static func freshness(_ value: AgentConnectorFreshness) -> SharedUsageFreshness {
        switch value {
        case .fresh: .fresh
        case .cached: .cached
        case .stale: .stale
        case .unavailable: .unavailable
        }
    }
}

private extension SharedConnectionStatus {
    var accessibilityText: String {
        switch self {
        case .connected: "connected"
        case .transitional: "connecting"
        case .authenticationRequired: "authentication required"
        case .stale: "connection stale"
        case .disconnected: "disconnected"
        case .unavailable: "unavailable"
        case .failed: "connection failed"
        }
    }
}
