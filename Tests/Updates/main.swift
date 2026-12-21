import Foundation

func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        print("FAIL: \(message)")
        exit(1)
    }
}

require(ReleaseVersion("1.10.0")! > ReleaseVersion("1.2.9")!, "Numeric version comparison")
require(ReleaseVersion("2.0.0")! > ReleaseVersion("1.99.99")!, "Major version comparison")
require(ReleaseVersion("1.2.0")! == ReleaseVersion("1.2.0")!, "Equal versions")
for invalid in ["1.2", "1.2.3-beta", "v1.2.3", "01.2.3", "1.-2.3", "1.+2.3", "1.2.3/"] {
    require(ReleaseVersion(invalid) == nil, "Reject malformed version \(invalid)")
}

let tag = "v1.2.0"
let base = "\(GitHubRelease.releasesURL.absoluteString)/download/\(tag)"
let dmg = GitHubRelease.Asset(name: "BarNest.dmg", browser_download_url: "\(base)/BarNest.dmg")
let checksum = GitHubRelease.Asset(name: "BarNest.dmg.sha256", browser_download_url: "\(base)/BarNest.dmg.sha256")
let release = GitHubRelease(tag_name: tag, draft: false, prerelease: false, assets: [dmg, checksum])
require(release.isInstallable, "Published release containing both assets")
require(release.version! > ReleaseVersion("1.1.3")!, "Update available")
require(!GitHubRelease(tag_name: tag, draft: true, prerelease: false, assets: [dmg, checksum]).isInstallable, "Reject draft")
require(!GitHubRelease(tag_name: tag, draft: false, prerelease: true, assets: [dmg, checksum]).isInstallable, "Reject prerelease")
require(!GitHubRelease(tag_name: tag, draft: false, prerelease: false, assets: [dmg]).isInstallable, "Require checksum")
require(!GitHubRelease(tag_name: "v1.1.3", draft: false, prerelease: false, assets: [dmg, checksum]).isInstallable, "Reject mismatched asset version")
let foreign = GitHubRelease.Asset(name: "BarNest.dmg", browser_download_url: "https://example.com/BarNest.dmg")
require(!GitHubRelease(tag_name: tag, draft: false, prerelease: false, assets: [foreign, checksum]).isInstallable, "Reject foreign asset URL")
print("All update tests passed.")
