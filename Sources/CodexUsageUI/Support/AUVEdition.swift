import Foundation

/// What differs between the editions of AUV.
enum AUVEdition {
    /// Where AUV looks for a newer stable release: a list as GitHub gives it.
    static let releases = URL(string: "https://api.github.com/repos/ShaoJHe-SilkRoad/UMA/releases?per_page=20")!
    /// The only hosts a release is downloaded from.
    static let downloadHosts: Set<String> = ["github.com"]
    static let releaseHostName = "GitHub"

    /// What this edition does beyond the Mac, for the privacy notice.
    static func moreStorage(_ t: (String, String) -> String) -> [String] { [] }
    static func moreSources(_ t: (String, String) -> String) -> [String] { [] }
}
