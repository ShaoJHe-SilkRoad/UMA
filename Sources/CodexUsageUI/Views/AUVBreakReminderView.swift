import SwiftUI

/// The line AUV puts on this Mac's own screen when it is time for a break.
public struct AUVBreakReminderView: View {
    /// How long it stays when nobody closes it.
    public static let staysFor = AUVBreakReminder.staysFor

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var lookState = AUVLookState.shared
    private let worked: TimeInterval
    private let isChinese: Bool
    private let close: () -> Void

    public init(worked: TimeInterval, language: AppLanguage, close: @escaping () -> Void) {
        self.worked = worked
        isChinese = language == .simplifiedChinese
        self.close = close
    }

    public var body: some View {
        let look = AUVLook.current, isDark = colorScheme == .dark
        let ink = AUVLookPalette.ink(look, isDark: isDark)
        let shape = RoundedRectangle(cornerRadius: look == .standard ? 14 : look == .wabiSabi ? 6 : 0, style: .continuous)
        HStack(spacing: 12) {
            Image(systemName: "figure.walk")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(AUVLookPalette.accent(look, isDark: isDark))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(AUVBreakReminder.title(chinese: isChinese)).font(AUVLookType.text(13, strong: true))
                Text(AUVBreakReminder.text(worked: worked, chinese: isChinese))
                    .font(AUVLookType.text(12)).foregroundStyle(ink.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(isChinese ? "知道了" : "OK", action: close)
                .accessibilityIdentifier("auv.break-reminder.close")
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 340)
        .background(AUVLookPalette.surface(look, isDark: isDark) ?? Color(nsColor: .windowBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(ink.opacity(look == .brutalist ? 1 : 0.15), lineWidth: look == .brutalist ? 2 : 1))
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture(perform: close)
        .accessibilityElement(children: .contain)
    }
}
