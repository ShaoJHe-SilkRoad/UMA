import ClaudeBrowserBridgeProtocol
import Foundation

/// What LibTV's spent tab last showed, added up by project, for the full
/// views only. Kept in the app's defaults until LibTV
/// is turned off. Only project names and credits are here: no prompt, task
/// or model was ever read.
public struct LibTVSpending: Codable, Equatable, Sendable {
    public struct Project: Codable, Equatable, Sendable {
        /// Empty for work outside a project.
        public let name: String
        public let credits: Decimal
        public let rowCount: Int

        public init(name: String, credits: Decimal, rowCount: Int) {
            self.name = name
            self.credits = credits
            self.rowCount = rowCount
        }
    }

    /// The rows the page showed (at most 50) and their sum.
    public let rowCount: Int
    public let credits: Decimal
    /// The oldest and newest of those rows.
    public let since: Date
    public let until: Date
    /// Every spent row on every page, and their sum, as the page totals them.
    public let allRowCount: Int?
    public let allCredits: Decimal?
    /// The ten projects that spent the most go by name; the rest are counted.
    public let projectCount: Int
    public let projects: [Project]

    /// The projects not named, and what they spent.
    public var others: (count: Int, credits: Decimal, rowCount: Int)? {
        guard projectCount > projects.count else { return nil }
        let named = projects.reduce(Decimal(0)) { $0 + $1.credits }
        let rows = projects.reduce(0) { $0 + $1.rowCount }
        return (projectCount - projects.count, max(credits - named, 0), max(rowCount - rows, 0))
    }

    init?(_ read: LibTVBrowserSpending) {
        func exact(_ value: Double) -> Decimal? {
            guard value.isFinite, value >= 0 else { return nil }
            return Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX"))
        }
        func date(_ raw: String) -> Date? {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return fractional.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        }
        guard let credits = exact(read.credits), let since = date(read.firstAt), let until = date(read.lastAt)
        else { return nil }
        var projects: [Project] = []
        for project in read.projects {
            guard let spent = exact(project.credits) else { return nil }
            projects.append(Project(name: project.name, credits: spent, rowCount: project.rowCount))
        }
        rowCount = read.rowCount
        self.credits = credits
        self.since = since
        self.until = until
        allRowCount = read.allRowCount
        allCredits = read.allCredits.flatMap(exact)
        projectCount = read.projectCount
        self.projects = projects
    }

    public init(
        rowCount: Int, credits: Decimal, since: Date, until: Date,
        allRowCount: Int?, allCredits: Decimal?, projectCount: Int, projects: [Project]
    ) {
        self.rowCount = rowCount
        self.credits = credits
        self.since = since
        self.until = until
        self.allRowCount = allRowCount
        self.allCredits = allCredits
        self.projectCount = projectCount
        self.projects = projects
    }
}

public final class LibTVSpendingStore: @unchecked Sendable {
    public static let shared = LibTVSpendingStore(defaults: .standard)
    static let key = "auv.libtv.spending.v1"
    public static let didChange = Notification.Name("AUVLibTVSpendingDidChange")

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var latest: LibTVSpending? {
        lock.withLock {
            defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(LibTVSpending.self, from: $0) }
        }
    }

    func record(_ read: LibTVBrowserSpending) {
        guard let spending = LibTVSpending(read) else { return }
        let changed = lock.withLock { () -> Bool in
            guard let data = try? JSONEncoder().encode(spending), data != defaults.data(forKey: Self.key) else { return false }
            defaults.set(data, forKey: Self.key)
            return true
        }
        if changed { NotificationCenter.default.post(name: Self.didChange, object: nil) }
    }

    public func clear() {
        lock.withLock { defaults.removeObject(forKey: Self.key) }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
