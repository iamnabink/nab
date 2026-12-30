import AppKit
import SwiftUI

/// The preview's text view. Its own type, so the panel can tell it apart from the search field's editor.
final class PreviewTextView: NSTextView {
    /// Drops the selection when you go back to searching, so ⌘C only copies part of an item when that's what you see.
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { setSelectedRange(NSRange(location: 0, length: 0)) }
        return resigned
    }
}

/// Read-only text you can select with the mouse or keyboard.
struct PreviewText: NSViewRepresentable {
    let text: String
    let font: NSFont

    func makeNSView(context: Context) -> NSScrollView {
        let view = PreviewTextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.textColor = .labelColor
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.setAccessibilityLabel("Preview")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? PreviewTextView else { return }
        if view.font != font { view.font = font }
        // Setting the same text again would drop the selection.
        guard view.string != text else { return }
        view.string = text
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.scroll(.zero)
    }
}
