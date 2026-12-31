import Foundation
import os

/// The one gate in front of everything AUV does for the person: reading,
/// putting its browser helpers in place, starting them, disks and sync.
/// It is shut from launch until the privacy notice is agreed to, so nothing an
/// earlier copy was allowed to do goes on by itself in a new one.
public final class AUVConsent: Sendable {
    /// The running app's. Open unless the app shuts it at launch.
    public static let app = AUVConsent()

    private struct State {
        var isHeld = false
        var waiting: [@MainActor @Sendable () -> Void] = []
        var streams: [AsyncStream<Void>.Continuation] = []
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    public var isGiven: Bool { state.withLock { !$0.isHeld } }

    /// Not agreed yet, or no longer.
    public func hold() { state.withLock { $0.isHeld = true } }

    /// The person agreed: what waited for it runs now, in its order.
    @MainActor
    public func give() {
        let (waiting, streams) = state.withLock { state in
            defer { state = State() }
            return (state.waiting, state.streams)
        }
        waiting.forEach { $0() }
        streams.forEach { $0.finish() }
    }

    /// Runs `body` at once, or as soon as the person has agreed.
    @MainActor
    public func whenGiven(_ body: @escaping @MainActor @Sendable () -> Void) {
        let waits = state.withLock { state in
            if state.isHeld { state.waiting.append(body) }
            return state.isHeld
        }
        if !waits { body() }
    }

    /// Returns once the person has agreed, or the task is cancelled.
    public func wait() async {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let waits = state.withLock { state in
            if state.isHeld { state.streams.append(continuation) }
            return state.isHeld
        }
        guard waits else { return }
        for await _ in stream {}
    }
}
