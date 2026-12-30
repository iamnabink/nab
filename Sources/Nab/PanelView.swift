import AppKit
import NabCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var preferences: Preferences
    var choose: () -> Void
    var enableClipboard: () -> Void
    var solidBackground = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(width: PanelController.size.width, height: PanelController.size.height)
        .background { if solidBackground { Color(nsColor: .windowBackgroundColor) } else { Backdrop() } }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.12)))
        .onChange(of: model.opened) { typing = true }
        .onAppear { typing = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: model.mode == .folders ? "folder" : "clipboard")
                .font(.system(size: 20)).foregroundStyle(.secondary).frame(width: 26)
            TextField(model.mode == .folders ? "Folder name or path" : "Search copied items", text: $model.query)
                .textFieldStyle(.plain).font(.system(size: 22)).focused($typing)
            Picker("Mode", selection: $model.mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().focusable(false)
        }
        .padding(.horizontal, 18).frame(height: 60)
    }

    @ViewBuilder private var content: some View {
        if model.needsClipboardConsent {
            VStack(spacing: 10) {
                Text("Keep a history of what you copy?").font(.headline)
                Text("What you copy is encrypted and saved only on this Mac. Items that apps mark as private, such as passwords, are skipped. macOS may ask you to allow this.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 400)
                Button("Turn On History", action: enableClipboard).controlSize(.large).padding(.top, 4)
            }
        } else if model.count == 0 {
            Text(emptyMessage).foregroundStyle(.secondary)
        } else if model.mode == .folders {
            list(model.folders.indices, id: { model.folders[$0].path }) { FolderRow(folder: model.folders[$0]) }
        } else {
            HStack(spacing: 0) {
                list(model.clips.indices, id: { model.clips[$0].id.uuidString }) {
                    ClipRow(clip: model.clips[$0])
                }
                .frame(width: 300)
                Divider()
                if let clip = model.clip { ClipPreview(clip: clip, store: model.clipStore) }
            }
        }
    }

    private var emptyMessage: String {
        if model.mode == .clipboard, !model.clipStore.available { return "Nab can't open its key in your keychain, so history is off." }
        if model.mode == .clipboard { return model.query.isEmpty ? "Copy something and it shows up here." : "No copied items match." }
        if model.query.isEmpty { return "Type a folder name. Folders you open show up here." }
        return model.indexing ? "Still looking through your folders…" : "No folder matches."
    }

    private func list<Row: View>(
        _ indices: Range<Int>, id: @escaping (Int) -> String, @ViewBuilder row: @escaping (Int) -> Row
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(indices.map { (index: $0, id: id($0)) }, id: \.id) { item in
                        row(item.index)
                            .padding(.horizontal, 10).frame(height: 44).frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                item.index == model.selection ? Color.accentColor.opacity(0.22) : .clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture { model.selection = item.index; choose() }
                            .accessibilityAddTraits(item.index == model.selection ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(8)
            }
            .onChange(of: model.selection) { _, selected in
                if indices.contains(selected) { proxy.scrollTo(id(selected)) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if model.mode == .folders {
                hint("↩", "Open in Terminal"); hint("⌘↩", "Show in Finder")
            } else if model.needsClipboardConsent {
                hint("↩", "Turn On History")
            } else {
                hint("↩", preferences.pasteDirectly ? "Paste" : "Copy"); if let clip = model.clip {
                    if clip.plainText != nil { hint("⇧↩", clip.kind == .image ? "Text in Image" : "Plain Text") }
                    hint("⌘P", clip.pinned ? "Unpin" : "Pin"); hint("⌘⌫", "Delete")
                }
            }
            hint("⇥", model.mode == .folders ? "Clipboard" : "Folders")
            Spacer()
            if model.mode == .folders, model.indexing { Text("Updating folders…") }
            if model.mode == .clipboard, !preferences.clipboardOn, !model.needsClipboardConsent { Text("History paused") }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 18).frame(height: 36)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) { Text(key).foregroundStyle(.primary); Text(label) }
    }
}

private struct FolderRow: View {
    let folder: Folder
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill").font(.system(size: 18)).foregroundStyle(Color.accentColor).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(((folder.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
    }
}

private struct ClipRow: View {
    let clip: Clip
    var body: some View {
        HStack(spacing: 10) {
            Group {
                if clip.kind == .color, let color = ColorValue(clip.text) {
                    Swatch(color: color, radius: 4).frame(width: 18, height: 18)
                } else {
                    Image(systemName: icon).foregroundStyle(.secondary)
                }
            }
            .frame(width: 22)
            Text(clip.text.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " "))
                .font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 0)
            if clip.pinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary).accessibilityLabel("Pinned")
            }
        }
    }

    private var icon: String {
        switch clip.kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .email: "envelope"
        case .color: "paintpalette"
        case .image: "photo"
        case .file: clip.files.count > 1 ? "doc.on.doc" : "doc"
        }
    }
}

private struct Swatch: View {
    let color: ColorValue
    let radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.primary.opacity(0.2)))
    }
}

private struct ClipPreview: View {
    let clip: Clip
    let store: ClipStore
    @State private var picture: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch clip.kind {
            case .image:
                Group { if let picture { Image(nsImage: picture).resizable().scaledToFit() } else { Color.clear } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .color:
                if let color = ColorValue(clip.text) { Swatch(color: color, radius: 10).frame(height: 160) }
                Text(clip.text).font(.system(size: 15, design: .monospaced))
                Spacer()
            case .file:
                ScrollView { files }
            case .text, .link, .email:
                ScrollView {
                    Text(clip.text.prefix(5000)).font(.system(size: 13, design: clip.kind == .text ? .monospaced : .default))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text("Copied \(clip.date.formatted(.relative(presentation: .named)))")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: clip.id) { picture = store.imageData(clip).flatMap(NSImage.init(data:)) }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(clip.files.prefix(50), id: \.self) { path in
                let missing = ClipboardWatcher.isMissing(path)
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).opacity(missing ? 0.4 : 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(missing ? "Moved or deleted" : ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 12)).foregroundStyle(missing ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            if clip.files.count > 50 { Text("and \(clip.files.count - 50) more").foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
