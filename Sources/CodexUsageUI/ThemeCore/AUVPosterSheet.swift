import CoreGraphics

/// Where the figure and the character stand in the styles that are laid out
/// by a sheet: measured on a page of 402 x 874, or 864 x 661 on its side.
struct AUVPosterSheet {
    enum Hold { case left, middle, right }
    enum Edge { case top(CGFloat), foot(CGFloat) }

    /// The number: how far from its side, from which edge, how high, and how
    /// much of the page it may take across.
    var hold = Hold.left
    var x: CGFloat = 24
    var y = Edge.foot(84)
    var tall: CGFloat = 150
    var across: CGFloat = 0.6
    var sign: CGFloat = 46
    /// The head's middle in parts of the page, and how high it is.
    var head = CGPoint(x: 0.5, y: 0.4)
    var side: CGFloat = 200
    /// A picture that ends in a cut: how wide, its middle, where the cut is,
    /// and how high at most.
    var cut: (across: CGFloat, middle: CGFloat, foot: CGFloat, most: CGFloat) = (1, 0.5, 1, 0.6)
    var tilt: CGFloat = 0

    /// Nil for the styles that find their places themselves.
    init?(_ style: AUVPosterStyle, isWide: Bool, isRival: Bool = false) {
        switch (style, isWide) {
        case (.big, _), (.double, _), (.panels, _): return nil
        case (.cover, false):
            (x, y, tall, across, sign) = (22, .foot(128), 132, 0.62, 46)
            (head, side, cut) = (CGPoint(x: 0.53, y: 0.334), 232, (1.16, 0.53, 0.86, 0.66))
        case (.cover, true):
            (x, y, tall, across, sign) = (30, .foot(150), 136, 0.285, 40)
            (head, side, cut) = (CGPoint(x: 0.53, y: 0.351), 200, (0.62, 0.54, 1.0, 0.80))
        case (.quiet, false):
            (x, y, tall, across, sign) = (88, .top(236), 104, 0.46, 30)
            (head, side, cut) = (CGPoint(x: 0.776, y: 0.595), 50, (0.86, 0.56, 0.985, 0.36))
        case (.quiet, true):
            (x, y, tall, across, sign) = (138, .top(180), 128, 0.36, 36)
            (head, side, cut) = (CGPoint(x: 0.76, y: 0.26), 74, (0.46, 0.74, 0.985, 0.72))
        case (.echo, false):
            (x, y, tall, across, sign) = (24, .foot(86), 150, 0.60, 44)
            (head, side, cut) = (CGPoint(x: 0.83, y: 0.24), 88, (0.92, 0.66, 0.80, 0.50))
        case (.echo, true):
            (x, y, tall, across, sign) = (26, .foot(88), 150, 0.36, 44)
            (head, side, cut) = (CGPoint(x: 0.81, y: 0.185), 86, (0.50, 0.75, 1.02, 0.86))
        case (.strips, false):
            (x, y, tall, across, sign) = (22, .foot(84), 172, 0.76, 56)
            (head, side, cut) = (CGPoint(x: 0.577, y: 0.364), 262, (1.34, 0.55, 0.92, 0.80))
        case (.strips, true):
            (x, y, tall, across, sign) = (28, .foot(84), 170, 0.46, 56)
            (head, side, cut) = (CGPoint(x: 0.52, y: 0.378), 290, (0.82, 0.54, 1.12, 1.10))
        case (.pop, false):
            (hold, x, y, tall, across, sign) = (.middle, 0, .top(0), 98, 0.62, 34)
        case (.pop, true):
            (hold, x, y, tall, across, sign) = (.middle, 0, .top(0), 124, 0.34, 44)
        case (.build, false):
            (x, y, tall, across, sign) = (22, .foot(72), 140, 0.62, 46)
            (head, side, cut, tilt) = (CGPoint(x: 0.555, y: 0.343), 150, (1.02, 0.55, 0.80, 0.55), -7)
        case (.build, true):
            (x, y, tall, across, sign) = (26, .foot(70), 190, 0.43, 60)
            (head, side, cut, tilt) = (CGPoint(x: 0.632, y: 0.312), 172, (0.56, 0.68, 1.0, 0.80), -7)
        case (.tube, false):
            (x, y, tall, across, sign) = (24, .foot(170), 140, 0.66, 42)
            (head, side, cut) = (CGPoint(x: 0.552, y: 0.407), 270, (1.2, 0.54, 0.84, 0.66))
        case (.tube, true):
            (x, y, tall, across, sign) = (30, .foot(154), 170, 0.42, 46)
            (head, side, cut) = (CGPoint(x: 0.66, y: 0.408), 330, (0.70, 0.64, 0.90, 0.86))
        case (.versus, false):
            if isRival {
                (hold, x, y, tall, across, sign) = (.right, 18, .top(516), 112, 0.45, 0)
                (head, side, cut) = (CGPoint(x: 0.358, y: 0.735), 196, (1.02, 0.40, 1.02, 0.48))
            } else {
                (x, y, tall, across, sign) = (18, .foot(438), 112, 0.45, 0)
                (head, side, cut) = (CGPoint(x: 0.617, y: 0.291), 210, (1.02, 0.64, 0.585, 0.46))
            }
        case (.versus, true):
            if isRival {
                (hold, x, y, tall, across, sign) = (.right, 28, .foot(62), 128, 0.30, 0)
                (head, side, cut) = (CGPoint(x: 0.775, y: 0.348), 200, (0.46, 0.78, 1.02, 0.80))
            } else {
                (x, y, tall, across, sign) = (28, .foot(62), 128, 0.30, 0)
                (head, side, cut) = (CGPoint(x: 0.235, y: 0.348), 215, (0.46, 0.25, 1.02, 0.80))
            }
        case (.window, false):
            (hold, x, y, tall, across, sign) = (.middle, 0, .top(80), 690, 0.92, 0)
            (head, side, cut) = (CGPoint(x: 0.512, y: 0.378), 270, (1.30, 0.52, 0.94, 0.74))
        case (.window, true):
            (hold, x, y, tall, across, sign) = (.middle, 0, .top(36), 511, 0.92, 0)
            (head, side, cut) = (CGPoint(x: 0.5, y: 0.408), 270, (0.86, 0.52, 0.99, 0.94))
        case (.moon, false):
            (hold, x, y, tall, across, sign) = (.middle, 0, .foot(122), 128, 0.62, 38)
            (head, side, cut) = (CGPoint(x: 0.612, y: 0.30), 98, (1.0, 0.52, 0.735, 0.46))
        case (.moon, true):
            (x, y, tall, across, sign) = (34, .foot(104), 140, 0.34, 44)
            (head, side, cut) = (CGPoint(x: 0.67, y: 0.266), 96, (0.52, 0.65, 0.96, 0.72))
        }
    }
}

extension AUVPosterPlan {
    /// `share` is the level, for a number that stands beside its mark.
    mutating func place(_ sheet: AUVPosterSheet, _ style: AUVPosterStyle, top: CGFloat, left: CGFloat, right: CGFloat, ratio: CGFloat, percentRatio: CGFloat?, shape: Shape?, own: AUVTheme.Poster, share: Double) {
        let w = size.width, h = size.height, u = unit, big = CGFloat(own.numberSize / 100)

        // The number and its sign, as large as there is room for.
        let sign = percentRatio == nil ? 0 : sheet.sign * u, gap = 8 * u, extra = sign > 0 ? sign * (percentRatio ?? 0) + gap : 0
        let wide = sheet.across * w - extra
        let most = min(sheet.tall * u, wide / max(0.05, ratio))
        var tall = most * min(1, big)
        // Larger than it was laid out only as far as there is room.
        if big > 1 { tall = min(most * big, wide / max(0.05, ratio), sheet.tall * u * 1.12) }
        let across = tall * ratio
        var x: CGFloat = switch sheet.hold {
        case .left: max(sheet.x * u, left)
        case .right: w - max(sheet.x * u, right) - across - extra
        case .middle: (w - across) / 2
        }
        var y: CGFloat = switch sheet.y {
        case let .top(v): max(v * u, v > 0 && v < 100 ? top + 12 * u : 0)
        case let .foot(v): h - v * u - tall
        }
        switch style {
        case .pop:
            let cell = Self.popNumber(isWide: isWide), box = CGRect(x: cell.minX * w, y: cell.minY * h, width: cell.width * w, height: cell.height * h)
            // Lower pages have lower tiles.
            let less = min(1, box.height * 0.58 / max(1, tall))
            tall *= less
            (x, y) = (box.midX - across * less / 2 - extra * 0.4, box.minY + box.height * 0.13)
            number = CGRect(x: x, y: y, width: across * less, height: tall)
        case .quiet:
            // Above its mark, and off the page's edges.
            let line = Self.line(size, unit: u, top: top), mark = line.minY + line.height * CGFloat(1 - share)
            x = line.midX + 22 * u
            y = min(max(mark - tall - 22 * u, line.minY), h * (isWide ? 0.62 : 0.56) - tall)
            number = CGRect(x: x, y: y, width: across, height: tall)
        case .window:
            number = CGRect(x: (w - sheet.across * w) / 2, y: y, width: sheet.across * w, height: max(60, h - y - 96 * u))
        default:
            number = CGRect(x: x, y: y, width: across, height: tall)
        }
        if sign > 0, let percentRatio, style != .window { percent = CGRect(x: number.maxX + gap, y: number.minY, width: sign * percentRatio, height: sign) }

        guard let shape else { return }
        tilt = sheet.tilt + CGFloat(own.tilt)
        let zoom = CGFloat(own.zoom / 100), move = CGPoint(x: w * own.x / 100, y: h * own.y / 100)
        if shape.isCut {
            let tall = min(sheet.cut.across * w / shape.ratio, sheet.cut.most * h) * zoom, wide = tall * shape.ratio
            figure = CGRect(x: sheet.cut.middle * w - wide / 2 + move.x, y: sheet.cut.foot * h - tall + move.y, width: wide, height: tall)
        } else if !isWide, style == .echo || style == .moon || style == .quiet {
            let (tall, foot, middle): (CGFloat, CGFloat, CGFloat) = switch style {
            case .echo: (0.655, 0.80, 0.78)
            case .moon: (0.56, 0.705, 0.5)
            default: (0.40, 0.96, 0.78)
            }
            stand(shape, tall: tall * h, foot: foot * h, middle: middle * w, own)
        } else {
            // Its head in one place, slanted round its middle.
            let tall = sheet.side * u * zoom / max(0.02, shape.head.height), wide = tall * shape.ratio, turn = tilt * .pi / 180
            let dx = (shape.head.midX - 0.5) * wide, dy = (shape.head.midY - 0.5) * tall
            let middle = CGPoint(x: sheet.head.x * w - (dx * cos(turn) - dy * sin(turn)) + move.x, y: sheet.head.y * h - (dx * sin(turn) + dy * cos(turn)) + move.y)
            figure = CGRect(x: middle.x - wide / 2, y: middle.y - tall / 2, width: wide, height: tall)
            if style == .quiet {
                // From head to sole, whatever the page: its feet near the lower edge.
                let foot = h * 0.985 + move.y, most = foot - max(0.06 * h, h * 0.12)
                if figure.height > most { let k = most / figure.height; figure = CGRect(x: middle.x - wide * k / 2, y: 0, width: wide * k, height: most) }
                figure.origin.y = foot - figure.height
                if move.x == 0 { figure.origin.x = min(figure.minX, w * 0.98 - figure.width) }
            }
        }
    }

    /// The tiles of the prints and the wide one among them that has the number.
    static func popTiles(isWide: Bool) -> (across: Int, down: Int) { isWide ? (4, 3) : (2, 5) }
    static func popNumber(isWide: Bool) -> CGRect { isWide ? CGRect(x: 0.25, y: 1.0 / 3, width: 0.5, height: 1.0 / 3) : CGRect(x: 0, y: 0.4, width: 1, height: 0.2) }
    static func popCells(isWide: Bool) -> [CGRect] {
        let (across, down) = popTiles(isWide: isWide), hole = popNumber(isWide: isWide).insetBy(dx: 0.01, dy: 0.01)
        return (0..<across * down).map {
            CGRect(x: CGFloat($0 % across) / CGFloat(across), y: CGFloat($0 / across) / CGFloat(down), width: 1 / CGFloat(across), height: 1 / CGFloat(down))
        }.filter { !$0.intersects(hole) }
    }

    /// The level as one upright line.
    static func line(_ size: CGSize, unit u: CGFloat, top: CGFloat) -> CGRect {
        let isWide = size.width > size.height, from = max((isWide ? 56 : 112) * u, top + (isWide ? 8 : 44) * u)
        return CGRect(x: (isWide ? 116 : 66) * u, y: from, width: 1, height: max(20, size.height - from - (isWide ? 64 : 118) * u))
    }

    /// How much of step `index` of `count` is left, 0 to 1.
    static func step(_ share: Double, _ index: Int, of count: Int) -> Double { min(1, max(0, share * Double(count) - Double(index))) }
}
