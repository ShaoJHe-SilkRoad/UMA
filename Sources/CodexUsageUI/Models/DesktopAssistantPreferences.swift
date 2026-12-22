import Foundation

public enum DesktopAssistantDensity: String, CaseIterable, Codable, Sendable {
    case automatic
    case regular
    case minimalist

    /// The person's choice always wins. Only Automatic looks at how many
    /// agents there are: five or more go Minimalist to save room. Ultra Small
    /// is only ever used once it is turned on: then it stands in for
    /// Minimalist, and Automatic goes to it above five agents and to
    /// Minimalist above three.
    public func resolvedDensity(
        visibleProviderCount: Int, allowsUltraSmall: Bool = false
    ) -> DesktopAssistantResolvedDensity {
        switch self {
        case .automatic:
            if allowsUltraSmall {
                return visibleProviderCount > 5 ? .ultraSmall : visibleProviderCount > 3 ? .minimalist : .regular
            }
            return visibleProviderCount >= 5 ? .minimalist : .regular
        case .regular:
            return .regular
        case .minimalist:
            return allowsUltraSmall ? .ultraSmall : .minimalist
        }
    }
}

public enum DesktopAssistantResolvedDensity: String, Codable, Sendable {
    case regular
    case minimalist
    /// Small dials, two in a row.
    case ultraSmall
}

/// A display-relative position keeps the Assistant recoverable when a display
/// disappears or changes resolution. Values are clamped again by the host
/// controller before being applied to an AppKit window.
public struct DesktopAssistantPosition: Codable, Equatable, Sendable {
    public let displayIdentifier: UInt32?
    public let horizontalFraction: Double
    public let verticalFraction: Double

    public init(
        displayIdentifier: UInt32?,
        horizontalFraction: Double,
        verticalFraction: Double
    ) {
        self.displayIdentifier = displayIdentifier
        self.horizontalFraction = Self.clamp(horizontalFraction)
        self.verticalFraction = Self.clamp(verticalFraction)
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0.5 }
        return min(1, max(0, value))
    }
}

public struct DesktopAssistantPreferences: Equatable, Sendable {
    public enum Keys {
        public static let isEnabled = "desktopAssistant.isEnabled"
        public static let isAlwaysOnTop = "desktopAssistant.isAlwaysOnTop"
        public static let density = "desktopAssistant.density"
        public static let position = "desktopAssistant.position"
        public static let allowsUltraSmall = "desktopAssistant.allowsUltraSmall"
        public static let maximumShown = "desktopAssistant.maximumShown"
        public static let showsLowFirst = "desktopAssistant.showsLowFirst"
    }

    public var isEnabled: Bool
    public var isAlwaysOnTop: Bool
    public var density: DesktopAssistantDensity
    public var position: DesktopAssistantPosition?
    public var allowsUltraSmall: Bool
    /// How many agents at most; zero is all of them.
    public var maximumShown: Int
    /// An agent left out by the limit still shows while it runs low.
    public var showsLowFirst: Bool

    public static let maximumShownChoices = Array(0...8)

    public init(
        isEnabled: Bool = true,
        isAlwaysOnTop: Bool = true,
        density: DesktopAssistantDensity = .automatic,
        position: DesktopAssistantPosition? = nil,
        allowsUltraSmall: Bool = false,
        maximumShown: Int = 0,
        showsLowFirst: Bool = true
    ) {
        self.allowsUltraSmall = allowsUltraSmall
        self.maximumShown = max(0, maximumShown)
        self.showsLowFirst = showsLowFirst
        self.isEnabled = isEnabled
        self.isAlwaysOnTop = isAlwaysOnTop
        self.density = density
        self.position = position
    }

    public func resolvedDensity(shownCount: Int) -> DesktopAssistantResolvedDensity {
        density.resolvedDensity(visibleProviderCount: shownCount, allowsUltraSmall: allowsUltraSmall)
    }

    @MainActor
    public static func load(from defaults: UserDefaults = .standard) -> Self {
        load(from: ApplicationPreferences(userDefaults: defaults))
    }

    @MainActor
    public static func load(from preferences: ApplicationPreferences) -> Self {
        let enabled = preferences.value(for: UMAApplicationPreferenceKeys.assistantEnabled)
        let alwaysOnTop = preferences.value(
            for: UMAApplicationPreferenceKeys.assistantAlwaysOnTop
        )
        let densityRawValue = preferences.value(
            for: UMAApplicationPreferenceKeys.assistantDensity
        )
        let density = DesktopAssistantDensity(rawValue: densityRawValue)
            ?? .automatic
        let position = preferences.value(for: UMAApplicationPreferenceKeys.assistantPosition)
            .flatMap { try? JSONDecoder().decode(DesktopAssistantPosition.self, from: $0) }
        return Self(
            isEnabled: enabled,
            isAlwaysOnTop: alwaysOnTop,
            density: density,
            position: position,
            allowsUltraSmall: preferences.value(for: UMAApplicationPreferenceKeys.assistantAllowsUltraSmall),
            maximumShown: preferences.value(for: UMAApplicationPreferenceKeys.assistantMaximumShown),
            showsLowFirst: preferences.value(for: UMAApplicationPreferenceKeys.assistantShowsLowFirst)
        )
    }

    @MainActor
    public func save(to defaults: UserDefaults = .standard) {
        save(to: ApplicationPreferences(userDefaults: defaults))
    }

    @MainActor
    public func save(to preferences: ApplicationPreferences) {
        preferences.set(isEnabled, for: UMAApplicationPreferenceKeys.assistantEnabled)
        preferences.set(
            isAlwaysOnTop,
            for: UMAApplicationPreferenceKeys.assistantAlwaysOnTop
        )
        preferences.set(density.rawValue, for: UMAApplicationPreferenceKeys.assistantDensity)
        preferences.set(allowsUltraSmall, for: UMAApplicationPreferenceKeys.assistantAllowsUltraSmall)
        preferences.set(maximumShown, for: UMAApplicationPreferenceKeys.assistantMaximumShown)
        preferences.set(showsLowFirst, for: UMAApplicationPreferenceKeys.assistantShowsLowFirst)
        if let position, let data = try? JSONEncoder().encode(position) {
            preferences.set(data, for: UMAApplicationPreferenceKeys.assistantPosition)
        } else {
            preferences.remove(UMAApplicationPreferenceKeys.assistantPosition)
        }
    }
}
