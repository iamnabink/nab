import AppKit
import Carbon.HIToolbox

struct HotKey: Codable, Equatable {
    var code: UInt32
    var modifiers: UInt32
    var key: String

    static let folders = HotKey(code: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let clipboard = HotKey(code: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), key: "V")

    init(code: UInt32, modifiers: UInt32, key: String) {
        self.code = code
        self.modifiers = modifiers
        self.key = key
    }

    /// Nil unless Control, Option or Command is held, so plain typing can't become a shortcut.
    init?(event: NSEvent) {
        var carbon = 0
        if event.modifierFlags.contains(.control) { carbon |= controlKey }
        if event.modifierFlags.contains(.option) { carbon |= optionKey }
        if event.modifierFlags.contains(.command) { carbon |= cmdKey }
        guard carbon != 0 else { return nil }
        if event.modifierFlags.contains(.shift) { carbon |= shiftKey }
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        ]
        let name = special[Int(event.keyCode)] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        guard !name.isEmpty else { return nil }
        self.init(code: UInt32(event.keyCode), modifiers: UInt32(carbon), key: name)
    }

    var label: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + key
    }
}

/// System-wide shortcuts. Uses the Carbon call because it needs no Accessibility permission.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    private var references: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var installed = false

    /// Replaces every shortcut. Returns the labels macOS refused.
    @discardableResult
    func register(_ keys: [(HotKey, () -> Void)]) -> [String] {
        install()
        unregisterAll()
        var refused: [String] = []
        for (index, (key, action)) in keys.enumerated() {
            let id = UInt32(index + 1)
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                key.code, key.modifiers, EventHotKeyID(signature: 0x4E41_4221, id: id),
                GetApplicationEventTarget(), 0, &reference)
            if status == noErr, let reference {
                references.append(reference)
                actions[id] = action
            } else {
                refused.append(key.label)
            }
        }
        return refused
    }

    func unregisterAll() {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
        actions = [:]
    }

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let pressed = id.id
            MainActor.assumeIsolated { HotKeyCenter.shared.actions[pressed]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
