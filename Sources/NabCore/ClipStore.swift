import CryptoKit
import Foundation

public struct Clip: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: ClipKind
    /// The copied text, or a label such as "Image 800 × 600" or a file name.
    public let text: String
    public var date: Date
    public var pinned = false
    /// Paths of copied files. The files themselves stay where they are.
    public var files: [String] = []
    /// True when the original formatting was saved too.
    public var formatted = false
    /// Text found inside an image. Nil until it has been checked.
    public var recognized: String?
    var digest: String?

    /// What "plain text" means for this clip, if it differs from the clip itself.
    public var plainText: String? {
        if kind == .image { return recognized.flatMap { $0.isEmpty ? nil : $0 } }
        return formatted ? text : nil
    }
}

/// Clipboard history, encrypted on this Mac. Without a key nothing is read or saved.
public final class ClipStore {
    public static let maxTextBytes = 200_000
    public static let maxFormatBytes = 1_000_000
    public static let maxImageBytes = 10_000_000

    public private(set) var clips: [Clip] = []
    public let limit: Int
    public var available: Bool { key != nil }
    private let folder: URL
    private let key: SymmetricKey?
    private var searchKeys: [UUID: String] = [:]
    private var file: URL { folder.appendingPathComponent("clips.nab") }
    private var oldFile: URL { folder.appendingPathComponent("clips.json") }

    public init(folder: URL, key: SymmetricKey?, limit: Int = 1000) {
        self.folder = folder
        self.key = key
        self.limit = limit
        guard key != nil else { return }
        if FileManager.default.fileExists(atPath: file.path) {
            if let saved = load() { clips = saved } else { setAside() }
        } else if FileManager.default.fileExists(atPath: oldFile.path) {
            upgradeUnencrypted()
        }
    }

    // MARK: Adding

    public func add(text: String, formats: [String: Data] = [:], at date: Date = Date()) {
        guard key != nil, text.utf8.count <= Self.maxTextBytes,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let keep = !formats.isEmpty && formats.values.reduce(0) { $0 + $1.count } <= Self.maxFormatBytes
        if let index = clips.firstIndex(where: { $0.kind != .image && $0.kind != .file && $0.text == text }) {
            // The latest copy wins, so copying it again as plain text drops the old formatting.
            removeFiles(clips[index])
            clips[index].formatted = keep && write(formats, for: clips[index].id)
            return moveToTop(index, at: date)
        }
        var clip = Clip(id: UUID(), kind: .detect(text), text: text, date: date)
        if keep { clip.formatted = write(formats, for: clip.id) }
        insert(clip)
    }

    public func add(files: [String], at date: Date = Date()) {
        guard key != nil, let first = files.first else { return }
        if let index = clips.firstIndex(where: { $0.kind == .file && $0.files == files }) { return moveToTop(index, at: date) }
        let name = (first as NSString).lastPathComponent
        let label = files.count == 1 ? name : "\(name) and \(files.count - 1) more"
        insert(Clip(id: UUID(), kind: .file, text: label, date: date, files: files))
    }

    /// Returns the new clip's id, or nil if it was already there or couldn't be saved.
    @discardableResult
    public func add(png: Data, label: String, at date: Date = Date()) -> UUID? {
        guard key != nil, !png.isEmpty, png.count <= Self.maxImageBytes else { return nil }
        let digest = Self.digest(png)
        if let index = clips.firstIndex(where: { $0.digest == digest }) { moveToTop(index, at: date); return nil }
        let clip = Clip(id: UUID(), kind: .image, text: label, date: date, digest: digest)
        guard writeSealed(png, to: imageFile(clip.id)) else { return nil }
        insert(clip)
        return clip.id
    }

    // MARK: Changing

    public func promote(_ id: UUID, at date: Date = Date()) {
        if let index = index(id) { moveToTop(index, at: date) }
    }

    public func togglePin(_ id: UUID) {
        guard let index = index(id) else { return }
        clips[index].pinned.toggle()
        arrange()
        save()
    }

    public func setRecognized(_ id: UUID, _ text: String) {
        guard let index = index(id) else { return }
        clips[index].recognized = String(text.prefix(20_000))
        searchKeys[id] = nil
        save()
    }

    public func delete(_ id: UUID) {
        guard let index = index(id) else { return }
        removeFiles(clips.remove(at: index))
        save()
    }

    /// How many items `expire` would delete.
    public func expiredCount(_ retention: Retention, at now: Date = Date()) -> Int {
        guard let cutoff = retention.cutoff(from: now) else { return 0 }
        return clips.filter { !$0.pinned && $0.date < cutoff }.count
    }

    /// Deletes unpinned items older than the retention time. Returns how many went.
    @discardableResult
    public func expire(_ retention: Retention, at now: Date = Date()) -> Int {
        guard let cutoff = retention.cutoff(from: now) else { return 0 }
        let old = clips.filter { !$0.pinned && $0.date < cutoff }
        guard !old.isEmpty else { return 0 }
        old.forEach(removeFiles)
        let gone = Set(old.map(\.id))
        clips.removeAll { gone.contains($0.id) }
        save()
        return old.count
    }

    public func clear() {
        clips.forEach(removeFiles)
        clips = []
        save()
    }

    // MARK: Reading

    /// Every word must appear in the clip's text, its type, its file paths or the text inside its image.
    public func search(_ query: String) -> [Clip] {
        let words = searchable(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return clips }
        return clips.filter { clip in
            let text = searchKeys[clip.id] ?? searchable(
                ([clip.kind.rawValue, clip.text, clip.recognized ?? ""] + clip.files).joined(separator: "\n"))
            searchKeys[clip.id] = text
            return words.allSatisfy { text.contains($0) }
        }
    }

    public func imageData(_ clip: Clip) -> Data? { clip.kind == .image ? readSealed(imageFile(clip.id)) : nil }

    /// The original formats, keyed by pasteboard type.
    public func formats(_ clip: Clip) -> [String: Data] {
        guard clip.formatted, let data = readSealed(formatFile(clip.id)) else { return [:] }
        return (try? PropertyListDecoder().decode([String: Data].self, from: data)) ?? [:]
    }

    // MARK: Order and storage

    private func index(_ id: UUID) -> Int? { clips.firstIndex { $0.id == id } }

    private func insert(_ clip: Clip) {
        clips.insert(clip, at: 0)
        arrange()
        while clips.filter({ !$0.pinned }).count > limit { removeFiles(clips.removeLast()) }
        save()
    }

    private func moveToTop(_ index: Int, at date: Date) {
        var clip = clips.remove(at: index)
        clip.date = date
        clips.insert(clip, at: 0)
        arrange()
        save()
    }

    private func arrange() { clips = clips.filter(\.pinned) + clips.filter { !$0.pinned } }

    private func imageFile(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).image") }
    private func formatFile(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).formats") }

    private func removeFiles(_ clip: Clip) {
        searchKeys[clip.id] = nil
        if clip.kind == .image { try? FileManager.default.removeItem(at: imageFile(clip.id)) }
        if clip.formatted { try? FileManager.default.removeItem(at: formatFile(clip.id)) }
    }

    private func write(_ formats: [String: Data], for id: UUID) -> Bool {
        guard let data = try? PropertyListEncoder().encode(formats) else { return false }
        return writeSealed(data, to: formatFile(id))
    }

    private func load() -> [Clip]? {
        readSealed(file).flatMap { try? JSONDecoder().decode([Clip].self, from: $0) }
    }

    @discardableResult
    private func save() -> Bool {
        guard let data = try? JSONEncoder().encode(clips) else { return false }
        return writeSealed(data, to: file)
    }

    private func writeSealed(_ data: Data, to url: URL) -> Bool {
        guard let key, let sealed = try? AES.GCM.seal(data, using: key).combined else { return false }
        return (try? PrivateFile.write(sealed, to: url)) != nil
    }

    private func readSealed(_ url: URL) -> Data? {
        guard let key, let data = try? Data(contentsOf: url), let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The key no longer opens this history. Keep it in case the key comes back, and start again.
    private func setAside() {
        let name = folder.lastPathComponent + "-unreadable-\(Int(Date().timeIntervalSince1970))"
        try? FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appendingPathComponent(name))
    }

    /// Version 0.1 saved history unencrypted. Its files go only once the encrypted copy reads back correctly.
    private func upgradeUnencrypted() {
        struct OldClip: Decodable { let id: UUID; let kind: String; let text: String; let image: String?; let date: Date }
        guard let data = try? Data(contentsOf: oldFile),
              let old = try? JSONDecoder().decode([OldClip].self, from: data) else { return }
        var leftovers = [oldFile]
        for item in old {
            guard let name = item.image else {
                clips.append(Clip(id: item.id, kind: .detect(item.text), text: item.text, date: item.date))
                continue
            }
            let picture = folder.appendingPathComponent(name)
            guard let png = try? Data(contentsOf: picture) else { continue }
            guard writeSealed(png, to: imageFile(item.id)), readSealed(imageFile(item.id)) == png else { clips = []; return }
            leftovers.append(picture)
            clips.append(Clip(id: item.id, kind: .image, text: item.text, date: item.date, digest: Self.digest(png)))
        }
        guard save(), load()?.map(\.id) == clips.map(\.id) else {
            try? FileManager.default.removeItem(at: file)
            clips = []
            return
        }
        leftovers.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
