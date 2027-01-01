import AppKit
import Carbon.HIToolbox
import NabCore
import SwiftUI

/// A borderless panel that takes typing without making Nab the active app.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 760, height: 480)
    private let model: PanelModel
    private let watcher: ClipboardWatcher
    private let panel: FloatingPanel
    private var monitor: Any?

    init(model: PanelModel, watcher: ClipboardWatcher) {
        self.model = model
        self.watcher = watcher
        panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.contentView = Glass.surface(PanelView(
            model: model, preferences: model.preferences,
            choose: { [weak self] in self?.choose() },
            enableClipboard: { model.preferences.clipboardOn = true; model.refresh() },
            allowPasting: { [weak self] in self?.close(); Paster.openSettings() }))
    }

    func toggle(_ mode: Mode) {
        if panel.isVisible, model.mode == mode { return close() }
        model.open(mode)
        guard !panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(
                x: area.midX - Self.size.width / 2,
                y: area.maxY - area.height * 0.2 - Self.size.height))
        }
        panel.makeKeyAndOrderFront(nil)
        if panel.firstResponder is PreviewTextView { focusSearch() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// Returns true when the key was used by the panel.
    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === panel else { return false }
        // Leave keys alone while an input method (Nepali, Japanese…) is composing text.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let command = event.modifierFlags.contains(.command)
        let preview = panel.firstResponder as? PreviewTextView
        // Shift and the arrows change what's selected in the preview.
        let selecting = preview != nil && event.modifierFlags.contains(.shift)
        switch Int(event.keyCode) {
        case kVK_DownArrow where !selecting: model.move(1)
        case kVK_UpArrow where !selecting: model.move(-1)
        case kVK_Escape: close()
        case kVK_Tab: model.mode = model.mode == .folders ? .clipboard : .folders
        case kVK_Return, kVK_ANSI_KeypadEnter:
            choose(alternate: command, plain: event.modifierFlags.contains(.shift))
        case kVK_ANSI_P where command && model.mode == .clipboard:
            if let clip = model.clip { model.togglePin(clip) }
        case kVK_Delete where command && (model.mode == .clipboard || model.canRemoveFolders): removeSelection()
        case kVK_ANSI_X where command && (model.mode == .clipboard || model.canRemoveFolders):
            // Text selected in the search field is cut the usual way.
            if preview == nil, let editor = panel.firstResponder as? NSTextView, editor.selectedRange().length > 0 { return false }
            removeSelection()
        case kVK_ANSI_C where command && model.mode == .clipboard: return copySelection()
        default:
            if preview != nil, isTyping(event) { focusSearch() }
            return false
        }
        return true
    }

    private func removeSelection() {
        if model.mode == .folders {
            if let folder = model.folder { model.remove(folder) }
        } else if let clip = model.clip {
            model.remove(clip)
        }
    }

    /// Copies what's selected in the preview, or the whole item, without pasting it.
    private func copySelection() -> Bool {
        if let editor = panel.firstResponder as? NSTextView, editor.selectedRange().length > 0 {
            // Text selected in the search field is copied the usual way.
            guard editor is PreviewTextView else { return false }
            watcher.copy(text: (editor.string as NSString).substring(with: editor.selectedRange()))
        } else {
            guard let clip = model.clip else { return false }
            guard watcher.copy(clip) else { NSSound.beep(); return true }
        }
        close()
        return true
    }

    /// True for keys that type or delete text, not shortcuts or arrows.
    private func isTyping(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]), let key = event.characters?.unicodeScalars.first else { return false }
        return key.value >= 0x20 && !(0xF700...0xF8FF).contains(key.value)
    }

    /// Moves the cursor to the end of the search field, so typing always searches.
    private func focusSearch() {
        func field(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(field).first
        }
        guard let content = panel.contentView, let search = field(in: content), panel.makeFirstResponder(search) else { return }
        search.currentEditor()?.selectedRange = NSRange(location: search.stringValue.utf16.count, length: 0)
    }

    private func choose(alternate: Bool = false, plain: Bool = false) {
        if model.needsClipboardConsent {
            model.preferences.clipboardOn = true
            model.refresh()
        } else if model.mode == .folders, let folder = model.folder {
            close()
            model.usage.record(folder.path)
            let url = URL(fileURLWithPath: folder.path, isDirectory: true)
            let app = model.preferences.folderApp
            open(url, in: alternate ? app.other : app)
        } else if model.mode == .clipboard, let clip = model.clip {
            // Fails when a copied file has been deleted; the preview says so.
            guard watcher.copy(clip, plain: plain) else { return NSSound.beep() }
            close()
            if model.preferences.pasteDirectly { Paster.paste() }
        }
    }

    private func open(_ url: URL, in app: FolderApp) {
        // Finder would launch an app given its path, so show it instead.
        if app == .finder, NSWorkspace.shared.isFilePackage(atPath: url.path) {
            return NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        guard let location = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return }
        NSWorkspace.shared.open([url], withApplicationAt: location, configuration: NSWorkspace.OpenConfiguration())
    }
}
