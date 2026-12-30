import Foundation

public enum ClipKind: String, Codable, Sendable {
    case text, link, email, color, image, file

    public static func detect(_ text: String) -> ClipKind {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 2000, !text.isEmpty else { return .text }
        if ColorValue(text) != nil { return .color }
        guard !text.contains(where: \.isWhitespace) else { return .text }
        if let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil { return .link }
        if text.wholeMatch(of: #/[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}/#) != nil { return .email }
        return .text
    }
}

/// A CSS-style color: #F80, #FF8800, #FF8800CC, rgb(255, 136, 0) or rgba(255, 136, 0, 0.5).
public struct ColorValue: Equatable, Sendable {
    public let red, green, blue, alpha: Double

    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            guard hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            if hex.count == 3 {
                // "#412" is far more often an issue number than a color.
                guard hex.contains(where: \.isLetter) else { return nil }
                hex = hex.map { "\($0)\($0)" }.joined()
            }
            if hex.count == 6 { hex += "ff" }
            guard hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
            red = Double(value >> 24 & 255) / 255
            green = Double(value >> 16 & 255) / 255
            blue = Double(value >> 8 & 255) / 255
            alpha = Double(value & 255) / 255
            return
        }
        guard let match = text.wholeMatch(of: #/rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*([\d.]+)\s*)?\)/#),
              let r = Double(match.1), let g = Double(match.2), let b = Double(match.3), max(r, g, b) <= 255 else { return nil }
        let a = match.4.map { Double($0) ?? -1 } ?? 1
        guard (0...1).contains(a) else { return nil }
        (red, green, blue, alpha) = (r / 255, g / 255, b / 255, a)
    }
}
