import SwiftUI

/// Settings › Software Update.
struct AUVUpdateRows: View {
    @ObservedObject var model = AUVUpdateModel.shared
    let language: AppLanguage

    private func t(_ english: String, _ chinese: String) -> String { language == .simplifiedChinese ? chinese : english }

    var body: some View {
        LabeledContent(t("This version", "当前版本")) { Text(verbatim: "\(model.version) (\(model.build))").foregroundStyle(.secondary) }
        HStack(spacing: 10) {
            Text(AUVUpdateText.status(model.state, language))
            Spacer(minLength: 8)
            switch model.state {
            case .checking, .installing: ProgressView().controlSize(.small)
            case let .downloading(_, part): ProgressView(value: part).frame(width: 120)
            case .available: Button(t("Update", "更新"), action: model.update).accessibilityIdentifier("auv.update.install")
            case .idle, .upToDate, .failed, .byHand:
                Button(t("Check Now", "检查更新")) { Task { await model.check() } }.accessibilityIdentifier("auv.update.check")
            }
        }
        Toggle(t("Check automatically", "自动检查更新"), isOn: $model.checksByItself)
            .accessibilityIdentifier("auv.update.automatic")
    }
}

enum AUVUpdateText {
    static func status(_ state: AUVUpdateModel.State, _ language: AppLanguage) -> String {
        func t(_ english: String, _ chinese: String) -> String { language == .simplifiedChinese ? chinese : english }
        return switch state {
        case .idle: t("Not checked yet", "尚未检查")
        case .checking: t("Checking…", "正在检查…")
        case .upToDate: t("AUV is up to date", "已是最新稳定版")
        case let .available(release): t("AUV \(release.version) is available", "AUV \(release.version) 可以更新")
        case let .downloading(release, _): t("Downloading \(release.version)…", "正在下载 \(release.version)…")
        case let .installing(release): t("Installing \(release.version)…", "正在安装 \(release.version)…")
        case .byHand: t("Quit AUV, then drag the new AUV from the Finder into Applications.", "请先退出 AUV，再将访达中的新 AUV 拖入“应用程序”。")
        case .failed(.offline): t("Couldn't reach the server. Try again later.", "无法连接服务器，请稍后再试。")
        case .failed(.notGenuine): t("The download didn't pass the check and was deleted.", "下载的文件未通过校验，已删除。")
        case .failed(.cannotUnpack): t("The download couldn't be opened.", "无法解开下载的文件。")
        }
    }
}

/// The line at the top of the main window while a newer AUV waits.
public struct AUVUpdateNoticeView: View {
    @ObservedObject private var model = AUVUpdateModel.shared
    private let language: AppLanguage

    public init(language: AppLanguage) { self.language = language }

    public var body: some View {
        switch model.state {
        case .available, .downloading, .installing, .byHand:
            HStack(spacing: 12) {
                Text(AUVUpdateText.status(model.state, language)).font(AUVType.label)
                switch model.state {
                case .available: Button(language == .simplifiedChinese ? "更新" : "Update", action: model.update).controlSize(.small)
                case let .downloading(_, part): ProgressView(value: part).frame(width: 120)
                case .installing: ProgressView().controlSize(.small)
                default: EmptyView()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(UMAVisualStyle.surface)
            .overlay(alignment: .bottom) { Rectangle().fill(UMAVisualStyle.separator).frame(height: 0.5) }
            .accessibilityIdentifier("auv.main.update")
        case .idle, .checking, .upToDate, .failed: EmptyView()
        }
    }
}
