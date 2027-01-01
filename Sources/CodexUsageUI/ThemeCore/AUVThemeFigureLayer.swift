import QuartzCore
import SwiftUI

/// A character apart from its card, for the system to move: it breathes, and
/// shows its moments one after the other. AUV draws nothing meanwhile.
struct AUVThemeFigure: Equatable {
    struct ID: Hashable { let art: String; let part: AUVThemeShelf.Part; let width, height, cell, count: Int; var extra = 0 }
    let id: ID
    let frames: [CGImage]
    /// Where it stands, in points from the card's top left corner.
    let box: CGRect
    /// Nothing of it is seen below.
    let floor: CGFloat
    let isTurned: Bool
    /// One cell in points; 0 without a grid.
    let cell: CGFloat
    let pace: Double
    /// Nearly out: slower.
    let isTired: Bool
    /// Slanted round its middle, in degrees, clockwise.
    var tilt: CGFloat = 0

    func with(_ frames: [CGImage]) -> Self {
        Self(id: id, frames: frames, box: box, floor: floor, isTurned: isTurned, cell: cell, pace: pace, isTired: isTired, tilt: tilt)
    }

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.box == b.box && a.floor == b.floor && a.isTurned == b.isTurned && a.isTired == b.isTired && a.tilt == b.tilt
    }
}

final class AUVThemeFigureLayer: CALayer {
    private let body = CALayer(), skin = CALayer()
    private var shown: AUVThemeFigure?

    override init() {
        super.init()
        masksToBounds = true
        body.addSublayer(skin)
        addSublayer(body)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func show(_ figure: AUVThemeFigure, in size: CGSize) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let box = figure.box, tall = min(size.height, figure.floor)
        #if os(macOS)
        frame = CGRect(x: 0, y: size.height - tall, width: size.width, height: tall)
        body.anchorPoint = CGPoint(x: 0.5, y: 0)
        body.position = CGPoint(x: box.midX, y: tall - box.maxY)
        #else
        frame = CGRect(x: 0, y: 0, width: size.width, height: tall)
        body.anchorPoint = CGPoint(x: 0.5, y: 1)
        body.position = CGPoint(x: box.midX, y: box.maxY)
        #endif
        body.bounds = CGRect(origin: .zero, size: box.size)
        skin.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        skin.bounds = body.bounds
        skin.position = CGPoint(x: box.width / 2, y: box.height / 2)
        #if os(macOS)
        let slant = CATransform3DMakeRotation(-figure.tilt * .pi / 180, 0, 0, 1)
        #else
        let slant = CATransform3DMakeRotation(figure.tilt * .pi / 180, 0, 0, 1)
        #endif
        skin.transform = figure.isTurned ? CATransform3DScale(slant, -1, 1, 1) : slant
        skin.magnificationFilter = figure.cell > 0 ? .nearest : .linear
        skin.minificationFilter = figure.cell > 0 ? .nearest : .trilinear
        let old = shown
        shown = figure
        if old?.id != figure.id || old?.pace != figure.pace {
            skin.contents = figure.frames.first.map(AUVThemeOneCopy.contents)
            skin.removeAnimation(forKey: "moments")
            if let old, old.id.art == figure.id.art, old.id.part != figure.id.part {
                // Another state of the same character comes in softly.
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.6
                add(fade, forKey: "state")
            }
            if figure.frames.count > 1 { skin.add(Self.inStep(Self.moments(figure), figure), forKey: "moments") }
        }
        if old?.id != figure.id || old?.isTired != figure.isTired || body.animationKeys()?.isEmpty != false {
            body.removeAllAnimations()
            for (key, move) in Self.breath(figure) { body.add(Self.inStep(move, figure), forKey: key) }
        }
    }

    /// One after the other. Drawn moments rest on the first for a while; a
    /// film runs on evenly.
    private static func moments(_ figure: AUVThemeFigure) -> CAAnimation {
        let rests = figure.frames.count <= 4 && figure.pace >= 0.3
        let stays = figure.frames.indices.map { $0 == 0 && rests ? 4.0 : 1 }, whole = stays.reduce(0, +)
        var at = 0.0, times: [NSNumber] = [0]
        for stay in stays { at += stay; times.append(NSNumber(value: at / whole)) }
        let move = CAKeyframeAnimation(keyPath: "contents")
        move.values = figure.frames.map(AUVThemeOneCopy.contents)
        move.keyTimes = times
        move.calculationMode = .discrete
        move.duration = whole * figure.pace * (figure.isTired && rests ? 1.6 : 1)
        return endless(move)
    }

    private static func breath(_ figure: AUVThemeFigure) -> [(String, CAAnimation)] {
        let slow = figure.isTired ? 1.5 : 1
        if figure.cell > 0 {
            // A whole cell at a time, so that it stays on the grid.
            let move = CAKeyframeAnimation(keyPath: "position.y")
            move.isAdditive = true
            #if os(macOS)
            move.values = [CGFloat.zero, -figure.cell]
            #else
            move.values = [CGFloat.zero, figure.cell]
            #endif
            move.keyTimes = [0, 0.5, 1]
            move.calculationMode = .discrete
            move.duration = 1.7 * slow
            return [("breath", endless(move))]
        }
        // Small ones need a little more to be seen at all.
        let rise = min(0.05, max(figure.frames.count > 1 ? 0.007 : 0.012, 0.8 / figure.box.height))
        func sway(_ path: String, _ from: Double, _ to: Double, _ seconds: Double) -> CAAnimation {
            let move = CABasicAnimation(keyPath: path)
            (move.fromValue, move.toValue) = (from, to)
            move.duration = seconds * slow
            move.autoreverses = true
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            return endless(move)
        }
        var out = [("tall", sway("transform.scale.y", 1, 1 + rise, 1.7)), ("wide", sway("transform.scale.x", 1, 1 - rise * 0.4, 1.7))]
        if figure.frames.count == 1 { out.append(("sway", sway("transform.rotation.z", -0.008, 0.008, 2.9))) }
        return out
    }

    /// Two pictures of one character, one taking the other's place, are at the
    /// same point of every movement on a small screen; different ones are not.
    private static func inStep(_ move: CAAnimation, _ figure: AUVThemeFigure) -> CAAnimation {
        #if !os(macOS)
        let own = figure.id.art.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 }
        move.timeOffset = (CACurrentMediaTime() + Double(own) * 0.37).truncatingRemainder(dividingBy: move.duration * (move.autoreverses ? 2 : 1))
        #endif
        return move
    }

    private static func endless(_ move: CAAnimation) -> CAAnimation {
        move.repeatCount = .infinity
        move.isRemovedOnCompletion = false
        // Slow enough for a few pictures a second.
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 12)
        return move
    }
}

#if os(macOS)
struct AUVThemeFigureView: NSViewRepresentable {
    let figure: AUVThemeFigure
    let size: CGSize

    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ view: Host, context: Context) { view.figure.show(figure, in: size) }

    final class Host: NSView {
        let figure = AUVThemeFigureLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            layer = CALayer()
            wantsLayer = true
            layer?.addSublayer(figure)
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
#else
struct AUVThemeFigureView: UIViewRepresentable {
    let figure: AUVThemeFigure
    let size: CGSize

    func makeUIView(context: Context) -> Host { Host() }
    func updateUIView(_ view: Host, context: Context) { view.figure.show(figure, in: size) }

    final class Host: UIView {
        let figure = AUVThemeFigureLayer()
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            layer.addSublayer(figure)
        }
        required init?(coder: NSCoder) { nil }
    }
}
#endif

extension EnvironmentValues {
    /// Off where a view is made into a picture.
    @Entry var auvThemeMoves = true
    /// Shows a character cheering, in the editor and its preview.
    @Entry var auvThemeCheers = false
    /// Off in the editor, where a state is looked at for as long as one likes.
    @Entry var auvThemeTurns = true
}
