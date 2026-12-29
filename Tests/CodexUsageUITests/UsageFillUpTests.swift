import AppKit
import AVFoundation
import Foundation
import SwiftUI
import Testing
@testable import CodexUsageMonitor
@testable import CodexUsageUI

@Suite("Fill Up by hand", .serialized)
@MainActor
struct UsageFillUpTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func card(_ five: Double, week: Double = 60, resets: Double? = 1, weekResets: Double = 80, id: String = "codex") -> DesktopAssistantCard {
        DesktopAssistantCard(
            id: id, providerName: id.capitalized, connectionState: .connected, selectedWindowShortLabel: "5H",
            selectedWindowAccessibilityLabel: "five-hour window", usageValue: .finite(Int(five)), remainingPercent: five,
            severity: .normal, isStale: false,
            gauge: .make(fiveHour: .init(remainingPercent: five, resetsAt: resets.map { now.addingTimeInterval($0 * 3_600) }),
                         sevenDay: .init(remainingPercent: week, resetsAt: now.addingTimeInterval(weekResets * 3_600))))
    }

    private func credits(_ percent: Double) -> DesktopAssistantCard {
        DesktopAssistantCard(id: "libtv", providerName: "LibTV", connectionState: .connected, selectedWindowShortLabel: "",
                             selectedWindowAccessibilityLabel: "", usageValue: .credits("\(percent)"), severity: .normal, isStale: false,
                             gauge: .credits(text: "\(percent)", unit: "Credits", isLow: false, refreshesAt: nil, estimatedPercent: percent))
    }

    @Test("A reset or a top-up waits; use, a small rise and a better reading do not")
    func whatWaits() {
        func waits(_ old: DesktopAssistantCard, _ new: DesktopAssistantCard, at time: Date? = nil) -> Bool {
            var fillUp = UsageFillUp()
            fillUp.admit([old], isOn: true, now: time ?? now)
            fillUp.admit([new], isOn: true, now: time ?? now)
            return fillUp.waiting[old.id] == old
        }
        #expect(waits(card(8), card(100, resets: 6)))
        // Once its time has passed, whatever the new reset says.
        #expect(waits(card(8), card(100, resets: nil), at: now.addingTimeInterval(2 * 3_600)))
        // The week came back while the five hours were full.
        #expect(waits(card(100, week: 5), card(100, week: 100, weekResets: 248)))
        #expect(waits(credits(3), credits(60)))
        // The same window read better: its reset time is the same.
        #expect(!waits(card(48), card(74)))
        #expect(!waits(card(60), card(40)))
        #expect(!waits(card(92), card(100, resets: 6)))
        // Off, nothing waits.
        var off = UsageFillUp()
        off.admit([card(8)], isOn: false, now: now)
        off.admit([card(100, resets: 6)], isOn: false, now: now)
        #expect(off.waiting.isEmpty)
    }

    @Test("It keeps the old card, follows new readings underneath, and lets go")
    func waiting() {
        var fillUp = UsageFillUp()
        let low = card(8), other = card(50, id: "grok")
        fillUp.admit([low, other], isOn: true, now: now)
        fillUp.admit([card(100, resets: 6), other], isOn: true, now: now)
        #expect(fillUp.standing(in: [card(100, resets: 6), other]) == [low, other])
        // Used meanwhile: still worth filling, up to what is left now.
        fillUp.admit([card(70, resets: 6), other], isOn: true, now: now)
        #expect(fillUp.standing(in: [card(70, resets: 6), other])[0] == low)
        // Used up again before it was filled: the truth comes back by itself.
        fillUp.admit([card(12, resets: 6), other], isOn: true, now: now)
        #expect(fillUp.waiting.isEmpty)
        // An agent that is no longer shown does not wait.
        fillUp.admit([card(100, resets: 12), other], isOn: true, now: now)
        #expect(fillUp.waiting.count == 1)
        fillUp.admit([other], isOn: true, now: now)
        #expect(fillUp.waiting.isEmpty)
    }

    @Test("Characters cheer from the filling up to the next reading, and at no other time")
    func cheering() {
        let first = now, second = now.addingTimeInterval(300), third = now.addingTimeInterval(600)
        let full = card(100, resets: 6)
        // By itself, as soon as a refresh finds it full again.
        var fillUp = UsageFillUp()
        fillUp.admit([full], isOn: false, readAt: ["codex": first], now: first)
        #expect(fillUp.cheering.isEmpty, "full from the start is nothing new")
        fillUp.admit([card(8)], isOn: false, readAt: ["codex": first], now: first)
        fillUp.admit([full], isOn: false, readAt: ["codex": second], now: second)
        #expect(fillUp.cheering.keys.sorted() == ["codex"])
        // The same reading again, or its second step, changes nothing.
        fillUp.admit([full], isOn: false, readAt: ["codex": second.addingTimeInterval(3)], now: second)
        #expect(!fillUp.cheering.isEmpty)
        fillUp.admit([full], isOn: false, readAt: ["codex": third], now: third)
        #expect(fillUp.cheering.isEmpty)

        // With Fill Up only after the click, until the next reading.
        var byHand = UsageFillUp()
        byHand.admit([card(8)], isOn: true, readAt: ["codex": first], now: first)
        byHand.admit([full], isOn: true, readAt: ["codex": second], now: second)
        #expect(byHand.cheering.isEmpty && byHand.waiting.count == 1)
        byHand.fill(["codex"])
        #expect(byHand.cheering == ["codex": second])
        byHand.admit([full], isOn: true, readAt: ["codex": third], now: third)
        #expect(byHand.cheering.isEmpty)

        // The simulator has no reading times: until something changes.
        var made = UsageFillUp()
        made.admit([card(8)], isOn: false, now: now)
        made.admit([full], isOn: false, now: now)
        made.admit([full], isOn: false, now: now)
        #expect(!made.cheering.isEmpty)
        made.admit([card(97, resets: 6)], isOn: false, now: now)
        #expect(made.cheering.isEmpty)
    }

    @Test("A reset is not missed when only the week, or an old figure, is known for a while", arguments: [true, false])
    func gap(isOn: Bool) {
        let full = card(100, resets: 6), low = card(8), later = now.addingTimeInterval(2 * 3_600)
        func with(_ gauge: UsageGaugeReading) -> DesktopAssistantCard {
            DesktopAssistantCard(id: "codex", providerName: "Codex", connectionState: .connected, selectedWindowShortLabel: "7D",
                                 selectedWindowAccessibilityLabel: "", usageValue: .finite(60), remainingPercent: 60, severity: .normal, isStale: false, gauge: gauge)
        }
        let weekOnly = with(.make(fiveHour: nil, sevenDay: .init(remainingPercent: 60, resetsAt: now.addingTimeInterval(80 * 3_600))))
        let old = with(.make(fiveHour: .init(remainingPercent: 100, resetsAt: nil), sevenDay: .init(remainingPercent: 60, resetsAt: nil), isOutdated: true))
        for between in [weekOnly, old] {
            var fillUp = UsageFillUp()
            fillUp.admit([low], isOn: isOn, readAt: ["codex": now], now: now)
            fillUp.admit([between], isOn: isOn, readAt: ["codex": now], now: later)
            fillUp.admit([between], isOn: isOn, readAt: ["codex": now], now: later)
            #expect(fillUp.waiting.isEmpty && fillUp.cheering.isEmpty)
            fillUp.admit([full], isOn: isOn, readAt: ["codex": later], now: later)
            #expect(fillUp.waiting.isEmpty != isOn && fillUp.cheering.isEmpty == isOn)
            // One that waits goes on waiting through it.
            fillUp.admit([between], isOn: isOn, readAt: ["codex": later], now: later)
            #expect(fillUp.waiting.isEmpty != isOn)
        }
    }

    @Test("Only a card one can see waits; the simulator leaves what waits alone and ends when the assistant is hidden")
    func waitsWhereSeen() throws {
        let preferences = ApplicationPreferences.inMemory()
        preferences.set(true, for: UMAApplicationPreferenceKeys.assistantFillUp)
        let controller = DesktopAssistantPanelController(defaults: try #require(UserDefaults(suiteName: "auv.fillup.\(UUID().uuidString)")))
        controller.bind(preferences: preferences)
        defer { controller.tearDown() }
        var ended = 0
        controller.onEndSimulation = { ended += 1; controller.simulate(nil) }
        controller.update(cards: [card(8)])
        controller.update(cards: [card(100, resets: 600_000)])
        #expect(controller.waitingAgentIDs == ["codex"])
        // A real card waits on underneath, and a made-up one by itself.
        controller.simulate([card(5, id: "a.1")])
        #expect(controller.waitingAgentIDs.isEmpty)
        controller.update(cards: [card(99, resets: 600_000)])
        controller.simulate(nil)
        #expect(controller.waitingAgentIDs == ["codex"])
        // Hidden, it goes on; seen again, it says what was read.
        controller.simulate([card(5, id: "a.1")])
        controller.toggleVisibility()
        #expect(ended == 1 && !controller.isVisible && controller.waitingAgentIDs.isEmpty)
        controller.toggleVisibility()
        #expect(controller.isVisible && controller.waitingAgentIDs.isEmpty)
        // Switched off, nothing waits unseen, and the character cheers by itself.
        controller.setEnabled(false)
        controller.update(cards: [card(8, resets: 600_000)])
        controller.update(cards: [card(100, resets: 1_200_000)])
        #expect(controller.waitingAgentIDs.isEmpty && UsageCheer.shared.holds("codex"))
        controller.update(cards: [])
    }

    @Test("The button stands beside its card; a click shows the new reading", arguments: [DesktopAssistantDensity.regular, .minimalist])
    func button(density: DesktopAssistantDensity) async throws {
        let preferences = ApplicationPreferences.inMemory()
        preferences.set(true, for: UMAApplicationPreferenceKeys.assistantFillUp)
        preferences.set(density.rawValue, for: UMAApplicationPreferenceKeys.assistantDensity)
        let controller = DesktopAssistantPanelController(defaults: try #require(UserDefaults(suiteName: "auv.fillup.\(UUID().uuidString)")))
        controller.bind(preferences: preferences)
        defer { controller.tearDown() }
        let main = controller.assistantPanelForTesting
        func shown() throws -> [Double?] {
            try #require(main.contentView as? NSHostingViewOfStage).rootView.stage.cards.map(\.remainingPercent)
        }
        controller.update(cards: [card(50, id: "grok"), card(8)])
        let frame = main.frame
        #expect(controller.waitingAgentIDs.isEmpty)
        controller.update(cards: [card(50, id: "grok"), card(100, resets: 600_000)])
        #expect(controller.waitingAgentIDs == ["codex"])
        #expect(try shown() == [50, 8])
        // The assistant itself neither grows nor moves.
        #expect(main.frame == frame)
        let buttons = controller.fillUpPanelForTesting
        #expect(buttons.isVisible && buttons.window.parent === main)
        #expect(buttons.model.rows.map(\.agents) == [[], ["codex"]])
        // A real click on it, in the second row.
        let window = buttons.window
        try await Task.sleep(for: .seconds(0.7))
        let row = DesktopAssistantMetrics.size(for: density == .regular ? .regular : .minimalist).height
        let point = NSPoint(x: window.frame.width / 2, y: DesktopAssistantFillUpView.margin + row / 2)
        for (type, pressure) in [(NSEvent.EventType.leftMouseDown, Float(1)), (.leftMouseUp, 0)] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: pressure)))
            try await Task.sleep(for: .seconds(0.05))
        }
        #expect(controller.waitingAgentIDs.isEmpty)
        #expect(try shown() == [50, 100])
        try await Task.sleep(for: .seconds(0.8))
        #expect(!buttons.isVisible)
    }

    @Test("Switched off while one waits, the desktop shows what was read")
    func switchedOff() throws {
        let preferences = ApplicationPreferences.inMemory()
        preferences.set(true, for: UMAApplicationPreferenceKeys.assistantFillUp)
        let controller = DesktopAssistantPanelController(defaults: try #require(UserDefaults(suiteName: "auv.fillup.\(UUID().uuidString)")))
        controller.bind(preferences: preferences)
        defer { controller.tearDown() }
        controller.update(cards: [card(8)])
        controller.update(cards: [card(100, resets: 600_000)])
        #expect(!controller.waitingAgentIDs.isEmpty)
        preferences.set(false, for: UMAApplicationPreferenceKeys.assistantFillUp)
        #expect(controller.waitingAgentIDs.isEmpty)
    }

    @Test("The buttons go to the side with room, and never off the screen")
    func side() {
        let screen = NSRect(x: 0, y: 0, width: 1_000, height: 800)
        let (right, isRight) = DesktopAssistantFillUpPanel.frame(beside: NSRect(x: 300, y: 100, width: 240, height: 120), width: 62, in: screen)
        #expect(isRight && right.minX == 540 && right.height == 120 + DesktopAssistantFillUpView.margin * 2)
        let (left, isLeft) = DesktopAssistantFillUpPanel.frame(beside: NSRect(x: 742, y: 100, width: 240, height: 120), width: 62, in: screen)
        #expect(!isLeft && left.maxX == 742)
    }

    @Test("The sound can be played, is heard and does not clip", arguments: [AUVLook.standard, .wabiSabi, .brutalist])
    func sounds(look: AUVLook) throws {
        let data = UsageSoundMaker.fill(look: look), player = try AVAudioPlayer(data: data)
        #expect(player.duration > 0.5 && player.duration < 3.5)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let loudest = samples.reduce(0) { max($0, abs(Int($1))) }
        #expect(loudest > 3_000 && loudest < 20_000)
    }
}

private typealias NSHostingViewOfStage = NSHostingView<DesktopAssistantStageView>
