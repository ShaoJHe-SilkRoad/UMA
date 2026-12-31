import Foundation
import Testing
@testable import CodexUsageUI

@MainActor
@Suite("Nothing before the privacy notice is agreed to")
struct AUVConsentTests {
    @Test("What waits runs once, in order, when the person agrees; a cancelled wait ends")
    func gate() async {
        let gate = AUVConsent()
        var ran: [Int] = []
        gate.whenGiven { ran.append(0) }
        #expect(ran == [0] && gate.isGiven, "open unless the app shuts it")
        await gate.wait()
        gate.hold()
        gate.whenGiven { ran.append(1) }
        gate.whenGiven { ran.append(2) }
        let waiting = Task { await gate.wait(); return Task.isCancelled }
        let given = Task { await gate.wait(); return gate.isGiven }
        for _ in 0..<20 { await Task.yield() }
        waiting.cancel()
        #expect(await waiting.value)
        #expect(ran == [0] && !gate.isGiven)
        gate.give()
        #expect(await given.value)
        gate.give()
        #expect(ran == [0, 1, 2])
    }

    @Test("Chrome gets AUV's part only after the person agrees")
    func chrome() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("auv-consent-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try ChromeCompanionInstallerTests().installer(in: root)
        let name = "auv.consent.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        // What an earlier copy of AUV was set to.
        defaults.set(UsageBrowser.chrome.rawValue, forKey: UsageBrowser.preferenceKey)
        let model = UsageBrowserModel(defaults: defaults, chromeIsInstalled: { true }, chromeIsRunning: { false })
        model.consent = AUVConsent()
        model.consent.hold()
        model.start(fixture)
        model.connectChrome()
        model.refresh()
        #expect(model.offersChrome && !fixture.isInstalled)
        #expect(!FileManager.default.fileExists(atPath: fixture.folder.root.path))
        model.consent.give()
        #expect(fixture.isInstalled)
        model.withdrawChrome()
        #expect(!fixture.isInstalled)
    }
}
