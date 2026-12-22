import Foundation
import Testing
import WebKit

/// Runs the shipped LibTV extractor in a real DOM. The fixtures follow the
/// structure of LiblibAI's credit-details page with made-up numbers, project
/// names and prompts; they pin that the balance, the four credit kinds, the
/// plan and the spent rows by project are read, and that prompts, task IDs,
/// models and the account name never are.
@Suite("LibTV credits extractor", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct LibTVUsageExtractorFixtureTests {
    private static let usageLocation =
        "{protocol:'https:',origin:'https://www.liblib.art',pathname:'/calculation',search:'',hash:''}"
    /// 2026-12-21 20:00 in China.
    private static let pageNow = Date(timeIntervalSince1970: 1_797_854_400)

    @Test("The balance, the four kinds, the reset, the plan and spending by project are read; nothing else is")
    func signedInPage() async throws {
        let result = try await run(fixture: "calculation")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        #expect(observation["totalCredits"] as? Double == 7140)
        #expect(observation["subscriptionCredits"] as? Double == 6120)
        #expect(observation["rechargeCredits"] as? Double == 1000)
        #expect(observation["modelCardCredits"] as? Double == 0)
        #expect(observation["freeCredits"] as? Double == 20)
        // "2027/01/05 07:00 重置" is China time.
        #expect(observation["subscriptionResetAt"] as? String == "2027-01-04T23:00:00.000Z")
        #expect(observation["planLabel"] as? String == "advanced")
        let spending = try #require(observation["spending"] as? [String: Any])
        #expect(spending["rowCount"] as? Int == 4)
        #expect(spending["credits"] as? Double == 60)
        #expect(spending["allRowCount"] as? Int == 240)
        #expect(spending["allCredits"] as? Double == 9028)
        #expect(spending["firstAt"] as? String == "2026-12-20T15:59:00.000Z")
        #expect(spending["lastAt"] as? String == "2026-12-21T09:48:00.000Z")
        #expect(spending["projectCount"] as? Int == 3)
        let projects = try #require(spending["projects"] as? [[String: Any]])
        #expect(projects.map { $0["name"] as? String } == ["短片 A", "广告 B", ""])
        #expect(projects.map { $0["credits"] as? Double } == [36, 14, 10])
        #expect(projects.map { $0["rowCount"] as? Int } == [2, 1, 1])
        let serialized = String(
            decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self
        )
        #expect(!serialized.contains("秘密提示词"))
        #expect(!serialized.contains("893418622"))
        #expect(!serialized.contains("测试用户甲"))
        #expect(!serialized.contains("Seedream"))
        #expect(!serialized.contains("LibTV-Agent"))
    }

    @Test("Shortened numbers are turned into plain ones: 1.2万 is 12000")
    func shortenedNumbers() async throws {
        let result = try await run(fixture: "calculation", replacing: [
            ">7,140<": ">1.2万<", "合计消耗 9,028 积分": "合计消耗 22万 积分",
        ])
        let observation = try #require(result["observation"] as? [String: Any])
        #expect(observation["totalCredits"] as? Double == 12_000)
        let spending = try #require(observation["spending"] as? [String: Any])
        #expect(spending["allCredits"] as? Double == 220_000)
    }

    @Test("On another tab the balance is read and spending is left out")
    func otherTab() async throws {
        let result = try await run(fixture: "other-tab")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        #expect(observation["totalCredits"] as? Double == 7140)
        #expect(observation["spending"] is NSNull)
    }

    @Test("Signed out, the page's zeros ask for sign-in instead of reading as no credits")
    func signedOut() async throws {
        let result = try await run(fixture: "signed-out")
        #expect(result["status"] as? String == "signInRequired")
    }

    @Test("A page whose credit kinds changed reads as unavailable, not as a number")
    func changedStructure() async throws {
        let result = try await run(fixture: "three-cards")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "PROVIDER_STRUCTURE_UNSUPPORTED")
    }

    @Test("Rows in a body of their own and the reset on its own line read the same")
    func wrappedRows() async throws {
        let plain = try #require(try await run(fixture: "calculation")["observation"] as? [String: Any])
        let wrapped = try #require(try await run(fixture: "wrapped")["observation"] as? [String: Any])
        #expect(wrapped["subscriptionResetAt"] as? String == plain["subscriptionResetAt"] as? String)
        #expect(wrapped["subscriptionResetAt"] as? String == "2027-01-04T23:00:00.000Z")
        let a = try #require(plain["spending"] as? [String: Any])
        let b = try #require(wrapped["spending"] as? [String: Any])
        #expect(b["rowCount"] as? Int == a["rowCount"] as? Int)
        #expect(b["credits"] as? Double == a["credits"] as? Double)
        #expect(b["projectCount"] as? Int == 3)
    }

    @Test("With subscription credits, the page waits for the plan badge and the reset line")
    func membershipLate() async throws {
        let result = try await run(fixture: "membership-late")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "TARGET_DATA_NOT_READY")
    }

    @Test("While the page still shows its placeholder zeros, it is not read yet")
    func stillLoading() async throws {
        let result = try await run(fixture: "loading")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "TARGET_DATA_NOT_READY")
    }

    @Test("Only the exact credit-details route is read")
    func otherRoutesAreRejected() async throws {
        for location in [
            "{protocol:'https:',origin:'https://www.liblib.art',pathname:'/',search:'',hash:''}",
            "{protocol:'https:',origin:'https://www.liblib.art',pathname:'/calculation',search:'?tab=1',hash:''}",
            "{protocol:'https:',origin:'https://www.liblib.art',pathname:'/calculation',search:'',hash:'#x'}",
            "{protocol:'https:',origin:'https://www.libtv.com',pathname:'/calculation',search:'',hash:''}",
            "{protocol:'http:',origin:'http://www.liblib.art',pathname:'/calculation',search:'',hash:''}",
        ] {
            let result = try await run(fixture: "calculation", location: location)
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
        fixture: String, location: String = usageLocation, replacing changes: [String: String] = [:]
    ) async throws -> [String: Any] {
        let root = Self.repositoryRoot
        var html = try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/LibTVUsage/\(fixture).html"),
            encoding: .utf8
        )
        for (old, new) in changes {
            #expect(html.contains(old))
            html = html.replacingOccurrences(of: old, with: new)
        }
        let script = try String(
            contentsOf: root.appendingPathComponent("BrowserExtension/Shared/libtv-usage-extractor.js"),
            encoding: .utf8
        )
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = LibTVFixtureLoadObserver()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: nil)
        try await loaded.wait()
        _ = try await webView.evaluateJavaScript(script + "\n;true")
        let now = "new Date(\(Int64(Self.pageNow.timeIntervalSince1970 * 1000)))"
        let call = "JSON.stringify(UMALibTVUsageExtractor.extractResult(document, \(location), \(now)))"
        let json = try #require(try await webView.evaluateJavaScript(call) as? String)
        return try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }
}

@MainActor
private final class LibTVFixtureLoadObserver: NSObject, WKNavigationDelegate {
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
