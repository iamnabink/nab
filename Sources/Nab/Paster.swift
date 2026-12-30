import AppKit
import Carbon.HIToolbox

/// Presses Command + V in the app underneath. macOS allows this only with Accessibility permission.
@MainActor
enum Paster {
    private static var asked = false

    static var allowed: Bool { AXIsProcessTrusted() }

    static func askPermission() {
        asked = true
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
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
