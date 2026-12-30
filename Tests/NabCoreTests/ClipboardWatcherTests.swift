import AppKit
import CryptoKit
import XCTest
@testable import NabCore

/// Uses its own named clipboard, never the real one.
@MainActor
final class ClipboardWatcherTests: XCTestCase {
    private var root: URL!
    private var board: NSPasteboard!
    private var watcher: ClipboardWatcher!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        board = NSPasteboard(name: .init("nab-test-\(UUID().uuidString)"))
        watcher = ClipboardWatcher(
            store: ClipStore(folder: root.appendingPathComponent("Clipboard"), key: SymmetricKey(size: .bits256)), pasteboard: board)
    }

    override func tearDown() async throws {
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: root)
    }

    func testFormattedTextRoundTrip() {
        let html = Data("<b>bold</b>".utf8)
        board.clearContents()
        board.setString("bold", forType: .string)
        board.setData(html, forType: .html)
        watcher.check()
        XCTAssertEqual(watcher.store.clips.map(\.text), ["bold"])
        board.clearContents()

        XCTAssertTrue(watcher.copy(watcher.store.clips[0]))
        XCTAssertEqual(board.data(forType: .html), html)
        XCTAssertEqual(board.string(forType: .string), "bold")

        XCTAssertTrue(watcher.copy(watcher.store.clips[0], plain: true))
        XCTAssertNil(board.data(forType: .html))
        XCTAssertEqual(board.string(forType: .string), "bold")
        watcher.check()
        XCTAssertEqual(watcher.store.clips.count, 1)
    }

    func testCopyingPartOfAClipSavesItAsItsOwnItem() {
        watcher.store.add(text: "Room 12, code 4821")
        watcher.copy(text: "4821")
        XCTAssertEqual(board.string(forType: .string), "4821")
        watcher.check()
        XCTAssertEqual(watcher.store.clips.map(\.text), ["4821", "Room 12, code 4821"])
    }

    func testFilesRoundTripAndMissingFiles() throws {
        let urls = ["a.txt", "b.txt"].map { root.appendingPathComponent($0) }
        for url in urls { try Data("x".utf8).write(to: url) }
        board.clearContents()
        board.writeObjects(urls as [NSURL])
        watcher.check()
        let clip = watcher.store.clips[0]
        XCTAssertEqual(clip.kind, .file)
        XCTAssertEqual(clip.files.count, 2)

        try FileManager.default.removeItem(at: urls[0])
        XCTAssertTrue(watcher.copy(clip))
        let back = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(back?.map(\.lastPathComponent), ["b.txt"])
        try FileManager.default.removeItem(at: urls[1])
        XCTAssertFalse(watcher.copy(clip))
    }

    func testImageIsSavedAndItsTextFound() async throws {
        let png = picture(of: "Invoice total 4821")
        board.clearContents()
        board.setData(NSBitmapImageRep(data: png)!.tiffRepresentation!, forType: .tiff)
        watcher.check()
        for _ in 0..<200 where watcher.store.clips.first?.recognized == nil { try await Task.sleep(for: .milliseconds(50)) }
        let clip = try XCTUnwrap(watcher.store.clips.first)
        XCTAssertEqual(clip.text, "Image 700 × 160")
        XCTAssertEqual(watcher.store.search("4821").count, 1)
        XCTAssertTrue(watcher.copy(clip))
        XCTAssertNotNil(board.data(forType: .png))
        XCTAssertTrue(watcher.copy(clip, plain: true))
        XCTAssertEqual(board.string(forType: .string)?.contains("4821"), true)
    }

    func testPasswordsAreSkipped() {
        board.clearContents()
        board.setString("hunter2", forType: .string)
        board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        watcher.check()
        XCTAssertTrue(watcher.store.clips.isEmpty)
    }
}
