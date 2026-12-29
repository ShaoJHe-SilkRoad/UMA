import Combine
import Foundation

/// While there is plenty left, a character changes between its two calm
/// states every two to five minutes, each agent at its own time. Sleeping is
/// for an agent that runs low, cheering for one that was filled up.
///
/// The clock alone says whose turn it is, so every card of an agent agrees.
@MainActor
final class AUVThemeTurns: ObservableObject {
    static let shared = AUVThemeTurns()
    /// From this much on they change; below it the state says how it stands.
    nonisolated static let least = 30.0
    /// A pair of turns, and how long the first one lasts.
    private nonisolated static let pair = 420.0, shortest = 120.0, longest = 300.0

    @Published private var passed = 0
    private var asked: Set<String> = []
    private var next: (at: Date, timer: Timer)?

    /// 0 or 1. Asking is enough to be told when it changes.
    func state(_ agent: String, now: Date = Date()) -> Int {
        let key = AUVThemeSet.key(agent)
        if asked.insert(key).inserted || next == nil { wait(until: Self.change(key, after: now)) }
        return Self.state(key, at: now)
    }

    private func wait(until date: Date) {
        if let next, next.at <= date { return }
        next?.timer.invalidate()
        let timer = Timer(fire: date.addingTimeInterval(0.1), interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { AUVThemeTurns.shared.turn() }
        }
        timer.tolerance = 4
        RunLoop.main.add(timer, forMode: .common)
        next = (date, timer)
    }

    /// Cards still there ask again, and so set the next time; with none left
    /// nothing goes on waiting.
    private func turn() {
        next = nil
        asked = []
        passed += 1
    }

    // MARK: The clock

    nonisolated static func state(_ key: String, at date: Date) -> Int {
        let (index, into) = place(key, date)
        return into < first(key, index) ? 0 : 1
    }

    nonisolated static func change(_ key: String, after date: Date) -> Date {
        let (index, into) = place(key, date), first = first(key, index)
        return date.addingTimeInterval((into < first ? first : pair) - into)
    }

    private nonisolated static func place(_ key: String, _ date: Date) -> (index: Int, into: Double) {
        let time = date.timeIntervalSince1970 + Double(mixed(key, 0) % UInt64(pair)), index = (time / pair).rounded(.down)
        return (Int(index), time - index * pair)
    }

    private nonisolated static func first(_ key: String, _ index: Int) -> Double {
        shortest + Double(mixed(key, UInt64(bitPattern: Int64(index)) &+ 1) % UInt64(longest - shortest + 1))
    }

    /// The same on every device and at every start, unlike `Hasher`.
    private nonisolated static func mixed(_ key: String, _ salt: UInt64) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 ^ (salt &* 0x9e37_79b9_7f4a_7c15)
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        hash ^= hash >> 31
        hash = hash &* 0xbf58_476d_1ce4_e5b9
        return hash ^ (hash >> 29)
    }
}
