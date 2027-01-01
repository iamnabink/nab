import XCTest
@testable import NabCore

final class FolderTests: XCTestCase {
    private func rank(_ query: String, _ paths: [String], usage: [String: Double] = [:]) -> [String] {
        FolderSearch.rank(paths.map(Folder.init(path:)), query: query, usage: usage).map(\.path)
    }

    func testExactThenPrefixThenContains() {
        XCTAssertEqual(
            rank("shop", ["/u/my-shop", "/u/shopping", "/u/shop", "/u/workshop"]),
            ["/u/shop", "/u/shopping", "/u/my-shop", "/u/workshop"])
    }

    func testIgnoresCaseAndAccents() {
        XCTAssertEqual(rank("CAFE", ["/u/Café"]), ["/u/Café"])
    }

    func testEarlierWordsMatchThePath() {
        XCTAssertEqual(rank("work mobile", ["/u/Play/mobile", "/u/Work/app/mobile"]), ["/u/Work/app/mobile"])
    }

    func testNamesWithSpaces() {
        XCTAssertEqual(rank("client work", ["/u/Client Work"]), ["/u/Client Work"])
    }

    func testInitials() {
        XCTAssertEqual(rank("sm", ["/u/shop_mobile", "/u/other"]), ["/u/shop_mobile"])
    }

    func testUsageLiftsAFolder() {
        let paths = ["/u/api", "/u/x/y/api"]
        XCTAssertEqual(rank("api", paths).first, "/u/api")
        XCTAssertEqual(rank("api", paths, usage: ["/u/x/y/api": 3]).first, "/u/x/y/api")
    }

    func testEmptyQueryAndSpecialCharacters() {
        XCTAssertEqual(rank("  ", ["/u/a"]), [])
        XCTAssertEqual(rank("it's \"*", ["/u/a", "/u/it's \"* odd"]), ["/u/it's \"* odd"])
    }

    func testIndexFilter() {
        let keep = { FolderIndex.keeps($0, home: "/Users/me") }
        XCTAssertTrue(keep("/Users/me/Work/app"))
        XCTAssertFalse(keep("/Users/me/Library/Caches"))
        XCTAssertFalse(keep("/Users/me/Work/.git/refs"))
        XCTAssertFalse(keep("/Users/me/Work/app/node_modules/x"))
        XCTAssertFalse(keep("/Users/meow/Work"))
    }

    func testCrawlSkipsDependencyFoldersAndFiles() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["Documents/a/b", "Documents/a/node_modules/x", "Documents/.hidden/x"] {
            try FileManager.default.createDirectory(at: home.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try Data().write(to: home.appendingPathComponent("Documents/file"))
        let root = home.path + "/Documents"
        let index = FolderIndex(cache: home.appendingPathComponent("cache"), home: home.path)
        XCTAssertEqual(Set(index.crawl(root)), [root + "/a", root + "/a/b"])
    }

    func testPathCompletion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["Work", "Work/app", "World"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let names = { (typed: String) in FolderSearch.complete(path: typed, home: root.path).map(\.name) }
        XCTAssertEqual(names("~/Wor"), ["Work", "World"])
        XCTAssertEqual(names("~/Work/"), ["Work", "app"])
        XCTAssertEqual(names("~/nope"), [])
    }

    func testUsageFadesAndPersists() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let now = Date()
        UsageStore(file: file).record("/u/a", at: now)
        let store = UsageStore(file: file)
        XCTAssertEqual(store.score("/u/a", at: now), 1, accuracy: 0.001)
        XCTAssertEqual(store.score("/u/a", at: now.addingTimeInterval(14 * 86_400)), 0.5, accuracy: 0.001)
        XCTAssertEqual(store.recent(), ["/u/a"])
    }

    func testRemovedFolderIsForgottenButStaysOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("a"), file = root.appendingPathComponent("usage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = UsageStore(file: file)
        store.record(folder.path); store.record("/u/b")
        store.remove(folder.path)
        XCTAssertEqual(UsageStore(file: file).recent(), ["/u/b"])
        XCTAssertEqual(store.score(folder.path), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    func testSearchStaysQuickOnALargeIndex() {
        let folders = (0..<80_000).map { Folder(path: "/Users/me/Work/group\($0 % 300)/project-\($0)/src") }
            + [Folder(path: "/Users/me/Work/needle")]
        let start = Date()
        XCTAssertEqual(FolderSearch.rank(folders, query: "needle").count, 1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }
}
