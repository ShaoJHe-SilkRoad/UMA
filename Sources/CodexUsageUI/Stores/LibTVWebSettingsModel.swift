import AppKit
import ClaudeBrowserBridgeProtocol
import Foundation

/// LibTV is turned on and off by its monitoring switch: turning it on is the
/// person's consent to AUV reading LiblibAI's credit-details page through the
/// Safari Bridge, and turning it off stops every read and drops the last
/// value and the spending by project.
@MainActor
public final class LibTVWebSettingsModel: ObservableObject {
    @Published public private(set) var state: GeminiSettingsState = .off

    /// The one model of this process, set by the runtime that makes it, so
    /// Settings can reach it without being handed it through every view.
    public private(set) static var current: LibTVWebSettingsModel?

    private let connector: LibTVUsageConnector
    private let agentSettings: AgentSettingsCoordinator
    private let refreshAdmissions: @MainActor () async -> Void
    private var observation: Task<Void, Never>?

    static let usagePageURL = LibTVBrowserContract.officialUsageURL

    init(
        connector: LibTVUsageConnector,
        agentSettings: AgentSettingsCoordinator,
        refreshAdmissions: @escaping @MainActor () async -> Void
    ) {
        self.connector = connector
        self.agentSettings = agentSettings
        self.refreshAdmissions = refreshAdmissions
        observe()
        Self.current = self
    }

    deinit { observation?.cancel() }

    var isEnabled: Bool {
        agentSettings.isMonitoringEnabled(for: AgentPreferenceRecord.libTVProviderID)
    }

    /// Turns LibTV on and reads once now.
    public func enable() {
        agentSettings.setMonitoringEnabled(true, for: AgentPreferenceRecord.libTVProviderID)
        syncNow()
    }

    /// Refresh All's read. Refresh All scans every agent itself, so no
    /// second scan follows here, as one does after `syncNow`.
    public func readForRefreshAll() {
        guard isEnabled else { return }
        state = .reading
        Task { @MainActor in await connector.perform(.connect) }
    }

    public func syncNow() {
        guard isEnabled else { return }
        state = .reading
        Task { @MainActor in
            await connector.perform(.connect)
            await refreshAdmissions()
        }
    }

    public func disable() {
        agentSettings.setMonitoringEnabled(false, for: AgentPreferenceRecord.libTVProviderID)
        state = .off
        LibTVSpendingStore.shared.clear()
        Task { @MainActor in
            await connector.perform(.disconnect)
            await refreshAdmissions()
        }
    }

    /// Opens the credit-details page in Safari for the person to sign in or allow the
    /// site. AUV does nothing in Safari beyond asking it to open this page.
    public func openUsagePageInSafari() {
        let workspace = NSWorkspace.shared
        guard let safari = workspace.urlForApplication(
            withBundleIdentifier: SafariWindowVisibility.bundleIdentifier
        ) else {
            workspace.open(Self.usagePageURL)
            return
        }
        workspace.open(
            [Self.usagePageURL],
            withApplicationAt: safari,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    private func observe() {
        let connector = connector
        observation = Task { @MainActor [weak self] in
            for await snapshot in await connector.snapshots() {
                guard let self else { return }
                let error = await connector.lastReadError()
                self.state = Self.state(for: snapshot, lastError: error, enabled: self.isEnabled)
            }
        }
    }

    nonisolated static func state(
        for snapshot: AgentUsageSnapshot,
        lastError: LibTVBrowserReadError?,
        enabled: Bool
    ) -> GeminiSettingsState {
        guard enabled else { return .off }
        let observedAt = snapshot.lastSuccessfulAt ?? snapshot.capturedAt
        switch snapshot.state {
        case .inactive: return .off
        case .waitingForFirstResponse: return .reading
        case .authenticationRequired:
            return lastError == .signInRequired ? .needsSignIn : .needsSiteAccess
        case .unsupported: return .versionMismatch
        case .ready, .stale:
            switch snapshot.freshness {
            case .fresh: return .fresh(observedAt)
            case .cached: return .cached(observedAt)
            case .stale: return .stale(observedAt)
            case .unavailable: return .failed
            }
        case .failed:
            switch lastError {
            case .companionUnavailable, .browserUnavailable: return .bridgeUnavailable
            case .usageUnavailable: return .pageUnreadable
            default: return .failed
            }
        }
    }
}
