import Foundation

/// Whose character it is, where it was found and how it may be used. It is
/// part of the theme, so it goes wherever the pictures go.
public struct AUVThemeCredit: Codable, Hashable, Sendable {
    public var artist = "", source = "", terms = ""

    public init(artist: String = "", source: String = "", terms: String = "") { (self.artist, self.source, self.terms) = (artist, source, terms) }

    enum CodingKeys: String, CodingKey { case artist, source, terms }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> String { (try? box.decode(String.self, forKey: key)) ?? "" }
        self.init(artist: read(.artist), source: read(.source), terms: read(.terms))
        tidy()
    }

    var isEmpty: Bool { [artist, source, terms].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    /// Only a web page can be opened from it.
    var link: URL? {
        guard let url = URL(string: source.trimmingCharacters(in: .whitespacesAndNewlines)), ["https", "http"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false else { return nil }
        return url
    }

    /// Each on one line, however it came in.
    mutating func tidy() {
        func line(_ text: String, _ most: Int) -> String { String(text.components(separatedBy: .controlCharacters).joined(separator: " ").prefix(most)) }
        (artist, source, terms) = (line(artist, 80), line(source, 400), line(terms, 200))
    }

    /// "Art: ZipZipPipe, non-commercial use only"
    func line(_ zh: Bool) -> String {
        let parts = [artist, terms].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return zh ? "图片来源" : "Where the art is from" }
        return (artist.isEmpty ? "" : zh ? "原作：" : "Art: ") + parts.joined(separator: zh ? "，" : ", ")
    }

    /// For whoever opens the file without AUV.
    static let page = "CREDITS.txt"
    static func text(_ credits: [AUVThemeCredit]) -> String {
        credits.map { credit in
            [("Art / 原作者", credit.artist), ("Source / 来源", credit.source), ("Use / 使用条件", credit.terms)].filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}

extension AUVThemeSet {
    /// Everybody named by the themes in it, each once.
    var credits: [AUVThemeCredit] {
        var found: [AUVThemeCredit] = []
        for slot in [all] + agents.keys.sorted().compactMap({ agents[$0] }) where slot.mode == .own && !slot.theme.credit.isEmpty && !found.contains(slot.theme.credit) { found.append(slot.theme.credit) }
        return found
    }
}
