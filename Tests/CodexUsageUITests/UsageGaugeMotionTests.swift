import Foundation
import Testing
@testable import CodexUsageUI

@Suite("Usage gauge motion")
struct UsageGaugeMotionTests {
    private func share(_ five: Double, _ seven: Double = 60, outdated: Bool = false) -> UsageGaugeReading {
        .make(fiveHour: .init(remainingPercent: five, resetsAt: nil),
              sevenDay: .init(remainingPercent: seven, resetsAt: nil), isOutdated: outdated)
    }

    @Test("A refill rises without passing its goal, then ends", arguments: [AUVLook.standard, .wabiSabi, .brutalist])
    func refill(look: AUVLook) throws {
        let motion = try #require(UsageGaugeMotion(from: share(4), to: share(88), look: look))
        #expect(motion.kind == .refill)
        var last = 4.0
        for frame in 0..<Int(motion.duration * 60) {
            let moment = try #require(motion.moment(at: Double(frame) / 60))
            let value = try #require(moment.reading.primary?.remainingPercent)
            #expect(value >= last - 0.001 && value <= 88.001)
            last = value
        }
        #expect(abs(last - 88) < 0.01)
        #expect(motion.moment(at: motion.duration) == nil)
    }

    @Test("Ordinary use slides; no change and old readings stay still")
    func kinds() throws {
        #expect(try #require(UsageGaugeMotion(from: share(60), to: share(52), look: .standard)).kind == .slide)
        #expect(UsageGaugeMotion(from: share(60), to: share(60), look: .standard) == nil)
        #expect(UsageGaugeMotion(from: share(4), to: share(90, outdated: true), look: .standard) == nil)
        #expect(UsageGaugeMotion(from: share(4), to: .make(fiveHour: nil, sevenDay: nil, isUnlimited: true), look: .standard) == nil)
    }

    @Test("Credits count up and end on the exact figure")
    func credits() throws {
        func balance(_ text: String, _ percent: Double) -> UsageGaugeReading {
            .credits(text: text, unit: "Credits", isLow: false, refreshesAt: nil, estimatedPercent: percent)
        }
        let motion = try #require(UsageGaugeMotion(from: balance("310", 3), to: balance("12,000", 100), look: .brutalist))
        #expect(motion.moment(at: 0)?.reading.creditText == "310")
        #expect(motion.moment(at: 0.95)?.reading.creditText == "12,000")
    }
}
