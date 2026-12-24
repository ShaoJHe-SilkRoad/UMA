import Foundation

extension AppLanguage {
    var workBuddyWebSourceLabel: String {
        self == .english
            ? "WorkBuddy plans and credits page · \(browserHelperName)"
            : "WorkBuddy 套餐与积分页 · \(browserHelperName)"
    }

    /// What the two bands are.
    var workBuddyWebQuotaScope: String {
        self == .english
            ? "WorkBuddy and CodeBuddy share one account and one credit pool. The card shows every credit you can spend now, including purchased and reward credits, and when your plan's credits are next topped up."
            : "WorkBuddy 与 CodeBuddy 共用一个账号和积分池。卡片显示你现在能用的全部积分（含购买积分和奖励积分），以及套餐积分下次刷新的时间。"
    }

    var workBuddyWebPrivacySummary: String {
        self == .english
            ? "\(UsageBrowser.current.name) opens www.workbuddy.cn/profile/plans-usage in a temporary tab and closes it after reading. Only the credit counts, their percentages, the monthly refresh time and the plan word leave the page. Your account name, tasks, orders and reward titles are never read."
            : "\(UsageBrowser.current.name) 会在临时标签页打开 www.workbuddy.cn/profile/plans-usage，读完即关闭。只带出积分数、对应百分比、每月刷新时间和套餐名；不读取账号名、任务、订单或奖励积分的名称。"
    }


    /// The source a WorkBuddy card's figures come from, on the agent page.
    var webCreditsPageSourceName: String {
        self == .english ? "WorkBuddy plans and credits page" : "WorkBuddy 套餐与积分页"
    }

    var workBuddyWebOpenPage: String {
        self == .english ? "Open Credits Page in \(UsageBrowser.current.name)" : "在 \(UsageBrowser.current.name) 打开积分页"
    }

    func workBuddyWebState(_ state: GeminiSettingsState) -> String {
        switch (self, state) {
        case (.english, .off): "Off. Turn on monitoring to read your WorkBuddy credits."
        case (_, .off): "已关闭。打开监控后才会读取 WorkBuddy 积分。"
        case (.english, .reading): "Reading the WorkBuddy credits page…"
        case (_, .reading): "正在读取 WorkBuddy 积分页…"
        case (.english, .needsSiteAccess): "\(UsageBrowser.current.name) has not allowed the AUV extension on www.workbuddy.cn."
        case (_, .needsSiteAccess): "\(UsageBrowser.current.name) 还没有允许 AUV 扩展访问 www.workbuddy.cn。"
        case (.english, .needsSignIn): "Sign in to WorkBuddy at www.workbuddy.cn in \(UsageBrowser.current.name), then sync again."
        case (_, .needsSignIn): "请先在 \(UsageBrowser.current.name) 登录 www.workbuddy.cn，再同步一次。"
        case (.english, .pageUnreadable): "The credits page opened, but its credits could not be read."
        case (_, .pageUnreadable): "积分页打开了，但读不出积分。"
        default: geminiState(state)
        }
    }
}
