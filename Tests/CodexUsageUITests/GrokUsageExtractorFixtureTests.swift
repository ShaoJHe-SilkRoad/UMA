import Foundation
import Testing
import WebKit

/// Runs the shipped Grok extractor in a real DOM. The fixtures are rebuilt by
/// hand from the signed-in dashboard's structure with made-up numbers; they pin
/// that only the included-usage card is read, and that a card the extractor
/// does not recognise reads as unavailable rather than as a number.
@Suite("Grok usage extractor", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct GrokUsageExtractorFixtureTests {
    private static let usageLocation = location(path: "/dashboard/usage")
    private static let pageNow = "2026-12-22T16:40:00Z"

    private static func location(
        origin: String = "https://grok.com", path: String, search: String = "", hash: String = ""
    ) -> String {
        "{protocol:'\(origin.hasPrefix("https:") ? "https:" : "http:")',origin:'\(origin)',"
            + "pathname:'\(path)',search:'\(search)',hash:'\(hash)'}"
    }

    @Test("The weekly pool and its reset day are read; nothing else is")
    func weeklyPool() async throws {
        // The extractor's own text, not a re-encoded copy: Foundation writes
        // 42.4 back as 42.399999999999999, which contains a hidden number.
        let text = try await runText(fixture: "weekly")
        let result = try parsed(text)
        #expect(result["status"] as? String == "success")
        let bucket = try bucket(result)
        #expect(bucket["bucketID"] as? String == "weekly")
        #expect(bucket["period"] as? String == "weekly")
        #expect(bucket["usedPercentage"] as? Double == 42.4)
        #expect(bucket["resetAt"] as? String == "2026-12-28T00:00:00.000Z")
        // Paid usage, the credit balance, the token total and the name.
        for hidden in ["77", "88", "99", "Test Person"] { #expect(!text.contains(hidden)) }
    }

    @Test("A plan in use is read, though its meter carries every decimal")
    func planInUse() async throws {
        let bucket = try bucket(try await run(fixture: "in-use"))
        #expect(bucket["bucketID"] as? String == "weekly")
        #expect(bucket["usedPercentage"] as? Double == 7.1)
        #expect(bucket["resetAt"] as? String == "2026-12-28T00:00:00.000Z")
    }

    @Test("The meter's raw number is read however it is written, and nothing else is", arguments: [
        ("7.123456789012345", 7.1), ("7", 7.0), ("7.999999999999999", 8.0),
        ("70.5", nil), ("7.5.1", nil), ("-7", nil), ("", nil), ("7,5", nil),
    ] as [(String, Double?)])
    func meterNumbers(raw: String, expected: Double?) async throws {
        let result = try await run(fixture: "in-use", replacing: ("7.123456789012345", raw))
        guard let expected else {
            #expect(result["status"] as? String == "usageUnavailable")
            return
        }
        #expect(try bucket(result)["usedPercentage"] as? Double == expected)
    }

    @Test("A trace of use, written with an exponent, reads as nothing used")
    func exponent() async throws {
        let result = try await run(fixture: "monthly", replacing: ("aria-valuenow=\"0.3\"", "aria-valuenow=\"5e-7\""))
        #expect(try bucket(result)["usedPercentage"] as? Double == 0)
    }

    @Test("A monthly pool is read as monthly, with a reset in the next year")
    func monthlyPool() async throws {
        let bucket = try bucket(try await run(fixture: "monthly"))
        #expect(bucket["bucketID"] as? String == "monthly")
        #expect(bucket["usedPercentage"] as? Double == 0.3)
        #expect(bucket["resetAt"] as? String == "2027-01-09T00:00:00.000Z")
    }

    @Test("A reset that names no day is left out, and the usage is still read")
    func resetWithoutDay() async throws {
        let bucket = try bucket(try await run(fixture: "no-reset"))
        #expect(bucket["usedPercentage"] as? Double == 100)
        #expect(bucket["resetAt"] is NSNull)
    }

    @Test("A page whose card has not rendered is not ready")
    func loading() async throws {
        let result = try await run(fixture: "loading")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "TARGET_DATA_NOT_READY")
    }

    @Test("A card that disagrees with itself, or counts what is left, is not read")
    func unsupportedCards() async throws {
        for fixture in ["mismatch", "remaining"] {
            let result = try await run(fixture: fixture)
            #expect(result["status"] as? String == "usageUnavailable")
            #expect(result["reasonCode"] as? String == "PROVIDER_STRUCTURE_UNSUPPORTED")
        }
    }

    @Test("The dashboard's own sign-in redirect asks for sign-in")
    func signInRoute() async throws {
        let result = try await run(fixture: "loading", location: Self.location(
            origin: "https://accounts.x.ai", path: "/sign-in", search: "?redirect=grok-com"
        ))
        #expect(result["status"] as? String == "signInRequired")
    }

    @Test("Only the exact usage route is read")
    func otherRoutesAreRejected() async throws {
        for location in [
            Self.location(path: "/dashboard"),
            Self.location(path: "/"),
            Self.location(path: "/dashboard/usage", search: "?x=1"),
            Self.location(path: "/dashboard/usage", hash: "#x"),
            Self.location(origin: "https://x.ai", path: "/dashboard/usage"),
            Self.location(origin: "http://grok.com", path: "/dashboard/usage"),
        ] {
            let result = try await run(fixture: "weekly", location: location)
            #expect(result["status"] as? String == "routeRejected")
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func run(
        fixture: String,
        location: String = usageLocation,
        replacing change: (String, String)? = nil
    ) async throws -> [String: Any] {
        try parsed(try await runText(fixture: fixture, location: location, replacing: change))
    }

    private func runText(
        fixture: String,
        location: String = usageLocation,
        replacing change: (String, String)? = nil
    ) async throws -> String {
        let root = Self.repositoryRoot
        var html = try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/GrokUsage/\(fixture).html"),
            encoding: .utf8
        )
        if let change {
            try #require(html.contains(change.0))
            html = html.replacingOccurrences(of: change.0, with: change.1)
        }
        let script = try String(
            contentsOf: root.appendingPathComponent("BrowserExtension/Shared/grok-usage-extractor.js"),
            encoding: .utf8
        )
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = GrokFixtureLoadObserver()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: nil)
        try await loaded.wait()
        _ = try await webView.evaluateJavaScript(script + "\n;true")
        let call = """
        JSON.stringify(UMAGrokUsageExtractor.extractResult(document, \(location), new Date('\(Self.pageNow)')))
        """
        return try #require(try await webView.evaluateJavaScript(call) as? String)
    }

    private func parsed(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    private func bucket(_ result: [String: Any]) throws -> [String: Any] {
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.count == 1)
        return try #require(buckets.first)
    }
}

@MainActor
private final class GrokFixtureLoadObserver: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?
    private var finished = false

    func wait() async throws {
        if finished { return }
        try await withCheckedThrowingContinuation { continuation = $0 }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finished = true
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finished = true
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
