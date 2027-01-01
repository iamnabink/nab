import AppKit
import NabCore
import SwiftUI
import UniformTypeIdentifiers

private extension Color {
    /// The system's secondary grey picks up colour from the glass and gets hard to read.
    static let soft = Color.primary.opacity(0.72)
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var preferences: Preferences
    var choose: () -> Void
    var enableClipboard: () -> Void
    var allowPasting: () -> Void
    var pasteAllowed: () -> Bool = { Paster.allowed }
    @FocusState private var typing: Bool
    @Namespace private var modes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .frame(width: PanelController.size.width, height: PanelController.size.height)
        .onChange(of: model.opened) { typing = true }
        .onAppear { typing = true }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 21, weight: .medium)).foregroundStyle(Color.soft)
            TextField("Search", text: $model.query, prompt: Text(model.mode == .folders ? "Folder name or path" : "Search copied items").foregroundStyle(Color.primary.opacity(0.55)))
                .textFieldStyle(.plain).font(.system(size: 24)).focused($typing)
            if model.mode == .folders { appSwitch }
            modeSwitch
        }
        .padding(.leading, 24).padding(.trailing, 16).frame(height: 72)
    }

    /// Chooses the app folders open in.
    private var appSwitch: some View {
        HStack(spacing: 2) {
            ForEach(FolderApp.allCases, id: \.self) { app in
                let selected = preferences.folderApp == app
                Button { preferences.folderApp = app } label: {
                    Image(nsImage: Self.icon(app)).resizable().frame(width: 22, height: 22)
                        .opacity(selected ? 1 : 0.5).saturation(selected ? 1 : 0)
                        .frame(width: 36, height: 32)
                        .background {
                            if selected { Capsule().fill(.primary.opacity(0.14)).matchedGeometryEffect(id: "app", in: modes) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).focusable(false)
                .help("Open folders in \(app.rawValue)")
                .accessibilityLabel("Open folders in \(app.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4).background(.primary.opacity(0.06), in: Capsule())
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: preferences.folderApp)
    }

    private static func icon(_ app: FolderApp) -> NSImage {
        let location = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
        return location.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .application)
    }

    private var modeSwitch: some View {
        HStack(spacing: 2) {
            ForEach(Mode.allCases, id: \.self) { mode in
                let selected = model.mode == mode
                Button { model.mode = mode } label: {
                    Label(mode.rawValue, systemImage: mode == .folders ? "folder.fill" : "clipboard.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected ? Color.primary : Color.soft)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background {
                            if selected { Capsule().fill(.primary.opacity(0.14)).matchedGeometryEffect(id: "mode", in: modes) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).focusable(false)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4).background(.primary.opacity(0.06), in: Capsule())
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: model.mode)
    }

    @ViewBuilder private var content: some View {
        if model.needsClipboardConsent {
            VStack(spacing: 10) {
                Text("Keep a history of what you copy?").font(.headline)
                Text("What you copy is encrypted and saved only on this Mac. Items that apps mark as private, such as passwords, are skipped. macOS may ask you to allow this.")
                    .foregroundStyle(Color.soft).multilineTextAlignment(.center).frame(maxWidth: 400)
                Button("Turn On History", action: enableClipboard).controlSize(.large).padding(.top, 4)
            }
        } else if model.count == 0 {
            Text(emptyMessage).foregroundStyle(Color.soft)
        } else if model.mode == .folders {
            list(model.folders.indices, id: { model.folders[$0].path }) {
                FolderRow(folder: model.folders[$0])
            } menu: { index in
                if model.canRemoveFolders {
                    let folder = model.folders[index]
                    Button("Remove from List") { model.remove(folder) }
                }
            }
        } else {
            HStack(spacing: 0) {
                list(model.clips.indices, id: { model.clips[$0].id.uuidString }, doubleClick: true) {
                    ClipRow(clip: model.clips[$0], store: model.clipStore)
                } menu: { index in
                    let clip = model.clips[index]
                    Button(clip.pinned ? "Unpin" : "Pin") { model.togglePin(clip) }
                    Button("Delete", role: .destructive) { model.remove(clip) }
                }
                .frame(width: 320)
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

    /// With `doubleClick`, one click only selects, so you can look at the preview first.
    private func list<Row: View, Menu: View>(
        _ indices: Range<Int>, id: @escaping (Int) -> String, doubleClick: Bool = false,
        @ViewBuilder row: @escaping (Int) -> Row, @ViewBuilder menu: @escaping (Int) -> Menu
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(indices.map { (index: $0, id: id($0)) }, id: \.id) { item in
                        row(item.index)
                            .padding(.horizontal, 10).frame(height: 48).frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                item.index == model.selection ? Color.accentColor.opacity(0.3) : .clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .contentShape(Rectangle())
                            // Both run side by side, so selecting never waits to see if a second click follows.
                            .simultaneousGesture(TapGesture().onEnded {
                                model.selection = item.index
                                if !doubleClick { choose() }
                            })
                            .simultaneousGesture(TapGesture(count: 2).onEnded {
                                if doubleClick { model.selection = item.index; choose() }
                            })
                            .contextMenu { menu(item.index) }
                            .accessibilityAction { model.selection = item.index; choose() }
                            .accessibilityAddTraits(item.index == model.selection ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selection) { _, selected in
                if indices.contains(selected) { proxy.scrollTo(id(selected)) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if model.mode == .folders {
                hint("↩", "Open in \(preferences.folderApp.rawValue)"); hint("⌘↩", "Open in \(preferences.folderApp.other.rawValue)")
                if model.canRemoveFolders, model.folder != nil { hint("⌘X", "Remove") }
            } else if model.needsClipboardConsent {
                hint("↩", "Turn On History")
            } else {
                hint("↩", preferences.pasteDirectly && pasteAllowed() ? "Paste" : "Copy"); if let clip = model.clip {
                    if clip.plainText != nil { hint("⇧↩", clip.kind == .image ? "Text in Image" : "Plain Text") }
                    hint("⌘P", clip.pinned ? "Unpin" : "Pin"); hint("⌘X", "Delete")
                }
            }
            hint("⇥", model.mode == .folders ? "Clipboard" : "Folders")
            Spacer()
            if model.mode == .folders, model.indexing { Text("Updating folders…") }
            if model.mode == .clipboard, !preferences.clipboardOn, !model.needsClipboardConsent { Text("History paused") }
            if model.mode == .clipboard, !model.needsClipboardConsent, preferences.pasteDirectly, !pasteAllowed() {
                Button("Allow Pasting…", action: allowPasting).focusable(false)
                    .help("Lets Nab paste into the app you're using. Turn on Nab in Privacy & Security > \(Paster.permissionName).")
            }
            if !showsNotice {
                Text("Made with \(Image(systemName: "heart.fill")) by Nabraj Khadka").font(.system(size: 11)).lineLimit(1)
            }
        }
        .font(.system(size: 12)).foregroundStyle(Color.soft).padding(.horizontal, 24).frame(height: 48)
    }

    /// The footer's right side has something more useful to say than the credit.
    private var showsNotice: Bool {
        if model.mode == .folders { return model.indexing }
        return !model.needsClipboardConsent && (!preferences.clipboardOn || (preferences.pasteDirectly && !pasteAllowed()))
    }
}

@MainActor
private func hint(_ key: String, _ label: String) -> some View {
    HStack(spacing: 6) {
        Text(key).font(.system(size: 11, weight: .medium)).foregroundStyle(.primary)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20)
            .background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        Text(label)
    }
}

private struct FolderRow: View {
    private static let icon = NSWorkspace.shared.icon(for: .folder)
    let folder: Folder
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: Self.icon).resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(((folder.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 12)).foregroundStyle(Color.soft).lineLimit(1).truncationMode(.middle)
            }
        }
    }
}

private struct ClipRow: View {
    let clip: Clip
    let store: ClipStore
    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            tile.frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(clip.text.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " "))
                .font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 0)
            if clip.pinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Color.soft).accessibilityLabel("Pinned")
            }
        }
    }

    @ViewBuilder private var tile: some View {
        if clip.kind == .color, let color = ColorValue(clip.text) {
            Swatch(color: color, radius: 8)
        } else if clip.kind == .image, let picture = thumbnail ?? Thumbnails.cached(clip) {
            Image(nsImage: picture).resizable().scaledToFill()
        } else {
            tint.opacity(0.2)
                .overlay(Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint))
                .task(id: clip.id) { if clip.kind == .image { thumbnail = await Thumbnails.load(clip, from: store) } }
        }
    }

    private var tint: Color {
        switch clip.kind {
        case .link: .blue
        case .email: .teal
        case .file: .orange
        case .image: .green
        case .text, .color: .primary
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
                Group { if let picture { Image(nsImage: picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) } else { Color.clear } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .color:
                if let color = ColorValue(clip.text) { Swatch(color: color, radius: 10).frame(height: 160) }
                PreviewText(text: clip.text, font: .monospacedSystemFont(ofSize: 15, weight: .regular)).frame(height: 22)
                Spacer()
            case .file:
                ScrollView { files }
            case .text, .link, .email:
                PreviewText(text: clip.text, font: clip.kind == .text ? .monospacedSystemFont(ofSize: 13, weight: .regular) : .systemFont(ofSize: 13))
            }
            HStack {
                Text("Copied \(clip.date.formatted(.relative(presentation: .named)))")
                Spacer()
                hint("⌘C", "Copy")
            }
            .font(.system(size: 12)).foregroundStyle(Color.soft)
        }
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.trailing, 14).padding(.vertical, 4)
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
                            .font(.system(size: 12)).foregroundStyle(missing ? AnyShapeStyle(.red) : AnyShapeStyle(Color.soft))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            if clip.files.count > 50 { Text("and \(clip.files.count - 50) more").foregroundStyle(Color.soft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
