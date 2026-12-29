import Combine
import Foundation

/// Fill Up by hand: an agent whose allowance came back keeps its old card on
/// the desktop until the person fills it up. Only the Desktop Assistant asks;
/// readings, the main window and the menu bar are always current.
public struct UsageFillUp: Sendable {
    /// What a waiting agent's card goes on showing.
    public private(set) var waiting: [String: DesktopAssistantCard] = [:]
    /// Agents that have just been filled up, and when that was read. Their
    /// characters cheer until the next reading.
    public private(set) var cheering: [String: Date] = [:]
    private var last: [String: DesktopAssistantCard] = [:]
    private var lastRead: [String: Date] = [:]

    public init() {}

    /// Takes in new readings; those that came back start to wait.
    /// - Parameter readAt: when each was read, where that is known.
    public mutating func admit(_ cards: [DesktopAssistantCard], isOn: Bool, readAt: [String: Date] = [:], now: Date = Date()) {
        defer {
            last = Dictionary(cards.map { card in (card.id, last[card.id].flatMap { Self.isGap(from: $0, to: card) ? $0 : nil } ?? card) }, uniquingKeysWith: { $1 })
            lastRead = readAt
        }
        cheering = cheering.filter { id, since in
            guard let card = cards.first(where: { $0.id == id }) else { return false }
            // One refresh may bring a reading in two steps.
            return readAt[id].map { $0.timeIntervalSince(since) < 10 } ?? (card == last[id])
        }
        guard isOn else {
            waiting = [:]
            for card in cards {
                guard let old = last[card.id], Self.cameBack(from: old, to: card, now: now), (card.gauge?.primary?.remainingPercent ?? 0) >= 95 else { continue }
                cheering[card.id] = readAt[card.id] ?? now
            }
            return
        }
        waiting = waiting.filter { id, _ in cards.contains { $0.id == id } }
        for card in cards {
            if let held = waiting[card.id] {
                // Used again before it was filled up, there is nothing left to fill.
                if held.language != card.language || !Self.isGap(from: held, to: card) && !Self.isWorthFilling(from: held, to: card) { waiting[card.id] = nil }
            } else if let old = last[card.id], old.language == card.language, Self.cameBack(from: old, to: card, now: now) {
                waiting[card.id] = old
            }
        }
    }

    public mutating func fill(_ ids: some Sequence<String>) {
        for id in ids where waiting.removeValue(forKey: id) != nil { cheering[id] = lastRead[id] ?? Date() }
    }

    public mutating func clear() {
        waiting = [:]
        cheering = [:]
        last = [:]
        lastRead = [:]
    }

    /// The cards as the desktop shows them.
    public func standing(in cards: [DesktopAssistantCard]) -> [DesktopAssistantCard] {
        cards.map { waiting[$0.id] ?? $0 }
    }

    // MARK: Rules

    /// Says nothing yet about what came back: the five hours are over and
    /// not read anew, so for a while only the week is known, or an old figure.
    private static func isGap(from old: DesktopAssistantCard, to new: DesktopAssistantCard) -> Bool {
        guard let before = old.gauge, before.lead != .unavailable, !before.isOutdated else { return false }
        guard let after = new.gauge, after.lead != .unavailable, !after.isOutdated else { return true }
        return before.lead == .fiveHour && after.lead == .sevenDay
    }

    private static func rise(_ old: UsageGaugeWindow?, _ new: UsageGaugeWindow?) -> Double {
        guard let old = old?.remainingPercent, let new = new?.remainingPercent else { return 0 }
        return new - old
    }

    static func isWorthFilling(from old: DesktopAssistantCard, to new: DesktopAssistantCard) -> Bool {
        guard let old = old.gauge, let new = new.gauge, old.lead == new.lead else { return false }
        return UsageGaugeMotion.isRefill(primary: rise(old.primary, new.primary), secondary: rise(old.secondary, new.secondary))
    }

    /// A reset or a top-up, not a better reading of the same window: that
    /// one keeps its reset time.
    static func cameBack(from old: DesktopAssistantCard, to new: DesktopAssistantCard, now: Date) -> Bool {
        guard isWorthFilling(from: old, to: new), let before = old.gauge, let after = new.gauge, !after.isOutdated else { return false }
        if after.lead == .credits { return true }
        func restarted(_ old: UsageGaugeWindow?, _ new: UsageGaugeWindow?) -> Bool {
            guard rise(old, new) >= UsageGaugeMotion.refillRise else { return false }
            guard let was = old?.resetsAt, was > now.addingTimeInterval(60), let next = new?.resetsAt else { return true }
            return next.timeIntervalSince(was) > 30 * 60
        }
        return restarted(before.primary, after.primary) || restarted(before.secondary, after.secondary)
    }
}

/// Who cheers now, for every place that shows a character.
@MainActor
public final class UsageCheer: ObservableObject {
    public static let shared = UsageCheer()
    @Published private var agents: Set<String> = []

    init() {}

    public func set(_ ids: some Sequence<String>, simulated: some Sequence<String> = [String]()) {
        // A made-up agent never stirs the real one of the same name.
        let new = Set(ids).union(ids.map(AUVThemeSet.key)).union(simulated)
        if new != agents { agents = new }
    }

    func holds(_ providerID: String) -> Bool { agents.contains(providerID) || agents.contains(AUVThemeSet.key(providerID)) }
}
