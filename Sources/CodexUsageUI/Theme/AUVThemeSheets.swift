import CoreGraphics
import Foundation

/// The large pictures a whole theme is made of, taken apart.
extension AUVThemeReader {
    enum Sheet: String, Codable, CaseIterable, Sendable {
        /// Plenty, half, nearly out and nothing left side by side, a row a version.
        case idle
        /// One or two figures from head to foot.
        case body
        /// One or two that cheer, and below them the faces.
        case extras
        /// Eight moments of the whole figure.
        case phone
    }

    /// What was found, each for its place in a theme.
    struct Pieces: @unchecked Sendable {
        var images: [AUVThemeShelf.Part: CGImage] = [:]
        var strips: [AUVThemeShelf.Part: AUVThemeStrip] = [:]
        var squares: [String] = []
        var isEmpty: Bool { images.isEmpty && strips.isEmpty }
        var parts: Set<AUVThemeShelf.Part> { Set(images.keys).union(strips.keys) }
        /// It holds the calm states, so those that were there make room.
        var isIdle: Bool { images.keys.filter { if case let .pose(place) = $0 { place % AUVThemeShelf.states != 3 } else { false } }.count > 2 }

        mutating func add(_ other: Pieces) {
            images.merge(other.images) { $1 }
            strips.merge(other.strips) { $1 }
            if squares.isEmpty { squares = other.squares }
        }
    }

    /// Nil for a picture that is none of the four, or not the one that was meant.
    static func pieces(_ picture: CGImage, as wanted: Sheet? = nil) -> Pieces? {
        let picture = picture.limited(to: 4096)
        guard let key = ground(picture), let grid = Grid(picture, key), let whole = grid.pixels.image else { return nil }
        var rows = grid.rows.map { ($0, places($0, grid)) }
        // Two whole figures whose hair or hems reach over each other's columns.
        if wanted == nil || wanted == .body, rows.count == 1, rows[0].1.count == 1, let two = apart(rows[0].0, grid, key) {
            return Pieces(images: [.body(0): two[0].limited(to: AUVThemeShelf.Part.body(0).longest), .body(1): two[1].limited(to: AUVThemeShelf.Part.body(0).longest)], squares: grid.squares)
        }
        guard let sheet = wanted ?? kind(rows, grid) else { return nil }
        // A model that leaves no ground between two rows.
        if rows.count == 1, sheet == .idle || sheet == .phone, grid.width * 5 < grid.pixels.height * 7, rows[0].0.count > grid.pixels.height * 3 / 5, rows[0].1.count >= 3 {
            let row = rows[0].0, half = (row.lowerBound + row.upperBound) / 2
            rows = [row.lowerBound..<half, half..<row.upperBound].map { ($0, places($0, grid)) }
        }
        func cut(_ row: (Range<Int>, [Range<Int>]), _ count: Int) -> [CGImage?] {
            let across = row.1.count == count ? row.1 : (0..<count).map { $0 * grid.width / count..<($0 + 1) * grid.width / count }
            return across.map { whole.part($0.lowerBound, row.0.lowerBound, $0.count, row.0.count).flatMap { lift($0, key) } }
        }
        var out = Pieces(squares: grid.squares)
        switch sheet {
        case .idle:
            // Two rows of two are one version.
            let isSquare = rows.count == 2 && rows.allSatisfy { $0.1.count == 2 }
            guard (1...2).contains(rows.count) else { return nil }
            let figures = isSquare ? rows.flatMap { cut($0, 2) } : rows.flatMap { cut($0, 4) }
            for (index, image) in level(figures).enumerated() where image != nil {
                out.images[.pose([0, 1, 2, 4][index % 4] + index / 4 * AUVThemeShelf.states)] = image
            }
        case .body:
            guard let row = rows.max(by: { $0.0.count < $1.0.count }) else { return nil }
            for (index, image) in cut(row, min(2, max(1, row.1.count))).enumerated() { out.images[.body(index)] = image?.limited(to: AUVThemeShelf.Part.body(0).longest) }
        case .extras:
            let first = rows.first, hasCheer = first.map { $0.1.count <= 2 } ?? false
            if let first, hasCheer { for (index, image) in level(cut(first, max(1, first.1.count))).enumerated() { out.images[.pose(3 + index * AUVThemeShelf.states)] = image } }
            for (version, row) in rows.dropFirst(hasCheer ? 1 : 0).prefix(AUVThemeShelf.versions).enumerated() {
                for (index, image) in faces(cut(row, 4)).enumerated() { out.images[.face(index + version * 4)] = image }
            }
        case .phone:
            guard (1...2).contains(rows.count) else { return nil }
            let frames = alike(rows.flatMap { cut($0, rows.count == 1 ? max(1, $0.1.count) : 4) }.compactMap { $0?.limited(to: 1200) })
            let widest = frames.map(\.width).max() ?? 1, share = min(1, 8192 / Double(max(1, frames.count)) / Double(widest) * 0.86)
            guard let strip = AUVThemeFrames.strip(drawn: frames.map { $0.resized(Int(Double($0.width) * share), Int(Double($0.height) * share)) ?? $0 }, pace: phonePace) else { return nil }
            out.strips[.phone(0)] = strip
        }
        return out.isEmpty ? nil : out
    }

    static let phonePace = 0.28

    /// Two figures that overlap from left to right without touching, by what
    /// hangs together. Nil if it is one, or if they do touch.
    private static func apart(_ row: Range<Int>, _ grid: Grid, _ key: Key) -> [CGImage]? {
        let step = max(1, row.count / 420), w = grid.width / step, h = row.count / step
        guard w > 8, h > 8, w * 10 > h * 7, let whole = grid.pixels.image?.part(0, row.lowerBound, grid.width, row.count) else { return nil }
        var mark = [UInt8](repeating: 0, count: w * h), parts: [(id: UInt8, count: Int, top: Int, foot: Int, middle: Int)] = []
        // A cell with any ground in it parts them: a narrow gap must hold.
        func isOpen(_ x: Int, _ y: Int) -> Bool {
            (0..<step).allSatisfy { d in !grid.isGround(min(grid.width - 1, x * step + d), min(grid.pixels.height - 1, row.lowerBound + y * step + d)) }
        }
        var open = [Bool](repeating: false, count: w * h)
        for y in 0..<h { for x in 0..<w { open[y * w + x] = isOpen(x, y) } }
        for start in open.indices where open[start] && mark[start] == 0 && parts.count < 250 {
            let id = UInt8(parts.count + 1)
            var stack = [start], count = 0, top = h, foot = 0, sum = 0
            mark[start] = id
            while let i = stack.popLast() {
                let x = i % w, y = i / w
                count += 1; sum += x; top = min(top, y); foot = max(foot, y)
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where (0..<w).contains(x + dx) && (0..<h).contains(y + dy) {
                    let j = (y + dy) * w + x + dx
                    if open[j], mark[j] == 0 { mark[j] = id; stack.append(j) }
                }
            }
            parts.append((id, count, top, foot, sum / count))
        }
        let large = parts.sorted { $0.count > $1.count }.prefix(3), all = parts.reduce(0) { $0 + $1.count }
        guard large.count >= 2, large.prefix(2).allSatisfy({ $0.count * 4 > all && ($0.foot - $0.top) * 10 > h * 7 }) else { return nil }
        let two = large.prefix(2).sorted { $0.middle < $1.middle }
        // Every cell to the nearer of the two, from their edges outwards, so
        // that rims and loose ends go with whom they belong to.
        var side = [UInt8](repeating: 0, count: w * h), front: [Int] = []
        for i in mark.indices { if mark[i] == two[0].id { side[i] = 1; front.append(i) } else if mark[i] == two[1].id { side[i] = 2; front.append(i) } }
        var next = 0
        while next < front.count {
            let i = front[next], x = i % w, y = i / w
            next += 1
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where (0..<w).contains(x + dx) && (0..<h).contains(y + dy) {
                let j = (y + dy) * w + x + dx
                if side[j] == 0 { side[j] = side[i]; front.append(j) }
            }
        }
        let out = [UInt8(1), 2].compactMap { which -> CGImage? in
            guard let p = AUVThemePixels(whole.width, whole.height, whole) else { return nil }
            clear(p, key)
            for y in 0..<p.height { for x in 0..<p.width where side[min(h - 1, y / step) * w + min(w - 1, x / step)] != which {
                let q = p.at(x, y)
                (q[0], q[1], q[2], q[3]) = (0, 0, 0, 0)
            } }
            guard let box = bounds(p) else { return nil }
            return p.image?.part(Int(box.minX), Int(box.minY), Int(box.width), Int(box.height))
        }
        return out.count == 2 ? out : nil
    }

    /// More than one of what its name says, one beside the other.
    static func several(_ picture: CGImage, of part: AUVThemeShelf.Part) -> Pieces? {
        let sheet: Sheet
        switch part {
        case .body: sheet = .body
        case .face, .pose(3): sheet = .extras
        default: return nil
        }
        let picture = picture.limited(to: 4096)
        guard let key = ground(picture), let grid = Grid(picture, key), let row = grid.rows.first, grid.rows.count <= 2 else { return nil }
        let count = grid.columns(row).count
        guard part == .pose(3) ? count == 2 && grid.rows.count == 1 : sheet == .body ? count == 2 && grid.rows.count == 1 : count == 4 else { return nil }
        return pieces(picture, as: sheet)
    }

    /// Which of the four it is, going by how it is laid out.
    private static func kind(_ rows: [(Range<Int>, [Range<Int>])], _ grid: Grid) -> Sheet? {
        func tall(_ row: (Range<Int>, [Range<Int>])) -> Double {
            let shapes = row.1.map { Double(height($0, row.0, grid)) / Double(max(1, $0.count)) }.sorted()
            return shapes.isEmpty ? 0 : shapes[shapes.count / 2]
        }
        // Moments are all as high; somebody worn out sits lower than one who is not.
        func isEven(_ row: (Range<Int>, [Range<Int>])) -> Bool {
            let all = row.1.map { height($0, row.0, grid) }
            return (all.min() ?? 0) * 100 > (all.max() ?? 0) * 88
        }
        switch rows.count {
        case 1: return (1...2).contains(rows[0].1.count) && tall(rows[0]) > 1.7 ? .body : nil
        case 2 where rows.allSatisfy { $0.1.count == 4 }: return rows.allSatisfy { tall($0) > 1.6 && isEven($0) } ? .phone : .idle
        case 2, 3:
            guard (1...2).contains(rows[0].1.count), rows.dropFirst().allSatisfy({ $0.1.count == 4 }), !isBanner(rows[0], grid) else { return nil }
            return .extras
        default: return nil
        }
    }

    private static func places(_ row: Range<Int>, _ grid: Grid) -> [Range<Int>] { grid.columns(row) }

    /// How high the figure in one place is; all of a row are given the row's height.
    private static func height(_ place: Range<Int>, _ row: Range<Int>, _ grid: Grid) -> Int {
        let filled = row.filter { y in stride(from: place.lowerBound, to: place.upperBound, by: 3).contains { !grid.isGround($0, y) } }
        return (filled.last ?? 0) - (filled.first ?? 0) + 1
    }

    /// A background fills its place to the corners; somebody with raised arms does not.
    private static func isBanner(_ row: (Range<Int>, [Range<Int>]), _ grid: Grid) -> Bool {
        guard row.1.count == 1, let place = row.1.first, place.count > grid.width * 3 / 5 else { return false }
        var ground = 0, seen = 0
        for y in stride(from: row.0.lowerBound, to: row.0.upperBound, by: 5) { for x in stride(from: place.lowerBound, to: place.upperBound, by: 5) { seen += 1; if grid.isGround(x, y) { ground += 1 } } }
        return ground * 20 < seen
    }

    /// In squares of one size, so that all heads stay as large as drawn.
    static func faces(_ cut: [CGImage?]) -> [CGImage?] {
        let side = cut.compactMap { $0.map { max($0.width, $0.height) } }.max() ?? 1, target = min(640, side), scale = Double(target) / Double(side)
        return cut.map { face in
            guard let face, let out = AUVThemePixels(target, target) else { return nil }
            let w = Double(face.width) * scale, h = Double(face.height) * scale
            out.context.draw(face, in: CGRect(x: (Double(target) - w) / 2, y: 0, width: w, height: h))
            return out.image
        }
    }

    /// A picture for one place that is known already, whatever its ground.
    static func piece(_ picture: CGImage, for part: AUVThemeShelf.Part) -> Pieces? {
        var out = Pieces()
        switch part {
        case .photo: out.images[part] = picture.limited(to: 1600)
        case .mark, .avatar: out.images[part] = picture.limited(to: 256)
        case .pose:
            guard let state = state(picture), let still = gather([state]).poses.first ?? nil else { return nil }
            out.images[part] = still
            out.squares = state.squares
        case .face, .body, .mini:
            let figure: CGImage?
            if let key = ground(picture), let grid = Grid(picture.limited(to: 4096), key), let whole = grid.pixels.image?.part(0, 0, grid.width, grid.end) {
                figure = lift(whole, key)
                out.squares = grid.squares
            } else if case .face = part, isRoundOrFull(picture) { figure = picture } else { figure = cutOut(picture)?.image }
            guard let figure else { return nil }
            switch part {
            case .face: out.images[part] = faces([figure])[0]
            case .mini: out.images[part] = level([figure], height: miniHeight)[0]
            default: out.images[part] = figure.limited(to: part.longest)
            }
        case .strip, .phone: return nil
        }
        return out.isEmpty ? nil : out
    }

    /// A portrait that is a finished square already keeps its background.
    private static func isRoundOrFull(_ picture: CGImage) -> Bool { (0.8...1.25).contains(Double(picture.width) / Double(max(1, picture.height))) && !hasFlatGround(picture) }
}
