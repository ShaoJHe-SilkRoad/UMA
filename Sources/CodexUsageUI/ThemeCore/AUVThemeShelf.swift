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
        /// Poses 0 to 4 are the states' first pictures, 5 to 9 their second.
        /// Faces go by four states, a body is the whole figure from head to
        /// foot, and a phone picture is one long strip of moments.
        case pose(Int), strip(Int), mini(Int), photo, mark, avatar, face(Int), body(Int), phone(Int)
        var file: String {
            switch self {
            // By the names of the first themes: what is inside may be smaller.
            case let .pose(index): "pose\(index).png"
            case let .strip(index): "strip\(index).png"
            case let .mini(index): "mini\(index).png"
            case .photo: "photo.jpg"
            case .mark: "mark.png"
            case .avatar: "avatar.png"
            case let .face(index): "face\(index).png"
            case let .body(index): "body\(index).png"
            case let .phone(index): "phone\(index).png"
            }
        }
        var isLarge: Bool { switch self { case .pose, .strip, .body, .phone: true; default: false } }
        /// Strips are as long as they have moments.
        var longest: Int {
            switch self {
            case .strip, .phone: 8192
            case .body: 2400
            case .face: 640
            default: 1400
            }
        }
        static let all: [Part] = (0..<places).map { .pose($0) } + (0..<places).map { .strip($0) } + (0..<4).map { .mini($0) } + [.photo, .mark, .avatar]
            + (0..<faces).map { .face($0) } + (0..<versions).map { .body($0) } + (0..<versions).map { .phone($0) }
    }
    /// Plenty, half, nearly out, filled up, nothing left; up to two of each.
    static let states = 5, versions = 2, places = states * versions, faces = 8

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
        /// Poses 4 to 9, faces, whole figures and phone pictures: missing in
        /// files from before there were any.
        var more: [Bool]?
        var faces: [Bool]?
        var bodies: [Bool]?
        var phones: [Strip?]?

        struct Strip: Codable, Equatable, Sendable { var count: Int; var pace: Double }
        func strip(_ pose: Int) -> Strip? { Self.sound(strips, pose) }
        private static func sound(_ all: [Strip?]?, _ index: Int) -> Strip? {
            guard let all, all.indices.contains(index), let strip = all[index], (2...AUVThemeFrames.most).contains(strip.count),
                  AUVThemeFrames.paces.contains(strip.pace) else { return nil }
            return strip
        }
        func has(_ pose: Int) -> Bool {
            pose < 4 ? poses.indices.contains(pose) && poses[pose] : more.map { $0.indices.contains(pose - 4) && $0[pose - 4] } ?? false
        }
        /// The strip of moments of the whole figure.
        func phone(_ version: Int = 0) -> (index: Int, strip: Strip)? {
            for index in [version, 1 - version] { if let strip = Self.sound(phones, index) { return (index, strip) } }
            return nil
        }
        func body(_ version: Int = 0) -> Int? { [version, 1 - version].first { bodies?.indices.contains($0) == true && bodies![$0] } }
        /// The face for a state; filled up looks as with plenty.
        func face(_ state: Int, _ version: Int = 0) -> Int? {
            guard let faces else { return nil }
            func has(_ index: Int) -> Bool { faces.indices.contains(index) && faces[index] }
            let row = state == 4 ? 3 : state == 3 ? 0 : min(2, max(0, state))
            // Without one for nothing left, the tired one; then any.
            for wanted in row == 3 ? [3, 2] : [row] { if let hit = [wanted + version * 4, wanted + (1 - version) * 4].first(where: has) { return hit } }
            return faces.indices.first(where: has)
        }
        /// Every picture there is.
        var parts: [Part] {
            (0..<places).filter(has).map { .pose($0) } + (0..<places).filter { strip($0) != nil }.map { .strip($0) }
                + (0..<4).filter { mini($0) == $0 }.map { .mini($0) }
                + (hasPhoto ? [.photo] : []) + (hasMark ? [.mark] : []) + (hasAvatar == true ? [.avatar] : [])
                + (faces ?? []).indices.filter { faces![$0] }.map { .face($0) } + (bodies ?? []).indices.filter { bodies![$0] }.map { .body($0) }
                + (0..<versions).filter { Self.sound(phones, $0) != nil }.map { .phone($0) }
        }
        var moves: Bool { (0..<places).contains { strip($0) != nil } }
        var hasCharacter: Bool { (0..<places).contains(where: has) }
        /// One picture for every reading.
        var single: Int? {
            let all = (0..<places).filter(has)
            return all.count == 1 ? all[0] : nil
        }
        /// The picture for a state, or the nearest there is.
        func pose(_ state: Int, _ version: Int = 0) -> Int? {
            if (0..<states).contains(state), let hit = [state + version * states, state + (1 - version) * states].first(where: has) { return hit }
            // Nothing left is nearly out, only more so.
            if state == 4, let low = [2 + version * states, 2 + (1 - version) * states].first(where: has) { return low }
            return (0..<places).first(where: has)
        }
        /// Two pictures of the one state, to take turns.
        func hasTwo(_ state: Int) -> Bool { pose(state, 0) != pose(state, 1) }

        struct Pick: Equatable { var state: Int; var version = 0; var turns = false }
        /// What is shown now. A state with two pictures changes between them;
        /// with one, the two calm states take turns while there is plenty.
        func pick(_ state: Int, isCalm: Bool, turn: (() -> Int)?) -> Pick {
            guard let turn else { return Pick(state: state) }
            if hasTwo(state) { return Pick(state: state, version: turn(), turns: true) }
            return isCalm ? Pick(state: turn(), turns: true) : Pick(state: state)
        }
        /// The place that takes turns with this one.
        func other(than place: Int, state: Int) -> Int? {
            if hasTwo(state) { let other = (place + states) % places; return has(other) ? other : nil }
            return place < 2 && has(1 - place) ? 1 - place : nil
        }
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

    func size(_ id: String, _ part: Part) -> CGSize? {
        guard !id.isEmpty, Self.isName(id), let source = CGImageSourceCreateWithURL(folder(id).appendingPathComponent(part.file) as CFURL, nil),
              let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = all[kCGImagePropertyPixelWidth] as? Double, let h = all[kCGImagePropertyPixelHeight] as? Double else { return nil }
        return CGSize(width: w, height: h)
    }

    func data(_ id: String, _ part: Part) -> Data? {
        guard !id.isEmpty, Self.isName(id) else { return nil }
        return try? Data(contentsOf: folder(id).appendingPathComponent(part.file))
    }

    /// `parts` come along from the pictures there were, as they are.
    func save(_ art: AUVThemeArt, from old: String = "", _ parts: (Part) -> Bool = { _ in false }) throws -> String {
        var files: [Part: Data] = [:]
        for (index, pose) in art.poses.prefix(4).enumerated() { files[.pose(index)] = try pose.map(Self.compact) }
        for (index, strip) in art.strips.prefix(4).enumerated() { files[.strip(index)] = try strip.map { try Self.compact($0.image) } }
        for (index, mini) in art.minis.prefix(4).enumerated() { files[.mini(index)] = try mini.map(Self.png) }
        files[.photo] = try art.photo.map(Self.jpeg)
        files[.mark] = try art.mark.map(Self.png)
        files[.avatar] = try art.avatar.map(Self.png)
        return try save(files: files, hue: art.poses.compactMap { $0 }.first.map(AUVThemeScheme.hue)
            ?? art.photo.map(AUVThemeScheme.hue), squares: art.squares, strips: art.strips.map { $0.map { .init(count: $0.count, pace: $0.pace) } },
                        from: old, parts)
    }

    /// Everything of one theme as it lies on the disk, to change a part of it
    /// without making the others anew.
    struct Files {
        var parts: [Part: Data] = [:]
        var strips: [Part: Info.Strip] = [:]
        var hue: Double?
        var squares: [String] = []

        /// With its moments, where it has any.
        mutating func put(_ part: Part, _ data: Data?, _ strip: Info.Strip? = nil) { (parts[part], strips[part]) = (data, strip) }
        mutating func swap(_ a: Part, _ b: Part) {
            (parts[a], parts[b]) = (parts[b], parts[a])
            (strips[a], strips[b]) = (strips[b], strips[a])
        }
    }

    func files(_ id: String) -> Files {
        guard let info = info(id) else { return Files() }
        var files = Files(hue: info.hue, squares: info.squares ?? [])
        for part in info.parts {
            switch part {
            case let .strip(index): files.put(part, data(id, part), info.strip(index))
            case let .phone(index): files.put(part, data(id, part), info.phones?[index])
            default: files.put(part, data(id, part))
            }
        }
        return files
    }

    func save(_ files: Files) throws -> String {
        try save(files: files.parts, hue: files.hue, squares: files.squares, strips: (0..<Self.places).map { files.strips[.strip($0)] },
                 phones: (0..<Self.versions).map { files.strips[.phone($0)] })
    }

    private func save(files: [Part: Data], hue: Double?, squares: [String], strips: [Info.Strip?], from old: String, _ kept: (Part) -> Bool) throws -> String {
        var whole = Files(parts: files, hue: hue, squares: squares)
        for (index, strip) in strips.enumerated() { whole.strips[.strip(index)] = strip }
        let before = self.files(old)
        for (part, data) in before.parts where files[part] == nil && kept(part) { whole.put(part, data, before.strips[part]) }
        return try save(whole)
    }

    func save(files: [Part: Data], hue: Double?, squares: [String] = [], strips: [Info.Strip?] = [], phones: [Info.Strip?] = []) throws -> String {
        let id = UUID().uuidString, place = folder(id)
        var info = Info(hasPhoto: files[.photo] != nil, hasMark: files[.mark] != nil, hasAvatar: files[.avatar] != nil, hue: hue,
                        squares: squares.isEmpty ? nil : squares)
        for index in 0..<4 { info.poses[index] = files[.pose(index)] != nil }
        let minis = (0..<4).map { files[.mini($0)] != nil }
        if minis.contains(true) { info.minis = minis }
        func flags(_ count: Int, _ part: (Int) -> Part) -> [Bool]? {
            let all = (0..<count).map { files[part($0)] != nil }
            return all.contains(true) ? all : nil
        }
        (info.more, info.faces, info.bodies) = (flags(Self.places - 4) { .pose($0 + 4) }, flags(Self.faces) { .face($0) }, flags(Self.versions) { .body($0) })
        // As short as it can be: files without the new pictures stay as they were.
        var kept = (0..<Self.places).map { index in files[.strip(index)] != nil && strips.indices.contains(index) ? strips[index] : nil }
        if !kept.dropFirst(4).contains(where: { $0 != nil }) { kept = Array(kept.prefix(4)) }
        if kept.contains(where: { $0 != nil }) { info.strips = kept }
        let films = (0..<Self.versions).map { index in files[.phone(index)] != nil && phones.indices.contains(index) ? phones[index] : nil }
        if films.contains(where: { $0 != nil }) { info.phones = films }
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
        case .pose, .strip, .face, .body, .phone: return isWhole && type == .heic ? data : try compact(image)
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
