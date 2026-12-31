import CoreGraphics
import Foundation
import Vision

/// Tells what a picture is and takes it apart: a sheet of four poses on
/// magenta, green or nothing; one character cut out already; or a photo.
/// All of it happens on this Mac.
enum AUVThemeReader {
    enum Finding {
        /// `found` of the four places were made out for certain; a banner
        /// above them is a background the person asked for.
        case sheet([CGImage?], strips: [AUVThemeStrip?] = [], minis: [CGImage?] = [], banner: CGImage? = nil, found: Int)
        case single(CGImage, AUVThemeStrip? = nil)
        case photo(CGImage)
    }

    /// Large enough to fill a phone lying on its side.
    static let poseHeight = 720

    static func read(_ picture: CGImage) -> Finding? { look(picture)?.finding }

    /// With the colours painted under the poses, "#rrggbb" from left to right.
    static func look(_ picture: CGImage) -> (finding: Finding, squares: [String])? {
        let picture = picture.limited(to: 3072)
        let w = picture.width, h = picture.height
        guard w >= 16, h >= 16, let pixels = AUVThemePixels(w, h, picture) else { return nil }
        // A clear ground is cut along its own alpha, whatever the colours.
        var clear = 0, looked = 0
        for i in stride(from: 0, to: w * h, by: 101) {
            looked += 1
            if pixels.at(i % w, i / w)[3] < 60 { clear += 1 }
        }
        let seesThrough = Double(clear) > Double(looked) * 0.12
        func rim(_ key: Key) -> Double {
            var hits = 0, seen = 0
            for x in stride(from: 2, to: w, by: 3) {
                hits += (key.reach(pixels.at(x, 2)) > 105 ? 1 : 0) + (key.reach(pixels.at(x, h - 3)) > 105 ? 1 : 0)
                seen += 2
            }
            return Double(hits) / Double(max(1, seen))
        }
        let key = seesThrough ? Key.clear : rim(.green) > rim(.magenta) ? .green : .magenta
        guard seesThrough || rim(key) > 0.5 else { return (.photo(picture.limited(to: 960)), []) }

        let grid = Grid(pixels, key), rows = grid.rows, colors = grid.squares, end = grid.end
        func columns(_ row: Range<Int>) -> [Range<Int>] { grid.columns(row) }
        guard let last = rows.last, let whole = pixels.image else { return (.photo(picture.limited(to: 960)), []) }
        func inside(_ top: Range<Int>) -> CGImage? {
            let across = columns(top).first ?? 0..<w, rim = 4
            return whole.part(across.lowerBound + rim, top.lowerBound + rim, across.count - rim * 2, top.count - rim * 2)?.limited(to: 960)
        }
        func cells(_ row: Range<Int>, _ count: Int) -> [CGImage?] {
            let found = columns(row)
            let places = found.count == count ? found : (0..<count).map { $0 * w / count..<($0 + 1) * w / count }
            return places.map { whole.part($0.lowerBound, row.lowerBound, $0.count, row.count).flatMap { lift($0, key) } }
        }
        // Four rows of four: each row is one pose, moving.
        // A lower fifth row has the small ones.
        var long = rows, banner: CGImage?
        if long.count > 4, columns(long[0]).count == 1 { banner = inside(long.removeFirst()) }
        if (4...5).contains(long.count), long.filter({ columns($0).count == 4 }).count >= long.count - 1 {
            let minis = long.count == 5 ? level(cells(long.removeLast(), 4), height: miniHeight) : []
            let poses = long.map { cells($0, 4).compactMap { $0 } }
            let tallest = poses.joined().map(\.height).max() ?? 1, scale = min(1, Double(poseHeight) / Double(tallest))
            var strips = poses.map { frames in
                AUVThemeFrames.strip(drawn: frames.map { $0.resized(Int(Double($0.width) * scale), Int(Double($0.height) * scale)) ?? $0 })
            }
            strips = evened(strips)
            let stills = zip(poses, strips).map { frames, strip in strip?.frame(0) ?? frames.first }
            return (.sheet(level(stills), strips: strips, minis: minis, banner: banner, found: strips.filter { $0?.count == 4 }.count), colors)
        }
        if rows.count == 1 {
            if columns(last).count == 4 { return (.sheet(level(cells(last, 4)), found: 4), colors) }
            return whole.part(0, 0, w, end).flatMap { lift($0, key) }.flatMap { level([$0]).first ?? nil }.map { (.single($0), colors) }
        }
        // A banner above, and the four in the last row.
        if rows.count >= 3 || columns(last).count == 4 {
            return (.sheet(level(cells(last, 4)), banner: inside(rows[0]), found: columns(last).count == 4 ? 4 : 0), colors)
        }
        let found = rows.reduce(0) { $0 + (columns($1).count == 2 ? 2 : 0) }
        return (.sheet(level(rows.flatMap { cells($0, 2) }), found: found), colors)
    }

    /// Where on a plain ground something is drawn: rows, places in a row,
    /// and the row of colour squares beneath.
    struct Grid {
        let pixels: AUVThemePixels
        let key: Key
        private(set) var rows: [Range<Int>] = []
        private(set) var squares: [String] = []
        /// Where the squares begin.
        private(set) var end = 0
        var width: Int { pixels.width }

        init?(_ picture: CGImage, _ key: Key) {
            guard let pixels = AUVThemePixels(picture.width, picture.height, picture) else { return nil }
            self.init(pixels, key)
        }

        init(_ pixels: AUVThemePixels, _ key: Key) {
            (self.pixels, self.key, end) = (pixels, key, pixels.height)
            let h = pixels.height
            rows = Self.runs(h, least: Double(h) * 0.02) { y in
                var ground = 0, seen = 0
                for x in stride(from: 0, to: width, by: 3) { seen += 1; if isGround(x, y) { ground += 1 } }
                return Double(ground) > Double(seen) * 0.985
            }
            if rows.count > 1, let foot = rows.last {
                squares = squares(foot)
                if squares.count >= 3, squares.count == columns(foot, least: 0.015).count { rows.removeLast(); end = foot.lowerBound } else { squares = [] }
            }
            // Only squares may be this low; anything else is a crumb.
            rows.removeAll { Double($0.count) < Double(h) * 0.05 }
        }

        func isGround(_ x: Int, _ y: Int) -> Bool { key == .clear ? pixels.at(x, y)[3] < 60 : key.reach(pixels.at(x, y)) > 105 }

        private static func runs(_ count: Int, least: Double, _ isEmpty: (Int) -> Bool) -> [Range<Int>] {
            var out: [Range<Int>] = [], start: Int?
            for i in 0...count {
                if i < count, !isEmpty(i) { start = start ?? i } else if let from = start {
                    if Double(i - from) >= least { out.append(from..<i) }
                    start = nil
                }
            }
            return out
        }

        func columns(_ row: Range<Int>, least: Double = 0.04) -> [Range<Int>] {
            Self.runs(width, least: Double(width) * least) { x in
                var ground = 0, seen = 0
                for y in stride(from: row.lowerBound, to: row.upperBound, by: 3) { seen += 1; if isGround(x, y) { ground += 1 } }
                return Double(ground) > Double(seen) * 0.985
            }
        }

        /// A low row of flat squares of about the same size.
        private func squares(_ row: Range<Int>) -> [String] {
            let places = columns(row, least: 0.015)
            guard Double(row.count) < Double(pixels.height) * 0.15, (3...6).contains(places.count) else { return [] }
            return places.compactMap { place -> String? in
                guard (0.6...1.7).contains(Double(place.count) / Double(row.count)) else { return nil }
                var low = [255, 255, 255], high = [0, 0, 0], sum = [0, 0, 0], seen = 0
                for y in stride(from: row.lowerBound + row.count / 4, to: row.upperBound - row.count / 4, by: 2) {
                    for x in stride(from: place.lowerBound + place.count / 4, to: place.upperBound - place.count / 4, by: 2) {
                        let p = pixels.at(x, y)
                        for c in 0..<3 { let v = Int(p[c]); low[c] = min(low[c], v); high[c] = max(high[c], v); sum[c] += v }
                        seen += 1
                    }
                }
                guard seen > 0, zip(low, high).allSatisfy({ $1 - $0 < 48 }) else { return nil }
                return AUVThemeColor(Double(sum[0]) / Double(seen) / 255, Double(sum[1]) / Double(seen) / 255, Double(sum[2]) / Double(seen) / 255).hex
            }
        }
    }

    /// All as high as the highest, standing on one line.
    static func evened(_ strips: [AUVThemeStrip?]) -> [AUVThemeStrip?] {
        let high = strips.compactMap { $0?.image.height }.max() ?? 1
        return strips.map { strip in
            guard var strip, strip.image.height < high, let out = AUVThemePixels(strip.image.width, high) else { return strip }
            out.context.draw(strip.image, in: CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height))
            strip.image = out.image ?? strip.image
            return strip
        }
    }

    enum Key {
        case magenta, green, clear
        /// How much of the key colour there is, 0 to 255.
        @inline(__always) func reach(_ p: UnsafeMutablePointer<UInt8>) -> Int { reach(Int(p[0]), Int(p[1]), Int(p[2])) }
        @inline(__always) func reach(_ r: Int, _ g: Int, _ b: Int) -> Int {
            switch self {
            case .magenta: min(r, b) - g
            case .green: g - max(r, b)
            case .clear: 0
            }
        }
    }

    /// The figure without its ground, cut to its own size.
    static func lift(_ cell: CGImage, _ key: Key) -> CGImage? {
        guard let p = AUVThemePixels(cell.width, cell.height, cell) else { return nil }
        clear(p, key)
        guard let whole = bounds(p) else { return nil }
        eraseTableLine(p, whole)
        guard let box = bounds(p), box.width > 8, box.height > 8 else { return nil }
        return p.image?.part(Int(box.minX), Int(box.minY), Int(box.width), Int(box.height))
    }

    /// Takes the ground away. Only a narrow rim beside it can have its shine:
    /// there a pixel is part figure and part ground, and gets the colour of
    /// the figure next to it and no more than its share. Everything further
    /// in stays as it was painted, violet hair too.
    static func clear(_ p: AUVThemePixels, _ key: Key) {
        guard key != .clear else { return }
        let w = p.width, h = p.height, count = w * h
        let ground: UInt8 = 0, rim: UInt8 = 1, inner: UInt8 = 2
        var kind = [UInt8](repeating: inner, count: count), front: [Int] = []
        for y in 0..<h {
            for x in 0..<w where key.reach(p.at(x, y)) > 112 || p.at(x, y)[3] < 40 { kind[y * w + x] = ground; front.append(y * w + x) }
        }
        @inline(__always) func around(_ i: Int, _ body: (Int) -> Void) {
            let x = i % w, y = i / w
            if x > 0 { body(i - 1) }
            if x < w - 1 { body(i + 1) }
            if y > 0 { body(i - w) }
            if y < h - 1 { body(i + w) }
        }
        var rims: [Int] = []
        // Cut close, a figure's outermost line has the ground just outside.
        for i in 0..<count where kind[i] == inner && (i % w == 0 || i % w == w - 1 || i < w || i >= count - w) { kind[i] = rim; rims.append(i) }
        front += rims
        for _ in 0..<max(3, min(w, h) / 160) {
            var next: [Int] = []
            for i in front { around(i) { j in if kind[j] == inner { kind[j] = rim; next.append(j) } } }
            rims += next
            front = next
        }
        // From the inside outwards: every pixel is measured against the colour
        // found beside it, so that an outline stays an outline.
        let k: (Double, Double, Double) = key == .magenta ? (255, 0, 255) : (0, 255, 0)
        typealias Tone = (r: Double, g: Double, b: Double)
        var found = [Int: Tone](), line: [Int] = []
        func own(_ i: Int) -> Tone { let c = p.at(i % w, i / w); return (Double(c[0]), Double(c[1]), Double(c[2])) }
        func reach(_ t: Tone) -> Double { key == .magenta ? min(t.r, t.b) - t.g : t.g - max(t.r, t.b) }
        func set(_ i: Int, _ t: Tone, _ share: Double) {
            let c = p.at(i % w, i / w)
            (c[0], c[1], c[2], c[3]) = (UInt8(t.r * share), UInt8(t.g * share), UInt8(t.b * share), UInt8(share * 255))
        }
        // A faint shine, more than the colour beside it has.
        func plain(_ c: Tone, _ f: Tone?) -> Tone {
            let more = reach(c) - max(0, f.map(reach) ?? 0)
            guard more > 0 else { return c }
            return key == .magenta ? (max(0, c.r - more), c.g, max(0, c.b - more)) : (c.r, max(0, c.g - more), c.b)
        }
        func settle(_ i: Int, beside f: Tone?) {
            let c = own(i), much = reach(c)
            if let f {
                let d = (f.r - k.0, f.g - k.1, f.b - k.2), e = (c.r - k.0, c.g - k.1, c.b - k.2)
                let share = min(1, max(0, (d.0 * e.0 + d.1 * e.1 + d.2 * e.2) / max(1, d.0 * d.0 + d.1 * d.1 + d.2 * d.2)))
                let off = hypot(hypot(e.0 - d.0 * share, e.1 - d.1 * share), e.2 - d.2 * share)
                if off < 48 {
                    let t = share > 0.94 ? plain(c, f) : f
                    found[i] = t
                    set(i, t, share > 0.94 ? 1 : share)
                    return
                }
            }
            guard much >= 14 else {
                let t = plain(c, f)
                found[i] = t
                return set(i, t, 1)
            }
            // Neither that colour nor clean: only its shine is taken off.
            let t = plain(c, f)
            found[i] = t
            set(i, t, max(0, 120 - much) / 106)
        }
        func spread() {
            while !line.isEmpty {
                var next: [Int: Tone] = [:]
                for i in line {
                    guard let tone = found[i] else { continue }
                    around(i) { j in if kind[j] == rim, found[j] == nil, next[j] == nil { next[j] = tone } }
                }
                for (j, tone) in next { settle(j, beside: tone) }
                line = Array(next.keys)
            }
        }
        for i in rims { around(i) { j in if kind[j] == inner, found[j] == nil { found[j] = own(j); line.append(j) } } }
        spread()
        // Strands too thin to have an inside.
        for i in rims where found[i] == nil && reach(own(i)) < 14 { found[i] = own(i); line.append(i) }
        spread()
        for i in rims where found[i] == nil { settle(i, beside: nil) }
        for i in 0..<count where kind[i] == ground { p.at(i % w, i / w).update(repeating: 0, count: 4) }

        // Between strands every neighbour may have the ground's shine, and it
        // spreads. A figure that has none of that colour inside loses it all
        // along the edge, as far in as it reaches.
        var inside = 0, shiny = 0
        for i in 0..<count where kind[i] == inner { inside += 1; if reach(own(i)) > 24 { shiny += 1 } }
        guard shiny * 100 < inside else { return }
        // Small gaps closed in by an arm are such places too.
        var edge = rims + (0..<count).filter { kind[$0] == inner && reach(own($0)) > 24 }, seen = Set(edge)
        front = edge
        for _ in 0..<8 {
            var next: [Int] = []
            for i in front { around(i) { j in if kind[j] == inner, reach(own(j)) > 6, seen.insert(j).inserted { next.append(j) } } }
            edge += next
            front = next
        }
        // What is greener than the figure just inside takes that colour, as
        // light or dark as it was itself.
        var changes: [(Int, Tone)] = []
        for i in edge {
            let x = i % w, y = i / w, share = Double(p.at(x, y)[3]) / 255
            guard share > 0 else { continue }
            let c = own(i), mine: Tone = (c.r / share, c.g / share, c.b / share)
            var sum: Tone = (0, 0, 0), found = 0.0
            for v in max(0, y - 5)...min(h - 1, y + 5) {
                for u in max(0, x - 5)...min(w - 1, x + 5) where kind[v * w + u] == inner && !seen.contains(v * w + u) {
                    let t = own(v * w + u)
                    sum = (sum.r + t.r, sum.g + t.g, sum.b + t.b)
                    found += 1
                }
            }
            let more = max(0, reach(mine))
            let plain: Tone = key == .magenta ? (mine.r - more, mine.g, mine.b - more) : (mine.r, mine.g - more, mine.b)
            guard found > 3 else { if more > 0 { changes.append((i, plain)) }; continue }
            let near: Tone = (sum.r / found, sum.g / found, sum.b / found)
            if reach(mine) > max(-8, reach(near) + 24) {
                let light = min(1, max(0.45, (plain.r + plain.g + plain.b) / max(1, near.r + near.g + near.b)))
                changes.append((i, (near.r * light, near.g * light, near.b * light)))
            } else if more > 0 { changes.append((i, plain)) }
        }
        for (i, t) in changes { set(i, t, Double(p.at(i % w, i / w)[3]) / 255) }
    }

    /// A moving picture's figure, all moments cut alike. On a plain ground it
    /// is cut from that; in a film of a room, by the system's own means.
    static func lift(_ reel: AUVThemeFrames.Reel, height: Int = poseHeight) -> (still: CGImage, strip: AUVThemeStrip)? {
        guard let first = reel.frames.first else { return nil }
        let cut: [AUVThemePixels]
        if let key = ground(first) {
            cut = reel.frames.compactMap { frame in
                guard let p = AUVThemePixels(first.width, first.height, frame) else { return nil }
                clear(p, key)
                return p
            }
        } else {
            cut = reel.frames.compactMap { masked($0)?.pixels }
        }
        guard cut.count > 1 else { return nil }
        let boxes = cut.compactMap(bounds)
        guard let one = boxes.first else { return nil }
        let box = boxes.dropFirst().reduce(one) { $0.union($1) }
        guard box.width > 8, box.height > 8 else { return nil }
        let frames = cut.compactMap { $0.image?.part(Int(box.minX), Int(box.minY), Int(box.width), Int(box.height)) }
        guard let strip = AUVThemeFrames.strip(aligned: frames, pace: reel.pace * Double(reel.frames.count) / Double(frames.count), height: height),
              let still = strip.frame(0)?.resized(strip.image.width / strip.count, strip.image.height) else { return nil }
        return (still, strip)
    }

    /// The colour to cut from, if the picture's rim is mostly that.
    static func ground(_ picture: CGImage) -> Key? {
        guard let p = AUVThemePixels(96, 96, picture) else { return nil }
        var clear = 0, magenta = 0, green = 0
        for i in 0..<96 {
            for (x, y) in [(i, 1), (1, i), (94, i)] {
                let c = p.at(x, y)
                if c[3] < 60 { clear += 1 } else if Key.magenta.reach(c) > 105 { magenta += 1 } else if Key.green.reach(c) > 105 { green += 1 }
            }
        }
        return clear > 144 ? .clear : magenta > 144 ? .magenta : green > 144 ? .green : nil
    }

    static func bounds(_ p: AUVThemePixels) -> CGRect? {
        var l = Int.max, t = Int.max, r = -1, b = -1
        for y in 0..<p.height {
            for x in 0..<p.width where p.at(x, y)[3] > 127 {
                l = min(l, x); r = max(r, x); t = min(t, y); b = y
            }
        }
        return r < 0 ? nil : CGRect(x: l, y: t, width: r - l + 1, height: b - t + 1)
    }

    /// Some models draw the edge of a table under a leaning figure: columns
    /// near the bottom that hold only a thin layer go.
    private static func eraseTableLine(_ p: AUVThemePixels, _ box: CGRect) {
        let bottom = Int(box.maxY) - 1, tall = box.height
        let thin = max(3, Int(tall * 0.022)), from = bottom - Int(tall * 0.12), above = max(0, from - Int(tall * 0.1))
        guard from > 0 else { return }
        for x in Int(box.minX)..<Int(box.maxX) {
            var filled = 0
            for y in above...bottom where p.at(x, y)[3] > 60 { filled += 1 }
            guard filled > 0, filled <= thin else { continue }
            for y in from...bottom { p.at(x, y).update(repeating: 0, count: 4) }
        }
    }

    static let miniHeight = 200

    /// One scale for all, standing on one line. One that lies down is low.
    static func level(_ poses: [CGImage?], height most: Int = poseHeight) -> [CGImage?] {
        guard let tallest = poses.compactMap({ $0?.height }).max() else { return poses }
        let scale = min(1, Double(most) / Double(tallest)), height = Int(Double(tallest) * scale)
        return poses.map { pose in
            guard let pose else { return nil }
            let w = max(1, Int(Double(pose.width) * scale)), h = max(1, Int(Double(pose.height) * scale))
            guard let out = AUVThemePixels(w, height) else { return nil }
            out.context.draw(pose, in: CGRect(x: 0, y: 0, width: w, height: h))
            return out.image
        }
    }

    /// `beside` more figures stood next to the one that was taken.
    struct Figure {
        let image: CGImage
        var beside = 0
    }

    /// The figure in an ordinary photo, by the system's own means; nil
    /// where it sees none. Of a character drawn from several sides the
    /// first is taken: that is where the front view stands.
    static func cutOut(_ photo: CGImage) -> Figure? {
        guard let (photo, p) = masked(photo) else { return nil }
        guard let all = bounds(p), all.width > 8, all.height > 8, let whole = p.image else { return nil }
        let views = hasFlatGround(photo) ? sideBySide(p, all) : []
        let first = views.count > 1 ? views[0] : Int(all.minX)..<Int(all.maxX)
        guard let one = whole.part(first.lowerBound, 0, first.count, photo.height), let q = AUVThemePixels(one.width, one.height, one),
              let box = bounds(q), let image = one.part(Int(box.minX), Int(box.minY), Int(box.width), Int(box.height)),
              let figure = level([image])[0] else { return nil }
        return Figure(image: figure, beside: max(0, views.count - 1))
    }

    /// A photo with nothing but its figures left.
    private static func masked(_ photo: CGImage) -> (photo: CGImage, pixels: AUVThemePixels)? {
        let photo = photo.limited(to: 1600)
        let handler = VNImageRequestHandler(cgImage: photo), request = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let mask = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler),
              let p = AUVThemePixels(photo.width, photo.height, photo) else { return nil }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float,
              CVPixelBufferGetWidth(mask) == photo.width, CVPixelBufferGetHeight(mask) == photo.height,
              let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let step = CVPixelBufferGetBytesPerRow(mask)
        for y in 0..<photo.height {
            let line = (base + y * step).assumingMemoryBound(to: Float.self)
            for x in 0..<photo.width {
                let share = min(1, max(0, line[x])), pixel = p.at(x, y)
                for i in 0..<4 { pixel[i] = UInt8(Float(pixel[i]) * share) }
            }
        }
        return (photo, p)
    }

    /// Drawings of a character stand on one colour; two people in a real
    /// photo do not, and stay together.
    static func hasFlatGround(_ photo: CGImage) -> Bool {
        guard let p = AUVThemePixels(64, 64, photo) else { return false }
        var low = [255, 255, 255], high = [0, 0, 0]
        for i in 0..<64 {
            for (x, y) in [(i, 0), (0, i), (63, i)] {
                for c in 0..<3 { let v = Int(p.at(x, y)[c]); low[c] = min(low[c], v); high[c] = max(high[c], v) }
            }
        }
        return zip(low, high).allSatisfy { $1 - $0 < 40 }
    }

    /// The columns of each figure, where all are about as tall.
    static func sideBySide(_ p: AUVThemePixels, _ all: CGRect) -> [Range<Int>] {
        var out: [Range<Int>] = [], start: Int?
        for x in Int(all.minX)...Int(all.maxX) {
            let isFilled = x < Int(all.maxX) && (0..<p.height).contains { y in p.at(x, y)[3] > 127 }
            if isFilled { start = start ?? x } else if let from = start {
                out.append(from..<x)
                start = nil
            }
        }
        let wide = out.filter { Double($0.count) > Double(all.width) * 0.1 }
        let areTall = wide.allSatisfy { columns in
            let filled = (0..<p.height).filter { y in columns.contains { x in p.at(x, y)[3] > 127 } }
            return Double((filled.last ?? 0) - (filled.first ?? 0)) > Double(all.height) * 0.7
        }
        return areTall ? wide : []
    }
}
