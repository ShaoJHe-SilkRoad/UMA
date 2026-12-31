import CoreGraphics

/// Where a character's head is, so that an avatar shows a face and not half a
/// body: the largest patch of skin near the top, and the hair around it. A
/// character without one (a cat, a robot) is framed by its outline.
enum AUVThemeFace {
    static func head(_ image: CGImage) -> CGRect {
        let scale = max(CGFloat(min(image.width, image.height)) / 96, CGFloat(max(image.width, image.height)) / 288)
        let wide = max(1, Int((CGFloat(image.width) / scale).rounded())), tall = max(1, Int((CGFloat(image.height) / scale).rounded()))
        guard let pixels = AUVThemePixels(wide, tall, image) else { return CGRect(x: 0, y: 0, width: image.width, height: image.height) }
        let found = skin(pixels) ?? outline(pixels)
        return CGRect(x: found.minX * scale, y: found.minY * scale, width: found.width * scale, height: found.height * scale)
    }

    /// The same, moved to where the picture has something all round.
    static func inside(_ image: CGImage) -> CGRect {
        let head = head(image), w = CGFloat(image.width), h = CGFloat(image.height), side = min(head.width, w, h)
        return CGRect(x: min(max(0, head.midX - side / 2), w - side), y: min(max(0, head.midY - side / 2), h - side), width: side, height: side)
    }

    /// A square round a picture that is a face already.
    static func outer(_ image: CGImage) -> CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height), side = max(w, h)
        return CGRect(x: (w - side) / 2, y: h - side, width: side, height: side)
    }

    /// The square a person moved and sized, with nothing where the picture ends.
    static func framed(_ image: CGImage, _ base: CGRect, _ place: AUVTheme.Place) -> CGImage? {
        let area = area(base, place), side = max(8, min(1400, Int(area.width.rounded())))
        guard area.width > 1, let out = AUVThemePixels(side, side) else { return nil }
        let k = CGFloat(side) / area.width, h = CGFloat(image.height)
        out.context.draw(image, in: CGRect(x: -area.minX * k, y: (area.maxY - h) * k, width: CGFloat(image.width) * k, height: h * k))
        return out.image
    }

    /// Larger means less of the picture; moved right, the figure goes right.
    static func area(_ base: CGRect, _ place: AUVTheme.Place) -> CGRect {
        let side = base.width * 100 / CGFloat(place.zoom)
        return CGRect(x: base.midX - side / 2 - side * CGFloat(place.x) / 100, y: base.midY - side / 2 - side * CGFloat(place.y) / 100, width: side, height: side)
    }

    private static func isSkin(_ p: UnsafeMutablePointer<UInt8>) -> Bool {
        let r = Int(p[0]), g = Int(p[1]), b = Int(p[2])
        guard p[3] > 230, r > 205, r > g, g >= b, (14...105).contains(r - b), r - g >= 7 else { return false }
        return (g - b) * 100 <= (r - b) * 52
    }

    private static func skin(_ pixels: AUVThemePixels) -> CGRect? {
        let w = pixels.width, h = pixels.height, low = h * 6 / 10
        var isOpen = [Bool](repeating: false, count: w * low)
        for y in 0..<low { for x in 0..<w { isOpen[y * w + x] = isSkin(pixels.at(x, y)) } }
        var best: (score: Double, box: CGRect)?
        for start in isOpen.indices where isOpen[start] {
            var patch = [start], next = 0
            isOpen[start] = false
            while next < patch.count {
                let i = patch[next], x = i % w, y = i / w
                next += 1
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where (0..<w).contains(x + dx) && (0..<low).contains(y + dy) {
                    let j = (y + dy) * w + x + dx
                    if isOpen[j] { isOpen[j] = false; patch.append(j) }
                }
            }
            guard patch.count >= 24 else { continue }
            // A neck or a shoulder may hang on to it: only its upper part counts.
            let top = patch.map { $0 / w }.min()!, span = max(6, Int(Double(patch.count).squareRoot() * 1.2))
            let face = patch.filter { $0 / w < top + span }
            let xs = face.map { $0 % w }.sorted(), x0 = xs[xs.count / 20], x1 = xs[xs.count - 1 - xs.count / 20]
            let middle = Double(face.reduce(0) { $0 + $1 / w }) / Double(face.count)
            let size = max(8, Double(x1 - x0 + 1)), height = 1 - middle / Double(h)
            // Pale clothes can be as large as a face, but not as high up; and the
            // inside of a cat's ear is too small for one.
            let score = Double(face.count) * height * height * height * height, side = min(size * 2.6, Double(h) * 0.66)
            guard side > Double(min(w, h)) * 0.27, score > best?.score ?? 0 else { continue }
            best = (score, CGRect(x: Double(x0 + x1) / 2 - side / 2, y: middle - side * 0.56, width: side, height: side))
        }
        return best?.box
    }

    private static func outline(_ pixels: AUVThemePixels) -> CGRect {
        let w = pixels.width, h = pixels.height, side = Double(min(w, h)) * 0.6
        var sum = 0, count = 0
        for y in 0..<Int(side) { for x in 0..<w where pixels.at(x, y)[3] > 128 { sum += x; count += 1 } }
        return CGRect(x: (count > 0 ? Double(sum) / Double(count) : Double(w) / 2) - side / 2, y: 0, width: side, height: side)
    }
}
