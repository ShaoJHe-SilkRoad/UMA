import Foundation
import Testing
@testable import CodexUsageUI

/// Saved agent settings from a real Mac: Claude's record says it has
/// non-default settings while its settings are the defaults. The loader used
/// to treat the whole record as corrupt for that, so every agent fell back to
/// its default (Gemini to off) and nothing could be saved again: Gemini's
/// switch turned itself off at every launch.
@Suite("Saved agent settings with a stale non-default flag still load")
@MainActor
struct AgentPreferenceStaleFlagTests {
    private static let saved = Data(#"""
    {"autoSearchEnabled":true,"autoSearchExplicitlySet":false,"initialScanCompleted":true,"records":[{"hasBeenDetected":true,"hasNonDefaultSettings":false,"lastSafeDetectionAt":1795731135159.3408,"providerID":"codex","providerSettings":{"codexDetails":{"showAPICost":false,"showRecentTasks":false,"showUsageSummary":true},"monitoring":{"monitoringEnabled":true}},"sourceConfigurationVersion":1},{"hasBeenDetected":true,"hasNonDefaultSettings":true,"lastSafeDetectionAt":1795726396546.964,"providerID":"claude","providerSettings":{"monitoring":{"monitoringEnabled":true}},"sourceConfigurationVersion":1},{"hasBeenDetected":true,"hasNonDefaultSettings":false,"lastSafeDetectionAt":1795731135159.3408,"providerID":"antigravity","providerSettings":{"monitoring":{"monitoringEnabled":true}},"sourceConfigurationVersion":1},{"hasBeenDetected":true,"hasNonDefaultSettings":true,"lastSafeDetectionAt":1795731135159.3408,"providerID":"gemini","providerSettings":{"monitoring":{"monitoringEnabled":true}},"sourceConfigurationVersion":1}],"schemaVersion":1}
    """#.utf8)

    private func preferences(_ data: Data) -> ApplicationPreferences {
        ApplicationPreferences.inMemory(seed: [UMAApplicationPreferenceKeys.agentPreferences.name: data])
    }

    @Test("Gemini stays on, and the record can be saved again")
    func staleFlagLoads() throws {
        let preferences = preferences(Self.saved)
        let store = AgentPreferenceStore(preferences: preferences)
        guard case .loaded = store.loadResult else {
            Issue.record("Loaded as \(store.loadResult)")
            return
        }
        let coordinator = AgentSettingsCoordinator(store: store)
        #expect(coordinator.isMonitoringEnabled(for: AgentPreferenceRecord.geminiProviderID))
        #expect(coordinator.isMonitoringEnabled(for: GeminiUsageConnector.connectorID))
        #expect(coordinator.initialScanCompleted)
        #expect(coordinator.record(for: AgentPreferenceRecord.claudeProviderID).hasNonDefaultSettings == false)

        coordinator.setMonitoringEnabled(false, for: AgentPreferenceRecord.geminiProviderID)
        let reloaded = AgentSettingsCoordinator(store: AgentPreferenceStore(preferences: preferences))
        #expect(!reloaded.isMonitoringEnabled(for: AgentPreferenceRecord.geminiProviderID))
    }

    @Test("A record that really is broken still loads as corrupt")
    func duplicateRecordsStayCorrupt() {
        let text = String(decoding: Self.saved, as: UTF8.self)
            .replacingOccurrences(of: #""providerID":"antigravity""#, with: #""providerID":"codex""#)
        let store = AgentPreferenceStore(preferences: preferences(Data(text.utf8)))
        #expect(store.loadResult == .corrupt)
    }
}
