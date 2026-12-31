import Foundation

/// The browser helper's word that a page of the person's now shows them signed
/// in at a site whose last read failed. It is the site's name and nothing
/// else, sent as a system-wide notification without content; AUV answers it
/// with one read.
public enum AUVSignedInSignal {
    public static let messageKind = "umaProviderSignedInV1"
    public static let providers = ["claude", "gemini", "workbuddy", "libtv", "grok", "jimeng"]

    public static func provider(from message: [String: Any]) -> String? {
        guard message.count == 2, message["kind"] as? String == messageKind,
              let provider = message["provider"] as? String, providers.contains(provider) else { return nil }
        return provider
    }

    private static func name(_ provider: String) -> CFNotificationName {
        CFNotificationName("com.silkrd.uma.signed-in.\(provider)" as CFString)
    }

    public static func post(_ provider: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name(provider), nil, nil, true)
    }

    nonisolated(unsafe) private static var handler: (@Sendable (String) -> Void)?

    /// Set once, at AUV's start.
    public static func observe(_ take: @escaping @Sendable (String) -> Void) {
        let first = handler == nil
        handler = take
        guard first else { return }
        for provider in providers {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, name, _, _ in
                guard let provider = name.map({ ($0.rawValue as String).split(separator: ".").last.map(String.init) ?? "" }) else { return }
                AUVSignedInSignal.handler?(provider)
            }, name(provider).rawValue, nil, .deliverImmediately)
        }
    }
}
