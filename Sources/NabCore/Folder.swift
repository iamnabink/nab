import Foundation

/// Lowercases and strips accents so "Café" matches "cafe".
public func searchable(_ text: String) -> String {
    var folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    folded.makeContiguousUTF8()
    return folded
}

public struct Folder: Hashable, Sendable {
    public let path: String
    public let name: String
    let key: String
    let pathKey: String
    let initials: String
    let depth: Int

    public init(path: String) {
        self.path = path
        name = (path as NSString).lastPathComponent
        key = searchable(name)
        pathKey = searchable(path)
        initials = String(key.split { !$0.isLetter && !$0.isNumber }.compactMap(\.first))
        depth = path.utf8.reduce(0) { $0 + ($1 == UInt8(ascii: "/") ? 1 : 0) }
    }
}
