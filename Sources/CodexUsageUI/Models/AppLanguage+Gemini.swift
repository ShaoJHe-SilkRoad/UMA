import Foundation

extension AppLanguage {
    var geminiSourceLabel: String {
        self == .english
            ? "Gemini web Usage page · \(browserHelperName)"
            : "Gemini 网页用量页 · \(browserHelperName)"
    }

    /// What the numbers are, and what they are not.
    var geminiQuotaScope: String {
        self == .english
            ? "These are the Gemini App's own limits as gemini.google.com shows them. They are not Antigravity's quota, which Antigravity counts per model group."
            : "这是 gemini.google.com 显示的 Gemini App 自身额度，不是 Antigravity 的配额；Antigravity 按模型组分别计算。"
    }

    var geminiSyncNow: String {
        self == .english ? "Sync Now" : "立即同步"
    }

    var geminiOpenUsagePage: String {
        self == .english ? "Open Usage Page in \(UsageBrowser.current.name)" : "在 \(UsageBrowser.current.name) 打开用量页"
    }

    var geminiDisable: String {
        self == .english ? "Turn Off" : "关闭"
    }

    var geminiSourceTransparency: String {
        self == .english ? "Source and privacy" : "来源与隐私"
    }

    var geminiPrivacySummary: String {
        self == .english
            ? "\(UsageBrowser.current.name) opens gemini.google.com/usage in a temporary tab and closes it after reading. Only the two usage percentages, their reset times and the plan word leave the page. Conversations, their titles and your account name are never read."
            : "\(UsageBrowser.current.name) 会在临时标签页打开 gemini.google.com/usage，读完即关闭。只带出两项用量百分比、各自的重置时间和套餐名；不读取任何对话、对话标题或账号名。"
    }


    func geminiState(_ state: GeminiSettingsState) -> String {
        switch (self, state) {
        case (.english, .off): "Off. Turn on monitoring to read gemini.google.com/usage."
        case (_, .off): "已关闭。打开监控后才会读取 gemini.google.com/usage。"
        case (.english, .reading): "Reading the Gemini Usage page…"
        case (_, .reading): "正在读取 Gemini 用量页…"
        case let (.english, .fresh(date)): "Up to date · \(Self.geminiTime(date, english: true))"
        case let (_, .fresh(date)): "已是最新 · \(Self.geminiTime(date, english: false))"
        case let (.english, .cached(date)): "Last read \(Self.geminiTime(date, english: true)); the latest read failed"
        case let (_, .cached(date)): "上次读取于 \(Self.geminiTime(date, english: false))；最近一次读取失败"
        case let (.english, .stale(date)): "Out of date · last read \(Self.geminiTime(date, english: true))"
        case let (_, .stale(date)): "已过期 · 上次读取于 \(Self.geminiTime(date, english: false))"
        case (.english, .needsSiteAccess): "\(UsageBrowser.current.name) has not allowed the AUV extension on gemini.google.com."
        case (_, .needsSiteAccess): "\(UsageBrowser.current.name) 还没有允许 AUV 扩展访问 gemini.google.com。"
        case (.english, .needsSignIn): "Sign in to Gemini in \(UsageBrowser.current.name), then sync again."
        case (_, .needsSignIn): "请先在 \(UsageBrowser.current.name) 登录 Gemini，再同步一次。"
        case (.english, .bridgeUnavailable): "The AUV extension in \(UsageBrowser.current.name) is not answering. The fix is at the top of this window."
        case (_, .bridgeUnavailable): "\(UsageBrowser.current.name) 里的 AUV 扩展没有回应，修复方法在窗口顶部。"
        case (.english, .versionMismatch): "The AUV extension in \(UsageBrowser.current.name) is an older release. The fix is at the top of this window."
        case (_, .versionMismatch): "\(UsageBrowser.current.name) 里的 AUV 扩展是旧版本，修复方法在窗口顶部。"
        case (.english, .pageUnreadable): "The Usage page opened, but its usage could not be read."
        case (_, .pageUnreadable): "用量页打开了，但读不出用量。"
        case (.english, .failed): "The last read did not finish. AUV will try again."
        case (_, .failed): "上次读取没有完成，AUV 会再试。"
        }
    }

    private static func geminiTime(_ date: Date, english: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: english ? "en_US" : "zh_CN")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
