import SwiftUI

/// LibTV's plan, full scale and spending by project as they stand, kept
/// current for the views that show them.
@MainActor
final class LibTVLiveData: ObservableObject {
    @Published private(set) var spending: LibTVSpending?
    @Published private(set) var plan: LibTVPlan?
    @Published private(set) var needsChoice = false
    @Published private(set) var fullScale: (Decimal, LibTVCreditSettings.Source)?
    @Published private(set) var chosen: Decimal?
    @Published private(set) var subscription: Decimal?
    @Published private(set) var total: Decimal?

    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init() {
        load()
        for name in [LibTVSpendingStore.didChange, LibTVCreditSettings.didChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.load() }
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func choose(_ size: Decimal?) {
        LibTVCreditSettings.shared.choose(size)
    }

    private func load() {
        let settings = LibTVCreditSettings.shared
        spending = LibTVSpendingStore.shared.latest
        plan = settings.plan
        needsChoice = settings.needsChoice
        fullScale = settings.fullScale()
        chosen = settings.chosen
        subscription = settings.subscription
        total = settings.total
    }
}

/// "Monthly Credits: Automatic / 11,700 / 16,300", shown only for a plan that
/// comes in more than one size, with a prompt until one is known.
struct LibTVPlanSizePicker: View {
    @ObservedObject var live: LibTVLiveData
    let language: AppLanguage

    var body: some View {
        if let plan = live.plan, plan.monthlyCredits.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                if live.needsChoice {
                    Text(language.libTVPlanChoicePrompt(plan))
                        .font(AUVType.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("libtv.plan-size.prompt")
                }
                Picker(language.libTVPlanSize, selection: Binding(
                    get: { live.chosen.map { NSDecimalNumber(decimal: $0).intValue } ?? 0 },
                    set: { live.choose($0 == 0 ? nil : Decimal($0)) }
                )) {
                    Text(language.libTVPlanSizeAuto).tag(0)
                    ForEach(plan.monthlyCredits.map { NSDecimalNumber(decimal: $0).intValue }, id: \.self) { size in
                        Text(AppLanguage.credits(Decimal(size))).tag(size)
                    }
                }
                .accessibilityIdentifier("libtv.plan-size")
            }
        }
        if let (scale, source) = live.fullScale {
            Text(language.libTVFullScale(scale, source: source))
                .font(AUVType.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The spent tab's rows by project, most first. Only in AUV's own window.
struct LibTVSpendingList: View {
    let spending: LibTVSpending
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(language.libTVSpendingCoverage(spending))
                .font(AUVType.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(spending.projects.enumerated()), id: \.offset) { _, project in
                row(project.name.isEmpty ? language.libTVNoProject : project.name,
                    credits: project.credits, count: project.rowCount, muted: project.name.isEmpty)
            }
            if let others = spending.others {
                row(language.libTVOtherProjects(others.count), credits: others.credits, count: others.rowCount, muted: true)
            }
            if let all = language.libTVSpendingAll(spending) {
                Text(all)
                    .font(AUVType.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("libtv.spending")
    }

    private func row(_ name: String, credits: Decimal, count: Int, muted: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(muted ? .secondary : .primary)
            Spacer(minLength: 12)
            Text(language.libTVSpends(count))
                .font(AUVType.caption)
                .foregroundStyle(.secondary)
            Text(AppLanguage.credits(credits))
                .monospacedDigit()
                .frame(minWidth: 52, alignment: .trailing)
        }
        .font(AUVLook.current.isStandard ? nil : AUVLookType.text(13))
    }
}

/// LibTV's row of the web-usage agents; its switch is its monitoring switch
/// and the person's consent to the Safari read.
struct LibTVWebAgentSettingsRow: View {
    @ObservedObject var coordinator: AgentSettingsCoordinator
    @ObservedObject var model: LibTVWebSettingsModel
    let language: AppLanguage

    static let toggleIdentifier = "uma.settings.agents.web-usage.libtv"

    var body: some View {
        Toggle(isOn: Binding(
            get: { coordinator.isMonitoringEnabled(for: AgentPreferenceRecord.libTVProviderID) },
            set: { $0 ? model.enable() : model.disable() }
        )) {
            HStack(spacing: 8) {
                DesktopAgentLogo(
                    providerID: AgentPreferenceRecord.libTVProviderID.rawValue,
                    tint: .secondary,
                    diameter: 18
                )
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ProviderProductID.libTV.displayName)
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
        coordinator.isMonitoringEnabled(for: AgentPreferenceRecord.libTVProviderID)
            ? language.libTVWebState(model.state)
            : language.libTVWebSourceLabel
    }
}

/// LibTV's section on its agent settings page.
struct LibTVWebSettingsSection: View {
    /// Its texts name the browser AUV reads with.
    @ObservedObject private var usageBrowser = UsageBrowserModel.shared
    @ObservedObject var model: LibTVWebSettingsModel
    @StateObject private var live = LibTVLiveData()
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(language.libTVWebSourceLabel)
                .font(AppTypography.font(10.5, weight: .semibold, language: language))
            Text(language.libTVWebState(model.state))
                .font(AppTypography.font(9.5, language: language))
                .foregroundStyle(stateIsProblem ? .red : .secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("libtv.settings.state")
            Text(language.libTVWebQuotaScope)
                .font(AppTypography.font(9, language: language))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.state != .off {
                HStack(spacing: 8) {
                    Button(language.geminiSyncNow) { model.syncNow() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.state == .reading)
                        .accessibilityIdentifier("libtv.settings.sync")
                    Button(language.libTVWebOpenPage) { model.openUsagePageInSafari() }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("libtv.settings.open-usage-page")
                    Button(language.geminiDisable) { model.disable() }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("libtv.settings.disable")
                }
                Divider().padding(.vertical, 2)
                LibTVPlanSizePicker(live: live, language: language)
                Divider().padding(.vertical, 2)
            }

            DisclosureGroup(language.geminiSourceTransparency) {
                Text(language.libTVWebPrivacySummary)
                    .font(AppTypography.font(8.5, language: language))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var stateIsProblem: Bool {
        switch model.state {
        case .needsSignIn, .pageUnreadable: true
        default: false
        }
    }
}
