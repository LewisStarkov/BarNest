import AppKit
import ApplicationServices

/// AX is optional; visibility changes use the preferences backend independently.
enum MenuBarAccessibility {
    @MainActor static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func elementAttribute(_ name: CFString, _ element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func owner(_ element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    private static func press(_ element: AXUIElement) -> Bool {
        var actions: CFArray?
        guard AXUIElementCopyActionNames(element, &actions) == .success,
              let names = actions as? [String], names.contains(kAXPressAction as String) else { return false }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    static func openItem(pid: pid_t, menuAgentPID: pid_t?) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        // macOS 26 and the app-owned accessibility proxy on macOS 27.
        if let bar = elementAttribute("AXExtrasMenuBar" as CFString, app), let item = children(bar).first,
           press(item) { return true }
        // On macOS 27 the menu bar agent exposes the visible items in its windows.
        guard let menuAgentPID else { return false }
        let agent = AXUIElementCreateApplication(menuAgentPID)
        AXUIElementSetMessagingTimeout(agent, 0.3)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(agent, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        for window in windows {
            for item in children(window) {
                if owner(item) == pid, press(item) { return true }
                if let remote = children(item).first(where: { owner($0) == pid }), press(remote) || press(item) { return true }
            }
        }
        return false
    }
}
