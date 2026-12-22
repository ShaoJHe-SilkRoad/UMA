import Foundation

/// How long the person has been working with their agents without a break, by
/// the clock on the wall. It starts with the first figure that goes down and
/// ends once none has for `AUVBreakSettings.breakPause`; short waits in between
/// count, as time goes on in them too.
struct AUVUseClock: Codable, Equatable, Sendable {
    /// Nil while nobody is at work.
    private(set) var since: Date?
    private var lastUseAt: Date?
    private var lastReadAt: Date?
    /// How many reminders of `every` seconds this stretch has had.
    private var reminded = 0
    private var every: TimeInterval?

    init() {}

    /// A reading came in.
    /// - Parameter isUse: a figure went down since the reading before.
    mutating func read(at now: Date, isUse: Bool, settings: AUVBreakSettings) {
        endIfPaused(at: now, settings: settings)
        if isUse {
            if since == nil {
                // The use lies between the reading before and this one.
                since = max(lastReadAt ?? now, now.addingTimeInterval(-settings.refreshSpacing))
                reminded = 0
            }
            lastUseAt = now
        }
        lastReadAt = now
    }

    /// The time worked when a reminder is due now, else nil. Each is given
    /// once, and not to someone who may just have stopped: then it waits for
    /// the next use.
    mutating func reminder(at now: Date, settings: AUVBreakSettings) -> TimeInterval? {
        endIfPaused(at: now, settings: settings)
        guard let since, let lastUseAt, let wanted = settings.breakEvery else { return nil }
        let count = AUVBreakReminder.count(since: since, every: wanted, now: now)
        // A new spacing counts from its next turn, not at once for the past.
        if every != wanted {
            if every != nil { reminded = count }
            every = wanted
        }
        guard count > reminded,
              now.timeIntervalSince(lastUseAt) <= settings.refreshSpacing + AUVBreakSettings.refreshSlack else { return nil }
        reminded = count
        return TimeInterval(count) * wanted
    }

    /// When to look again although no reading comes in.
    func nextCheck(after now: Date, settings: AUVBreakSettings) -> Date? {
        guard let since, let lastUseAt, let every = settings.breakEvery else { return nil }
        return min(AUVBreakReminder.next(since: since, every: every, now: now), lastUseAt.addingTimeInterval(settings.breakPause))
    }

    private mutating func endIfPaused(at now: Date, settings: AUVBreakSettings) {
        guard let lastUseAt, now.timeIntervalSince(lastUseAt) >= settings.breakPause else { return }
        (since, self.lastUseAt, reminded) = (nil, nil, 0)
    }

    /// Whether any agent has less left than before: someone used it. A window
    /// that starts over has more, and one without a limit never tells.
    static func isUse(from before: [AUVUseReading], to after: [AUVUseReading]) -> Bool {
        after.contains { card in
            guard let old = before.first(where: { $0.agentID == card.agentID }) else { return false }
            if let now = card.credits, let then = old.credits, now < then { return true }
            return card.windows.contains { id, now in old.windows[id].map { now < $0 } ?? false }
        }
    }
}

enum AUVBreakReminder {
    /// How long a message stays on a screen nobody touches.
    static let staysFor: TimeInterval = 15
    /// How late one that could not show in time still may.
    static let isDueFor: TimeInterval = 10 * 60

    /// How many reminders were due by now.
    static func count(since: Date, every: TimeInterval, now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(since) / every))
    }

    static func next(since: Date, every: TimeInterval, now: Date) -> Date {
        since.addingTimeInterval(TimeInterval(count(since: since, every: every, now: now) + 1) * every)
    }

    static func title(chinese: Bool) -> String { chinese ? "该歇一会儿了" : "Time for a break" }

    static func text(worked: TimeInterval, chinese: Bool) -> String {
        chinese ? "已经连续用了 \(duration(worked, chinese: true))，起来走走。"
            : "You've been at it for \(duration(worked, chinese: false)). Get up and walk around."
    }

    /// "30 分钟", "1 小时", "1.5 小时"
    static func duration(_ interval: TimeInterval, chinese: Bool) -> String {
        let minutes = Int((interval / 60).rounded())
        if minutes < 60 { return chinese ? "\(minutes) 分钟" : "\(minutes) minutes" }
        let hours = minutes % 60 == 0 ? "\(minutes / 60)" : String(format: "%.1f", Double(minutes) / 60)
        return chinese ? "\(hours) 小时" : hours == "1" ? "1 hour" : "\(hours) hours"
    }
}

/// The break settings, and how often AUV refreshes by itself.
struct AUVBreakSettings: Equatable, Sendable {
    static let breakOff = "off"
    static let breakChoices = [breakOff, "30", "60", "90", "120"]
    /// From the system, or a line on this Mac's own screen.
    static let breakAsNotification = "notification"
    static let breakOnScreen = "screen"
    static let refreshSlack: TimeInterval = 2 * 60

    var every = breakOff
    var style = breakAsNotification
    /// Seconds between two of AUV's own refreshes; nil while it does not
    /// refresh by itself.
    var automaticRefresh: TimeInterval?

    /// Nil while reminders are off.
    var breakEvery: TimeInterval? { Self.breakChoices.contains(every) ? Double(every).map { $0 * 60 } : nil }
    var refreshSpacing: TimeInterval { automaticRefresh ?? 10 * 60 }
    /// How long nobody is at work before it counts as a break: twenty minutes,
    /// or two refreshes, since one alone may just miss the use; and a little
    /// more, as a refresh is seldom on the second.
    var breakPause: TimeInterval { max(20 * 60, refreshSpacing * 2) + Self.refreshSlack }
}

/// What a card had left when it was read.
struct AUVUseReading: Equatable, Sendable {
    let agentID: String
    var credits: Double?
    /// The percentage left, by window. One without a limit is left out.
    var windows: [String: Double] = [:]

    var hasFigures: Bool { credits != nil || !windows.isEmpty }
}

extension AUVUseReading {
    init(card: SharedUsageCardPresentation) {
        agentID = card.id
        if let availability = card.availability, case let .credits(balance) = availability.value {
            credits = NSDecimalNumber(decimal: balance.remaining).doubleValue
        }
        for window in card.windows { windows[window.id] = window.remaining.finitePercent }
    }
}
