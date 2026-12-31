import AppKit
import SwiftUI

/// The notice at the top of the main window when reading through Safari
/// (Claude, Gemini, WorkBuddy) is stuck. It says what is wrong in plain words,
/// has the one button that fixes it where AUV can, and, under "Still not
/// working?", every step to do by hand, including the cases AUV cannot fix
/// (a copy that will not delete, two extensions in Safari, a missing tick).
///
/// AUV fixes the helper itself where it can: a copy of the wrong build is
/// replaced and a missing one is put back without asking. Only what macOS
/// leaves to the person is asked for: ticking the extension and allowing the
/// sites. Safari picks up a new extension the next time it opens, so it is
/// never quit for the person unless they choose to.
public struct SafariBridgeNoticeView: View {
    @ObservedObject private var model: ClaudeBrowserSettingsModel
    /// What Gemini's and WorkBuddy's reads found, so the notice speaks for
    /// every agent read through Safari, not only Claude.
    @ObservedObject private var health: SafariHelperHealth
    private let language: AppLanguage
    private let refreshAll: @MainActor () -> Void
    @State private var dismissedUpdate: Date?
    @State private var safariRestarted = false
    @State private var showsSteps = false

    public init(model: ClaudeBrowserSettingsModel, language: AppLanguage,
                health: SafariHelperHealth = .shared,
                refreshAll: @escaping @MainActor () -> Void = {}) {
        self.model = model
        self.health = health
        self.language = language
        self.refreshAll = refreshAll
    }

    enum Notice: Equatable {
        /// AUV is installing, updating or putting the helper back.
        case working(restoring: Bool)
        case install
        case update(installed: String, needed: String)
        case repair
        case failed(ClaudeSafariBridgeInstallError)
        /// The extension is off in Safari; `restored` when AUV just put the
        /// helper back, which is why Safari turned it off.
        case turnOnExtension(restored: Bool)
        /// The helper is installed, but Safari does not list its extension.
        case notFoundInSafari
        case allowSites
        /// The helper was updated, and Safari still runs the extension it
        /// loaded before; it changes over the next time Safari opens.
        case oldExtensionRunning
        case extensionSilent
    }

    public var body: some View {
        Group {
            if let notice {
                card(notice)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(UMAVisualStyle.surface)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(UMAVisualStyle.separator).frame(height: 0.5)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("auv.main.safari-bridge-notice")
            }
        }
        .onAppear(perform: refresh)
        .onReceive(Self.fileCheck) { _ in model.recheckSafariBridgeFiles() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            safariRestarted = Self.safariRestarted(since: model.safariBridgeInstalledAt)
        }
    }

    /// The helper can be removed in the Finder while this window is open.
    private static let fileCheck = Timer.publish(every: 5, tolerance: 2, on: .main, in: .common).autoconnect()

    var notice: Notice? {
        Self.notice(
            status: model.safariBridgeNoticeStatus,
            manages: model.managesSafariBridge,
            usesSafari: model.consentGranted || model.safariBridgeWanted || health.anyAgentReads,
            versions: model.safariBridgeVersions,
            working: model.safariBridgeInstalling,
            failure: model.safariBridgeFailure,
            restoredRecently: model.safariBridgeRestoredAt.map { Date().timeIntervalSince($0) < 86_400 } ?? false,
            safariRestarted: safariRestarted,
            dismissedOldExtension: dismissedUpdate != nil && dismissedUpdate == model.safariBridgeInstalledAt,
            companionOutdated: model.safariCompanionNeedsAttention || health.has(.oldExtension),
            extensionOff: model.safariExtensionTurnedOff,
            extensionStateUnknown: model.safariExtensionState == .unknown,
            extensionNotFound: model.safariExtensionNotFound,
            siteAccessNeeded: model.safariSiteAccessNeeded || health.has(.siteAccess),
            companionSilent: model.safariCompanionSilent || health.has(.extensionSilent)
        )
    }

    /// The one thing to fix first: the helper itself, then Safari's tick,
    /// then a Safari still on the old extension, then the sites.
    static func notice(
        status: ClaudeSafariBridgeStatus,
        manages: Bool,
        usesSafari: Bool,
        versions: (bundled: String?, installed: [String]),
        working: Bool = false,
        failure: ClaudeSafariBridgeInstallError? = nil,
        restoredRecently: Bool = false,
        safariRestarted: Bool = true,
        dismissedOldExtension: Bool = false,
        companionOutdated: Bool = false,
        extensionOff: Bool = false,
        extensionStateUnknown: Bool = false,
        extensionNotFound: Bool = false,
        siteAccessNeeded: Bool = false,
        companionSilent: Bool = false
    ) -> Notice? {
        guard manages else { return nil }
        if working, status != .ready { return .working(restoring: status == .missing) }
        if let failure, status != .ready { return .failed(failure) }
        switch status {
        case .outdated:
            return .update(installed: versions.installed.first ?? "?", needed: versions.bundled ?? "?")
        case .needsRepair:
            return .repair
        case .missing:
            return usesSafari ? .install : nil
        case .appNotInApplications:
            return nil
        case .ready:
            if extensionNotFound { return .notFoundInSafari }
            if extensionOff { return .turnOnExtension(restored: restoredRecently) }
            // Safari often won't say whether the extension is on. Right after
            // AUV put the helper back, Safari turns it off (seen on a real
            // Mac), so an extension that is silent then is taken as off.
            if restoredRecently, extensionStateUnknown, companionSilent { return .turnOnExtension(restored: true) }
            // The stale state from before Safari reopened is not a reason to
            // ask: the next read clears it.
            if companionOutdated, !safariRestarted, !dismissedOldExtension { return .oldExtensionRunning }
            if siteAccessNeeded { return .allowSites }
            if companionSilent { return .extensionSilent }
            return nil
        }
    }

    // MARK: - Card

    @ViewBuilder private func card(_ notice: Notice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                icon(notice).padding(.top, 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(notice)).font(AUVType.label)
                    Text(detail(notice)).font(AUVType.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    let affected = affectedAgents(notice)
                    if !affected.isEmpty {
                        Text(t("Can't read now: ", "暂时读不到：") + affected.joined(separator: t(", ", "、")))
                            .font(AUVType.caption).foregroundStyle(.secondary)
                            .accessibilityIdentifier("auv.main.safari-bridge-notice.affected")
                    }
                }
                Spacer(minLength: 8)
                if case .working = notice {
                    EmptyView()
                } else if model.safariBridgeActionInProgress {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 8) {
                        if notice == .oldExtensionRunning {
                            Button(t("Later", "稍后")) { dismissedUpdate = model.safariBridgeInstalledAt }
                        }
                        if let action = mainAction(notice) {
                            Button(action.title, action: action.run)
                                .accessibilityIdentifier("auv.main.safari-bridge-notice.action")
                        }
                    }
                }
            }
            let steps = manualSteps(notice)
            if !steps.isEmpty {
                DisclosureGroup(isExpanded: $showsSteps) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            stepRow(index + 1, step)
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text(t("Still not working? Every step by hand", "还是不行？手动修复步骤"))
                        .font(AUVType.caption).foregroundStyle(.secondary)
                }
                .padding(.leading, 26)
                .accessibilityIdentifier("auv.main.safari-bridge-notice.steps")
            }
        }
    }

    @ViewBuilder private func icon(_ notice: Notice) -> some View {
        switch notice {
        case .working:
            ProgressView().controlSize(.small)
        case .oldExtensionRunning:
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        default:
            Image(systemName: "exclamationmark.circle").foregroundStyle(Color.orange)
        }
    }

    struct Action {
        let title: String
        let run: () -> Void
    }

    private func stepRow(_ number: Int, _ step: (text: String, action: Action?)) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").font(AUVType.caption).foregroundStyle(.secondary).monospacedDigit()
            Text(step.text).font(AUVType.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let action = step.action {
                Button(action.title, action: action.run).controlSize(.small)
            }
        }
    }

    // MARK: - Actions

    private var retry: Action { Action(title: t("Try Again", "再试一次")) { model.installSafariBridge() } }
    private var reinstall: Action {
        Action(title: t("Reinstall Helper", "重新安装助手")) { model.forceReinstallSafariBridge() }
    }
    private var openSettings: Action {
        Action(title: t("Open Safari Settings", "打开 Safari 设置")) { model.openSafariExtensionSettings() }
    }
    private var reopenSafari: Action {
        let refresh = refreshAll
        return Action(title: t("Reopen Safari", "重新打开 Safari")) { model.restartSafari(then: { refresh() }) }
    }
    private var showInFinder: Action {
        Action(title: t("Show in Finder", "在访达中显示")) { model.revealSafariBridge() }
    }
    private var activityMonitor: Action {
        Action(title: t("Open Activity Monitor", "打开活动监视器")) { model.openActivityMonitor() }
    }
    private var refreshAction: Action { Action(title: t("Refresh All", "全部刷新"), run: refreshAll) }

    private func mainAction(_ notice: Notice) -> Action? {
        switch notice {
        case .working: nil
        case .install: Action(title: t("Install", "安装")) { model.installSafariBridge() }
        case .update: Action(title: t("Update", "更新")) { model.installSafariBridge() }
        case .repair: Action(title: t("Repair", "修复")) { model.installSafariBridge() }
        case .failed(.launchFailed), .failed(.removeFailed): showInFinder
        case .failed(.appNotInApplications): nil
        case .failed: retry
        case .turnOnExtension, .allowSites, .extensionSilent: openSettings
        case .notFoundInSafari: reopenSafari
        case .oldExtensionRunning:
            Action(title: t("Reopen Now", "现在重新打开")) { [refreshAll] in model.restartSafari(then: { refreshAll() }) }
        }
    }

    /// What to do by hand, in order, for this notice.
    private func manualSteps(_ notice: Notice) -> [(text: String, action: Action?)] {
        var steps: [(text: String, action: Action?)]
        switch notice {
        case .working, .failed(.appNotInApplications):
            return []
        case .install, .update, .repair, .failed(.oldCopyInUse), .failed(.copyFailed), .failed(.notBundled), .failed(.removeFailed):
            steps = [
                (t("Quit Safari: in Safari, press ⌘Q.", "退出 Safari：在 Safari 里按 ⌘Q。"), nil),
                (t("Choose Try Again. AUV quits the old helper and puts the right one in Applications.",
                   "点“再试一次”。AUV 会关掉旧助手，把正确的版本放进“应用程序”。"), retry),
                (t("If the Finder or AUV says it is in use: open Activity Monitor, search for “AUV Safari Bridge” at the top right, select it, choose ⓧ in the toolbar, then Force Quit. Come back and choose Try Again.",
                   "如果访达或 AUV 说它“正在使用”：打开“活动监视器”，在右上角搜索“AUV Safari Bridge”，选中它，点工具栏上的 ⓧ，再选“强制退出”。然后回来点“再试一次”。"), activityMonitor),
                (t("Still stuck: choose Show in Finder and drag “AUV Safari Bridge” to the Trash (the Finder may ask for your Mac's login password), then choose Try Again. AUV installs the right version.",
                   "还不行：点“在访达中显示”，把“AUV Safari Bridge”拖到废纸篓（访达可能要您输入这台 Mac 的登录密码），再点“再试一次”，AUV 会装上正确的版本。"), showInFinder),
                (t("Then open Safari. If the extension isn't ticked in Safari Settings › Extensions, tick “AUV”.",
                   "然后打开 Safari。如果 Safari 设置 › 扩展里没有勾上，勾选“AUV”。"), openSettings),
            ]
        case .failed(.launchFailed):
            steps = [
                (t("Choose Show in Finder and double-click “AUV Safari Bridge” once. It has no window; opening it is what lets Safari find its extension.",
                   "点“在访达中显示”，双击“AUV Safari Bridge”打开一次。它没有窗口；打开一次 Safari 才能找到它的扩展。"), showInFinder),
                (t("Quit Safari with ⌘Q and open it again.", "在 Safari 里按 ⌘Q 退出，再打开 Safari。"), reopenSafari),
                (t("In Safari Settings › Extensions, tick “AUV”.", "在 Safari 设置 › 扩展里勾选“AUV”。"), openSettings),
            ]
        case .turnOnExtension:
            steps = [
                (t("Choose Open Safari Settings; it opens on Extensions. By hand: in Safari, press ⌘, and choose Extensions.",
                   "点“打开 Safari 设置”，会直接打开“扩展”。手动打开：在 Safari 里按 ⌘ 和逗号键，再点“扩展”。"), openSettings),
                (t("Find “AUV” in the list on the left and tick its box. macOS lets only you do this.",
                   "在左边列表里找到“AUV”，勾选它前面的方框。macOS 只允许您本人勾选。"), nil),
                (t("Safari says an app or service interferes with clicking: quit apps that record or share the screen, control this Mac or change the mouse, then tick it again.",
                   "Safari 提示有 App 或服务“干扰点按”：退出录屏、屏幕共享、远程控制和鼠标增强类 App，再勾选一次。"), nil),
                (t("Not in the list: quit Safari and open it again. Safari looks for new extensions only when it opens.",
                   "列表里没有它：退出 Safari 再打开。Safari 只在打开时查找新扩展。"), reopenSafari),
                (t("Two of them, or the tick turns grey again: choose Reinstall Helper. AUV removes every old copy and installs one fresh.",
                   "有两个同名扩展，或勾上后又变灰：点“重新安装助手”。AUV 会删掉所有旧副本，再装一份新的。"), reinstall),
            ]
        case .notFoundInSafari:
            steps = [
                (t("Quit Safari with ⌘Q and open it again.", "在 Safari 里按 ⌘Q 退出，再打开 Safari。"), reopenSafari),
                (t("In Safari Settings › Extensions, tick “AUV”.", "在 Safari 设置 › 扩展里勾选“AUV”。"), openSettings),
                (t("Still not in the list: choose Reinstall Helper, then reopen Safari.", "列表里还是没有：点“重新安装助手”，再重新打开 Safari。"), reinstall),
            ]
        case .allowSites:
            steps = [
                (t("Open Safari Settings › Extensions and select “AUV”.", "打开 Safari 设置 › 扩展，选中“AUV”。"), openSettings),
                (t("Choose Edit Websites… and set claude.ai, gemini.google.com and workbuddy.cn to Allow.",
                   "点“编辑网站…”，把 claude.ai、gemini.google.com 和 workbuddy.cn 设为“允许”。"), nil),
                (t("Or, on each of those sites in Safari, choose the extension's icon left of the address and pick Always Allow on This Website.",
                   "也可以在 Safari 打开这些网站时，点地址栏左边的扩展图标，选“在此网站上总是允许”。"), nil),
                (t("Come back and choose Refresh All.", "回来点“全部刷新”。"), refreshAction),
            ]
        case .oldExtensionRunning:
            steps = [
                (t("Nothing needs doing now: the next time Safari opens, it uses the new extension.",
                   "现在不用处理：下次打开 Safari，它就会用新版扩展。"), nil),
                (t("To switch now: quit Safari with ⌘Q and open it again, or choose Reopen Now and AUV asks first.",
                   "想马上生效：在 Safari 里按 ⌘Q 退出再打开；或点“现在重新打开”，AUV 会先问您。"), nil),
                (t("Still on the old one after that: choose Reinstall Helper.", "重新打开后还是旧版：点“重新安装助手”。"), reinstall),
            ]
        case .extensionSilent where model.safariExtensionState == .on:
            steps = [
                (t("In Safari Settings › Extensions, untick “AUV” and tick it again.",
                   "在 Safari 设置 › 扩展里取消勾选“AUV”，再重新勾上。"), openSettings),
                (t("Still not started: quit Safari with ⌘Q and open it again.", "还是没有启动：在 Safari 里按 ⌘Q 退出，再打开 Safari。"), reopenSafari),
                (t("Still not started after that: choose Reinstall Helper.", "重新打开后还是没有启动：点“重新安装助手”。"), reinstall),
                (t("Come back and choose Refresh All.", "回来点“全部刷新”。"), refreshAction),
            ]
        case .extensionSilent:
            steps = [
                (t("Make sure Safari is open.", "确认 Safari 开着。"), nil),
                (t("In Safari Settings › Extensions, check “AUV” is ticked and allowed on the sites.",
                   "在 Safari 设置 › 扩展里确认“AUV”已勾选，并允许访问这些网站。"), openSettings),
                (t("Quit Safari and open it again.", "退出 Safari 再打开一次。"), reopenSafari),
                (t("Still silent: choose Reinstall Helper.", "还是没有回应：点“重新安装助手”。"), reinstall),
                (t("Come back and choose Refresh All.", "回来点“全部刷新”。"), refreshAction),
            ]
        }
        let stray = model.safariBridgeStrayCopies
        if !stray.isEmpty {
            steps.append((
                t("This Mac has \(stray.count) more “AUV Safari Bridge” outside Applications (in the Trash, on an install disk or another drive), and Safari may use the wrong one. Empty the Trash, eject AUV's install disk, and move any other copy to the Trash.",
                  "这台 Mac 上还有 \(stray.count) 份“AUV Safari Bridge”不在“应用程序”里（在废纸篓、安装盘或其他硬盘上），Safari 可能用错。请清倒废纸篓、推出 AUV 的安装盘，其余的移到废纸篓。"),
                Action(title: t("Show Them", "显示它们")) { model.revealSafariBridge(stray) }
            ))
        }
        return steps
    }

    // MARK: - Words

    private func title(_ notice: Notice) -> String {
        switch notice {
        case .working(true): t("Putting the Safari helper back", "正在装回 Safari 助手")
        case .working(false): t("Updating the Safari helper", "正在更新 Safari 助手")
        case .install: t("The Safari helper isn't installed", "还没有安装 Safari 助手")
        case .update: t("The Safari helper needs an update", "Safari 助手需要更新")
        case .repair: t("The Safari helper needs a repair", "Safari 助手需要修复")
        case .failed(.oldCopyInUse): t("The old Safari helper couldn't be removed", "旧的 Safari 助手删不掉")
        case .failed(.launchFailed): t("The Safari helper is installed but didn't start", "Safari 助手装好了，但没有启动")
        case .failed(.appNotInApplications): t("Move AUV to Applications first", "请先把 AUV 移到“应用程序”")
        case .failed(.removeFailed): t("The Safari helper couldn't be removed", "Safari 助手没能卸载")
        case .failed: t("The Safari helper couldn't be installed", "Safari 助手没装上")
        case .turnOnExtension(true): t("Tick AUV's extension in Safari again", "请在 Safari 里重新勾选 AUV 扩展")
        case .turnOnExtension(false): t("AUV's extension is off in Safari", "AUV 扩展在 Safari 里没有打开")
        case .notFoundInSafari: t("Safari hasn't found AUV's extension yet", "Safari 还没有找到 AUV 扩展")
        case .allowSites: t("Safari hasn't allowed AUV's extension on the sites", "Safari 还没允许 AUV 扩展访问网站")
        case .oldExtensionRunning: t("Safari is still using the old AUV extension", "Safari 还在用旧版 AUV 扩展")
        case .extensionSilent where model.safariExtensionState == .on:
            t("Safari didn't start AUV's extension", "Safari 没能启动 AUV 扩展")
        case .extensionSilent: t("AUV's extension in Safari isn't answering", "Safari 里的 AUV 扩展没有回应")
        }
    }

    private func detail(_ notice: Notice) -> String {
        switch notice {
        case .working(true):
            t("It had gone (perhaps to the Trash). AUV is installing the copy it carries; nothing to do.",
              "它不见了（可能被移到了废纸篓）。AUV 正在装回自带的那一份，您不用做什么。")
        case .working(false):
            t("AUV is putting in the version it needs; nothing to do.", "AUV 正在换上它需要的版本，您不用做什么。")
        case .install:
            t("Claude, Gemini and WorkBuddy are read through it in your own Safari. Install puts it in Applications.",
              "Claude、Gemini 和 WorkBuddy 都通过它在您自己的 Safari 里读取。点“安装”，AUV 会把它放进“应用程序”。")
        case let .update(installed, needed):
            t("Installed \(installed); this AUV needs \(needed). Update replaces the old one.",
              "已安装 \(installed)，这个 AUV 需要 \(needed)。点“更新”，AUV 会换掉旧的。")
        case .repair:
            t("macOS is running it from a temporary copy, which Safari won't talk to.",
              "macOS 正从临时副本运行它，Safari 不会和它通信。")
        case .failed(.oldCopyInUse):
            t("It may still be open, or sit in a folder that needs your Mac's password. Quit Safari with ⌘Q, then choose Try Again.",
              "它可能还开着，或者放在需要电脑密码才能改的文件夹里。先在 Safari 里按 ⌘Q 退出，再点“再试一次”。")
        case .failed(.launchFailed):
            t("Open “AUV Safari Bridge” once in the Finder so Safari can find its extension.",
              "在访达里打开一次“AUV Safari Bridge”，Safari 才能找到它的扩展。")
        case .failed(.appNotInApplications):
            t("Opened straight from Downloads, macOS runs AUV from a temporary place. Drag AUV into Applications and open it again.",
              "从“下载”直接打开时，macOS 会把 AUV 放在临时位置。请把 AUV 拖进“应用程序”后重新打开。")
        case .failed(.removeFailed):
            t("Quit Safari, then remove it again, or drag it to the Trash in the Finder.",
              "请退出 Safari 后再卸载一次，或在访达里把它拖到废纸篓。")
        case .failed:
            t("AUV couldn't copy it into Applications. Choose Try Again.", "AUV 没能把它复制进“应用程序”。请点“再试一次”。")
        case .turnOnExtension where model.safariSettingsNotShown:
            t("Safari's settings didn't open by themselves. In Safari, press ⌘, choose Extensions and tick “AUV”. AUV reads by itself once it's ticked.",
              "Safari 的设置没能自动打开。请在 Safari 里按 ⌘ 和逗号键，点“扩展”，勾选“AUV”。勾上后 AUV 会自动读取。")
        case .notFoundInSafari:
            t("The helper is installed, but Safari's list of extensions doesn't have it. Reopen Safari and it appears.",
              "助手已经装好，但 Safari 的扩展列表里还没有它。重新打开 Safari 就会出现。")
        case .turnOnExtension(true):
            t("The helper had gone and AUV put it back, so Safari turned the extension off. Tick it once; macOS lets only you do this.",
              "Safari 助手不见了，AUV 已经自动装回；Safari 因此关掉了 AUV 扩展。请勾选一次，macOS 只允许您本人勾选。")
        case .turnOnExtension(false):
            t("In Safari Settings › Extensions, tick “AUV”. macOS lets only you do this.",
              "在 Safari 设置 › 扩展里勾选“AUV”。macOS 只允许您本人勾选。")
        case .allowSites:
            t("In Safari Settings › Extensions, select “AUV”, choose “Edit Websites…” and set these to “Allow”: \(blockedSites.joined(separator: ", ")).",
              "在 Safari 设置 › 扩展里选中“AUV”，点“编辑网站…”，把这些改成“允许”：\(blockedSites.joined(separator: "、"))。")
        case .oldExtensionRunning:
            t("The helper is updated. Safari switches to the new extension the next time it opens; reopen it now to switch at once.",
              "助手已经更新。下次打开 Safari 时会自动换成新版；想马上生效，可以现在重新打开 Safari。")
        case .extensionSilent where model.safariExtensionState == .on:
            t("The extension is ticked, but it didn't answer within 10 seconds, so nothing was read. Your sign-in is fine. In Safari Settings › Extensions, untick “AUV” and tick it again.",
              "扩展已经勾选，但 10 秒内没有回应，所以没有读到用量；这和网页登录无关。请在 Safari 设置 › 扩展里取消勾选“AUV”，再重新勾上。")
        case .extensionSilent:
            t("Check that Safari is open and “AUV” is ticked and allowed on the sites.",
              "请确认 Safari 开着，“AUV”已勾选，并允许它访问这些网站。")
        }
    }

    /// The agents this notice stops from reading, by name.
    private func affectedAgents(_ notice: Notice) -> [String] {
        let claude = "Claude"
        func names(claudeAffected: Bool, _ issue: SafariHelperHealth.Issue) -> [String] {
            (claudeAffected ? [claude] : []) + health.agents(with: issue).map { $0.product.displayName(in: language) }
        }
        switch notice {
        case .working:
            return []
        case .turnOnExtension, .notFoundInSafari, .extensionSilent:
            return names(claudeAffected: model.safariCompanionSilent, .extensionSilent)
        case .oldExtensionRunning:
            return names(claudeAffected: model.safariCompanionNeedsAttention, .oldExtension)
        case .allowSites:
            return names(claudeAffected: model.safariSiteAccessNeeded, .siteAccess)
        case .install, .update, .repair, .failed:
            // Without the helper, every agent read through Safari stops.
            var all = model.consentGranted ? [claude] : []
            for agent in SafariHelperHealth.Agent.allCases where health.entries[agent] != nil {
                all.append(agent.product.displayName(in: language))
            }
            return all
        }
    }

    /// The sites Safari has not allowed yet; the first three when it can't tell.
    private var blockedSites: [String] {
        var sites: [String] = model.safariSiteAccessNeeded ? ["claude.ai"] : []
        sites += health.agents(with: .siteAccess).map(\.site)
        return sites.isEmpty ? ["claude.ai", "gemini.google.com", "workbuddy.cn"] : sites
    }

    private func refresh() {
        model.refreshSafariBridgeNotice()
        safariRestarted = Self.safariRestarted(since: model.safariBridgeInstalledAt)
    }

    /// Safari counts as reopened when it is not running, or started after
    /// the Bridge was put in place.
    static func safariRestarted(since update: Date?) -> Bool {
        guard let update else { return true }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari")
        guard let launched = running.compactMap(\.launchDate).max() else { return true }
        return launched > update
    }

    private func t(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }
}
