import AppKit
import ImageIO
import NabCore

/// Small previews for the clipboard list, kept in memory only.
@MainActor
enum Thumbnails {
    private static let cache: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.countLimit = 200
        return cache
    }()

    static func cached(_ clip: Clip) -> NSImage? { cache.object(forKey: clip.id as NSUUID) }

    static func load(_ clip: Clip, from store: ClipStore) async -> NSImage? {
        if let ready = cached(clip) { return ready }
        guard let data = store.imageData(clip) else { return nil }
        let small = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96,
            ] as CFDictionary)
        }.value
        guard let small else { return nil }
        let image = NSImage(cgImage: small, size: .zero)
        cache.setObject(image, forKey: clip.id as NSUUID)
        return image
    }
}
