import SwiftUI

/// What sets a card in motion besides a new reading, given by its window.
struct UsageMotionCue: Equatable, Sendable {
    /// The window came up: its levels rise from empty.
    var entrance: Date?
    /// A refresh by hand ended: an unchanged card answers with a light.
    var refreshed: Date?
    /// Filled up by hand: the card answers at once, not in its turn.
    var filled: Date?
    /// The card's place in its stack; each starts a moment after the last.
    var place = 0

    static let step = 0.16
    /// An older cue belongs to a card that was there before.
    static func isNow(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSinceNow) < 1 } ?? false }
}

private struct UsageMotionCueKey: EnvironmentKey {
    static let defaultValue = UsageMotionCue()
}

extension EnvironmentValues {
    var auvUsageMotionCue: UsageMotionCue {
        get { self[UsageMotionCueKey.self] }
        set { self[UsageMotionCueKey.self] = newValue }
    }
}

/// Plays the way from one reading to the next. Nothing runs between
/// changes: the clock exists only while something moves.
struct UsageGaugeMover<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auvUsageMotionCue) private var cue

    /// Another agent in the same place is not a change of reading.
    let agent: String
    let reading: UsageGaugeReading
    var look: AUVLook?
    @ViewBuilder let content: (UsageGaugeMoment?) -> Content

    @State private var run: Run?

    private struct Subject: Equatable { let agent: String; let reading: UsageGaugeReading }
    private struct Run: Equatable { let motion: UsageGaugeMotion; let start: Date }

    var body: some View {
        Group {
            if let run, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1 / 60)) { clock in
                    content(run.motion.moment(at: clock.date.timeIntervalSince(run.start)))
                }
            } else {
                content(nil)
            }
        }
        .onChange(of: Subject(agent: agent, reading: reading)) { old, new in
            guard old.agent == new.agent else { return run = nil }
            // A change while moving goes on from where the level is.
            let shown = run.flatMap { $0.motion.moment(at: Date().timeIntervalSince($0.start))?.reading }
            play(UsageGaugeMotion(from: shown ?? old.reading, to: new.reading, look: look ?? .current))
        }
        .onChange(of: cue.entrance, initial: true) {
            guard UsageMotionCue.isNow(cue.entrance) else { return }
            play(UsageGaugeMotion(from: reading.emptied, to: reading, look: look ?? .current))
        }
        .onChange(of: cue.refreshed) {
            guard run == nil, UsageMotionCue.isNow(cue.refreshed) else { return }
            play(UsageGaugeMotion.glint(over: reading, look: look ?? .current))
        }
        .task(id: run) {
            guard let run else { return }
            let left = run.start.addingTimeInterval(run.motion.duration).timeIntervalSinceNow
            try? await Task.sleep(for: .seconds(max(0, left) + 0.05))
            if !Task.isCancelled { self.run = nil }
        }
    }

    private func play(_ motion: UsageGaugeMotion?) {
        run = reduceMotion ? nil : motion.map {
            Run(motion: $0, start: Date().addingTimeInterval(UsageMotionCue.isNow(cue.filled) ? 0 : Double(cue.place) * UsageMotionCue.step))
        }
    }
}

extension UsageGaugeReading {
    /// The same reading with nothing left, where a level starts to rise.
    var emptied: Self {
        func none(_ window: UsageGaugeWindow?) -> UsageGaugeWindow? {
            window.map { UsageGaugeWindow(remainingPercent: $0.remainingPercent.map { _ in 0 }, resetsAt: $0.resetsAt) }
        }
        var empty = Self(lead: lead, primary: none(primary), secondary: none(secondary),
                         isOutdated: isOutdated, isEstimate: isEstimate)
        empty.creditText = "0"
        empty.creditUnit = creditUnit
        return empty
    }
}

/// The gauge card. It moves by itself when its reading changes, and turns
/// into the new material when the look does.
public struct UsageGaugeCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auvUsageMotionCue) private var cue
    @ObservedObject private var themes = AUVThemeStore.shared

    private let reading: UsageGaugeReading
    private let providerID: String
    private let size: CGSize
    private let title: String?
    private let primaryResetText: String
    private let secondaryText: String
    private let statusColor: Color?
    private let showsLogo: Bool
    /// Set where a look is shown that is not in use.
    private let chosenLook: AUVLook?
    /// A change of look gives the card a new identity, so it is read once.
    @State private var turn: AUVLookTurn?

    public init(
        reading: UsageGaugeReading,
        providerID: String,
        size: CGSize,
        title: String? = nil,
        primaryResetText: String,
        secondaryText: String,
        statusColor: Color? = nil,
        showsLogo: Bool = true,
        look: AUVLook? = nil
    ) {
        self.reading = reading
        self.providerID = providerID
        self.size = size
        self.title = title
        self.primaryResetText = primaryResetText
        self.secondaryText = secondaryText
        self.statusColor = statusColor
        self.showsLogo = showsLogo
        chosenLook = look
        _turn = State(initialValue: look == nil ? AUVLookTurn.now : nil)
    }

    public var body: some View {
        if chosenLook == nil, let theme = themes.theme(for: providerID) {
            AUVThemedCard(theme: theme, reading: reading, providerID: providerID, size: size, title: title,
                          primaryResetText: primaryResetText, secondaryText: secondaryText, statusColor: statusColor,
                          showsLogo: showsLogo)
        } else if let turn, !reduceMotion {
            let start = turn.date.addingTimeInterval(Double(cue.place) * 0.09)
            TimelineView(.animation(minimumInterval: 1 / 60)) { clock in
                let seconds = clock.date.timeIntervalSince(start)
                let edge = AUVLookEdge(look: turn.to, seconds: seconds)
                ZStack {
                    face(nil, look: turn.from).mask(edge.beyond.fill(style: FillStyle(eoFill: true)))
                    face(nil, look: turn.to).mask(edge.fill())
                    edge.line.stroke(turn.edgeColor, lineWidth: turn.to == .brutalist ? 4 : 1.5)
                        .clipShape(RoundedRectangle(cornerRadius: size.height * 0.2))
                        .opacity(seconds > 0 && seconds < AUVLookEdge.duration ? 0.9 : 0)
                }
                .frame(width: size.width, height: size.height)
            }
            .task {
                let left = start.addingTimeInterval(AUVLookEdge.duration).timeIntervalSinceNow
                try? await Task.sleep(for: .seconds(max(0, left) + 0.05))
                self.turn = nil
            }
        } else {
            UsageGaugeMover(agent: providerID, reading: reading, look: chosenLook) { face($0, look: chosenLook) }
        }
    }

    private func face(_ moment: UsageGaugeMoment?, look: AUVLook?) -> UsageGaugeCardFace {
        UsageGaugeCardFace(reading: reading, providerID: providerID, size: size, title: title,
                           primaryResetText: primaryResetText, secondaryText: secondaryText,
                           statusColor: statusColor, showsLogo: showsLogo, look: look, moment: moment)
    }
}

// MARK: - A change of look

/// The change of look under way, if a person has just made one.
public struct AUVLookTurn: Equatable, Sendable {
    public let from: AUVLook
    public let to: AUVLook
    public let date: Date

    /// Nil unless the look changed within the last second.
    @MainActor static var now: Self? {
        AUVLookState.shared.turn.flatMap { abs($0.date.timeIntervalSinceNow) < 1 ? $0 : nil }
    }

    var edgeColor: Color {
        switch to {
        case .standard: .white
        case .wabiSabi: AUVLookPalette.moss(isDark: true)
        case .brutalist: AUVLookPalette.system(.caution, isDark: true)
        }
    }
}

/// How far a new look has covered the old one: a wave, a seeping stain, or
/// slabs set one after another.
public struct AUVLookEdge: Shape {
    public static let duration = 0.75
    enum Part: Equatable { case covered, beyond, line }

    let look: AUVLook
    let seconds: Double
    var part = Part.covered

    public init(look: AUVLook, seconds: Double) {
        self.look = look
        self.seconds = seconds
    }

    public var beyond: Self { var edge = self; edge.part = .beyond; return edge }
    public var line: Self { var edge = self; edge.part = .line; return edge }

    public func path(in rect: CGRect) -> Path {
        let share = min(1, max(0, seconds / Self.duration))
        let along = look == .brutalist ? (share * 6).rounded(.down) / 6 : UsageGaugeMotion.easeInOut(share)
        let reach = -34 + (rect.width + 68) * along
        func x(_ y: Double) -> CGFloat {
            switch look {
            case .standard: reach + 9 * CGFloat(sin(y * 4.6 + seconds * 14))
            case .wabiSabi: reach + 13 * CGFloat((sin(y * 5.1 + 0.7) + 0.6 * sin(y * 11.7 + 1.6) + 0.35 * sin(y * 23 + 2.9)) / 1.95)
            case .brutalist: reach
            }
        }
        var path = Path()
        for i in 0...32 {
            let y = Double(i) / 32, point = CGPoint(x: x(y), y: rect.height * CGFloat(y))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if part == .line { return path }
        path.addLine(to: CGPoint(x: -60, y: rect.height))
        path.addLine(to: CGPoint(x: -60, y: 0))
        path.closeSubpath()
        if part == .beyond { path.addRect(rect.insetBy(dx: -60, dy: 0)) }
        return path
    }
}
