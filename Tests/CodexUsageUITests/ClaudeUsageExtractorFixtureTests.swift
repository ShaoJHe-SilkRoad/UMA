import Foundation
import Testing
import WebKit

/// Runs the shipped extractor against saved Usage page fixtures in a real DOM.
/// The JavaScriptCore tests elsewhere use hand-built stand-ins with no
/// `closest`, `parentElement` or selector semantics, so they cannot tell
/// whether a row is isolated on an actual page.
@Suite("Claude Usage extractor on page fixtures", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct ClaudeUsageExtractorFixtureTests {
    private struct Outcome: Equatable {
        var status: String
        var fiveHour: Double?
        var weekly: Double?
        var fiveHourReset: String?
        var weeklyReset: String?
        var modelSpecific: String?
        var plan: String?
    }

    private static let usageLocation =
        "{protocol:'https:',origin:'https://claude.ai',pathname:'/new',search:'',hash:'#settings/usage'}"

    /// The page shows resets as text in the viewer's own time zone, so the
    /// clock and the expected resets are local times: a Tuesday at 3 PM.
    private static let pageNow = localDate(day: 27, hour: 15)
    /// "Resets at 6:40 PM" on the same day.
    private static let sessionReset = isoString(localDate(day: 27, hour: 18, minute: 40))
    /// "Resets Saturday 9:00 AM" that week.
    private static let weeklyReset = isoString(localDate(day: 31, hour: 9))

    @Test("Redesigned page: both rows read from one shared section, resets included")
    func redesignedPageReadsBothRows() async throws {
        let outcome = try await extract(fixture: "redesign-2026-10")
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 8,
            weekly: 14,
            fiveHourReset: Self.sessionReset,
            weeklyReset: Self.weeklyReset
        ))
    }

    /// Safari reads background scripts in the Mac's own text encoding. On a Mac
    /// set to Chinese this once left two readers with broken regular expressions
    /// and the extension never started (MacBook, 2026-12-30).
    @Test("The packaged reader reads a Chinese page in every Mac's text encoding",
          arguments: PackagedExtensionScript.encodings)
    func packagedReaderIgnoresTheTextEncoding(_ encoding: CFStringEncodings) async throws {
        let expected = try await extract(fixture: "chinese")
        #expect(expected.status == "success")
        #expect(try await extract(fixture: "chinese", packagedReadIn: encoding) == expected)
    }

    @Test("Every extension script is plain ASCII once packaged")
    func packagedScriptsAreASCII() throws {
        let folder = Self.repositoryRoot.appendingPathComponent("BrowserExtension/Shared")
        let scripts = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "js" }
        #expect(scripts.count >= 11)
        for script in scripts {
            #expect(try PackagedExtensionScript.data(script).allSatisfy { $0 < 128 }, "\(script.lastPathComponent)")
        }
        let packaging = try String(
            contentsOf: Self.repositoryRoot.appendingPathComponent("script/package_uma_safari_host_production.sh"),
            encoding: .utf8
        )
        let escaping = try #require(packaging.range(of: "ascii_extension_scripts.rb"))
        let signing = try #require(packaging.range(of: "\nsign --identifier"))
        #expect(escaping.lowerBound < signing.lowerBound)
        #expect(packaging.contains("PRODUCTION_SCRIPT_NOT_ASCII"))
    }

    /// A 5-hour reset can be at most five hours away. "Resets at 6:40 PM"
    /// read at 9 AM would be nearly ten hours ahead, so it is left unknown
    /// rather than shown as a wrong time.
    @Test("The plan beside \"Your usage\" is read, lowercased, with the quota")
    func readsPlanBadge() async throws {
        let outcome = try await extract(fixture: "redesign-2026-11-plan")
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 8,
            weekly: 14,
            fiveHourReset: Self.sessionReset,
            weeklyReset: Self.weeklyReset,
            plan: "max"
        ))
    }

    @Test("December page: the weekly toggle with an empty span still labels its row")
    func decemberPageReadsBothRows() async throws {
        let outcome = try await extract(fixture: "redesign-2026-12")
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 8,
            weekly: 14,
            fiveHourReset: Self.sessionReset,
            weeklyReset: Self.weeklyReset,
            plan: "max"
        ))
    }

    @Test("A weekly toggle whose extra child shows text is not a label")
    func toggleWithVisibleChildIsNotALabel() async throws {
        let outcome = try await extract(fixture: "negative-toggle-visible-child")
        #expect(outcome.status == "success")
        #expect(outcome.fiveHour == 8)
        #expect(outcome.weekly == nil)
    }

    /// Claude marks its rows during an offer, such as doubled usage. Neither a
    /// badge, nor other words in the name, nor another scale may hide a row.
    @Test("An offer shown on the page never hides the usage", arguments: [
        "offer-badge-in-label", "offer-words-in-label", "offer-doubled-scale", "unknown-row-names", "chinese",
    ])
    func offerKeepsBothRows(fixture: String) async throws {
        let outcome = try await extract(fixture: fixture)
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 8,
            weekly: 14,
            fiveHourReset: Self.sessionReset,
            weeklyReset: Self.weeklyReset,
            plan: "max"
        ))
    }

    /// The page in another language. Its structure is the live page's; the
    /// words are partly from Claude's help pages and otherwise the likely ones,
    /// so each is also read with row names no reader knows: then only the
    /// page's own marking tells the rows apart.
    struct Wording: Sendable, CustomTestStringConvertible {
        let language, heading, session, week, percent, used, sessionReset, weeklyReset: String
        var testDescription: String { language }
    }

    nonisolated static let wordings = [
        Wording(language: "zh-Hant", heading: "您的用量", session: "目前工作階段", week: "本週", percent: "%@%",
                used: "已使用 %@%", sessionReset: "下午6:40 重設", weeklyReset: "週六上午9:00重設"),
        Wording(language: "fr", heading: "Votre utilisation", session: "Session actuelle", week: "Cette semaine", percent: "%@\u{202F}%",
                used: "%@\u{202F}% utilisés", sessionReset: "Réinitialisation à 18:40", weeklyReset: "Réinitialisation sam. 09:00"),
        Wording(language: "de", heading: "Ihre Nutzung", session: "Aktuelle Sitzung", week: "Diese Woche", percent: "%@\u{00A0}%",
                used: "%@\u{00A0}% verwendet", sessionReset: "Wird um 18:40 zurückgesetzt", weeklyReset: "Wird am Samstag um 09:00 zurückgesetzt"),
        Wording(language: "ja", heading: "使用状況", session: "現在のセッション", week: "今週", percent: "%@%",
                used: "%@% 使用済み", sessionReset: "18:40にリセット", weeklyReset: "土曜日 9:00にリセット"),
        Wording(language: "ko", heading: "사용량", session: "현재 세션", week: "이번 주", percent: "%@%",
                used: "%@% 사용됨", sessionReset: "오후 6:40에 재설정", weeklyReset: "토요일 오전 9:00에 재설정"),
    ]

    @Test("The page is read in every supported language, also with row names it does not know",
          arguments: wordings, [false, true])
    func otherLanguages(wording: Wording, unknownNames: Bool) async throws {
        func share(_ pattern: String, _ value: String) -> String { pattern.replacingOccurrences(of: "%@", with: value) }
        let outcome = try await extract(fixture: "chinese") { page in
            for (from, to) in [
                ("<html>", "<html lang=\"\(wording.language)\">"),
                ("您的用量", unknownNames ? "Xyz" : wording.heading),
                ("当前会话", unknownNames ? "Abcde" : wording.session),
                ("本周", unknownNames ? "Fghij" : wording.week),
                ("8% used", share(wording.used, "8")), ("14% used", share(wording.used, "14")),
                (">8%<", ">\(share(unknownNames ? wording.percent : wording.used, "8"))<"),
                (">14%<", ">\(share(unknownNames ? wording.percent : wording.used, "14"))<"),
                ("周二18:40 重置", wording.sessionReset),
                ("星期六<span>09:00</span> 重置", wording.weeklyReset),
            ] {
                #expect(page.contains(from), "\(from)")
                page = page.replacingOccurrences(of: from, with: to)
            }
        }
        #expect(outcome == Outcome(
            status: "success", fiveHour: 8, weekly: 14,
            fiveHourReset: Self.sessionReset, weeklyReset: Self.weeklyReset, plan: "max"
        ))
    }

    @Test("What is left is never read as used, in any language")
    func remainingShareInOtherLanguages() async throws {
        for text in ["92% left", "92 % restants", "92 % verfügbar", "92 % nicht genutzt", "残り92%", "92% 使用可能", "92% 未使用",
                     "92% 남음", "92% 사용 가능", "剩余 92%", "剩餘 92%", "未使用 92%", "92 % non utilisés"] {
            #expect(try await evaluate("finitePercentage", text) == nil, "\(text)")
        }
        for text in ["8%", "8 %", "8\u{202F}% utilisés", "8\u{00A0}% genutzt", "8% 使用済み", "8% 사용됨", "已使用 8%", "8％"] {
            #expect(try await evaluate("finitePercentage", text) == "8", "\(text)")
        }
        #expect(try await evaluate("finitePercentage", "8,5 % verwendet") == "8.5")
    }

    @Test("Rows that cannot be told apart are not guessed")
    func unknownRowsAreNotGuessed() async throws {
        #expect(try await extract(fixture: "negative-unknown-names-third-meter").status == "usageUnavailable")
    }

    @Test("Two plan badges, or none, read as no plan, and the quota still reads")
    func ambiguousOrMissingPlanIsNil() async throws {
        let two = try await extract(fixture: "negative-two-plan-badges")
        #expect(two.status == "success" && two.fiveHour == 8 && two.plan == nil)
        let none = try await extract(fixture: "redesign-2026-10")
        #expect(none.status == "success" && none.plan == nil)
    }

    @Test("A text reset beyond its window's length is not reported")
    func textResetBeyondWindowIsNotReported() async throws {
        let outcome = try await extract(
            fixture: "redesign-2026-10",
            now: Self.localDate(day: 27, hour: 9)
        )
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 8,
            weekly: 14,
            fiveHourReset: nil,
            weeklyReset: Self.weeklyReset
        ))
    }

    @Test("Each reset wording Claude shows is read in local time")
    func resetWordings() async throws {
        let cases: [(String, Date?)] = [
            ("Resets at 6:40 PM", Self.localDate(day: 27, hour: 18, minute: 40)),
            ("Resets 4 PM", Self.localDate(day: 27, hour: 16)),
            ("Resets at 2:00 PM", Self.localDate(day: 28, hour: 14)),
            ("Resets at 18:40", Self.localDate(day: 27, hour: 18, minute: 40)),
            ("Resets Saturday 9:00 AM", Self.localDate(day: 31, hour: 9)),
            ("Resets Sat 9:00 AM", Self.localDate(day: 31, hour: 9)),
            ("Resets on Saturday at 9:00 AM", Self.localDate(day: 31, hour: 9)),
            ("Resets Tuesday 2:00 PM", Self.localDate(month: 11, day: 3, hour: 14)),
            ("Resets tomorrow at 9:00 AM", Self.localDate(day: 28, hour: 9)),
            ("Resets Nov 2, 9:00 AM", Self.localDate(month: 11, day: 2, hour: 9)),
            ("Resets in 2 hr 5 min", nil),
            ("Resets in 45 min", nil),
            ("Resets soon", nil),
            ("Resets Aug 5", nil),
            ("Resets at 13:00 PM", nil),
            ("周三03:40 重置", Self.localDate(day: 28, hour: 3, minute: 40)),
            ("星期六06:00 重置", Self.localDate(day: 31, hour: 6)),
            ("週六 09:00 重設", Self.localDate(day: 31, hour: 9)),
            ("将于周日下午6:40重置", Self.localDate(month: 11, day: 1, hour: 18, minute: 40)),
            ("星期二 14:00 重置", Self.localDate(month: 11, day: 3, hour: 14)),
            ("18:40 重置", Self.localDate(day: 27, hour: 18, minute: 40)),
            ("今天下午6:40 重置", Self.localDate(day: 27, hour: 18, minute: 40)),
            ("明天凌晨12:05 重置", Self.localDate(day: 28, hour: 0, minute: 5)),
            ("明天中午12点重置", Self.localDate(day: 28, hour: 12)),
            ("11月2日 09:00 重置", Self.localDate(month: 11, day: 2, hour: 9)),
            ("2026年11月2日 上午9点30分重置", Self.localDate(month: 11, day: 2, hour: 9, minute: 30)),
            ("重置时间：周三 03:40", Self.localDate(day: 28, hour: 3, minute: 40)),
            ("2 小时 5 分钟后重置", nil),
            ("免费重置", nil),
            ("限额重置", nil),
            ("周六 25:00 重置", nil),
            ("于 12月25日 GMT-4 03:59 到期", nil),
            ("1月3日 结束", nil),
            ("將於週六上午9:00重設", Self.localDate(day: 31, hour: 9)),
            ("10月31日週六 上午9:00重設", Self.localDate(day: 31, hour: 9)),
            ("2 小時後重設", nil),
            ("Réinitialisation samedi à 9:00", Self.localDate(day: 31, hour: 9)),
            ("Se réinitialise mar. 14:00", Self.localDate(month: 11, day: 3, hour: 14)),
            ("Réinitialisation à 18 h 40", Self.localDate(day: 27, hour: 18, minute: 40)),
            ("Réinitialisation demain à 9 h", Self.localDate(day: 28, hour: 9)),
            ("Réinitialisation sam. 31 oct. à 9:00", Self.localDate(day: 31, hour: 9)),
            ("Réinitialisation ven. 31 oct. à 9:00", nil),
            ("Réinitialisation dans 2 h 17 min", nil),
            ("Réinitialisation dans 2 h", nil),
            ("Réinitialiser gratuitement", nil),
            ("Wird am Samstag um 09:00 Uhr zurückgesetzt", Self.localDate(day: 31, hour: 9)),
            ("Setzt sich morgen um 9 Uhr zurück", Self.localDate(day: 28, hour: 9)),
            ("Zurücksetzung Sa., 31. Okt., 9:00", Self.localDate(day: 31, hour: 9)),
            ("Zurücksetzung am 31.10.2026, 09:00", Self.localDate(day: 31, hour: 9)),
            ("Reset in 2 Std. 17 Min.", nil),
            ("Kostenlos zurücksetzen", nil),
            ("土曜日 9:00にリセット", Self.localDate(day: 31, hour: 9)),
            ("10月31日(土) 午前9:00にリセットされます", Self.localDate(day: 31, hour: 9)),
            ("リセット：明日 9:00", Self.localDate(day: 28, hour: 9)),
            ("2時間17分後にリセット", nil),
            ("無料でリセット", nil),
            ("토요일 오전 9:00에 재설정", Self.localDate(day: 31, hour: 9)),
            ("10월 31일 (토) 오전 9:00에 초기화됩니다", Self.localDate(day: 31, hour: 9)),
            ("오후 6시 40분에 초기화", Self.localDate(day: 27, hour: 18, minute: 40)),
            ("2시간 17분 후 초기화", nil),
            ("무료로 재설정", nil),
        ]
        for (text, expected) in cases {
            let read = try await readResetText(text)
            #expect(read == expected.map(Self.isoString), "\(text)")
        }
    }

    /// The live page showed both rows at the same value, which hid a missed
    /// weekly label: the 5-hour row then spread over both rows unnoticed.
    @Test("Equal values in both rows: each row is still found on its own")
    func equalValuesStillFindBothRows() async throws {
        let outcome = try await extract(fixture: "redesign-2026-10-equal-values")
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 14,
            weekly: 14,
            fiveHourReset: Self.sessionReset,
            weeklyReset: Self.weeklyReset
        ))
    }

    @Test("A model-specific weekly row is not taken as all models")
    func modelSpecificWeeklyRowIsNotAllModels() async throws {
        let outcome = try await extract(fixture: "redesign-2026-10-model-rows")
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 8,
            weekly: 14,
            fiveHourReset: Self.sessionReset,
            weeklyReset: Self.weeklyReset
        ))
    }

    @Test("Pre-redesign page still reads, resets included")
    func legacyPageStillReads() async throws {
        let outcome = try await extract(fixture: "legacy-2026-08")
        #expect(outcome == Outcome(
            status: "success",
            fiveHour: 44,
            weekly: 61,
            fiveHourReset: "2026-08-01T16:00:00.000Z",
            weeklyReset: "2026-08-05T09:00:00.000Z"
        ))
    }

    @Test("Two weekly rows: the weekly value is not guessed")
    func twoWeeklyRowsLeaveWeeklyUnread() async throws {
        let outcome = try await extract(fixture: "negative-two-weekly-rows")
        #expect(outcome == Outcome(status: "success", fiveHour: 8, weekly: nil))
    }

    @Test("A row holding two percentages is not read")
    func sharedRowIsNotRead() async throws {
        let outcome = try await extract(fixture: "negative-shared-row")
        #expect(outcome == Outcome(status: "success", fiveHour: nil, weekly: 14))
    }

    @Test("A remaining share is never read as used")
    func remainingShareIsNotRead() async throws {
        let outcome = try await extract(fixture: "negative-remaining-share")
        #expect(outcome.status == "usageUnavailable")
        #expect(outcome.fiveHour == nil && outcome.weekly == nil)
    }

    @Test("A sign-in form wins over any visible row")
    func signInFormIsReported() async throws {
        let outcome = try await extract(fixture: "negative-login")
        #expect(outcome.status == "signInRequired")
    }

    @Test("Any other route is rejected before the page is read")
    func otherRouteIsRejected() async throws {
        let outcome = try await extract(
            fixture: "redesign-2026-10",
            location: "{protocol:'https:',origin:'https://claude.ai',pathname:'/new',search:'',hash:'#settings/account'}"
        )
        #expect(outcome.status == "routeRejected")
    }

    private static func localDate(month: Int = 10, day: Int, hour: Int, minute: Int = 0) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(
            timeZone: .current, year: 2026, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    private static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func jsDate(_ date: Date) -> String {
        "new Date(\(Int64(date.timeIntervalSince1970 * 1000)))"
    }

    private func readResetText(_ text: String) async throws -> String? {
        try await evaluate("textResetDate", text)
    }

    private func evaluate(_ function: String, _ text: String) async throws -> String? {
        let extractor = try String(contentsOf: Self.extractorURL, encoding: .utf8)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let literal = String(
            data: try JSONSerialization.data(withJSONObject: [text]),
            encoding: .utf8
        )!
        let script = extractor + """

        ;(() => {
          const d = UMAClaudeUsageExtractor.\(function)(\(literal)[0], \(Self.jsDate(Self.pageNow)));
          return d === null ? "" : d.toISOString ? d.toISOString() : String(d);
        })()
        """
        let result = try await webView.evaluateJavaScript(script) as? String
        return result?.isEmpty == false ? result : nil
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var extractorURL: URL {
        repositoryRoot.appendingPathComponent("BrowserExtension/Shared/claude-usage-extractor.js")
    }

    private func extract(
        fixture: String,
        location: String = usageLocation,
        now: Date = pageNow,
        packagedReadIn encoding: CFStringEncodings? = nil,
        changing change: (inout String) -> Void = { _ in }
    ) async throws -> Outcome {
        let root = Self.repositoryRoot
        var html = try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/ClaudeUsage/\(fixture).html"),
            encoding: .utf8
        )
        change(&html)
        let extractor = try encoding.map { try PackagedExtensionScript.read(Self.extractorURL, in: $0) }
            ?? String(contentsOf: Self.extractorURL, encoding: .utf8)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = FixtureLoadObserver()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: nil)
        try await loaded.wait()
        _ = try await webView.evaluateJavaScript(extractor + "\n;true")
        let script = """
        JSON.stringify((() => {
          const r = UMAClaudeUsageExtractor.extractResult(document, \(location), \(Self.jsDate(now)));
          const o = r.observation || {};
          return {
            status: r.status,
            fiveHour: o.fiveHour ? o.fiveHour.usedPercentage : null,
            weekly: o.weeklyAllModels ? o.weeklyAllModels.usedPercentage : null,
            fiveHourReset: o.fiveHour ? o.fiveHour.resetAt : null,
            weeklyReset: o.weeklyAllModels ? o.weeklyAllModels.resetAt : null,
            modelSpecific: o.modelSpecificWeekly ? o.modelSpecificWeekly.modelFamily : null,
            plan: o.planLabel === undefined ? null : o.planLabel,
          };
        })())
        """
        let json = try #require(try await webView.evaluateJavaScript(script) as? String)
        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        return Outcome(
            status: object["status"] as? String ?? "",
            fiveHour: object["fiveHour"] as? Double,
            weekly: object["weekly"] as? Double,
            fiveHourReset: object["fiveHourReset"] as? String,
            weeklyReset: object["weeklyReset"] as? String,
            modelSpecific: object["modelSpecific"] as? String,
            plan: object["plan"] as? String
        )
    }
}

@MainActor
private final class FixtureLoadObserver: NSObject, WKNavigationDelegate {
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

/// An extension script as the Safari helper ships it, run through the same step
/// as the packaging script.
enum PackagedExtensionScript {
    /// Japanese is the variant web pages use, where 0x5C is a backslash.
    static let encodings: [CFStringEncodings] = [.GB_18030_2000, .dosJapanese, .big5, .EUC_KR]

    static func data(_ source: URL) throws -> Data {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).js")
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: source, to: copy)
        let ruby = Process()
        ruby.executableURL = URL(fileURLWithPath: "/usr/bin/ruby")
        ruby.arguments = [root.appendingPathComponent("script/ascii_extension_scripts.rb").path, copy.path]
        try ruby.run()
        ruby.waitUntilExit()
        guard ruby.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return try Data(contentsOf: copy)
    }

    static func read(_ source: URL, in encoding: CFStringEncodings) throws -> String {
        let value = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
        guard let text = String(data: try data(source), encoding: String.Encoding(rawValue: value)) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }
}
