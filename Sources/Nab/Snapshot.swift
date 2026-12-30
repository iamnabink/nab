import AppKit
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

        let clips = model(scratch.appendingPathComponent("clips"), defaults)
        clips.preferences.clipboardOn = true
        let now = Date()
        clips.clipStore.add(text: "Lunch at 12:30 on Friday?", at: now.addingTimeInterval(-7200))
        clips.clipStore.add(text: "https://developer.apple.com/design", at: now.addingTimeInterval(-900))
        clips.clipStore.add(text: "git log --oneline --graph\n  --all\n  --since=\"2 weeks ago\"", at: now.addingTimeInterval(-60))
        clips.mode = .clipboard
        render(clips, folder.appendingPathComponent("clipboard.png"), dark: true)
    }

    private static func model(_ folder: URL, _ defaults: UserDefaults) -> PanelModel {
        PanelModel(
            preferences: Preferences(defaults: defaults), usage: UsageStore(file: folder.appendingPathComponent("usage")),
            clipStore: ClipStore(folder: folder), index: FolderIndex(cache: folder.appendingPathComponent("folders")))
    }

    private static func render(_ model: PanelModel, _ file: URL, dark: Bool) {
        let view = NSHostingView(rootView: PanelView(
            model: model, preferences: model.preferences, choose: {}, enableClipboard: {}, solidBackground: true))
        view.frame = NSRect(origin: .zero, size: PanelController.size)
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = view.appearance
        window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
    }
}
