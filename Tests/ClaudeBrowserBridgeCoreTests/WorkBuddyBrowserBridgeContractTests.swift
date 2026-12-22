import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import Foundation
import Testing

/// The WorkBuddy observation crosses the same bridge as Claude's and
/// Gemini's. Only two fixed bucket identifiers, bounded credit counts and
/// percentages, a monthly refresh time and an allowlisted plan word pass.
@Suite("WorkBuddy browser bridge contract")
struct WorkBuddyBrowserBridgeContractTests {
    private static let requestID = "55555555-5555-4555-8555-555555555555"
    private static let generation = "3828ea01-d15a-47dc-8d2b-9ee20967da71"

    private func bucket(
        _ id: String, period: String, used: Double, remaining: Double, total: Double,
        reset: String? = nil, extra: String = ""
    ) -> String {
        let resetField = reset.map { "\"\($0)\"" } ?? "null"
        return """
        {"bucketID":"\(id)","period":"\(period)","usedPercentage":\(used),"remainingCredits":\(remaining),"totalCredits":\(total),"resetAt":\(resetField)\(extra)}
        """
    }

    private var monthly: String {
        bucket("monthly", period: "monthly", used: 24, remaining: 380, total: 500, reset: "2027-01-01T04:00:00.000Z")
    }

    private var total: String {
        bucket("total", period: "unknown", used: 8.5, remaining: 1830, total: 2000)
    }

    private func envelope(_ buckets: [String], plan: String = "\"trial\"") -> Data {
        Data("""
        {"kind":"workbuddyUsageObservation","schemaVersion":1,"sourceID":"workbuddy-browser-usage","browserFamily":"safari","routeState":"verifiedUsage","requestID":"\(Self.requestID)","observationID":"66666666-6666-4666-8666-666666666666","observation":{"buckets":[\(buckets.joined(separator: ","))],"planLabel":\(plan),"observedAt":"2026-12-19T13:00:00.000Z","extractorSchemaVersion":1,"sourceLayoutVersion":1}}
        """.utf8)
    }

    @Test("The page's two credit blocks decode")
    func decodesBothBuckets() throws {
        let decoded = try WorkBuddyBrowserMessageDecoder.decode(envelope([monthly, total]))
        #expect(decoded.observation.buckets.map(\.bucketID) == ["monthly", "total"])
        #expect(decoded.observation.buckets[1].remainingCredits == 1830)
        #expect(decoded.observation.planLabel == "trial")
    }

    @Test("The total alone decodes; the monthly block alone does not")
    func totalIsRequired() throws {
        _ = try WorkBuddyBrowserMessageDecoder.decode(envelope([total]))
        #expect(throws: (any Error).self) { try WorkBuddyBrowserMessageDecoder.decode(envelope([monthly])) }
    }

    @Test("Unknown keys, buckets, plans and impossible counts are refused")
    func refusesAnythingElse() {
        let refused: [Data] = [
            envelope([monthly, total.replacingOccurrences(of: "}", with: ",\"title\":\"x\"}")]),
            envelope([bucket("reward", period: "unknown", used: 0, remaining: 1, total: 1), total]),
            envelope([total], plan: "\"vip\""),
            envelope([bucket("total", period: "unknown", used: 0, remaining: 3, total: 2)]),
            envelope([bucket("total", period: "unknown", used: 0, remaining: 1, total: 0)]),
            envelope([bucket("total", period: "unknown", used: 101, remaining: 1, total: 2)]),
            envelope([bucket("total", period: "monthly", used: 0, remaining: 1, total: 2)]),
            envelope([bucket("total", period: "unknown", used: 0, remaining: 1, total: 2, reset: "2027-01-01T00:00:00Z")]),
        ]
        for data in refused {
            #expect(throws: (any Error).self) { try WorkBuddyBrowserMessageDecoder.decode(data) }
        }
    }

    @Test("A terminal packet carries a WorkBuddy observation in its own field, and only one provider's")
    func terminalPacket() throws {
        let observation = try WorkBuddyBrowserMessageDecoder.decode(envelope([monthly, total]))
        let packet = ClaudeBrowserTerminalPacket(
            requestID: Self.requestID,
            runtimeGenerationID: Self.generation,
            status: .refreshCompleted,
            occurredAt: "2026-12-19T13:00:01Z",
            workbuddyObservation: observation
        )
        let data = try ClaudeBrowserTerminalPacketDecoder.encode(packet)
        let decoded = try ClaudeBrowserTerminalPacketDecoder.decode(data)
        #expect(decoded.workbuddyObservation == observation)
        #expect(decoded.observation == nil && decoded.geminiObservation == nil)
        let failed = ClaudeBrowserTerminalPacket(
            requestID: Self.requestID,
            runtimeGenerationID: Self.generation,
            status: .signInRequired,
            occurredAt: "2026-12-19T13:00:01Z",
            workbuddyObservation: observation
        )
        #expect(throws: (any Error).self) { try ClaudeBrowserTerminalPacketDecoder.encode(failed) }
    }
}
