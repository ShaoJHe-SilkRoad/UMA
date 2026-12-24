import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import Darwin
import Foundation
import OSLog

/// The program Google Chrome starts for AUV's extension, and ends with it. It
/// passes AUV's requests to the extension and the usage figures back, over
/// Chrome's pipe on one side and a private folder on the other. It has no
/// window, makes no network connection and reads nothing of Chrome's.
///
/// Its state is touched on `queue` only.
public final class ChromeBridgeProgram: @unchecked Sendable {
    private let log = Logger(subsystem: "com.silkrd.uma", category: "chrome-bridge")
    private let queue = DispatchQueue(label: "com.silkrd.uma.chromebridge")
    private let folder: ChromeBridgeFolder
    private let endpoint: ClaudeSafariHostIPCEndpoint
    private let startedFrom = ChromeBridgeProgram.identity()
    private var session: ChromeBridgeSession!
    private var server: ClaudeSafariHostIPCRequestServer?
    private var updateCheck: DispatchSourceTimer?

    public init(source: ChromeBridgeContract.Source, folder: ChromeBridgeFolder = .standard()) {
        self.folder = folder
        endpoint = ClaudeSafariHostIPCEndpoint(rootDirectoryPath: folder.mailbox.path)
        let responder = ClaudeSafariHostIPCResponder(endpoint: endpoint)
        session = ChromeBridgeSession(source: source, output: .init(
            toExtension: { payload in
                guard let frame = try? ClaudeBrowserNativeMessagingFrame.encode(payload) else { return }
                try? FileHandle.standardOutput.write(contentsOf: frame)
            },
            toAUV: { [log] response in
                do { try responder.send(response) } catch { log.error("an answer could not be left for AUV") }
            },
            extensionAccepted: { [unowned self] in takeRequests() },
            extensionSeen: { folder.noteExtension(version: $0) },
            trace: { [log] in log.notice("read: \($0, privacy: .public)") },
            after: { [queue] seconds, run in
                let item = DispatchWorkItem(block: run)
                queue.asyncAfter(deadline: .now() + seconds, execute: item)
                return { item.cancel() }
            },
            installedExtensionVersion: { folder.installedExtensionVersion }
        ))
    }

    public func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
        timer.setEventHandler { [unowned self] in
            tellUse()
            leaveIfReplaced()
        }
        timer.resume()
        updateCheck = timer
        Thread.detachNewThread { [self] in listenToChrome() }
        dispatchMain()
    }

    private func listenToChrome() {
        var stream = ChromeMessageStream()
        while true {
            let data = FileHandle.standardInput.availableData
            guard !data.isEmpty, let messages = stream.append(data) else { break }
            for message in messages { queue.async { self.session.receive(fromExtension: message) } }
        }
        queue.async {
            self.session.extensionLeft()
            exit(0)
        }
    }

    /// Another Chrome profile's bridge may be the one AUV talks to; this one
    /// then waits here until that one is gone.
    private func takeRequests() {
        Thread.detachNewThread { [self] in
            do {
                try folder.holdConnection()
                let next = ClaudeSafariHostIPCRequestServer(endpoint: endpoint) { request in
                    self.queue.async { self.session.receive(request) }
                }
                try next.start()
                queue.async {
                    self.server = next
                    self.tellUse()
                }
                log.notice("connected")
            } catch {
                log.error("AUV's folder is not usable")
                // Staying would hold the lock, and AUV would take this for a
                // working connection.
                exit(EX_IOERR)
            }
        }
    }

    /// Another profile's extension, waiting its turn, is not in use.
    private func tellUse() { session.note(inUse: server != nil && folder.isInUse) }

    /// Once AUV has been updated or moved, another program is in this one's
    /// place, or none: this one leaves, and the extension starts the new one.
    private func leaveIfReplaced() {
        guard session.isIdle, Self.identity() != startedFrom else { return }
        log.notice("AUV was updated; making way for its new bridge")
        exit(0)
    }

    private static func identity() -> [UInt64]? {
        var size = UInt32(MAXPATHLEN)
        var path = [CChar](repeating: 0, count: Int(size))
        var metadata = stat()
        guard _NSGetExecutablePath(&path, &size) == 0, stat(path, &metadata) == 0 else { return nil }
        return [UInt64(metadata.st_dev), metadata.st_ino, UInt64(metadata.st_mtimespec.tv_sec)]
    }
}
