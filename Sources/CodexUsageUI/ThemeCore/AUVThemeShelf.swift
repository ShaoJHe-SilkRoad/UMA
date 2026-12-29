import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures of one theme.
struct AUVThemeArt {
    /// Plenty, half, nearly out, filled up; one alone stands for all four.
    var poses: [CGImage?] = []
    /// The same poses moving; empty or nil where one stands still.
    var strips: [AUVThemeStrip?] = []
    /// The same character small and whole, for the smallest cards.
    var minis: [CGImage?] = []
    /// An ordinary photo, for the level.
    var photo: CGImage?
    /// A person's own icon.
    var mark: CGImage?
    /// A person's own picture of the agent, for lists and its page.
    var avatar: CGImage?
    /// The colours an AI painted along with it.
    var squares: [String] = []
}

/// Where a theme's pictures lie: one folder each, by a made-up name. They
/// are read when a card is drawn anew and not kept.
struct AUVThemeShelf: Sendable {
    enum Part: Hashable, Sendable {
        case pose(Int), strip(Int), mini(Int), photo, mark, avatar
        var file: String {
            switch self {
            // By the names of the first themes: what is inside may be smaller.
            case let .pose(index): "pose\(index).png"
            case let .strip(index): "strip\(index).png"
            case let .mini(index): "mini\(index).png"
            case .photo: "photo.jpg"
            case .mark: "mark.png"
            case .avatar: "avatar.png"
            }
        }
        var isLarge: Bool { switch self { case .pose, .strip: true; default: false } }
        /// Strips are as long as they have moments.
        var longest: Int { if case .strip = self { 8192 } else { 1400 } }
        static let all: [Part] = [.pose(0), .pose(1), .pose(2), .pose(3), .strip(0), .strip(1), .strip(2), .strip(3), .mini(0), .mini(1), .mini(2), .mini(3), .photo, .mark, .avatar]
    }

    /// What there is, without opening the pictures.
    struct Info: Codable, Equatable, Sendable {
        var poses = [false, false, false, false]
        var hasPhoto = false
        var hasMark = false
        /// Missing in files from before there were any.
        var hasAvatar: Bool?
        var hue: Double?
        var squares: [String]?
        /// Missing in files from before any moved.
        var strips: [Strip?]?
        var minis: [Bool]?
        func mini(_ wanted: Int) -> Int? {
            guard let minis, minis.count == 4 else { return nil }
            return minis.indices.contains(wanted) && minis[wanted] ? wanted : minis.firstIndex(of: true)
        }
        struct Strip: Codable, Equatable, Sendable { var count: Int; var pace: Double }
        func strip(_ pose: Int) -> Strip? {
            guard let strips, strips.indices.contains(pose), let strip = strips[pose], (2...AUVThemeFrames.most).contains(strip.count),
                  AUVThemeFrames.paces.contains(strip.pace) else { return nil }
            return strip
        }
        /// Every picture there is.
        var parts: [Part] {
            (0..<4).filter { poses[$0] }.map { .pose($0) } + (0..<4).filter { strip($0) != nil }.map { .strip($0) }
                + (0..<4).filter { mini($0) == $0 }.map { .mini($0) }
                + (hasPhoto ? [.photo] : []) + (hasMark ? [.mark] : []) + (hasAvatar == true ? [.avatar] : [])
        }
        var moves: Bool { (0..<4).contains { strip($0) != nil } }
        var hasCharacter: Bool { poses.contains(true) }
        /// One picture for every reading.
        var single: Int? { poses.filter { $0 }.count == 1 ? poses.firstIndex(of: true) : nil }
        /// The picture for a pose, or the nearest there is.
        func pose(_ wanted: Int) -> Int? { poses.indices.contains(wanted) && poses[wanted] ? wanted : poses.firstIndex(of: true) }
    }

    let root: URL

    /// Names AUV made itself; nothing else is ever read or removed.
    static func isName(_ text: String) -> Bool {
        text.isEmpty || (text.count == 36 && UUID(uuidString: text) != nil)
    }

    private func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
    private static let infoFile = "art.json"

    func info(_ id: String) -> Info? {
        guard !id.isEmpty, Self.isName(id),
              let data = try? Data(contentsOf: folder(id).appendingPathComponent(Self.infoFile)),
              let info = try? JSONDecoder().decode(Info.self, from: data), info.poses.count == 4 else { return nil }
        return info
    }

    func image(_ id: String, _ part: Part) -> CGImage? {
        guard let data = data(id, part) else { return nil }
        return Self.decode(data, longest: part.longest)
    }

    func data(_ id: String, _ part: Part) -> Data? {
        guard !id.isEmpty, Self.isName(id) else { return nil }
        return try? Data(contentsOf: folder(id).appendingPathComponent(part.file))
    }

    func save(_ art: AUVThemeArt) throws -> String {
        var files: [Part: Data] = [:]
        for (index, pose) in art.poses.prefix(4).enumerated() { files[.pose(index)] = try pose.map(Self.compact) }
        for (index, strip) in art.strips.prefix(4).enumerated() { files[.strip(index)] = try strip.map { try Self.compact($0.image) } }
        for (index, mini) in art.minis.prefix(4).enumerated() { files[.mini(index)] = try mini.map(Self.png) }
        files[.photo] = try art.photo.map(Self.jpeg)
        files[.mark] = try art.mark.map(Self.png)
        files[.avatar] = try art.avatar.map(Self.png)
        return try save(files: files, hue: art.poses.compactMap { $0 }.first.map(AUVThemeScheme.hue)
            ?? art.photo.map(AUVThemeScheme.hue), squares: art.squares, strips: art.strips.map { $0.map { .init(count: $0.count, pace: $0.pace) } })
    }

    func save(files: [Part: Data], hue: Double?, squares: [String] = [], strips: [Info.Strip?] = []) throws -> String {
        let id = UUID().uuidString, place = folder(id)
        var info = Info(hasPhoto: files[.photo] != nil, hasMark: files[.mark] != nil, hasAvatar: files[.avatar] != nil, hue: hue,
                        squares: squares.isEmpty ? nil : squares)
        for index in 0..<4 { info.poses[index] = files[.pose(index)] != nil }
        let minis = (0..<4).map { files[.mini($0)] != nil }
        if minis.contains(true) { info.minis = minis }
        let kept = (0..<4).map { index in files[.strip(index)] != nil && strips.indices.contains(index) ? strips[index] : nil }
        if kept.contains(where: { $0 != nil }) { info.strips = kept }
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        do {
            for (part, data) in files { try data.write(to: place.appendingPathComponent(part.file)) }
            try JSONEncoder().encode(info).write(to: place.appendingPathComponent(Self.infoFile))
        } catch {
            try? FileManager.default.removeItem(at: place)
            throw error
        }
        return id
    }

    /// Removes pictures no theme uses any more.
    func keepOnly(_ used: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in names where name.count == 36 && Self.isName(name) && !used.contains(name) {
            try? FileManager.default.removeItem(at: folder(name))
        }
    }

    // MARK: Picture files

    /// So many dots at most: a tiny file can hold a picture that fills the
    /// whole memory. More than any camera's, or than a theme ever needs.
    static let most = 210_000_000.0, mostInFile = 40_000_000.0

    static func fits(_ source: CGImageSource, _ index: Int = 0, most: Double) -> Bool {
        guard let all = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let w = all[kCGImagePropertyPixelWidth] as? Double, let h = all[kCGImagePropertyPixelHeight] as? Double else { return false }
        return w >= 1 && h >= 1 && w * h <= most
    }

    static func decode(_ data: Data, longest: Int, most: Double = most) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0, fits(source, most: most) else { return nil }
        // Upright, whatever way the camera was held.
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    static func png(_ image: CGImage) throws -> Data { try encode(image, .png, [:]) }
    /// With its clear ground, in about a tenth of the space.
    static func compact(_ image: CGImage) throws -> Data {
        try (try? encode(image, .heic, [kCGImageDestinationLossyCompressionQuality: 0.88])) ?? png(image)
    }

    static func type(_ data: Data) -> UTType? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
    }

    /// Somebody's picture as this shelf keeps it, or nil if it is none. What
    /// is small already stays as it is: made anew each time a theme is saved
    /// and opened, it would lose a little every time.
    static func taken(_ data: Data, as part: Part) throws -> Data? {
        guard let image = decode(data, longest: part.longest, most: mostInFile) else { return nil }
        let type = type(data), isWhole = CGImageSourceCreateWithData(data as CFData, nil).map { source in
            guard CGImageSourceGetCount(source) == 1, let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = all[kCGImagePropertyPixelWidth] as? Int, let h = all[kCGImagePropertyPixelHeight] as? Int else { return false }
            return w == image.width && h == image.height && data.count < w * h * 4 + 100_000
        } ?? false
        switch part {
        case .photo: return isWhole && type == .jpeg ? data : try jpeg(image)
        case .pose, .strip: return isWhole && type == .heic ? data : try compact(image)
        case .mini, .mark, .avatar: return try png(image)
        }
    }
    static func jpeg(_ image: CGImage) throws -> Data {
        try encode(image, .jpeg, [kCGImageDestinationLossyCompressionQuality: 0.86])
    }

    private static func encode(_ image: CGImage, _ type: UTType, _ options: [CFString: Any]) throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(target, image, options as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
}
