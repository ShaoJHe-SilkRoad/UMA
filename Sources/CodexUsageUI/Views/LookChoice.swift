import SwiftUI

/// The three looks side by side, each as it is: AUV's own cards on the look's
/// own ground, its name right beneath. The one in use has a frame and wears
/// its material; the others step back until they are chosen.
struct LookChoice: View {
    /// Nil while the person's own themes are in use.
    let chosen: AUVLook?
    let title: (AUVLook) -> String
    let choose: (AUVLook) -> Void
    @Environment(\.colorScheme) private var colorScheme

    private static let cardHeight: CGFloat = 40, cardGap: CGFloat = 6, margin: CGFloat = 9, nameHeight: CGFloat = 30
    private static let pictureHeight = cardHeight * 3 + cardGap * 2 + margin * 2

    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = 12
            let width = max(0, (proxy.size.width - gap * 2) / 3)
            HStack(alignment: .top, spacing: gap) {
                ForEach(AUVLook.allCases) { look in
                    Button { choose(look) } label: { column(look, width) }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(title(look))
                        .accessibilityAddTraits(look == chosen ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .frame(height: Self.pictureHeight + 6 + Self.nameHeight)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uma.settings.appearance.look")
    }

    private var isDark: Bool { colorScheme == .dark }

    private func column(_ look: AUVLook, _ width: CGFloat) -> some View {
        let isOn = look == chosen
        return VStack(spacing: 6) {
            picture(look, width)
                .opacity(isOn ? 1 : 0.6)
                .overlay {
                    if isOn {
                        shape(look).inset(by: -3).strokeBorder(AUVLookPalette.accent(isDark: isDark), lineWidth: AUVLook.current == .brutalist ? 3 : 2)
                    }
                }
            name(look, isOn: isOn)
        }
        .frame(width: width)
        .contentShape(Rectangle())
    }

    private func shape(_ look: AUVLook) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: look == .standard ? 12 : AUVFormwork.card, style: .continuous)
    }

    private func picture(_ look: AUVLook, _ width: CGFloat) -> some View {
        VStack(spacing: Self.cardGap) {
            ForEach(Self.examples, id: \.id) { example in
                UsageGaugeCard(
                    reading: UsageGaugeReading(
                        lead: .fiveHour, primary: UsageGaugeWindow(remainingPercent: example.five),
                        secondary: UsageGaugeWindow(remainingPercent: example.week), isOutdated: false
                    ),
                    providerID: example.id, size: CGSize(width: max(0, width - Self.margin * 2), height: Self.cardHeight),
                    primaryResetText: "", secondaryText: "", look: look
                )
            }
        }
        .padding(Self.margin)
        .frame(width: width, height: Self.pictureHeight)
        .background(AUVLookPalette.canvas(look, isDark: isDark) ?? (isDark ? Color(white: 0.13) : Color(red: 0.90, green: 0.92, blue: 0.95)))
        .clipShape(shape(look))
        .overlay { shape(look).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5) }
    }

    private static let examples: [(id: String, five: Double, week: Double)] = [("claude", 78, 42), ("codex", 64, 88), ("gemini", 16, 93)]

    private func name(_ look: AUVLook, isOn: Bool) -> some View {
        let matter: AUVLookMark<Text>.Matter = !isOn || look == .standard ? .none : look == .wabiSabi ? .wall : .hazard
        let font: Font = switch look {
        case .standard: .system(size: 13, weight: isOn ? .semibold : .regular)
        case .wabiSabi: .custom("HiraMinProN-W3", size: 14)
        case .brutalist: .system(size: 13, weight: .black)
        }
        return AUVLookMark(matter, isDark: isDark) {
            Text(title(look)).font(font)
                .foregroundStyle(AUVLookMark<Text>.ink(matter, isDark: isDark) ?? AUVLookPalette.ink(isDark: isDark).opacity(isOn ? 1 : 0.6))
        }
        .frame(width: 92, height: Self.nameHeight)
    }
}

/// Under the three looks, and not one of them: the person's own ("我"), as
/// their cards look now, with the way into its editor.
struct OwnLookChoice: View {
    let isOn: Bool
    let isChinese: Bool
    let choose: () -> Void
    @ObservedObject private var themes = AUVThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark, shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 8) {
            Button(action: choose) {
                GeometryReader { proxy in
                    let width = max(0, (proxy.size.width - 18 - 12) / 3)
                    HStack(spacing: 6) {
                        ForEach(["claude", "codex", "gemini"], id: \.self) { agent in
                            card(agent, CGSize(width: width, height: 40), five: agent == "claude" ? 78 : agent == "codex" ? 64 : 16)
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .frame(height: 58)
                .background(isDark ? Color(white: 0.13) : Color(red: 0.90, green: 0.92, blue: 0.95))
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5) }
                .opacity(isOn ? 1 : 0.6)
                .overlay { if isOn { shape.inset(by: -3).strokeBorder(AUVLookPalette.accent(isDark: isDark), lineWidth: AUVLook.current == .brutalist ? 3 : 2) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isChinese ? "我，自己的主题" : "Me, your own theme")
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("uma.settings.appearance.own")
            HStack(spacing: 10) {
                Text(isChinese ? "我" : "Me").font(.system(size: 13, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(AUVLookPalette.ink(isDark: isDark).opacity(isOn ? 1 : 0.6))
                Text(isChinese ? "颜色、字体、角色和布局都自己定" : "Your own colours, type, characters and layout")
                    .font(AUVType.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button(isChinese ? "主题编辑器…" : "Theme Editor…") {
                    choose()
                    themes.showEditor()
                }
                .fixedSize()
                .accessibilityIdentifier("uma.settings.appearance.themes")
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private func card(_ agent: String, _ size: CGSize, five: Double) -> some View {
        let reading = UsageGaugeReading(lead: .fiveHour, primary: UsageGaugeWindow(remainingPercent: five),
                                        secondary: UsageGaugeWindow(remainingPercent: 70), isOutdated: false)
        // What it would be, also while another look is in use.
        if let theme = themes.themes.theme(for: agent) ?? (themes.hasOwn ? nil : AUVTheme()) {
            AUVThemedCard(theme: theme, reading: reading, providerID: agent, size: size, title: nil,
                          primaryResetText: "", secondaryText: "", statusColor: nil, showsLogo: true)
        } else {
            UsageGaugeCard(reading: reading, providerID: agent, size: size, primaryResetText: "", secondaryText: "", look: .standard)
        }
    }
}
