import AppKit
import XCTest
@testable import NabCore

func picture(of text: String) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 700, pixelsHigh: 160, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 700, height: 160).fill()
    (text as NSString).draw(at: NSPoint(x: 30, y: 50), withAttributes: [.font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

final class TextRecognizerTests: XCTestCase {
    func testReadsTextInAnImage() {
        XCTAssertTrue(TextRecognizer.text(in: picture(of: "Invoice total 4821")).contains("Invoice total 4821"))
        XCTAssertEqual(TextRecognizer.text(in: Data([1, 2, 3])), "")
    }
}
