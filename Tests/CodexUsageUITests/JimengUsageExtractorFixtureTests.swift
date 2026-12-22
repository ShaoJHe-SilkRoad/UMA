import Foundation
import Testing
import WebKit

/// Runs the shipped Jimeng (即梦) extractor in a real DOM. The fixtures are
/// rebuilt by hand from the signed-in home page's structure with made-up
/// numbers; they pin that only the credit balance and the plan word are read,
/// and that a shortened balance ("1.2万") becomes a plain number.
@Suite("Jimeng credits extractor", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct JimengUsageExtractorFixtureTests {
    private static let usageLocation = location(path: "/ai-tool/home")
    private static let pageNow = "2026-12-22T16:40:00Z"

    private static func location(
        origin: String = "https://jimeng.jianying.com", path: String,
        search: String = "", hash: String = ""
    ) -> String {
        "{protocol:'https:',origin:'\(origin)',pathname:'\(path)',search:'\(search)',hash:'\(hash)'}"
    }

    @Test("The balance and the free plan are read; nothing else is")
    func freeAccount() async throws {
        let result = try await run(fixture: "free")
        #expect(result["status"] as? String == "success")
        let bucket = try bucket(result)
        #expect(bucket["bucketID"] as? String == "available")
        #expect(bucket["remainingCredits"] as? Double == 1360)
        let observation = try #require(result["observation"] as? [String: Any])
        #expect(observation["planLabel"] as? String == "free")
        // The UID, the user's name and a work titled like the sign-in button.
        let text = try serialized(result)
        for hidden in ["99", "测试用户", "登录"] { #expect(!text.contains(hidden)) }
    }

    @Test("An empty balance is 0, and an unknown plan word is no plan")
    func emptyBalance() async throws {
        let result = try await run(fixture: "empty")
        #expect(try bucket(result)["remainingCredits"] as? Double == 0)
        let observation = try #require(result["observation"] as? [String: Any])
        #expect(observation["planLabel"] is NSNull)
    }

    @Test("A shortened balance is turned into a number: 1.2万 is 12000")
    func shortenedBalance() async throws {
        let result = try await run(fixture: "shortened")
        #expect(result["status"] as? String == "success")
        #expect(try bucket(result)["remainingCredits"] as? Double == 12_000)
    }

    @Test("A balance that has not arrived is not read as 0")
    func loading() async throws {
        let result = try await run(fixture: "loading")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "TARGET_DATA_NOT_READY")
    }

    @Test("The signed-out page asks for sign-in")
    func signedOut() async throws {
        let result = try await run(fixture: "signed-out")
        #expect(result["status"] as? String == "signInRequired")
    }

    @Test("Only the exact home route is read")
    func otherRoutesAreRejected() async throws {
        for location in [
            Self.location(path: "/ai-tool/generate"),
            Self.location(path: "/ai-tool/home", search: "?x=1"),
            Self.location(path: "/ai-tool/home", hash: "#x"),
            Self.location(origin: "https://www.jianying.com", path: "/ai-tool/home"),
        ] {
            let result = try await run(fixture: "free", location: location)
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
        location: String = usageLocation
    ) async throws -> [String: Any] {
        let root = Self.repositoryRoot
        let html = try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/JimengUsage/\(fixture).html"),
            encoding: .utf8
        )
        let script = try String(
            contentsOf: root.appendingPathComponent("BrowserExtension/Shared/jimeng-usage-extractor.js"),
            encoding: .utf8
        )
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = JimengFixtureLoadObserver()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: nil)
        try await loaded.wait()
        _ = try await webView.evaluateJavaScript(script + "\n;true")
        let call = """
        JSON.stringify(UMAJimengUsageExtractor.extractResult(document, \(location), new Date('\(Self.pageNow)')))
        """
        let json = try #require(try await webView.evaluateJavaScript(call) as? String)
        return try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
    }

    private func bucket(_ result: [String: Any]) throws -> [String: Any] {
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.count == 1)
        return try #require(buckets.first)
    }

    private func serialized(_ result: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self)
    }
}

@MainActor
private final class JimengFixtureLoadObserver: NSObject, WKNavigationDelegate {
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
