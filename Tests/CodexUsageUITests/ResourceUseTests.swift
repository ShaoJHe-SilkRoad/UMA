import AppKit
import Foundation
import SwiftUI
import Testing
@testable import CodexUsageMonitor
@testable import CodexUsageUI

@Suite("Memory and work kept low", .serialized)
@MainActor
struct ResourceUseTests {
    private func main(stays: Duration) -> MainWindowController {
        let controller = MainWindowController(restoresSavedFrame: false, contentStaysAfterClosing: stays)
        controller.attach(store: .preview(language: .english), openSettings: {}, scanAll: {}, refreshAll: {},
                          connectCodex: {}, disconnectCodex: {}, claudeControlState: { .consentRequired },
                          connectClaude: {}, accuracySyncClaude: {})
        return controller
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test("The main window's content is built when shown, and goes after closing; the frame stays")
    func mainWindow() async throws {
        let controller = main(stays: .milliseconds(50))
        defer { controller.tearDown() }
        #expect(!controller.hasReadyContentForTesting)
        let frame = controller.frameForTesting
        controller.showCanonicalWindow()
        #expect(controller.hasReadyContentForTesting)
        #expect(controller.frameForTesting == frame)
        weak var content = controller.window?.contentViewController
        controller.closeCanonicalWindow()
        try await waitUntil { !controller.hasReadyContentForTesting }
        #expect(!controller.hasReadyContentForTesting)
        try await waitUntil { content == nil }
        #expect(content == nil, "nothing may hold a closed window's content")
        #expect(controller.frameForTesting == frame)
        controller.showCanonicalWindow()
        #expect(controller.hasReadyContentForTesting && controller.isVisibleForTesting)
        #expect(controller.frameForTesting == frame)
    }

    @Test("A page with something being written stays behind a closed window")
    func draftsStay() async throws {
        let controller = main(stays: .milliseconds(20))
        defer { controller.tearDown() }
        controller.showDestination(.sectorium)
        controller.closeCanonicalWindow()
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.hasReadyContentForTesting)
    }

    @Test("Closed and opened again soon, a window is as it was")
    func openedAgain() async throws {
        let controller = main(stays: .milliseconds(150))
        defer { controller.tearDown() }
        controller.showCanonicalWindow()
        let content = try #require(controller.window?.contentViewController)
        controller.closeCanonicalWindow()
        controller.showCanonicalWindow()
        try await Task.sleep(for: .milliseconds(300))
        #expect(controller.window?.contentViewController === content)
    }

    @Test("Settings is not built before it is opened, and goes after closing")
    func settings() async throws {
        let controller = SettingsWindowController(autosaveName: "auv.resource.\(UUID().uuidString)", contentStaysAfterClosing: .milliseconds(50))
        controller.attach(store: .preview(language: .english), preferences: .inMemory())
        defer { controller.tearDown() }
        #expect(!controller.hasReadyContentForTesting)
        for pane in [GlobalSettingsPane.desktopWizard, .privacy] {
            controller.selectPaneForTesting(pane)
            let frame = controller.window?.frame
            controller.showCanonicalWindow()
            #expect(controller.hasReadyContentForTesting)
            #expect(controller.window?.frame == frame)
            weak var content = controller.window?.contentViewController
            controller.closeCanonicalWindow()
            try await waitUntil { !controller.hasReadyContentForTesting }
            try await waitUntil { content == nil }
            #expect(content == nil, "nothing may hold a closed window's content")
            #expect(controller.selectedPaneForTesting == pane)
        }
    }

    @Test("The theme editor is not built before it is opened, and its pictures go after closing")
    func themeEditor() async throws {
        let controller = ThemeEditorWindowController(autosaveName: "auv.resource.\(UUID().uuidString)", contentStaysAfterClosing: .milliseconds(50))
        controller.attach(store: .preview(language: .simplifiedChinese))
        defer { controller.tearDown() }
        let window = try #require(controller.window), frame = window.frame
        #expect(window.contentViewController == nil && window.title == "主题编辑器")
        controller.show()
        #expect(window.contentViewController != nil && window.frame == frame)
        weak var content = window.contentViewController
        window.close()
        try await waitUntil { content == nil }
        #expect(content == nil, "nothing may hold a closed window's content")
        controller.show()
        #expect(window.contentViewController != nil)
    }

    @Test("A good signature is remembered until the file changes; a bad one never is")
    func signatures() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("auv-signature-\(UUID().uuidString)")
        try Data("one".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        func stamp() throws -> AntigravityFileStamp {
            var info = stat()
            try #require(lstat(file.path, &info) == 0)
            return AntigravityFileStamp(info)
        }
        let memory = AntigravitySignatureMemory()
        var checks = 0
        func team(_ answer: String?) throws -> String? { memory.team(of: try stamp()) { checks += 1; return answer } }
        #expect(try team(nil) == nil)
        #expect(try team(nil) == nil)
        #expect(checks == 2)
        #expect(try team("T") == "T")
        #expect(try team(nil) == "T")
        #expect(checks == 3)
        // Same size and the old modification time: still a changed file.
        let modified = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as! Date
        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: Data("two".utf8))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        #expect(try team(nil) == nil)
        #expect(checks == 4)
        // Put in its place, whatever its times.
        #expect(try team("T") == "T")
        try FileManager.default.removeItem(at: file)
        try Data("two".utf8).write(to: file)
        #expect(try team(nil) == nil)
        #expect(checks == 6)
    }

    @Test("The sound is made once for each look, away from the main thread")
    func soundIsPrepared() async {
        let sounds = UsageSounds()
        #expect(await sounds.preparedForTesting.isEmpty)
        await sounds.prepare(.wabiSabi)
        await sounds.prepare(.wabiSabi)
        #expect(await sounds.preparedForTesting == [.wabiSabi])
    }

    /// The first canvas or shader wakes the graphics chip inside the app, and
    /// that holds 25 to 35 MB: it was most of AUV's peak at launch.
    @Test("No canvas is drawn in the app")
    func noCanvas() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for folder in ["Sources/CodexUsageUI", "Sources/CodexUsageMonitor"] {
            let files = try #require(FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                let text = try String(contentsOf: file, encoding: .utf8)
                #expect(text.firstMatch(of: /\bCanvas *[({]|\.drawingGroup\(|\.(color|layer|distortion)Effect\(/) == nil, "\(file.lastPathComponent)")
            }
        }
    }

    @Test("The menu bar panel is built when it is first opened")
    func panelIsBuiltLate() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let panel = QuickPanelPopoverController(statusItem: item) { _ in }
        #expect(!panel.hasContentForTesting)
        panel.tearDown()
    }

    @Test("Dragged, the liquid is set going once and calms down by itself", arguments: [AUVLook.standard, .wabiSabi, .brutalist])
    func flow(look: AUVLook) async throws {
        let flow = UsageFlow()
        flow.moved(to: 0, at: 0)
        #expect(flow.isFlowing)
        let edge = UsageFlowEdge(look: look, start: 40, front: 160, width: 240, height: 42, topRadius: 12,
                                 color: .green.opacity(0.2), strong: .green, hasBlock: true)
        let cut = try #require(edge.cut)
        // What moves stays inside the level's own band and the card.
        #expect(cut >= edge.start && edge.end <= edge.width)
        let view = UsageFlowEdgeView(edge: edge, cut: cut)
        #expect(view.clipsToBounds)
        view.stir(lean: 0)
        let first = view.movesForTesting
        #expect(first.count == (look == .brutalist ? 0 : 4))
        // A new lean adds one swing; nothing else starts again.
        view.stir(lean: 1)
        #expect(view.movesForTesting.count == first.count + (look == .brutalist ? 0 : 1))
        view.calm()
        try await waitUntil { !flow.isFlowing }
        #expect(!flow.isFlowing)
        // Too little left to move.
        #expect(UsageFlowEdge(look: look, start: 40, front: 50, width: 240, height: 42, color: .red, strong: .red).cut == nil)
    }
}
