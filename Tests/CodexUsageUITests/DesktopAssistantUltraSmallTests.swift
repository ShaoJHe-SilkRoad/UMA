import AppKit
import Foundation
import Testing
@testable import CodexUsageMonitor
@testable import CodexUsageUI

@Suite("Desktop Assistant: Ultra Small and how many to show")
@MainActor
struct DesktopAssistantUltraSmallTests {
    private func card(_ id: String, _ percent: Double, week: Double? = nil) -> DesktopAssistantCard {
        DesktopAssistantCard(
            id: id, providerName: id, connectionState: .connected,
            selectedWindowShortLabel: "5H", selectedWindowAccessibilityLabel: "5H",
            usageValue: .finite(Int(percent)), remainingPercent: percent,
            severity: .normal, isStale: false, language: .simplifiedChinese,
            gauge: .make(fiveHour: UsageGaugeWindow(remainingPercent: percent),
                         sevenDay: UsageGaugeWindow(remainingPercent: week ?? 90))
        )
    }

    @Test("Ultra Small is used only once it is turned on")
    func densities() {
        let automatic = DesktopAssistantDensity.automatic
        let off = (1...8).map { automatic.resolvedDensity(visibleProviderCount: $0) }
        #expect(off == [.regular, .regular, .regular, .regular, .minimalist, .minimalist, .minimalist, .minimalist])
        let on = (1...8).map { automatic.resolvedDensity(visibleProviderCount: $0, allowsUltraSmall: true) }
        #expect(on == [.regular, .regular, .regular, .minimalist, .minimalist, .ultraSmall, .ultraSmall, .ultraSmall])
        #expect(DesktopAssistantDensity.minimalist.resolvedDensity(visibleProviderCount: 1) == .minimalist)
        #expect(DesktopAssistantDensity.minimalist.resolvedDensity(visibleProviderCount: 1, allowsUltraSmall: true) == .ultraSmall)
        #expect(DesktopAssistantDensity.regular.resolvedDensity(visibleProviderCount: 8, allowsUltraSmall: true) == .regular)
        #expect(!DesktopAssistantPreferences().allowsUltraSmall)
    }

    @Test("The dials stand two in a row", arguments: [(1, 34.0, 34.0), (2, 72, 34), (4, 72, 72), (7, 72, 148)])
    func size(count: Int, width: Double, height: Double) {
        #expect(DesktopAssistantMetrics.stackSize(for: .ultraSmall, rowCount: count) == CGSize(width: width, height: height))
    }

    @Test("The first agents show, and one running low is never left out")
    func limit() {
        let cards = [card("a", 80), card("b", 10), card("c", 70), card("d", 60), card("e", 15), card("f", 90, week: 5)]
        func ids(_ limit: Int, _ lowFirst: Bool = true) -> [String] {
            DesktopAssistantCard.shown(cards, limit: limit, lowFirst: lowFirst).map(\.id)
        }
        #expect(ids(0) == ["a", "b", "c", "d", "e", "f"])
        #expect(ids(8) == ["a", "b", "c", "d", "e", "f"])
        #expect(ids(3, false) == ["a", "b", "c"])
        // "e" takes the place of "c", "f" with little of its 7D left that of "a".
        #expect(ids(3) == ["b", "e", "f"])
        #expect(ids(4) == ["a", "b", "e", "f"])
        // No more places than were asked for, however many run low.
        #expect(ids(1) == ["b"])
        #expect(ids(2) == ["b", "e"])
    }

    @Test("The dial leaves out the percent sign; its tool tip has both windows")
    func figure() {
        #expect(DesktopAssistantDial.figure(card("claude", 83)) == "83")
        #expect(DesktopAssistantDial.toolTip(card("claude", 83, week: 54)) == "claude\n5H 83%\n7D 54%")
    }

    @Test("The window follows both settings, and remembers them")
    func controller() {
        let suite = "UltraSmall.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ApplicationPreferences.inMemory(seed: [
            DesktopAssistantPreferences.Keys.isEnabled: false,
            DesktopAssistantPreferences.Keys.density: DesktopAssistantDensity.minimalist.rawValue,
        ])
        let controller = DesktopAssistantPanelController(defaults: defaults)
        controller.bind(preferences: store)
        defer { controller.tearDown() }
        controller.update(cards: (0..<7).map { card("agent\($0)", 80) })
        #expect(controller.resolvedDensity == .minimalist)

        store.set(true, for: UMAApplicationPreferenceKeys.assistantAllowsUltraSmall)
        #expect(controller.resolvedDensity == .ultraSmall)
        #expect(controller.assistantPanelForTesting.frame.size == CGSize(width: 72, height: 148))

        store.set(4, for: UMAApplicationPreferenceKeys.assistantMaximumShown)
        #expect(controller.shownAgentIDs == ["agent0", "agent1", "agent2", "agent3"])
        #expect(controller.assistantPanelForTesting.frame.size == CGSize(width: 72, height: 72))

        // Running low, the last one comes in; recovered, it leaves again.
        controller.update(cards: (0..<7).map { card("agent\($0)", $0 == 6 ? 5 : 80) })
        #expect(controller.shownAgentIDs == ["agent0", "agent1", "agent2", "agent6"])
        controller.update(cards: (0..<7).map { card("agent\($0)", 80) })
        #expect(controller.shownAgentIDs == ["agent0", "agent1", "agent2", "agent3"])

        controller.setAllowsUltraSmall(false)
        #expect(controller.resolvedDensity == .minimalist)
        #expect(!store.value(for: UMAApplicationPreferenceKeys.assistantAllowsUltraSmall))
        #expect(store.value(for: UMAApplicationPreferenceKeys.assistantMaximumShown) == 4)
    }
}
