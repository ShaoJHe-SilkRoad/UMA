import Darwin
import Foundation

/// What AUV, the small program Chrome starts (AUVChromeBridge) and the Chrome
/// extension (BrowserExtension/Chrome) agree on. The three ship together inside
/// AUV; tests compare these values with the extension's own files.
public enum ChromeBridgeContract {
    public static let browserBundleIdentifier = "com.google.Chrome"
    /// Fixed by the public key in the extension's manifest.
    public static let extensionIdentifier = "cgjmcfncmcdflkonmiccjkbicckmllgp"
    public static let extensionOrigin = origin(extensionIdentifier)
    /// The copy in the Chrome Web Store has an ID of its own, which the store
    /// gives it.
    public static let storeExtensionIdentifier: String? = "llhcfcljhkdgdemmagjnehpkmlfjlhmm"
    /// Whether anyone can install it there; public since 2026-12-30. Loading
    /// AUV's own folder by hand stays offered beside it.
    public static let storeListingIsOpen = true
    /// The copies of the extension Chrome lets talk to AUV.
    public static var extensionOrigins: [String] {
        [extensionOrigin] + (storeExtensionIdentifier.map { [origin($0)] } ?? [])
    }
    private static func origin(_ identifier: String) -> String { "chrome-extension://\(identifier)/" }

    /// Where a copy of the extension came from, which decides who updates it.
    public enum Source: Sendable {
        /// AUV's own folder: AUV puts its release there, so only that one will do.
        case folder
        /// The Chrome Web Store: Chrome updates it by itself, so it may be ahead
        /// of AUV. `runtimeGenerationID` says whether the two still fit.
        case store
    }
    public static func source(ofOrigin origin: String?, store: String? = storeExtensionIdentifier) -> Source? {
        guard let origin else { return nil }
        if origin == extensionOrigin { return .folder }
        return store.map(Self.origin) == origin ? .store : nil
    }
    public static func accepts(version: String, from source: Source) -> Bool {
        switch source {
        case .folder: version == companionVersion
        case .store: version.compare(oldestStoreVersion, options: .numeric) != .orderedAscending
        }
    }
    public static func storePage(_ identifier: String) -> URL? {
        URL(string: "https://chromewebstore.google.com/detail/\(identifier)")
    }
    public static let nativeHostName = "com.silkrd.auv.chrome_bridge"
    public static let executableName = "AUVChromeBridge"
    public static let hostApplicationIdentifier = "com.silkrd.uma.AUVChromeBridge"
    /// The release of the extension this AUV carries. Raise it, and the same
    /// number in the manifest and the loader, with every change to the
    /// extension or to a shared script it uses: Chrome then reloads it.
    public static let companionVersion = "1.4.5"
    /// The oldest store copy that still works with this AUV. The store takes a
    /// new release only after a review, so its copy may lag behind; raise this
    /// only when an older copy could no longer be read.
    public static let oldestStoreVersion = "1.3.0"
    /// How many pages the extension reads at a time, each of another site.
    public static let maximumConcurrentReads = 3
    public static let hostBuild = "1"
    public static let runtimeGenerationID = "81626f7b-51a5-4f92-8282-1bfec8e40f62"
    public static let extensionFolderName = "AUV Browser Companion"
}

/// The folder AUV and its Chrome bridge share, in the person's own Application
/// Support and readable by them alone.
public struct ChromeBridgeFolder: Equatable, Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    public static func standard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Self {
        Self(root: home.appendingPathComponent("Library/Application Support/AUV Chrome Bridge", isDirectory: true))
    }

    /// Where the person loads the extension from. AUV keeps it up to date.
    public var extensionFolder: URL {
        root.appendingPathComponent(ChromeBridgeContract.extensionFolderName, isDirectory: true)
    }
    /// Requests and answers, in the form the Safari Bridge uses.
    public var mailbox: URL { root.appendingPathComponent("Mailbox", isDirectory: true) }
    var lockFile: URL { root.appendingPathComponent("connected.lock") }
    var useFile: URL { root.appendingPathComponent("in-use.lock") }
    var seenFile: URL { root.appendingPathComponent("extension.json") }

    /// The release of the extension in `extensionFolder`.
    public var installedExtensionVersion: String? {
        Self.extensionVersion(in: extensionFolder)
    }
    public static func extensionVersion(in folder: URL) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return manifest["version"] as? String
    }

    // MARK: Who is connected

    private struct Seen: Codable { let companionVersion: String }

    /// The release of the extension that last reported in from Chrome.
    public var lastSeenExtensionVersion: String? {
        guard let data = try? Data(contentsOf: seenFile) else { return nil }
        return (try? JSONDecoder().decode(Seen.self, from: data))?.companionVersion
    }
    public func noteExtension(version: String) {
        try? prepare()
        try? JSONEncoder().encode(Seen(companionVersion: version)).write(to: seenFile, options: .atomic)
    }

    /// Whether the bridge is there for AUV: Chrome runs, the extension is
    /// loaded and of this release, and its bridge takes requests. The bridge
    /// holds a lock for as long as that is so, and macOS lets go of it when the
    /// bridge ends, however it ends.
    public var isConnected: Bool { Self.isHeld(lockFile) }

    /// AUV runs and reads through Chrome, which the extension's icon shows.
    public var isInUse: Bool { Self.isHeld(useFile) }

    private static func isHeld(_ file: URL) -> Bool {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_SH | LOCK_NB) != 0 else { return false }
        return errno == EWOULDBLOCK
    }

    /// Waits until no other bridge holds the lock (Chrome starts one for every
    /// profile with the extension; one at a time answers AUV) and takes it for
    /// the rest of this process's life. Call it off the main thread.
    public func holdConnection() throws {
        try prepare()
        let descriptor = open(lockFile.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else {
                close(descriptor)
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    /// AUV's own mark that it reads through Chrome, for as long as this object
    /// is kept; macOS takes it back when AUV ends, however it ends.
    public final class Use: Sendable {
        private let descriptor: Int32
        fileprivate init(_ descriptor: Int32) { self.descriptor = descriptor }
        deinit { close(descriptor) }
    }

    /// Nil when the file cannot be had just now; ask again later.
    public func markInUse() -> Use? {
        try? prepare()
        let descriptor = open(useFile.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        return Use(descriptor)
    }

    public func prepare() throws {
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
    }
}
