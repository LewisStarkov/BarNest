import AppKit
import SwiftUI

@MainActor final class AppUpdater: ObservableObject {
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    @Published private(set) var availableVersion: ReleaseVersion?
    @Published private(set) var isChecking = false
    @Published private(set) var isInstalling = false
    @Published private(set) var status = "Check for new versions of BarNest."
    @Published var automaticallyChecks: Bool {
        didSet {
            defaults.set(automaticallyChecks, forKey: "AutomaticallyCheckForUpdates")
            if automaticallyChecks { checkIfDue() }
        }
    }

    var onAutomaticUpdate: ((ReleaseVersion) -> Void)?
    private let defaults = UserDefaults.standard
    private let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BarNest", isDirectory: true)
    private var timer: Timer?
    private var installer: Process?
    private var resultURL: URL { directory.appendingPathComponent("update-result.txt") }
    private var logURL: URL { directory.appendingPathComponent("update.log") }

    init() {
        automaticallyChecks = defaults.object(forKey: "AutomaticallyCheckForUpdates") as? Bool ?? true
        if let result = try? String(contentsOf: resultURL, encoding: .utf8) {
            status = result.trimmingCharacters(in: .whitespacesAndNewlines)
            try? FileManager.default.removeItem(at: resultURL)
        }
    }

    func start() {
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
    }

    func checkNow() { check(automatic: false) }

    private func checkIfDue() {
        guard automaticallyChecks else { return }
        let last = defaults.object(forKey: "LastUpdateCheck") as? Date ?? .distantPast
        if Date().timeIntervalSince(last) >= 86400 { check(automatic: true) }
    }

    private func check(automatic: Bool) {
        guard !isChecking, !isInstalling else { return }
        isChecking = true
        availableVersion = nil
        status = "Checking for updates…"
        Task {
            defer { isChecking = false }
            do {
                var request = URLRequest(url: GitHubRelease.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("BarNest/\(currentVersion)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let current = ReleaseVersion(currentVersion) else {
                    throw URLError(.badServerResponse)
                }
                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                guard !release.draft, !release.prerelease, let latest = release.version else {
                    throw URLError(.badServerResponse)
                }
                if latest > current {
                    guard release.isInstallable else { throw URLError(.resourceUnavailable) }
                    availableVersion = latest
                    status = "BarNest \(latest) is available."
                } else {
                    status = "BarNest is up to date."
                }
                defaults.set(Date(), forKey: "LastUpdateCheck")
                if automatic, automaticallyChecks, let availableVersion,
                   defaults.string(forKey: "LastNotifiedUpdate") != availableVersion.description {
                    defaults.set(availableVersion.description, forKey: "LastNotifiedUpdate")
                    // Present the alert after the check has finished so its install button is enabled.
                    isChecking = false
                    onAutomaticUpdate?(availableVersion)
                }
            } catch {
                status = "Could not check for updates. Try again later."
            }
        }
    }

    func install() {
        guard let version = availableVersion, !isChecking, !isInstalling else { return }
        guard Bundle.main.bundleURL.standardizedFileURL.path == "/Applications/BarNest.app",
              FileManager.default.isWritableFile(atPath: "/Applications") else {
            status = "Install BarNest in a writable Applications folder using the installer on GitHub."
            return
        }
        guard let script = Bundle.main.url(forResource: "install", withExtension: "sh") else {
            status = "The update installer is missing."
            return
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: resultURL)
            try Data().write(to: logURL)
            let log = try FileHandle(forWritingTo: logURL)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path, "--update", version.description]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = log
            process.standardError = log
            process.terminationHandler = { [weak self] process in
                try? log.close()
                Task { @MainActor in
                    guard let self else { return }
                    self.installer = nil
                    self.isInstalling = false
                    if process.terminationStatus != 0 {
                        self.status = (try? String(contentsOf: self.resultURL, encoding: .utf8))?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Could not install the update. Try again."
                        try? FileManager.default.removeItem(at: self.resultURL)
                    } else {
                        self.availableVersion = nil
                        self.status = "Update installed. Reopen BarNest to finish."
                    }
                }
            }
            try process.run()
            installer = process
            isInstalling = true
            status = "Downloading update… BarNest will reopen when ready."
        } catch {
            status = "Could not start the update. Try again."
        }
    }
}
