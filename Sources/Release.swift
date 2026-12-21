import Foundation

struct ReleaseVersion: Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let major = Int(parts[0]), let minor = Int(parts[1]), let patch = Int(parts[2]),
              major >= 0, minor >= 0, patch >= 0 else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
        guard description == value else { return nil }
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

struct GitHubRelease: Decodable {
    static let latestURL = URL(string: "https://api.github.com/repos/LewisStarkov/BarNest/releases/latest")!
    static let releasesURL = URL(string: "https://github.com/LewisStarkov/BarNest/releases")!

    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }

    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var version: ReleaseVersion? {
        guard tag_name.hasPrefix("v") else { return nil }
        return ReleaseVersion(String(tag_name.dropFirst()))
    }

    var isInstallable: Bool {
        guard !draft, !prerelease, version != nil else { return false }
        return ["BarNest.dmg", "BarNest.dmg.sha256"].allSatisfy { name in
            assets.contains {
                $0.name == name &&
                $0.browser_download_url == "\(Self.releasesURL.absoluteString)/download/\(tag_name)/\(name)"
            }
        }
    }
}
