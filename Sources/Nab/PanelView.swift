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
                Text("Copied text and images are saved only on this Mac. Items that apps mark as private, such as passwords, are skipped. macOS may ask you to allow this.")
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
                    ClipRow(clip: model.clips[$0], image: model.clipStore.imageURL(model.clips[$0]))
                }
                .frame(width: 300)
                Divider()
                if let clip = model.clip { ClipPreview(clip: clip, image: model.clipStore.imageURL(clip)) }
            }
        }
    }

    private var emptyMessage: String {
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
                hint("↩", preferences.pasteDirectly ? "Paste" : "Copy"); hint("⌘⌫", "Delete")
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
    let image: URL?
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: ["text": "text.alignleft", "link": "link", "image": "photo"][clip.kind.rawValue]!)
                .foregroundStyle(.secondary).frame(width: 22)
            Text(clip.text.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " "))
                .font(.system(size: 13)).lineLimit(1)
        }
    }
}

private struct ClipPreview: View {
    let clip: Clip
    let image: URL?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let image, let picture = NSImage(contentsOf: image) {
                Image(nsImage: picture).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(clip.text.prefix(5000)).font(.system(size: 13, design: clip.kind == .text ? .monospaced : .default))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text("Copied \(clip.date.formatted(.relative(presentation: .named)))")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
