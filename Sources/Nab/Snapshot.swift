import AppKit
import CryptoKit
import NabCore
import SwiftUI

/// Draws the panel off screen with made-up content: `Nab --snapshot <folder>`. Used for the README pictures.
@MainActor
enum Snapshot {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("nab-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let suite = "nab-snapshot"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let empty = model(scratch.appendingPathComponent("empty"), defaults)
        empty.mode = .clipboard
        render(empty, folder.appendingPathComponent("consent.png"), dark: false)

        let folders = model(scratch.appendingPathComponent("folders"), defaults)
        folders.query = "shop"
        folders.showSample(folders: ["shop", "shop/shop-mobile", "shop/shop-api", "clients/coffee-shop", "archive/shop-2024"]
            .map { Folder(path: NSHomeDirectory() + "/Projects/" + $0) })
        render(folders, folder.appendingPathComponent("folders.png"), dark: true)
        folders.preferences.folderApp = .finder
        render(folders, folder.appendingPathComponent("folders-finder.png"), dark: false)

        let clips = model(scratch.appendingPathComponent("clips"), defaults)
        clips.preferences.clipboardOn = true
        let now = Date()
        let store = clips.clipStore
        store.add(text: "Lunch at 12:30 on Friday?", at: now.addingTimeInterval(-7200))
        store.add(text: "hello@example.com", at: now.addingTimeInterval(-5400))
        store.add(files: ["/Applications/Safari.app", "/nowhere/Old report.pdf"], at: now.addingTimeInterval(-3600))
        store.add(text: "https://developer.apple.com/design", at: now.addingTimeInterval(-900))
        store.add(text: "#FF8800", at: now.addingTimeInterval(-300))
        if let icon = NSWorkspace.shared.icon(forFile: "/Applications/Safari.app").tiffRepresentation,
           let png = NSBitmapImageRep(data: icon)?.representation(using: .png, properties: [:]),
           let id = store.add(png: png, label: "Image 512 × 512", at: now.addingTimeInterval(-120)) {
            store.setRecognized(id, "Safari")
        }
        store.add(text: "git log --oneline --graph\n  --all\n  --since=\"2 weeks ago\"", formats: ["public.html": Data("x".utf8)], at: now.addingTimeInterval(-60))
        if let lunch = store.clips.last { store.togglePin(lunch.id) }
        clips.mode = .clipboard
        render(clips, folder.appendingPathComponent("clipboard.png"), dark: true)
        render(clips, folder.appendingPathComponent("clipboard-ask.png"), dark: false, pasteAllowed: false)
        render(SettingsView(
            preferences: clips.preferences, historyAvailable: true, clipboardBlocked: { false },
            expiredCount: { _ in 0 }, clearHistory: { _ in }, reindex: {}),
            size: NSSize(width: 460, height: 690), folder.appendingPathComponent("settings.png"), dark: false)
        for kind in [ClipKind.image, .color, .file] {
            clips.selection = clips.clips.firstIndex { $0.kind == kind } ?? 0
            render(clips, folder.appendingPathComponent("clipboard-\(kind.rawValue).png"), dark: kind != .file)
        }
    }

    private static func model(_ folder: URL, _ defaults: UserDefaults) -> PanelModel {
        PanelModel(
            preferences: Preferences(defaults: defaults), usage: UsageStore(file: folder.appendingPathComponent("usage")),
            clipStore: ClipStore(folder: folder, key: SymmetricKey(size: .bits256)), index: FolderIndex(cache: folder.appendingPathComponent("folders")))
    }

    private static func render(_ model: PanelModel, _ file: URL, dark: Bool, pasteAllowed: Bool = true) {
        render(PanelView(
            model: model, preferences: model.preferences, choose: {}, enableClipboard: {}, allowPasting: {},
            pasteAllowed: { pasteAllowed }),
            size: PanelController.size, file, dark: dark)
    }

    /// Glass is drawn by the window server, so the picture has to come from a real window.
    /// It sits below every other window for a moment and never takes focus.
    private static func render<Content: View>(_ content: Content, size: NSSize, _ file: URL, dark: Bool) {
        let margin: CGFloat = 60
        let frame = NSRect(x: 0, y: 0, width: size.width + margin * 2, height: size.height + margin * 2)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        let back = NSHostingView(rootView: Wallpaper(dark: dark))
        back.frame = frame
        let surface = Glass.surface(content)
        surface.frame = NSRect(x: margin, y: margin, width: size.width, height: size.height)
        let root = NSView(frame: frame)
        root.addSubview(back)
        root.addSubview(surface)
        window.contentView = root
        if let screen = NSScreen.main { window.setFrameOrigin(screen.visibleFrame.origin) }
        window.orderBack(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let editor = window.firstResponder as? NSTextView { editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        // The window server can fade new windows in, so wait for a solid picture.
        for attempt in 1...20 {
            if let image = ownWindow(window.windowNumber) {
                let bitmap = NSBitmapImageRep(cgImage: image)
                if (bitmap.colorAt(x: 4, y: 4)?.alphaComponent ?? 0) > 0.99 {
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
                    break
                }
            }
            if attempt == 20 { print("Couldn't capture \(file.lastPathComponent)") }
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        window.close()
    }
}

/// An app may read its own windows without Screen Recording permission, but only through this older call,
/// which the current SDK no longer declares.
private func ownWindow(_ number: Int) -> CGImage? {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
    let includingWindow: UInt32 = 1 << 3, ignoreFraming: UInt32 = 1 << 0
    return unsafeBitCast(symbol, to: Capture.self)(.null, includingWindow, UInt32(number), ignoreFraming)?.takeRetainedValue()
}

private struct Wallpaper: View {
    let dark: Bool
    var body: some View {
        ZStack {
            LinearGradient(colors: dark ? [.indigo, .black, .teal] : [.cyan, .white, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(dark ? .blue : .pink).frame(width: 340).offset(x: -260, y: 140)
            Circle().fill(dark ? .purple : .mint).frame(width: 300).offset(x: 280, y: -120)
        }
        .clipped()
    }
}
