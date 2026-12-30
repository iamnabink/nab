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
            enableClipboard: { model.preferences.clipboardOn = true; model.refresh() }))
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
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.move(1)
        case kVK_UpArrow: model.move(-1)
        case kVK_Escape: close()
        case kVK_Tab: model.mode = model.mode == .folders ? .clipboard : .folders
        case kVK_Return, kVK_ANSI_KeypadEnter:
            choose(alternate: command, plain: event.modifierFlags.contains(.shift))
        case kVK_ANSI_P where command && model.mode == .clipboard: model.togglePin()
        case kVK_Delete where command && model.mode == .clipboard:
            guard let clip = model.clip else { return true }
            model.clipStore.delete(clip.id)
            model.refresh(keepingSelection: true)
        default: return false
        }
        return true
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
            if model.preferences.pasteDirectly { paste() }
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

    private func paste() {
        guard AXIsProcessTrusted() else { return }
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
