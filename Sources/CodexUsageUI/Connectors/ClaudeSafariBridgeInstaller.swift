import AppKit
import ClaudeBrowserBridgeProtocol
import ClaudeSafariHostIPC
import CoreServices
import Foundation
import os

/// Where the Safari Bridge that Claude's exact sync needs stands on this Mac.
///
/// The Bridge is its own app because Safari only loads a web extension from an
/// app it knows about. AUV carries the exact build it is pinned to, packed as
/// an archive, and unpacks it into ~/Applications. There is then one app on the
/// Mac that Safari can take the extension from: a second one, even inside AUV
/// or on its installer disk, can end up in Safari's list beside the first.
public enum ClaudeSafariBridgeStatus: Equatable, Sendable {
    /// The installed Bridge is the build this AUV is pinned to.
    case ready
    /// No Bridge is installed.
    case missing
    /// A Bridge is installed, but not the build this AUV is pinned to.
    case outdated
    /// The right build is installed but still carries the download flag, so
    /// macOS runs it from a temporary copy that Safari will not talk to.
    case needsRepair
    /// AUV is running from a quarantined download location; macOS gives it a
    /// temporary path there, so it must be moved to Applications first.
    case appNotInApplications
}

struct ClaudeSafariBridgeIdentity: Equatable, Sendable {
    let build: String
    let generation: String

    init(build: String, generation: String) {
        self.build = build
        self.generation = generation
    }

    init?(info: [String: Any]) {
        guard let build = info["CFBundleVersion"] as? String,
              let generation = info["UMARuntimeGenerationID"] as? String
        else { return nil }
        self.init(build: build, generation: generation)
    }

    static func of(app url: URL) -> Self? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist) as? [String: Any] else { return nil }
        return Self(info: info)
    }
}

public enum ClaudeSafariBridgeInstallError: Error, Equatable, Sendable {
    case notBundled
    case appNotInApplications
    case copyFailed
    /// An old copy could not be moved to the Trash: still open, or in a
    /// folder that needs the administrator's password.
    case oldCopyInUse
    case launchFailed
    case removeFailed
}

struct ClaudeSafariBridgeInstaller {
    static let bundledRelativePath = "Contents/Library/SafariBridge/AUV Safari Bridge.zip"
    static let applicationName = "AUV Safari Bridge.app"
    static let extensionIdentifier = "com.silkrd.uma.ClaudeBrowserCompanion"

    /// The packed Bridge inside AUV, unpacked on install.
    let bundledBridge: URL
    /// Its version, such as "0.15.1", as AUV's own Info.plist names it.
    var bundledVersion: String? = nil
    /// The build and runtime generation AUV is pinned to.
    let expected: ClaudeSafariBridgeIdentity
    /// AUV's own bundle, so a copy inside it is never taken for an install.
    let appBundle: URL
    let runsFromApplications: Bool
    /// Where a new install goes: ~/Applications.
    let installDirectory: URL
    var installedCopies: () -> [URL]
    var identity: (URL) -> ClaudeSafariBridgeIdentity? = ClaudeSafariBridgeIdentity.of(app:)
    /// Unpacks the archive into a folder and says where the app is.
    var unpack: @Sendable (URL, URL) async -> URL? = { await ClaudeSafariBridgeProcess.unpack($0, into: $1) }
    /// Makes an installed copy the one macOS and Safari know.
    var register: (URL) -> Void = { LSRegisterURL($0 as CFURL, true) }
    var quitRunning: @MainActor () async -> Void = {}
    var launch: @MainActor (URL) async -> Bool = { _ in true }
    /// Whether Safari's Settings came up at the extension.
    var openSafariExtensionSettings: @MainActor () async -> Bool = { true }
    var openClaudeInSafari: @MainActor () async -> Void = {}
    /// Whether Safari lists the extension, and has it ticked.
    var extensionState: @MainActor () async -> ClaudeSafariExtensionState = { .unknown }
    /// Has Safari look for an installed copy's extension again.
    var registerAgain: @Sendable (URL) async -> Void = { _ in }
    var fileManager: FileManager = .default
    var isQuarantined: (URL) -> Bool = ClaudeSafariBridgeQuarantine.isQuarantined
    var clearQuarantine: (URL) -> Void = ClaudeSafariBridgeQuarantine.clear
    /// Moves an old copy out of the way; the Trash, so nothing is lost.
    var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Tells Launch Services and Safari's extension registry to forget a copy
    /// before it goes, so Safari cannot keep loading its extension from the
    /// Trash or from a copy that is no longer the one in use.
    var forget: (URL) -> Void = { _ in }
    /// The version people see, such as "0.15.1", read from a copy's Info.plist.
    var marketingVersion: (URL) -> String? = { url in
        (NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
            as? [String: Any])?["CFBundleShortVersionString"] as? String
    }

    /// Folders an installed Bridge may live in (/Applications and
    /// ~/Applications in the running app). Launch Services also lists any copy
    /// it has seen elsewhere, such as one inside a release package on an
    /// external drive; updating that copy in place would put the Bridge where it
    /// disappears with the drive. Nil means any folder (tests).
    var applicationFolders: [URL]? = nil

    /// Copies that count as installed: in an Applications folder, not inside
    /// AUV, not in the Trash.
    var installed: [URL] {
        installedCopies().filter { url in
            let path = url.standardizedFileURL.path
            let inApplications = applicationFolders.map { folders in
                folders.contains { path.hasPrefix($0.standardizedFileURL.path + "/") }
            } ?? true
            return inApplications
                && !path.hasPrefix(appBundle.standardizedFileURL.path + "/")
                && !path.contains("/.Trash/")
        }
    }

    /// Copies macOS knows of outside the Applications folders: in the Trash,
    /// on an install disk, on an external drive. Safari can list the
    /// extension of any of them, which is how it shows two.
    var strayCopies: [URL] {
        let kept = Set(installed.map(\.standardizedFileURL))
        return installedCopies().filter { url in
            !kept.contains(url.standardizedFileURL)
                && !url.standardizedFileURL.path.hasPrefix(appBundle.standardizedFileURL.path + "/")
        }
    }

    func status() -> ClaudeSafariBridgeStatus {
        let copies = installed
        let pinned = copies.filter { identity($0) == expected }
        // An older copy beside the right one can be the one Safari loads its
        // extension from, so the Bridge is not ready until it is gone.
        if pinned.contains(where: { !isQuarantined($0) }), pinned.count == copies.count {
            return .ready
        }
        if !pinned.isEmpty, pinned.count == copies.count { return .needsRepair }
        if !copies.isEmpty { return .outdated }
        return runsFromApplications ? .missing : .appNotInApplications
    }

    /// The versions of the installed copies.
    var installedVersions: [String] {
        installed.map { marketingVersion($0) ?? "?" }
    }

    /// An outdated copy is replaced in its folder if that folder can be written;
    /// otherwise, and for a first install, the Bridge goes to ~/Applications.
    /// Either way it takes the current name, so a copy still called
    /// "UMA Safari Bridge" is replaced by "AUV Safari Bridge" beside it.
    func destination() -> URL {
        if let current = installed.first {
            let folder = current.deletingLastPathComponent()
            if fileManager.isWritableFile(atPath: folder.path) {
                return folder.appendingPathComponent(Self.applicationName, isDirectory: true)
            }
        }
        return installDirectory.appendingPathComponent(Self.applicationName, isDirectory: true)
    }

    @MainActor
    func install() async throws -> URL {
        guard fileManager.fileExists(atPath: bundledBridge.path) else {
            throw ClaudeSafariBridgeInstallError.notBundled
        }
        guard runsFromApplications else { throw ClaudeSafariBridgeInstallError.appNotInApplications }
        let target = destination()
        // Unpacked and looked at before anything that works is taken away.
        let folder: URL
        do {
            try fileManager.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            folder = try fileManager.url(
                for: .itemReplacementDirectory, in: .userDomainMask,
                appropriateFor: target.deletingLastPathComponent(), create: true
            )
        } catch {
            throw ClaudeSafariBridgeInstallError.copyFailed
        }
        defer { try? fileManager.removeItem(at: folder) }
        guard let fresh = await unpack(bundledBridge, folder), identity(fresh) == expected else {
            throw ClaudeSafariBridgeInstallError.copyFailed
        }
        await quitRunning()
        forgetStrayCopies()
        do {
            // Every other copy goes too: Safari may load the extension from
            // any copy it knows of, and an old one left beside the new one is
            // how an update can seem not to take.
            for copy in installed where copy.standardizedFileURL != target.standardizedFileURL {
                forget(copy)
                try discard(copy)
            }
            if fileManager.fileExists(atPath: target.path) {
                forget(target)
                try discard(target)
            }
        } catch {
            throw ClaudeSafariBridgeInstallError.oldCopyInUse
        }
        do {
            try fileManager.moveItem(at: fresh, to: target)
        } catch {
            throw ClaudeSafariBridgeInstallError.copyFailed
        }
        // The copy keeps the download flag AUV itself arrived with. Launched
        // with it, macOS runs the Bridge from a temporary read-only copy (App
        // Translocation), and Safari never accepts its requests: on a new Mac
        // every read was dropped until the flag was removed. The Bridge is
        // notarized and was checked with AUV when AUV was first opened.
        clearQuarantine(target)
        register(target)
        guard await launch(target) else { throw ClaudeSafariBridgeInstallError.launchFailed }
        return target
    }

    /// Copies elsewhere stay where they are, but Safari is told to forget
    /// their extension.
    private func forgetStrayCopies() { strayCopies.forEach(forget) }

    /// Safari does not list the extension: every record of it goes, and the
    /// installed copy is made known anew.
    @MainActor
    func listAgain() async {
        guard let copy = installed.first else { return }
        forgetStrayCopies()
        await registerAgain(copy)
    }

    /// Removes every installed copy, whatever its version: quits it, has macOS
    /// and Safari forget it, and moves it to the Trash. Safari then has no
    /// extension to load until the Bridge is installed again.
    @MainActor
    func uninstall() async throws {
        await quitRunning()
        do {
            for copy in installed {
                forget(copy)
                try discard(copy)
            }
        } catch {
            throw ClaudeSafariBridgeInstallError.removeFailed
        }
    }

    /// Removes every copy, then installs the one AUV carries afresh in
    /// ~/Applications, for when an update did not take.
    @MainActor
    func reinstall() async throws -> URL {
        guard fileManager.fileExists(atPath: bundledBridge.path) else {
            throw ClaudeSafariBridgeInstallError.notBundled
        }
        guard runsFromApplications else { throw ClaudeSafariBridgeInstallError.appNotInApplications }
        try await uninstall()
        return try await install()
    }
}

extension ClaudeSafariBridgeInstaller {
    /// The running app's installer, or nil when AUV carries no Bridge, as in a
    /// development build. Then nothing about the Bridge is shown or checked.
    static func live(bundle: Bundle = .main) -> Self? {
        let bundled = bundle.bundleURL.appendingPathComponent(bundledRelativePath, isDirectory: true)
        guard FileManager.default.fileExists(atPath: bundled.path),
              let hostID = bundle.object(forInfoDictionaryKey: "UMASafariHostBundleIdentifier") as? String,
              let build = bundle.object(forInfoDictionaryKey: "UMASafariHostExtensionBuild") as? String,
              let generation = bundle.object(forInfoDictionaryKey: "UMASafariHostRuntimeGenerationID") as? String
        else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser
        var installer = Self(
            bundledBridge: bundled,
            bundledVersion: bundle.object(forInfoDictionaryKey: "UMASafariHostExtensionVersion") as? String,
            expected: ClaudeSafariBridgeIdentity(build: build, generation: generation),
            appBundle: bundle.bundleURL,
            runsFromApplications: !bundle.bundlePath.contains("/AppTranslocation/"),
            installDirectory: home.appendingPathComponent("Applications", isDirectory: true),
            installedCopies: {
                NSWorkspace.shared.urlsForApplications(withBundleIdentifier: hostID)
            },
            register: { ClaudeSafariBridgeProcess.registerOnly($0) },
            quitRunning: { await ClaudeSafariBridgeProcess.quit(bundleIdentifier: hostID) },
            launch: { await ClaudeSafariBridgeProcess.launch($0) },
            openSafariExtensionSettings: { await ClaudeSafariBridgeProcess.openSafariExtensionSettings() },
            openClaudeInSafari: { await ClaudeSafariBridgeProcess.openClaudeInSafari() },
            extensionState: { await ClaudeSafariBridgeProcess.extensionState() },
            registerAgain: { ClaudeSafariBridgeProcess.registerOnly($0) },
            forget: { ClaudeSafariBridgeProcess.forget($0) }
        )
        installer.applicationFolders = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                                        home.appendingPathComponent("Applications", isDirectory: true)]
        return installer
    }
}

@MainActor
enum ClaudeSafariBridgeProcess {
    /// Asks every running copy to quit, whatever its name or folder, and
    /// force-quits any still running after the grace period. A copy left
    /// running holds its app open: the Finder then refuses to trash it, and a
    /// copy AUV has trashed keeps serving Safari's extension from the Trash.
    static func quit(bundleIdentifier: String) async {
        await stop(NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier))
    }

    /// Has the Bridge running before a request. A copy that runs from the
    /// Trash cannot answer AUV, so it makes way for the installed one.
    static func wake(bundleIdentifier: String) async -> Bool {
        guard AUVConsent.app.isGiven else { return false }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        var servesAUV = false
        for app in running {
            guard let copy = trashedCopy(of: app) else { servesAUV = true; continue }
            await stop([app])
            forget(copy)
        }
        if servesAUV { return true }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return false
        }
        // The list of running apps can miss one that does run. Opening that
        // again registers it anew, and macOS then ends its Safari extension in
        // the middle of a read, which Safari did not recover from (2026-12-22).
        if isRunning(url, executablePaths: runningExecutablePaths()) { return true }
        return await launch(url)
    }

    /// Whether any process runs this app's own program.
    nonisolated static func isRunning(_ app: URL, executablePaths: [String]) -> Bool {
        let folder = app.resolvingSymlinksInPath().path + "/Contents/MacOS/"
        return executablePaths.contains { $0.hasPrefix(folder) }
    }

    /// The program of every process of this user, from the kernel.
    nonisolated static func runningExecutablePaths() -> [String] {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(expected) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).compactMap(executablePath)
    }

    nonisolated static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    static func stop(_ running: [NSRunningApplication]) async {
        await stop(
            count: running.count,
            terminate: { running[$0].terminate() },
            forceTerminate: { running[$0].forceTerminate() },
            isTerminated: { running[$0].isTerminated }
        )
    }

    static func stop(
        count: Int,
        terminate: (Int) -> Void,
        forceTerminate: (Int) -> Void,
        isTerminated: (Int) -> Bool,
        grace: Duration = .seconds(5),
        settle: Duration = .seconds(2),
        poll: Duration = .milliseconds(200)
    ) async {
        guard count > 0 else { return }
        let all = Array(0..<count)
        func waitAll(for limit: Duration) async {
            let end = ContinuousClock.now.advanced(by: limit)
            while ContinuousClock.now < end, all.contains(where: { !isTerminated($0) }) {
                try? await Task.sleep(for: poll)
            }
        }
        all.forEach(terminate)
        await waitAll(for: grace)
        let stuck = all.filter { !isTerminated($0) }
        guard !stuck.isEmpty else { return }
        stuck.forEach(forceTerminate)
        await waitAll(for: settle)
    }

    /// Unregisters a copy's Safari extension and the app itself, so neither
    /// Safari nor Launch Services keeps pointing at it once it is in the Trash.
    nonisolated static func forget(_ app: URL) {
        for plugin in extensions(in: app) {
            run("/usr/bin/pluginkit", ["-r", plugin.path])
        }
        run(launchServicesTool, ["-u", app.path])
    }

    nonisolated private static func extensions(in app: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: app.appendingPathComponent("Contents/PlugIns", isDirectory: true), includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension == "appex" } ?? []
    }

    nonisolated private static let launchServicesTool =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    nonisolated private static func output(_ tool: String, _ arguments: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {}
    }

    /// The Bridge has no window; starting it once is what makes Safari list
    /// its extension.
    static func launch(_ url: URL) async -> Bool {
        await launch(
            open: {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                configuration.addsToRecentItems = false
                return try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            },
            trashedCopy: { trashedCopy(of: $0) },
            stop: { app, copy in
                await stop([app])
                forget(copy)
            }
        )
    }

    /// Right after an update macOS may start the copy just moved to the Trash,
    /// though it was asked for the new one: Launch Services still knows the old
    /// app under this path. Its release does not match AUV's, so every read is
    /// refused. That copy is stopped and forgotten, and the new one opened.
    static func launch<App>(
        open: () async -> App?,
        trashedCopy: (App) -> URL?,
        stop: (App, URL) async -> Void
    ) async -> Bool {
        for _ in 0..<3 {
            guard let app = await open() else { return false }
            guard let copy = trashedCopy(app) else { return true }
            await stop(app, copy)
        }
        return false
    }

    /// Where a running copy's app lies now, if that is in the Trash. Its
    /// `bundleURL` keeps saying where it was started from.
    static func trashedCopy(of app: NSRunningApplication) -> URL? {
        executablePath(of: app.processIdentifier).flatMap { trashedApp(executablePath: $0) }
    }

    nonisolated static func trashedApp(executablePath: String) -> URL? {
        guard executablePath.contains("/.Trash/") || executablePath.contains("/.Trashes/"),
              let end = executablePath.range(of: ".app/Contents/MacOS/")
        else { return nil }
        return URL(fileURLWithPath: executablePath[..<end.lowerBound] + ".app", isDirectory: true)
    }

    /// claude.ai's sign-in page, which goes on to the Usage page once the
    /// person has signed in; signed in already, it goes straight there.
    static let claudeSignInPage = URL(string: "https://claude.ai/login?returnTo=%2Fsettings%2Fusage")

    static func openClaudeInSafari() async {
        guard let page = claudeSignInPage,
              let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")
        else { return }
        _ = try? await NSWorkspace.shared.open([page], withApplicationAt: safari, configuration: .init())
    }

    /// What Safari says about the extension. Safari answers only the app that
    /// contains it ("no extension found" for any other, even with the extension
    /// ticked), so the helper asks for AUV.
    nonisolated static func extensionState() async -> ClaudeSafariExtensionState {
        await SafariBridgeSharedClient.current?.askAboutExtension()?.state ?? .unknown
    }

    /// Closed, Safari has no window to show its Settings in: it is opened first,
    /// and given until it is up.
    private static func startSafariIfClosed() async {
        let id = "com.apple.Safari"
        guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
              let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSApp?.yieldActivation(toApplicationWithBundleIdentifier: id)
        guard let app = try? await NSWorkspace.shared.openApplication(at: safari, configuration: .init()) else { return }
        for _ in 0..<50 where !app.isFinishedLaunching { try? await Task.sleep(for: .milliseconds(200)) }
        // Its extensions are loaded just after that.
        try? await Task.sleep(for: .seconds(1))
    }

    /// Opens Safari's Settings at the extension, through the helper, and brings
    /// Safari to the front. When they can't be opened, Safari alone is, and the
    /// caller tells the person the way there.
    static func openSafariExtensionSettings() async -> Bool {
        await startSafariIfClosed()
        let shown = await SafariBridgeSharedClient.current?.askAboutExtension(showingSettings: true)?.settingsShown ?? false
        guard let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")
        else { return shown }
        NSApp?.yieldActivation(toApplicationWithBundleIdentifier: "com.apple.Safari")
        _ = try? await NSWorkspace.shared.openApplication(at: safari, configuration: .init())
        return shown
    }

    /// Makes this copy the only one macOS and Safari know the extension from.
    /// Every record there is goes first, also those of this copy: an extension
    /// added by hand (`pluginkit -a`) stands beside the one macOS finds by
    /// itself, and with two of them Safari lists both and knows neither.
    nonisolated static func registerOnly(_ app: URL) {
        let before = records()
        for path in Set(before + extensions(in: app).map(\.path)) { run("/usr/bin/pluginkit", ["-r", path]) }
        run(launchServicesTool, ["-u", app.path])
        LSRegisterURL(app as CFURL, true)
        let after = records()
        Logger(subsystem: "com.silkrd.uma", category: "bridge-install")
            .notice("extension records before: \(before, privacy: .public) after: \(after, privacy: .public)")
    }

    /// Where the extension registry has the extension from. It may leave out
    /// one that macOS found by itself.
    nonisolated static func records() -> [String] {
        paths(inListing: output("/usr/bin/pluginkit", ["-m", "-A", "-D", "-v", "-i", ClaudeSafariBridgeInstaller.extensionIdentifier]))
    }

    nonisolated static func paths(inListing listing: String) -> [String] {
        listing.split(separator: "\n").compactMap { line in
            line.split(separator: "\t").last.map { $0.trimmingCharacters(in: .whitespaces) }
        }.filter { $0.hasPrefix("/") }
    }

    /// Unpacks the Bridge AUV carries, away from any Applications folder, and
    /// answers with the one app in it.
    nonisolated static func unpack(_ archive: URL, into folder: URL) async -> URL? {
        await Task.detached {
            run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path])
            return (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .first { $0.pathExtension == "app" }
        }.value
    }
}

/// What AUV tells the person after the Bridge is installed: the one step only
/// they can take, turning the extension on in Safari.
@MainActor
enum ClaudeSafariBridgeCopy {
    struct Text: Equatable {
        let title: String
        let body: String
        let open: String
        let later: String
    }

    static func installed(language: AppLanguage) -> Text {
        if language == .simplifiedChinese {
            return Text(
                title: "在 Safari 中启用 AUV 的伴侣",
                body: "Safari 助手已安装。最后一步需要您在 Safari 中完成：在“设置 → 扩展”中勾选“AUV”，并允许它访问 claude.ai。然后在 Safari 中登录 claude.ai，AUV 就能读取 Claude 的精确用量。",
                open: "打开 Safari 设置",
                later: "稍后"
            )
        }
        return Text(
            title: "Turn on AUV's companion in Safari",
            body: "The Safari Bridge is installed. One step is left, and only you can take it: in Safari's Settings → Extensions, turn on “AUV” and allow it on claude.ai. Then sign in to claude.ai in Safari, and AUV can read Claude's exact usage.",
            open: "Open Safari Settings",
            later: "Later"
        )
    }

    static func failed(_ error: ClaudeSafariBridgeInstallError, language: AppLanguage) -> (String, String) {
        let chinese = language == .simplifiedChinese
        switch error {
        case .appNotInApplications:
            return chinese
                ? ("请先把 AUV 移到“应用程序”", "从“下载”直接打开时，macOS 会把 AUV 放在临时位置。请把 AUV 拖进“应用程序”，重新打开后再安装 Safari 助手。")
                : ("Move AUV to Applications first", "Opened straight from Downloads, macOS runs AUV from a temporary place. Drag AUV into Applications, open it again, then install the Safari Bridge.")
        case .launchFailed:
            return chinese
                ? ("Safari 助手没有启动", "已复制到“应用程序”，但没能启动。请在“访达”中打开“AUV Safari Bridge”一次。")
                : ("The Safari Bridge didn't start", "It was copied to Applications but didn't start. Open “AUV Safari Bridge” once in the Finder.")
        case .oldCopyInUse:
            return chinese
                ? ("旧的 Safari 助手删不掉", "它可能还开着，或者放在需要电脑密码才能改的文件夹里。请先在 Safari 里按 ⌘Q 退出 Safari，再点“再试一次”。主窗口顶部有完整的手动步骤。")
                : ("The old Safari helper couldn't be removed", "It may still be open, or sit in a folder that needs your Mac's password. Quit Safari with ⌘Q, then choose Try Again. The top of the main window has every manual step.")
        case .removeFailed:
            return chinese
                ? ("无法卸载 Safari 助手", "AUV 没能把“AUV Safari Bridge”移到废纸篓。请退出 Safari 后再试。")
                : ("The Safari Bridge couldn't be removed", "AUV couldn't move “AUV Safari Bridge” to the Trash. Quit Safari and try again.")
        case .notBundled, .copyFailed:
            return chinese
                ? ("无法安装 Safari 助手", "AUV 没能把 Safari 助手复制到您的“应用程序”文件夹。请重新下载 AUV 后再试。")
                : ("The Safari Bridge couldn't be installed", "AUV couldn't copy the Safari Bridge into your Applications folder. Download AUV again and retry.")
        }
    }
}

/// The two alerts around installing the Bridge. Only the running app shows
/// them; tests give their own answers.
struct ClaudeSafariBridgeAlerts {
    /// Returns whether to open Safari's Extensions settings.
    var installed: @MainActor () -> Bool
    var failed: @MainActor (ClaudeSafariBridgeInstallError) -> Void
    /// Returns whether to go ahead and remove the Bridge.
    var confirmUninstall: @MainActor () -> Bool = { true }
}

extension ClaudeSafariBridgeAlerts {
    static func live(language: @escaping @MainActor () -> AppLanguage) -> Self {
        Self(
            installed: {
                let copy = ClaudeSafariBridgeCopy.installed(language: language())
                let alert = NSAlert()
                alert.alertStyle = .informational
                alert.messageText = copy.title
                alert.informativeText = copy.body
                alert.addButton(withTitle: copy.open)
                alert.addButton(withTitle: copy.later)
                NSApp.activate(ignoringOtherApps: true)
                return alert.runModal() == .alertFirstButtonReturn
            },
            failed: { error in
                let (title, body) = ClaudeSafariBridgeCopy.failed(error, language: language())
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = title
                alert.informativeText = body
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            },
            confirmUninstall: {
                let chinese = language() == .simplifiedChinese
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = chinese ? "卸载 Safari 助手？" : "Remove the Safari Bridge?"
                alert.informativeText = chinese
                    ? "“AUV Safari Bridge”会移到废纸篓，Safari 里的 AUV 扩展随之消失。卸载后 Claude 和 Gemini 都读不到网页用量，直到您重新安装。"
                    : "“AUV Safari Bridge” goes to the Trash and AUV's extension leaves Safari with it. Claude and Gemini can't read their web usage until you install it again."
                alert.addButton(withTitle: chinese ? "卸载" : "Remove")
                alert.addButton(withTitle: chinese ? "取消" : "Cancel")
                NSApp.activate(ignoringOtherApps: true)
                return alert.runModal() == .alertFirstButtonReturn
            }
        )
    }
}

/// The download flag macOS puts on files that came from the internet.
enum ClaudeSafariBridgeQuarantine {
    static let attribute = "com.apple.quarantine"

    static func isQuarantined(_ url: URL) -> Bool {
        getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// Removes the flag from the app and everything inside it.
    static func clear(_ url: URL) {
        removexattr(url.path, attribute, XATTR_NOFOLLOW)
        guard let items = FileManager.default.enumerator(atPath: url.path) else { return }
        for case let item as String in items {
            removexattr(url.appendingPathComponent(item).path, attribute, XATTR_NOFOLLOW)
        }
    }
}

/// The words for each step of setting up Claude's exact sync through Safari,
/// shared by Claude's page and Claude Settings.
enum ClaudeSafariSetupCopy {
    struct Step: Equatable {
        let title: String
        let message: String
        let button: String?
        let symbol: String
        let urgent: Bool
    }

    static func step(_ step: ClaudeSafariSetup.Step, language: AppLanguage) -> Step {
        let zh = language == .simplifiedChinese
        switch step {
        case .moveToApplications:
            return Step(
                title: zh ? "把 AUV 移到“应用程序”" : "Move AUV to Applications",
                message: zh ? "要读取 Claude 的精确用量，请把 AUV 拖进“应用程序”后重新打开。"
                    : "To read Claude's exact usage, drag AUV into Applications and open it again.",
                button: nil, symbol: "folder.badge.plus", urgent: true)
        case .installBridge:
            return Step(
                title: zh ? "1. 安装 Safari 助手" : "1. Install the Safari Bridge",
                message: zh ? "第 1 步，共 4 步：Claude 的精确用量通过 Safari 读取。安装 AUV 自带的 Safari 助手。"
                    : "Step 1 of 4: Claude's exact usage is read through Safari. Install the Safari Bridge that comes with AUV.",
                button: zh ? "安装 Safari 助手" : "Install Safari Bridge", symbol: "safari", urgent: false)
        case .updateBridge:
            return Step(
                title: zh ? "1. 更新 Safari 助手" : "1. Update the Safari Bridge",
                message: zh ? "Safari 助手需要更新，才能与这个版本的 AUV 配合。" : "The Safari Bridge needs an update to match this AUV.",
                button: zh ? "更新 Safari 助手" : "Update Safari Bridge", symbol: "arrow.down.circle", urgent: true)
        case .repairBridge:
            return Step(
                title: zh ? "1. 修复 Safari 助手" : "1. Repair the Safari Bridge",
                message: zh ? "Safari 助手需要修复，Safari 才能使用它。" : "The Safari Bridge needs a repair before Safari can use it.",
                button: zh ? "修复 Safari 助手" : "Repair Safari Bridge", symbol: "wrench.and.screwdriver", urgent: true)
        case .reopenSafari:
            return Step(
                title: zh ? "1. 让 Safari 找到助手" : "1. Let Safari find the Bridge",
                message: zh ? "Safari 助手已经装好，但 Safari 的扩展列表里还没有它。重新打开 Safari 就会出现。"
                    : "The Safari Bridge is installed, but Safari doesn't list its extension yet. It appears once Safari opens again.",
                button: zh ? "重新打开 Safari" : "Reopen Safari", symbol: "arrow.clockwise", urgent: true)
        case .enableExtension:
            return Step(
                title: zh ? "2. 在 Safari 中启用扩展" : "2. Turn on the extension in Safari",
                message: zh ? "第 2 步，共 4 步：在 Safari 的“设置 → 扩展”中，勾选“AUV”。"
                    : "Step 2 of 4: In Safari's Settings → Extensions, tick “AUV”.",
                button: zh ? "打开 Safari 设置" : "Open Safari Settings", symbol: "puzzlepiece.extension", urgent: false)
        case .allowSite:
            return Step(
                title: zh ? "3. 允许访问 claude.ai" : "3. Allow it on claude.ai",
                message: zh ? "第 3 步，共 4 步：在 Safari 的“设置 → 扩展”中选中该扩展，点“编辑网站…”，把 claude.ai 设为“允许”。"
                    : "Step 3 of 4: In Safari's Settings → Extensions, select the extension, choose Edit Websites…, and set claude.ai to Allow.",
                button: zh ? "打开 Safari 设置" : "Open Safari Settings", symbol: "lock.open", urgent: false)
        case .signIn:
            return Step(
                title: zh ? "3. 在 \(UsageBrowser.current.name) 登录 Claude" : "3. Sign in to Claude in \(UsageBrowser.current.name)",
                message: zh ? "\(UsageBrowser.current.name) 里的 claude.ai 没有登录，AUV 读不到 Claude 的精确用量。点下面的按钮，在 \(UsageBrowser.current.name) 打开的页面里登录；登录后不用再回来操作，AUV 会自动读取。"
                    : "claude.ai isn't signed in in \(UsageBrowser.current.name), so AUV can't read Claude's exact usage. Choose the button below and sign in on the page \(UsageBrowser.current.name) opens. There's nothing more to do here: AUV reads the figures by itself once you're signed in.",
                button: zh ? "在 \(UsageBrowser.current.name) 登录 Claude" : "Sign In to Claude in \(UsageBrowser.current.name)", symbol: "person.crop.circle", urgent: true)
        case .syncOnce:
            return Step(
                title: zh ? "4. 同步一次" : "4. Sync once",
                message: zh ? "最后一步：确认 Safari 已打开并登录 claude.ai，然后同步一次。之后会随“全部刷新”和自动刷新更新。"
                    : "Last step: with Safari open and signed in to claude.ai, sync once. After that it updates with Refresh All and automatic refresh.",
                button: zh ? "立即同步" : "Sync Now", symbol: "arrow.triangle.2.circlepath", urgent: false)
        case .done:
            return Step(
                title: zh ? "已完成" : "Done",
                message: zh ? "Claude 精确同步已设置好。" : "Claude's exact sync is set up.",
                button: nil, symbol: "checkmark.circle", urgent: false)
        }
    }
}
