import Foundation

extension AppLanguage {
    private func t(_ english: String, _ chinese: String) -> String { self == .english ? english : chinese }

    /// The page, as the card and Settings name the source.
    func webPageSourceName(_ agent: WebPageAgent) -> String {
        switch agent {
        case .grok: t("Grok usage page", "Grok 用量页")
        case .jimeng: t("Jimeng home page", "即梦首页")
        }
    }

    func webPageSourceLabel(_ agent: WebPageAgent) -> String {
        "\(webPageSourceName(agent)) · \(browserHelperName)"
    }

    func webPageQuotaScope(_ agent: WebPageAgent) -> String {
        switch agent {
        case .grok:
            t("The included usage of your Grok plan: one pool, weekly or monthly by plan. Extra usage you buy is not counted.",
              "Grok 套餐自带的用量：只有一个额度，按套餐每周或每月重置。另外购买的用量不算在内。")
        case .jimeng:
            t("The credits left in your Jimeng account. The page shows neither a total nor a reset time.",
              "即梦账户现在剩下的积分。页面上没有总额，也没有重置时间。")
        }
    }

    func webPagePrivacySummary(_ agent: WebPageAgent) -> String {
        let page = "\(agent.site)\(agent.pageURL.path())"
        return switch agent {
        case .grok:
            t("\(UsageBrowser.current.name) opens \(page) in a temporary tab and closes it after reading. Only the used percentage, whether it is weekly or monthly, and the reset time leave the page. Conversations and your account name are never read.",
              "\(UsageBrowser.current.name) 会在临时标签页打开 \(page)，读完即关闭。只带出已用百分比、按周还是按月、重置时间；对话和账号名都不读。")
        case .jimeng:
            t("\(UsageBrowser.current.name) opens \(page) in a temporary tab and closes it after reading. Only the credits left, and whether the account is on the free plan, leave the page. Your works, prompts and account name are never read.",
              "\(UsageBrowser.current.name) 会在临时标签页打开 \(page)，读完即关闭。只带出剩余积分，以及是不是免费用户；作品、提示词和账号名都不读。")
        }
    }

    func webPageOpen(_ agent: WebPageAgent) -> String {
        t("Open \(agent.site) in \(UsageBrowser.current.name)", "在 \(UsageBrowser.current.name) 打开 \(agent.site)")
    }

    func webPageState(_ state: GeminiSettingsState, _ agent: WebPageAgent) -> String {
        let name = agent.productID.displayName(in: self), page = webPageSourceName(agent), site = agent.site
        return switch state {
        case .off: t("Off. Turn on monitoring to read \(name).", "已关闭。打开监控后才会读取\(spaced(name))。")
        case .reading: t("Reading the \(page)…", "正在读取\(spaced(page))…")
        case .needsSiteAccess:
            t("\(UsageBrowser.current.name) has not allowed the AUV extension on \(site).", "\(UsageBrowser.current.name) 还没有允许 AUV 扩展访问 \(site)。")
        case .needsSignIn:
            t("Sign in at \(site) in \(UsageBrowser.current.name), then sync again.", "请先在 \(UsageBrowser.current.name) 登录 \(site)，再同步一次。")
        case .pageUnreadable:
            t("The \(page) opened, but its usage could not be read.", "\(page)打开了，但读不出用量。")
        default: geminiState(state)
        }
    }

    /// A space before a name in Latin letters, none before a Chinese one.
    private func spaced(_ name: String) -> String {
        name.first?.isASCII == true ? " \(name)" : name
    }
}
