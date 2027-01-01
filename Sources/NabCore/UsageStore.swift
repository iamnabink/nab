import Foundation

/// Remembers which folders you open, so the ones you use rise to the top. Fades over about two weeks.
public final class UsageStore {
    struct Entry: Codable { var score: Double; var last: Date }

    private let file: URL
    private var entries: [String: Entry]
    private static let halfLife: TimeInterval = 14 * 86_400

    public init(file: URL) {
        self.file = file
        entries = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: file))) ?? [:]
    }

    public func record(_ path: String, at now: Date = Date()) {
        entries[path] = Entry(score: score(path, at: now) + 1, last: now)
        save()
    }

    /// Forgets a folder. The folder itself isn't touched.
    public func remove(_ path: String) {
        entries[path] = nil
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { try? PrivateFile.write(data, to: file) }
    }

    public func score(_ path: String, at now: Date = Date()) -> Double {
        guard let entry = entries[path] else { return 0 }
        return entry.score * pow(0.5, max(0, now.timeIntervalSince(entry.last)) / Self.halfLife)
    }

    public func scores(at now: Date = Date()) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: entries.keys.map { ($0, score($0, at: now)) })
    }

    public func recent(limit: Int = 8) -> [String] {
        entries.sorted { $0.value.last > $1.value.last }.prefix(limit).map(\.key)
    }
}
