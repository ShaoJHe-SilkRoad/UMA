import AppKit
import ClaudeBrowserBridgeProtocol
import SwiftUI

/// The words about reading through Chrome, in one place.
struct ChromeSetupCopy {
    let language: AppLanguage

    func t(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }

    func title(_ step: UsageBrowserModel.ChromeStep, inStore: Bool = false) -> String {
        switch step {
        case .connect: t("1. Connect AUV to Chrome", "1. 连接 AUV 和 Chrome")
        case .loadExtension:
            inStore ? t("2. Add the extension to Chrome", "2. 把扩展添加到 Chrome")
                : t("2. Load the extension in Chrome", "2. 在 Chrome 里加载扩展")
        case .signIn: t("3. Sign in to the sites in Chrome", "3. 在 Chrome 里登录网站")
        }
    }

    func connectProblem(_ setup: UsageBrowserModel.ChromeSetup) -> String {
        if !setup.chromeInstalled {
            return t("Google Chrome isn't on this Mac. Install it, then come back.", "这台 Mac 上没有 Google Chrome。请先安装，再回到这里。")
        }
        switch setup.failure {
        case .appNotInApplications:
            return t("Drag AUV into Applications and open it again first.", "请先把 AUV 拖进“应用程序”，再重新打开。")
        case .notBundled:
            return t("This copy of AUV carries no Chrome extension.", "这份 AUV 里没有 Chrome 扩展。")
        case .copyFailed, nil:
            return t("AUV couldn't put its files for Chrome in place.", "AUV 没能放好给 Chrome 用的文件。")
        }
    }

    func addMessage(_ setup: UsageBrowserModel.ChromeSetup) -> String {
        guard setup.connectedBefore else {
            return t("The button opens its page in the Chrome Web Store. Choose “Add to Chrome” there. You can also load the copy that came with AUV by hand.",
                     "点按钮会打开 Chrome 应用商店里的页面，在那里点“添加至 Chrome”。也可以手动加载 AUV 自带的扩展。")
        }
        return t(
            "The extension isn't answering. On Chrome's extensions page, check that it is switched on. If it is gone, add it again.",
            "扩展没有回应。请在 Chrome 的扩展页确认它的开关是打开的；如果不见了，就再添加一次。"
        )
    }

    func loadMessage(_ setup: UsageBrowserModel.ChromeSetup) -> String {
        let name = ChromeBridgeContract.extensionFolderName
        guard setup.connectedBefore else {
            return t(
                "The button opens Chrome's extensions page and shows the folder “\(name)” in the Finder. On the page, turn on Developer mode at the top right, then drag the folder onto the page.",
                "点按钮后，Chrome 会打开扩展页，访达会显示文件夹“\(name)”。先在扩展页右上角打开“开发者模式”，再把这个文件夹拖进页面。"
            )
        }
        return t(
            "The extension isn't answering. On Chrome's extensions page, check that “\(name)” is listed and switched on. If it is gone, drag the folder onto the page again.",
            "扩展没有回应。请在 Chrome 的扩展页确认“\(name)”还在，并且开关是打开的；如果不见了，就把文件夹再拖进去一次。"
        )
    }

    var openBoth: String { t("Open Page and Folder", "打开扩展页和文件夹") }
    var openStore: String { t("Open Chrome Web Store", "打开 Chrome 应用商店") }
    var tryAgain: String { t("Try Again", "再试一次") }
}

/// The three steps to read through Chrome, each ticked once done. Only the step
/// to take now is explained and has a button.
struct ChromeSetupChecklist: View {
    @ObservedObject var model: UsageBrowserModel
    let language: AppLanguage

    private var copy: ChromeSetupCopy { ChromeSetupCopy(language: language) }

    var body: some View {
        let next = Self.nextStep(model.chrome, sites: model.sites())
        VStack(alignment: .leading, spacing: 12) {
            row(.connect, next: next) {
                Text(copy.connectProblem(model.chrome)).modifier(Explanation())
                if model.chrome.failure != .notBundled {
                    Button(copy.tryAgain) { model.connectChrome() }.controlSize(.small)
                }
            }
            row(.loadExtension, next: next) {
                if model.storePage != nil {
                    Text(copy.addMessage(model.chrome)).modifier(Explanation())
                } else {
                    Text(copy.loadMessage(model.chrome)).modifier(Explanation())
                }
                HStack(spacing: 8) {
                    if model.storePage != nil {
                        Button(copy.openStore) { model.openStorePage() }
                            .accessibilityIdentifier("auv.browser.chrome.open-store")
                    }
                    Button(copy.openBoth) { model.openExtensionsPageAndFolder() }
                        .accessibilityIdentifier("auv.browser.chrome.open-extensions")
                }
                .controlSize(.small)
            }
            row(.signIn, next: next) { EmptyView() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("auv.browser.chrome.steps")
        // After the view update it appears in, which may not publish changes.
        .task { model.refresh() }
    }

    static func nextStep(
        _ setup: UsageBrowserModel.ChromeSetup, sites: [UsageBrowserModel.Site]
    ) -> UsageBrowserModel.ChromeStep? {
        if !setup.chromeInstalled || !setup.prepared { return .connect }
        if !setup.extensionLoaded { return .loadExtension }
        return !sites.isEmpty && sites.allSatisfy { $0.signIn == .signedIn } ? nil : .signIn
    }

    private func row<Content: View>(
        _ step: UsageBrowserModel.ChromeStep,
        next: UsageBrowserModel.ChromeStep?,
        @ViewBuilder detail: () -> Content
    ) -> some View {
        let done = next.map { step.rawValue < $0.rawValue } ?? true
        let isNext = step == next
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : (isNext ? "arrow.right.circle.fill" : "circle"))
                .foregroundStyle(done ? Color.green : (isNext ? Color.accentColor : Color.secondary))
                .accessibilityLabel(done ? copy.t("Done", "已完成") : copy.t("Not done", "未完成"))
            VStack(alignment: .leading, spacing: 6) {
                Text(copy.title(step, inStore: model.storePage != nil))
                    .font(AUVType.label)
                    .foregroundStyle(done || isNext ? .primary : .secondary)
                if isNext { detail() }
            }
            Spacer(minLength: 0)
        }
    }

    fileprivate struct Explanation: ViewModifier {
        func body(content: Content) -> some View {
            content.font(AUVType.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Settings › Browser: the one choice of browser for every agent read from a
/// web page, AUV's helper in it, and the sites.
struct UsageBrowserPane: View {
    @ObservedObject var model: UsageBrowserModel
    let language: AppLanguage

    private var copy: ChromeSetupCopy { ChromeSetupCopy(language: language) }

    var body: some View {
        let sites = model.sites()
        SettingsPaneSection(
            title: copy.t("Reading Usage", "读取用量"),
            footer: Self.footer(model.browser, language: language)
        ) {
            if model.offersChrome {
                Picker(
                    copy.t("Browser", "浏览器"),
                    selection: Binding(get: { model.browser }, set: model.choose)
                ) {
                    ForEach(UsageBrowser.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .auvSegmentedStyle()
                .accessibilityIdentifier("uma.settings.browser.choice")
            } else {
                LabeledContent(copy.t("Browser", "浏览器"), value: model.browser.name)
            }
            if let guide = AUVSetupGuide.current {
                Button(AUVSetupCopy(language: language).stepByStep, action: guide.show)
                    .controlSize(.small)
                    .accessibilityIdentifier("uma.settings.browser.guide")
            }
        }
        // After the view update it appears in, which may not publish changes.
        .task { model.refresh() }
        switch model.browser {
        case .chrome:
            SettingsPaneSection(title: copy.t("Chrome Extension", "Chrome 扩展")) { chromeRows }
        case .safari:
            if let claude = model.claude, claude.managesSafariBridge {
                SettingsPaneSection(title: copy.t("Safari Bridge", "Safari 助手")) {
                    SafariBridgeStatusRows(model: claude, language: language)
                    Button(copy.t("Open Safari Extension Settings", "打开 Safari 扩展设置"), action: claude.openSafariExtensionSettings)
                        .controlSize(.small)
                }
            }
        }
        if model.browser == .safari || model.chrome.isSetUp {
            SettingsPaneSection(
                title: copy.t("Sites", "网站"),
                footer: copy.t(
                    "Sign in to each site once, in \(model.browser.name).",
                    "每个网站在 \(model.browser.name) 里登录一次就行。"
                )
            ) {
                if sites.isEmpty {
                    Text(copy.t("No agent read from a web page is turned on. Turn them on in Agents.",
                                "还没有打开从网页读取用量的智能体，可以在“智能体”里打开。"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sites) { site in siteRow(site) }
                    Button(copy.t("Read Usage Now", "立即读取用量")) { model.refreshAll() }
                        .controlSize(.small)
                        .accessibilityIdentifier("uma.settings.browser.read")
                }
            }
        }
    }

    @ViewBuilder private var chromeRows: some View {
        if model.chrome.isSetUp {
            LabeledContent(copy.t("Status", "状态")) {
                HStack(spacing: 6) {
                    Circle().fill(model.chrome.connected ? Color.green : Color.secondary.opacity(0.6))
                        .frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(SafariBridgeSettingsSection.chromeStatusText(model.chrome, language: language))
                }
            }
            .accessibilityIdentifier("uma.settings.browser.status")
            let version = model.chrome.extensionVersion ?? ChromeBridgeContract.companionVersion
            LabeledContent(copy.t("Extension \(version)", "扩展 \(version)")) {
                HStack(spacing: 8) {
                    Button(copy.t("Show Folder", "显示文件夹"), action: model.revealExtensionFolder)
                    Button(copy.t("Open Extensions Page", "打开扩展页"), action: model.openExtensionsPage)
                }
                .controlSize(.small)
            }
        } else {
            ChromeSetupChecklist(model: model, language: language)
        }
    }

    private func siteRow(_ site: UsageBrowserModel.Site) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                switch site.signIn {
                case .signedIn:
                    Label(copy.t("Signed in", "已登录"), systemImage: "checkmark").foregroundStyle(.secondary)
                case .signedOut:
                    Text(copy.t("Signed out", "未登录")).foregroundStyle(.orange)
                    Button(copy.t("Sign In", "去登录")) { model.openSite(site) }.controlSize(.small)
                case .unknown:
                    Button(copy.t("Open", "打开")) { model.openSite(site) }.controlSize(.small)
                }
            }
        } label: {
            Text(site.agent.displayName(in: language))
            Text(site.page.host() ?? "")
        }
    }

    static func footer(_ browser: UsageBrowser, language: AppLanguage) -> String {
        let copy = ChromeSetupCopy(language: language)
        let one = copy.t(
            "Every agent read from a web page is read through this browser, never through both.",
            "从网页读取用量的智能体都用这个浏览器读，不会两个都读。"
        )
        guard browser == .chrome else { return one }
        return one + copy.t(
            " AUV opens the usage page in a background tab, reads only the usage, and closes that tab. It never reads your own tabs, cookies or passwords.",
            "AUV 在后台标签页打开用量页，只读用量，读完就关掉这个标签页；不读您自己的标签页、Cookie 或密码。"
        )
    }
}

/// The notice at the top of the main window while Chrome is chosen but cannot
/// be read through. The Safari one is `SafariBridgeNoticeView`.
public struct ChromeNoticeView: View {
    @ObservedObject private var model: UsageBrowserModel
    @ObservedObject private var health: SafariHelperHealth
    private let language: AppLanguage
    @State private var showsSteps = false

    public init(language: AppLanguage) {
        self.init(model: .shared, health: .shared, language: language)
    }

    init(model: UsageBrowserModel, health: SafariHelperHealth, language: AppLanguage) {
        self.model = model
        self.health = health
        self.language = language
    }

    enum Notice: Equatable {
        case setUp(UsageBrowserModel.ChromeStep)
        case extensionSilent
        case allowSites([String])
    }

    static func notice(
        browser: UsageBrowser,
        setup: UsageBrowserModel.ChromeSetup,
        readsAnything: Bool,
        blockedSites: [String]
    ) -> Notice? {
        guard browser == .chrome, readsAnything else { return nil }
        if !setup.chromeInstalled || !setup.prepared { return .setUp(.connect) }
        if !setup.connectedBefore { return .setUp(.loadExtension) }
        // Chrome that has just opened gets a moment for its extension.
        if setup.silent { return .extensionSilent }
        return blockedSites.isEmpty ? nil : .allowSites(blockedSites)
    }

    private var copy: ChromeSetupCopy { ChromeSetupCopy(language: language) }

    public var body: some View {
        Group {
            if let notice = Self.notice(
                browser: model.browser, setup: model.chrome, readsAnything: !model.sites().isEmpty,
                blockedSites: health.agents(with: .siteAccess).map(\.site)
            ) {
                card(notice)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(UMAVisualStyle.surface)
                    .overlay(alignment: .bottom) { Rectangle().fill(UMAVisualStyle.separator).frame(height: 0.5) }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("auv.main.chrome-notice")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }

    private func card(_ notice: Notice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Color.orange)
                    .padding(.top, 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(notice)).font(AUVType.label)
                    Text(detail(notice)).font(AUVType.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                switch notice {
                case .setUp:
                    Button(showsSteps ? copy.t("Hide Steps", "收起步骤") : copy.t("Show Steps", "查看步骤")) {
                        showsSteps.toggle()
                    }
                case .extensionSilent, .allowSites:
                    Button(copy.t("Open Extensions Page", "打开扩展页")) { model.openExtensionsPage() }
                }
            }
            if showsSteps, case .setUp = notice {
                ChromeSetupChecklist(model: model, language: language).padding(.leading, 26)
            }
        }
    }

    private func title(_ notice: Notice) -> String {
        switch notice {
        case .setUp: copy.t("Chrome isn't set up for AUV yet", "Chrome 还没有设置好")
        case .extensionSilent: copy.t("AUV's extension in Chrome isn't answering", "Chrome 里的 AUV 扩展没有回应")
        case .allowSites: copy.t("Chrome hasn't allowed AUV's extension on the sites", "Chrome 还没允许 AUV 扩展访问网站")
        }
    }

    private func detail(_ notice: Notice) -> String {
        let name = ChromeBridgeContract.extensionFolderName
        return switch notice {
        case .setUp:
            copy.t("Usage from web pages waits until the steps are done.", "做完设置步骤之前，网页里的用量读不到。")
        case .extensionSilent:
            copy.t("Check that “\(name)” is still listed there and switched on.", "请确认“\(name)”还在列表里，并且开关是打开的。")
        case let .allowSites(sites):
            copy.t(
                "Open Details of “\(name)” and allow \(sites.joined(separator: ", ")) under Site access.",
                "点“\(name)”的“详情”，在“网站访问权限”里允许 \(sites.joined(separator: "、"))。"
            )
        }
    }
}
