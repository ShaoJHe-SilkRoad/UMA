import Foundation

extension AppLanguage {
    var libTVWebSourceLabel: String {
        self == .english
            ? "LiblibAI credit details page · \(browserHelperName)"
            : "LiblibAI 积分明细页 · \(browserHelperName)"
    }

    var libTVWebQuotaScope: String {
        self == .english
            ? "LibTV spends the credits of your LiblibAI account. The card shows every credit you can spend now; the bar shows the subscription credits left of a month's grant, and when they next reset."
            : "LibTV 用的是你 LiblibAI 账户的积分。卡片显示现在能用的全部积分；色条是会员订阅积分还剩一个月的多少，并显示下次重置时间。"
    }

    var libTVWebPrivacySummary: String {
        self == .english
            ? "\(UsageBrowser.current.name) opens www.liblib.art/calculation in a temporary tab and closes it after reading. Only the credit counts, the reset time, the plan word, and on the Spent tab each project's name and credits leave the page. Prompts, task IDs, models and your account name are never read."
            : "\(UsageBrowser.current.name) 会在临时标签页打开 www.liblib.art/calculation，读完即关闭。只带出积分数、重置时间、档位名，以及“已消耗”页上每个项目的名称和积分；提示词、任务 ID、模型和账号名都不读。"
    }

    var libTVWebOpenPage: String {
        self == .english ? "Open Credit Details in \(UsageBrowser.current.name)" : "在 \(UsageBrowser.current.name) 打开积分明细"
    }

    func libTVWebState(_ state: GeminiSettingsState) -> String {
        switch (self, state) {
        case (.english, .off): "Off. Turn on monitoring to read your LibTV credits."
        case (_, .off): "已关闭。打开监控后才会读取 LibTV 积分。"
        case (.english, .reading): "Reading the LiblibAI credit details page…"
        case (_, .reading): "正在读取 LiblibAI 积分明细页…"
        case (.english, .needsSiteAccess): "\(UsageBrowser.current.name) has not allowed the AUV extension on www.liblib.art."
        case (_, .needsSiteAccess): "\(UsageBrowser.current.name) 还没有允许 AUV 扩展访问 www.liblib.art。"
        case (.english, .needsSignIn): "Sign in at www.liblib.art in \(UsageBrowser.current.name), then sync again."
        case (_, .needsSignIn): "请先在 \(UsageBrowser.current.name) 登录 www.liblib.art，再同步一次。"
        case (.english, .pageUnreadable): "The credit details page opened, but its credits could not be read."
        case (_, .pageUnreadable): "积分明细页打开了，但读不出积分。"
        default: geminiState(state)
        }
    }

    var libTVPlanSize: String { self == .english ? "Monthly Credits" : "每月积分" }
    var libTVPlanSizeAuto: String { self == .english ? "Automatic" : "自动" }

    func libTVPlanChoicePrompt(_ plan: LibTVPlan) -> String {
        let name = plan.name(chinese: self != .english)
        return self == .english
            ? "\(name) comes in more than one size and the page doesn't say which. Pick yours, or AUV works it out at the next reset."
            : "\(name)有几种积分数，页面上看不出是哪种。选一下；不选的话，AUV 会在下次重置时自己看出来。"
    }

    func libTVFullScale(_ scale: Decimal, source: LibTVCreditSettings.Source) -> String {
        let number = Self.credits(scale)
        return switch (self, source) {
        case (.english, .chosen): "Full bar: \(number) a month, as you chose."
        case (_, .chosen): "满格：每月 \(number)，你选的。"
        case (.english, .detected): "Full bar: \(number) a month, worked out at the last reset."
        case (_, .detected): "满格：每月 \(number)，上次重置时自动识别。"
        case (.english, .plan): "Full bar: \(number) a month, your plan's grant."
        case (_, .plan): "满格：每月 \(number)，档位的积分。"
        case (.english, .peak): "Full bar: \(number), the most seen since the last reset, until the plan's size is known."
        case (_, .peak): "满格：\(number)，这期见过的最多积分；知道档位后改用档位的数。"
        }
    }

    // MARK: Spending by project

    var libTVSpendingTitle: String { self == .english ? "Credits by Project" : "按项目的积分" }

    func libTVSpendingCoverage(_ spending: LibTVSpending) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: self == .english ? "en_US" : "zh_CN")
        formatter.dateFormat = self == .english ? "MMM d HH:mm" : "M月d日 HH:mm"
        let span = "\(formatter.string(from: spending.since)) – \(formatter.string(from: spending.until))"
        let all = spending.allRowCount.map { total in
            self == .english ? " of \(total)" : "（共 \(total) 笔）"
        } ?? ""
        return self == .english
            ? "The last \(spending.rowCount) spends\(all), \(span)"
            : "最近 \(spending.rowCount) 笔\(all)，\(span)"
    }

    func libTVSpendingAll(_ spending: LibTVSpending) -> String? {
        guard let total = spending.allCredits else { return nil }
        return self == .english
            ? "All spends: \(Self.credits(total)) credits"
            : "全部消耗：\(Self.credits(total)) 积分"
    }

    var libTVNoProject: String { self == .english ? "No project" : "无项目" }

    func libTVOtherProjects(_ count: Int) -> String {
        self == .english ? "\(count) more projects" : "其他 \(count) 个项目"
    }

    func libTVSpends(_ count: Int) -> String {
        self == .english ? "\(count) \(count == 1 ? "spend" : "spends")" : "\(count) 笔"
    }

    static func credits(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }
}
