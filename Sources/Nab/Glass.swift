import AppKit
import SwiftUI

/// Puts the panel's content on Liquid Glass, or on a blurred background before macOS 26.
@MainActor
enum Glass {
    static let radius: CGFloat = 28

    static func surface<Content: View>(_ content: Content) -> NSView {
        let host = NSHostingView(rootView: content)
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = radius
            // Enough tint to keep text readable over a busy window.
            glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.5)
            glass.contentView = host
            return glass
        }
        #endif
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = mask
        host.autoresizingMask = [.width, .height]
        host.frame = blur.bounds
        blur.addSubview(host)
        return blur
    }

    private static var mask: NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
