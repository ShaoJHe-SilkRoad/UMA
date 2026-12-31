import AppKit
import SwiftUI
import Testing
@testable import CodexUsageUI

@Suite("The character large in the main window, and settings in its colours", .serialized)
@MainActor
struct AUVThemePortraitTests {
    @Test("In the sidebar it takes what the list leaves, and nothing when that is too little")
    func sidebar() {
        #expect(AUVThemePortraitPlan.side(width: 188, height: 600, listEnd: 212) == 199)
        #expect(AUVThemePortraitPlan.side(width: 220, height: 900, listEnd: 212) == 210)
        #expect(AUVThemePortraitPlan.side(width: 188, height: 420, listEnd: 250) == 162)
        #expect(AUVThemePortraitPlan.side(width: 188, height: 420, listEnd: 320) == nil)
    }

    @Test("Behind the page only where the modules keep their room beside it")
    func behind() {
        #expect(AUVThemePortraitPlan.place(.back, width: 540) == .top)
        #expect(AUVThemePortraitPlan.place(.back, width: 850) == .back)
        #expect(AUVThemePortraitPlan.place(.side, width: 540) == .side)
        #expect(AUVThemePortraitPlan.column(720) == 389)
        #expect(AUVThemePortraitPlan.column(1600) == 520)
    }

    @Test("Themes from before have it in the sidebar; an unknown place does no harm")
    func themes() throws {
        #expect(try JSONDecoder().decode(AUVTheme.self, from: Data("{}".utf8)).portrait == .side)
        #expect(try JSONDecoder().decode(AUVTheme.self, from: Data(#"{"portrait":"roof"}"#.utf8)).portrait == .side)
        var theme = AUVTheme()
        theme.portrait = .top
        #expect(try JSONDecoder().decode(AUVTheme.self, from: JSONEncoder().encode(theme)).portrait == .top)
    }

    /// An orange block with a pink rim on clear ground.
    private func block(_ inside: (UInt8, UInt8, UInt8)) throws -> AUVThemePixels {
        let p = try #require(AUVThemePixels(80, 80))
        for y in 10..<70 { for x in 10..<70 {
            let isRim = x < 13, c = isRim ? (UInt8(230), UInt8(90), UInt8(170)) : inside, q = p.at(x, y)
            (q[0], q[1], q[2], q[3]) = (c.0, c.1, c.2, 255)
        } }
        return p
    }

    @Test("The pink of the ground goes from the hair, but never from a character that is violet")
    func edges() throws {
        let orange = try block((230, 120, 40))
        AUVThemePortraits.cleanEdges(orange)
        #expect(orange.at(11, 40)[2] <= 90 && orange.at(11, 40)[3] == 255)
        #expect(orange.at(40, 40)[0] == 230 && orange.at(40, 40)[2] == 40)
        let violet = try block((160, 110, 200))
        AUVThemePortraits.cleanEdges(violet)
        #expect(violet.at(11, 40)[2] == 170)
    }

    @Test("Claude's buttons stand side by side and wrap where the page is narrow")
    func wraps() {
        func height(_ width: CGFloat) -> CGFloat {
            let view = NSHostingView(rootView: AUVWrappingRow(spacing: 8) {
                Color.red.frame(width: 100, height: 20)
                Color.red.frame(width: 100, height: 20)
            }.frame(width: width))
            return view.fittingSize.height
        }
        #expect(height(300) == 20)
        #expect(height(150) == 46)
    }

    /// Pictures of Claude's whole page: AUV_SHOTS names the folder.
    @Test("Claude's page is drawn with its settings", .enabled(if: ProcessInfo.processInfo.environment["AUV_SHOTS"] != nil))
    func pictures() async throws {
        let env = ProcessInfo.processInfo.environment, folder = URL(fileURLWithPath: try #require(env["AUV_SHOTS"]))
        let suite = "auv-portrait-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let consent = ClaudeBrowserConsentStore(defaults: defaults)
        consent.consentGranted = true
        consent.safariSetupFinished = true
        let model = ClaudeBrowserSettingsModel(connector: BrowserConnectorFixture(consent: true).connector(), consentStore: consent, safariIsRunning: { true })
        model.connectWithConsent()
        try await waitForClaudeValue(model.$actionInProgress, matching: { !$0 })
        UsageBrowserModel.shared.showPreview(extensionLoaded: true)
        model.use(.chrome, chromeState: { (true, true) })
        let store = UsageStore.preview(scenario: .ready, language: env["AUV_ZH"] == nil ? .english : .simplifiedChinese,
                                       includesAgentSettings: true, turnedOffAgentIDs: [])
        if let themes = env["AUV_THEMES"] {
            AUVThemeStore.shared.open(URL(fileURLWithPath: themes))
            AUVThemeStore.shared.wear(true)
        } else if let look = env["AUV_LOOK"].flatMap(AUVLook.init) {
            AUVLook.current = look
        }
        let view = AgentWorkspaceSurface(
            store: store, providerID: .claude,
            settingsContent: AnyView(AgentSpecificSettingsPanel(store: store, providerID: ProviderProductID.claude.settingsProviderID, claudeSettings: model)),
            connectCodex: {}, disconnectCodex: {}, claudeControlState: { .accuracyReady }, connectClaude: {}, claudeAccuracySync: {})
            .auvThemedPage("claude-code").frame(width: 560, height: 900).environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .darkAqua)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 900), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent((env["AUV_NAME"] ?? "settings") + ".png"))
    }
}
