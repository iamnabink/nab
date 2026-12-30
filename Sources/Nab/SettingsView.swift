import AppKit
import NabCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let historyAvailable: Bool
    var clipboardBlocked: () -> Bool
    var expiredCount: (Retention) -> Int
    /// Nil means everything.
    var clearHistory: (Retention?) -> Void
    var reindex: () -> Void
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var shorter: Retention?

    var body: some View {
        Form {
            Section("Shortcuts") {
                LabeledContent("Folders") { ShortcutRecorder(key: $preferences.foldersKey, other: preferences.clipboardKey) }
                LabeledContent("Clipboard") { ShortcutRecorder(key: $preferences.clipboardKey, other: preferences.foldersKey) }
                if !preferences.refusedKeys.isEmpty {
                    Text("\(preferences.refusedKeys.joined(separator: " and ")) is used by another app. Choose a different shortcut.")
                        .foregroundStyle(.red)
                }
            }
            Section("Folders") {
                Toggle(isOn: $preferences.searchProtected) {
                    Text("Search inside Desktop, Documents and Downloads")
                    Text("macOS asks for permission for each one.")
                }
                .onChange(of: preferences.searchProtected) { reindex() }
            }
            Section("Clipboard") {
                Toggle("Keep clipboard history", isOn: $preferences.clipboardOn)
                if preferences.clipboardOn, clipboardBlocked() {
                    Text("macOS is blocking clipboard access. Allow Nab in System Settings > Privacy & Security > Paste from Other Apps.")
                        .foregroundStyle(.red)
                }
                if !historyAvailable {
                    Text("Nab can't open its key in your keychain, so history is off. Quit and reopen Nab to try again.")
                        .foregroundStyle(.red)
                }
                Picker(selection: Binding(get: { preferences.keepFor }, set: choose)) {
                    ForEach(Retention.allCases, id: \.self) { Text($0.label).tag($0) }
                } label: {
                    Text("Keep history for")
                    Text("Up to 1,000 items. Pinned items are always kept.")
                }
                .confirmationDialog(
                    "Delete older items?", isPresented: Binding(get: { shorter != nil }, set: { if !$0 { shorter = nil } }),
                    presenting: shorter
                ) { choice in
                    Button("Delete", role: .destructive) { preferences.keepFor = choice }
                } message: { choice in
                    let count = expiredCount(choice)
                    Text("\(count) \(count == 1 ? "item is" : "items are") older than \(choice.label). This can't be undone.")
                }
                Toggle(isOn: $preferences.pasteDirectly) {
                    Text("Paste straight into the current app")
                    Text("Turn on Nab in System Settings > Privacy & Security > \(Paster.permissionName).")
                }
                .onChange(of: preferences.pasteDirectly) { _, on in
                    if on, !Paster.allowed { Paster.openSettings() }
                }
                Menu("Clear History") {
                    ForEach(Retention.allCases.filter { $0 != .forever }, id: \.self) { age in
                        Button("Older Than \(age.label.capitalized)") { clearHistory(age) }.disabled(expiredCount(age) == 0)
                    }
                    Divider()
                    Button("Everything…", role: .destructive) { clearHistory(nil) }
                }
                .fixedSize()
            }
            Section("General") {
                Toggle("Open Nab at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLogin(on) }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            Section {
            } footer: {
                VStack(spacing: 6) {
                    Text("Made with \(Image(systemName: "heart.fill")) by Nabraj Khadka").accessibilityLabel("Made with love by Nabraj Khadka")
                    HStack(spacing: 14) {
                        Link("GitHub", destination: URL(string: "https://github.com/iamnabink")!)
                        Link("nabrajkhadka.com.np", destination: URL(string: "https://www.nabrajkhadka.com.np")!)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped).frame(width: 460, height: 690)
    }

    /// A shorter time deletes items straight away, so ask first when it would.
    private func choose(_ retention: Retention) {
        if expiredCount(retention) > 0 { shorter = retention } else { preferences.keepFor = retention }
    }

    private func setLogin(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = SMAppService.mainApp.status == .requiresApproval
                ? "Allow Nab in System Settings > General > Login Items & Extensions." : nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct ShortcutRecorder: View {
    @Binding var key: HotKey
    let other: HotKey
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? key.label : "Press keys, or Esc") { monitor == nil ? start() : stop() }
            .onDisappear(perform: stop)
    }

    private func start() {
        HotKeyCenter.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if event.keyCode == 53 { stop() } else if let new = HotKey(event: event),
                    new.code != other.code || new.modifiers != other.modifiers {
                    key = new
                    stop()
                }
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        NotificationCenter.default.post(name: .reloadShortcuts, object: nil)
    }
}

extension Notification.Name { static let reloadShortcuts = Notification.Name("NabReloadShortcuts") }
