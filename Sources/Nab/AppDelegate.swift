import AppKit
import Combine
import NabCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferences = Preferences()
    private var model: PanelModel!
    private var watcher: ClipboardWatcher!
    private var panel: PanelController!
    private var status: NSStatusItem!
    private var settings: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let support = URL.applicationSupportDirectory.appendingPathComponent("Nab")
        let clips = ClipStore(folder: support.appendingPathComponent("Clipboard"), key: KeyStore.load())
        watcher = ClipboardWatcher(store: clips)
        model = PanelModel(
            preferences: preferences, usage: UsageStore(file: support.appendingPathComponent("usage.json")),
            clipStore: clips, index: FolderIndex(cache: support.appendingPathComponent("folders")))
        panel = PanelController(model: model, watcher: watcher)
        watcher.onChange = { [weak model] in if model?.mode == .clipboard { model?.refresh(keepingSelection: true) } }

        NSApp.mainMenu = editMenu()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "hand.pinch", accessibilityDescription: "Nab")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        preferences.$clipboardOn.removeDuplicates()
            .sink { [weak self] on in self?.watcher.setRunning(on) }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .reloadShortcuts)
            .sink { [weak self] _ in self?.registerShortcuts() }.store(in: &subscriptions)
        // Runs even while history is paused, so old items still go on time.
        preferences.$keepFor.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.model.expireOldClips() }.store(in: &subscriptions)
        Timer.publish(every: 3600, tolerance: 300, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.model.expireOldClips() }.store(in: &subscriptions)
        registerShortcuts()
        model.loadIndex()
        LoginItem().setUpOnce()
    }

    /// Opening Nab again from Spotlight or Finder shows the folder panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.toggle(.folders)
        return false
    }

    private func registerShortcuts() {
        preferences.refusedKeys = HotKeyCenter.shared.register([
            (preferences.foldersKey, { [weak self] in self?.panel.toggle(.folders) }),
            (preferences.clipboardKey, { [weak self] in self?.panel.toggle(.clipboard) }),
        ])
        if !preferences.refusedKeys.isEmpty { NSLog("Nab: shortcuts refused: %@", preferences.refusedKeys.joined(separator: ", ")) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        item("Folders  \(preferences.foldersKey.label)", #selector(showFolders))
        item("Clipboard  \(preferences.clipboardKey.label)", #selector(showClipboard))
        menu.addItem(.separator())
        item(preferences.clipboardOn ? "Pause Clipboard History" : "Turn On Clipboard History", #selector(toggleClipboard))
        if !model.clipStore.clips.isEmpty {
            menu.addItem(withTitle: "Clear Clipboard History", action: nil, keyEquivalent: "").submenu = clearMenu()
        }
        item("Settings…", #selector(showSettings))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Nab", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func showFolders() { panel.toggle(.folders) }
    @objc private func showClipboard() { panel.toggle(.clipboard) }
    @objc private func toggleClipboard() { preferences.clipboardOn.toggle() }

    /// Offers to clear only older items, or everything.
    private func clearMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for age in Retention.allCases where age != .forever {
            let count = model.clipStore.expiredCount(age)
            let item = menu.addItem(withTitle: "Older Than \(age.label.capitalized) (\(count))", action: #selector(clearFromMenu), keyEquivalent: "")
            item.target = self
            item.representedObject = age
            item.isEnabled = count > 0
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Everything…", action: #selector(clearFromMenu), keyEquivalent: "").target = self
        return menu
    }

    @objc private func clearFromMenu(_ item: NSMenuItem) { clearHistory(olderThan: item.representedObject as? Retention) }

    /// Nil clears everything, pinned items included.
    private func clearHistory(olderThan age: Retention?) {
        let alert = NSAlert()
        if let age {
            let count = model.clipStore.expiredCount(age)
            guard count > 0 else { return }
            alert.messageText = "Clear items older than \(age.label)?"
            alert.informativeText = "This deletes \(count) \(count == 1 ? "item" : "items") and can't be undone. Pinned items are kept."
        } else {
            alert.messageText = "Clear all clipboard history?"
            alert.informativeText = "This includes pinned items and can't be undone."
        }
        alert.addButton(withTitle: age == nil ? "Clear Everything" : "Clear").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let age { model.clipStore.expire(age) } else { model.clipStore.clear() }
        model.refresh()
    }

    @objc private func showSettings() {
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(
                preferences: preferences, historyAvailable: model.clipStore.available,
                clipboardBlocked: { [weak self] in self?.watcher.blocked ?? false },
                expiredCount: { [weak self] in self?.model.clipStore.expiredCount($0) ?? 0 },
                clearHistory: { [weak self] in self?.clearHistory(olderThan: $0) },
                reindex: { [weak self] in self?.model.reindexIfStale(force: true) })))
            window.title = "Nab Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    /// Never visible, but without it ⌘C, ⌘V and ⌘A do nothing in the search field.
    private func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        return main
    }
}
