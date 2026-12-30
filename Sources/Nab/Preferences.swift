import Foundation
import NabCore

/// The app a folder opens in when you press Return. Command + Return uses the other one.
enum FolderApp: String, CaseIterable {
    case terminal = "Terminal", finder = "Finder"
    var other: FolderApp { self == .terminal ? .finder : .terminal }
    var bundleID: String { self == .terminal ? "com.apple.Terminal" : "com.apple.finder" }
}

@MainActor
final class Preferences: ObservableObject {
    private let defaults: UserDefaults

    @Published var foldersKey: HotKey { didSet { save(foldersKey, "foldersKey") } }
    @Published var clipboardKey: HotKey { didSet { save(clipboardKey, "clipboardKey") } }
    @Published var folderApp: FolderApp { didSet { defaults.set(folderApp.rawValue, forKey: "folderApp") } }
    /// Off until you turn it on, so nothing is recorded by surprise.
    @Published var clipboardOn: Bool { didSet { defaults.set(clipboardOn, forKey: "clipboardOn") } }
    @Published var keepFor: Retention { didSet { defaults.set(keepFor.rawValue, forKey: "keepFor") } }
    @Published var pasteDirectly: Bool { didSet { defaults.set(pasteDirectly, forKey: "pasteDirectly") } }
    @Published var searchProtected: Bool { didSet { defaults.set(searchProtected, forKey: "searchProtected") } }
    @Published var refusedKeys: [String] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func key(_ name: String) -> HotKey? {
            defaults.data(forKey: name).flatMap { try? JSONDecoder().decode(HotKey.self, from: $0) }
        }
        foldersKey = key("foldersKey") ?? .folders
        clipboardKey = key("clipboardKey") ?? .clipboard
        folderApp = defaults.string(forKey: "folderApp").flatMap(FolderApp.init(rawValue:)) ?? .terminal
        clipboardOn = defaults.bool(forKey: "clipboardOn")
        searchProtected = defaults.bool(forKey: "searchProtected")
        keepFor = defaults.string(forKey: "keepFor").flatMap(Retention.init(rawValue:)) ?? .forever
        pasteDirectly = defaults.object(forKey: "pasteDirectly") as? Bool ?? true
    }

    private func save(_ key: HotKey, _ name: String) {
        defaults.set(try? JSONEncoder().encode(key), forKey: name)
    }
}
