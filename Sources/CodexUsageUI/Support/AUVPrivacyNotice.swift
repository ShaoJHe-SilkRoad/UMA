import SwiftUI

/// The short form of what AUV reads, keeps and answers for. The person agrees
/// to it before anything is turned on; Settings shows it again.
@MainActor
struct AUVPrivacyNotice {
    struct Section: Identifiable {
        let title: String
        let lines: [String]
        var id: String { title }
    }

    let language: AppLanguage

    private func t(_ english: String, _ chinese: String) -> String { language == .simplifiedChinese ? chinese : english }

    var effective: String { t("Effective 30 December 2026", "2026 年 12 月 30 日起生效") }

    var sections: [Section] {
        [
            Section(title: t("What AUV reads", "读取的内容"), lines: [
                t("For the agents you choose: the usage or credits left, the plan's name and the reset time.", "您所选智能体的剩余用量或积分、套餐名称和重置时间。"),
                t("For LibTV: also each project's name and the credits it spent.", "LibTV：另读取各项目的名称和消耗的积分。"),
                t("From the AI tools on this Mac: account status, usage summaries and session metadata.", "本机 AI 工具提供的账户状态、用量摘要和会话元数据。"),
            ]),
            Section(title: t("What AUV does not read", "不读取的内容"), lines: [
                t("Chats, prompts, passwords, cookies, sign-in tokens and browsing history.", "聊天内容、提示词、密码、Cookie、登录令牌和浏览记录。"),
            ]),
            Section(title: t("Where data is kept", "数据的保存与传输"), lines: [
                t("On this Mac. AUV has no server; the developer receives none of your data. No analytics, advertising or tracking.",
                  "数据保存在这台 Mac 上。AUV 没有服务器，开发者不会收到您的数据；不做统计分析，不投广告，不追踪。"),
            ] + AUVEdition.moreStorage(t) + [
                t("To look for and download updates, AUV connects to \(AUVEdition.releaseHostName), which sees your IP address. You can turn this off in Settings › Software Update.",
                  "检查和下载更新时，AUV 会连接 \(AUVEdition.releaseHostName)，对方可以看到您的 IP 地址。可在“设置 › 软件更新”中关闭自动检查。"),
            ]),
            Section(title: t("Permissions", "权限说明"), lines: [
                t("Browser extension: opens the usage pages of the websites you allow, reads the usage and closes them.", "浏览器扩展：在您允许的网站上打开用量页，读取用量后关闭。"),
                t("Notifications, launch at login and drive features: only when you turn them on. macOS asks for passwords itself.", "通知、登录时启动和硬盘功能：仅在您打开后使用；密码由 macOS 直接向您询问。"),
                t("You can withdraw any permission at any time in the browser, System Settings or AUV.", "您可以随时在浏览器、系统设置或 AUV 中撤回任何权限。"),
            ]),
            Section(title: t("Disclaimer", "免责声明"), lines: [
                t("AUV is an independent tool. It is not affiliated with, endorsed by or supported by the providers of the AI services shown. Names and logos belong to their owners.",
                  "AUV 是独立开发的工具，与所显示的各 AI 服务商没有隶属、合作或背书关系。名称和标志归各自权利人所有。"),
                t("Figures may be late, missing or wrong. The service's own page is authoritative. You remain responsible for following each service's terms.",
                  "用量数据可能延迟、缺失或有误，请以各服务的官方页面为准。您需自行遵守各服务的使用条款。"),
                t("AUV is provided “as is”, without warranties of any kind. To the extent the law allows, the developer is not liable for losses from using or being unable to use it.",
                  "AUV 按“现状”提供，不作任何明示或默示的保证。在法律允许的范围内，开发者不对因使用或无法使用 AUV 造成的损失承担责任。"),
                t("Rights the law gives you that cannot be excluded are not affected.", "法律赋予您且不得排除的权利不受影响。"),
            ]),
            Section(title: t("What this covers", "适用范围"), lines: [
                t("Only copies obtained from: ", "仅适用于从以下官方渠道取得的 AUV：")
                    + ([t("the official GitHub (github.com/ShaoJHe-SilkRoad/UMA)", "官方 GitHub（github.com/ShaoJHe-SilkRoad/UMA）"),
                        t("the official website (shaotinghe.com)", "官方网站（shaotinghe.com）"),
                        t("AUV Browser Companion in the Chrome Web Store", "Chrome 应用商店中的 AUV Browser Companion")]
                       + AUVEdition.moreSources(t)).joined(separator: t("; ", "；")) + t(".", "。"),
                t("No third party is authorised to distribute AUV. Copies forwarded by others, attachments and installers found on the web, and unofficial or community-modified versions are not covered, and the developer cannot vouch for their content or safety.",
                  "开发者未授权任何第三方分发 AUV。他人转发的文件、网页上流通的附件和安装包、非官方或社区改动的版本不适用本声明，开发者无法保证其内容与安全。"),
                t("Genuine copies of AUV for Mac are signed by SHAOTING HE (C6TUZVJ6SJ) and notarized by Apple.", "正版 AUV Mac 版由 SHAOTING HE（C6TUZVJ6SJ）签名，并经 Apple 公证。"),
            ]),
            Section(title: t("Consent and contact", "同意与联系"), lines: [
                t("By choosing “Agree and Continue” you confirm that you have read and accept this notice. If you do not agree, please quit and delete AUV.",
                  "点“同意并继续”，即表示您已阅读并同意本声明。如不同意，请退出并删除 AUV。"),
                t("Full privacy policy: shaotinghe.com/auv/privacy. Contact: Locutus1207@outlook.com", "完整隐私政策：shaotinghe.com/auv/privacy。联系方式：Locutus1207@outlook.com"),
            ]),
        ]
    }
}

/// The notice, to scroll through.
struct AUVPrivacyNoticeText: View {
    let language: AppLanguage

    var body: some View {
        let notice = AUVPrivacyNotice(language: language)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(notice.effective).font(AUVLookType.text(11)).foregroundStyle(.secondary)
                ForEach(notice.sections) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section.title).font(AUVLookType.text(13, strong: true)).accessibilityAddTraits(.isHeader)
                        ForEach(section.lines, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(verbatim: "•").accessibilityHidden(true)
                                Text(line).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            }
                            .font(AUVLookType.text(12))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 10)
        }
        .accessibilityIdentifier("auv.privacy.notice")
    }
}

/// The notice in a sheet, from Settings.
struct AUVPrivacyNoticeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AUVSetupCopy(language: language).title(.privacy, .preparing)).font(AUVLookType.heading(20, standard: AUVType.title))
            AUVPrivacyNoticeText(language: language)
            HStack {
                Spacer()
                Button(language == .simplifiedChinese ? "关闭" : "Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460, height: 520)
    }
}
