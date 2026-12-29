import AppKit

/// AUV Settings' own icon in the Dock. AUV starts it with its Settings or
/// theme editor and ends it when both are closed; kept in the Dock, it opens
/// Settings with a click. It has no window and reads nothing.
@MainActor
final class SettingsDock: NSObject, NSApplicationDelegate {
    /// Its own name without ".settings".
    private static let auv = String((Bundle.main.bundleIdentifier ?? "com.silkrd.uma.settings").dropLast(".settings".count))
    /// AUV.app/Contents/Helpers/AUVSettings.app
    private let home = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private let isChinese = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
    private var lastAsked = Date.distantPast
    private var isOpening = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(someoneQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        // Started by hand, from the Dock or the Finder.
        if !CommandLine.arguments.contains("--by-auv") { return ask("front") }
        // AUV quit while this was still starting.
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.auv).allSatisfy(\.isTerminated) { NSApp.terminate(nil) }
    }

    /// A click in the Dock, or ⌘Tab.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        ask("front")
        return false
    }
    func applicationDidBecomeActive(_ notification: Notification) { ask("front") }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [(isChinese ? "设置" : "Settings", #selector(settings)), (isChinese ? "主题编辑器" : "Theme Editor", #selector(themes))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }
    @objc private func settings() { ask("settings", isChoice: true) }
    @objc private func themes() { ask("themes", isChoice: true) }

    @objc private func someoneQuit(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == Self.auv, !isOpening { NSApp.terminate(nil) }
    }

    private func ask(_ what: String, isChoice: Bool = false) {
        // One click arrives as two events.
        guard isChoice || Date().timeIntervalSince(lastAsked) > 0.4 else { return }
        lastAsked = Date()
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.auv).first(where: { !$0.isTerminated }) {
            NSApp.yieldActivation(to: app)
            DistributedNotificationCenter.default().postNotificationName(.init(Self.auv + ".show"), object: what, userInfo: nil, deliverImmediately: true)
            app.activate(from: .current)
        } else {
            let start = NSWorkspace.OpenConfiguration()
            start.arguments = ["--show=\(what == "front" ? "settings" : what)"]
            isOpening = true
            NSWorkspace.shared.openApplication(at: home, configuration: start) { _, error in
                Task { @MainActor in
                    self.isOpening = false
                    if error != nil { NSApp.terminate(nil) }
                }
            }
        }
    }
}

let application = NSApplication.shared
let delegate = SettingsDock()
application.delegate = delegate
application.setActivationPolicy(.regular)
withExtendedLifetime(delegate) { application.run() }
