import AppKit
import SwiftUI
import ServiceManagement
import ApplicationServices

struct MenuApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    let running: Bool
    let allowed: Bool
    let available: Bool
}

@MainActor final class AppModel: ObservableObject {
    @Published private(set) var apps: [MenuApp] = []
    @Published private(set) var selected: Set<String>
    @Published private(set) var hidden: Set<String> = []
    @Published private(set) var temporary: Set<String> = []
    @Published private(set) var collapsed = false
    @Published private(set) var hasAccess = false
    @Published private(set) var recoveryPending = false
    @Published private(set) var accessibility = AXIsProcessTrusted()
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var notice: String?
    @Published var delay: Int {
        didSet {
            UserDefaults.standard.set(delay, forKey: "RehideDelay")
            scheduleRehide()
        }
    }

    private let system = SystemVisibility()
    private let recovery: RecoveryFile
    private let controller: VisibilityController
    private var rehideTimer: Timer?
    private var activityMonitor: Any?
    private var deadline: Date?
    private var startupRecovery = false
    private var intent = UUID()
    private var runningObservers: [NSObjectProtocol] = []
    var onStateChanged: (() -> Void)?

    init() {
        let defaults = UserDefaults.standard
        selected = Set(defaults.stringArray(forKey: "HiddenApplications") ?? [])
        delay = defaults.object(forKey: "RehideDelay") as? Int ?? 30
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BarNest", isDirectory: true)
        recovery = RecoveryFile(url: directory.appendingPathComponent("visibility-recovery.json"))
        controller = VisibilityController(storage: system, recovery: recovery,
                                          ownID: Bundle.main.bundleIdentifier ?? "local.barnest.app")
        do { startupRecovery = try !recovery.load().isEmpty }
        catch { startupRecovery = true; notice = error.localizedDescription }
        recoveryPending = startupRecovery
        let recovering = startupRecovery
        if startupRecovery { restorePreviousSession() }
        refresh()
        if !recovering && hasAccess && !selected.isEmpty { collapse() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            runningObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }

    var hiddenApps: [MenuApp] { apps.filter { selected.contains($0.id) } }
    var canCollapse: Bool { hasAccess && !selected.isEmpty && !startupRecovery }
    var isRevealed: Bool { !collapsed || !temporary.isEmpty }
    var toggleTitle: String { collapsed && temporary.isEmpty ? "Show All" : "Hide Selected" }

    func refresh() {
        accessibility = AXIsProcessTrusted()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        do {
            let snapshot = try controller.snapshot()
            hasAccess = true
            hidden = snapshot.owned.intersection(Set(snapshot.entries.filter { !$0.allowed }.map(\.id)))
            recoveryPending = startupRecovery || !snapshot.owned.subtracting(hidden).isEmpty
            let running = NSWorkspace.shared.runningApplications
            apps = snapshot.entries.filter { controller.canManage($0.id) }.compactMap { entry in
                let app = running.first { $0.bundleIdentifier == entry.id }
                let url = app?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.id)
                guard app != nil || url != nil || selected.contains(entry.id) || snapshot.owned.contains(entry.id) else { return nil }
                let name = app?.localizedName ?? url.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String }
                    ?? url?.deletingPathExtension().lastPathComponent ?? entry.id
                let icon = app?.icon ?? url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                    ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage(size: NSSize(width: 32, height: 32))
                return MenuApp(id: entry.id, name: name, icon: icon, running: app != nil,
                               allowed: entry.allowed, available: entry.allowed || snapshot.owned.contains(entry.id))
            }.sorted {
                if $0.running != $1.running { return $0.running }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            // Keep missing choices removable after an application has been uninstalled.
            let known = Set(apps.map(\.id))
            for id in selected.subtracting(known) where controller.canManage(id) {
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil) ?? NSImage()
                apps.append(MenuApp(id: id, name: url?.deletingPathExtension().lastPathComponent ?? id, icon: icon,
                                    running: false, allowed: false, available: false))
            }
        } catch {
            hasAccess = false
            notice = error.localizedDescription
        }
        onStateChanged?()
    }

    func grantAccess() {
        guard system.requestAccess() else { return }
        notice = nil
        if startupRecovery { restorePreviousSession() }
        refresh()
    }

    func copyAccessPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(system.fileURL.path, forType: .string)
        notice = "Path copied. Press Shift-Command-G in the file picker and paste it."
    }

    func requestAccessibility() {
        MenuBarAccessibility.request()
        accessibility = AXIsProcessTrusted()
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.MenuBar-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    private func restorePreviousSession() {
        do {
            try controller.restore()
            startupRecovery = false
            recoveryPending = false
            notice = "Menu bar items restored after the last session."
        } catch {
            startupRecovery = true
            recoveryPending = true
            notice = "Menu bar items need to be restored. \(error.localizedDescription)"
        }
    }

    func restoreAll() {
        cancelTimer()
        intent = UUID()
        do {
            try controller.restore()
            startupRecovery = false
            recoveryPending = false
            collapsed = false
            temporary = []
            notice = nil
        } catch { notice = "Could not restore all icons. \(error.localizedDescription)"; recoveryPending = true }
        refresh()
    }

    func setSelected(_ id: String, selected shouldHide: Bool) {
        if shouldHide {
            guard apps.first(where: { $0.id == id })?.available == true else { return }
            selected.insert(id)
        } else { selected.remove(id) }
        UserDefaults.standard.set(selected.sorted(), forKey: "HiddenApplications")
        collapse()
    }

    func collapse() {
        cancelTimer()
        intent = UUID()
        if selected.isEmpty { restoreAll(); return }
        guard hasAccess, !startupRecovery else { return }
        apply(holding: selected, temporary: [], collapsed: true)
    }

    func revealAll() {
        intent = UUID()
        guard hasAccess else { return }
        if startupRecovery { restoreAll(); return }
        apply(holding: [], temporary: [], collapsed: false)
        scheduleRehide()
    }

    func toggle() {
        if collapsed && temporary.isEmpty { revealAll() } else { collapse() }
    }

    func revealOne(_ app: MenuApp) {
        guard hasAccess, !startupRecovery, app.available else { return }
        let token = UUID()
        intent = token
        if collapsed { apply(holding: selected.subtracting([app.id]), temporary: [app.id], collapsed: true) }
        else { scheduleRehide() }
        guard !hidden.contains(app.id) else { return }
        guard let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == app.id }) else {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
            scheduleRehide()
            return
        }
        if accessibility {
            let pid = running.processIdentifier
            let agentPID = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.MenuBarAgent" || $0.localizedName == "MenuBarAgent" })?.processIdentifier
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1300))
                guard let self, self.intent == token else { return }
                let opened = await Task.detached(priority: .userInitiated) {
                    MenuBarAccessibility.openItem(pid: pid, menuAgentPID: agentPID)
                }.value
                // The icon is still restored in the system bar if AXPress is unavailable.
                guard self.intent == token else { return }
                if !opened { self.notice = "\(app.name) is visible in the menu bar." }
                self.scheduleRehide()
            }
        } else { notice = "\(app.name) is visible in the menu bar. Enable Accessibility to open its menu directly." }
        scheduleRehide()
    }

    private func apply(holding desired: Set<String>, temporary: Set<String>, collapsed: Bool) {
        do {
            let actual = try controller.apply(hiding: desired)
            self.temporary = temporary
            self.collapsed = collapsed
            hidden = actual
            recoveryPending = false
            let unavailable = desired.subtracting(actual).filter { id in apps.first(where: { $0.id == id })?.allowed != false }
            notice = unavailable.isEmpty ? nil : "Could not hide \(unavailable.count) app(s). Check their menu bar settings."
        } catch {
            recoveryPending = true
            notice = error.localizedDescription
        }
        refresh()
        scheduleRehide()
    }

    private func cancelTimer() {
        rehideTimer?.invalidate()
        rehideTimer = nil
        deadline = nil
        if let activityMonitor { NSEvent.removeMonitor(activityMonitor); self.activityMonitor = nil }
    }

    private func scheduleRehide() {
        cancelTimer()
        guard delay > 0, !selected.isEmpty, isRevealed, hasAccess, !startupRecovery else { return }
        deadline = Date().addingTimeInterval(TimeInterval(delay))
        activityMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] _ in
            Task { @MainActor in
                if let self, self.deadline != nil { self.deadline = Date().addingTimeInterval(TimeInterval(self.delay)) }
            }
        }
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.timerTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        rehideTimer = timer
    }

    private func timerTick() {
        guard let deadline, Date() >= deadline else { return }
        let point = NSEvent.mouseLocation
        // Do not collapse the bar while the pointer is on a menu bar or mouse button is held.
        let nearMenuBar = NSScreen.screens.contains { screen in
            screen.frame.contains(point) && point.y >= screen.frame.maxY - 40
        }
        if nearMenuBar || NSEvent.pressedMouseButtons != 0 || NSApp.keyWindow?.isVisible == true {
            self.deadline = Date().addingTimeInterval(3)
            return
        }
        collapse()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if enabled && !launchAtLogin { notice = "Approve BarNest under System Settings > General > Login Items." }
        } catch { notice = "Could not change login items. \(error.localizedDescription)" }
    }

    func prepareToQuit() -> Bool {
        cancelTimer()
        intent = UUID()
        do { try controller.restore(); return true }
        catch { notice = error.localizedDescription; return false }
    }
}
