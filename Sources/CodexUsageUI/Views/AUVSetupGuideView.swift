import AppKit
import SwiftUI

/// The setup guide: one page at a time, one thing on each. Its head is a gauge
/// of its own, in the material of the look in use, that fills as things fall
/// into place.
public struct AUVSetupGuideView: View {
    public static let size = CGSize(width: 400, height: 580)
    public static func title(_ language: AppLanguage) -> String { AUVSetupCopy(language: language).windowTitle }

    @ObservedObject private var guide: AUVSetupGuide
    @ObservedObject private var store: UsageStore
    @ObservedObject private var themes = AUVThemeStore.shared

    public init(guide: AUVSetupGuide, store: UsageStore) {
        self.guide = guide
        self.store = store
    }

    public var body: some View {
        AUVSetupPages(guide: guide, language: store.language)
            // It grows as its window does, over into the main one.
            .frame(minWidth: Self.size.width, maxWidth: .infinity, minHeight: Self.size.height, maxHeight: .infinity)
            .background(AUVThemeCanvas())
            .auvThemedPage(themedAgent)
            .environment(\.locale, store.language.locale)
            .auvLookRoot()
    }

    /// In the person's own look the guide wears a theme of theirs: the
    /// first agent's that has one.
    private var themedAgent: String? {
        guide.offered.first { themes.theme(for: $0.rawValue) != nil }?.rawValue
    }
}

struct AUVSetupPages: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var guide: AUVSetupGuide
    let language: AppLanguage

    private var copy: AUVSetupCopy {
        AUVSetupCopy(language: language, browser: guide.browser)
    }
    private var page: AUVSetupPage { guide.page }
    private var state: AUVSetupBrowserState { guide.browserState }

    var body: some View {
        Group { if guide.isGreeting { greeting } else { pages } }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: guide.isGreeting)
    }

    /// The gauge, full, with the greeting on it.
    private var greeting: some View {
        AUVSetupHead(level: 1) {
            VStack(spacing: 26) {
                AUVAppMark().frame(width: 92, height: 92).accessibilityHidden(true)
                Text(copy.greeting).font(AUVLookType.display(44, standard: .system(size: 44, weight: .semibold)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(copy.greeting)
        .accessibilityIdentifier("auv.setup.greeting")
    }

    private var pages: some View {
        VStack(spacing: 0) {
            AUVSetupHead(level: level) { emblem }.frame(height: 92)
            AUVSetupSteps(guide: guide, copy: copy)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(page == .done && guide.leftOut ? copy.browserLater : copy.title(page, state))
                        .font(AUVLookType.display(24, standard: .system(size: 24, weight: .semibold)))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if page == .sites, !guide.facts.sites.isEmpty {
                        Spacer(minLength: 8)
                        Button(action: guide.refreshAll) { Label(copy.refresh, systemImage: "arrow.clockwise") }
                            .buttonStyle(AUVSetupChipStyle(isQuiet: true))
                            .disabled(!guide.isChecked)
                            .opacity(guide.isChecked ? 1 : 0.45)
                            .accessibilityIdentifier("auv.setup.refresh")
                    }
                }
                content.padding(.top, 16)
                Spacer(minLength: 12)
                foot
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: page)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: state)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("auv.setup.guide")
    }

    // MARK: The head's picture

    @ViewBuilder private var emblem: some View {
        if page == .browser, state != .moveToApplications {
            AUVSetupIcon.browser(guide.browser).frame(width: 60, height: 60)
        } else {
            AUVAppMark().frame(width: 54, height: 54).accessibilityHidden(true)
        }
    }

    /// The gauge fills with what is done, wherever the person is looking.
    private var level: Double {
        let pages = guide.pages.dropLast()
        return page == .done && !guide.leftOut ? 1 : 0.1 + 0.9 * Double(pages.count(where: guide.isDone)) / Double(max(pages.count, 1))
    }

    // MARK: The middle

    @ViewBuilder private var content: some View {
        switch page {
        case .choose: choices
        case .privacy: AUVPrivacyNoticeText(language: language)
        case .look: looks
        case .browser:
            VStack(alignment: .leading, spacing: 18) {
                if guide.offersChrome, state != .moveToApplications { browsers }
                instructions
            }
        case .sites: findings
        case .done: EmptyView()
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 14) {
            let lines = copy.lines(state)
            if state == .preparing || guide.isReopening { ProgressView().controlSize(.small) }
            if state == .turnOn, guide.browser == .safari { extensionName }
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if lines.count > 1 { AUVSetupNumeral(index + 1) }
                    Text(line).font(AUVLookType.text(15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            if guide.didNotQuit {
                Label(copy.didNotQuit, systemImage: "exclamationmark.circle.fill")
                    .font(AUVLookType.text(13, strong: true)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if guide.showsHelp {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(copy.help(page, state), id: \.self) { line in
                        Text(line).font(AUVLookType.text(12)).lineSpacing(2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if state == .turnOn, guide.browser == .chrome {
                        Button(copy.t("Open Page and Folder", "打开扩展页和文件夹"), action: guide.openByHand).controlSize(.small)
                    }
                }
                .padding(.leading, lines.count > 1 ? 34 : 0)
                .transition(.opacity)
            }
        }
    }

    /// The extension's own icon and name, as Safari lists it.
    private var extensionName: some View {
        HStack(spacing: 9) {
            AUVSetupIcon.auv.frame(width: 36, height: 36)
            Text(AUVSetupCopy.safariExtensionName).font(AUVLookType.text(17, strong: true))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The first page

    private var choices: some View {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(guide.offered) { agent in
                    AUVSetupTile(isOn: guide.picked.contains(agent)) {
                        guide.toggle(agent)
                    } label: { ink in
                        VStack(spacing: 7) {
                            DesktopAgentLogo(providerID: agent.settingsProviderID, tint: ink, diameter: 26)
                            Text(agent == .antigravity ? "Antigravity" : agent.displayName(in: language))
                                .font(AUVLookType.text(11)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .frame(height: 72)
                    .accessibilityLabel(agent.displayName(in: language))
                }
            }
            if guide.offersChrome, guide.picked.contains(where: { AUVSetupGuide.webAgents.contains($0) }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(copy.browserQuestion).font(AUVLookType.text(13, strong: true))
                    browsers
                }
            }
            if guide.canStartOver {
                Button(copy.startOver, action: guide.startOver).auvLinkStyle().font(AUVLookType.text(12))
                    .accessibilityIdentifier("auv.setup.start-over")
            }
        }
    }

    /// Either browser, at any time: what was set up in the other one stays.
    private var browsers: some View {
        HStack(spacing: 8) {
            ForEach(UsageBrowser.allCases, id: \.self) { browser in
                AUVSetupTile(isOn: guide.browser == browser) { guide.use(browser) } label: { _ in
                    HStack(spacing: 8) {
                        AUVSetupIcon.browser(browser).frame(width: 24, height: 24)
                        Text(browser.name).font(AUVLookType.text(13))
                    }
                }
                .frame(height: 44)
                .accessibilityLabel(browser.name)
            }
        }
        .disabled(guide.isReopening)
    }

    // MARK: The looks

    private var looks: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(AUVLook.allCases) { AUVSetupLookRow(look: $0, name: copy.look($0), isOn: $0 == AUVLook.current, choose: guide.wear) }
        }
    }

    // MARK: The check

    private var findings: some View {
        VStack(alignment: .leading, spacing: 0) {
            if guide.facts.sites.contains(where: { $0.state == .needsAccess }) {
                VStack(alignment: .leading, spacing: 10) {
                    let lines = copy.allowLines
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            if lines.count > 1 { AUVSetupNumeral(index + 1) }
                            Text(line).font(AUVLookType.text(14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            ForEach(guide.facts.sites, id: \.agent) { site in
                HStack(spacing: 10) {
                    DesktopAgentLogo(providerID: site.agent.settingsProviderID, tint: ink, diameter: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(site.agent.displayName(in: language)).font(AUVLookType.text(14))
                        // As Safari's own list names it.
                        if site.state == .needsAccess {
                            Text(verbatim: AUVSetupCopy.site(site.agent)).font(AUVLookType.text(11)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    switch site.state {
                    case .waiting: ProgressView().controlSize(.small)
                    case .read: Image(systemName: "checkmark").foregroundStyle(.secondary)
                    case .needsAccess, .needsSignIn, .later:
                        // The other two are said by their buttons.
                        if site.state == .later { Text(copy.found(site.state)).font(AUVLookType.text(12)).foregroundStyle(.secondary) }
                        Button(guide.triesAgain(site.agent) ? copy.tryAgain : copy.remedy(site.state) ?? "") { guide.help(site.agent) }
                            .buttonStyle(AUVSetupChipStyle())
                            .accessibilityIdentifier("auv.setup.site.\(site.agent.rawValue)")
                    }
                }
                .frame(height: 40)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(site.agent.displayName(in: language)) \(copy.found(site.state))")
            }
        }
    }

    // MARK: The foot

    private var foot: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = guide.isDone(.privacy) && page == .privacy ? copy.button(.choose, state)
                : copy.button(page, state, asksThePerson: guide.asksThePerson) {
                Button(guide.isReopening ? copy.reopening : title) { if page == .browser { guide.act() } else { guide.proceed() } }
                    .buttonStyle(AUVSetupButtonStyle(isQuiet: isQuiet))
                    .keyboardShortcut(.defaultAction)
                    .disabled(page == .choose && guide.picked.isEmpty || page == .sites && !guide.isChecked || guide.isReopening)
                    .accessibilityIdentifier("auv.setup.primary")
            }
            HStack {
                if guide.pageBefore != nil {
                    Button(action: guide.back) { Label(copy.goBack, systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                        .accessibilityIdentifier("auv.setup.back")
                }
                Spacer()
                if !copy.help(page, state).isEmpty {
                    Button(copy.somethingWrong) { guide.showsHelp.toggle() }
                    Spacer()
                }
                if page == .browser, guide.asksThePerson {
                    Button(copy.openSettings, action: guide.openAgain)
                    Spacer()
                }
                if page == .privacy, !guide.isDone(.privacy) { Button(copy.disagree) { guide.disagree(then: quit) } }
                if page == .browser, state != .ready { Button(copy.later, action: guide.skip).disabled(guide.isReopening) }
            }
            .auvLinkStyle()
            .font(AUVLookType.text(12))
            .frame(height: 16)
        }
    }

    /// It only opens again what the person may have closed, or would start AUV
    /// with nothing to show yet.
    private var isQuiet: Bool {
        page == .browser ? state == .turnOn && !guide.asksThePerson
            : page == .sites && !guide.facts.sites.contains { $0.state == .read }
    }

    /// From the run loop, so that the work AUV waits for on quitting can run.
    private func quit() {
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private var ink: Color { theme?.text?.color ?? AUVLookPalette.ink(isDark: colorScheme == .dark) }
}

/// The steps by name. One that was reached is a button; none can be jumped
/// ahead to.
private struct AUVSetupSteps: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var theme
    @ObservedObject var guide: AUVSetupGuide
    let copy: AUVSetupCopy

    var body: some View {
        let look = AUVLook.current, isDark = colorScheme == .dark
        let ink = theme?.text?.color ?? AUVLookPalette.ink(isDark: isDark)
        let accent = theme?.accent.color ?? (look == .standard ? Color.accentColor : ink)
        HStack(spacing: 0) {
            ForEach(guide.pages, id: \.self) { page in
                let isHere = page == guide.page, isDone = guide.isDone(page), canGo = guide.canGo(to: page)
                Button { guide.visit(page) } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 3) {
                            if isDone { Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)) }
                            Text(copy.name(page)).font(AUVLookType.text(11, strong: isHere)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(ink.opacity(isHere || canGo ? 1 : 0.62))
                        Rectangle().fill(isHere ? accent : .clear).frame(height: look == .brutalist && theme == nil ? 3 : 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canGo && !isHere)
                .accessibilityLabel(copy.name(page))
                .accessibilityAddTraits(isHere ? .isSelected : [])
                .accessibilityIdentifier("auv.setup.step.\(page)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }
}

// MARK: - Pieces

/// The guide's head: an empty gauge that fills. Its edge is the look's own:
/// a clean front, a stain that seeps, a slab with its hazard mark.
private struct AUVSetupHead<Emblem: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let level: Double
    @ViewBuilder let emblem: () -> Emblem

    var body: some View {
        let isDark = colorScheme == .dark, look = AUVLook.current
        ZStack {
            page?.panel.color ?? UMAVisualStyle.surface
            AUVSetupLevel(level: level, look: page == nil ? look : .standard).fill(fill(look, isDark))
            if look == .brutalist {
                GeometryReader { proxy in
                    Rectangle().fill(AUVLookPalette.system(.caution, isDark: isDark))
                        .frame(width: level < 1 ? 10 : 0)
                        .offset(x: proxy.size.width * level - 10)
                }
            }
            emblem()
        }
        .clipped()
        .overlay(alignment: .bottom) {
            if level < 1 { Rectangle().fill(page?.line.color ?? UMAVisualStyle.separator)
                .frame(height: look == .brutalist ? AUVFormwork.rule : 0.5)
                .opacity(look == .wabiSabi && page == nil ? 0 : 1) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: level)
        .accessibilityHidden(true)
    }

    private func fill(_ look: AUVLook, _ isDark: Bool) -> Color {
        if let page { return page.accent.color.opacity(isDark ? 0.42 : 0.30) }
        switch look {
        case .standard: return UsageGaugePalette.color(.plenty, isDark: isDark).opacity(isDark ? 0.38 : 0.30)
        case .wabiSabi: return AUVLookPalette.moss(isDark: isDark).opacity(isDark ? 0.40 : 0.34)
        case .brutalist: return AUVLookPalette.ink(.brutalist, isDark: isDark).opacity(isDark ? 0.20 : 0.16)
        }
    }
}

private struct AUVSetupLevel: Shape {
    var level: Double
    let look: AUVLook
    var animatableData: Double { get { level } set { level = newValue } }

    func path(in rect: CGRect) -> Path {
        guard level < 1, look == .wabiSabi else { return Path(CGRect(x: 0, y: 0, width: rect.width * level, height: rect.height)) }
        var path = Path()
        path.move(to: .zero)
        for i in 0...32 {
            let y = Double(i) / 32
            let swell = (sin(y * 5.1 + 0.7) + 0.6 * sin(y * 11.7 + 1.6) + 0.35 * sin(y * 23 + 2.9)) / 1.95
            path.addLine(to: CGPoint(x: rect.width * level + 13 * swell, y: rect.height * y))
        }
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}

private struct AUVSetupNumeral: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var page
    let number: Int
    init(_ number: Int) { self.number = number }

    var body: some View {
        let isDark = colorScheme == .dark, text = Text(verbatim: "\(number)")
        Group {
            if let page {
                text.font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(page.button.color, in: RoundedRectangle(cornerRadius: min(11, page.radius)))
            } else {
                switch AUVLook.current {
                case .standard:
                    text.font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .frame(width: 22, height: 22).background(Color.accentColor, in: Circle())
                case .wabiSabi:
                    text.font(.custom("HiraMinProN-W3", size: 20)).foregroundStyle(.secondary).frame(width: 22)
                case .brutalist:
                    text.font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(AUVLookPalette.canvas(.brutalist, isDark: isDark) ?? .white)
                        .frame(width: 22, height: 22).background(AUVLookPalette.ink(.brutalist, isDark: isDark))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A choice that is on or off.
private struct AUVSetupTile<Label: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var page
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let label: (Color) -> Label

    var body: some View {
        let isDark = colorScheme == .dark, look = AUVLook.current
        let ink = page?.text?.color ?? AUVLookPalette.ink(isDark: isDark)
        // Brutalist casts what is chosen solid; the words turn over with it.
        let inverted = page == nil && look == .brutalist && isOn
        let front = inverted ? AUVLookPalette.canvas(.brutalist, isDark: isDark) ?? .white : ink
        let shape = RoundedRectangle(cornerRadius: page?.radius ?? AUVShape.rowRadius, style: .continuous)
        Button(action: action) {
            label(front)
                .foregroundStyle(front)
                .opacity(isOn || (page == nil && look == .brutalist) ? 1 : 0.62)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { shape.fill(ground(look, isDark, ink)) }
                .overlay { shape.strokeBorder(edge(look, isDark, ink), lineWidth: width(look)) }
                .overlay(alignment: .topTrailing) {
                    if isOn {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(inverted ? front : mark(isDark))
                            .padding(7).accessibilityHidden(true)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func ground(_ look: AUVLook, _ isDark: Bool, _ ink: Color) -> Color {
        if let page { return isOn ? page.accent.color.opacity(0.18) : page.panel.color }
        switch look {
        case .standard: return isOn ? Color.accentColor.opacity(isDark ? 0.22 : 0.10) : UMAVisualStyle.surface
        case .wabiSabi: return ink.opacity(isOn ? 0.09 : 0)
        case .brutalist: return isOn ? ink : UMAVisualStyle.surface
        }
    }

    private func edge(_ look: AUVLook, _ isDark: Bool, _ ink: Color) -> Color {
        if let page { return isOn ? page.accent.color : page.line.color.opacity(0.7) }
        switch look {
        case .standard: return isOn ? Color.accentColor : UMAVisualStyle.separator
        case .wabiSabi: return ink.opacity(isOn ? 0 : 0.16)
        case .brutalist: return ink
        }
    }

    private func width(_ look: AUVLook) -> CGFloat {
        if page != nil { return isOn ? 1.5 : 1 }
        return switch look { case .standard: isOn ? 1.5 : 1; case .wabiSabi: 0.8; case .brutalist: AUVFormwork.rule }
    }

    private func mark(_ isDark: Bool) -> Color {
        page?.accent.color ?? (AUVLook.current == .wabiSabi ? AUVLookPalette.moss(isDark: isDark) : Color.accentColor)
    }
}

/// One of the looks as it is: a card of its own on its own ground, with its
/// name in its own type.
private struct AUVSetupLookRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let look: AUVLook
    let name: String
    let isOn: Bool
    let choose: (AUVLook) -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        let ink = look == .standard ? (isDark ? Color.white : .black) : AUVLookPalette.ink(look, isDark: isDark)
        let shape = RoundedRectangle(cornerRadius: look == .standard ? 12 : AUVFormwork.card, style: .continuous)
        Button { choose(look) } label: {
            HStack(spacing: 14) {
                UsageGaugeCard(
                    reading: UsageGaugeReading(lead: .fiveHour, primary: UsageGaugeWindow(remainingPercent: 78),
                                               secondary: UsageGaugeWindow(remainingPercent: 42), isOutdated: false),
                    providerID: "claude", size: CGSize(width: 150, height: 46), primaryResetText: "", secondaryText: "", look: look)
                    .accessibilityHidden(true)
                Text(name).font(nameFont).foregroundStyle(ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background(AUVLookPalette.canvas(look, isDark: isDark) ?? (isDark ? Color(white: 0.13) : Color(red: 0.90, green: 0.92, blue: 0.95)))
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(isOn ? AUVLookPalette.accent(isDark: isDark) : Color.primary.opacity(0.12), lineWidth: isOn ? 2.5 : 0.5)
            }
            .overlay(alignment: .topTrailing) {
                if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(ink).padding(9).accessibilityHidden(true) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var nameFont: Font {
        switch look {
        case .standard: .system(size: 15, weight: .semibold)
        case .wabiSabi: .custom("HiraMinProN-W3", size: 17)
        case .brutalist: .system(size: 15, weight: .black)
        }
    }
}

/// The page's one button, as wide as the page.
private struct AUVSetupButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var page
    @Environment(\.isEnabled) private var isEnabled
    let isQuiet: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark, look = AUVLook.current
        let ink = page?.text?.color ?? AUVLookPalette.ink(isDark: isDark)
        let shape = RoundedRectangle(cornerRadius: page?.radius ?? (look == .standard ? 10 : look == .wabiSabi ? 8 : AUVFormwork.control), style: .continuous)
        let filled: Color = page?.button.color ?? (look == .standard ? .accentColor : ink)
        let onFilled: Color = page != nil || look == .standard ? .white : AUVLookPalette.canvas(isDark: isDark) ?? .white
        return configuration.label
            .font(AUVLookType.text(15, strong: true, standardWeight: .semibold))
            .foregroundStyle(isQuiet ? ink : onFilled)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background { shape.fill(isQuiet ? ink.opacity(look == .brutalist && page == nil ? 0 : 0.08) : filled) }
            .overlay { if isQuiet, look == .brutalist, page == nil { shape.strokeBorder(ink, lineWidth: AUVFormwork.rule) } }
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .contentShape(shape)
    }
}

/// The button in a site's row, plain to see in every look.
private struct AUVSetupChipStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.auvThemePage) private var page
    var isQuiet = false

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark, look = AUVLook.current
        let ink = page?.text?.color ?? AUVLookPalette.ink(isDark: isDark)
        let filled: Color = isQuiet ? ink.opacity(0.10) : page?.button.color ?? (look == .standard ? .accentColor : ink)
        configuration.label
            .font(AUVLookType.text(12, strong: true, standardWeight: .semibold))
            .foregroundStyle(isQuiet ? ink : page != nil || look == .standard ? .white : AUVLookPalette.canvas(isDark: isDark) ?? .white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(filled, in: RoundedRectangle(cornerRadius: look == .brutalist && page == nil ? AUVFormwork.control : 7, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Icons as the person's own Mac shows them.
@MainActor
enum AUVSetupIcon {
    static var auv: some View { icon(NSApplication.shared.applicationIconImage) }

    static func browser(_ browser: UsageBrowser) -> some View {
        icon(NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleIdentifier)
            .map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil))
    }

    private static func icon(_ image: NSImage?) -> some View {
        Image(nsImage: image ?? NSImage()).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true)
    }
}
