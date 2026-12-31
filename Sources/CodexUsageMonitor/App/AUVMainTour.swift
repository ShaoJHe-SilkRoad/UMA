import CodexUsageUI
import SwiftUI

/// The few hints on the main window right after setting up: one at a time,
/// each at the thing it is about. Never shown again by itself.
@MainActor
final class AUVMainTour: ObservableObject {
    enum Stop: Int, CaseIterable { case agents, refresh, settings, menuBar }

    static let shared = AUVMainTour()
    @Published private(set) var stop: Stop?

    func begin(at stop: Stop = .agents) { self.stop = stop }
    func next() { stop = stop.flatMap { Stop(rawValue: $0.rawValue + 1) } }
    func end() { stop = nil }
}

struct AUVTourAnchors: PreferenceKey {
    static let defaultValue: [AUVMainTour.Stop: Anchor<CGRect>] = [:]
    static func reduce(value: inout [AUVMainTour.Stop: Anchor<CGRect>], nextValue: () -> [AUVMainTour.Stop: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func auvTourStop(_ stop: AUVMainTour.Stop) -> some View {
        anchorPreference(key: AUVTourAnchors.self, value: .bounds) { [stop: $0] }
    }

    func auvTour(language: AppLanguage) -> some View {
        overlayPreferenceValue(AUVTourAnchors.self) { AUVTourOverlay(anchors: $0, language: language) }
    }
}

private struct AUVTourOverlay: View {
    @ObservedObject private var tour = AUVMainTour.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let anchors: [AUVMainTour.Stop: Anchor<CGRect>]
    let language: AppLanguage

    private static let width: CGFloat = 264

    var body: some View {
        GeometryReader { proxy in
            if let stop = tour.stop {
                let hole = anchors[stop].map { proxy[$0].insetBy(dx: -5, dy: -4).intersection(CGRect(origin: .zero, size: proxy.size)) }
                ZStack(alignment: .topLeading) {
                    shade(hole).contentShape(Rectangle()).onTapGesture { tour.next() }
                    bubble(stop)
                        .frame(width: Self.width)
                        .offset(place(stop, hole, in: proxy.size))
                }
                .transition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: stop)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: tour.stop == nil)
    }

    /// Everything but the thing itself is darkened.
    private func shade(_ hole: CGRect?) -> some View {
        GeometryReader { proxy in
            Path { path in
                path.addRect(CGRect(origin: .zero, size: proxy.size))
                if let hole { path.addRoundedRect(in: hole, cornerSize: CGSize(width: 9, height: 9), style: .continuous) }
            }
            .fill(.black.opacity(0.42), style: FillStyle(eoFill: true))
        }
        .accessibilityHidden(true)
    }

    /// Beside the agents' list, under the bar's buttons, below the menu bar.
    private func place(_ stop: AUVMainTour.Stop, _ hole: CGRect?, in size: CGSize) -> CGSize {
        guard let hole else { return CGSize(width: size.width - Self.width - 16, height: 52) }
        if stop == .agents { return CGSize(width: hole.maxX + 12, height: hole.minY + 24) }
        return CGSize(width: min(max(12, hole.midX - Self.width / 2), size.width - Self.width - 16), height: hole.maxY + 12)
    }

    private func bubble(_ stop: AUVMainTour.Stop) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if stop == .menuBar { Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).accessibilityHidden(true) }
                Text(title(stop)).font(AUVLookType.text(15, strong: true)).accessibilityAddTraits(.isHeader)
            }
            if !line(stop).isEmpty {
                Text(line(stop)).font(AUVLookType.text(13)).lineSpacing(2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text(verbatim: "\(stop.rawValue + 1) / \(AUVMainTour.Stop.allCases.count)")
                    .font(AUVLookType.text(11)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                if stop != .menuBar {
                    Button(t("Skip", "跳过")) { tour.end() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Button(stop == .menuBar ? t("Done", "完成") : t("Next", "下一步")) { tour.next() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("auv.tour.next")
            }
            .font(AUVLookType.text(12))
            .padding(.top, 4)
        }
        .padding(14)
        .background(UMAVisualStyle.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(UMAVisualStyle.separator, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("auv.tour.\(stop)")
    }

    private func t(_ english: String, _ chinese: String) -> String { language == .simplifiedChinese ? chinese : english }

    private func title(_ stop: AUVMainTour.Stop) -> String {
        switch stop {
        case .agents: t("Agents", "智能体")
        case .refresh: t("Refresh All", "全部刷新")
        case .settings: t("Global Settings", "全局设置")
        case .menuBar: t("Menu Bar", "菜单栏")
        }
    }

    private func line(_ stop: AUVMainTour.Stop) -> String {
        switch stop {
        case .agents: t("Click to open, drag to reorder", "点选查看，拖动排序")
        case .refresh: ""
        case .settings: ""
        case .menuBar: t("Click for usage, right-click for the Desktop Assistant", "点击查看用量，右键开关桌面助手")
        }
    }
}
