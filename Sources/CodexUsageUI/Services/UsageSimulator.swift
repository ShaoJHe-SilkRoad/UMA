import Foundation
import SwiftUI

/// A made-up situation for the Desktop Assistant: which agents there are,
/// what they have left, and what happens to it when. Kept as plain data; it
/// never meets a real reading.
public struct UsageSimulation: Codable, Equatable, Sendable {
    public struct Agent: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        /// A real agent's key for its logo; empty for one made up.
        public var provider = ""
        public var name = ""
        public var usesCredits = false
        public var five = 8.0
        public var week = 60.0
        public var credits = 300.0
        public var fullCredits = 12_000.0
    }

    public struct Event: Codable, Equatable, Identifiable, Sendable {
        public enum Change: String, Codable, Sendable { case becomes, topUp }
        public var id = UUID()
        /// Nil is every agent.
        public var agent: UUID?
        public var after = 2.0
        /// `becomes` is a share of the allowance; `topUp` a number of credits.
        public var change = Change.becomes
        public var amount = 100.0
    }

    public var agents: [Agent]
    public var events: [Event]
    public var loops = false

    public init(agents: [Agent], events: [Event], loops: Bool = false) {
        self.agents = agents
        self.events = events
        self.loops = loops
    }

    /// Four agents nearly out, and everything back two seconds later.
    public static let sample = UsageSimulation(
        agents: [Agent(provider: "claude", name: "Claude", five: 4, week: 62),
                 Agent(provider: "codex", name: "Codex", five: 9, week: 38),
                 Agent(provider: "libtv", name: "LibTV", usesCredits: true, credits: 310),
                 Agent(provider: "gemini", name: "Gemini", five: 31, week: 74)],
        events: [Event(after: 2, amount: 100)]
    )

    /// The agents as they stand so many seconds in.
    public func agents(at seconds: Double) -> [Agent] {
        var now = agents
        for event in events.sorted(by: { $0.after < $1.after }) where event.after <= seconds {
            for index in now.indices where event.agent == nil || event.agent == now[index].id {
                switch event.change {
                case .becomes where now[index].usesCredits:
                    now[index].credits = (now[index].fullCredits * Self.share(event.amount) / 100).rounded()
                case .becomes:
                    now[index].five = Self.share(event.amount)
                case .topUp where now[index].usesCredits:
                    now[index].credits = max(0, now[index].credits + event.amount)
                case .topUp:
                    break
                }
            }
        }
        return now
    }

    /// When something happens, in order, each time once.
    public var times: [Double] { Set(events.map { max(0, $0.after) }).sorted() }

    static func share(_ value: Double) -> Double { value.isFinite ? min(100, max(0, value)) : 0 }

    public func cards(at seconds: Double, from start: Date, language: AppLanguage) -> [DesktopAssistantCard] {
        cards(for: agents(at: seconds), from: start, language: language)
    }

    /// The agents with other readings than they started with.
    func cards(for now: [Agent], from start: Date, language: AppLanguage) -> [DesktopAssistantCard] {
        zip(agents, now).map { first, agent in
            // A restored window starts its five hours again.
            let restored = agent.five > first.five
            return agent.card(resetsAt: start.addingTimeInterval(restored ? 5 * 3_600 : 20 * 60),
                              weekResetsAt: start.addingTimeInterval(80 * 3_600), language: language)
        }
    }
}

extension UsageSimulation.Agent {
    /// Keeps two agents with one logo apart; a made-up one shows its initial.
    var cardID: String {
        let initial = name.trimmingCharacters(in: .whitespaces).first.map { $0 == "." ? "?" : String($0).uppercased() } ?? "?"
        return (provider.isEmpty ? DesktopAgentLogo.madeUpPrefix + initial : provider) + "." + id.uuidString
    }

    func card(resetsAt: Date, weekResetsAt: Date, language: AppLanguage) -> DesktopAssistantCard {
        let shown = name.trimmingCharacters(in: .whitespaces)
        if usesCredits {
            let full = max(1, fullCredits), left = max(0, credits), percent = min(100, left / full * 100)
            let amount = Decimal(left.rounded())
            return DesktopAssistantCard(
                id: cardID, providerName: shown, connectionState: .connected, selectedWindowShortLabel: "",
                selectedWindowAccessibilityLabel: "", usageValue: .credits(CreditFormatter.compact(amount)),
                regularUsageText: CreditFormatter.exact(amount, language: language), availableCredits: amount,
                severity: percent < 20 ? .critical : .normal, isStale: false, language: language,
                gauge: .credits(text: CreditFormatter.exact(amount, language: language),
                                unit: language == .simplifiedChinese ? "积分" : "Credits",
                                isLow: percent < 20, refreshesAt: weekResetsAt, estimatedPercent: percent))
        }
        let five = UsageSimulation.share(five), week = UsageSimulation.share(week)
        return DesktopAssistantCard(
            id: cardID, providerName: shown, connectionState: .connected, selectedWindowShortLabel: "5H",
            selectedWindowAccessibilityLabel: language == .simplifiedChinese ? "五小时额度窗口" : "five-hour window",
            selectedWindowResetAt: resetsAt, usageValue: .finite(Int(five.rounded())), remainingPercent: five,
            severity: five < 20 ? .critical : .normal, isStale: false, language: language,
            gauge: .make(fiveHour: UsageGaugeWindow(remainingPercent: five, resetsAt: resetsAt),
                         sevenDay: UsageGaugeWindow(remainingPercent: week, resetsAt: weekResetsAt)))
    }
}

/// Runs a simulation. Only the Desktop Assistant listens; it is off at every
/// start of AUV.
@MainActor
public final class UsageSimulator: ObservableObject {
    public static let shared = UsageSimulator()

    /// What the assistant shows instead of its readings; nil while off.
    @Published public private(set) var cards: [DesktopAssistantCard]?
    @Published public private(set) var isPlaying = false
    /// Where the agents stand right now, played or moved by hand.
    @Published public private(set) var live = UsageSimulation.sample.agents
    /// Whom a change by hand is for; none is everyone.
    @Published var chosen: Set<UUID> = []
    /// A refresh by hand that found nothing new.
    @Published public private(set) var refreshed: Date?
    private var began = Date()
    @Published public var simulation = UsageSimulation.sample {
        didSet {
            guard simulation != oldValue else { return }
            save()
            // Repeat may be turned on and off while it plays.
            var same = simulation
            same.loops = oldValue.loops
            if same == oldValue { return }
            chosen.formIntersection(simulation.agents.map(\.id))
            if isPlaying { stop() } else { showStart() }
        }
    }
    public var language = AppLanguage.simplifiedChinese { didSet { if language != oldValue, !isPlaying { showStart() } } }

    private var preferences: ApplicationPreferences?
    private var play: Task<Void, Never>?
    /// The last state stays a while before a loop begins again.
    static let rest = 3.0

    public init() {}

    public var isOn: Bool { cards != nil }

    /// The person's own situation, kept between starts.
    public func attach(_ preferences: ApplicationPreferences) {
        self.preferences = preferences
        let saved = preferences.value(for: UMAApplicationPreferenceKeys.simulation)
        if let data = saved.data(using: .utf8), let kept = try? JSONDecoder().decode(UsageSimulation.self, from: data) {
            simulation = kept
        }
    }

    public func setOn(_ on: Bool) {
        guard on != isOn else { return }
        play?.cancel()
        isPlaying = false
        cards = on ? simulation.cards(for: live, from: began, language: language) : nil
    }

    // MARK: By hand

    /// So many parts in a hundred more or less, at once, for the chosen ones.
    /// 7D goes along a little, as it does with real use.
    func add(_ percent: Double) {
        change { agent in
            if agent.usesCredits {
                agent.credits = min(agent.fullCredits, max(0, (agent.credits + agent.fullCredits * percent / 100).rounded()))
            } else {
                agent.five = UsageSimulation.share(agent.five + percent)
                if percent < 0 { agent.week = UsageSimulation.share(agent.week + percent / 5) }
            }
        }
    }

    func fill() {
        change { agent in
            if agent.usesCredits { agent.credits = max(agent.credits, agent.fullCredits) } else { agent.five = 100 }
        }
    }

    /// A refresh that finds everything as it was.
    func refreshUnchanged() { refreshed = Date() }

    private func change(_ body: (inout UsageSimulation.Agent) -> Void) {
        play?.cancel()
        if isPlaying { isPlaying = false }
        var now = live
        for index in now.indices where chosen.isEmpty || chosen.contains(now[index].id) { body(&now[index]) }
        show(now)
    }

    private func show(_ now: [UsageSimulation.Agent]) {
        if live != now { live = now }
        if isOn { cards = simulation.cards(for: now, from: began, language: language) }
    }

    /// The agents as cards, also while the Desktop Assistant shows real ones.
    var board: [DesktopAssistantCard] { simulation.cards(for: live, from: began, language: language) }

    public func start() {
        play?.cancel()
        if !isOn { setOn(true) }
        isPlaying = true
        play = Task { [weak self] in
            // From a finished run, let the levels go back down first.
            if self?.returnToStart() == true { try? await Task.sleep(for: .seconds(0.8)) }
            repeat {
                guard let self, !Task.isCancelled else { return }
                let simulation = self.simulation, begun = Date()
                self.began = begun
                for time in simulation.times {
                    try? await Task.sleep(for: .seconds(max(0, begun.addingTimeInterval(time).timeIntervalSinceNow)))
                    if Task.isCancelled { return }
                    self.show(simulation.agents(at: time))
                }
                guard self.simulation.loops else { break }
                try? await Task.sleep(for: .seconds(Self.rest))
                if Task.isCancelled { return }
                self.showStart()
            } while true
            self?.isPlaying = false
        }
    }

    public func stop() {
        play?.cancel()
        isPlaying = false
        showStart()
    }

    @discardableResult
    private func returnToStart() -> Bool {
        let before = live
        began = Date()
        show(simulation.agents(at: -1))
        return before != live
    }

    private func showStart() { returnToStart() }

    /// One row for the settings to edit, found by its ID each time. A field
    /// may ask once more after its row is gone (it leaves in motion): it then
    /// reads what the row last was, and what it writes goes nowhere.
    func row<Row: Identifiable>(_ rows: WritableKeyPath<UsageSimulation, [Row]>, _ row: Row) -> Binding<Row> {
        Binding(
            get: { self.simulation[keyPath: rows].first { $0.id == row.id } ?? row },
            set: { new in
                guard let place = self.simulation[keyPath: rows].firstIndex(where: { $0.id == row.id }) else { return }
                self.simulation[keyPath: rows][place] = new
            }
        )
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(simulation) else { return }
        preferences?.set(String(decoding: data, as: UTF8.self), for: UMAApplicationPreferenceKeys.simulation)
    }
}
