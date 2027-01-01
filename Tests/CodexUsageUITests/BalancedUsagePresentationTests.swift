import Foundation
import Testing
@testable import CodexUsageUI

@Suite("Balanced shared usage presentation")
struct BalancedUsagePresentationTests {
    @Test("Agent safe summaries are direct modules at both supported grid widths")
    func agentDetailKeepsSafeSummariesDirect() throws {
        let url = repositoryRoot().appendingPathComponent(
            "Sources/CodexUsageUI/Views/AgentSurfaceViews.swift"
        )
        let source = try String(contentsOf: url)

        #expect(AgentWorkspaceLayoutPolicy.columnCount(for: 900) == 2)
        #expect(AgentWorkspaceLayoutPolicy.columnCount(for: 500) == 1)
        #expect(source.contains("recentActivityRows"))
        #expect(!source.contains("DisclosureGroup(localized(\"Recent Activity\""))
        #expect(!source.contains("DisclosureGroup(localized(\"Privacy & Advanced Diagnostics\""))
    }

    private func repositoryRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
