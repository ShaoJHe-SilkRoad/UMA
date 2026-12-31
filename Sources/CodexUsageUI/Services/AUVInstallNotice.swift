import AppKit
import Foundation

/// Where this AUV runs from. Installing is dragging AUV into Applications, as
/// with any app: AUV itself says nothing about it, in no alert of its own.
public enum AUVInstallPlace {
    public enum Location: Equatable, Sendable {
        case applications
        case diskImageOrTemporary
        case elsewhere
    }

    public static func location(
        bundlePath: String,
        homeDirectory: String = NSHomeDirectory(),
        isOnReadOnlyVolume: Bool
    ) -> Location {
        if bundlePath.contains("/AppTranslocation/") || isOnReadOnlyVolume {
            return .diskImageOrTemporary
        }
        if bundlePath.hasPrefix("/Applications/")
            || bundlePath.hasPrefix(homeDirectory + "/Applications/") {
            return .applications
        }
        return .elsewhere
    }

    /// This AUV is the one on its installer disk, or a copy macOS runs from a
    /// temporary place.
    public static let runsFromInstaller: Bool = {
        let url = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let isReadOnly = (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        return location(bundlePath: url.path, isOnReadOnlyVolume: isReadOnly) == .diskImageOrTemporary
    }()
}

/// The first-launch sound. English: the first seven tones of 门楼. Chinese: a
/// drumbeat, the seven tones, then the greeting the owner recorded. Built by
/// script/render_auv_welcome_sounds.py. It plays as the setup guide ends;
/// choosing a look plays one note of that look.
///
/// The Wabi-Sabi and Brutalist looks each have their own sound, the same in
/// every language: 门楼's seven tones in the Japanese 都节 scale on a koto, and
/// the first six notes of the Soviet anthem on low brass, at a brisk march.
@MainActor
public enum AUVWelcomeSound {
    public enum Style: String, CaseIterable, Sendable {
        case standard
        case wabiSabi
        case brutalist
    }

    private static var current: NSSound?

    static func data(_ language: AppLanguage, style: Style) -> Data {
        switch style {
        case .standard:
            return language == .simplifiedChinese ? AUVWelcomeSoundData.zh : AUVWelcomeSoundData.en
        case .wabiSabi: return AUVWelcomeSoundData.wabiSabi
        case .brutalist: return AUVWelcomeSoundData.brutalist
        }
    }

    /// Plays the welcome sound; without a style, the one for the current
    /// appearance pack (Wabi-sabi: 和楽 tones, Brutalist: its fanfare).
    public static func play(_ language: AppLanguage, style: Style? = nil) {
        let style = style ?? Style(rawValue: AUVLook.current.rawValue) ?? .standard
        start(data(language, style: style), style)
    }

    /// One note of a look, as it is chosen.
    public static func playNote(_ style: Style) { start(note(style), style) }

    static func note(_ style: Style) -> Data {
        switch style {
        case .standard: AUVLookNoteData.standard
        case .wabiSabi: AUVLookNoteData.wabiSabi
        case .brutalist: AUVLookNoteData.brutalist
        }
    }

    /// The brass is far denser than the strings at the same peak.
    static func volume(_ style: Style) -> Float { style == .brutalist ? 0.6 : 1 }

    /// What is still playing is cut off.
    private static func start(_ data: Data, _ style: Style) {
        current?.stop()
        current = NSSound(data: data)   // kept alive while it plays
        current?.volume = volume(style)
        current?.play()
    }
}

/// Five quick clicks on the AUV menu-bar button play the welcome sound once.
/// Each click must come within `window` seconds of the one before; the count
/// starts over after a play.
public struct AUVWelcomeTapCounter: Equatable, Sendable {
    public static let requiredTaps = 5
    public static let window: TimeInterval = 2

    private var count = 0
    private var lastTap: TimeInterval?

    public init() {}

    /// Records a click at `time` (seconds, any steady clock); true on the fifth.
    public mutating func record(at time: TimeInterval) -> Bool {
        if let lastTap, time - lastTap > Self.window { count = 0 }
        lastTap = time
        count += 1
        guard count >= Self.requiredTaps else { return false }
        count = 0
        lastTap = nil
        return true
    }
}

@MainActor
enum AUVInstallerDisk {
    /// Quietly, and every one that was opened; a disk still in use just stays.
    static func eject() {
        guard AUVInstallPlace.location(bundlePath: Bundle.main.bundleURL.resolvingSymlinksInPath().path, isOnReadOnlyVolume: false) == .applications else { return }
        for disk in allMounted() {
            FileManager.default.unmountVolume(at: disk, options: [.allPartitionsAndEjectDisk, .withoutUI]) { _ in }
        }
    }

    /// AUV's own installer disk: a mounted volume named "Agent Usage Viewer …"
    /// (before 1.0.3, "AUV …") that holds the app next to a link to
    /// /Applications. The app was UMA.app before 1.0.3 and is AUV.app since.
    /// With several open, the one that holds `build` comes first.
    static func mounted(holding build: Int? = nil) -> URL? {
        let disks = allMounted()
        return disks.first { build != nil && AUVDiskCopy.build(of: $0.appendingPathComponent("AUV.app")) == build } ?? disks.first
    }

    private static func allMounted() -> [URL] {
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes]
        ) ?? []
        return volumes.filter { volume in
            let name = volume.lastPathComponent
            guard name.hasPrefix("Agent Usage Viewer") || name.hasPrefix("AUV ") else { return false }
            let link = volume.appendingPathComponent("Applications").path
            let holdsApp = ["AUV.app", "UMA.app"].contains {
                FileManager.default.fileExists(atPath: volume.appendingPathComponent($0).path)
            }
            return holdsApp
                && (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == "/Applications"
        }
    }
}

/// AUV opened from its installer disk.
/// It is not the installed one and shows nothing of itself, neither a window
/// nor a Dock icon: left running, macOS would bring it up in place of the AUV
/// in Applications. It opens that one, now or as soon as the person has dragged
/// it there, and is gone. Until then the disk's window says what to do.
@MainActor
public final class AUVDiskCopy: NSObject, NSApplicationDelegate {
    private let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) } ?? 0
    private var isLeaving = false
    private static let waits: TimeInterval = 600

    /// Out of an archive, with no installer disk about, AUV just runs.
    public static var takesOver: Bool { AUVInstallPlace.runsFromInstaller && AUVInstallerDisk.mounted() != nil }

    /// Runs in place of the app, and never returns.
    public static func run(_ application: NSApplication) {
        let copy = AUVDiskCopy()
        application.delegate = copy
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(copy) { application.run() }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // The disk can always be ejected: this copy never holds it back.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(diskLeaves), name: NSWorkspace.willUnmountNotification, object: nil)
        Task {
            if await opensInstalled() { return }
            guard let disk = AUVInstallerDisk.mounted(holding: build) else { return NSApp.terminate(nil) }
            NSWorkspace.shared.open(disk)
            let until = Date(timeIntervalSinceNow: Self.waits)
            while Date() < until {
                try? await Task.sleep(for: .milliseconds(500))
                if await opensInstalled() { return }
            }
            NSApp.terminate(nil)
        }
    }

    /// The person opened AUV in Applications, and macOS came here instead.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task {
            if await !opensInstalled(), let disk = AUVInstallerDisk.mounted(holding: build) { NSWorkspace.shared.open(disk) }
        }
        return false
    }

    private func opensInstalled() async -> Bool {
        guard !isLeaving else { return true }
        let build = build
        guard let app = await Task.detached(operation: { Self.installed(atLeast: build) }).value, !isLeaving else { return isLeaving }
        isLeaving = true
        AUVUpdateWork.reopen(app)
        NSApp.terminate(nil)
        return true
    }

    /// The whole AUV in Applications, this build or a newer one. While the
    /// Finder is still copying it its signature does not hold yet.
    nonisolated static func installed(
        atLeast build: Int,
        in folders: [URL] = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask]),
        isGenuine: (URL) -> Bool = AUVUpdateWork.isGenuine
    ) -> URL? {
        folders.map { $0.appendingPathComponent("AUV.app", isDirectory: true) }.first { app in
            (Self.build(of: app) ?? -1) >= build && isGenuine(app)
        }
    }

    nonisolated static func build(of app: URL) -> Int? {
        (NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String).flatMap { Int($0) }
    }

    @objc private func diskLeaves(_ notification: Notification) {
        guard let volume = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
              Bundle.main.bundlePath.hasPrefix(volume.path + "/") else { return }
        exit(0)
    }
}

/// AUV was installed as UMA.app before 1.0.3. Two copies with one bundle
/// identifier confuse Launch Services (the Dock, Spotlight and Open With can
/// pick the old one), so when AUV.app runs from an Applications folder, an old
/// UMA.app of the same identity in either Applications folder goes to the
/// Trash, where it can still be restored.
public enum AUVLegacyAppCleanup {
    public static let legacyName = "UMA.app"

    /// The old copies to retire for an app running at `bundleURL`; empty unless
    /// it runs from one of `applicationFolders` under a name other than UMA.app.
    public static func legacyCopies(
        bundleURL: URL,
        bundleIdentifier: String?,
        applicationFolders: [URL],
        identifierOf: (URL) -> String?
    ) -> [URL] {
        guard let bundleIdentifier, bundleURL.lastPathComponent != legacyName else { return [] }
        let folder = bundleURL.deletingLastPathComponent().standardizedFileURL
        guard applicationFolders.contains(where: { $0.standardizedFileURL == folder }) else { return [] }
        return applicationFolders
            .map { $0.appendingPathComponent(legacyName, isDirectory: true) }
            .filter { identifierOf($0) == bundleIdentifier }
    }

    @MainActor
    public static func run(bundle: Bundle = .main, fileManager: FileManager = .default) {
        let home = fileManager.homeDirectoryForCurrentUser
        let folders = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                       home.appendingPathComponent("Applications", isDirectory: true)]
        let copies = legacyCopies(
            bundleURL: bundle.bundleURL.resolvingSymlinksInPath(),
            bundleIdentifier: bundle.bundleIdentifier,
            applicationFolders: folders,
            identifierOf: { Bundle(url: $0)?.bundleIdentifier }
        )
        for copy in copies {
            let running = NSRunningApplication.runningApplications(
                withBundleIdentifier: bundle.bundleIdentifier ?? ""
            ).contains { $0.bundleURL?.standardizedFileURL == copy.standardizedFileURL }
            guard !running else { continue }
            try? fileManager.trashItem(at: copy, resultingItemURL: nil)
        }
    }
}
