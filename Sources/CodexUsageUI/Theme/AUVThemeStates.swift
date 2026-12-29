import CoreGraphics
import Foundation

/// One state on a picture of its own: larger, and so clearer, than sixteen
/// places on one sheet can be.
extension AUVThemeReader {
    struct State: @unchecked Sendable {
        /// One, or a few moments of the same pose.
        var frames: [CGImage]
        /// The whole picture's height: two states drawn alike keep their
        /// sizes, whatever the size of the pictures.
        var tall: Double
        var pace = AUVThemeFrames.sheetPace
        var squares: [String] = []
        /// Already one strip, from a film.
        var strip: AUVThemeStrip?
    }

    /// Nil where nothing could be made out, or where the picture holds more
    /// than one state.
    static func state(_ picture: CGImage) -> State? {
        let picture = picture.limited(to: 3072)
        guard let key = ground(picture) else { return photographed(picture) }
        if case let .sheet(_, strips, _, _, _) = look(picture)?.finding, strips.contains(where: { $0 != nil }) { return nil }
        guard let grid = Grid(picture, key), let whole = grid.pixels.image else { return nil }
        let squares = grid.squares
        var rows = grid.rows
        // Two rows so close that no ground is left between them.
        if rows.count == 1, rows[0].count > picture.height * 3 / 4, grid.columns(rows[0]).count == 2 {
            let half = (rows[0].lowerBound + rows[0].upperBound) / 2
            rows = [rows[0].lowerBound..<half, half..<rows[0].upperBound]
        }
        guard !rows.isEmpty, rows.count <= 2 else { return nil }
        var places: [CGRect] = []
        for row in rows {
            var columns = grid.columns(row)
            if rows.count == 2, columns.count != 2 { columns = [0..<grid.width / 2, grid.width / 2..<grid.width] }
            guard columns.count <= 4 else { return nil }
            places += columns.map { CGRect(x: $0.lowerBound, y: row.lowerBound, width: $0.count, height: row.count) }
        }
        let cut = places.compactMap { whole.cropping(to: $0).flatMap { lift($0, key) } }
        let tallest = cut.map(\.height).max() ?? 0
        // Crumbs beside the figure are none.
        let frames = alike(cut.filter { $0.height * 3 > tallest })
        guard !frames.isEmpty else { return nil }
        return State(frames: frames, tall: Double(picture.height), squares: squares)
    }

    /// On white, or in a room: by the system's own means. Four places that
    /// look alike are four moments.
    private static func photographed(_ picture: CGImage) -> State? {
        let w = picture.width / 2, h = picture.height / 2, rim = max(2, w / 40)
        let places = [(0, 0), (1, 0), (0, 1), (1, 1)].compactMap { picture.part($0.0 * w + rim, $0.1 * h + rim, w - rim * 2, h - rim * 2) }
        if places.count == 4, places.dropFirst().allSatisfy({ difference(places[0], $0) < 34 }) {
            let cut = places.compactMap { cutOut($0)?.image }
            // Four of one character, if not in quite the same pose: then one is enough.
            if cut.count == 4, cut.dropFirst().allSatisfy({ AUVThemeFrames.fit(of: $0, to: cut[0]).cost < apart * 2.4 }) {
                return State(frames: alike(cut), tall: Double(picture.height))
            }
        }
        return cutOut(picture).map { State(frames: [$0.image], tall: Double(picture.height)) }
    }

    /// How far two pictures of one size are apart, 0 to 255.
    static func difference(_ a: CGImage, _ b: CGImage) -> Double {
        guard let p = AUVThemePixels(24, 24, a), let q = AUVThemePixels(24, 24, b) else { return 255 }
        var sum = 0
        for y in 0..<24 { for x in 0..<24 { for c in 0..<3 { sum += abs(Int(p.at(x, y)[c]) - Int(q.at(x, y)[c])) } } }
        return Double(sum) / Double(24 * 24 * 3)
    }

    /// An AI draws one of the four sitting where the others lie down. Only
    /// those that fit the first best are moments of the same pose.
    static func alike(_ frames: [CGImage]) -> [CGImage] {
        guard frames.count > 2 else { return frames }
        // Measured both ways: a low one lies wholly within a tall one.
        var fits = frames.map { _ in frames.map { _ in true } }
        for i in frames.indices {
            for j in frames.indices where j > i {
                let far = max(AUVThemeFrames.fit(of: frames[j], to: frames[i]).cost, AUVThemeFrames.fit(of: frames[i], to: frames[j]).cost)
                (fits[i][j], fits[j][i]) = (far < apart, far < apart)
            }
        }
        // Whichever has the most like itself is the pose that was meant; of
        // two such groups the first.
        let best = frames.indices.max { a, b in fits[a].count { $0 } < fits[b].count { $0 } } ?? 0
        return frames.indices.filter { fits[best][$0] }.map { frames[$0] }
    }
    /// Beyond this it is another pose.
    static let apart = 70.0

    /// States drawn apart, brought to one size and one line to stand on.
    static func gather(_ states: [State?]) -> (poses: [CGImage?], strips: [AUVThemeStrip?]) {
        let shares = states.compactMap { state in state.flatMap { s in s.frames.map(\.height).max().map { Double($0) / s.tall } } }
        guard let most = shares.max(), most > 0 else { return ([], []) }
        // As fine as the finest of them, none finer than is ever shown.
        let native = states.compactMap { $0.map { $0.tall * most } }.max() ?? 1, height = min(Double(poseHeight), native)
        var strips: [AUVThemeStrip?] = [], stills: [CGImage?] = []
        for state in states {
            guard let state else { strips.append(nil); stills.append(nil); continue }
            let scale = height / (most * state.tall)
            let frames = state.frames.map { $0.resized(Int(Double($0.width) * scale), Int(Double($0.height) * scale)) ?? $0 }
            strips.append(state.strip ?? AUVThemeFrames.strip(drawn: frames, pace: state.pace))
            stills.append(strips.last!?.frame(0) ?? frames.first)
        }
        strips = evened(strips)
        let moving = zip(strips, stills).map { strip, still in strip?.frame(0) ?? still }
        return (level(moving), strips)
    }

    /// How high the figure itself is in its place.
    static func figureHeight(_ image: CGImage) -> Int { AUVThemePixels(image.width, image.height, image).flatMap(bounds).map { Int($0.height) } ?? image.height }

    /// A state for a theme that has the others already: as tall as told, and
    /// standing in a place as high as theirs.
    static func stood(_ still: CGImage, _ strip: AUVThemeStrip?, tall: Int?, in high: Int?) -> (CGImage, AUVThemeStrip?) {
        guard let tall, let high else { return (still, strip) }
        let scale = Double(tall) / Double(max(1, figureHeight(still)))
        func fit(_ image: CGImage, _ count: Int) -> CGImage {
            let one = min(8192 / count, max(1, Int(Double(image.width / count) * scale))), h = min(max(1, Int(Double(image.height) * scale)), 1400), room = max(high, h)
            guard let out = AUVThemePixels(one * count, room) else { return image }
            out.context.draw(image, in: CGRect(x: 0, y: 0, width: one * count, height: h))
            return out.image ?? image
        }
        return (fit(still, 1), strip.map { AUVThemeStrip(image: fit($0.image, $0.count), count: $0.count, pace: $0.pace) })
    }

    /// The same character as before, going by its colours: then what the new
    /// picture lacks may stay from the old one.
    static func isSame(_ a: CGImage, _ b: CGImage) -> Bool { likeness(a, b) > 0.9 }

    static func likeness(_ a: CGImage, _ b: CGImage) -> Double {
        func tones(_ image: CGImage) -> [Double] {
            var out = [Double](repeating: 0, count: 12 * 3 + 4)
            AUVThemePixels(64, 64, image)?.forEach { p in
                guard p.a > 200 else { return }
                let lab = AUVThemeColor(Double(p.r) / 255, Double(p.g) / 255, Double(p.b) / 255).lab, strength = hypot(lab.a, lab.b)
                guard strength > 0.03 else { return out[36 + min(3, Int(lab.l * 4))] += 0.5 }
                let turn = (atan2(lab.b, lab.a) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1) * 12, low = Int(turn) % 12, part = turn - turn.rounded(.down)
                let light = lab.l < 0.45 ? 0 : lab.l < 0.72 ? 1 : 2
                // Shared between neighbours, so that a shade off is not another colour.
                out[low * 3 + light] += 1 - part
                out[(low + 1) % 12 * 3 + light] += part
            }
            return out
        }
        let x = tones(a), y = tones(b)
        let dot = zip(x, y).reduce(0) { $0 + $1.0 * $1.1 }, size = sqrt(x.reduce(0) { $0 + $1 * $1 } * y.reduce(0) { $0 + $1 * $1 })
        return size > 0 ? dot / size : 0
    }

    /// Which place each picture goes to: by the number in its name, if every
    /// name has another one from 1 to 4, else in the order of the names.
    static func order(_ names: [String]) -> [Int] {
        let numbers = names.map { name -> Int? in
            name.split { !$0.isNumber }.last.flatMap { Int($0) }.flatMap { (1...4).contains($0) ? $0 - 1 : nil }
        }
        let known = numbers.compactMap { $0 }
        if known.count == names.count, Set(known).count == names.count { return known }
        let sorted = names.indices.sorted { names[$0].localizedStandardCompare(names[$1]) == .orderedAscending }
        var out = [Int](repeating: 0, count: names.count)
        for (place, index) in sorted.enumerated() { out[index] = place }
        return out
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
