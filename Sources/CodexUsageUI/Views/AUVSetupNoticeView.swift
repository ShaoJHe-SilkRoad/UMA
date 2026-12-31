import SwiftUI

/// The line at the top of the main window while the setup guide was left
/// before its end. Until then it stands in for the notices about the browser,
/// which would say the same in other words.
public struct AUVSetupNoticeView<Others: View>: View {
    @ObservedObject private var guide: AUVSetupGuide
    private let language: AppLanguage
    private let others: Others

    public init(guide: AUVSetupGuide, language: AppLanguage, @ViewBuilder others: () -> Others) {
        self.guide = guide
        self.language = language
        self.others = others()
    }

    public var body: some View {
        if guide.isUnfinished || guide.isOpen {
            if !guide.isOpen {
                let copy = AUVSetupCopy(language: language)
                HStack(spacing: 12) {
                    Text(copy.unfinished).font(AUVType.label)
                    Button(copy.goOn, action: guide.show).controlSize(.small)
                        .accessibilityIdentifier("auv.main.setup-continue")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(UMAVisualStyle.surface)
                .overlay(alignment: .bottom) { Rectangle().fill(UMAVisualStyle.separator).frame(height: 0.5) }
            }
        } else {
            others
        }
    }
}
