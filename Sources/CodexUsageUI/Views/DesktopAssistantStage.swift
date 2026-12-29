import SwiftUI

/// What the Desktop Assistant shows, kept while its readings change.
@MainActor
public final class DesktopAssistantStage: ObservableObject {
    @Published public var cards: [DesktopAssistantCard]
    public let density: DesktopAssistantResolvedDensity
    public let showsStatusIndicator: Bool
    public let showsPercentageRail: Bool
    public let look = AUVLook.current
    /// When the panel last came up, and when a refresh by hand last ended.
    @Published public var entrance: Date?
    @Published public var refreshed: Date?
    /// When the person last filled an agent up.
    @Published public var filled: Date?

    /// The liquid in the cards; the panel's, whatever it shows.
    public let flow: UsageFlow?

    public init(cards: [DesktopAssistantCard], density: DesktopAssistantResolvedDensity,
                showsStatusIndicator: Bool, showsPercentageRail: Bool, flow: UsageFlow? = nil) {
        self.flow = flow
        self.cards = cards
        self.density = density
        self.showsStatusIndicator = showsStatusIndicator
        self.showsPercentageRail = showsPercentageRail
    }
}

public struct DesktopAssistantStageView: View {
    @ObservedObject public private(set) var stage: DesktopAssistantStage
    private let onSelectCard: (String) -> Void

    public init(stage: DesktopAssistantStage, onSelectCard: @escaping (String) -> Void) {
        self.stage = stage
        self.onSelectCard = onSelectCard
    }

    public var body: some View {
        DesktopAssistantView(cards: stage.cards, density: stage.density,
                             showsStatusIndicator: stage.showsStatusIndicator,
                             showsPercentageRail: stage.showsPercentageRail, onSelectCard: onSelectCard)
            .environment(\.auvUsageMotionCue, UsageMotionCue(entrance: stage.entrance, refreshed: stage.refreshed, filled: stage.filled))
            .environment(\.auvUsageFlow, stage.flow)
    }
}
