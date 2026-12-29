import AppKit
import SwiftUI

enum AgentConnectionIndicatorPalette {
    static func connected(isDark: Bool, increasedLightContrast: Bool = false) -> Color {
        switch AUVLook.current {
        case .standard:
            isDark ? Color(red: 0.35, green: 1.0, blue: 0.52)
                : (increasedLightContrast ? Color(red: 0.02, green: 0.46, blue: 0.18) : .green)
        // Sumi ink: colour is kept for the tiers; problem colours stay.
        case .wabiSabi: AUVLookPalette.ink(.wabiSabi, isDark: isDark).opacity(0.85)
        case .brutalist: AUVLookPalette.ink(.brutalist, isDark: isDark)
        }
    }
}

enum DesktopAgentLogoAsset: String, CaseIterable {
    case codex
    case claudeCode = "claude-code"
    case workbuddy
    case antigravity
    case gemini
    case libtv
    case grok
    case jimeng

    static func resolve(providerID: String) -> Self? {
        switch providerID.lowercased().split(separator: ".").first {
        case "codex": .codex
        case "claude", "claude-code": .claudeCode
        case "workbuddy": .workbuddy
        case "antigravity": .antigravity
        case "gemini": .gemini
        case "libtv": .libtv
        case "grok": .grok
        case "jimeng": .jimeng
        default: nil
        }
    }
}

/// The agent logos as menu bar template images.
@MainActor
public enum AgentLogoTemplateImage {
    private static var cache: [String: NSImage] = [:]

    /// A template image of the agent's logo at `pointSize`, or nil for an
    /// unknown agent.
    public static func image(providerID: String, pointSize: CGFloat = 16) -> NSImage? {
        guard let asset = DesktopAgentLogoAsset.resolve(providerID: providerID) else { return nil }
        let key = "\(asset.rawValue)@\(pointSize)"
        if let cached = cache[key] { return cached }
        guard let url = Bundle.main.url(forResource: asset.rawValue, withExtension: "svg",
                                        subdirectory: "AgentLogos"),
              let source = NSImage(contentsOf: url) else { return nil }
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        image.isTemplate = true
        cache[key] = image
        return image
    }
}

@MainActor
struct DesktopAgentLogo: View {
    let providerID: String
    let tint: Color
    let diameter: CGFloat
    var silhouetteScale: CGFloat = 1

    /// An agent made up in the simulator: its initial follows.
    nonisolated static let madeUpPrefix = "made-up:"

    private static let images: [DesktopAgentLogoAsset: NSImage] = {
        Dictionary(uniqueKeysWithValues: DesktopAgentLogoAsset.allCases.compactMap { asset in
            guard let url = Bundle.main.url(forResource: asset.rawValue,
                                           withExtension: "svg", subdirectory: "AgentLogos"),
                  let image = NSImage(contentsOf: url) else { return nil }
            image.isTemplate = true
            return (asset, image)
        })
    }()

    /// The logo in one colour as a picture, for cards that are drawn.
    static func silhouette(providerID: String, color: CGColor, side: Int) -> CGImage? {
        guard side > 0, let asset = DesktopAgentLogoAsset.resolve(providerID: providerID), let source = images[asset],
              source.size.width > 0, source.size.height > 0, let pixels = AUVThemePixels(side, side) else { return nil }
        let share = CGFloat(side) / max(source.size.width, source.size.height)
        let size = NSSize(width: source.size.width * share, height: source.size.height * share)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pixels.context, flipped: false)
        source.draw(in: NSRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        pixels.context.setBlendMode(.sourceIn)
        pixels.context.setFillColor(color)
        pixels.context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return pixels.image
    }

    var body: some View {
        Group {
            if let asset = DesktopAgentLogoAsset.resolve(providerID: providerID),
               let image = Self.images[asset] {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else if providerID.hasPrefix(Self.madeUpPrefix) {
                Text(String(providerID.dropFirst(Self.madeUpPrefix.count).prefix(1)))
                    .font(.system(size: diameter * 0.8, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .fixedSize()
            } else {
                Image(systemName: "questionmark")
                    .resizable()
                    .scaledToFit()
            }
        }
        .foregroundStyle(tint)
        // Keep the silhouette halo inside the existing identity allocation.
        .padding(diameter * (1 - (5.0 / 6.0) * silhouetteScale) / 2)
        .frame(width: diameter, height: diameter)
        .shadow(color: tint.opacity(0.24), radius: diameter / 20)
        .allowsHitTesting(false)
    }
}
