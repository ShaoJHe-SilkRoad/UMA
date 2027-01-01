import CoreGraphics
import Foundation

extension AUVThemeStore {
    /// What there is to choose from: AUV's own pick, the picture's squares,
    /// and the character's colours that differ from both.
    func schemes(for art: String) -> [AUVThemeScheme] {
        if let known = knownSchemes[art] { return known }
        guard let info = info(art), let shelf else { return [] }
        var out = [AUVThemeScheme.automatic]
        if let painted = AUVThemeScheme(squares: info.squares ?? []) { out.insert(painted, at: 0) }
        let part: AUVThemeShelf.Part? = info.pose(0).map { .pose($0) } ?? (info.hasPhoto ? .photo : nil)
        if let part, let tones = AUVThemeStash.value("tones/\(art)/\(part.file)", { autoreleasepool { shelf.image(art, part).map(AUVThemeScheme.tones) } }) {
            var taken = [AUVThemePalette(theme: AUVTheme(), isDark: false, hue: info.hue).main]
            for tone in tones {
                let scheme = AUVThemeScheme(tone: tone)
                guard let main = AUVThemeColor(hex: scheme.light.main), taken.allSatisfy({ $0.isApart(from: main) }) else { continue }
                taken.append(main)
                out.append(scheme)
            }
        }
        knownSchemes[art] = out
        return out
    }
}

extension AUVThemeColor {
    fileprivate func isApart(from other: Self) -> Bool {
        let (a, b) = (lab, other.lab)
        return hypot(a.a - b.a, a.b - b.b) > 0.022
    }
}
