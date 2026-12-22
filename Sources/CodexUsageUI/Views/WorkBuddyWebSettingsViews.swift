import SwiftUI

/// The web-usage agents after Gemini, when their models are there.
struct WebUsageMoreAgentRows: View {
    @ObservedObject var coordinator: AgentSettingsCoordinator
    let language: AppLanguage

    var body: some View {
        if let workBuddy = WorkBuddyWebSettingsModel.current {
            WorkBuddyWebAgentSettingsRow(coordinator: coordinator, model: workBuddy, language: language)
        }
        if let libTV = LibTVWebSettingsModel.current {
            LibTVWebAgentSettingsRow(coordinator: coordinator, model: libTV, language: language)
        }
        ForEach(WebPageAgent.allCases, id: \.self) { agent in
            if let model = WebPageSettingsModel.current[agent] {
                WebPageAgentSettingsRow(coordinator: coordinator, model: model, language: language)
            }
        }
    }
}

/// WorkBuddy's row of the web-usage agents; its switch is its monitoring
/// switch and the person's consent to the Safari read.
struct WorkBuddyWebAgentSettingsRow: View {
    @ObservedObject var coordinator: AgentSettingsCoordinator
    @ObservedObject var model: WorkBuddyWebSettingsModel
    let language: AppLanguage

    static let toggleIdentifier = "uma.settings.agents.web-usage.workbuddy"

    var body: some View {
        Toggle(isOn: Binding(
            get: { coordinator.isMonitoringEnabled(for: AgentPreferenceRecord.workBuddyProviderID) },
            set: { $0 ? model.enable() : model.disable() }
        )) {
            HStack(spacing: 8) {
                DesktopAgentLogo(
                    providerID: AgentPreferenceRecord.workBuddyProviderID.rawValue,
                    tint: .secondary,
                    diameter: 18
                )
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ProviderProductID.workBuddy.displayName)
                    Text(detail)
                        .font(AUVType.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier(Self.toggleIdentifier)
    }

    private var detail: String {
        coordinator.isMonitoringEnabled(for: AgentPreferenceRecord.workBuddyProviderID)
            ? language.workBuddyWebState(model.state)
            : language.workBuddyWebSourceLabel
    }
}

