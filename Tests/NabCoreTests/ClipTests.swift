import XCTest
@testable import NabCore

final class ClipTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testNewestFirstWithoutDuplicates() {
        let store = ClipStore(folder: folder)
        ["one", "two", "one"].forEach { store.add(text: $0) }
        XCTAssertEqual(store.clips.map(\.text), ["one", "two"])
    }

    func testKeepsTextExactlyAndSkipsBlank() {
        let store = ClipStore(folder: folder)
        store.add(text: "  indented\n")
        store.add(text: " \n ")
        XCTAssertEqual(store.clips.map(\.text), ["  indented\n"])
    }

    func testLimitDropsOldestAndItsImage() throws {
        let store = ClipStore(folder: folder, limit: 2)
        store.add(png: Data([1, 2, 3]), label: "Image")
        let image = try XCTUnwrap(store.imageURL(store.clips[0]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
        store.add(text: "a"); store.add(text: "b")
        XCTAssertEqual(store.clips.map(\.text), ["b", "a"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: image.path))
    }

    func testPersistsPrivatelyAndClears() throws {
        ClipStore(folder: folder).add(text: "saved")
        let store = ClipStore(folder: folder)
        XCTAssertEqual(store.clips.map(\.text), ["saved"])
        let file = folder.appendingPathComponent("clips.json").path
        let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        store.clear()
        XCTAssertTrue(ClipStore(folder: folder).clips.isEmpty)
    }

    func testDeleteSearchAndLinks() {
        let store = ClipStore(folder: folder)
        store.add(text: "https://example.com/a")
        store.add(text: "Hello big world")
        XCTAssertEqual(store.clips.map(\.kind), [.text, .link])
        XCTAssertEqual(store.search("world hello").count, 1)
        store.delete(store.clips[0].id)
        XCTAssertEqual(store.clips.count, 1)
    }

    func testOversizedTextIsSkipped() {
        let store = ClipStore(folder: folder)
        store.add(text: String(repeating: "x", count: ClipStore.maxTextBytes + 1))
        XCTAssertTrue(store.clips.isEmpty)
    }

    func testPrivateContentIsNeverKept() {
        let text = "public.utf8-plain-text"
        XCTAssertEqual(PasteboardPolicy.decide(types: [text]), .text)
        XCTAssertEqual(PasteboardPolicy.decide(types: [text, "org.nspasteboard.ConcealedType"]), .skip)
        XCTAssertEqual(PasteboardPolicy.decide(types: [text, "org.nspasteboard.TransientType"]), .skip)
        XCTAssertEqual(PasteboardPolicy.decide(types: ["public.tiff"]), .image)
        XCTAssertEqual(PasteboardPolicy.decide(types: ["public.file-url", text]), .skip)
    }
}
