import AppKit
import CoreFoundation

/// Uses the same preference domain as System Settings → Menu Bar.
/// Access is obtained from the user via a single-file open panel.
final class SystemVisibility: VisibilityStorage {
    static let key = "trackedApplications" as CFString
    static let bookmarkKey = "MenuBarFileBookmark"
    let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")

    private var scopedURL: URL?
    private var startedScope = false
    private let defaults = UserDefaults.standard

    init() { resolveBookmark() }
    deinit { if startedScope { scopedURL?.stopAccessingSecurityScopedResource() } }

    private var domain: CFString { fileURL.deletingPathExtension().path as CFString }

    private func resolveBookmark() {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return }
        var stale = false
        let resolved = (try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                relativeTo: nil, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale))
        guard let resolved, resolved.standardizedFileURL.path == fileURL.standardizedFileURL.path else { return }
        activate(resolved)
    }

    private func activate(_ url: URL) {
        if startedScope { scopedURL?.stopAccessingSecurityScopedResource() }
        scopedURL = url
        startedScope = url.startAccessingSecurityScopedResource()
    }

    @MainActor func requestAccess() -> Bool {
        let panel = NSOpenPanel()
        panel.title = "Menu Bar Access"
        panel.message = "Select group.com.apple.controlcenter.plist to let BarNest manage your chosen menu bar items."
        panel.prompt = "Allow"
        panel.directoryURL = fileURL.deletingLastPathComponent()
        panel.nameFieldStringValue = fileURL.lastPathComponent
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        let oldPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        defer { NSApp.setActivationPolicy(oldPolicy) }
        guard panel.runModal() == .OK, let picked = panel.url,
              picked.standardizedFileURL.path == fileURL.standardizedFileURL.path else { return false }
        activate(picked)
        if let bookmark = (try? picked.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? picked.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)) {
            defaults.set(bookmark, forKey: Self.bookmarkKey)
        }
        return true
    }

    func read() throws -> VisibilityDocument {
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              let data = CFPreferencesCopyValue(Self.key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data else {
            throw VisibilityError.permission
        }
        return try VisibilityDocument(data: data)
    }

    func write(_ document: VisibilityDocument) throws {
        let data = try document.encoded()
        CFPreferencesSetValue(Self.key, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { throw VisibilityError.write }
    }
}
