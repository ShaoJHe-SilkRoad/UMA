import SwiftUI

/// The Fill Up buttons beside the Desktop Assistant: one a row, where an
/// agent's allowance came back.
@MainActor
public final class DesktopAssistantFillUpModel: ObservableObject {
    public struct Row: Equatable, Identifiable, Sendable {
        public let id: Int
        /// The agents of this row that wait: one, or up to two dials.
        public let agents: [String]
        public let names: [String]

        public init(id: Int, agents: [String], names: [String]) {
            self.id = id
            self.agents = agents
            self.names = names
        }
    }

    @Published public var rows: [Row] = []
    @Published public var rowHeight: CGFloat = DesktopAssistantMetrics.regularHeight
    @Published public var language = AppLanguage.simplifiedChinese
    /// The buttons stand to the right of the cards, or to their left.
    @Published public var isOnRight = true

    public init() {}

    /// The rows as the cards stand, each with those of its agents that wait.
    public static func rows(cards: [DesktopAssistantCard], waiting: Set<String>, density: DesktopAssistantResolvedDensity) -> [Row] {
        let columns = density == .ultraSmall ? DesktopAssistantMetrics.dialColumns : 1
        return stride(from: 0, to: cards.count, by: columns).enumerated().map { row, start in
            let held = cards[start..<min(start + columns, cards.count)].filter { waiting.contains($0.id) }
            return Row(id: row, agents: held.map(\.id), names: held.map(\.providerName))
        }
    }

    public static func title(_ language: AppLanguage) -> String { language == .simplifiedChinese ? "加满" : "FILL UP" }
}

public struct DesktopAssistantFillUpView: View {
    /// Room around the buttons for their shadow and their small jump.
    public static let margin: CGFloat = 8
    /// As wide as the button and its margins, whatever the look.
    public static func width(_ language: AppLanguage) -> CGFloat { (language == .simplifiedChinese ? 46 : 66) + margin * 2 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: DesktopAssistantFillUpModel
    let onFill: ([String]) -> Void

    public init(model: DesktopAssistantFillUpModel, onFill: @escaping ([String]) -> Void) {
        self.model = model
        self.onFill = onFill
    }

    public var body: some View {
        VStack(spacing: DesktopAssistantMetrics.rowSpacing) {
            ForEach(model.rows) { row in
                ZStack {
                    Color.clear
                    if !row.agents.isEmpty {
                        Button(DesktopAssistantFillUpModel.title(model.language)) { onFill(row.agents) }
                            .buttonStyle(FillUpButtonStyle(height: min(28, model.rowHeight - 6), agent: row.agents[0]))
                            .help(hint(row))
                            .accessibilityLabel(hint(row))
                            .accessibilityIdentifier("auv.assistant.fill-up.\(row.id)")
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .scale(scale: 0.3, anchor: model.isOnRight ? .leading : .trailing).combined(with: .opacity),
                                removal: .scale(scale: 1.25).combined(with: .opacity)))
                    }
                }
                .frame(height: model.rowHeight)
            }
        }
        .padding(Self.margin)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.58), value: model.rows)
        .auvLookRoot()
    }

    private func hint(_ row: DesktopAssistantFillUpModel.Row) -> String {
        let names = row.names.joined(separator: model.language == .simplifiedChinese ? "、" : ", ")
        return model.language == .simplifiedChinese ? "\(names) 的用量回来了，点一下加满" : "\(names) is back. Click to fill up"
    }
}

private struct FillUpButtonStyle: ButtonStyle {
    let height: CGFloat
    let agent: String

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, height: height, page: AUVThemeStore.shared.page(for: agent, isDark: false, keepsShade: true))
    }

    private struct Face: View {
        @Environment(\.colorScheme) private var colorScheme
        @State private var isOver = false
        let configuration: Configuration
        let height: CGFloat
        let page: AUVThemePage?

        var body: some View {
            let isDark = colorScheme == .dark, look = AUVLook.current, down = configuration.isPressed
            configuration.label
                .font(look == .brutalist ? .system(size: 12, weight: .heavy) : AUVLookType.text(12, strong: true))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(page == nil ? ink(look, isDark) : .white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background {
                    if let page { AUVThemePanelShape(radius: min(page.radius, height / 2), cell: page.cell).fill(page.button.color) } else { ground(look, isDark, down) }
                }
                .brightness(isOver && !down ? 0.06 : 0)
                .scaleEffect(down && look != .brutalist ? 0.92 : 1)
                .offset(x: down && look == .brutalist ? 2 : 0, y: down && look == .brutalist ? 2 : 0)
                .animation(.easeOut(duration: 0.08), value: down)
                .contentShape(Rectangle())
                .onHover { isOver = $0 }
        }

        private func ink(_ look: AUVLook, _ isDark: Bool) -> Color {
            switch look {
            case .standard: isDark ? Color(red: 0.02, green: 0.20, blue: 0.13) : .white
            case .wabiSabi: AUVLookPalette.surface(.wabiSabi, isDark: isDark) ?? .white
            case .brutalist: .black
            }
        }

        @ViewBuilder private func ground(_ look: AUVLook, _ isDark: Bool, _ down: Bool) -> some View {
            switch look {
            case .standard:
                let green = UsageGaugePalette.color(.plenty, isDark: isDark)
                Capsule().fill(LinearGradient(colors: [green.opacity(0.9), green], startPoint: .top, endPoint: .bottom))
                    .overlay { Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
            case .wabiSabi:
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(AUVLookPalette.moss(isDark: isDark))
            case .brutalist:
                ZStack {
                    Rectangle().fill(.black).offset(x: down ? 0 : 2, y: down ? 0 : 2)
                    Rectangle().fill(AUVLookPalette.system(.caution, isDark: true))
                    Rectangle().strokeBorder(.black, lineWidth: 2)
                }
            }
        }
    }
}
