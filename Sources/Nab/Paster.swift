import AppKit
import Carbon.HIToolbox

/// Presses Command + V in the app underneath. macOS allows this only with permission.
@MainActor
enum Paster {
    private static var asked = false

    static var allowed: Bool { AXIsProcessTrusted() || CGPreflightPostEventAccess() }

    /// What System Settings calls the permission. macOS 27 renamed it, and 27.3 renamed it again.
    static var permissionName: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    static func askPermission() {
        asked = true
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    /// macOS shows its own message only the first time, so open the right page as well.
    static func openSettings() {
        askPermission()
        if let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(page)
        }
    }

    static func paste() {
        guard allowed else {
            // The item is copied either way, so don't interrupt more than once.
            if !asked { askPermission() }
            return
        }
        // Give the app underneath a moment to get keyboard focus back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            let source = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
