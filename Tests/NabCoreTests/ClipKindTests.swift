import XCTest
@testable import NabCore

final class ClipKindTests: XCTestCase {
    func testKinds() {
        let expected: [(String, ClipKind)] = [
            ("https://example.com/a?b=c", .link), ("see https://example.com", .text), ("ftp://example.com", .text),
            ("me@example.com", .email), ("me@example", .text), ("hi me@example.com", .text),
            ("#FF8800", .color), ("#f80", .color), ("#ff8800cc", .color), ("rgb(1, 2, 3)", .color),
            ("rgba(1,2,3,0.5)", .color), ("rgb(300,0,0)", .text), ("#412", .text), ("#hello", .text), ("hello", .text),
        ]
        for (text, kind) in expected { XCTAssertEqual(ClipKind.detect(text), kind, text) }
    }

    func testColorValues() throws {
        let color = try XCTUnwrap(ColorValue("#FF0080"))
        XCTAssertEqual(color.red, 1)
        XCTAssertEqual(color.green, 0)
        XCTAssertEqual(color.blue, 128.0 / 255, accuracy: 0.0001)
        XCTAssertEqual(ColorValue("#f08"), ColorValue("#ff0088"))
        XCTAssertEqual(ColorValue("rgba(0,0,0,0.5)")?.alpha, 0.5)
    }
}
