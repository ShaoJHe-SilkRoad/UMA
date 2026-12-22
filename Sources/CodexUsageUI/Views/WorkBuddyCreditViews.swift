import AppKit
import SwiftUI

/// Credits per hour on WorkBuddy's page: the latest five-hour average and the
/// ones before it, so the person can see how hard they have been using it.
struct WorkBuddyCreditRateSection: View {
    let language: AppLanguage
    var store: WorkBuddyCreditRateStore = .shared
    @State private var tracker = WorkBuddyCreditRateTracker()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t("Credits per hour", "每小时积分用量"))
                .font(AppTypography.font(10.5, weight: .semibold, language: language))
            if let latest = tracker.latest {
                Text(t("About \(Self.amount(latest.perHour)) credits an hour", "约 \(Self.amount(latest.perHour)) 积分/小时"))
                    .font(AppTypography.font(13, weight: .semibold, language: language))
                    .monospacedDigit()
                    .accessibilityIdentifier("workbuddy.rate.latest")
                Text(windowText(latest))
                    .font(AppTypography.font(9, language: language))
                    .foregroundStyle(.secondary)
                trend
            } else {
                Text(t("After AUV has read WorkBuddy for five hours in a row, it works out about how many credits you use an hour, and updates it every five hours.",
                       "AUV 连续读取满 5 小时后，会算出你每小时大约用多少积分，之后每 5 小时更新一次。"))
                    .font(AppTypography.font(9, language: language))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { tracker = store.tracker }
        .onReceive(NotificationCenter.default.publisher(for: WorkBuddyCreditRateStore.didChange).receive(on: RunLoop.main)) { _ in
            tracker = store.tracker
        }
    }

    /// The last twelve five-hour averages, oldest first.
    @ViewBuilder private var trend: some View {
        let rates = Array(tracker.history.suffix(12))
        if rates.count > 1 {
            let top = max(rates.map(\.perHour).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(rates.enumerated()), id: \.offset) { index, rate in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(index == rates.count - 1 ? Color.accentColor : Color.secondary.opacity(0.45))
                            .frame(width: 10, height: max(2, 36 * rate.perHour / top))
                            .help(barHelp(rate))
                    }
                }
                .frame(height: 36, alignment: .bottom)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(t("Earlier five-hour averages: ", "之前每 5 小时的平均：")
                    + rates.map { Self.amount($0.perHour) }.joined(separator: ", "))
                Text(t("Earlier averages, oldest on the left", "之前的平均，左边最早"))
                    .font(AppTypography.font(8.5, language: language))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
    }

    private func windowText(_ rate: WorkBuddyCreditRate) -> String {
        let end = rate.computedAt
        let start = end.addingTimeInterval(-rate.hours * 3_600)
        let span = "\(UsageGaugeText.time(start, language: language))–\(UsageGaugeText.time(end, language: language))"
        return t("Average for \(span); updates every 5 hours", "\(span) 的平均，每 5 小时更新")
    }

    private func barHelp(_ rate: WorkBuddyCreditRate) -> String {
        let day = UsageGaugeText.day(rate.computedAt, language: language)
        let time = UsageGaugeText.time(rate.computedAt, language: language)
        return t("\(Self.amount(rate.perHour)) an hour, to \(day) \(time)", "截至 \(day) \(time)，每小时 \(Self.amount(rate.perHour))")
    }

    static func amount(_ value: Double) -> String {
        value >= 10 ? String(Int(value.rounded())) : String(format: "%.1f", value)
    }

    private func t(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }
}

/// The full scale WorkBuddy's estimated share is worked out against, and the
/// person's own figure if they want another.
struct WorkBuddyFullScaleSection: View {
    let language: AppLanguage
    var settings: WorkBuddyCreditSettings = .shared
    @State private var entry = ""
    @State private var keeps = false
    @State private var state: WorkBuddyCreditSettings.CustomState = .none

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t("Full scale for the bar", "用量条满额"))
                .font(AppTypography.font(10.5, weight: .semibold, language: language))
            Text(currentText)
                .font(AppTypography.font(9, language: language))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("workbuddy.fullscale.current")
            HStack(spacing: 8) {
                TextField(t("Credits", "积分"), text: $entry)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                    .onSubmit(apply)
                    .accessibilityIdentifier("workbuddy.fullscale.entry")
                Button(t("Use", "设定"), action: apply)
                    .disabled(Self.parse(entry) == nil)
                if state != .none {
                    Button(t("Back to Default", "恢复默认")) {
                        settings.setCustomFullScale(nil)
                        entry = ""
                        reload()
                    }
                }
            }
            Toggle(t("Keep my figure after the monthly top-up", "保持自定义额度（月度刷新后不恢复默认）"), isOn: Binding(
                get: { keeps },
                set: { keeps = $0; settings.keepsCustom = $0; reload() }
            ))
            .font(AppTypography.font(9.5, language: language))
            .accessibilityIdentifier("workbuddy.fullscale.keep")
            Text(t("Only the bar and the estimate in AUV's window use this; the credits shown are always WorkBuddy's own.",
                   "只影响用量条和 AUV 窗口里的估算比例；显示的积分始终是 WorkBuddy 自己的数字。"))
                .font(AppTypography.font(8.5, language: language))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear(perform: reload)
    }

    private var currentText: String {
        let plan = settings.planTotal.map { CreditFormatter.exact($0, language: language) }
        switch state {
        case let .active(value):
            let figure = CreditFormatter.exact(value, language: language)
            if keeps { return t("Your figure: \(figure) credits, kept after top-ups.", "自定义：\(figure) 积分，刷新后仍保持。") }
            let until = settings.refreshAt.map { UsageGaugeText.day($0, language: language) }
            return until.map { t("Your figure: \(figure) credits, until the top-up on \($0).", "自定义：\(figure) 积分，到 \($0) 刷新时恢复默认。") }
                ?? t("Your figure: \(figure) credits.", "自定义：\(figure) 积分。")
        case .expired:
            return t("Your figure ended with the monthly top-up; back to the default.", "自定义额度已在月度刷新后结束，已恢复默认。")
        case .planChanged:
            return t("Your plan changed, so your figure no longer applies; back to the default.", "套餐已变化，自定义额度不再适用，已恢复默认。")
        case .none:
            if let plan {
                return t("Default: the credits page's total, or your plan's \(plan) credits a month.",
                         "默认：积分页显示的总积分；读不到时用套餐每月 \(plan) 积分。")
            }
            return t("Default: the total on the credits page.", "默认：积分页显示的总积分。")
        }
    }

    private func apply() {
        guard let value = Self.parse(entry) else { return }
        settings.setCustomFullScale(value)
        reload()
    }

    private func reload() {
        keeps = settings.keepsCustom
        state = settings.customState()
        if case let .active(value) = state, entry.isEmpty {
            entry = WorkBuddyCreditSettings.text(value)
        }
    }

    static func parse(_ text: String) -> Decimal? {
        let digits = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard let value = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")), value > 0 else { return nil }
        return value
    }

    private func t(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }
}
