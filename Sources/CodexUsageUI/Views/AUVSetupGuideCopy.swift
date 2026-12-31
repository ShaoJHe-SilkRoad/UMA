import Foundation

/// Everything the setup guide says: what to do and nothing else, with the
/// names a person really sees on their screen.
@MainActor
struct AUVSetupCopy {
    let language: AppLanguage
    var browser: UsageBrowser = .safari

    /// The folder of the Chrome copy that came with AUV.
    static let extensionName = "AUV Browser Companion"
    /// The same in every language, so it is what Safari's list shows.
    static let safariExtensionName = "AUV"

    func t(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }

    static func site(_ agent: ProviderProductID) -> String {
        switch agent {
        case .claude: "claude.ai"
        case .codex, .antigravity: ""
        default: SafariHelperHealth.Agent.allCases.first { $0.product == agent }?.site ?? ""
        }
    }

    /// The name in the row of steps.
    func name(_ page: AUVSetupPage) -> String {
        switch page {
        case .choose: t("Agents", "选择")
        case .privacy: t("Privacy", "隐私")
        case .look: t("Look", "外观")
        case .browser: t("Browser", "浏览器")
        case .sites: t("Sites", "网站")
        case .done: t("Done", "完成")
        }
    }

    func title(_ page: AUVSetupPage, _ state: AUVSetupBrowserState) -> String {
        switch page {
        case .choose: t("Choose Your Agents", "选择智能体")
        case .privacy: t("Privacy and Terms", "隐私与使用声明")
        case .look: t("Choose a Look", "选择外观")
        case .browser: title(state)
        case .sites: t("Checking Usage", "检测用量")
        case .done: t("All Set", "设置完成")
        }
    }
    var browserLater: String { t("The Browser Isn't Set Up Yet", "浏览器尚未设置") }

    private func title(_ state: AUVSetupBrowserState) -> String {
        switch state {
        case .preparing: t("Getting Ready", "正在准备")
        case .stuck: t("This Is Taking Too Long", "准备超时")
        case .helperFailed: t("Couldn't Install", "安装失败")
        case .moveToApplications: t("Move AUV to Applications", "请移动 AUV")
        case .chromeMissing: t("Chrome Not Found", "未找到 Chrome")
        case .turnOn: browser == .safari ? t("Turn On AUV in Safari", "在 Safari 中勾选 AUV") : t("Add AUV to Chrome", "添加到 Chrome")
        case .reopen: t("Reopen \(browser.name)", "重新打开 \(browser.name)")
        case .reinstall: t("Safari Can't Find AUV", "Safari 未找到 AUV")
        case .ready: t("AUV Works in \(browser.name)", "AUV 已在 \(browser.name) 中启用")
        }
    }

    /// What the person has to do that neither the title nor the button says.
    func lines(_ state: AUVSetupBrowserState) -> [String] {
        switch state {
        case .preparing, .ready, .stuck, .chromeMissing, .reinstall: []
        case let .helperFailed(error):
            [browser == .chrome ? t("AUV couldn't put its files for Chrome in place.", "无法放置 Chrome 所需的文件。")
                : ClaudeSafariBridgeCopy.failed(error, language: language).1]
        case .moveToApplications:
            [t("Quit AUV", "退出 AUV"), t("Drag AUV into Applications", "将 AUV 拖入“应用程序”"), t("Open it from there", "从“应用程序”打开")]
        case .turnOn where browser == .safari: []
        case .turnOn: [t("Click “Add to Chrome”", "点“添加至 Chrome”"), t("Click “Add extension”", "点“添加扩展程序”")]
        case .reopen: [t("Save what you are writing on web pages first.", "请先保存网页中未提交的内容。")]
        }
    }

    /// On the sites' page, while one isn't allowed yet.
    var allowLines: [String] {
        browser == .safari
            ? [t("In Safari, click “Edit Websites…”", "在 Safari 中点“编辑网站…”"), t("Change “Ask” to “Allow”", "将“询问”改为“允许”")]
            : [t("Allow these sites on Chrome's extensions page", "在 Chrome 的扩展页允许这些网站")]
    }

    var didNotQuit: String {
        t("\(browser.name) didn't quit. Answer what it asks, then try again.", "\(browser.name) 没有退出。请先处理它的提示，再点一次。")
    }

    var reopening: String { t("Reopening \(browser.name)…", "正在重新打开 \(browser.name)…") }

    func button(_ page: AUVSetupPage, _ state: AUVSetupBrowserState, asksThePerson: Bool = false) -> String? {
        switch page {
        case .choose, .look: t("Continue", "继续")
        case .privacy: t("Agree and Continue", "同意并继续")
        case .sites, .done: t("Start Using AUV", "开始使用")
        case .browser:
            switch state {
            case .preparing, .moveToApplications: nil
            case .stuck, .helperFailed: t("Try Again", "再试一次")
            case .chromeMissing: t("Use Safari", "改用 Safari")
            case .turnOn where asksThePerson: t("It's Ticked", "已勾选，继续")
            case .turnOn: browser == .safari ? openSettings : t("Open the Page Again", "重新打开页面")
            case .reopen: t("Reopen \(browser.name)", "重新打开 \(browser.name)")
            case .reinstall: t("Install Again", "重新安装")
            case .ready: t("Continue", "继续")
            }
        }
    }

    var tryAgain: String { t("Try Again", "重试") }
    var goBack: String { t("Back", "返回") }
    var later: String { t("Later", "以后再设置") }
    var disagree: String { t("Disagree and Quit", "不同意并退出") }
    var startOver: String { t("Start Over", "从头开始") }

    /// At the top of the check.
    var refresh: String { t("Refresh All", "刷新") }
    /// As AUV itself opens.
    var greeting: String { t("Enjoy!", "您吉祥") }

    var openSettings: String { t("Open Safari Extensions", "打开 Safari 扩展设置") }
    var somethingWrong: String { t("Need help?", "遇到问题？") }

    /// Under "Need help?": the few things that really go wrong.
    func help(_ page: AUVSetupPage, _ state: AUVSetupBrowserState) -> [String] {
        guard page == .browser, state == .turnOn else { return [] }
        return browser == .safari
            ? [t("AUV isn't in the list: quit Safari with ⌘Q, then click “\(openSettings)”.", "列表中没有 AUV：按 ⌘Q 退出 Safari，再点“\(openSettings)”。"),
               t("Safari reports interference: quit screen recording, remote control and mouse tools.", "提示有 App 干扰点按：请退出录屏、远程控制和鼠标工具。")]
            : [t("The store won't open: turn on Developer mode on Chrome's extensions page and drag in the folder “\(AUVSetupCopy.extensionName)”.",
                 "商店无法打开：在扩展页打开“开发者模式”，将文件夹“\(AUVSetupCopy.extensionName)”拖入。")]
    }

    // The first page.
    var browserQuestion: String { t("Browser", "浏览器") }

    func look(_ look: AUVLook) -> String {
        switch look {
        case .standard: t("Standard", "标准")
        case .wabiSabi: t("Wabi-sabi", "侘寂")
        case .brutalist: t("Brutalist", "粗野主义")
        }
    }

    // The check.
    func found(_ state: AUVSetupFacts.Site) -> String {
        switch state {
        case .waiting, .read: ""
        case .needsAccess: t("Not allowed", "未允许")
        case .needsSignIn: t("Not signed in", "未登录")
        case .later: t("No figures", "未读到")
        }
    }
    func remedy(_ state: AUVSetupFacts.Site) -> String? {
        switch state {
        case .waiting, .read: nil
        case .needsAccess: t("Allow", "去允许")
        case .needsSignIn: t("Sign In", "登录")
        case .later: t("Open Page", "打开网页")
        }
    }

    var windowTitle: String { t("Set Up AUV", "设置 AUV") }
    var unfinished: String { t("AUV isn't set up yet", "AUV 尚未设置完成") }
    var goOn: String { t("Continue", "继续设置") }
    var stepByStep: String { t("Set Up Step by Step", "逐步设置") }
}
