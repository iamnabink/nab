import CryptoKit
import XCTest
@testable import NabCore

final class ClipTests: XCTestCase {
    private var root: URL!
    private var folder: URL { root.appendingPathComponent("Clipboard") }
    private let key = SymmetricKey(size: .bits256)

    override func setUp() { root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func store(limit: Int = 200) -> ClipStore { ClipStore(folder: folder, key: key, limit: limit) }
    private func files() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    func testNewestFirstWithoutDuplicates() {
        let store = store()
        ["one", "two", "one"].forEach { store.add(text: $0) }
        XCTAssertEqual(store.clips.map(\.text), ["one", "two"])
    }

    func testCopyingAgainKeepsTheLatestFormatting() {
        let store = store()
        let bold = ["public.html": Data("<b>a</b>".utf8)], italic = ["public.html": Data("<i>a</i>".utf8)]
        store.add(text: "a", formats: bold)
        store.add(text: "a", formats: italic)
        XCTAssertEqual(store.formats(store.clips[0]), italic)
        store.add(text: "a")
        XCTAssertEqual(store.formats(store.clips[0]), [:])
        XCTAssertEqual(files(), ["clips.nab"])
        store.add(text: "a", formats: bold)
        XCTAssertEqual(self.store().formats(store.clips[0]), bold)
        XCTAssertEqual(store.clips.count, 1)
    }

    func testKeepsTextExactlyAndSkipsBlankAndHuge() {
        let store = store()
        store.add(text: "  indented\n")
        store.add(text: " \n ")
        store.add(text: String(repeating: "x", count: ClipStore.maxTextBytes + 1))
        XCTAssertEqual(store.clips.map(\.text), ["  indented\n"])
    }

    func testLimitDropsOldestAndItsFilesButNeverPins() {
        let store = store(limit: 2)
        store.add(text: "keep")
        store.togglePin(store.clips[0].id)
        store.add(png: Data([1, 2, 3]), label: "Image")
        XCTAssertEqual(files().filter { $0.hasSuffix(".image") }.count, 1)
        store.add(text: "a"); store.add(text: "b")
        XCTAssertEqual(store.clips.map(\.text), ["keep", "b", "a"])
        XCTAssertEqual(files(), ["clips.nab"])
    }

    func testExpiryDeletesOldItemsAndTheirFilesButKeepsPins() {
        let now = Date()
        let daysAgo = { (days: Double) in now.addingTimeInterval(-days * 86_400) }
        let first = store()
        first.add(text: "pinned", at: daysAgo(400))
        first.togglePin(first.clips[0].id)
        first.add(text: "ancient", at: daysAgo(380))
        first.add(png: Data([1]), label: "Image", at: daysAgo(100))
        first.add(text: "formatted", formats: ["public.html": Data([2])], at: daysAgo(40))
        first.add(text: "recent", at: daysAgo(2))

        XCTAssertEqual(first.expire(.forever, at: now), 0)
        XCTAssertEqual(first.expiredCount(.year, at: now), 1)
        XCTAssertEqual(first.expire(.year, at: now), 1)
        XCTAssertEqual(first.clips.map(\.text), ["pinned", "recent", "formatted", "Image"])
        XCTAssertEqual(first.expiredCount(.threeMonths, at: now), 1)
        XCTAssertEqual(first.expire(.threeMonths, at: now), 1)
        XCTAssertEqual(first.clips.map(\.text), ["pinned", "recent", "formatted"])
        XCTAssertEqual(first.expire(.month, at: now), 1)
        XCTAssertEqual(files(), ["clips.nab"])
        XCTAssertEqual(store().clips.map(\.text), ["pinned", "recent"])
        XCTAssertEqual(first.expire(.week, at: now), 0)
        XCTAssertEqual(first.expire(.day, at: now), 1)
    }

    func testCopyingAgainRestartsTheClock() {
        let now = Date()
        let store = store()
        store.add(text: "a", at: now.addingTimeInterval(-10 * 86_400))
        store.promote(store.clips[0].id, at: now)
        XCTAssertEqual(store.expire(.week, at: now), 0)
    }

    func testPinsStayOnTopAndPersist() {
        let first = store()
        ["a", "b", "c"].forEach { first.add(text: $0) }
        first.togglePin(first.clips[2].id)
        let second = store()
        XCTAssertEqual(second.clips.map(\.text), ["a", "c", "b"])
        second.promote(second.clips[2].id)
        XCTAssertEqual(second.clips.map(\.text), ["a", "b", "c"])
        second.togglePin(second.clips[0].id)
        XCTAssertFalse(second.clips.contains(where: \.pinned))
    }

    func testEverythingOnDiskIsEncryptedAndPrivate() throws {
        let first = store()
        let secret = "findable-secret"
        first.add(text: secret, formats: ["public.html": Data("<b>\(secret)</b>".utf8)])
        first.add(png: Data(secret.utf8), label: "Image")
        XCTAssertEqual(files().count, 3)
        for name in files() {
            let file = folder.appendingPathComponent(name)
            XCTAssertNil(try Data(contentsOf: file).range(of: Data(secret.utf8)), name)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        }
        let second = store()
        XCTAssertEqual(second.imageData(second.clips[0]), Data(secret.utf8))
        XCTAssertEqual(second.formats(second.clips[1])["public.html"], Data("<b>\(secret)</b>".utf8))
        second.clear()
        XCTAssertEqual(files(), ["clips.nab"])
        XCTAssertTrue(store().clips.isEmpty)
    }

    func testWrongKeySetsHistoryAsideInsteadOfLosingIt() throws {
        store().add(text: "old")
        let other = ClipStore(folder: folder, key: SymmetricKey(size: .bits256))
        XCTAssertTrue(other.clips.isEmpty)
        other.add(text: "new")
        let aside = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: root.path).first { $0.contains("unreadable") })
        XCTAssertEqual(ClipStore(folder: root.appendingPathComponent(aside), key: key).clips.map(\.text), ["old"])
    }

    func testWithoutAKeyNothingIsTouched() {
        store().add(text: "old")
        let locked = ClipStore(folder: folder, key: nil)
        locked.add(text: "new"); locked.clear()
        XCTAssertEqual(store().clips.map(\.text), ["old"])
    }

    func testUpgradesUnencryptedHistory() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let image = UUID()
        try Data([9, 8, 7]).write(to: folder.appendingPathComponent("\(image).png"))
        let old = """
        [{"id":"\(UUID())","kind":"text","text":"me@example.com","date":100},
         {"id":"\(image)","kind":"image","text":"Image 1 × 1","image":"\(image).png","date":50}]
        """
        try Data(old.utf8).write(to: folder.appendingPathComponent("clips.json"))
        let upgraded = store()
        XCTAssertEqual(upgraded.clips.map(\.kind), [.email, .image])
        XCTAssertEqual(upgraded.imageData(upgraded.clips[1]), Data([9, 8, 7]))
        XCTAssertEqual(Set(files()), ["clips.nab", "\(image).image"])
        XCTAssertEqual(store().clips, upgraded.clips)
    }

    func testDamagedOldHistoryIsLeftAlone() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("clips.json"))
        XCTAssertTrue(store().clips.isEmpty)
        XCTAssertEqual(files(), ["clips.json"])
    }

    func testSearchCoversTypeFilesAndImageText() {
        let store = store()
        store.add(text: "Hello big world")
        store.add(files: ["/u/Reports/plan.pdf", "/u/b.txt"])
        let image = store.add(png: Data([1]), label: "Image 1 × 1")!
        XCTAssertEqual(store.search("invoice").count, 0)
        store.setRecognized(image, "Invoice 42")
        XCTAssertEqual(store.search("invoice").map(\.id), [image])
        XCTAssertEqual(store.search("world hello").count, 1)
        XCTAssertEqual(store.search("reports").first?.text, "plan.pdf and 1 more")
        XCTAssertEqual(store.search("file").count, 1)
    }

    func testPrivateContentIsNeverKept() {
        let text = "public.utf8-plain-text"
        XCTAssertEqual(PasteboardPolicy.decide(types: [text]), .text)
        for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
            XCTAssertEqual(PasteboardPolicy.decide(types: [text, type]), .skip)
            XCTAssertEqual(PasteboardPolicy.decide(types: ["public.file-url", type]), .skip)
        }
        XCTAssertEqual(PasteboardPolicy.decide(types: ["public.tiff"]), .image)
        XCTAssertEqual(PasteboardPolicy.decide(types: ["public.file-url", text]), .files)
    }
}
