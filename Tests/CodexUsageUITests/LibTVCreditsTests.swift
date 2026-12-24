import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import Foundation
import Testing
@testable import CodexUsageUI

@Suite("LibTV's full scale, low mark, spending and message size")
struct LibTVCreditsTests {
    private func settings() throws -> (LibTVCreditSettings, UserDefaults, String) {
        let suite = "auv-libtv-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (LibTVCreditSettings(defaults: defaults), defaults, suite)
    }

    private let reset = Date(timeIntervalSince1970: 1_799_103_600) // 2027-01-04 23:00Z, 07:00 in China
    private let nextReset = Date(timeIntervalSince1970: 1_799_103_600 + 31 * 86_400)

    @Test("A plan of one size is full at its monthly credits; low under a tenth of them")
    func fixedPlan() throws {
        let (settings, defaults, suite) = try settings()
        defer { defaults.removePersistentDomain(forName: suite) }
        settings.record(plan: .deluxe, subscription: 12_400, total: 16_400, resetAt: reset, at: reset - 86_400)
        #expect(settings.fullScale()! == (32_800, .plan))
        #expect(settings.needsChoice == false)
        #expect(abs(settings.estimate()!.fraction - 0.5) < 0.0001)
        #expect(settings.isLow(total: 3_000))
        #expect(!settings.isLow(total: 3_300))
    }

    @Test("Advanced asks which size until the next reset shows the month's grant")
    func detectsAtReset() throws {
        let (settings, defaults, suite) = try settings()
        defer { defaults.removePersistentDomain(forName: suite) }
        // Mid-month: the size is unknown, so the bar runs on the most seen.
        settings.record(plan: .advanced, subscription: 6_120, total: 7_140, resetAt: reset, at: reset - 86_400)
        #expect(settings.needsChoice)
        #expect(settings.fullScale()! == (6_120, .peak))
        // Bought credits (the total) never set the scale.
        settings.record(plan: .advanced, subscription: 6_000, total: 130_000, resetAt: reset, at: reset - 3_600)
        #expect(settings.fullScale()! == (6_120, .peak))
        // The first read after the reset sees 16,300 + 1,500 first-months bonus: the larger size.
        settings.record(plan: .advanced, subscription: 17_800, total: 18_800, resetAt: nextReset, at: reset + 120)
        #expect(settings.needsChoice == false)
        #expect(settings.fullScale()! == (16_300, .detected))
        // A later read in the month, after spending, does not lower it.
        settings.record(plan: .advanced, subscription: 9_000, total: 9_000, resetAt: nextReset, at: reset + 3 * 86_400)
        #expect(settings.fullScale()! == (16_300, .detected))
    }

    @Test("A fresh balance between sizes is the smaller size; the person's choice beats detection")
    func choiceWins() throws {
        let (settings, defaults, suite) = try settings()
        defer { defaults.removePersistentDomain(forName: suite) }
        settings.record(plan: .advanced, subscription: 13_200, total: 13_200, resetAt: reset, at: reset - 60)
        settings.record(plan: .advanced, subscription: 13_200, total: 13_200, resetAt: nextReset, at: reset + 60)
        #expect(settings.fullScale()! == (11_700, .detected))
        settings.choose(16_300)
        #expect(settings.fullScale()! == (16_300, .chosen))
        #expect(settings.estimate()!.source == .custom)
        settings.choose(nil)
        #expect(settings.fullScale()! == (11_700, .detected))
    }

    @Test("Bought credits count towards the bar: full once there are a month's worth, then falling again")
    func boughtCredits() throws {
        let (settings, defaults, suite) = try settings()
        defer { defaults.removePersistentDomain(forName: suite) }
        func share(_ subscription: Decimal, _ total: Decimal) throws -> WorkBuddyCreditEstimate {
            settings.record(plan: .advanced, subscription: subscription, total: total, resetAt: reset, at: reset - 86_400)
            settings.choose(11_700)
            return try #require(settings.estimate())
        }
        let before = try share(1_656, 1_656)
        #expect(before.percent == 14 && !before.exceedsFullScale)
        // 11,250 bought: the subscription's own share is no longer the point.
        let after = try share(1_656, 12_906)
        #expect(after.fraction == 1 && after.exceedsFullScale && after.fullScale == 11_700)
        #expect(after.label(language: .simplifiedChinese) == "≈100%（含充值积分）")
        #expect(after.label(language: .english) == "≈100% (with bought credits)")
        let later = try share(0, 5_850)
        #expect(later.percent == 50 && !later.exceedsFullScale)
    }

    @Test("A choice made for one plan is set aside when the plan changes")
    func choiceFollowsPlan() throws {
        let (settings, defaults, suite) = try settings()
        defer { defaults.removePersistentDomain(forName: suite) }
        settings.record(plan: .advanced, subscription: 5_000, total: 5_000, resetAt: reset, at: reset - 60)
        settings.choose(11_700)
        settings.record(plan: .supreme, subscription: 60_000, total: 60_000, resetAt: reset, at: reset - 30)
        #expect(settings.chosen == nil)
        #expect(settings.needsChoice)
    }

    @Test("A reading taken before the plan badge appears keeps the plan and the choice")
    func badgeLate() throws {
        let (settings, defaults, suite) = try settings()
        defer { defaults.removePersistentDomain(forName: suite) }
        settings.record(plan: .advanced, subscription: 3_680, total: 3_680, resetAt: reset, at: reset - 60)
        settings.choose(11_700)
        settings.record(plan: nil, subscription: 3_600, total: 3_600, resetAt: reset, at: reset - 30)
        #expect(settings.plan == .advanced)
        #expect(settings.fullScale()! == (11_700, .chosen))
    }

    @Test("Supreme's sizes come from a fresh balance too")
    func supremeSizes() {
        #expect(LibTVPlan.supreme.size(forFreshBalance: 117_000) == 92_000)
        #expect(LibTVPlan.supreme.size(forFreshBalance: 70_000) == 66_000)
        #expect(LibTVPlan.supreme.size(forFreshBalance: 50_500) == 50_500)
        #expect(LibTVPlan.supreme.size(forFreshBalance: 40_000) == nil)
    }

    @Test("Spending keeps ten projects by name and counts the rest")
    func spendingOthers() throws {
        let read = LibTVBrowserSpending(
            rowCount: 50, credits: 400, firstAt: "2026-12-20T15:59:00.000Z", lastAt: "2026-12-21T09:48:00.000Z",
            allRowCount: 240, allCredits: 9_028, projectCount: 12,
            projects: (0..<10).map { LibTVBrowserProject(name: "P\($0)", credits: 30, rowCount: 4) }
        )
        let spending = try #require(LibTVSpending(read))
        let others = try #require(spending.others)
        #expect(others.count == 2)
        #expect(others.credits == 100)
        #expect(others.rowCount == 10)
        #expect(spending.allCredits == 9_028)
    }

    @Test("The largest possible reading still fits in one bridge message")
    func worstCaseFits() throws {
        let longest = String(repeating: "\u{1F3AC}", count: LibTVBrowserContract.maximumProjectNameLength)
        let quoted = String(repeating: "\u{01}", count: LibTVBrowserContract.maximumProjectNameLength)
        for name in [longest, quoted] {
            let observation = LibTVBrowserObservation(
                totalCredits: 99_999_999.99, subscriptionCredits: 99_999_999.99,
                subscriptionResetAt: "2027-01-04T23:00:00.000Z",
                rechargeCredits: 99_999_999.99, modelCardCredits: 99_999_999.99, freeCredits: 99_999_999.99,
                planLabel: "supreme",
                spending: LibTVBrowserSpending(
                    rowCount: 50, credits: 99_999_999.99,
                    firstAt: "2026-12-20T15:59:00.000Z", lastAt: "2026-12-21T09:48:00.000Z",
                    allRowCount: 99_999_999, allCredits: 99_999_999.99, projectCount: 50,
                    projects: (0..<LibTVBrowserContract.maximumProjects).map { _ in
                        LibTVBrowserProject(name: name, credits: 9_999_999.99, rowCount: 5)
                    }
                ),
                observedAt: "2026-12-21T09:48:00.000Z"
            )
            let packet = ClaudeBrowserTerminalPacket(
                requestID: UUID().uuidString, targetRequestID: UUID().uuidString,
                runtimeGenerationID: UUID().uuidString, status: .refreshCompleted,
                occurredAt: "2026-12-21T09:48:00.000Z",
                libtvObservation: LibTVBrowserObservationEnvelope(observation: observation)
            )
            let data = try JSONEncoder().encode(packet)
            let size = data.count
            #expect(size <= ClaudeBrowserBridgeContract.maximumMessageBytes)
        }
    }
}
