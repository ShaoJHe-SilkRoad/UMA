import Foundation
import JavaScriptCore
import Testing
import WebKit

/// Runs the shipped Gemini extractor in a real DOM. The fixtures are written
/// by hand from a screenshot of the signed-in Usage page, not captured from
/// it; they pin what must hold on any layout, above all that nothing outside
/// the Usage region, such as a conversation title in the sidebar, is read.
@Suite("Gemini Usage extractor", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct GeminiUsageExtractorFixtureTests {
    private static let usageLocation =
        "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/usage',search:'',hash:''}"

    /// The page shows resets as text in the viewer's own time zone, so the
    /// clock and the expected resets are local times: Nov 24 at 1:45 AM.
    private static let pageNow = localDate(day: 24, hour: 1, minute: 45)
    /// "Resets at 6:18 AM" the same day.
    private static let currentReset = isoString(localDate(day: 24, hour: 6, minute: 18))
    /// "Resets Nov 25 at 9:18 PM".
    private static let weeklyReset = isoString(localDate(day: 25, hour: 21, minute: 18))

    @Test("Both rows, their resets and the plan are read; the sidebar never is")
    func screenshotLayout() async throws {
        let result = try await run(fixture: "synthetic-framework")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["bucketID"] as? String } == ["current", "weekly"])
        #expect(buckets[0]["usedPercentage"] as? Double == 0)
        #expect(buckets[0]["period"] as? String == "fiveHour")
        #expect(buckets[0]["resetAt"] as? String == Self.currentReset)
        #expect(buckets[1]["usedPercentage"] as? Double == 4)
        #expect(buckets[1]["period"] as? String == "weekly")
        #expect(buckets[1]["resetAt"] as? String == Self.weeklyReset)
        #expect(observation["planLabel"] as? String == "pro")
        // The sidebar's "Weekly limit … 73%" is a conversation title.
        let serialized = String(
            decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self
        )
        #expect(!serialized.contains("73"))
    }

    @Test("The page's island: rows found by their test IDs, labels in <strong>, no heading needed")
    func islandTestIDLayout() async throws {
        let result = try await run(fixture: "island-testid")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["bucketID"] as? String } == ["current", "weekly"])
        #expect(buckets.map { $0["period"] as? String } == ["fiveHour", "weekly"])
        #expect(buckets.map { $0["usedPercentage"] as? Double } == [0, 4])
        #expect(buckets[0]["resetAt"] as? String == Self.currentReset)
        #expect(buckets[1]["resetAt"] as? String == Self.weeklyReset)
        #expect(observation["planLabel"] is NSNull)
        // The sidebar's "Current usage … 88% used" is a conversation title.
        let serialized = String(
            decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self
        )
        #expect(!serialized.contains("88"))
    }

    /// The words are the likely ones, not taken from the page; the rows are
    /// found by the page's own test IDs in any language.
    @Test("The island is read in every supported language", arguments: [
        ["zh-Hans", "已使用 %@%", "06:18 重置", "11月25日 21:18 重置"],
        ["zh-Hant", "已使用 %@%", "上午6:18 重設", "11月25日 下午9:18 重設"],
        ["fr", "%@\u{00A0}% utilisés", "Réinitialisation à 06:18", "Réinitialisation le 25 nov. à 21:18"],
        ["de", "%@\u{00A0}% genutzt", "Wird um 06:18 zurückgesetzt", "Wird am 25. Nov. um 21:18 zurückgesetzt"],
        ["ja", "%@% 使用済み", "6:18 にリセット", "11月25日 21:18 にリセット"],
        ["ko", "%@% 사용됨", "오전 6:18에 재설정", "11월 25일 오후 9:18에 재설정"],
    ])
    func otherLanguages(words: [String]) async throws {
        let result = try await run(fixture: "island-testid") { page in
            for (from, to) in [
                ("Current usage</strong>\n                  <button", "Xyz</strong>\n                  <button"),
                ("Weekly limit", "Abc"),
                ("0% used", words[1].replacingOccurrences(of: "%@", with: "0")),
                ("4% used", words[1].replacingOccurrences(of: "%@", with: "4")),
                ("Resets at 6:18 AM", words[2]), ("Resets Nov 25 at 9:18 PM", words[3]),
            ] {
                #expect(page.contains(from), "\(from)")
                page = page.replacingOccurrences(of: from, with: to)
            }
        }
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["usedPercentage"] as? Double } == [0, 4])
        #expect(buckets.map { $0["resetAt"] as? String } == [Self.currentReset, Self.weeklyReset])
    }

    @Test("The settings dialog the page may redirect /usage to is read the same way")
    func settingsDialogRoute() async throws {
        let dialog = "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/app',search:'?settings=usage-limits',hash:''}"
        let result = try await run(fixture: "island-testid", location: dialog)
        #expect(result["status"] as? String == "success")
        for location in [
            "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/app',search:'?settings=general',hash:''}",
            "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/app',search:'?settings=usage-limits&x=1',hash:''}",
            "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/app',search:'?settings=usage-limits',hash:'#a'}",
        ] {
            let other = try await run(fixture: "island-testid", location: location)
            #expect(other["status"] as? String == "routeRejected")
        }
    }

    @Test("Without test IDs, labels in <strong> are found under the heading")
    func strongLabelFallback() async throws {
        let result = try await run(fixture: "synthetic-strong-labels")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["usedPercentage"] as? Double } == [7, 15])
        #expect(observation["planLabel"] as? String == "pro")
    }

    @Test("A label sharing its element with an icon is still read, and the plan badge inside the heading")
    func iconLabelLayout() async throws {
        let result = try await run(fixture: "synthetic-icon-label")
        #expect(result["status"] as? String == "success")
        let observation = try #require(result["observation"] as? [String: Any])
        let buckets = try #require(observation["buckets"] as? [[String: Any]])
        #expect(buckets.map { $0["usedPercentage"] as? Double } == [12, 30])
        #expect(buckets[0]["resetAt"] as? String == Self.currentReset)
        #expect(buckets[1]["resetAt"] is NSNull)
        #expect(observation["planLabel"] as? String == "ultra")
    }

    @Test("Two rows for one bucket report neither")
    func ambiguousRowsFailClosed() async throws {
        let result = try await run(fixture: "synthetic-ambiguous")
        #expect(result["status"] as? String == "usageUnavailable")
        #expect(result["reasonCode"] as? String == "PROVIDER_STRUCTURE_UNSUPPORTED")
    }

    @Test("A sign-in form on the Usage route asks for sign-in")
    func signedOut() async throws {
        let result = try await run(fixture: "synthetic-signed-out")
        #expect(result["status"] as? String == "signInRequired")
    }

    @Test("Only the exact Usage route is read")
    func otherRoutesAreRejected() async throws {
        for location in [
            "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/app',search:'',hash:''}",
            "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/usage',search:'?hl=en',hash:''}",
            "{protocol:'https:',origin:'https://gemini.google.com',pathname:'/usage',search:'',hash:'#uma_ot=x'}",
            "{protocol:'https:',origin:'https://claude.ai',pathname:'/usage',search:'',hash:''}",
        ] {
            let result = try await run(fixture: "synthetic-framework", location: location)
            #expect(result["status"] as? String == "routeRejected")
        }
    }

    private static func localDate(day: Int, hour: Int, minute: Int = 0) -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 11
        components.day = day
        components.hour = hour
        components.minute = minute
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

    @Test("Signed out, Gemini's start page with Google's sign-in link says so; its presence alone is looked at")
    func signedOutPage() throws {
        let context = try #require(JSContext())
        for file in ["claude-usage-extractor.js", "gemini-usage-extractor.js"] {
            context.evaluateScript(try String(contentsOf: Self.repositoryRoot.appendingPathComponent("BrowserExtension/Shared/\(file)"), encoding: .utf8))
        }
        func says(_ path: String, _ origin: String = "https://gemini.google.com", link: Bool = true) -> Bool? {
            context.evaluateScript("""
            UMAGeminiUsageExtractor.showsSignedOut(
              { querySelector: (what) => (\(link) && what === 'a[href^="https://accounts.google.com/ServiceLogin"]' ? {} : null) },
              { origin: "\(origin)", pathname: "\(path)" })
            """)?.toBool()
        }
        #expect(says("/app") == true)
        #expect(says("/app", link: false) == false)
        #expect(says("/usage") == false)
        #expect(says("/app", "https://example.com") == false)
    }

    private func run(
        fixture: String,
        location: String = usageLocation,
        changing change: (inout String) -> Void = { _ in }
    ) async throws -> [String: Any] {
        let root = Self.repositoryRoot
        var html = try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/GeminiUsage/\(fixture).html"),
            encoding: .utf8
        )
        change(&html)
        // As on the page: the Claude extractor supplies the shared reset reader.
        var scripts = ""
        for file in ["claude-usage-extractor.js", "gemini-usage-extractor.js"] {
            scripts += try String(
                contentsOf: root.appendingPathComponent("BrowserExtension/Shared/\(file)"),
                encoding: .utf8
            ) + "\n;"
        }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = GeminiFixtureLoadObserver()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: nil)
        try await loaded.wait()
        _ = try await webView.evaluateJavaScript(scripts + "true")
        let now = "new Date(\(Int64(Self.pageNow.timeIntervalSince1970 * 1000)))"
        let script = """
        JSON.stringify(UMAGeminiUsageExtractor.extractResult(document, \(location), \(now)))
        """
        let json = try #require(try await webView.evaluateJavaScript(script) as? String)
        return try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
    }
}

@MainActor
private final class GeminiFixtureLoadObserver: NSObject, WKNavigationDelegate {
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
