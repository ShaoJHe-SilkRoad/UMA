import Foundation

/// Every theme with its pictures in one file.
struct AUVThemePackage: Codable {
    var auvTheme = 1
    var name: String?
    var author: String?
    /// What it looks like, for lists and web pages.
    var preview: Data?
    var themes: AUVThemeSet
    var pictures: [String: [String: Data]]
    var hues: [String: Double]?
    var squares: [String: [String]]?
    var strips: [String: [AUVThemeShelf.Info.Strip?]]?

    /// Nil for anything else than a theme file.
    init?(file data: Data) {
        guard data.count < 80_000_000, let read = try? JSONDecoder().decode(Self.self, from: data), read.auvTheme == 1 else { return nil }
        self = read
    }

    init(name: String?, author: String?, preview: Data?, themes: AUVThemeSet, pictures: [String: [String: Data]],
         hues: [String: Double]?, squares: [String: [String]]?, strips: [String: [AUVThemeShelf.Info.Strip?]]?) {
        (self.name, self.author, self.preview, self.themes, self.pictures) = (name, author, preview, themes, pictures)
        (self.hues, self.squares, self.strips) = (hues, squares, strips)
    }

    /// With its pictures on the shelf, under names of their own.
    func kept(on shelf: AUVThemeShelf) throws -> Self {
        var package = self, names: [String: String] = [:]
        // More agents than there are would only fill the disk.
        if themes.agents.count > 40 { throw CocoaError(.fileReadCorruptFile) }
        for id in themes.arts {
            var files: [AUVThemeShelf.Part: Data] = [:]
            for part in AUVThemeShelf.Part.all {
                // Only pictures get in.
                guard let data = pictures[id]?[part.file], let picture = try AUVThemeShelf.taken(data, as: part) else { continue }
                files[part] = picture
            }
            guard !files.isEmpty else { continue }
            let hue = hues?[id].flatMap { $0.isFinite ? $0 : nil }
            names[id] = try shelf.save(files: files, hue: hue, squares: (squares?[id] ?? []).prefix(6).filter { AUVThemeColor(hex: $0) != nil },
                                       strips: strips?[id] ?? [])
        }
        package.themes.all.theme.art = names[themes.all.theme.art] ?? ""
        for key in themes.agents.keys { package.themes.agents[key]!.theme.art = names[themes.agents[key]!.theme.art] ?? "" }
        package.themes.saved = nil
        return package
    }
}
