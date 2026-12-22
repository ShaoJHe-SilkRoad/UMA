import AppKit
import Foundation
import UserNotifications

/// Keeps the time the person has been at work and says when a reminder to
/// take a break is due. Off unless they turned it on; then it looks only at
/// the cards AUV has already read and asks no service for anything.
@MainActor
public final class AUVBreakReminderService {
    public struct Reminder: Equatable, Sendable {
        public let worked: TimeInterval
        public let onScreenOnly: Bool
    }

    static let storageKey = "auv.break.useClock"

    private let settings: () -> AUVBreakSettings
    private let deliver: (Reminder) -> Void
    private let save: (AUVUseClock?) -> Void
    private let now: () -> Date
    private var clock: AUVUseClock
    private var cards: [AUVUseReading]?
    private var isOn = false
    private var waiting: Task<Void, Never>?

    public convenience init(
        preferences: ApplicationPreferences,
        deliver: @escaping (Reminder) -> Void
    ) {
        let defaults = UserDefaults.standard
        self.init(
            settings: {
                typealias Keys = UMAApplicationPreferenceKeys
                let interval = UMABackgroundRefreshInterval(rawValue: preferences.value(for: Keys.backgroundRefreshInterval))
                return AUVBreakSettings(
                    every: preferences.value(for: Keys.breakEvery),
                    style: preferences.value(for: Keys.breakStyle),
                    automaticRefresh: preferences.value(for: Keys.automaticBackgroundRefresh) ? interval?.seconds : nil
                )
            },
            deliver: deliver,
            stored: defaults.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode(AUVUseClock.self, from: $0) },
            save: { defaults.set($0.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.storageKey) }
        )
    }

    init(
        settings: @escaping () -> AUVBreakSettings,
        deliver: @escaping (Reminder) -> Void,
        stored: AUVUseClock? = nil,
        save: @escaping (AUVUseClock?) -> Void = { _ in },
        now: @escaping () -> Date = Date.init
    ) {
        self.settings = settings
        self.deliver = deliver
        self.save = save
        self.now = now
        clock = stored ?? AUVUseClock()
    }

    /// Reminders are on and come as notifications.
    public var wantsNotifications: Bool {
        let settings = settings()
        return settings.breakEvery != nil && settings.style != AUVBreakSettings.breakOnScreen
    }

    /// Call at launch and when a setting changes.
    public func settingsChanged() {
        let wanted = settings().breakEvery != nil
        if wanted {
            isOn = true
            check()
        } else if isOn {
            isOn = false
            waiting?.cancel()
            clock = AUVUseClock()
            save(nil)
        }
    }

    /// Call whenever the cards change, once AUV knows which agents it shows.
    public func cardsChanged(_ cards: [SharedUsageCardPresentation]) {
        read(cards.map(AUVUseReading.init(card:)))
    }

    func read(_ next: [AUVUseReading]) {
        let isUse = cards.map { AUVUseClock.isUse(from: $0, to: next) } ?? false
        // An agent whose reading failed keeps the figures it had.
        var known = Dictionary((cards ?? []).map { ($0.agentID, $0) }, uniquingKeysWith: { $1 })
        for card in next where card.hasFigures {
            known[card.agentID] = card
        }
        cards = Array(known.values)
        guard isOn else { return }
        clock.read(at: now(), isUse: isUse, settings: settings())
        check()
    }

    func check() {
        guard isOn else { return }
        let settings = settings(), now = now()
        if let worked = clock.reminder(at: now, settings: settings) {
            deliver(Reminder(worked: worked, onScreenOnly: settings.style == AUVBreakSettings.breakOnScreen))
        }
        save(clock)
        waiting?.cancel()
        guard let next = clock.nextCheck(after: now, settings: settings) else { return }
        waiting = Task { [weak self] in
            // By the wall clock, which goes on while the Mac sleeps.
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(now) + 0.5)))
            guard !Task.isCancelled else { return }
            self?.check()
        }
    }

    /// The count goes on by the clock.
    public func willSleep() { waiting?.cancel() }

    public func didWake() { check() }

    public func stop() {
        waiting?.cancel()
        isOn = false
    }
}

/// Whether macOS lets AUV post notifications, and posting one. A copy that
/// runs outside an app bundle has no notification centre and must not ask.
@MainActor
public final class AUVBreakNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    public static let shared = AUVBreakNotifications()
    @Published public private(set) var isDenied = false

    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") ? .current() : nil
    }

    /// Asks macOS the first time; later calls only learn the answer.
    public func prepare() async {
        guard let center else { return }
        center.delegate = self
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await look()
    }

    /// Learns the answer without asking for anything.
    public func look() async {
        guard let center else { return }
        isDenied = await center.notificationSettings().authorizationStatus == .denied
    }

    /// Returns false when macOS did not take it, so that it can be shown on
    /// the screen instead.
    public func post(worked: TimeInterval, language: AppLanguage) async -> Bool {
        let chinese = language == .simplifiedChinese
        guard let center else { return false }
        center.delegate = self
        await look()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return false }
        let content = UNMutableNotificationContent()
        content.title = AUVBreakReminder.title(chinese: chinese)
        content.body = AUVBreakReminder.text(worked: worked, chinese: chinese)
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: "auv.break", content: content, trigger: nil))
            return true
        } catch { return false }
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    public func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
