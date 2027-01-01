import AppKit
import NabCore

enum Mode: String, CaseIterable { case folders = "Folders", clipboard = "Clipboard" }

@MainActor
final class PanelModel: ObservableObject {
    @Published var mode: Mode = .folders { didSet { if mode != oldValue { query = ""; refresh() } } }
    @Published var query = "" { didSet { if query != oldValue { refresh() } } }
    @Published private(set) var folders: [Folder] = []
    @Published private(set) var clips: [Clip] = []
    @Published var selection = 0
    @Published private(set) var indexing = false
    /// Changes each time the panel opens, so the search field takes the cursor.
    @Published var opened = 0

    let preferences: Preferences
    let usage: UsageStore
    let clipStore: ClipStore
    private let index: FolderIndex
    private var all: [Folder] = []
    private var refreshed = Date.distantPast
    private var search: Task<Void, Never>?

    init(preferences: Preferences, usage: UsageStore, clipStore: ClipStore, index: FolderIndex) {
        self.preferences = preferences
        self.usage = usage
        self.clipStore = clipStore
        self.index = index
    }

    var count: Int { mode == .folders ? folders.count : clips.count }
    var folder: Folder? { folders.indices.contains(selection) ? folders[selection] : nil }
    var clip: Clip? { clips.indices.contains(selection) ? clips[selection] : nil }
    var needsClipboardConsent: Bool { mode == .clipboard && !preferences.clipboardOn && clipStore.clips.isEmpty && clipStore.available }

    func open(_ mode: Mode) {
        self.mode = mode
        query = ""
        opened += 1
        clipStore.expire(preferences.keepFor)
        refresh()
        reindexIfStale()
    }

    func move(_ step: Int) {
        guard count > 0 else { return }
        selection = min(max(selection + step, 0), count - 1)
    }

    func expireOldClips() {
        if clipStore.expire(preferences.keepFor) > 0, mode == .clipboard { refresh(keepingSelection: true) }
    }

    func togglePin(_ clip: Clip) {
        clipStore.togglePin(clip.id)
        refresh(keepingSelection: true)
        selection = clips.firstIndex { $0.id == clip.id } ?? selection
    }

    /// Only folders you've opened can be removed. Search results come from the disk.
    var canRemoveFolders: Bool { mode == .folders && query.trimmingCharacters(in: .whitespaces).isEmpty }

    func remove(_ folder: Folder) {
        let selected = self.folder
        usage.remove(folder.path)
        refresh(keepingSelection: true)
        selection = folders.firstIndex { $0.path == selected?.path } ?? selection
    }

    func remove(_ clip: Clip) {
        let selected = self.clip
        clipStore.delete(clip.id)
        refresh(keepingSelection: true)
        selection = clips.firstIndex { $0.id == selected?.id } ?? selection
    }

    func refresh(keepingSelection: Bool = false) {
        if !keepingSelection { selection = 0 }
        search?.cancel()
        guard mode == .folders else {
            clips = clipStore.search(query)
            // Pins sit on top, but start on the latest copy.
            if !keepingSelection, query.isEmpty { selection = clips.firstIndex { !$0.pinned } ?? 0 }
            selection = min(selection, max(clips.count - 1, 0))
            return
        }
        let query = query.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            folders = usage.recent()
                .filter { FileManager.default.fileExists(atPath: $0) }
                .map(Folder.init(path:))
            selection = min(selection, max(folders.count - 1, 0))
            return
        }
        let all = all, scores = usage.scores()
        search = Task { [weak self] in
            let found = await Self.find(query, in: all, usage: scores)
            guard !Task.isCancelled, let self else { return }
            self.folders = found
            self.selection = min(self.selection, max(found.count - 1, 0))
        }
    }

    private nonisolated static func find(_ query: String, in all: [Folder], usage: [String: Double]) async -> [Folder] {
        FolderSearch.isPath(query)
            ? FolderSearch.complete(path: query)
            : FolderSearch.rank(all, query: query, usage: usage)
    }

    func loadIndex() {
        let index = index
        indexing = true
        Task {
            let cached = await Task.detached { index.load() }.value
            all = cached
            indexing = false
            refresh(keepingSelection: true)
            reindexIfStale()
        }
    }

    func reindexIfStale(force: Bool = false) {
        guard !indexing, force || Date().timeIntervalSince(refreshed) > 120 else { return }
        indexing = true
        let index = index, protected = preferences.searchProtected
        Task {
            let fresh = await Task.detached(priority: .utility) { index.rebuild(includingProtected: protected) }.value
            if let fresh {
                all = fresh
            }
            refreshed = Date()
            indexing = false
            if protected != preferences.searchProtected { reindexIfStale(force: true) }
            if mode == .folders, !query.isEmpty { refresh(keepingSelection: true) }
        }
    }

    /// Fills the panel with made-up content for screenshots.
    func showSample(folders: [Folder]) {
        all = folders
        refresh()
    }
}
