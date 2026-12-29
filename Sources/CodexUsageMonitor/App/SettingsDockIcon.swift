import AppKit

/// Keeps Settings' own Dock icon (`AUVSettings.app`) there while Settings or
/// the theme editor is open, and answers its clicks.
@MainActor
final class SettingsDockIcon {
    private static let auv = Bundle.main.bundleIdentifier ?? "com.silkrd.uma"
    static let bundleID = auv + ".settings"
    enum Wish: String { case front, settings, themes }

    private let helper: URL
    private let isOpen: () -> Bool
    private let show: (Wish) -> Void
    private var observers: [NSObjectProtocol] = []

    init(helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/AUVSettings.app"),
         isOpen: @escaping () -> Bool, show: @escaping (Wish) -> Void) {
        self.helper = helper
        self.isOpen = isOpen
        self.show = show
        // Any program may send this; all it can do is bring a window up.
        observers.append(DistributedNotificationCenter.default().addObserver(forName: .init(Self.auv + ".show"), object: nil, queue: .main) { [weak self] note in
            let wish = (note.object as? String).flatMap(Wish.init)
            MainActor.assumeIsolated { if let wish { self?.show(wish) } }
        })
    }

    private var running: [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).filter { !$0.isTerminated } }

    /// After a window came up or closed.
    func update() {
        if !isOpen() { return tearDownIcon() }
        // Told to go a moment ago and not gone yet: a new one follows it.
        if !running.isEmpty, isLeaving {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.4))
                self?.update()
            }
            return
        }
        isLeaving = false
        guard running.isEmpty, FileManager.default.fileExists(atPath: helper.path) else { return }
        let start = NSWorkspace.OpenConfiguration()
        start.activates = false
        start.addsToRecentItems = false
        start.arguments = ["--by-auv"]
        NSWorkspace.shared.openApplication(at: helper, configuration: start) { [weak self] _, _ in
            // Closed again before it was up.
            Task { @MainActor in if self?.isOpen() == false { self?.tearDownIcon() } }
        }
    }

    private var isLeaving = false

    private func tearDownIcon() {
        isLeaving = !running.isEmpty
        running.forEach { $0.terminate() }
    }

    func tearDown() {
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
        observers = []
        tearDownIcon()
    }
}
