import AppKit
import CryptoKit
import Foundation
import Security

/// A stable release of AUV for Mac, as the release list names it.
struct AUVRelease: Equatable, Sendable {
    let version: String
    let build: Int?
    let archive: URL
    let sha256: String
    let size: Int64

    /// The newest stable release with a Mac download in the list. Drafts, test
    /// versions, other systems' releases and anything without a checksum or
    /// from another host are passed over.
    static func newest(in list: Data, hosts: Set<String> = AUVEdition.downloadHosts) throws -> AUVRelease? {
        struct Item: Decodable {
            struct Asset: Decodable {
                let name: String, size: Int64, digest: String?, browser_download_url: URL
            }
            let tag_name: String, draft: Bool, prerelease: Bool, assets: [Asset]
        }
        return try JSONDecoder().decode([Item].self, from: list).compactMap { item -> AUVRelease? in
            guard !item.draft, !item.prerelease, let tag = item.tag_name.wholeMatch(of: /v(\d+(?:\.\d+){1,3})(?:-(\d{10}))?/),
                  let asset = item.assets.first(where: { $0.name.wholeMatch(of: /AUV_Mac_[\d.]+_Universal\.zip/) != nil }),
                  let digest = asset.digest?.wholeMatch(of: /sha256:([0-9a-f]{64})/),
                  asset.browser_download_url.scheme == "https", hosts.contains(asset.browser_download_url.host() ?? ""),
                  (1...300_000_000).contains(asset.size) else { return nil }
            return AUVRelease(version: String(tag.1), build: tag.2.flatMap { Int($0) }, archive: asset.browser_download_url,
                              sha256: String(digest.1), size: asset.size)
        }
        .max { $1.isNewer(than: $0.version, build: $0.build ?? 0) }
    }

    func isNewer(than version: String, build: Int) -> Bool {
        switch self.version.compare(version, options: .numeric) {
        case .orderedDescending: true
        case .orderedAscending: false
        case .orderedSame: (self.build ?? 0) > build
        }
    }
}

enum AUVUpdateError: Error, Equatable {
    case offline
    /// Not what the release list promised, or not signed by AUV's developer.
    case notGenuine
    case cannotUnpack
}

/// The work of an update, off the main thread. Nothing is replaced before the
/// download has the promised checksum and Apple's and the developer's marks.
enum AUVUpdateWork {
    static let requirement = #"anchor apple generic and identifier "com.silkrd.uma" and certificate leaf[subject.OU] = "C6TUZVJ6SJ" and notarized"#

    static func checksum(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1 << 20), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The new app out of its archive, in a folder of its own beside it.
    static func unpack(_ archive: URL, for release: AUVRelease, newerThan build: Int,
                       isGenuine: (URL) -> Bool = AUVUpdateWork.isGenuine) throws -> URL {
        guard try checksum(of: archive) == release.sha256 else { throw AUVUpdateError.notGenuine }
        let folder = archive.deletingLastPathComponent().appendingPathComponent("new", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        guard run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path]) else { throw AUVUpdateError.cannotUnpack }
        let app = folder.appendingPathComponent("AUV.app", isDirectory: true)
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let version = info?["CFBundleShortVersionString"] as? String, version == release.version,
              let its = (info?["CFBundleVersion"] as? String).flatMap({ Int($0) }), its > build, release.build == nil || release.build == its,
              isGenuine(app) else { throw AUVUpdateError.notGenuine }
        return app
    }

    static func isGenuine(_ app: URL) -> Bool {
        var code: SecStaticCode?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess
    }

    /// Puts the new app in the old one's place in one step. False when this
    /// account may not: then the Finder has to do it, with an administrator.
    static func replace(_ old: URL, with new: URL) -> Bool {
        (try? FileManager.default.replaceItemAt(old, withItemAt: new, options: .usingNewMetadataOnly)) != nil
    }

    /// Opens the app once this process has ended: that very copy, not another
    /// one macOS still remembers under the same name, and only if the person
    /// has not opened it meanwhile.
    static func reopen(_ app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/pgrep -f "^$2/Contents/MacOS/" >/dev/null || /usr/bin/open -n "$2""#,
                             "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? process.run()
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}

/// AUV's own update: looks for a newer stable release, and on one click
/// downloads it, checks it, puts it in place and opens it. The Safari helper
/// and the Chrome extension come inside the app; the new AUV puts them in
/// place at its first start. An update never leads through the setup guide.
@MainActor
public final class AUVUpdateModel: ObservableObject {
    public static let shared = AUVUpdateModel()

    enum State: Equatable {
        case idle, checking, upToDate
        case available(AUVRelease)
        case downloading(AUVRelease, Double)
        case installing(AUVRelease)
        /// The new app is ready in this folder, for the person to drag.
        case byHand(URL)
        case failed(AUVUpdateError)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var checkedAt: Date?
    @Published var checksByItself: Bool {
        didSet {
            defaults.set(checksByItself, forKey: Self.automaticKey)
            if checksByItself { start() } else { clock?.cancel() }
        }
    }

    static let automaticKey = "AUVUpdateChecksByItself.v1"
    static let every: TimeInterval = 86_400

    let version: String, build: Int
    private let app: URL
    private let defaults: UserDefaults
    private let fetch: @Sendable (URL) async throws -> Data
    private var clock: Task<Void, Never>?
    private var work: Task<Void, Never>?

    init(bundle: Bundle = .main, version: String? = nil, build: Int? = nil, defaults: UserDefaults = .standard,
         fetch: @escaping @Sendable (URL) async throws -> Data = AUVUpdateModel.fetch) {
        self.version = version ?? bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        self.build = build ?? (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) } ?? 0
        app = bundle.bundleURL.resolvingSymlinksInPath()
        self.defaults = defaults
        self.fetch = fetch
        checksByItself = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
    }

    var release: AUVRelease? {
        if case let .available(release) = state { release } else { nil }
    }
    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: true
        case .idle, .upToDate, .available, .byHand, .failed: false
        }
    }

    /// Only the running app calls this. Before the person has agreed to the
    /// notice AUV connects to nothing.
    public func start() {
        clock?.cancel()
        guard checksByItself else { return }
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled {
                guard let self else { return }
                if self.defaults.bool(forKey: AUVSetupGuide.agreedKey), !self.isBusy, self.release == nil,
                   -(self.checkedAt?.timeIntervalSinceNow ?? -.infinity) >= Self.every { await self.check(quietly: true) }
                try? await Task.sleep(for: .seconds(600), tolerance: .seconds(120))
            }
        }
    }

    func check(quietly: Bool = false) async {
        guard !isBusy else { return }
        let before = state
        if !quietly { state = .checking }
        do {
            let newest = try AUVRelease.newest(in: await fetch(AUVEdition.releases))
            checkedAt = Date()
            if let newest, newest.isNewer(than: version, build: build) { state = .available(newest) } else { state = .upToDate }
        } catch {
            // Tried again in a day; only someone who asked hears of it.
            if quietly { checkedAt = Date(); state = before } else { state = .failed(.offline) }
        }
    }

    func update() {
        guard let release, work == nil else { return }
        state = .downloading(release, 0)
        work = Task {
            defer { work = nil }
            do { try await install(release) } catch { state = .failed(error as? AUVUpdateError ?? .offline) }
        }
    }

    private func install(_ release: AUVRelease) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AUV-Update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var keeps = false
        defer { if !keeps { try? FileManager.default.removeItem(at: folder) } }
        let archive = folder.appendingPathComponent("AUV.zip")
        try await AUVDownload.run(release.archive, to: archive, limit: release.size) { [weak self] part in
            Task { @MainActor in
                if case .downloading = self?.state { self?.state = .downloading(release, part) }
            }
        }
        state = .installing(release)
        let build = build, new = try await Task.detached { try AUVUpdateWork.unpack(archive, for: release, newerThan: build) }.value
        let its = Bundle(url: new)?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        // No guide for an update.
        defaults.set(its, forKey: AUVSetupGuide.updatedKey)
        let old = app
        let isInstalled = AUVInstallPlace.location(bundlePath: old.path, isOnReadOnlyVolume: false) == .applications
        guard isInstalled, await Task.detached(operation: { AUVUpdateWork.replace(old, with: new) }).value else {
            keeps = true
            state = .byHand(new)
            NSWorkspace.shared.activateFileViewerSelecting([new])
            return
        }
        AUVUpdateWork.reopen(old)
        // From the run loop, so that the work AUV waits for on quitting can run.
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    /// Nothing about the person or this Mac goes along.
    static let fetch: @Sendable (URL) async throws -> Data = { url in
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("AUV", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000 else { throw AUVUpdateError.offline }
        return data
    }

    /// A given state, for pictures and tests.
    func show(_ state: State) { self.state = state }
}

/// One file, with its progress.
private final class AUVDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let target: URL, limit: Int64, progress: @Sendable (Double) -> Void
    private var done: CheckedContinuation<Void, any Error>?
    private var problem: (any Error)?
    private var shown = 0.0

    private init(_ target: URL, _ limit: Int64, _ progress: @escaping @Sendable (Double) -> Void) {
        (self.target, self.limit, self.progress) = (target, limit, progress)
    }

    static func run(_ url: URL, to target: URL, limit: Int64, progress: @escaping @Sendable (Double) -> Void) async throws {
        let download = AUVDownload(target, limit, progress)
        let session = URLSession(configuration: .ephemeral, delegate: download, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("AUV", forHTTPHeaderField: "User-Agent")
        try await withCheckedThrowingContinuation { continuation in
            download.done = continuation
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten <= limit else { return downloadTask.cancel() }
        let part = Double(totalBytesWritten) / Double(max(limit, 1))
        if part - shown >= 0.01 { shown = part; progress(min(part, 1)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { problem = AUVUpdateError.offline; return }
        do { try FileManager.default.moveItem(at: location, to: target) } catch { problem = error }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if error != nil || problem != nil { done?.resume(throwing: AUVUpdateError.offline) } else { done?.resume() }
        done = nil
    }
}
