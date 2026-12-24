import ClaudeBrowserBridgeProtocol
import Foundation

enum ChromeCompanionInstallError: Error, Equatable {
    /// This copy of AUV carries no Chrome extension.
    case notBundled
    /// Opened straight from Downloads, AUV runs from a temporary place that
    /// Chrome could not find again.
    case appNotInApplications
    case copyFailed
}

/// Puts in place what Chrome needs to talk to AUV: the extension, in a folder
/// that stays where it is, and one small file that tells Chrome where AUV's
/// bridge program is. Loading the extension is the person's own step.
struct ChromeCompanionInstaller: Sendable {
    static let bundledExtensionPath = "Contents/Resources/ChromeCompanion/\(ChromeBridgeContract.extensionFolderName)"
    static let bridgeProgramPath = "Contents/Helpers/\(ChromeBridgeContract.executableName)"

    let bundledExtension: URL
    let bridgeProgram: URL
    let folder: ChromeBridgeFolder
    /// Where Chrome looks for the programs its extensions may start.
    let manifestDirectory: URL
    let runsFromApplications: Bool

    var manifestFile: URL {
        manifestDirectory.appendingPathComponent("\(ChromeBridgeContract.nativeHostName).json")
    }

    var manifest: Data {
        get throws {
            try JSONSerialization.data(withJSONObject: [
                "name": ChromeBridgeContract.nativeHostName,
                "description": "AUV reads the usage shown on your agents' usage pages",
                "path": bridgeProgram.path,
                "type": "stdio",
                "allowed_origins": [ChromeBridgeContract.extensionOrigin],
            ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        }
    }

    /// Both are in place, and are the ones this AUV carries.
    var isInstalled: Bool {
        guard let wanted = try? manifest, (try? Data(contentsOf: manifestFile)) == wanted else { return false }
        return extensionIsCurrent
    }

    /// Every file AUV carries is there, unchanged. Others beside them do not
    /// count: the Finder leaves a .DS_Store once the person has opened the
    /// folder, which step 2 asks them to.
    private var extensionIsCurrent: Bool {
        let files = FileManager.default
        guard let names = files.enumerator(atPath: bundledExtension.path)?.allObjects as? [String], !names.isEmpty
        else { return false }
        return names.allSatisfy { name in
            let carried = bundledExtension.appendingPathComponent(name).path
            var isFolder: ObjCBool = false
            guard files.fileExists(atPath: carried, isDirectory: &isFolder) else { return false }
            return isFolder.boolValue
                || files.contentsEqual(atPath: carried, andPath: folder.extensionFolder.appendingPathComponent(name).path)
        }
    }

    func install() throws {
        let files = FileManager.default
        guard files.fileExists(atPath: bundledExtension.appendingPathComponent("manifest.json").path),
              files.isExecutableFile(atPath: bridgeProgram.path)
        else { throw ChromeCompanionInstallError.notBundled }
        guard runsFromApplications else { throw ChromeCompanionInstallError.appNotInApplications }
        do {
            try folder.prepare()
            if !extensionIsCurrent {
                // Chrome keeps loading from this folder, so the new one takes
                // its place in one step.
                let fresh = folder.root.appendingPathComponent("extension-\(UUID().uuidString)", isDirectory: true)
                defer { try? files.removeItem(at: fresh) }
                try files.copyItem(at: bundledExtension, to: fresh)
                ClaudeSafariBridgeQuarantine.clear(fresh)
                if files.fileExists(atPath: folder.extensionFolder.path) {
                    _ = try files.replaceItemAt(folder.extensionFolder, withItemAt: fresh)
                } else {
                    try files.moveItem(at: fresh, to: folder.extensionFolder)
                }
            }
            try files.createDirectory(at: manifestDirectory, withIntermediateDirectories: true)
            let wanted = try manifest
            if (try? Data(contentsOf: manifestFile)) != wanted {
                try wanted.write(to: manifestFile, options: .atomic)
            }
        } catch {
            throw ChromeCompanionInstallError.copyFailed
        }
    }

    /// Chrome can no longer start AUV's bridge. The extension's folder stays,
    /// because Chrome reports an error for a loaded extension without one.
    func disconnect() {
        try? FileManager.default.removeItem(at: manifestFile)
    }

    /// The running app's installer, or nil when AUV carries no Chrome extension.
    static func live(bundle: Bundle = .main) -> Self? {
        let app = bundle.bundleURL
        let extensionFolder = app.appendingPathComponent(bundledExtensionPath, isDirectory: true)
        guard FileManager.default.fileExists(atPath: extensionFolder.path) else { return nil }
        return Self(
            bundledExtension: extensionFolder,
            bridgeProgram: app.appendingPathComponent(bridgeProgramPath),
            folder: .standard(),
            manifestDirectory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                "Library/Application Support/Google/Chrome/NativeMessagingHosts", isDirectory: true
            ),
            runsFromApplications: !bundle.bundlePath.contains("/AppTranslocation/")
        )
    }
}
