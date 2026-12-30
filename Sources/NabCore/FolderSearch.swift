import Foundation

public enum FolderSearch {
    /// Best matches first. The last word must match the folder's name;
    /// earlier words may match anywhere in its path ("work mobile").
    public static func rank(
        _ folders: [Folder], query: String, usage: [String: Double] = [:], limit: Int = 30
    ) -> [Folder] {
        let words = searchable(query).split(separator: " ").map(String.init)
        guard let last = words.last else { return [] }
        let context = words.dropLast()
        let whole = words.joined(separator: " ")

        var scored: [(folder: Folder, score: Double)] = []
        for (index, folder) in folders.enumerated() {
            if index % 4096 == 0, Task.isCancelled { return [] }
            var quality = nameQuality(folder, whole)
            if quality == nil, context.allSatisfy({ contains(folder.pathKey, $0) }) {
                quality = nameQuality(folder, last)
            }
            guard let quality else { continue }
            let score = quality
                - Double(folder.depth) * 12
                - Double(min(folder.name.count, 60))
                + min(usage[folder.path] ?? 0, 8) * 60
            scored.append((folder, score))
        }
        return scored
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.folder.path < $1.folder.path }
            .prefix(limit)
            .map(\.folder)
    }

    static func nameQuality(_ folder: Folder, _ word: String) -> Double? {
        if folder.key == word { return 1000 }
        if folder.key.hasPrefix(word) { return 700 }
        if contains(folder.key, word) {
            return startsWord(in: folder.key, word) ? 550 : 350
        }
        if word.utf8.count >= 2, folder.initials.hasPrefix(word) { return 400 }
        return nil
    }

    /// strstr is far quicker than String.contains across tens of thousands of folders.
    static func contains(_ text: String, _ word: String) -> Bool {
        text.withCString { t in word.withCString { w in strstr(t, w) != nil } }
    }

    static func startsWord(in text: String, _ word: String) -> Bool {
        var from = text.startIndex
        while let range = text.range(of: word, range: from..<text.endIndex) {
            if range.lowerBound == text.startIndex { return true }
            let before = text[text.index(before: range.lowerBound)]
            if !before.isLetter && !before.isNumber { return true }
            from = text.index(after: range.lowerBound)
        }
        return false
    }

    /// Completes a typed path: "~/Wo" lists ~/Work; "~/Work/" lists what's inside.
    public static func complete(path typed: String, home: String = NSHomeDirectory(), limit: Int = 30) -> [Folder] {
        var path = typed
        if path == "~" { path = home } else if path.hasPrefix("~/") { path = home + path.dropFirst(1) }
        guard path.hasPrefix("/") else { return [] }

        var results: [Folder] = []
        let standard = (path as NSString).standardizingPath
        if isDirectory(standard) { results.append(Folder(path: standard)) }

        let listing = path.hasSuffix("/")
        let parent = listing ? standard : (standard as NSString).deletingLastPathComponent
        let prefix = listing ? "" : searchable((standard as NSString).lastPathComponent)
        let children = (try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []
        for child in children.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            if results.count >= limit { break }
            guard prefix.isEmpty ? !child.hasPrefix(".") : searchable(child).hasPrefix(prefix) else { continue }
            let full = (parent as NSString).appendingPathComponent(child)
            if full != standard, isDirectory(full) { results.append(Folder(path: full)) }
        }
        return results
    }

    public static func isPath(_ query: String) -> Bool {
        query.hasPrefix("/") || query == "~" || query.hasPrefix("~/")
    }

    static func isDirectory(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
    }
}
