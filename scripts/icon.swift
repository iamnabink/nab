// Draws the app icon. Usage: swift scripts/icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()

    color(0x17324D).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()

    // Folder: tab behind, body in front.
    color(0xE0982F).setFill()
    NSBezierPath(roundedRect: NSRect(x: 252, y: 500, width: 270, height: 220), xRadius: 44, yRadius: 44).fill()
    NSBezierPath(roundedRect: NSRect(x: 252, y: 320, width: 520, height: 340), xRadius: 44, yRadius: 44).fill()
    color(0xFFC45C).setFill()
    NSBezierPath(roundedRect: NSRect(x: 252, y: 300, width: 520, height: 310), xRadius: 44, yRadius: 44).fill()

    // Paper clip holding its top edge.
    let clip = NSBezierPath()
    clip.lineWidth = 34
    clip.lineCapStyle = .round
    clip.move(to: NSPoint(x: 580, y: 610))
    clip.line(to: NSPoint(x: 580, y: 480))
    clip.appendArc(withCenter: NSPoint(x: 635, y: 480), radius: 55, startAngle: 180, endAngle: 360)
    clip.line(to: NSPoint(x: 690, y: 700))
    clip.appendArc(withCenter: NSPoint(x: 612, y: 700), radius: 78, startAngle: 0, endAngle: 180)
    clip.line(to: NSPoint(x: 534, y: 520))
    color(0xF7FAFC).setStroke()
    clip.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
