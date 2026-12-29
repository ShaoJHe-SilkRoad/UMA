import AppKit
import SwiftUI

/// Sets the liquid in the Desktop Assistant's cards flowing while the panel is
/// dragged, and once after a refresh by hand.
///
/// Nothing is drawn frame by frame: each card hands the shape of its edge to
/// Core Animation once, and the system moves it. The app only says, a few
/// times a second, which way the liquid leans.
@MainActor
public final class UsageFlow: ObservableObject {
    /// While true the cards show a moving edge in place of the still one.
    @Published public private(set) var isFlowing = false

    static let calmDown = 1.1
    /// How often a drag may give the liquid a new lean.
    private static let beat = 0.09

    private let edges = NSHashTable<UsageFlowEdgeView>.weakObjects()
    private var isCalming = false
    private var place: (x: CGFloat, time: TimeInterval)?
    private var ending: Task<Void, Never>?

    public init() {}

    /// The panel is here now. Held still, the liquid calms down by itself.
    public func moved(to x: CGFloat, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let last = place, time - last.time < 0.5 else {
            place = (x, time)
            return stir(lean: 0)
        }
        guard time - last.time >= Self.beat else { return }
        place = (x, time)
        // It stays behind: moved right, it leans left.
        stir(lean: min(1, max(-1, -(x - last.x) / (time - last.time) / 700)))
    }

    /// One gentle push.
    public func nudge() { stir(lean: 0.7) }

    public func stop() {
        ending?.cancel()
        ending = nil
        place = nil
        isCalming = false
        if isFlowing { isFlowing = false }
        AUVThemePictures.forgetParts()
    }

    private func stir(lean: CGFloat) {
        if !isFlowing { isFlowing = true }
        isCalming = false
        for edge in edges.allObjects { edge.stir(lean: lean) }
        currentLean = lean
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled, let self else { return }
            isCalming = true
            currentLean = 0
            for edge in edges.allObjects { edge.calm() }
            try? await Task.sleep(for: .seconds(Self.calmDown))
            if !Task.isCancelled { stop() }
        }
    }

    private var currentLean: CGFloat = 0

    /// A card that joins while the others already move.
    fileprivate func join(_ edge: UsageFlowEdgeView) {
        edges.add(edge)
        if isFlowing, !isCalming { edge.stir(lean: currentLean) }
    }

    var edgesForTesting: [UsageFlowEdgeView] { edges.allObjects }
}

private struct UsageFlowKey: EnvironmentKey {
    static let defaultValue: UsageFlow? = nil
}

extension EnvironmentValues {
    /// Set in the Desktop Assistant only.
    var auvUsageFlow: UsageFlow? {
        get { self[UsageFlowKey.self] }
        set { self[UsageFlowKey.self] = newValue }
    }
}

/// A level's moving end: where it is and what it is made of.
struct UsageFlowEdge: Equatable {
    var look: AUVLook
    /// Where the level begins and ends, and how far its card goes.
    var start: CGFloat
    var front: CGFloat
    var width: CGFloat
    var height: CGFloat
    /// The still level's rounded end.
    var topRadius: CGFloat = 0
    var bottomRadius: CGFloat = 0
    /// The level's own colour, with its thinness, and the same without it.
    var color: Color
    var strong: Color
    /// Brutalist: the solid block at the end of a card's level.
    var hasBlock = false
    /// A small capsule moves less.
    var isSmall = false

    var swell: CGFloat { isSmall ? 2.4 : 4.5 }
    var reach: CGFloat { isSmall ? 5 : 11 }
    /// The still level is kept up to here; nil where there is too little of it.
    var cut: CGFloat? {
        let run = min(isSmall ? 24 : 40, front - start - max(4, max(topRadius, bottomRadius)))
        return run >= swell + reach ? (front - run).rounded(.down) : nil
    }
    var end: CGFloat { min(width, (front + swell * 2 + reach).rounded(.up)) }
}

/// The still level, or while the liquid flows, the same with a moving end.
struct UsageFlowingLevel<Still: View>: View {
    @Environment(\.auvUsageFlow) private var flow
    let edge: UsageFlowEdge
    @ViewBuilder let still: Still

    var body: some View {
        if let flow, let cut = edge.cut { Follower(flow: flow, edge: edge, cut: cut, still: still) } else { still }
    }

    private struct Follower: View {
        @ObservedObject var flow: UsageFlow
        let edge: UsageFlowEdge
        let cut: CGFloat
        let still: Still
        var body: some View {
            if flow.isFlowing {
                ZStack(alignment: .topLeading) {
                    still.clipShape(Path(CGRect(x: 0, y: 0, width: cut, height: edge.height)))
                    UsageFlowEdgeRepresentable(flow: flow, edge: edge, cut: cut)
                        .frame(width: edge.end - cut, height: edge.height)
                        .offset(x: cut)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            } else {
                still
            }
        }
    }
}

private struct UsageFlowEdgeRepresentable: NSViewRepresentable {
    let flow: UsageFlow
    let edge: UsageFlowEdge
    let cut: CGFloat

    func makeNSView(context: Context) -> UsageFlowEdgeView {
        let view = UsageFlowEdgeView(edge: edge, cut: cut)
        flow.join(view)
        return view
    }

    func updateNSView(_ view: UsageFlowEdgeView, context: Context) { view.show(edge, cut: cut) }
}

/// The last few points of a level, as layers the system moves by itself.
final class UsageFlowEdgeView: NSView {
    private var edge: UsageFlowEdge
    private var cut: CGFloat
    /// Leans as a whole.
    private let mover = CALayer()
    /// Painted solid and thinned as one, so that its parts may overlap.
    private let water = CALayer()
    private let body = CALayer()
    private struct Strip { let holder: CALayer; let shape: CAShapeLayer; let goesUp: Bool; let pace: Double }
    private var strips: [Strip] = []
    private var block: CALayer?
    private var isStirred = false
    private var lean: CGFloat = 0
    private var swings = 0

    init(edge: UsageFlowEdge, cut: CGFloat) {
        self.edge = edge
        self.cut = cut
        super.init(frame: .zero)
        let root = CALayer()
        root.isGeometryFlipped = true
        layer = root
        wantsLayer = true
        clipsToBounds = true
        root.addSublayer(mover)
        mover.addSublayer(water)
        water.addSublayer(body)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ edge: UsageFlowEdge, cut: CGFloat) {
        guard edge != self.edge || cut != self.cut else { return }
        self.edge = edge
        self.cut = cut
        let wasStirred = isStirred
        isStirred = false
        build()
        if wasStirred { stir(lean: 0) }
    }

    // MARK: What is there

    private var front: CGFloat { edge.front - cut }
    private var h: CGFloat { edge.height }
    /// One wave's height, and how long it takes to pass.
    private var period: CGFloat { edge.isSmall ? 30 : 46 }
    private var pace: Double { edge.look == .wabiSabi ? 2.8 : 1.5 }

    private func build() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        strips.forEach { $0.holder.removeFromSuperlayer() }
        strips = []
        block?.removeFromSuperlayer()
        let color = NSColor(edge.color).usingColorSpace(.sRGB) ?? .gray
        let strong = NSColor(edge.strong).usingColorSpace(.sRGB) ?? .gray
        water.opacity = Float(color.alphaComponent)
        let solid = color.withAlphaComponent(1).cgColor
        body.backgroundColor = solid
        body.anchorPoint = CGPoint(x: 1, y: 0)
        // Long to the left, so that no lean uncovers its beginning.
        body.bounds = CGRect(x: 0, y: 0, width: front + 60, height: h)
        body.position = CGPoint(x: front, y: 0)
        body.maskedCorners = edge.bottomRadius > 0 ? [.layerMaxXMinYCorner, .layerMaxXMaxYCorner] : [.layerMaxXMinYCorner]
        body.cornerCurve = .continuous
        body.cornerRadius = edge.topRadius
        guard edge.look != .brutalist else {
            guard edge.hasBlock else { return }
            let block = CALayer()
            block.backgroundColor = strong.cgColor
            block.frame = CGRect(x: front - 5, y: 0, width: 5, height: h)
            mover.addSublayer(block)
            self.block = block
            return
        }
        let slow = edge.look == .wabiSabi
        // A paler wave behind the first. It lies under the solid water, so it
        // shows only where it runs ahead, and never tints or crosses it.
        addStrip(to: water, up: false, pace: pace * 1.4) {
            $0.path = self.filled(to: self.edge.swell * 0.9, phase: 2.1)
            $0.fillColor = color.withAlphaComponent(slow ? 0.45 : 0.5).cgColor
        }
        body.removeFromSuperlayer()
        water.addSublayer(body)
        addStrip(to: water, up: true, pace: pace) {
            $0.path = self.filled(to: 0, phase: 0)
            $0.fillColor = solid
        }
        // Light carried in the water, slower than its edge.
        addStrip(to: mover, up: true, pace: pace * 1.7) {
            $0.path = self.line(self.edge.isSmall ? -9 : -19, phase: 0.8)
            $0.fillColor = nil
            $0.strokeColor = (slow ? strong.withAlphaComponent(0.14) : NSColor.white.withAlphaComponent(0.32)).cgColor
            $0.lineWidth = self.edge.isSmall ? 3 : 6
        }
        // The light on the crest.
        addStrip(to: mover, up: true, pace: pace) {
            $0.path = self.line(-0.8, phase: 0)
            $0.fillColor = nil
            $0.strokeColor = slow ? strong.withAlphaComponent(0.6).cgColor : NSColor.white.withAlphaComponent(0.65).cgColor
            $0.lineWidth = slow ? 1 : 1.5
        }
    }

    private func addStrip(to parent: CALayer, up: Bool, pace: Double, _ fill: (CAShapeLayer) -> Void) {
        let holder = CALayer(), shape = CAShapeLayer()
        fill(shape)
        // Flattened against the level's end until the liquid is stirred.
        holder.position = CGPoint(x: front, y: 0)
        holder.transform = CATransform3DMakeScale(0.001, 1, 1)
        holder.opacity = 0
        holder.addSublayer(shape)
        shape.contentsScale = 2
        parent.addSublayer(holder)
        strips.append(Strip(holder: holder, shape: shape, goesUp: up, pace: pace))
    }

    private func wave(_ y: CGFloat, _ phase: Double) -> CGFloat {
        let turn = Double(y / period) * 2 * .pi
        let shape = edge.look == .wabiSabi
            ? 0.6 * sin(turn + phase) + 0.3 * sin(2 * turn + 1.6 + phase) + 0.2 * sin(3 * turn + 2.9)
            : 0.8 * sin(turn + phase) + 0.25 * sin(2 * turn + phase)
        return edge.swell * CGFloat(shape)
    }

    /// From one wave above the card to one below, so that it can go round.
    private func points(_ shift: CGFloat, _ phase: Double) -> [CGPoint] {
        stride(from: -period, through: h + period, by: 2).map { CGPoint(x: shift + wave($0, phase), y: $0) }
    }

    private func line(_ shift: CGFloat, phase: Double) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points(shift, phase))
        return path
    }

    /// The wave and the water behind it.
    private func filled(to right: CGFloat, phase: Double) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points(right, phase))
        path.addLine(to: CGPoint(x: -edge.swell * 2, y: h + period))
        path.addLine(to: CGPoint(x: -edge.swell * 2, y: -period))
        path.closeSubpath()
        return path
    }

    // MARK: How it moves

    /// Up from rest if need be, and leaning a new way.
    func stir(lean share: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if !isStirred {
            isStirred = true
            rise(to: 1, in: 0.35)
            for strip in strips where strip.shape.animation(forKey: "flow") == nil {
                let flow = CABasicAnimation(keyPath: "position.y")
                flow.fromValue = 0
                flow.toValue = strip.goesUp ? -period : period
                flow.duration = strip.pace
                flow.repeatCount = .infinity
                strip.shape.add(flow, forKey: "flow")
            }
        }
        if edge.look == .brutalist {
            // Whole blocks, no liquid.
            leanOver(to: (share * edge.reach / 4).rounded() * 4)
        } else {
            leanOver(to: share * edge.reach)
        }
    }

    func calm() {
        guard isStirred else { return }
        isStirred = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        rise(to: 0, in: UsageFlow.calmDown * 0.9)
        leanOver(to: 0)
    }

    /// 0 is the still level's own end, 1 the full wave.
    private func rise(to share: CGFloat, in seconds: Double) {
        guard edge.look != .brutalist else { return }
        let timing = CAMediaTimingFunction(name: share > 0 ? .easeOut : .easeInEaseOut)
        func change(_ layer: CALayer, _ key: String, _ value: CGFloat) {
            let motion = CABasicAnimation(keyPath: key)
            motion.fromValue = (layer.presentation() ?? layer).value(forKeyPath: key)
            motion.toValue = value
            motion.duration = seconds
            motion.timingFunction = timing
            layer.setValue(value, forKeyPath: key)
            layer.add(motion, forKey: key)
        }
        // The body gives way to the wave, whose middle stays at the level's end.
        change(body, "position.x", front - edge.swell * share)
        change(body, "cornerRadius", edge.topRadius * (1 - share))
        for strip in strips {
            change(strip.holder, "transform.scale.x", max(0.001, share))
            change(strip.holder, "opacity", share)
        }
    }

    private func leanOver(to target: CGFloat) {
        let old = lean
        guard abs(target - old) > 0.3 || target == 0 && old != 0 else { return }
        lean = target
        mover.position.x = target
        guard edge.look != .brutalist else { return }
        // Added to what is still swinging, so that no push is lost.
        let swing = CASpringAnimation(keyPath: "position.x")
        swing.isAdditive = true
        swing.fromValue = old - target
        swing.toValue = 0
        swing.stiffness = edge.look == .wabiSabi ? 40 : 90
        swing.damping = edge.look == .wabiSabi ? 9 : 8
        swing.duration = min(1.4, swing.settlingDuration)
        swings += 1
        mover.add(swing, forKey: "swing\(swings)")
    }

    var movesForTesting: [String] {
        strips.compactMap { $0.shape.animationKeys()?.joined() } + (mover.animationKeys() ?? []).map { _ in "lean" }
    }
}
