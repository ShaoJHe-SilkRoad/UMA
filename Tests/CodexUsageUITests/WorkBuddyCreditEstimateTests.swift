import Foundation
import Testing
@testable import CodexUsageUI

@Suite("WorkBuddy's estimated share and credits per hour")
struct WorkBuddyCreditEstimateTests {
    private func defaults() throws -> (UserDefaults, String) {
        let suite = "auv-wb-estimate-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test("The full scale is the person's own figure, then the page's total, then the plan's monthly credits")
    func fullScaleOrder() throws {
        let both = try #require(WorkBuddyCreditEstimate.make(remaining: 750, pageTotal: 1_000, planTotal: 500, custom: nil))
        #expect(both.source == .page)
        #expect(both.percent == 75)
        let custom = try #require(WorkBuddyCreditEstimate.make(remaining: 750, pageTotal: 1_000, planTotal: 500, custom: 3_000))
        #expect(custom.source == .custom)
        #expect(custom.percent == 25)
        let plan = try #require(WorkBuddyCreditEstimate.make(remaining: 300, pageTotal: 0, planTotal: 500, custom: nil))
        #expect(plan.source == .plan)
        #expect(plan.percent == 60)
        #expect(WorkBuddyCreditEstimate.make(remaining: 300, pageTotal: nil, planTotal: nil, custom: nil) == nil)
    }

    @Test("Bonus credits above the full scale fill the bar and say so")
    func bonus() throws {
        let estimate = try #require(WorkBuddyCreditEstimate.make(remaining: 1_247, pageTotal: nil, planTotal: 500, custom: nil))
        #expect(estimate.fraction == 1)
        #expect(estimate.exceedsFullScale)
    }

    @Test("A typed full scale lasts until the top-up unless kept; a new plan ends it either way")
    func customLifetime() throws {
        let (store, suite) = try defaults()
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = WorkBuddyCreditSettings(defaults: store)
        let topUp = Date(timeIntervalSince1970: 2_000_000)
        settings.recordPlan(total: 500, refreshAt: topUp)
        settings.setCustomFullScale(5_000)
        #expect(settings.customState(now: topUp.addingTimeInterval(-60)) == .active(5_000))
        #expect(settings.customState(now: topUp) == .expired)
        settings.keepsCustom = true
        #expect(settings.customState(now: topUp.addingTimeInterval(86_400 * 40)) == .active(5_000))
        #expect(settings.estimate(remaining: 2_500, pageTotal: 1_000, now: topUp)?.percent == 50)
        settings.recordPlan(total: 2_000, refreshAt: nil)
        #expect(settings.customState(now: topUp) == .planChanged)
        #expect(settings.estimate(remaining: 500, pageTotal: 1_000, now: topUp)?.source == .page)
        settings.setCustomFullScale(nil)
        #expect(settings.customState() == .none)
    }

    @Test("Every five hours the drop becomes credits per hour, and only that is kept")
    func rate() {
        var tracker = WorkBuddyCreditRateTracker()
        let start = Date(timeIntervalSince1970: 1_000_000)
        tracker.record(remaining: 1_000, at: start)
        for hour in 1...4 {
            #expect(tracker.record(remaining: Double(1_000 - hour * 70), at: start.addingTimeInterval(Double(hour) * 3_600)) == nil)
        }
        let rate = tracker.record(remaining: 650, at: start.addingTimeInterval(5 * 3_600))
        #expect(rate?.perHour == 70)
        #expect(tracker.history.count == 1)
        // The next window starts where this one ended.
        tracker.record(remaining: 600, at: start.addingTimeInterval(10 * 3_600))
        #expect(tracker.latest?.perHour == 10)
    }

    @Test("A top-up or a long gap closes the window early, counted only from an hour on")
    func topUpAndGap() {
        var tracker = WorkBuddyCreditRateTracker()
        let start = Date(timeIntervalSince1970: 1_000_000)
        tracker.record(remaining: 1_000, at: start)
        tracker.record(remaining: 900, at: start.addingTimeInterval(2 * 3_600))
        // Topped up: the two hours so far count.
        let early = tracker.record(remaining: 20_000, at: start.addingTimeInterval(3 * 3_600))
        #expect(early?.perHour == 50)
        // Twenty minutes, then nothing for a day: too short to count.
        tracker.record(remaining: 19_990, at: start.addingTimeInterval(3 * 3_600 + 1_200))
        #expect(tracker.record(remaining: 19_000, at: start.addingTimeInterval(30 * 3_600)) == nil)
        #expect(tracker.history.count == 1)
    }

    @Test("The store keeps the tracker across launches")
    func store() throws {
        let (store, suite) = try defaults()
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let start = Date(timeIntervalSince1970: 1_000_000)
        WorkBuddyCreditRateStore(defaults: store).record(remaining: 500, at: start)
        WorkBuddyCreditRateStore(defaults: store).record(remaining: 400, at: start.addingTimeInterval(5 * 3_600))
        #expect(WorkBuddyCreditRateStore(defaults: store).tracker.latest?.perHour == 20)
    }
}

@Suite("Gemini and WorkBuddy state lines never send the person to a settings page")
struct BrowserReaderStateTextTests {
    @Test("Every state reads without pointing at Claude's settings")
    func noSettingsPointer() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let states: [GeminiSettingsState] = [
            .off, .reading, .fresh(date), .cached(date), .stale(date), .needsSiteAccess,
            .needsSignIn, .bridgeUnavailable, .versionMismatch, .pageUnreadable, .failed,
        ]
        for language in [AppLanguage.english, .simplifiedChinese] {
            for state in states {
                for text in [language.geminiState(state), language.workBuddyWebState(state)] {
                    #expect(!text.contains("Claude 设置"), "\(text)")
                    #expect(!text.contains("Claude's settings"), "\(text)")
                }
            }
        }
    }
}
