import Foundation

public struct Clip: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, link, image }
    public let id: UUID
    public let kind: Kind
    /// The copied text, or a label such as "Image 800 × 600".
    public let text: String
    /// File name inside the images folder, for image clips.
    public let image: String?
    public var date: Date
}

/// Clipboard history. Text and image files stay in one private folder on this Mac.
public final class ClipStore {
    public static let maxTextBytes = 200_000
    public static let maxImageBytes = 10_000_000

    public private(set) var clips: [Clip] = []
    public let limit: Int
    private let folder: URL
    private var file: URL { folder.appendingPathComponent("clips.json") }

    public init(folder: URL, limit: Int = 200) {
        self.folder = folder
        self.limit = limit
        clips = (try? JSONDecoder().decode([Clip].self, from: Data(contentsOf: file))) ?? []
    }

    public func add(text: String, at date: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, text.utf8.count <= Self.maxTextBytes else { return }
        if let index = clips.firstIndex(where: { $0.kind != .image && $0.text == text }) {
            return moveToTop(index, at: date)
        }
        insert(Clip(id: UUID(), kind: Self.isLink(trimmed) ? .link : .text, text: text, image: nil, date: date))
    }

    public func add(png: Data, label: String, at date: Date = Date()) {
        guard !png.isEmpty, png.count <= Self.maxImageBytes else { return }
        if let index = clips.firstIndex(where: { $0.kind == .image && imageSize($0) == png.count && imageData($0) == png }) {
            return moveToTop(index, at: date)
        }
        let id = UUID()
        let name = id.uuidString + ".png"
        guard (try? PrivateFile.write(png, to: folder.appendingPathComponent(name))) != nil else { return }
        insert(Clip(id: id, kind: .image, text: label, image: name, date: date))
    }

    public func promote(_ id: UUID, at date: Date = Date()) {
        if let index = clips.firstIndex(where: { $0.id == id }) { moveToTop(index, at: date) }
    }

    public func delete(_ id: UUID) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        removeImage(clips.remove(at: index))
        save()
    }

    public func clear() {
        clips.forEach(removeImage)
        clips = []
        save()
    }

    public func search(_ query: String) -> [Clip] {
        let words = searchable(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return clips }
        return clips.filter { clip in
            let text = searchable(clip.text)
            return words.allSatisfy { text.contains($0) }
        }
    }

    public func imageURL(_ clip: Clip) -> URL? { clip.image.map(folder.appendingPathComponent) }

    public func imageData(_ clip: Clip) -> Data? { imageURL(clip).flatMap { try? Data(contentsOf: $0) } }

    private func imageSize(_ clip: Clip) -> Int? {
        imageURL(clip).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
    }

    static func isLink(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased()) && url.host != nil
    }

    private func insert(_ clip: Clip) {
        clips.insert(clip, at: 0)
        while clips.count > limit { removeImage(clips.removeLast()) }
        save()
    }

    private func moveToTop(_ index: Int, at date: Date) {
        var clip = clips.remove(at: index)
        clip.date = date
        clips.insert(clip, at: 0)
        save()
    }

    private func removeImage(_ clip: Clip) {
        if let url = imageURL(clip) { try? FileManager.default.removeItem(at: url) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(clips) { try? PrivateFile.write(data, to: file) }
    }
}
