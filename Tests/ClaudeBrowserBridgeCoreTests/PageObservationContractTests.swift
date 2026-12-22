import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import Foundation
import Testing

/// Grok's and Jimeng's observations cross the same bridge as the others':
/// a few bounded figures, a time and nothing else.
@Suite("Grok and Jimeng browser bridge contract")
struct PageObservationContractTests {
    private static let requestID = "55555555-5555-4555-8555-555555555555"
    private static let generation = "3828ea01-d15a-47dc-8d2b-9ee20967da71"

    private func envelope(_ provider: String, _ bucket: String, plan: String = "null", more: String = "") -> Data {
        Data("""
        {"kind":"\(provider)UsageObservation","schemaVersion":1,"sourceID":"\(provider)-browser-usage","browserFamily":"safari","routeState":"verifiedUsage","requestID":"\(Self.requestID)","observationID":"66666666-6666-4666-8666-666666666666","observation":{"buckets":[\(bucket)],"planLabel":\(plan),"observedAt":"2026-12-22T13:00:00.000Z","extractorSchemaVersion":1,"sourceLayoutVersion":1\(more)}}
        """.utf8)
    }

    private func grok(_ id: String = "weekly", _ period: String = "weekly", _ used: String = "42.4", reset: String = "\"2026-12-28T00:00:00.000Z\"", more: String = "") -> String {
        "{\"bucketID\":\"\(id)\",\"period\":\"\(period)\",\"usedPercentage\":\(used),\"resetAt\":\(reset)\(more)}"
    }

    private func jimeng(_ credits: String, id: String = "available", more: String = "") -> String {
        "{\"bucketID\":\"\(id)\",\"remainingCredits\":\(credits)\(more)}"
    }

    @Test("Grok's one pool decodes, weekly or monthly, with or without a reset")
    func grokDecodes() throws {
        let weekly = try BrowserPageMessageDecoder.decode(envelope("grok", grok()), as: GrokBrowserObservation.self)
        #expect(weekly.observation.buckets.map(\.usedPercentage) == [42.4])
        #expect(weekly.observation.buckets[0].period == .weekly)
        let monthly = try BrowserPageMessageDecoder.decode(
            envelope("grok", grok("monthly", "monthly", "0", reset: "null")), as: GrokBrowserObservation.self
        )
        #expect(monthly.observation.buckets[0].resetAt == nil)
    }

    @Test("Jimeng's credits decode, zero included")
    func jimengDecodes() throws {
        for (text, value) in [("0", 0.0), ("12000", 12_000)] {
            let read = try BrowserPageMessageDecoder.decode(
                envelope("jimeng", jimeng(text), plan: "\"free\""), as: JimengBrowserObservation.self
            )
            #expect(read.observation.buckets[0].remainingCredits == value)
            #expect(read.observation.planLabel == "free")
        }
    }

    @Test("Anything else from either page is refused")
    func refusesAnythingElse() {
        for data in [
            envelope("grok", grok(more: ",\"title\":\"x\"")),
            envelope("grok", grok("weekly", "monthly")),
            envelope("grok", grok("daily", "daily")),
            envelope("grok", grok("weekly", "weekly", "101")),
            envelope("grok", grok(reset: "\"soon\"")),
            envelope("grok", grok() + "," + grok("monthly", "monthly")),
            envelope("grok", grok(), plan: "\"SuperGrok\""),
            envelope("grok", grok(), more: ",\"name\":\"x\""),
            envelope("jimeng", grok()),
            envelope("grok", ""),
        ] {
            #expect(throws: (any Error).self) { try BrowserPageMessageDecoder.decode(data, as: GrokBrowserObservation.self) }
        }
        for data in [
            envelope("jimeng", jimeng("-1")),
            envelope("jimeng", jimeng("100000001")),
            envelope("jimeng", jimeng("5", id: "gift")),
            envelope("jimeng", jimeng("5", more: ",\"prompt\":\"x\"")),
            envelope("jimeng", jimeng("5"), plan: "\"vip\""),
            envelope("grok", jimeng("5")),
        ] {
            #expect(throws: (any Error).self) { try BrowserPageMessageDecoder.decode(data, as: JimengBrowserObservation.self) }
        }
    }

    @Test("A terminal packet carries one provider's observation, for its own request")
    func terminalPacket() throws {
        let grok = GrokBrowserObservationEnvelope(
            observation: .init(bucket: .init(period: .weekly, usedPercentage: 10, resetAt: nil), observedAt: "2026-12-22T13:00:00Z"),
            requestID: Self.requestID
        )
        let jimeng = JimengBrowserObservationEnvelope(
            observation: .init(remainingCredits: 66, observedAt: "2026-12-22T13:00:00Z"), requestID: Self.requestID
        )
        func packet(
            _ status: ClaudeBrowserAutomationStatus = .refreshCompleted, request: String = Self.requestID,
            grok: GrokBrowserObservationEnvelope? = nil, jimeng: JimengBrowserObservationEnvelope? = nil
        ) -> ClaudeBrowserTerminalPacket {
            .init(
                requestID: request, runtimeGenerationID: Self.generation, status: status,
                occurredAt: "2026-12-22T13:00:01Z", grokObservation: grok, jimengObservation: jimeng
            )
        }
        for (one, provider) in [(packet(grok: grok), BrowserUsageProvider.grok), (packet(jimeng: jimeng), .jimeng)] {
            let decoded = try ClaudeBrowserTerminalPacketDecoder.decode(ClaudeBrowserTerminalPacketDecoder.encode(one))
            #expect(decoded == one)
            #expect(decoded.observedProvider == provider)
        }
        for refused in [
            packet(), packet(grok: grok, jimeng: jimeng), packet(.usageUnavailable, grok: grok),
            packet(request: "77777777-7777-4777-8777-777777777777", grok: grok),
        ] {
            #expect(throws: (any Error).self) { try ClaudeBrowserTerminalPacketDecoder.validate(refused) }
        }
    }
}
