import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSToolbarDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var window: NSWindow?
    private var model: AppModel!
    private var updater: AppUpdater!
    private var selectedPane: SettingsView.Pane = .menuBar

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model = AppModel()
        updater = AppUpdater()
        updater.onAutomaticUpdate = { [weak self] version in self?.offerUpdate(version) }
        installMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "BarNest.Main"
        if let button = statusItem.button {
            button.image = statusImage()
            button.image?.isTemplate = true
            button.toolTip = "BarNest"
            button.target = self
            button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("BarNest")
        }
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = ShelfView.size(for: model.hasAccess ? model.hiddenApps.count : 0, recoveryPending: model.recoveryPending)
        popover.contentViewController = NSHostingController(rootView: ShelfView(model: model, openSettings: { [weak self] in
            self?.showSettings()
        }, close: { [weak self] in
            self?.popover.performClose(nil)
        }))
        model.onStateChanged = { [weak self] in self?.updateStatus() }
        updateStatus()
        if CommandLine.arguments.contains("--show-updates") {
            selectedPane = .updates
            showSettings()
        } else if !UserDefaults.standard.bool(forKey: "DidLaunch") || CommandLine.arguments.contains("--show-settings") || model.recoveryPending {
            UserDefaults.standard.set(true, forKey: "DidLaunch")
            showSettings()
        }
        updater.start()
    }

    private func installMainMenu() {
        let main = NSMenu()
        let app = NSMenu(title: "BarNest")
        let appItem = NSMenuItem()
        appItem.submenu = app
        main.addItem(appItem)
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        app.addItem(settings)
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        app.addItem(updates)
        app.addItem(.separator())
        app.addItem(withTitle: "Hide BarNest", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit BarNest", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windowMenu = NSMenu(title: "Window")
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    private func statusImage() -> NSImage? {
        let symbol = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "BarNest")
        return symbol?.withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
    }

    private func updateStatus() {
        statusItem?.button?.toolTip = "BarNest — \(model.hidden.count) hidden"
        statusItem?.button?.setAccessibilityLabel("BarNest, \(model.hidden.count) hidden items")
        popover.contentSize = ShelfView.size(for: model.hasAccess ? model.hiddenApps.count : 0, recoveryPending: model.recoveryPending)
    }

    @objc private func statusClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.performClose(nil)
            showContextMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else if let button = statusItem.button {
            model.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: model.toggleTitle, action: #selector(toggleIcons), keyEquivalent: "")
        toggle.target = self
        toggle.isEnabled = model.canCollapse
        menu.addItem(toggle)
        let restore = NSMenuItem(title: "Restore All Icons", action: #selector(restoreIcons), keyEquivalent: "")
        restore.target = self
        menu.addItem(restore)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        menu.addItem(updates)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit BarNest", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        menu.autoenablesItems = false
        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -3), in: button)
        }
    }

    @objc private func toggleIcons() { model.toggle() }
    @objc private func restoreIcons() { model.restoreAll() }

    @objc private func checkForUpdates() {
        setPane(.updates)
        showSettings()
        updater.checkNow()
    }

    private func offerUpdate(_ version: ReleaseVersion) {
        popover.performClose(nil)
        setPane(.updates)
        showSettings()
        let alert = NSAlert()
        alert.messageText = "BarNest \(version) Is Available"
        alert.informativeText = "Install the new version now?"
        alert.addButton(withTitle: "Install Update")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { updater.install() }
    }

    @objc func showSettings() {
        popover.performClose(nil)
        model.refresh()
        if window == nil {
            let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 410),
                                     styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            newWindow.title = "BarNest Settings"
            newWindow.contentViewController = NSHostingController(rootView: SettingsView(model: model, updater: updater, pane: selectedPane))
            newWindow.isReleasedWhenClosed = false
            newWindow.minSize = NSSize(width: 460, height: 440)
            newWindow.center()
            newWindow.delegate = self
            let toolbar = NSToolbar(identifier: "BarNest.Settings")
            toolbar.delegate = self
            toolbar.displayMode = .iconAndLabel
            toolbar.allowsUserCustomization = false
            newWindow.toolbarStyle = .preference
            newWindow.toolbar = toolbar
            toolbar.selectedItemIdentifier = selectedPane.identifier
            newWindow.setContentSize(NSSize(width: 480, height: 420))
            window = newWindow
        }
        // A regular activation policy allows the settings and file picker to receive keyboard input.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsView.Pane.allCases.map(\.identifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let pane = SettingsView.Pane(rawValue: identifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = pane.title
        item.paletteLabel = pane.title
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(selectPane(_:))
        return item
    }

    @objc private func selectPane(_ sender: NSToolbarItem) {
        guard let pane = SettingsView.Pane(rawValue: sender.itemIdentifier.rawValue) else { return }
        setPane(pane)
    }

    private func setPane(_ pane: SettingsView.Pane) {
        guard pane != selectedPane else { return }
        selectedPane = pane
        guard let window else { return }
        let size = window.contentRect(forFrameRect: window.frame).size
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model, updater: updater, pane: pane))
        window.setContentSize(size)
        window.toolbar?.selectedItemIdentifier = pane.identifier
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func windowDidBecomeKey(_ notification: Notification) { model?.refresh() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !model.prepareToQuit() else { return .terminateNow }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Could Not Restore All Icons"
        alert.informativeText = "BarNest saved the original settings and will try to restore them the next time it opens."
        alert.addButton(withTitle: "Back to Settings")
        alert.addButton(withTitle: "Quit Anyway")
        if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        showSettings()
        return .terminateCancel
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
