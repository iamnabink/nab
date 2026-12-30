import AppKit
import NabCore

/// Checks the clipboard's change counter twice a second and saves new content that isn't marked private.
@MainActor
final class ClipboardWatcher {
    let store: ClipStore
    var onChange: () -> Void = {}
    private let pasteboard = NSPasteboard.general
    private var seen = 0
    private var timer: Timer?

    init(store: ClipStore) { self.store = store }

    /// True when macOS is set to stop Nab reading the clipboard.
    var blocked: Bool {
        if #available(macOS 15.4, *) { return pasteboard.accessBehavior == .alwaysDeny }
        return false
    }

    func setRunning(_ on: Bool) {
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
    }

    func copy(_ clip: Clip) {
        if clip.kind == .image {
            guard let data = store.imageData(clip) else { return }
            pasteboard.clearContents()
            pasteboard.setData(data, forType: .png)
        } else {
            pasteboard.clearContents()
            pasteboard.setString(clip.text, forType: .string)
        }
        seen = pasteboard.changeCount
        store.promote(clip.id)
        onChange()
    }

    private func check() {
        guard pasteboard.changeCount != seen else { return }
        seen = pasteboard.changeCount
        guard !blocked else { return }
        switch PasteboardPolicy.decide(types: (pasteboard.types ?? []).map(\.rawValue)) {
        case .skip: return
        case .text:
            if let text = pasteboard.string(forType: .string) { store.add(text: text) }
        case .image:
            let raw = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
            guard let raw, let bitmap = NSBitmapImageRep(data: raw),
                  let png = bitmap.representation(using: .png, properties: [:]) else { return }
            store.add(png: png, label: "Image \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
        }
        onChange()
    }
}
