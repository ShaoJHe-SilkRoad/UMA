@testable import CodexUsageUI
import Foundation
import Testing

@Suite("Break reminders: time at work")
@MainActor
struct AUVUseClockTests {
    private let start = Date(timeIntervalSince1970: 1_900_000_000)

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private func settings(every: String = "60", minutes: Double = 10, style: String = "notification") -> AUVBreakSettings {
        AUVBreakSettings(every: every, style: style, automaticRefresh: minutes * 60)
    }

    private func card(_ left: Double?, agent: String = "codex", credits: Double? = nil) -> AUVUseReading {
        AUVUseReading(agentID: agent, credits: credits, windows: left.map { ["5h": $0] } ?? [:])
    }

    @Test("Real time counts from the first use, waits of one refresh included")
    func realTime() {
        var clock = AUVUseClock()
        let settings = settings()
        clock.read(at: at(0), isUse: false, settings: settings)
        clock.read(at: at(10), isUse: true, settings: settings)
        // The use began after the reading before it.
        #expect(clock.since == at(0))
        clock.read(at: at(20), isUse: false, settings: settings)
        for minute in stride(from: 29.0, through: 59, by: 10) { clock.read(at: at(minute), isUse: true, settings: settings) }
        #expect(clock.reminder(at: at(59.9), settings: settings) == nil)
        #expect(clock.nextCheck(after: at(59.9), settings: settings) == at(60))
        #expect(clock.reminder(at: at(60), settings: settings) == 3600)
        #expect(clock.reminder(at: at(61), settings: settings) == nil)
        for minute in stride(from: 69.0, through: 119, by: 10) { clock.read(at: at(minute), isUse: true, settings: settings) }
        #expect(clock.reminder(at: at(120), settings: settings) == 7200)
    }

    @Test("More than twenty minutes without use are a break, before which nobody is reminded")
    func breakTaken() {
        var clock = AUVUseClock()
        let settings = settings(every: "30")
        clock.read(at: at(0), isUse: true, settings: settings)
        clock.read(at: at(10), isUse: true, settings: settings)
        #expect(clock.nextCheck(after: at(10), settings: settings) == at(30))
        #expect(clock.reminder(at: at(30), settings: settings) == nil)
        #expect(clock.nextCheck(after: at(30), settings: settings) == at(32))
        var goesOn = clock
        goesOn.read(at: at(31), isUse: true, settings: settings)
        #expect(goesOn.reminder(at: at(31), settings: settings) == 1800)
        #expect(clock.reminder(at: at(32), settings: settings) == nil)
        #expect(clock.since == nil)
        #expect(clock.nextCheck(after: at(32), settings: settings) == nil)
        clock.read(at: at(40), isUse: true, settings: settings)
        #expect(clock.since == at(30))
    }

    @Test("With half an hour between refreshes a break is an hour")
    func slowRefresh() {
        var clock = AUVUseClock()
        let settings = settings(minutes: 30)
        #expect(settings.breakPause == 3720)
        clock.read(at: at(0), isUse: true, settings: settings)
        clock.read(at: at(30), isUse: true, settings: settings)
        #expect(clock.reminder(at: at(60), settings: settings) == 3600)
    }

    @Test("Another spacing does not bring up what is past; a long sleep reminds of nothing")
    func changedSpacingAndSleep() {
        var clock = AUVUseClock()
        let hourly = settings(), half = settings(every: "30")
        for minute in stride(from: 0.0, through: 60, by: 10) { clock.read(at: at(minute), isUse: true, settings: hourly) }
        #expect(clock.reminder(at: at(60), settings: hourly) == 3600)
        #expect(clock.reminder(at: at(65), settings: half) == nil)
        clock.read(at: at(80), isUse: true, settings: half)
        #expect(clock.reminder(at: at(90), settings: half) == 5400)
        #expect(clock.reminder(at: at(600), settings: half) == nil)
    }

    @Test("Only less left is use: not a window that starts over, not one without a limit")
    func use() {
        #expect(AUVUseClock.isUse(from: [card(50)], to: [card(49)]))
        #expect(!AUVUseClock.isUse(from: [card(50)], to: [card(50)]))
        #expect(!AUVUseClock.isUse(from: [card(3)], to: [card(100)]))
        #expect(!AUVUseClock.isUse(from: [card(nil)], to: [card(nil)]))
        #expect(!AUVUseClock.isUse(from: [], to: [card(20)]))
        #expect(AUVUseClock.isUse(from: [card(nil, credits: 900)], to: [card(nil, credits: 880)]))
    }

    @Test("Off by default, and the words")
    func words() {
        let preferences = ApplicationPreferences.inMemory()
        #expect(preferences.value(for: UMAApplicationPreferenceKeys.breakEvery) == "off")
        #expect(settings(every: "off").breakEvery == nil)
        #expect(settings(every: "45").breakEvery == nil)
        #expect(AUVBreakSettings().refreshSpacing == 600)
        #expect(AUVBreakReminder.text(worked: 3600, chinese: true) == "已经连续用了 1 小时，起来走走。")
        #expect(AUVBreakReminder.duration(5400, chinese: true) == "1.5 小时")
        #expect(AUVBreakReminder.duration(1800, chinese: false) == "30 minutes")
        #expect(AUVBreakReminder.duration(7200, chinese: false) == "2 hours")
    }

    @Test("The service reminds once, goes on after a restart, and forgets all when turned off")
    func service() {
        var now = at(0), current = settings(every: "off", style: "screen")
        var given: [AUVBreakReminderService.Reminder] = [], stored: AUVUseClock?
        let service = AUVBreakReminderService(
            settings: { current }, deliver: { given.append($0) }, save: { stored = $0 }, now: { now }
        )
        service.settingsChanged()
        service.read([card(90)])
        now = at(10)
        service.read([card(80)])
        #expect(stored == nil)

        current = settings(style: "screen")
        service.settingsChanged()
        for step in 2...8 {
            now = at(Double(step) * 10)
            // One reading fails in between; the next one still shows the use.
            service.read([step == 4 ? card(nil) : card(80 - Double(step))])
        }
        #expect(stored?.since == at(20))
        #expect(given == [.init(worked: 3600, onScreenOnly: true)])

        // A restart goes on counting, and so does the time after a sleep.
        let again = AUVBreakReminderService(
            settings: { current }, deliver: { given.append($0) }, stored: stored, save: { stored = $0 }, now: { now }
        )
        again.settingsChanged()
        #expect(given.count == 1)
        again.willSleep()
        again.didWake()
        #expect(stored?.since == at(20))
        current = settings(every: "off")
        again.settingsChanged()
        #expect(stored?.since == nil)
        again.stop()
        service.stop()
    }
}
