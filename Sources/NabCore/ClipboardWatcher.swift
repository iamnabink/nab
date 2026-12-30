import AppKit

/// Checks the clipboard's change counter twice a second and saves new content that isn't marked private.
@MainActor
public final class ClipboardWatcher {
    public let store: ClipStore
    public var onChange: () -> Void = {}
    private let pasteboard: NSPasteboard
    private var seen = 0
    private var timer: Timer?
    private var recognizing = false
    private static let formatTypes: [NSPasteboard.PasteboardType] = [.rtf, .html]

    public init(store: ClipStore, pasteboard: NSPasteboard = .general) {
        self.store = store
        self.pasteboard = pasteboard
        seen = pasteboard.changeCount
    }

    /// True when macOS is set to stop Nab reading the clipboard.
    public var blocked: Bool {
        if #available(macOS 15.4, *) { return pasteboard.accessBehavior == .alwaysDeny }
        return false
    }

    public func setRunning(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        // Start from now: whatever was copied before history was on stays out of it.
        seen = pasteboard.changeCount
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        recognizeNext()
    }

    /// Puts a clip back on the clipboard. Returns false if there's nothing left to copy, such as a deleted file.
    @discardableResult
    public func copy(_ clip: Clip, plain: Bool = false) -> Bool {
        let item = NSPasteboardItem()
        var files: [NSURL] = []
        if plain, let text = clip.plainText {
            item.setString(text, forType: .string)
        } else if clip.kind == .image {
            guard let data = store.imageData(clip) else { return false }
            item.setData(data, forType: .png)
        } else if clip.kind == .file {
            files = clip.files.filter { !Self.isMissing($0) }.map { NSURL(fileURLWithPath: $0) }
            guard !files.isEmpty else { return false }
        } else {
            item.setString(clip.text, forType: .string)
            for (type, data) in store.formats(clip) { item.setData(data, forType: .init(type)) }
        }
        pasteboard.clearContents()
        let written = pasteboard.writeObjects(files.isEmpty ? [item] : files)
        seen = pasteboard.changeCount
        store.promote(clip.id)
        onChange()
        return written
    }

    /// Puts part of a clip on the clipboard. It joins the history like anything else you copy.
    public func copy(text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Only true when the file is really gone, not when macOS won't let Nab look at it.
    public nonisolated static func isMissing(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    func check() {
        guard pasteboard.changeCount != seen else { return }
        seen = pasteboard.changeCount
        guard !blocked, store.available else { return }
        switch PasteboardPolicy.decide(types: (pasteboard.types ?? []).map(\.rawValue)) {
        case .skip: return
        case .text:
            guard let text = pasteboard.string(forType: .string) else { return }
            var formats: [String: Data] = [:]
            for type in Self.formatTypes { formats[type.rawValue] = pasteboard.data(forType: type) }
            store.add(text: text, formats: formats)
        case .files:
            let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            store.add(files: (urls ?? []).map(\.path))
        case .image:
            guard let raw = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else { return }
            // Converting a big screenshot takes a moment, so keep it off the main thread.
            Task {
                let picture = await Task.detached(priority: .userInitiated) { Self.png(from: raw) }.value
                guard let picture else { return }
                store.add(png: picture.data, label: picture.label)
                onChange()
                recognizeNext()
            }
        }
        onChange()
    }

    private nonisolated static func png(from raw: Data) -> (data: Data, label: String)? {
        guard let bitmap = NSBitmapImageRep(data: raw),
              let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return (data, "Image \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
    }

    /// Reads text out of saved images, one at a time.
    private func recognizeNext() {
        guard !recognizing, let clip = store.clips.first(where: { $0.kind == .image && $0.recognized == nil }) else { return }
        guard let data = store.imageData(clip) else { return store.setRecognized(clip.id, "") }
        recognizing = true
        Task {
            let text = await Task.detached(priority: .utility) { TextRecognizer.text(in: data) }.value
            store.setRecognized(clip.id, text)
            recognizing = false
            onChange()
            recognizeNext()
        }
    }
}
