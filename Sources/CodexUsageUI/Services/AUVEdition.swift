import Foundation

/// The name people see for this version. The bundle's own version must be
/// digits and dots, so the letter is added only where it is shown.
public enum AUVEdition {
    public static let suffix = "S"

    public static func displayVersion(of bundle: Bundle = .main) -> String? {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .map { $0 + suffix }
    }
}
