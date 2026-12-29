import AppKit
import CodexUsageUI
import SwiftUI

/// Films the cards' own motion, frame by frame, for design approval.
/// Sample readings only; the cards are the app's.
@MainActor
enum UsageMotionFilm {
    static let rate = 60.0, length = 4.0, start = 0.7, stagger = 0.16
    static let card = DesktopAssistantMetrics.size(for: .regular)
    static let now = Date(timeIntervalSince1970: 1_795_600_000)

    struct Row { let id: String; let from: UsageGaugeReading; let to: UsageGaugeReading }

    static func rows(_ language: AppLanguage) -> [Row] {
        func share(_ five: Double, _ seven: Double, _ hours: Double) -> UsageGaugeReading {
            .make(fiveHour: .init(remainingPercent: five, resetsAt: now.addingTimeInterval(hours * 3600)),
                  sevenDay: .init(remainingPercent: seven, resetsAt: now.addingTimeInterval(80 * 3600)))
        }
        func credits(_ text: String, _ percent: Double) -> UsageGaugeReading {
            .credits(text: text, unit: language == .english ? "Credits" : "积分", isLow: percent < 20,
                     refreshesAt: now.addingTimeInterval(300 * 3600), estimatedPercent: percent)
        }
        return [Row(id: "claude", from: share(4, 62, 0.02), to: share(100, 62, 5)),
                Row(id: "codex", from: share(9, 38, 0.02), to: share(100, 38, 5)),
                Row(id: "libtv", from: credits("310", 3), to: credits("12,000", 100)),
                Row(id: "gemini", from: share(31, 74, 0.5), to: share(88, 74, 4))]
    }

    static func render(to path: String, isDark: Bool, language: AppLanguage, scale: CGFloat) throws {
        let rows = rows(language)
        try film("\(path)/refill", length, scale) { sheet(rows, at: $0, isDark: isDark, language: language) }
        try film("\(path)/look", 5.4, scale) { change(rows, at: $0, isDark: isDark, language: language) }
    }

    private static func film(_ path: String, _ length: Double, _ scale: CGFloat, _ view: (Double) -> some View) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        for frame in 0..<Int(length * rate) {
            let renderer = ImageRenderer(content: view(Double(frame) / rate))
            renderer.scale = scale
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(String(format: "%04d.png", frame)))
        }
    }

    /// One stack of cards going through the three looks. Each look arrives in
    /// its own manner over the one before.
    static func change(_ rows: [Row], at t: Double, isDark: Bool, language: AppLanguage) -> some View {
        let looks: [AUVLook] = [.standard, .wabiSabi, .brutalist, .standard]
        let turn = min(2, max(0, Int((t - 0.6) / 1.5)))
        let local = t - 0.6 - Double(turn) * 1.5
        return VStack(spacing: DesktopAssistantMetrics.rowSpacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                let seconds = local - Double(index) * 0.09
                ZStack {
                    let edge = AUVLookEdge(look: looks[turn + 1], seconds: seconds)
                    still(row, looks[turn], language).mask(edge.beyond.fill(style: .init(eoFill: true)))
                    still(row, looks[turn + 1], language).mask(edge.fill())
                    edge.line
                        .stroke(edgeColor(looks[turn + 1]), lineWidth: looks[turn + 1] == .brutalist ? 4 : 1.5)
                        .clipShape(RoundedRectangle(cornerRadius: looks[turn + 1] == .brutalist ? 6 : 13))
                        .opacity(seconds > 0 && seconds < AUVLookEdge.duration ? 0.9 : 0)
                }
                .frame(width: card.width, height: card.height)
            }
        }
        .padding(36)
        .background(isDark ? Color(red: 0.11, green: 0.13, blue: 0.17) : Color(red: 0.78, green: 0.83, blue: 0.88))
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    private static func edgeColor(_ look: AUVLook) -> Color {
        switch look {
        case .standard: .white
        case .wabiSabi: AUVLookPalette.moss(isDark: true)
        case .brutalist: AUVLookPalette.system(.caution, isDark: true)
        }
    }

    private static func still(_ row: Row, _ look: AUVLook, _ language: AppLanguage) -> some View {
        UsageGaugeCardFace(reading: row.to, providerID: row.id, size: card,
                       primaryResetText: UsageGaugeText.primaryReset(row.to, language: language),
                       secondaryText: UsageGaugeText.secondary(row.to, language: language), look: look)
    }

    static func sheet(_ rows: [Row], at t: Double, isDark: Bool, language: AppLanguage) -> some View {
        HStack(spacing: 36) {
            ForEach([AUVLook.standard, .wabiSabi, .brutalist], id: \.self) { look in
                VStack(spacing: DesktopAssistantMetrics.rowSpacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        let local = t - start - Double(index) * stagger
                        let motion = UsageGaugeMotion(from: row.from, to: row.to, look: look)
                        let still = local < 0 ? row.from : row.to
                        let moment = local < 0 ? nil : motion?.moment(at: local)
                        UsageGaugeCardFace(reading: still, providerID: row.id, size: card,
                                       primaryResetText: UsageGaugeText.primaryReset(still, language: language),
                                       secondaryText: UsageGaugeText.secondary(still, language: language),
                                       look: look, moment: moment)
                    }
                }
            }
        }
        .padding(36)
        .background(isDark ? Color(red: 0.11, green: 0.13, blue: 0.17) : Color(red: 0.78, green: 0.83, blue: 0.88))
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}
