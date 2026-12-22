import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import Foundation

/// A LibTV read fails in the same ways a Gemini read does.
typealias LibTVBrowserReadError = GeminiBrowserReadError

/// What the LibTV connector needs from the Safari Bridge, as closures so
/// tests can stand in for Safari.
struct LibTVBrowserIntegration: Sendable {
    typealias Handler = @Sendable (LibTVBrowserInboundEvent) async -> Void

    let startListening: @Sendable (@escaping Handler) async -> Bool
    let stopListening: @Sendable () async -> Void
    let requestRead: @Sendable (_ requestID: String) async -> ClaudeBrowserAutomaticDispatchResult
    let closeOwnedTab: @Sendable (_ requestID: String) async -> Void

    static func unavailable() -> Self {
        Self(
            startListening: { _ in false },
            stopListening: {},
            requestRead: { _ in .companionUnavailable },
            closeOwnedTab: { _ in }
        )
    }

    /// Resolves the shared client when it is used, not when this is built, so
    /// the order the two integrations are made in does not matter.
    static func shared() -> Self {
        Self(
            startListening: { handler in
                guard let client = SafariBridgeSharedClient.current else { return false }
                return await client.startLibTV(handler)
            },
            stopListening: {
                await SafariBridgeSharedClient.current?.stopLibTV()
            },
            requestRead: { requestID in
                guard let client = SafariBridgeSharedClient.current else {
                    return .companionUnavailable
                }
                // A LibTV read never launches Safari by itself.
                return await client.submit(requestID: requestID, oneShot: false, provider: .libtv)
            },
            closeOwnedTab: { requestID in
                await SafariBridgeSharedClient.current?.close(requestID)
            }
        )
    }
}

/// One LibTV credits read through the Safari Bridge: ask for it, wait for the
/// sanitized observation and its terminal event, and give up after a bound,
/// closing the read's own tab.
actor LibTVBrowserReader {
    static let readDeadline: Duration = .seconds(60)

    private let integration: LibTVBrowserIntegration
    private let deadline: Duration
    private var listening = false
    private var pendingRequestID: String?
    private var pendingObservation: LibTVBrowserObservationEnvelope?
    private var pendingContinuation: CheckedContinuation<Result<LibTVBrowserObservation, LibTVBrowserReadError>, Never>?
    /// An answer that arrived while `read()` was still between asking and
    /// waiting; the actor lets events in at every suspension.
    private var earlyResult: Result<LibTVBrowserObservation, LibTVBrowserReadError>?

    init(integration: LibTVBrowserIntegration, deadline: Duration = readDeadline) {
        self.integration = integration
        self.deadline = deadline
    }

    /// One read, and what it showed about the Safari helper, for the notice
    /// in the main window that speaks for every agent read through Safari.
    func read() async throws -> LibTVBrowserObservation {
        do {
            let observation = try await readOnce()
            SafariHelperHealth.report(.libTV, .worked)
            return observation
        } catch let error as GeminiBrowserReadError {
            SafariHelperHealth.report(.libTV, error.helperOutcome)
            throw error
        }
    }

    private func readOnce() async throws -> LibTVBrowserObservation {
        guard pendingRequestID == nil, pendingContinuation == nil else {
            throw LibTVBrowserReadError.busy
        }
        earlyResult = nil
        if !listening {
            listening = await integration.startListening { [weak self] event in
                await self?.receive(event)
            }
            guard listening else { throw LibTVBrowserReadError.companionUnavailable }
        }
        let requestID = UUID().uuidString.lowercased()
        pendingRequestID = requestID
        pendingObservation = nil
        let dispatch = await integration.requestRead(requestID)
        guard dispatch == .dispatched else {
            clearPending()
            throw Self.error(for: dispatch)
        }
        let bound = deadline
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: bound)
            await self?.expire(requestID)
        }
        let result = await withCheckedContinuation { continuation in
            if let early = earlyResult {
                earlyResult = nil
                continuation.resume(returning: early)
            } else if pendingRequestID == requestID {
                pendingContinuation = continuation
            } else {
                continuation.resume(returning: .failure(.cancelled))
            }
        }
        timeout.cancel()
        return try result.get()
    }

    func stop() async {
        resolve(.failure(.cancelled))
        if listening {
            listening = false
            await integration.stopListening()
        }
    }

    private func receive(_ event: LibTVBrowserInboundEvent) {
        guard let requestID = pendingRequestID else { return }
        switch event {
        case let .observation(envelope):
            guard envelope.requestID.lowercased() == requestID,
                  (try? LibTVBrowserMessageDecoder.validate(envelope)) != nil
            else { return }
            pendingObservation = envelope
        case let .automation(event):
            guard event.requestID.lowercased() == requestID else { return }
            switch event.status {
            case .refreshCompleted:
                if let observation = pendingObservation?.observation {
                    resolve(.success(observation))
                } else {
                    resolve(.failure(.usageUnavailable))
                }
            case .permissionRequired: resolve(.failure(.permissionRequired))
            case .signInRequired: resolve(.failure(.signInRequired))
            case .browserUnavailable: resolve(.failure(.browserUnavailable))
            case .routeRejected, .usageUnavailable: resolve(.failure(.usageUnavailable))
            case .tabUnavailable, .ownedTabClosed, .ownedTabOwnershipLost:
                resolve(.failure(.tabUnavailable))
            default:
                return
            }
        case let .dispatchFailure(result):
            resolve(.failure(Self.error(for: result)))
        }
    }

    private func expire(_ requestID: String) async {
        guard pendingRequestID == requestID else { return }
        resolve(.failure(.timedOut))
        // The read's own tab, if it ever opened, is closed by the companion
        // only on a command naming this read.
        await integration.closeOwnedTab(requestID)
    }

    private func resolve(_ result: Result<LibTVBrowserObservation, LibTVBrowserReadError>) {
        guard pendingRequestID != nil || pendingContinuation != nil else { return }
        let continuation = pendingContinuation
        clearPending()
        if let continuation {
            continuation.resume(returning: result)
        } else {
            earlyResult = result
        }
    }

    private func clearPending() {
        pendingRequestID = nil
        pendingObservation = nil
        pendingContinuation = nil
    }

    private static func error(for dispatch: ClaudeBrowserAutomaticDispatchResult) -> LibTVBrowserReadError {
        switch dispatch {
        case .dispatched, .workDispatchFailed: .busy
        case .browserUnavailable, .unsupportedBrowser: .browserUnavailable
        case .companionUnavailable, .companionStarting: .companionUnavailable
        case .protocolMismatch: .protocolMismatch
        }
    }
}
