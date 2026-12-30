import Foundation

/// Finds folders with Spotlight's own index, and keeps a copy on disk so search is ready at launch.
public struct FolderIndex: Sendable {
    public let cache: URL
    public let home: String

    public init(cache: URL, home: String = NSHomeDirectory()) {
        self.cache = cache
        self.home = home
    }

    static let skipped: Set<String> = ["node_modules", "Pods", "build", "DerivedData", "Carthage", "__pycache__"]

    /// Hides Library, hidden folders, and anything inside dependency or build folders.
    public static func keeps(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/")
        guard let last = parts.last, parts.first != "Library" else { return false }
        if parts.contains(where: { $0.hasPrefix(".") }) { return false }
        if skipped.contains(String(last)) && last != "build" { return false }
        return !parts.dropLast().contains { skipped.contains(String($0)) }
    }

    public func load() -> [Folder] {
        guard let text = try? String(contentsOf: cache, encoding: .utf8) else { return [] }
        return text.split(separator: "\0").map { Folder(path: String($0)) }
    }

    /// macOS leaves these out of Spotlight results until the user grants access to them.
    public static let protectedNames = ["Desktop", "Documents", "Downloads"]

    /// Walks a folder directly. Reading a protected folder makes macOS ask the user first.
    func crawl(_ root: String) -> [String] {
        guard let walker = FileManager.default.enumerator(
            at: URL(fileURLWithPath: root, isDirectory: true),
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [String] = []
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                  values.isDirectory == true, values.isPackage != true else { continue }
            let path = root + "/" + url.pathComponents.suffix(walker.level).joined(separator: "/")
            if Self.keeps(path, home: home) { found.append(path) } else { walker.skipDescendants() }
        }
        return found
    }

    /// Blocking: call from a background task. Returns nil if Spotlight gave nothing back.
    public func rebuild(includingProtected: Bool = false) -> [Folder]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-0", "-onlyin", home, "kMDItemContentType == 'public.folder'"]
        process.qualityOfService = .utility
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }

        var paths = Set(data.split(separator: 0)
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { Self.keeps($0, home: home) })
        guard !paths.isEmpty else { return nil }
        for name in Self.protectedNames {
            let path = home + "/" + name
            paths.insert(path)
            if includingProtected { paths.formUnion(crawl(path)) }
        }
        try? PrivateFile.write(Data(paths.joined(separator: "\0").utf8), to: cache)
        return paths.map(Folder.init(path:))
    }
}
