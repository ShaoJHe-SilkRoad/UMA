import AppKit
import ClaudeBrowserBridgeProtocol
import ClaudeSafariHostIPC
import Foundation

/// The person's own browser that AUV reads the web agents' usage through. One
/// choice for all of them; the other browser is never read.
public enum UsageBrowser: String, CaseIterable, Sendable {
    case safari
    case chrome

    public static let preferenceKey = "AUVUsageBrowser.v1"

    /// Safari until the person chooses Chrome.
    public static var current: Self {
        UserDefaults.standard.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .safari
    }

    public var name: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Chrome"
        }
    }

    public var bundleIdentifier: String {
        switch self {
        case .safari: SafariWindowVisibility.bundleIdentifier
        case .chrome: ChromeBridgeContract.browserBundleIdentifier
        }
    }

    var family: ClaudeBrowserFamily {
        switch self {
        case .safari: .safari
        case .chrome: .chromium
        }
    }

    var isRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .contains { !$0.isTerminated }
    }

    /// Opens a page in this browser, in front, in a tab that is the person's
    /// own: AUV never closes it.
    @MainActor func open(_ page: URL) {
        let workspace = NSWorkspace.shared
        guard let application = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            workspace.open(page)
            return
        }
        workspace.open([page], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration())
    }
}

extension AppLanguage {
    /// AUV's helper in the chosen browser, as source lines name it.
    var browserHelperName: String {
        switch (UsageBrowser.current, self) {
        case (.safari, _): "Safari Bridge"
        case (.chrome, .english): "Chrome extension"
        case (.chrome, _): "Chrome 扩展"
        }
    }
}

/// How AUV reaches the helper in one browser. The requests and answers have the
/// same form for both; only the way there differs.
struct BrowserBridgeConnection: Sendable {
    enum Readiness: Equatable, Sendable {
        case ready
        case browserUnavailable
        /// The browser runs, but AUV's extension is not there to answer.
        case companionUnavailable
        /// The Safari Bridge app could not be started.
        case hostUnavailable
    }

    let browser: UsageBrowser
    let client: ClaudeSafariHostIPCClient
    let generation: String
    let ready: @Sendable () async -> Readiness
    let hasWindowOnCurrentDesktop: @Sendable () -> Bool?
    /// How many sites the helper reads at a time.
    var concurrentReads = 1

    /// How long a read waits for the extension to report in: Chrome may have
    /// just opened, or just loaded a new release of the extension.
    static let chromeConnectDeadline: Duration = .seconds(12)

    static func chrome(
        folder: ChromeBridgeFolder = .standard(),
        connectDeadline: Duration = chromeConnectDeadline,
        browserRuns: @escaping @Sendable () async -> Bool = { UsageBrowser.chrome.isRunning }
    ) -> Self {
        try? folder.prepare()
        return Self(
            browser: .chrome,
            client: ClaudeSafariHostIPCClient(endpoint: .init(rootDirectoryPath: folder.mailbox.path)),
            generation: ChromeBridgeContract.runtimeGenerationID,
            ready: {
                guard await browserRuns() else { return .browserUnavailable }
                // Never connected on this Mac: nothing to wait for.
                let deadline = ContinuousClock.now + (folder.lastSeenExtensionVersion == nil ? .zero : connectDeadline)
                while !folder.isConnected {
                    guard ContinuousClock.now < deadline, !Task.isCancelled else { return .companionUnavailable }
                    try? await Task.sleep(for: .milliseconds(250))
                }
                return .ready
            },
            // Chrome loads a background tab in any window, on this desktop or
            // not, so a read never needs a window of its own for that.
            hasWindowOnCurrentDesktop: { true },
            concurrentReads: ChromeBridgeContract.maximumConcurrentReads
        )
    }
}
