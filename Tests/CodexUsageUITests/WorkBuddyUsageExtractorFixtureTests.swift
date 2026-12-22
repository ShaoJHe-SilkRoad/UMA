import Foundation
import Testing
import WebKit
@testable import CodexUsageUI

/// Runs the shipped WorkBuddy extractor in a real DOM. The fixtures are
/// rebuilt by hand from the signed-in page's structure with made-up numbers;
/// they pin that only the two credit regions are read, and that a page the
/// extractor does not recognise reads as unavailable rather than as a number.
@Suite("WorkBuddy credits extractor", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct WorkBuddyUsageExtractorFixtureTests {
    private static let usageLocation =
        "{protocol:'https:',origin:'https://www.workbuddy.cn',pathname:'/profile/plans-usage',search:'',hash:''}"

    /// The page shows its refresh time in the viewer's own time zone.
    private static let pageNow = localDate(year: 2026, month: 12, day: 19, hour: 9)
    // "2027/01/01 00:00:00" on the page is China time, wherever the Mac is.
    private static let monthlyReset = "2026-12-31T16:00:00.000Z"

    @Test("The plan credits, the total, the refresh time and the plan are read; nothing else is")
    func signedInPage() async throws {
        let result = try await run(fixture: "plans-usage")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["bucketID"] as? String } == ["monthly", "total"])
        #expect(buckets[0]["period"] as? String == "monthly")
        #expect(buckets[0]["usedPercentage"] as? Double == 24)
        #expect(buckets[0]["remainingCredits"] as? Double == 380)
        #expect(buckets[0]["totalCredits"] as? Double == 500)
        #expect(buckets[0]["resetAt"] as? String == Self.monthlyReset)
        #expect(buckets[1]["period"] as? String == "unknown")
        #expect(buckets[1]["usedPercentage"] as? Double == 8.5)
        #expect(buckets[1]["remainingCredits"] as? Double == 1830)
        #expect(buckets[1]["totalCredits"] as? Double == 2000)
        #expect(buckets[1]["resetAt"] is NSNull)
        #expect(observation["planLabel"] as? String == "trial")
        let serialized = String(
            decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self
        )
        // The sidebar's "已用 9 / 99", the user's name and reward titles.
        #expect(!serialized.contains("99"))
        #expect(!serialized.contains("测试用户"))
        #expect(!serialized.contains("compensation"))
    }

    @Test("Shortened numbers are turned into plain ones: 1.2万 is 12000")
    func shortenedNumbers() async throws {
        let result = try await run(fixture: "plans-usage", replacing: [
            "1,830<span> / 2,000</span>": "1.2万<span> / 100万</span>",
            "已用 120 / 500 积分": "已用 1.2万 / 12万 积分",
        ])
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["remainingCredits"] as? Double } == [108_000, 12_000])
        #expect(buckets.map { $0["totalCredits"] as? Double } == [120_000, 1_000_000])
        // What AUV shows for them.
        #expect([12_000, 108_000, 1_000_000].map { CreditFormatter.compact(Int64($0)) } == ["12k", "108k", "1M"])
    }

    @Test("A page without a plan block gives the total alone")
    func totalOnly() async throws {
        let result = try await run(fixture: "no-plan-block")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["bucketID"] as? String } == ["total"])
    }

    @Test("A plan block that cannot be read fails the reading instead of showing part of it")
    func renamedPlanBlockFailsClosed() async throws {
        let result = try await run(fixture: "renamed-plan-block")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "PROVIDER_STRUCTURE_UNSUPPORTED")
    }

    @Test("The loading skeleton is not read")
    func skeletonIsNotReady() async throws {
        let result = try await run(fixture: "skeleton")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "TARGET_DATA_NOT_READY")
    }

    @Test("The page's own sign-in redirect asks for sign-in")
    func signInRoute() async throws {
        let login = "{protocol:'https:',origin:'https://www.workbuddy.cn',pathname:'/login/',search:'?platform=usercenter',hash:''}"
        let result = try await run(fixture: "skeleton", location: login)
        #expect(result["status"] as? String == "signInRequired")
    }

    @Test("Only the exact plans-and-credits route is read")
    func otherRoutesAreRejected() async throws {
        for location in [
            "{protocol:'https:',origin:'https://www.workbuddy.cn',pathname:'/app',search:'',hash:''}",
            "{protocol:'https:',origin:'https://www.workbuddy.cn',pathname:'/profile/plans-usage',search:'?tab=detail',hash:''}",
            "{protocol:'https:',origin:'https://www.workbuddy.cn',pathname:'/profile/plans-usage',search:'',hash:'#x'}",
            "{protocol:'https:',origin:'https://www.codebuddy.cn',pathname:'/profile/plans-usage',search:'',hash:''}",
            "{protocol:'http:',origin:'http://www.workbuddy.cn',pathname:'/profile/plans-usage',search:'',hash:''}",
        ] {
            let result = try await run(fixture: "plans-usage", location: location)
            #expect(result["status"] as? String == "routeRejected")
        }
    }

    private static func localDate(year: Int, month: Int, day: Int, hour: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return Calendar.current.date(from: components)!
    }

    private static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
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
        replacing changes: [String: String] = [:]
    ) async throws -> [String: Any] {
        let root = Self.repositoryRoot
        var html = try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/WorkBuddyUsage/\(fixture).html"),
            encoding: .utf8
        )
        for (old, new) in changes {
            #expect(html.contains(old))
            html = html.replacingOccurrences(of: old, with: new)
        }
        let script = try String(
            contentsOf: root.appendingPathComponent("BrowserExtension/Shared/workbuddy-usage-extractor.js"),
            encoding: .utf8
        )
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = WorkBuddyFixtureLoadObserver()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: nil)
        try await loaded.wait()
        _ = try await webView.evaluateJavaScript(script + "\n;true")
        let now = "new Date(\(Int64(Self.pageNow.timeIntervalSince1970 * 1000)))"
        let call = """
        JSON.stringify(UMAWorkBuddyUsageExtractor.extractResult(document, \(location), \(now)))
        """
        let json = try #require(try await webView.evaluateJavaScript(call) as? String)
        return try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
    }
}

@MainActor
private final class WorkBuddyFixtureLoadObserver: NSObject, WKNavigationDelegate {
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
