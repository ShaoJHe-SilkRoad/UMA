import SwiftUI

/// Grok's or Jimeng's row of the web-usage agents; its switch is its
/// monitoring switch and the person's consent to the Safari read.
struct WebPageAgentSettingsRow: View {
    @ObservedObject var coordinator: AgentSettingsCoordinator
    @ObservedObject var model: WebPageSettingsModel
    let language: AppLanguage

    static func toggleIdentifier(_ agent: WebPageAgent) -> String {
        "uma.settings.agents.web-usage.\(agent.rawValue)"
    }

    var body: some View {
        Toggle(isOn: Binding(
            get: { isOn },
            set: { $0 ? model.enable() : model.disable() }
        )) {
            HStack(spacing: 8) {
                DesktopAgentLogo(providerID: model.agent.rawValue, tint: .secondary, diameter: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.agent.productID.displayName(in: language))
                    Text(isOn ? language.webPageState(model.state, model.agent) : language.webPageSourceLabel(model.agent))
                        .font(AUVType.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier(Self.toggleIdentifier(model.agent))
    }

    private var isOn: Bool { coordinator.isMonitoringEnabled(for: model.agent.providerID) }
}

/// The section on Grok's or Jimeng's own settings page.
struct WebPageSettingsSection: View {
    /// Its texts name the browser AUV reads with.
    @ObservedObject private var usageBrowser = UsageBrowserModel.shared
    @ObservedObject var model: WebPageSettingsModel
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(language.webPageSourceLabel(model.agent))
                .font(AppTypography.font(10.5, weight: .semibold, language: language))
            Text(language.webPageState(model.state, model.agent))
                .font(AppTypography.font(9.5, language: language))
                .foregroundStyle([.needsSignIn, .pageUnreadable].contains(model.state) ? .red : .secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(model.agent.rawValue).settings.state")
            Text(language.webPageQuotaScope(model.agent))
                .font(AppTypography.font(9, language: language))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.state != .off {
                HStack(spacing: 8) {
                    Button(language.geminiSyncNow) { model.syncNow() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.state == .reading)
                        .accessibilityIdentifier("\(model.agent.rawValue).settings.sync")
                    Button(language.webPageOpen(model.agent)) { model.openUsagePageInSafari() }
                        .buttonStyle(.bordered)
                    Button(language.geminiDisable) { model.disable() }
                        .buttonStyle(.bordered)
                }
                Divider().padding(.vertical, 2)
            }

            DisclosureGroup(language.geminiSourceTransparency) {
                Text(language.webPagePrivacySummary(model.agent))
                    .font(AppTypography.font(8.5, language: language))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
