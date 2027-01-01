import CoreGraphics
import Foundation

/// How a character fills a whole page or a whole screen: scaled, cropped,
/// slanted and overlapping, instead of only standing there.
public enum AUVPosterStyle: String, Codable, CaseIterable, Sendable {
    /// A huge figure behind the character, on a slanted colour that is the level.
    case big
    /// The whole figure before its own face, printed large in dots.
    case double
    /// Slanted panels: the eyes, the character, the level.
    case panels
    /// A magazine: its name behind the head, the barcode is the level.
    case cover
    /// Nearly nothing: one upright line, one small figure in grey inks.
    case quiet
    /// Ten steps of one movement; those that are left have colour.
    case echo
    /// Close up, in ten strips; the used ones go dark.
    case strips
    /// Screen prints of its face; the used ones are blank paper.
    case pop
    /// A circle, a beam and a wedge in three inks; the circle is the level.
    case build
    /// An old television: colours that do not meet, test bars as the level.
    case tube
    /// Two agents and their two bars.
    case versus
    /// The character within the figures, in colour as far as there is something left.
    case window
    /// Before a moon that wanes.
    case moon

    /// Those that say everything on their own page and leave no corner free.
    var isWhole: Bool { AUVPosterSheet(self, isWide: true) != nil }
    /// Printed on light paper, whatever the window is.
    var isPaper: Bool { [.cover, .quiet, .pop, .build].contains(self) }
    /// Its head alone is larger than a figure's half.
    var isClose: Bool { ![.double, .quiet, .echo, .moon].contains(self) }

    func title(isChinese: Bool) -> String {
        let (english, chinese) = switch self {
        case .big: ("Big Figure", "大字")
        case .double: ("Double Portrait", "双像")
        case .panels: ("Panels", "分镜")
        case .cover: ("Cover", "封面")
        case .quiet: ("Quiet", "留白")
        case .echo: ("Echo", "重影")
        case .strips: ("Strips", "切条")
        case .pop: ("Pop", "波普")
        case .build: ("Construct", "构成")
        case .tube: ("Old TV", "电视")
        case .versus: ("Versus", "对决")
        case .window: ("Window", "字窗")
        case .moon: ("Moon", "月相")
        }
        return isChinese ? chinese : english
    }
}

extension AUVTheme.Portrait {
    var poster: AUVPosterStyle? { AUVPosterStyle(rawValue: rawValue) }
}

extension AUVTheme {
    /// What a person changed about the posters; AUV finds the rest itself.
    public struct Poster: Codable, Hashable, Sendable {
        public enum Back: String, Codable, CaseIterable, Sendable { case own, dots, rays, plain }

        /// Of the figure: larger, moved in parts of the page, and slanted, in degrees.
        public var zoom = 100.0, x = 0.0, y = 0.0, tilt = 0.0
        /// "#rrggbb"; empty is taken from the character.
        public var main = "", ground = "", number = ""
        public var numberSize = 100.0
        public var isNumberInFront = false
        public var back = Back.own
        /// Whom it meets where two are shown; empty is the next one.
        public var rival = ""

        public init() {}

        enum CodingKeys: String, CodingKey { case zoom, x, y, tilt, main, ground, number, numberSize, isNumberInFront, back, rival }

        public init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            func read<Value: Decodable>(_ key: CodingKeys, _ path: WritableKeyPath<Self, Value>) {
                if let value = try? box.decode(Value.self, forKey: key) { self[keyPath: path] = value }
            }
            read(.zoom, \.zoom); read(.x, \.x); read(.y, \.y); read(.tilt, \.tilt)
            read(.main, \.main); read(.ground, \.ground); read(.number, \.number)
            read(.numberSize, \.numberSize); read(.isNumberInFront, \.isNumberInFront); read(.back, \.back); read(.rival, \.rival)
        }

        static let zooms = 60.0...180.0, moves = -40.0...40.0, tilts = -20.0...20.0, numberSizes = 60.0...130.0
        private static let ranges: [(path: WritableKeyPath<Self, Double> & Sendable, range: ClosedRange<Double>)] = [
            (\.zoom, zooms), (\.x, moves), (\.y, moves), (\.tilt, tilts), (\.numberSize, numberSizes),
        ]

        mutating func tidy() {
            for (path, range) in Self.ranges {
                let value = self[keyPath: path]
                self[keyPath: path] = value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : Self()[keyPath: path]
            }
            for path in [\Self.main, \.ground, \.number] where AUVThemeColor(hex: self[keyPath: path]) == nil { self[keyPath: path] = "" }
            if rival.count > 60 { rival = "" }
        }
    }
}

/// Few colours: the character's strongest one, near black and near white.
struct AUVPosterInk: Equatable {
    let main, deep, ground, paper, ray, number: AUVThemeColor
    /// On the main colour, or where no character is near, the figure needs no tint.
    let plain: AUVThemeColor
    /// Near white cannot be read on the main colour, so words turn dark there.
    let isMainLight: Bool

    init(_ theme: AUVTheme, tone: AUVPosterTone, style: AUVPosterStyle? = nil, isLow: Bool = false, isOld: Bool = false) {
        let own = theme.poster, warns = isLow && theme.warns && !isOld
        let picked = AUVThemeColor(hex: own.main).map(AUVPosterTone.init)
        let tone = picked ?? tone
        if isOld { main = .lch(0.42, 0.008, tone.hue) }
        else if warns { main = .lch(0.55, 0.21, 0.42) }
        else { main = AUVThemeColor(hex: own.main) ?? tone.vivid }
        let lab = main.lab
        deep = .lch(max(0.16, lab.l - 0.19), hypot(lab.a, lab.b) * 0.86, atan2(lab.b, lab.a))
        ground = AUVThemeColor(hex: own.ground) ?? {
            switch style {
            case .cover: .lch(0.935, 0.020, tone.hue)
            case .quiet: .lch(0.957, 0.007, tone.hue)
            // Old paper, whoever is printed on it.
            case .pop: .lch(0.915, 0.017, 1.45)
            case .build: .lch(0.915, 0.030, 1.45)
            default: .lch(0.165, 0.014, tone.hue)
            }
        }()
        paper = .lch(0.965, 0.02, tone.hue)
        ray = paper.mixed(with: main, 0.17)
        number = isOld ? paper.mixed(with: ground, 0.45) : warns ? .lch(0.67, 0.21, 0.42) : AUVThemeColor(hex: own.number) ?? (tone.isPale ? .lch(0.80, min(0.13, max(0.07, hypot(lab.a, lab.b) * 0.7)), atan2(lab.b, lab.a)) : paper)
        plain = isOld || warns || !own.number.isEmpty || !tone.isPale ? number : paper
        isMainLight = AUVThemeColor.contrast(paper.luminance, main.luminance) < 2.3
    }

    /// Words on the ground, whatever colour a person gave it.
    var words: AUVThemeColor { AUVThemeColor.contrast(paper.luminance, ground.luminance) >= 4.5 ? paper : AUVThemeColor(0.09, 0.08, 0.08) }
    /// The same over the main colour.
    func over(_ color: AUVThemeColor) -> AUVThemeColor { isMainLight ? .lch(0.165, 0.014, atan2(main.lab.b, main.lab.a)) : color == number ? plain : color }
}

/// The hue a character is known by, and how much of it there is.
struct AUVPosterTone: Equatable, Codable {
    var hue: Double
    var chroma: Double
    /// White hair and white clothes would run into a white figure.
    var isPale = false

    init(hue: Double, chroma: Double) { (self.hue, self.chroma) = (hue, chroma) }
    init(_ color: AUVThemeColor) {
        let lab = color.lab
        self.init(hue: atan2(lab.b, lab.a), chroma: hypot(lab.a, lab.b))
    }

    /// As strong as a print would have it. Yellows are light by nature,
    /// violets are not.
    var vivid: AUVThemeColor {
        let toYellow = max(0, cos(hue - 1.75))
        return .lch(0.60 + 0.22 * pow(toYellow, 1.6), chroma < 0.006 ? 0 : min(0.2, 0.13 + chroma), hue)
    }

    /// The most common strong hue, without skin: that would make every
    /// character orange.
    init(_ image: CGImage) {
        self.init(hue: 4.6, chroma: 0)
        let small = image.limited(to: 160)
        guard let p = AUVThemePixels(small.width, small.height, small) else { return }
        var bins = [(weight: Double, a: Double, b: Double)](repeating: (0, 0, 0), count: 24), count = 0.0, light = 0.0
        for y in 0..<p.height { for x in 0..<p.width {
            let q = p.at(x, y)
            guard q[3] > 220 else { continue }
            count += 1
            light += Double(Int(q[0]) + Int(q[1]) + Int(q[2])) / 765 > 0.8 ? 1 : 0
            let lab = AUVThemeColor(Double(q[0]) / 255, Double(q[1]) / 255, Double(q[2]) / 255).lab, c = hypot(lab.a, lab.b), h = atan2(lab.b, lab.a)
            guard c > 0.012, !(lab.l > 0.76 && c < 0.085 && h > 0.2 && h < 1.22) else { continue }
            let at = Int((h + .pi) / (2 * .pi) * 24) % 24
            bins[at].weight += c; bins[at].a += lab.a; bins[at].b += lab.b
        } }
        isPale = count > 0 && light / count > 0.62
        // Two neighbours count as one, so that a hue on their border is not halved.
        let around = bins.indices.map { bins[$0].weight + 0.7 * (bins[($0 + 1) % 24].weight + bins[($0 + 23) % 24].weight) }
        guard count > 0, let best = around.indices.max(by: { around[$0] < around[$1] }), around[best] / count > 0.0008 else { return }
        let near = [bins[best], bins[(best + 1) % 24], bins[(best + 23) % 24]]
        hue = atan2(near.reduce(0) { $0 + $1.b }, near.reduce(0) { $0 + $1.a })
        chroma = min(0.16, around[best] / count * 2.5)
    }
}

/// Where everything stands. All sums, no drawing, so that it can be tested.
struct AUVPosterPlan: Equatable {
    /// What a picture is like, whatever its size.
    struct Shape: Equatable, Codable {
        /// Width to height.
        var ratio: CGFloat
        /// In parts of the picture, as it is shown.
        var head: CGRect
        /// The middle of its lower half.
        var foot: CGFloat
        /// It ends in a straight cut and has no feet.
        var isCut: Bool
        /// Where there is something, 32 x 32 from the top left.
        var filled: [Bool]

        static let grid = 32
        func isFilled(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard x >= 0, y >= 0, x < 1, y < 1 else { return false }
            return filled[Int(y * CGFloat(Self.grid)) * Self.grid + Int(x * CGFloat(Self.grid))]
        }
        /// From its leftmost to its rightmost part.
        var span: (left: CGFloat, right: CGFloat) {
            let n = Self.grid, columns = (0..<n).filter { x in (0..<n).contains { filled[$0 * n + x] } }
            guard let first = columns.first, let last = columns.last else { return (0, 1) }
            return (CGFloat(first) / CGFloat(n), CGFloat(last + 1) / CGFloat(n))
        }
    }

    let size: CGSize
    let isWide: Bool
    /// The draft's size to this one's, for words and gaps.
    let unit: CGFloat
    var number = CGRect.zero
    var percent: CGRect?
    /// Before it is slanted, round its own middle.
    var figure = CGRect.zero
    var tilt: CGFloat = 0

    /// More of the number than this is never behind the character.
    static let mostCovered = 0.36
    /// Nor of its right end, where the character stands: "47" is not to be read as "41".
    static let mostOfEnd = 0.5

    /// Nor more of a face behind the number, where that is in front.
    static let mostOfFace = 0.12

    /// Laid out across. Number and character beside each other need less than
    /// a square; one above the other, both would be small there.
    static func isWide(_ style: AUVPosterStyle, _ size: CGSize) -> Bool { size.width > size.height * (style == .big ? 0.8 : 1) }

    /// `ratio` is the number's width to its height; `percentRatio` that of its sign.
    init(_ style: AUVPosterStyle, size: CGSize, top: CGFloat = 0, left: CGFloat = 0, right: CGFloat = 0, ratio: CGFloat, percentRatio: CGFloat?, shape: Shape?, own: AUVTheme.Poster, share: Double = 0.5, isRival: Bool = false) {
        let w = size.width, h = size.height, isWide = Self.isWide(style, size)
        self.size = size
        self.isWide = isWide
        unit = isWide ? min(w / 864, h / 661) : min(w / 402, h / 874)
        if let sheet = AUVPosterSheet(style, isWide: isWide, isRival: isRival) {
            place(sheet, style, top: top, left: left, right: right, ratio: ratio, percentRatio: percentRatio, shape: shape, own: own, share: share)
            return
        }
        let u = unit, big = CGFloat(own.numberSize / 100)

        // The number and its sign, as large as there is room for.
        let sign: CGFloat, room: CGSize, corner: CGPoint, isOnFoot: Bool
        switch (style, isWide) {
        case (.big, false): (sign, room, corner, isOnFoot) = (62 * u, CGSize(width: 0.93 * w, height: (own.isNumberInFront && w > 0.55 * h ? 0.29 : 0.42) * h), CGPoint(x: 0.03 * w, y: max(0.135 * h, top + 18 * u)), false)
        case (.big, true): (sign, room, corner, isOnFoot) = (0, CGSize(width: 0.44 * w, height: 0.68 * h), CGPoint(x: max(0.262 * w, left + 0.2 * w), y: 0.145 * h), false)
        case (.double, false): (sign, room, corner, isOnFoot) = (0, CGSize(width: 0.42 * w, height: 0.235 * h), CGPoint(x: 18 * u, y: h - 152 * u), true)
        case (.double, true): (sign, room, corner, isOnFoot) = (46 * u, CGSize(width: 0.36 * w, height: 0.40 * h), CGPoint(x: max(26 * u, left), y: 0.605 * h), true)
        case (.panels, false): (sign, room, corner, isOnFoot) = (38 * u, CGSize(width: 0.56 * w, height: 0.20 * h), CGPoint(x: 22 * u, y: h - 34 * u), true)
        default: (sign, room, corner, isOnFoot) = (42 * u, CGSize(width: 0.36 * w, height: 0.35 * h), CGPoint(x: max(26 * u, left), y: 0.545 * h), true)
        }
        let hasSign = percentRatio != nil && sign > 0, wide = room.width - (hasSign ? sign * (percentRatio ?? 0) + 8 * u : 0)
        let tall = min(room.height, wide / max(0.05, ratio)) * min(1, big), x = corner.x
        // Larger than there is room for would run into the words.
        let more = max(1, big), full = CGSize(width: min(wide, tall * ratio * more), height: min(room.height, min(wide, tall * ratio * more) / max(0.05, ratio)))
        number = CGRect(x: x, y: isOnFoot ? corner.y - full.height : corner.y, width: full.width, height: full.height)
        if hasSign, let percentRatio { percent = CGRect(x: number.maxX + 8 * u, y: number.minY, width: sign * percentRatio, height: sign) }

        guard let shape else { return }
        let slant: CGFloat = style == .big ? (isWide ? -4 : -5) : style == .panels ? (isWide ? 3 : 4) : 0
        tilt = slant + CGFloat(own.tilt)
        let zoom = CGFloat(own.zoom / 100), move = CGPoint(x: w * own.x / 100, y: h * own.y / 100)

        if !isWide, !shape.isCut {
            // An upright page is as high as a figure: it stands there from
            // head to sole, whatever is behind it.
            let (tall, foot, middle): (CGFloat, CGFloat, CGFloat) = switch style {
            // Under a number in front of it, its face is to be seen.
            case .big: (own.isNumberInFront ? max(0.3, 0.915 - number.maxY / h) : 0.70, 0.890, 0.60)
            case .panels: (0.56, 0.752, 0.56)
            default: (0.80, 1 - 18 * u / h, 0.72)
            }
            tilt = CGFloat(own.tilt)
            stand(shape, tall: tall * h, foot: foot * h, middle: middle * w, own)
            var step = 0
            while style == .big, !own.isNumberInFront, step < 14, hides(shape) {
                step += 1
                stand(shape, tall: tall * h * pow(0.96, CGFloat(step)), foot: foot * h, middle: middle * w, own)
            }
        } else if style == .double, !shape.isCut {
            // From head to sole, its feet on the lower edge.
            let tall = 0.957 * h * zoom, wide = tall * shape.ratio, middle = 0.70 * w
            figure = CGRect(x: middle - wide * shape.foot + move.x, y: h - 0.018 * h - tall + move.y, width: wide, height: tall)
            // Leaning far over, its head comes before its feet.
            let past = figure.minX - move.x + min(1, shape.head.maxX) * wide - 0.985 * w
            if past > 0 { figure.origin.x -= past }
        } else if shape.isCut {
            let (across, middle, foot, most): (CGFloat, CGFloat, CGFloat, CGFloat) = switch (style, isWide) {
            case (.big, false): (1.06, 0.52, 0.872, 0.56)
            case (.big, true): (0.56, 0.735, 1.035, 0.92)
            case (.double, false): (1.0, 0.54, 0.672, 0.56)
            case (.double, true): (0.52, 0.72, 1.0, 0.95)
            case (.panels, false): (1.02, 0.56, 0.765, 0.52)
            default: (0.56, 0.72, 1.03, 0.86)
            }
            let tall = min(across * w / shape.ratio, most * h) * zoom, wide = tall * shape.ratio
            figure = CGRect(x: middle * w - wide / 2 + move.x, y: foot * h - tall + move.y, width: wide, height: tall)
        } else {
            // Close up: its head in one place, the rest running off the page.
            let (at, side): (CGPoint, CGFloat) = switch (style, isWide) {
            case (.big, false), (.double, false): (CGPoint(x: 0.60 * w, y: 0.385 * h), 0.47 * w)
            case (.big, true), (.double, true): (CGPoint(x: 0.785 * w, y: 0.25 * h), 0.30 * h)
            case (.panels, false): (CGPoint(x: 0.62 * w, y: 0.40 * h), 0.46 * w)
            default: (CGPoint(x: 0.765 * w, y: 0.41 * h), 0.30 * h)
            }
            func stand(_ at: CGPoint, _ less: CGFloat = 1) -> CGRect {
                let tall = side * zoom * less / max(0.02, shape.head.height), wide = tall * shape.ratio, turn = tilt * .pi / 180
                let dx = (shape.head.midX - 0.5) * wide, dy = (shape.head.midY - 0.5) * tall
                let middle = CGPoint(x: at.x - (dx * cos(turn) - dy * sin(turn)) + move.x, y: at.y - (dx * sin(turn) + dy * cos(turn)) + move.y)
                return CGRect(x: middle.x - wide / 2, y: middle.y - tall / 2, width: wide, height: tall)
            }
            figure = stand(at)
            if style == .big, !own.isNumberInFront {
                // An arm or loose hair may hide the number: then it stands lower, and further right.
                var step = 0
                while step < 16, hides(shape) {
                    step += 1
                    figure = stand(CGPoint(x: min(at.x + CGFloat(step) * 0.012 * w, (isWide ? 0.87 : 0.82) * w), y: at.y + CGFloat(step) * (isWide ? 0.006 : 0.016) * h))
                }
                // Broad ones, or a head that was not found, have to be smaller.
                let last = CGPoint(x: min(at.x + 0.192 * w, (isWide ? 0.87 : 0.82) * w), y: at.y + 16 * (isWide ? 0.006 : 0.016) * h)
                step = 0
                while step < 14, hides(shape) {
                    step += 1
                    figure = stand(last, pow(0.94, CGFloat(step)))
                }
            }
        }
        if shape.isCut, style == .big, !own.isNumberInFront {
            var step = 0
            while step < 14, hides(shape), figure.height > 0.2 * h {
                step += 1
                let foot = figure.maxY, middle = figure.midX, k: CGFloat = 0.95
                figure = CGRect(x: middle - figure.width * k / 2, y: foot - figure.height * k, width: figure.width * k, height: figure.height * k)
            }
        }
        if style == .big, own.isNumberInFront, own.x == 0, own.y == 0, own.zoom == 100 { clearFace(shape) }
    }

    /// The number in front leaves the face free: the character makes room
    /// first, then the number. Where a person put it themself, it stays.
    private mutating func clearFace(_ shape: Shape) {
        var step = 0
        while step < 12, hiddenFace(shape) > Self.mostOfFace {
            step += 1
            if isWide {
                figure.origin.x += 0.01 * size.width
            } else {
                let k: CGFloat = 0.96
                figure = CGRect(x: figure.midX - figure.width * k / 2, y: figure.maxY - figure.height * k, width: figure.width * k, height: figure.height * k)
            }
        }
        step = 0
        while step < 12, hiddenFace(shape) > Self.mostOfFace {
            step += 1
            let k: CGFloat = 0.95
            number.size = CGSize(width: number.width * k, height: number.height * k)
            if let sign = percent { percent = CGRect(x: number.maxX + 8 * unit, y: sign.minY, width: sign.width, height: sign.height) }
        }
    }

    /// How much of the face is behind the number.
    func hiddenFace(_ shape: Shape) -> Double {
        let turn = tilt * .pi / 180, head = shape.head
        var hits = 0
        for row in 0..<12 { for column in 0..<12 {
            let dx = (head.minX + head.width * (CGFloat(column) + 0.5) / 12 - 0.5) * figure.width, dy = (head.minY + head.height * (CGFloat(row) + 0.5) / 12 - 0.5) * figure.height
            let at = CGPoint(x: figure.midX + dx * cos(turn) - dy * sin(turn), y: figure.midY + dx * sin(turn) + dy * cos(turn))
            if number.contains(at) || percent?.contains(at) == true { hits += 1 }
        } }
        return Double(hits) / 144
    }

    /// From head to sole, `tall` high at most, and nothing of it past the
    /// page's sides; then as its person set it.
    mutating func stand(_ shape: Shape, tall: CGFloat, foot: CGFloat, middle: CGFloat, _ own: AUVTheme.Poster) {
        let w = size.width, span = shape.span, side = 0.05 * w
        let high = min(tall, (w - side * 2) / max(0.05, (span.right - span.left) * shape.ratio)), wide = high * shape.ratio
        let left = min(max(middle - wide * (span.left + span.right) / 2, side - wide * span.left), w - side - wide * span.right)
        let zoom = CGFloat(own.zoom / 100)
        figure = CGRect(x: left + wide * (1 - zoom) / 2 + w * own.x / 100, y: foot - high * zoom + size.height * own.y / 100, width: wide * zoom, height: high * zoom)
    }

    private func hides(_ shape: Shape) -> Bool { covered(by: shape) > Self.mostCovered || covered(by: shape, from: 0.55) > Self.mostOfEnd }

    /// How much of the number is behind the character, or of its right part.
    func covered(by shape: Shape, from start: CGFloat = 0) -> Double {
        var hits = 0
        let turn = -tilt * .pi / 180
        for row in 0..<16 { for column in 0..<16 {
            let x = number.minX + number.width * (start + (1 - start) * (CGFloat(column) + 0.5) / 16) - figure.midX, y = number.minY + number.height * (CGFloat(row) + 0.5) / 16 - figure.midY
            let across = (x * cos(turn) - y * sin(turn)) / figure.width + 0.5, down = (x * sin(turn) + y * cos(turn)) / figure.height + 0.5
            if shape.isFilled(across, down) { hits += 1 }
        } }
        return Double(hits) / 256
    }

    // MARK: Slanted edges, in parts of the page

    /// The colour's edge in the big style: its height upright, its left side
    /// on a wide page. It is the level, from nothing to all there is room for.
    static func edge(_ share: Double, isWide: Bool, textEnds: CGFloat = 0.31) -> (CGFloat, CGFloat) {
        let share = CGFloat(min(1, max(0, share)))
        if isWide {
            // Its foot stays clear of the words on the left.
            let middle = 1.1 - share * (1.1 - textEnds - 0.1)
            return (middle + 0.1, middle - 0.1)
        }
        let middle = 0.885 - share * 0.95
        return (middle + 0.065, middle - 0.065)
    }
}
