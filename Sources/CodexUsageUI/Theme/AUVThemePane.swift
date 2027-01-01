import Combine
import SwiftUI
import UniformTypeIdentifiers

private struct Words {
    let zh: Bool
    func callAsFunction(_ english: String, _ chinese: String) -> String { zh ? chinese : english }
}

extension Binding where Value: Sendable {
    /// Segmented pickers report a click while the views are being updated,
    /// when nothing may be published: it is set right after.
    @MainActor var afterUpdate: Binding<Value> {
        Binding(get: { wrappedValue }, set: { new in DispatchQueue.main.async { wrappedValue = new } })
    }
}

/// The theme editor's window: a test board on the left, everything that can
/// be set on the right.
public struct AUVThemeEditorSurface: View {
    @StateObject private var editor: AUVThemeEditor
    @State private var language: AppLanguage
    @State private var isTargeted = false
    @Environment(\.colorScheme) private var colorScheme
    private let languages: AnyPublisher<AppLanguage, Never>

    /// `agent` and `tab` open it somewhere else than on everyone's character.
    public init(language: AppLanguage, languages: AnyPublisher<AppLanguage, Never> = Empty().eraseToAnyPublisher(), agent: String? = nil, tab: String? = nil, state: Int? = nil) {
        _language = State(initialValue: language)
        _editor = StateObject(wrappedValue: {
            let editor = AUVThemeEditor()
            editor.agent = agent
            if let tab = AUVThemeEditor.Tab.allCases.first(where: { "\($0)" == tab }) { editor.tab = tab } else if !editor.store.kept.isEmpty { editor.tab = .library }
            if let state { editor.choose(state) }
            return editor
        }())
        self.languages = languages
    }

    public nonisolated static func title(_ language: AppLanguage) -> String {
        language == .simplifiedChinese ? "主题编辑器" : "Theme Editor"
    }

    private var dropText: String {
        let zh = language == .simplifiedChinese
        guard let part = editor.chosen else { return zh ? "松手放入图片、文件夹或主题" : "Drop pictures, a folder or a theme here" }
        let name = AUVThemePieces.name(part, zh)
        return zh ? "松手，换掉“\(name)”这张" : "Drop to replace “\(name)”"
    }

    public var body: some View {
        HStack(spacing: 0) {
            AUVThemeBoard(editor: editor, language: language)
            Rectangle().fill(UMAVisualStyle.separator).frame(width: 1)
            AUVThemePane(editor: editor, language: language).frame(width: 436)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { editor.showsDark = colorScheme == .dark }
        .onReceive(languages) { language = $0 }
        .overlay { AUVPictureCatcher(isOver: $isTargeted) { picture in
            let aim = editor.aim
            Task { await editor.take(picture, for: aim) }
        } }
        .overlay { if isTargeted { AUVDropTarget(text: dropText) } }
        .onReceive(editor.store.$wanted) { wanted in
            guard let wanted else { return }
            if case let .agent(agent) = wanted { editor.agent = agent }
            editor.tab = wanted == .library ? .library : .make
            DispatchQueue.main.async { editor.store.wanted = nil }
        }
        .environment(\.locale, language.locale)
        .accessibilityIdentifier("uma.theme-editor")
    }

}

/// The agents and readings the editor shows a theme with.
@MainActor private struct Samples {
    let editor: AUVThemeEditor, say: Words
    private var store: AUVThemeStore { editor.store }

    func reading(_ agent: String, _ five: Double, _ week: Double) -> UsageGaugeReading {
        let five = editor.isFilled ? 100 : five.rounded()
        // These count credits, on the desktop as here.
        guard ["libtv", "workbuddy", "jimeng"].contains(agent) else {
            return .make(fiveHour: UsageGaugeWindow(remainingPercent: five), sevenDay: UsageGaugeWindow(remainingPercent: editor.isFilled ? 100 : week.rounded()))
        }
        return .credits(text: Int(five * 120).formatted(.number.locale(Locale(identifier: "en_US"))), unit: say("Credits", "积分"),
                        isLow: five < 20, refreshesAt: nil, estimatedPercent: five)
    }

    /// Everyone else, with figures to look at.
    func others(_ agent: String) -> [AUVPosterPage.Other] {
        ProviderProductID.allCases.map { AUVThemeSet.key($0.rawValue) }.filter { $0 != agent && hasCharacter($0) }.enumerated().map { index, other in
            let reading = reading(other, [82.0, 34, 61, 48, 76][index % 5], 64)
            return .init(providerID: other, reading: reading, words: words(reading, of: other))
        }
    }

    func hasCharacter(_ agent: String) -> Bool { store.theme(for: agent).map { $0.showsCharacter && store.info($0.art)?.hasCharacter == true } == true }

    func words(_ reading: UsageGaugeReading, of other: String? = nil) -> AUVPosterView.Words {
        var words = AUVPosterView.Words(reading, name: name(other ?? editor.agent ?? "claude-code"), language: say.zh ? .simplifiedChinese : .english)
        if reading.lead != .credits { (words.reset, words.weekReset) = (say("Resets 14:20", "14:20 重置"), say("JAN 2", "1月2日")) }
        return words
    }

    func name(_ agent: String?) -> String {
        guard let agent else { return say("All", "全部") }
        return ProviderProductID.allCases.first { AUVThemeSet.key($0.rawValue) == agent }?.displayName(in: say.zh ? .simplifiedChinese : .english) ?? agent
    }
}

/// The test board: for whom the theme is, and what it does to a page, a
/// desktop card and each of the four expressions, with any reading, in light
/// and in dark.
struct AUVThemeBoard: View {
    @ObservedObject var editor: AUVThemeEditor
    @ObservedObject private var store: AUVThemeStore
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    private let say: Words
    /// Where the poster's character stood when it was taken hold of.
    @State private var posterFrom: (Double, Double)?

    init(editor: AUVThemeEditor, language: AppLanguage) {
        self.editor = editor
        store = editor.store
        say = Words(zh: language == .simplifiedChinese)
    }

    /// On both sides; a scroll bar that takes room needs 17.
    private static let margin: CGFloat = 18
    static let agents = DesktopAgentLogoAsset.allCases.map(\.rawValue)
    private var agent: String { editor.agent ?? "claude-code" }
    private var samples: Samples { Samples(editor: editor, say: say) }
    private func name(_ agent: String?) -> String { samples.name(agent) }
    private func sample(_ agent: String, _ five: Double, _ week: Double) -> UsageGaugeReading { samples.reading(agent, five, week) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 2) { chips; Spacer(minLength: 0) }.padding(.horizontal, Self.margin)
            controls.padding(.horizontal, Self.margin)
            // What is in here is as tall as it is wide. Its width is measured
            // outside: a scroll bar that took some of it would make it lower,
            // be needed no more, go, and be needed again, without end.
            GeometryReader { proxy in ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    part(say("Page", "整个页面")) { page }
                    part(say("Desktop", "桌面")) { desktop }
                    part(say("Expressions", "各种状态")) { poses }
                    if let more = store.moreBoard, let theme = store.theme(for: agent) {
                        part(say(more.title.0, more.title.1)) {
                            more.view(.init(theme: theme, agent: agent, name: name(agent), reading: sample(agent, editor.five, editor.week), cheers: editor.cheers,
                                            reset: say("Resets 14:20", "14:20 重置"), weekReset: say("JAN 2", "1月2日")))
                        }
                    }
                }
                .frame(width: max(0, proxy.size.width - 2 * Self.margin), alignment: .leading)
                // The bar stands in the margin.
                .padding(.leading, Self.margin)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            } }
            .scrollIndicators(.automatic)
        }
        .environment(\.auvThemeTurns, false)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Controls

    @ViewBuilder private var chips: some View {
        chip(nil)
        ForEach(Self.agents, id: \.self) { chip($0) }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Picker(say("Light or dark", "明暗"), selection: $editor.showsDark.afterUpdate) {
                    Text(say("Light", "浅色")).tag(false)
                    Text(say("Dark", "深色")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("uma.theme-editor.shade")
                Spacer(minLength: 0)
                action("play.fill", say("Play filling up", "看加满的动效"), "fill-up") { editor.playFillUp() }
                action("arrow.uturn.backward", say("Undo", "撤销"), "undo") { step({ $0.canUndo ? ($0.undo(), true).1 : false }, store.undo) }.disabled(!store.canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                action("arrow.uturn.forward", say("Redo", "重做"), "redo") { step({ $0.canRedo ? ($0.redo(), true).1 : false }, store.redo) }.disabled(!store.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            HStack(spacing: 16) {
                AUVNotchedSlider(title: "5H", value: $editor.five, range: 0...100, keys: editor.keys)
                AUVNotchedSlider(title: "7D", value: $editor.week, range: 0...100, keys: editor.keys)
            }
            .controlSize(.small)
        }
    }

    /// While words are being typed, ⌘Z belongs to them.
    private func step(_ words: (UndoManager) -> Bool, _ theme: () -> Void) {
        if NSApp.currentEvent?.type == .keyDown, let text = NSApp.keyWindow?.firstResponder as? NSTextView, let manager = text.undoManager, words(manager) { return }
        theme()
    }

    private func action(_ symbol: String, _ title: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 12)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityIdentifier("uma.theme-editor.\(id)")
    }

    private func chip(_ agent: String?) -> some View {
        let isOn = editor.agent == agent
        let hasOwn = agent.map { store.themes.agents[$0]?.mode == .own } ?? false
        let ink = AUVLookPalette.ink(isDark: colorScheme == .dark)
        return Button { editor.agent = agent } label: {
            Group {
                if let agent {
                    DesktopAgentLogo(providerID: agent, tint: ink.opacity(isOn ? 1 : 0.7), diameter: 18)
                } else {
                    Text(name(nil)).font(AUVLookType.text(12)).foregroundStyle(ink).padding(.horizontal, 6)
                }
            }
            .frame(minWidth: 30, minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(ink.opacity(isOn ? 0.14 : 0)))
            .overlay(alignment: .topTrailing) {
                if hasOwn { Circle().fill(Color.accentColor).frame(width: 5, height: 5).padding(3) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name(agent) + (hasOwn ? say(" has its own theme", "，有自己的主题") : ""))
        .accessibilityLabel(name(agent))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: What it does

    private func part<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(AUVType.label).foregroundStyle(.secondary)
            content()
                .environment(\.colorScheme, editor.showsDark ? .dark : .light)
                .accessibilityHidden(true)
        }
    }

    /// Drawn at its own size and set smaller or larger to fit.
    private func fitted<Content: View>(_ full: CGSize, @ViewBuilder _ content: @escaping () -> Content) -> some View {
        GeometryReader { proxy in
            let share = max(0.1, proxy.size.width / full.width)
            content()
                .environment(\.displayScale, displayScale * share)
                .frame(width: full.width, height: full.height)
                .scaleEffect(share, anchor: .topLeading)
        }
        .aspectRatio(full.width / full.height, contentMode: .fit)
        .frame(maxWidth: full.width * 1.35)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
    }

    @ViewBuilder private var page: some View {
        if let theme = store.theme(for: agent), theme.showsCharacter, let style = theme.portrait.poster, let info = store.info(theme.art), info.hasCharacter || info.body() != nil {
            let full = CGSize(width: 864, height: 600), reading = sample(agent, editor.five, editor.week)
            fitted(full) {
                AUVPosterPage(style: style, providerID: agent, reading: reading, words: samples.words(reading), tall: full.height, others: samples.others(agent))
                    .environment(\.auvThemeCheers, editor.cheers)
                    .environment(\.auvThemeSecond, editor.showsSecond)
                    .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                        let from = posterFrom ?? (theme.poster.x, theme.poster.y)
                        posterFrom = from
                        editor.edit("poster place") { theme in
                            theme.poster.x = (from.0 + drag.translation.width / full.width * 100).rounded()
                            theme.poster.y = (from.1 + drag.translation.height / full.height * 100).rounded()
                            theme.poster.tidy()
                        }
                    }.onEnded { _ in posterFrom = nil })
            }
        } else {
            fitted(CGSize(width: 512, height: 232)) {
                AUVThemePageSample(agent: agent, name: name(agent), isChinese: say.zh) {
                    card(CGSize(width: 372, height: 61), agent, five: editor.five, week: editor.week, showsLogo: false)
                }
            }
        }
    }

    /// Something like a desktop, for themes one can see through.
    private var wall: some View {
        LinearGradient(colors: editor.showsDark ? [Color(red: 0.17, green: 0.22, blue: 0.27), Color(red: 0.25, green: 0.22, blue: 0.31)]
                       : [Color(red: 0.66, green: 0.74, blue: 0.78), Color(red: 0.74, green: 0.70, blue: 0.79)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The regular card as large as on the desktop, and the Minimalist one.
    private var desktop: some View {
        let size = DesktopAssistantMetrics.size(for: .regular)
        return HStack(spacing: 14) {
            card(size, agent, five: editor.five, week: editor.week)
            if let theme = store.theme(for: agent) {
                AUVThemedCapsule(theme: theme, reading: sample(agent, editor.five, editor.week), providerID: agent, size: CGSize(width: 82, height: 30),
                                 value: sample(agent, editor.five, editor.week).primaryValueText, statusColor: nil, showsLogo: true, showsLevel: true, moment: nil)
                    .environment(\.auvThemeCheers, editor.cheers)
                    .environment(\.auvThemeSecond, editor.showsSecond)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(wall)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var poses: some View {
        let size = DesktopAssistantMetrics.size(for: .regular)
        let samples = AUVThemeEditor.samples, agents = ["claude-code", "codex", "gemini", "grok", "claude-code"]
        // Nothing left is shown where it has a picture of its own.
        let info = store.theme(for: agent).flatMap { store.info($0.art) }, rows = info?.has(4) == true || info?.has(9) == true ? [[0, 1], [2, 4], [3]] : [[0, 1], [2, 3]]
        return fitted(CGSize(width: size.width * 2 + 32, height: size.height * CGFloat(rows.count) + 16 + CGFloat(rows.count) * 8)) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(row, id: \.self) { index in
                            card(size, editor.agent ?? agents[index], five: samples[index].five, week: samples[index].week, cheers: index == 3 || editor.isFilled)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(wall)
        }
    }

    private func card(_ size: CGSize, _ agent: String, five: Double, week: Double, showsLogo: Bool = true, cheers: Bool? = nil) -> some View {
        let reading = sample(agent, five, week)
        return UsageGaugeCard(
            reading: reading, providerID: agent, size: size, primaryResetText: reading.lead == .credits ? "" : "14:20",
            secondaryText: reading.lead == .credits ? say("Tops up JAN 1", "1月1日 刷新") : say("JAN 2", "1月2日"), showsLogo: showsLogo)
            .environment(\.auvThemeCheers, cheers ?? editor.cheers)
            .environment(\.auvThemeSecond, editor.showsSecond)
    }
}

/// A small main window, so that a theme shows what it does to a page.
private struct AUVThemePageSample<Card: View>: View {
    let agent, name: String
    let isChinese: Bool
    @ViewBuilder let card: () -> Card

    var body: some View { Content(agent: agent, name: name, isChinese: isChinese, card: card).auvThemedPage(agent) }

    private struct Content: View {
        @Environment(\.auvThemePage) private var page
        @Environment(\.colorScheme) private var colorScheme
        let agent, name: String
        let isChinese: Bool
        @ViewBuilder let card: () -> Card

        var body: some View {
            let green = AgentConnectionIndicatorPalette.connected(isDark: colorScheme == .dark, increasedLightContrast: true)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach([agent] + AUVThemeBoard.agents.filter { $0 != agent }.prefix(4), id: \.self) { other in
                        HStack(spacing: 6) {
                            AUVThemedLogo(providerID: other, tint: green, isWell: true, diameter: 15)
                            Capsule().fill(Color.primary.opacity(other == agent ? 0.5 : 0.22)).frame(width: 40, height: 5)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 27)
                        .background {
                            if other == agent {
                                AUVThemePanelShape(radius: min(6, page?.radius ?? 6), cell: page?.cell ?? 0)
                                    .fill(page?.accent.color.opacity(0.18) ?? Color.primary.opacity(0.1))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(width: 112)
                Rectangle().fill(UMAVisualStyle.separator.opacity(0.7)).frame(width: 1)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        AUVThemedLogo(providerID: agent, tint: green, isWell: true, diameter: 20)
                        Text(name).font(AUVLookType.display(14, standard: .system(size: 14, weight: .semibold)))
                        Circle().fill(green).frame(width: 5, height: 5)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 20)
                    card().environment(\.auvThemeCardGround, page?.panel)
                    HStack(spacing: 7) {
                        ForEach(["1.26B", "3.84B", "$186"], id: \.self) { figure in
                            Text(figure).font(page?.number(17) ?? UsageGaugeTypography.number(size: 17)).fontDesign(nil)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .usageGaugeSurface(cornerRadius: 9)
                        }
                    }
                    .frame(height: 40)
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "link").foregroundStyle(page?.accent.color ?? .secondary)
                            Text(isChinese ? "连接与来源" : "Connection").fontWeight(.semibold)
                            Spacer(minLength: 0)
                            Text(isChinese ? "说明" : "Details").foregroundStyle(page?.accent.color ?? .accentColor)
                        }
                        HStack {
                            Text(isChinese ? "更新于" : "Updated").foregroundStyle(.secondary)
                            Text(isChinese ? "刚刚" : "just now")
                            Spacer(minLength: 0)
                            Text(isChinese ? "刷新" : "Refresh").foregroundStyle(.white).padding(.horizontal, 9).frame(height: 18)
                                .background(AUVThemePanelShape(radius: min(5, page?.radius ?? 5), cell: page?.cell ?? 0).fill(page?.button.color ?? .accentColor))
                        }
                    }
                    .font(.system(size: 11))
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity)
                    .usageGaugeSurface(cornerRadius: 9)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
            }
            .background(AUVThemeCanvas())
        }
    }
}

/// Everything a person can set about their theme.
struct AUVThemePane: View {
    @ObservedObject var editor: AUVThemeEditor
    @ObservedObject private var store: AUVThemeStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsMore = false
    /// Folded once there is a character, until it is asked for.
    @State private var paintsAgain = false
    private let language: AppLanguage
    private let say: Words

    init(editor: AUVThemeEditor, language: AppLanguage) {
        self.editor = editor
        store = editor.store
        self.language = language
        say = Words(zh: language == .simplifiedChinese)
    }

    private var theme: AUVTheme { editor.slot.theme }
    private var info: AUVThemeShelf.Info? { store.info(theme.art) }

    var body: some View {
        VStack(spacing: 0) {
            AUVThemeHeader(editor: editor, zh: say.zh)
            Picker(say("Change", "调整"), selection: $editor.tab.afterUpdate) {
                Text(say("Themes", "主题库")).tag(AUVThemeEditor.Tab.library)
                Text(say("Make", "制作")).tag(AUVThemeEditor.Tab.make)
                if editor.slot.mode == .own {
                    Text(say("Colour", "颜色")).tag(AUVThemeEditor.Tab.colour)
                    Text(say("Layout", "布局")).tag(AUVThemeEditor.Tab.layout)
                    Text(say("Type", "字体")).tag(AUVThemeEditor.Tab.figure)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .accessibilityIdentifier("uma.theme-editor.tab")
            Form { sections }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        }
    }

    /// The other pages are for a theme of one's own.
    private var tab: AUVThemeEditor.Tab { editor.slot.mode == .own || editor.tab == .library ? editor.tab : .make }

    @ViewBuilder private var sections: some View {
        if tab == .library {
            AUVThemeLibraryPane(editor: editor, zh: say.zh)
        } else {
            if tab == .make { mode }
            switch tab {
            case .library: EmptyView()
            case .make: make
            case .colour: colour
            case .layout: layout
            case .figure: figure
            }
        }
    }

    private var mode: some View {
        SettingsPaneSection(title: say("Theme", "主题"), footer: modeNote) {
            segments(say("Theme", "主题"), Binding(get: { editor.slot.mode }, set: editor.setMode),
                   (editor.agent == nil ? [] : [(.follow, say("Same as All", "跟随全部"))])
                       + [(.plain, say("Standard", "标准外观")), (.own, say("My theme", "自己的主题"))])
            .accessibilityIdentifier("uma.settings.themes.mode")
            if store.saveFailed { problem(say("The theme could not be saved to disk. AUV tries again after the next change.", "主题没能存到磁盘。下次改动时 AUV 会再试。")) }
        }
    }

    private var modeNote: String {
        switch editor.slot.mode {
        case .follow: say("This agent looks like All. Pick “My theme” to give it one of its own.", "这个智能体和“全部”一样。选“自己的主题”就能单独设计。")
        case .plain: say("Drawn in AUV's Standard look. Pick “My theme” to design your own.", "用 AUV 的标准外观。选“自己的主题”就能自己设计。")
        case .own: say("For its page, its drop-down row and its desktop card.", "页面、下拉菜单和桌面卡片一起换。")
        }
    }

    // MARK: Make

    /// From one's own picture to a theme: an AI paints it, AUV cuts it up,
    /// and the colours follow.
    @ViewBuilder private var make: some View {
        if editor.slot.mode == .own, info?.hasCharacter == true, !paintsAgain, !store.themes.prompt.isWhole || sheets.allSatisfy { $0 == .phone || isThere($0) } {
            SettingsPaneSection(title: say("1  Have your AI paint it", "1　让 AI 画")) {
                HStack {
                    Text(say("Another one, or a change to this one", "想换一张，或再改一改"))
                    Spacer()
                    Button(say("Show the Prompt", "打开提示词")) { paintsAgain = true }
                }
            }
        } else {
            ask
        }
        picture
        if editor.slot.mode == .own, info != nil {
            schemes
            credit
        }
    }

    private var ask: some View {
        let ask = store.themes.prompt
        return SettingsPaneSection(title: say("1  Have your AI paint it", "1　让 AI 画"), footer: say(
            "Send your picture, the template and the prompt to Gemini, ChatGPT or Doubao. Not happy with it? Tell the AI what to change: the layout stays. AUV itself sends nothing.",
            "把您的图、模板图和提示词一起发给 Gemini、ChatGPT 或豆包。不满意就直接告诉它改哪里，版式会保持不变。AUV 自己不会发送任何东西。")) {
            segments(say("Pictures", "画几张"), pick(\.isWhole), [(true, say("Whole theme", "整套主题")), (false, say("One picture", "只画一张"))])
            AUVLookMenuPicker(title: say("Style", "画风"), options: AUVThemePrompt.Style.allCases.map { ($0, AUVThemePrompt.styleName($0, say.zh)) }, selection: pick(\.style))
            if ask.style == .own {
                TextField(say("Medium", "媒介"), text: words(\.medium), prompt: Text(say("such as: embroidery", "比如：刺绣")))
                TextField(say("Line", "线条"), text: words(\.line), prompt: Text(say("such as: visible stitches", "比如：看得见针脚的轮廓")))
                TextField(say("Colouring", "上色"), text: words(\.colouring), prompt: Text(say("such as: one thread colour a part", "比如：每块一种线色")))
                TextField(say("Texture", "质感"), text: words(\.texture), prompt: Text(say("such as: cotton cloth", "比如：棉布底纹")))
            }
            AUVLookMenuPicker(title: say("Temper", "性格"), options: AUVThemePrompt.Mood.allCases.map { ($0, AUVThemePrompt.moodName($0, say.zh)) }, selection: pick(\.mood))
            TextField(say("Character and wishes", "设定和要求"), text: words(\.wishes), prompt: Text(say("such as: a lazy dragon, keep the tail", "比如：怕麻烦的龙女，保留尾巴")), axis: .vertical)
            TextField(say("Colours", "配色"), text: words(\.colours), prompt: Text(say("Empty: from the character", "留空就从角色身上取")), axis: .vertical)
            if ask.isWhole { choice(say("Versions of each", "每种画几版"), pick(\.versions), [(1, "1"), (2, "2")]) }
            if ask.change > 0 || ask.isWhole {
                if !ask.isWhole { Toggle(say("Make it move", "角色会动"), isOn: pick(\.moves)) }
                if ask.moves || ask.isWhole {
                    TextField(say("What it is doing", "在做什么"), text: Binding(get: { store.themes.prompt.actions[editor.agent ?? ""] ?? "" }, set: { text in
                        editor.changePrompt { $0.actions[editor.agent ?? ""] = text.isEmpty ? nil : text }
                    }), prompt: Text(AUVThemePrompt.idea(for: editor.agent, say.zh)), axis: .vertical)
                }
            }
            if ask.isWhole {
                ForEach(Array(sheets.enumerated()), id: \.element) { index, sheet in
                    AUVThemeSheetRow(editor: editor, sheet: sheet, number: index + 1, language: language, isDone: editor.slot.mode == .own && isThere(sheet))
                }
            } else { HStack(spacing: 12) {
                AUVThemeTemplate(prompt: ask)
                    .onDrag { editor.templateFile(named: say("AUV template", "AUV 模板图")) }
                    .help(say("Drag it into the AI's window", "可以直接拖进 AI 的窗口"))
                    .accessibilityLabel(say("Template", "模板图"))
                VStack(alignment: .leading, spacing: 6) {
                    Button(say("Copy Prompt", "复制提示词")) { editor.copyPrompt(language) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("uma.settings.themes.copy-prompt")
                    HStack(spacing: 8) {
                        Button(say("Copy Template", "复制模板图")) { editor.copyTemplate() }
                        Button(say("Save Template…", "存模板图…")) { editor.saveTemplate(named: say("AUV template", "AUV 模板图")) }
                    }
                }
                Spacer(minLength: 0)
            } }
            noteRow(isAboutPrompt: true)
            DisclosureGroup(say("More options", "更多选项"), isExpanded: $showsMore) { more }
        }
    }

    /// The moving one is only asked for where something shows it.
    private var sheets: [AUVThemeReader.Sheet] { AUVThemeReader.Sheet.allCases.filter { $0 != .phone || store.moreBoard != nil } }

    private func isThere(_ sheet: AUVThemeReader.Sheet) -> Bool {
        switch sheet {
        case .idle: info?.has(0) == true && info?.has(4) == true
        case .body: info?.body() != nil
        case .extras: info?.has(3) == true && info?.face(0) != nil
        case .phone: info?.phone() != nil
        }
    }

    @ViewBuilder private var more: some View {
        let ask = store.themes.prompt
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(say("Amount of change", "变化程度"))
                Spacer()
                Text("\(ask.change)  \(AUVThemePrompt.changeName(ask.change, say.zh))").foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { Double(ask.change) }, set: { value in editor.changePrompt { $0.change = Int(value.rounded()) } }), in: 0...5, step: 1) {
                EmptyView()
            } minimumValueLabel: { Text(say("True to it", "忠实原图")).font(AUVType.caption)
            } maximumValueLabel: { Text(say("Fits AUV", "适配 AUV")).font(AUVType.caption) }
                .labelsHidden()
                .accessibilityLabel(say("Amount of change", "变化程度"))
            Text(AUVThemePrompt.changeNote(ask.change, say.zh)).font(AUVType.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !ask.isWhole { TextField(say("Background", "背景"), text: words(\.scene), prompt: Text(say("Empty for none", "留空就不要背景")), axis: .vertical) }
        choice(say("Ground to cut from", "抠图底色"), pick(\.key), [(.magenta, say("Magenta", "洋红")), (.green, say("Green", "绿色"))])
        if !ask.isWhole {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(say("The whole prompt", "提示词全文"))
                    Spacer()
                    if ask.rewritten != nil {
                        Button(say("Back to the Standard Text", "恢复标准模板")) { editor.changePrompt { $0.rewritten = nil } }.controlSize(.small)
                    }
                }
                TextEditor(text: Binding(get: { ask.text(language, for: editor.agent) }, set: { text in
                    editor.changePrompt { $0.rewritten = text == $0.standard(language, for: editor.agent) ? nil : text }
                }))
                .font(.system(size: 12))
                .frame(height: 200)
                .accessibilityLabel(say("The whole prompt", "提示词全文"))
                if ask.rewritten != nil {
                    Text(say("You changed the text, so the choices above no longer affect it.", "您改过全文，上面的选项不再影响它。")).font(AUVType.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var place: String {
        let note = editor.store.placeNote()
        return say(note?.0 ?? "Pictures stay on this Mac.", note?.1 ?? "图片只留在这台 Mac。")
    }

    private var picture: some View {
        SettingsPaneSection(title: say("2  Put it in", "2　放进来"), footer: say(
            "Or drag them anywhere onto this window: large pictures, single ones, a folder, a .zip or a .auvtheme. AUV cuts them up by itself; an ordinary photo, a GIF or a short film works too. ",
            "也可以直接拖到这个窗口的任何地方：大图、单张、文件夹、.zip 或 .auvtheme。AUV 会自动切好，普通照片、GIF 和短视频也能放。") + place) {
            HStack(spacing: 8) {
                Button(editor.chosen.map { say("Replace “\(AUVThemePieces.name($0, false))”…", "换“\(AUVThemePieces.name($0, true))”这张…") } ?? say("Choose Pictures…", "放入图片…")) { editor.choosePicture() }
                    .accessibilityIdentifier("uma.settings.themes.picture")
                Button(say("Paste", "粘贴")) { editor.pastePicture() }
                if info?.hasCharacter != true { Button(say("Try the Cat", "用橘猫试试")) { editor.useExample() } }
                if editor.isReading { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            .disabled(editor.isReading)
            noteRow(isAboutPrompt: false)
            if editor.slot.mode == .own, let info, info.hasCharacter {
                poses(info)
                if let piece = editor.piece, info.parts.contains(piece), piece != .photo { AUVThemeStage(editor: editor, part: piece, zh: say.zh) } else if editor.piece == nil {
                    slider(say("Size", "大小"), \.characterSize, \.sizes, 60...142)
                    slider(say("Shown from the head down", "从头往下露出"), \.characterCrop, \.crops, 20...100)
                    if let state = editor.state { slider(say("Left or right", "往左或往右"), nil, \.shifts, AUVTheme.shiftRange).id(state) }
                }
            }
        }
    }

    private var schemes: some View {
        SettingsPaneSection(title: say("3  Choose the colours", "3　选配色"), footer: say("The whole page goes with it, light and dark. Each colour can be changed under Colour.", "整个页面一起变，浅色深色都有。想自己调，去“颜色”页。")) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(store.schemes(for: theme.art)) { scheme in
                    AUVThemeSchemeChip(theme: theme, scheme: scheme, hue: info?.hue, isDark: editor.editsDark, name: name(scheme)) { editor.edit { scheme.dress(&$0) } }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var credit: some View {
        SettingsPaneSection(title: say("4  Whose character it is", "4　署名"), footer: say("Kept in the theme and in every file made from it.", "跟着主题走，存成文件、发给别人时都带着。")) {
            TextField(say("Artist", "原作者"), text: credited(\.artist)).accessibilityIdentifier("uma.theme-editor.credit-artist")
            TextField(say("Source", "来源"), text: credited(\.source), prompt: Text(verbatim: "https://"))
            TextField(say("Terms of use", "使用条件"), text: credited(\.terms), prompt: Text(say("Such as: non-commercial use only", "比如：仅限非商用")))
        }
    }

    private func credited(_ path: WritableKeyPath<AUVThemeCredit, String>) -> Binding<String> {
        Binding(get: { theme.credit[keyPath: path] }, set: { value in editor.edit("credit") { $0.credit[keyPath: path] = value } })
    }

    private func name(_ scheme: AUVThemeScheme) -> String {
        switch scheme.source {
        case .automatic: say("Automatic", "自动")
        case .picture: say("From the AI", "AI 配的")
        case .character: AUVThemeColor(hex: scheme.light.main).map { AUVThemeScheme.name($0, say.zh) } ?? ""
        }
    }

    /// Every picture in its place. The one that was clicked is changed alone,
    /// without one all expressions are.
    private func poses(_ info: AUVThemeShelf.Info) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(say("Click one to change it alone; drag one onto another to change them round. Faces look right, to the figure.", "点一张，单独调它；拖到另一张上，两张对换。脸要朝右，对着数字。"))
                .font(AUVType.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            AUVThemePieces(editor: editor, info: info, zh: say.zh, showsSecond: store.themes.prompt.isWhole && store.themes.prompt.versions == 2)
            HStack(spacing: 8) {
                if let part = editor.chosen {
                    if info.parts.contains(part), part != .photo {
                        let kind = info.parts.filter { AUVThemePieces.isAlike($0, part) }
                        Button(say("Turn It", "翻转这张")) { editor.edit { $0.turn(part) } }
                        if kind.count > 1 { Button(say("Turn All of These", "这一组都翻转")) { editor.edit { theme in kind.forEach { theme.turn($0) } } } }
                    }
                    if let state = editor.state {
                        if theme.isTuned(state) { Button(say("Same as the Others", "和其他张一样")) { editor.edit { $0.evenOut(state) } } }
                    }
                    if info.parts.contains(part) { Button(say("Delete", "删除")) { editor.remove(part) } }
                    Spacer(minLength: 0)
                    Button(say("Change All", "全部一起调")) { editor.choose(nil) }
                } else {
                    Button(say("Turn All", "全部翻转")) { editor.edit { $0.flips.toggle() } }
                    Spacer(minLength: 0)
                }
            }
            .controlSize(.small)
        }
    }

    // MARK: Colour

    @ViewBuilder private var colour: some View {
        let isDark = editor.editsDark, set = isDark ? say(", Dark", "（深色）") : say(", Light", "（浅色）")
        SettingsPaneSection(title: say("Light and Dark", "明暗"), footer: theme.shade == .system
            ? say("Light and dark each have colours of their own. Switch between them above the test board.", "浅色和深色各有一套颜色，在左上角切换。") : nil) {
            segments(say("Light and Dark", "明暗"), editor.binding(\.shade), [(.system, say("As the system", "跟随系统")), (.light, say("Light", "浅色")), (.dark, say("Dark", "深色"))])
            switch editor.stuck {
            case .tooDeep: problem(say("Cannot switch between light and dark: the light background is too dark. Choose a lighter one, or fix the theme to Dark.",
                                       "自动深浅切换无法使用，主背景颜色过深。换浅一点的颜色，或把明暗固定为深色。"))
            case .tooPale: problem(say("Cannot switch between light and dark: the dark background is too light. Choose a darker one, or fix the theme to Light.",
                                       "自动深浅切换无法使用，深色的主背景颜色过浅。换深一点的颜色，或把明暗固定为浅色。"))
            case nil: EmptyView()
            }
        }
        SettingsPaneSection(title: say("Page", "页面") + set) {
            color(say("Background", "主背景"), \.page) { $1.ground }
            color(say("Panels", "面板"), \.panel) { $1.panel }
            color(say("Text", "文字"), \.text) { $1.text ?? ($1.isDark ? AUVThemePalette.nearWhite : AUVThemePalette.nearBlack) }
            color(say("Icons, links and buttons", "图标、链接和按钮"), \.accent) { $1.accent }
            if editor.page(isDark: isDark).isHardToRead {
                problem(say("The text or icons are too close to the background to read well.", "文字或图标和背景颜色太接近，可能看不清。"))
            }
        }
        SettingsPaneSection(title: say("Card", "卡片") + set) {
            if info?.hasPhoto == true {
                choice(say("What is left", "剩余部分"), \.fill, [(.flat, say("Flat colour", "纯色")), (.picture, say("Picture", "图片"))])
            }
            color(say("What is left", "剩余部分"), \.main) { palette, _ in palette.main }
            color(say("Ground", "底色"), \.ground) { palette, _ in palette.ground }
            color(say("Frame (7D)", "外框（7D）"), \.frame) { palette, _ in palette.frame(.plenty) }
            color(say("Figure and words", "数字和文字"), \.figure) { palette, _ in palette.ink }
            Toggle(say("Amber under half, red under a fifth", "不到一半用琥珀色，快用完用红色"), isOn: editor.binding(\.warns))
        }
        SettingsPaneSection(title: say("Opacity", "不透明度")) {
            slider(say("What is left", "剩余部分"), \.fillOpacity, 0...100)
            slider(say("Ground", "底色"), \.groundOpacity, 0...100)
            slider(say("Frame (7D)", "外框（7D）"), \.frameOpacity, 0...100)
        }
    }

    // MARK: Layout

    @ViewBuilder private var layout: some View {
        if info?.hasCharacter == true, theme.showsCharacter {
            SettingsPaneSection(title: say("Main Window", "主窗口立绘"), footer: theme.portrait == .back
                ? say("On a narrow page it stands at the head.", "页面较窄时改放页首。") : nil) {
                // Two rows of one choice: the whole page, or a place on it.
                posters
                choice(say("On the page", "放在页面上"), \.portrait,
                       [(.side, say("Sidebar", "侧栏")), (.top, say("Page head", "页首")), (.back, say("Behind", "背景")), (.none, say("None", "不要"))])
            }
            if theme.portrait.poster != nil { poster }
        }
        SettingsPaneSection(title: say("Start From", "一键布局")) {
            HStack(spacing: 8) {
                Button(say("Standard", "标准")) { editor.edit { $0.arrange(.standard) } }
                Button(say("Minimal", "极简")) { editor.edit { $0.arrange(.minimal) } }
                Spacer(minLength: 0)
            }
        }
        if info?.hasCharacter == true {
            SettingsPaneSection(title: say("Character", "角色")) {
                Toggle(say("Show the character", "显示角色"), isOn: editor.binding(\.showsCharacter))
                Toggle(say("Always moving a little", "一直轻轻动"), isOn: editor.binding(\.moves))
                Toggle(say("White sticker edge", "白色贴纸边"), isOn: editor.binding(\.sticker))
            }
        }
        SettingsPaneSection(title: say("Texture", "质感"), footer: theme.texture == .pixel
            ? say("Character, level, frame and figure share one grid. Small text and logos stay sharp.", "角色、用量、外框和数字落在同一张格子上。小字和标志保持清晰。") : nil) {
            segments(say("Texture", "质感"), editor.binding(\.texture), [(.smooth, say("As it is", "原样")), (.pixel, say("Pixels", "像素"))])
            if theme.texture == .pixel {
                choice(say("Pixel size", "像素大小"), \.cell, [(.fine, say("Fine", "细")), (.medium, say("Medium", "中")), (.coarse, say("Coarse", "粗"))])
            }
        }
        SettingsPaneSection(title: say("Agent Avatar", "Agent 头像"), footer: say("In the sidebar and beside the agent's name on its page. The card's icon is set on its own.", "用在侧栏和页面标题。卡片里的图标在下面单独设置。")) {
            segments(say("Avatar", "头像"), editor.binding(\.avatar), [(.logo, say("Logo", "标志")), (.face, say("Face", "角色头像")), (.own, say("My own", "自己的图"))])
            if theme.avatar == .own {
                Button(info?.hasAvatar == true ? say("Choose Another Picture…", "换一张图片…") : say("Choose Picture…", "选择图片…")) { editor.chooseIcon(isAvatar: true) }
            }
            if theme.avatar == .face, info?.hasCharacter != true, info?.face(0) == nil {
                Text(say("Put in a character under Make first; until then the logo is shown.", "先在“制作”页放入角色，之前显示标志。")).font(AUVType.caption).foregroundStyle(.secondary)
            }
        }
        SettingsPaneSection(title: say("Card", "卡片"), footer: say("The Minimalist mode shows a small version of the character in place of the icon.", "桌面助手的极简模式用迷你版的角色代替图标。")) {
            choice(say("Frame (7D)", "外框（7D）"), \.frame, [(.wrap, say("L shape", "L 形")), (.bar, say("Bar", "底条")), (.line, say("Line", "细线")), (.none, say("None", "不要"))])
            choice(say("Icon", "图标"), \.icon, [(.logo, say("Logo", "标志")), (.face, say("Face", "角色头像")), (.own, say("My own", "自己的图")), (.none, say("None", "不要"))])
            if theme.icon == .own {
                Button(info?.hasMark == true ? say("Choose Another Icon…", "换一张图标…") : say("Choose Icon…", "选择图标…")) { editor.chooseIcon() }
            }
            AUVLookMenuPicker(title: say("Level's edge", "用量边缘"), options: [
                (.round, say("Rounded", "圆角")), (.flat, say("Straight", "直边")), (.wave, say("Wave", "波浪")), (.cloud, say("Cloud", "云朵")),
                (.saw, say("Saw", "锯齿")), (.pixel, say("Steps", "像素")), (.soft, say("Fade", "渐隐")),
            ], selection: editor.binding(\.edge))
            slider(say("Corners", "卡片圆角"), \.radius, 0...18, unit: "")
            Toggle(say("Show reset times", "显示重置时间"), isOn: editor.binding(\.showsReset))
            Toggle(say("Show the 7D figure", "显示 7D 数字"), isOn: editor.binding(\.showsWeek))
        }
    }

    /// Every poster there is, as it looks with this character.
    private var posters: some View {
        var plain = theme
        plain.portrait = .big
        let samples = Samples(editor: editor, say: say), agent = editor.agent ?? "claude-code", key = "\(AUVThemeStash.stable(plain))/\(agent)/\(say.zh)", reading = samples.reading(agent, 64, 71), words = samples.words(reading), rivals = samples.others(agent)
        return VStack(alignment: .leading, spacing: 8) {
            Text(say("Poster", "整页海报"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(AUVPosterStyle.allCases, id: \.self) { style in
                    let isChosen = theme.portrait.poster == style, title = style.title(isChinese: say.zh)
                    Button { editor.edit { $0.portrait = AUVTheme.Portrait(rawValue: style.rawValue) ?? .big } } label: {
                        VStack(spacing: 4) {
                            AUVPosterThumb(key: "\(style.rawValue)/\(key)", size: CGSize(width: 864, height: 600), keeps: true) {
                                AUVPosterPage(style: style, providerID: agent, reading: reading, words: words, theme: plain, tall: 200, others: rivals, density: 0.45)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isChosen ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: isChosen ? 2.5 : 0.5))
                            Text(title).font(AUVType.caption).fontWeight(isChosen ? .semibold : .regular)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
    }

    /// AUV lays a poster out itself; this is for whoever wants it otherwise.
    @ViewBuilder private var poster: some View {
        if theme.portrait.poster == .versus {
            let samples = Samples(editor: editor, say: say)
            SettingsPaneSection(title: say("Poster: Opponent", "海报：对手")) {
                AUVLookMenuPicker(title: say("Opponent", "对手"), options: [("", say("Next agent", "下一个智能体"))] + samples.others(editor.agent ?? "claude-code").map { ($0.providerID, samples.name($0.providerID)) }, selection: editor.binding(\.poster.rival))
            }
        }
        // The prints show its face only.
        if theme.portrait.poster != .pop { SettingsPaneSection(title: say("Poster: Character", "海报：人物"), footer: say("Or drag it in the preview.", "也可以在预览里直接拖动。")) {
            slider(say("Size", "大小"), \.poster.zoom, AUVTheme.Poster.zooms)
            slider(say("Left and right", "左右"), \.poster.x, AUVTheme.Poster.moves)
            slider(say("Up and down", "上下"), \.poster.y, AUVTheme.Poster.moves)
            slider(say("Slant", "倾斜"), \.poster.tilt, AUVTheme.Poster.tilts, unit: "°")
        } }
        SettingsPaneSection(title: say("Poster: Figure and Colours", "海报：数字和颜色")) {
            slider(say("Figure size", "数字大小"), \.poster.numberSize, AUVTheme.Poster.numberSizes)
            if theme.portrait.poster == .big { choice(say("Figure", "数字"), \.poster.isNumberInFront, [(false, say("Behind the character", "人物后面")), (true, say("In front", "人物前面"))]) }
            if theme.portrait.poster?.isWhole != true { choice(say("Background", "背景"), \.poster.back, [(.own, say("Automatic", "自动")), (.dots, say("Dots", "网点")), (.rays, say("Rays", "放射线")), (.plain, say("Plain", "纯色"))]) }
            if let ink = store.posterInk(theme) {
                posterColor(say("Main colour", "主色"), \.poster.main, ink.main)
                posterColor(say("Ground", "底色"), \.poster.ground, ink.ground)
                posterColor(say("Figure", "数字"), \.poster.number, ink.number)
            }
            if theme.poster != .init() {
                HStack { Spacer(); Button(say("All Automatic", "全部恢复自动")) { editor.edit { $0.poster = .init() } }.controlSize(.small) }
            }
        }
    }

    private func posterColor(_ title: String, _ path: WritableKeyPath<AUVTheme, String>, _ shown: AUVThemeColor) -> some View {
        colorRow(title, isOwn: !theme[keyPath: path].isEmpty, shown: shown) { new in editor.edit(new == nil ? "" : "poster \(title)") { $0[keyPath: path] = new ?? "" } }
    }

    // MARK: Figure

    @ViewBuilder private var figure: some View {
        SettingsPaneSection(title: say("Text", "文字")) {
            choice(say("Typeface", "字体"), \.textFont, [(.system, say("Standard", "标准")), (.serif, say("Serif", "衬线")), (.round, say("Round", "圆体")), (.mono, say("Mono", "等宽"))])
        }
        SettingsPaneSection(title: say("Figure", "数字"), footer: say(
            "Automatic picks black or white, then a soft light behind it, then an outline where you can see through the card.",
            "自动：先选黑字或白字，不够清楚再垫一层光；底色透明时改用描边。")) {
            choice(say("Place", "位置"), \.figurePlace, [(.follow, say("Beside the character", "跟着角色")), (.right, say("On the right", "固定在右"))])
            slider(say("Size", "大小"), \.figureSize, 80...150)
            choice(say("Typeface", "字体"), \.figureFont, [(.system, say("Standard", "标准")), (.serif, say("Serif", "衬线")), (.heavy, say("Heavy", "特粗")), (.round, say("Round", "圆体")), (.own, say("Other", "其他"))])
            if theme.figureFont == .own {
                AUVLookMenuPicker(title: say("This Mac's typefaces", "这台 Mac 上的字体"),
                                  options: [("", say("Choose…", "请选择…"))] + Self.families.map { ($0, $0) }, selection: editor.binding(\.figureFamily))
            }
            choice(say("Legibility", "清晰度"), \.legibility, [(.automatic, say("Automatic", "自动")), (.outline, say("Outline", "描边")), (.plate, say("Plate", "底板")), (.plain, say("None", "不处理"))])
        }
    }

    private static let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    // MARK: Prompt

    private func words(_ path: WritableKeyPath<AUVThemePrompt, String>) -> Binding<String> {
        Binding(get: { store.themes.prompt[keyPath: path] }, set: { value in editor.changePrompt { $0[keyPath: path] = value } })
    }
    private func pick<Value: Equatable>(_ path: WritableKeyPath<AUVThemePrompt, Value>) -> Binding<Value> {
        Binding(get: { store.themes.prompt[keyPath: path] }, set: { value in editor.changePrompt { $0[keyPath: path] = value } })
    }

    // MARK: Pieces

    @ViewBuilder private func noteRow(isAboutPrompt: Bool) -> some View {
        if let note = editor.note, note != .sheet, note != .opened, (note == .copied || note == .copiedTemplate) == isAboutPrompt {
            let text = note.text(say.zh)
            if note.isProblem { problem(text) } else { Text(text + (editor.keptRest ? say(" The small versions and colours stayed as they were.", "这次没画的迷你版或色块，沿用原来的。") : "")).font(AUVType.caption).foregroundStyle(.secondary) }
            if editor.shortfall != nil {
                HStack {
                    Text(say("The layout is not as asked.", "版式和要求不一样。")).font(AUVType.caption).foregroundStyle(.secondary)
                    Button(say("Copy a Correction for the AI", "复制给 AI 的修改要求")) { editor.copyCorrection(language) }
                        .controlSize(.small)
                        .accessibilityIdentifier("uma.settings.themes.copy-correction")
                }
            }
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(AUVType.caption).foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func slider(_ title: String, _ path: WritableKeyPath<AUVTheme, Double>, _ range: ClosedRange<Double>, unit: String = "%") -> some View {
        AUVNotchedSlider(title: title, value: Binding(get: { editor.slot.theme[keyPath: path] }, set: { new in editor.edit("\(title)") { $0[keyPath: path] = new.rounded() } }),
                         range: range, unit: unit, titleWidth: say.zh ? 116 : 168, keys: editor.keys)
    }

    /// For the state that is being changed, or for all.
    private func slider(_ title: String, _ all: WritableKeyPath<AUVTheme, Double>?, _ each: WritableKeyPath<AUVTheme, [Double]>, _ range: ClosedRange<Double>) -> some View {
        AUVNotchedSlider(title: title, value: Binding(
            get: { all.map { editor.value($0, each) } ?? editor.state.map { theme[keyPath: each][$0] } ?? 0 },
            set: { new in
                if let all { editor.set(all, each, title, to: new) } else if let state = editor.state { editor.edit("\(title) \(state)") { $0[keyPath: each][state] = new.rounded() } }
            }), range: range, titleWidth: say.zh ? 116 : 168, keys: editor.keys)
    }

    private func choice<Value: Hashable & Sendable>(_ title: String, _ path: WritableKeyPath<AUVTheme, Value>, _ options: [(Value, String)]) -> some View {
        choice(title, editor.binding(path), options)
    }

    /// The only choice of its section, which has said already what it is.
    private func segments<Value: Hashable & Sendable>(_ title: String, _ selection: Binding<Value>, _ options: [(Value, String)]) -> some View {
        HStack(spacing: 0) {
            Picker(title, selection: selection.afterUpdate) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
                .auvSegmentedStyle()
                .labelsHidden()
                .fixedSize()
            Spacer(minLength: 0)
        }
    }

    /// Side by side where there is room, else a menu.
    @ViewBuilder
    private func choice<Value: Hashable & Sendable>(_ title: String, _ selection: Binding<Value>, _ options: [(Value, String)]) -> some View {
        let either = ViewThatFits(in: .horizontal) {
            Picker(title, selection: selection.afterUpdate) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
                .auvSegmentedStyle()
                .fixedSize()
            AUVLookMenuPicker(title: title, options: options.map { ($0.0, $0.1) }, selection: selection)
        }
        // The other looks' controls carry their title themselves.
        if AUVLook.current.isStandard { LabeledContent(title) { either.labelsHidden() } } else { either }
    }

    /// A colour AUV chooses until the person does.
    private func color(_ title: String, _ ink: WritableKeyPath<AUVTheme.Inks, String>, _ automatic: (AUVThemePalette, AUVThemePage) -> AUVThemeColor) -> some View {
        let isDark = editor.editsDark, inks: WritableKeyPath<AUVTheme, AUVTheme.Inks> = isDark ? \.dark : \.light
        let path = inks.appending(path: ink)
        let shown = automatic(AUVThemePalette(theme: theme, isDark: isDark, hue: info?.hue), editor.page(isDark: isDark))
        return colorRow(title, isOwn: !theme[keyPath: path].isEmpty, shown: shown) { new in editor.edit(new == nil ? "" : title) { $0[keyPath: path] = new ?? "" } }
    }

    private func colorRow(_ title: String, isOwn: Bool, shown: AUVThemeColor, _ set: @escaping (String?) -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if isOwn {
                Button(say("Automatic", "自动")) { set(nil) }.controlSize(.small)
            } else {
                Text(say("Automatic", "自动")).font(AUVType.caption).foregroundStyle(.secondary)
            }
            ColorPicker(title, selection: Binding(get: { shown.cg() }, set: { new in
                guard let new = new.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
                      let parts = new.components, parts.count >= 3 else { return }
                let color = AUVThemeColor(min(1, max(0, parts[0])), min(1, max(0, parts[1])), min(1, max(0, parts[2])))
                set(color.hex)
            }), supportsOpacity: false)
            .labelsHidden()
        }
    }
}

/// The template, small; drawn again only when it changes.
private struct AUVThemeTemplate: View {
    let prompt: AUVThemePrompt
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 2).resizable().scaledToFit() } else { Color.clear }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: "\(prompt.key) \(prompt.scene.isEmpty) \(prompt.isMoving)") { image = prompt.template()?.limited(to: 136) }
    }
}

/// One set of colours as it will look: a page with a card on it.
private struct AUVThemeSchemeChip: View {
    let theme: AUVTheme
    let scheme: AUVThemeScheme
    let hue: Double?
    let isDark: Bool
    let name: String
    let choose: () -> Void

    var body: some View {
        var dressed = theme
        scheme.dress(&dressed)
        let palette = AUVThemePalette(theme: dressed, isDark: isDark, hue: hue), page = AUVThemePage(palette), isOn = scheme.isWorn(by: theme)
        return Button(action: choose) {
            VStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 5) {
                    ZStack(alignment: .leading) {
                        Capsule().fill((palette.inks.ground.isEmpty ? page.panel : palette.ground).color)
                        Capsule().fill(palette.main.color).frame(width: 34)
                    }
                    .frame(height: 16)
                    Circle().fill(page.accent.color).frame(width: 9, height: 9)
                }
                .padding(7)
                .frame(width: 66)
                .background(page.ground.color, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), lineWidth: isOn ? 2.5 : 1))
                Text(name).font(AUVType.caption).foregroundStyle(isOn ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
