import AppKit
import Foundation
import SwiftUI
import Testing
@testable import CodexUsageMonitor
@testable import CodexUsageUI

@Suite("Usage simulator", .serialized)
@MainActor
struct UsageSimulatorTests {
    private let share = UsageSimulation.Agent(provider: "claude", name: "Claude", five: 4, week: 60)
    private let credits = UsageSimulation.Agent(provider: "libTV", name: "LibTV", usesCredits: true, credits: 300, fullCredits: 10_000)

    @Test("Events take effect in order, on their own agent, and stay in range")
    func events() {
        let simulation = UsageSimulation(agents: [share, credits], events: [
            .init(agent: credits.id, after: 3, change: .topUp, amount: 2_000),
            .init(after: 1, amount: 50),
            .init(agent: share.id, after: 5, amount: 400),
        ])
        #expect(simulation.agents(at: 0) == [share, credits])
        #expect(simulation.agents(at: 1).map(\.five).first == 50)
        #expect(simulation.agents(at: 1)[1].credits == 5_000)
        #expect(simulation.agents(at: 3)[1].credits == 7_000)
        #expect(simulation.agents(at: 9)[0].five == 100)
        #expect(simulation.times == [1, 3, 5])
    }

    @Test("Cards read as real ones do; two agents with one logo stay apart")
    func cards() throws {
        let made = UsageSimulation.Agent(name: "星云", five: 70, week: 80)
        let simulation = UsageSimulation(agents: [share, share.copy, credits, made], events: [.init(after: 1)])
        let cards = simulation.cards(at: 1, from: Date(), language: .english)
        #expect(Set(cards.map(\.id)).count == 4)
        #expect(cards[0].gauge?.primary?.remainingPercent == 100)
        #expect(cards[0].gauge?.primaryTier == .plenty)
        #expect(cards[2].gauge?.creditText == "10,000")
        #expect(cards[2].usageText(for: .minimalist) == "10k")
        #expect(cards[3].id.hasPrefix("made-up:星."))
    }

    @Test("A person's situation is kept; the simulator itself starts off")
    func kept() {
        let preferences = ApplicationPreferences.inMemory()
        let first = UsageSimulator()
        first.attach(preferences)
        first.simulation = UsageSimulation(agents: [credits], events: [], loops: true)
        first.setOn(true)
        let second = UsageSimulator()
        second.attach(preferences)
        #expect(second.simulation == first.simulation)
        #expect(!second.isOn)
    }

    @Test("A row can go while the cursor is in one of its fields", arguments: [0, 1, 2])
    func rowsGo(gone: Int) throws {
        let simulator = UsageSimulator()
        let rows = [UsageSimulation.Event(after: 1, amount: 0), .init(after: 2), .init(after: 3)]
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        // Its seconds, then its amount; each time the row leaves in motion,
        // so that its field is still there and asks once more.
        for field in 0..<2 {
            simulator.simulation = UsageSimulation(agents: [share], events: rows)
            let host = NSHostingView(rootView: ScrollView { SimulatorPane(simulator: simulator, language: .simplifiedChinese) }
                .frame(width: 520, height: 500))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }
            func draw(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
            func fields() -> [NSTextField] { all(host).compactMap { $0 as? NSTextField }.filter(\.isEditable) }
            draw(0.05)
            try #require(fields().count == 8)
            let edited = fields()[2 + gone * 2 + field]
            window.makeFirstResponder(edited)
            edited.currentEditor()?.insertText("35")
            draw(0.01)
            withAnimation(.easeOut(duration: 0.1)) { _ = simulator.simulation.events.remove(at: gone) }
            draw(0.02)
            window.makeFirstResponder(nil)
            draw(0.3)
            #expect(fields().count == 6)
            // What was typed into the row that went lands on no other.
            #expect(simulator.simulation.events.map(\.id) == rows.enumerated().filter { $0.offset != gone }.map(\.element.id))
            #expect(simulator.simulation.events == rows.enumerated().filter { $0.offset != gone }.map(\.element))
        }
    }

    @Test("A row that is gone still reads, and writing to it changes nothing")
    func rowGone() {
        let simulator = UsageSimulator()
        simulator.simulation = UsageSimulation(agents: [share, credits], events: [.init(after: 1), .init(after: 2)])
        let agent = simulator.row(\.agents, credits), event = simulator.row(\.events, simulator.simulation.events[1])
        agent.wrappedValue.credits = 500
        #expect(simulator.simulation.agents[1].credits == 500)
        simulator.simulation.agents.removeLast()
        simulator.simulation.events.removeFirst()
        // Still its own row, though it moved up.
        event.wrappedValue.amount = 40
        #expect(simulator.simulation.events.map(\.amount) == [40])
        #expect(agent.wrappedValue.id == credits.id)
        agent.wrappedValue.credits = 9
        #expect(simulator.simulation.agents == [share])
    }

    @Test("It borrows the assistant and gives the real readings back")
    func borrowsAssistant() throws {
        let defaults = try #require(UserDefaults(suiteName: "auv.simulator.\(UUID().uuidString)"))
        let controller = DesktopAssistantPanelController(defaults: defaults)
        defer { controller.tearDown() }
        controller.setEnabled(false)
        func real(_ percent: Double) -> DesktopAssistantCard {
            UsageSimulation.Agent(provider: "codex", name: "Codex", five: percent).card(
                resetsAt: Date(timeIntervalSince1970: 0), weekResetsAt: Date(timeIntervalSince1970: 0), language: .english)
        }
        let before = real(80)
        controller.update(cards: [before])
        #expect(!controller.isVisible)
        let made = UsageSimulation.sample.cards(at: -1, from: Date(), language: .english)
        controller.simulate(made)
        #expect(controller.isVisible)
        #expect(controller.shownAgentIDs == made.map(\.id))
        // A reading that comes in meanwhile waits.
        let after = real(20)
        controller.update(cards: [after])
        #expect(controller.shownAgentIDs == made.map(\.id))
        controller.simulate(nil)
        #expect(controller.shownAgentIDs == [after.id])
        #expect(!controller.isVisible)
    }

    @Test("A new reading keeps the panel's view, so that its cards can move")
    func keepsView() throws {
        let defaults = try #require(UserDefaults(suiteName: "auv.simulator.\(UUID().uuidString)"))
        let controller = DesktopAssistantPanelController(defaults: defaults)
        defer { controller.tearDown() }
        let simulation = UsageSimulation.sample
        controller.update(cards: simulation.cards(at: -1, from: Date(), language: .english))
        let view = controller.assistantPanelForTesting.contentView
        controller.update(cards: simulation.cards(at: 2, from: Date(), language: .english))
        #expect(controller.assistantPanelForTesting.contentView === view)
        controller.update(cards: Array(simulation.cards(at: 2, from: Date(), language: .english).dropLast()))
        #expect(controller.assistantPanelForTesting.contentView !== view)
    }
}

private extension UsageSimulation.Agent {
    var copy: Self { var copy = self; copy.id = UUID(); return copy }

    @Test("By hand: everyone at once, or only the chosen; the desktop follows, the start stays")
    @MainActor func changesByHand() throws {
        let simulator = UsageSimulator()
        let start = simulator.simulation
        simulator.add(10)
        #expect(simulator.cards == nil, "the desktop shows real readings until it is asked to")
        #expect(simulator.live[0].five == 14 && simulator.live[1].five == 19)
        #expect(simulator.live[2].credits == 1_510, "ten percent of a full 12,000")
        simulator.setOn(true)
        #expect(simulator.cards?.first?.remainingPercent == 14, "and then what is on the page")

        simulator.chosen = [simulator.live[1].id]
        simulator.fill()
        #expect(simulator.live[0].five == 14 && simulator.live[1].five == 100)
        simulator.add(-10)
        #expect(simulator.live[1].five == 90 && simulator.live[1].week == 36)
        #expect(simulator.cards?[1].remainingPercent == 90)
        for _ in 0..<20 { simulator.add(-10) }
        #expect(simulator.live[1].five == 0 && simulator.live[1].week >= 0)
        #expect(simulator.simulation == start)

        let gone = simulator.live[1].id
        simulator.simulation.agents.removeAll { $0.id == gone }
        #expect(simulator.chosen.isEmpty && simulator.live.count == start.agents.count - 1)
        simulator.setOn(false)
    }
}
