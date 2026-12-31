import ClaudeSafariHostIPC
import Foundation
import SafariServices

/// What only the app that contains a Safari extension may ask Safari. The same
/// calls from AUV end in "no extension found" even with the extension
/// installed and ticked (checked on macOS 27.2.1), so AUV asks through here.
enum SafariExtensionQuestions {
    /// A copy just installed takes Safari a moment to find.
    private static let attempts = 5
    private static let pause: Duration = .milliseconds(600)
    private static let answerLimit: Duration = .seconds(4)

    static func state(of identifier: String) async -> ClaudeSafariExtensionState {
        var last = ClaudeSafariExtensionState.unknown
        for attempt in 0..<attempts {
            if attempt > 0 { try? await Task.sleep(for: pause) }
            last = await first(within: answerLimit, orElse: .unknown) {
                do {
                    let state = try await SFSafariExtensionManager.stateOfSafariExtension(withIdentifier: identifier)
                    return state.isEnabled ? .on : .off
                } catch {
                    return isMissing(error) ? .notFound : .unknown
                }
            }
            if last != .notFound { return last }
        }
        return last
    }

    /// Opens Safari's Settings at the extension. Whether they came up.
    static func showSettings(of identifier: String) async -> Bool {
        for attempt in 0..<attempts {
            if attempt > 0 { try? await Task.sleep(for: pause) }
            let shown = await first(within: answerLimit, orElse: false) {
                do {
                    try await SFSafariApplication.showPreferencesForExtension(withIdentifier: identifier)
                    return true
                } catch {
                    return false
                }
            }
            if shown { return true }
        }
        return false
    }

    static func isMissing(_ error: any Error) -> Bool {
        let error = error as NSError
        return error.domain == SFErrorDomain && error.code == SFErrorCode.noExtensionFound.rawValue
    }

    /// Safari's answer, or the fallback when it gives none in time. A call left
    /// unanswered must not hold AUV's question open.
    private static func first<Value: Sendable>(
        within limit: Duration, orElse fallback: Value, _ ask: @escaping @Sendable () async -> Value
    ) async -> Value {
        let (answers, continuation) = AsyncStream<Value>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let asking = Task { continuation.yield(await ask()); continuation.finish() }
        let deadline = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            continuation.yield(fallback); continuation.finish()
        }
        defer { asking.cancel(); deadline.cancel() }
        for await answer in answers { return answer }
        return fallback
    }
}
