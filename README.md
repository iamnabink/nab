<img src="docs/icon.png" width="96" alt="">

# Nab: clipboard manager and folder launcher for Mac

**A free, open source alternative to Raycast, Alfred, Paste and Maccy for two everyday jobs: clipboard history and opening folders.** It's a small native macOS menu bar app, written in Swift, with no account and no network requests.

![Copying a line of text, finding it in Nab and pasting it into a note](docs/demo.gif)

- **Clipboard history:** search the text, links, emails, colors, images and files you copied earlier, then paste one straight into the app you're using, or copy just part of it.
- **Folder search:** type part of a folder's name and open it in Terminal or Finder.
- **Private:** history is encrypted and stays on your Mac.
- **Text in images:** find a screenshot by the words in it, and copy them out.

Nab covers just those parts of Raycast and Alfred. It doesn't launch apps, run extensions or manage windows.

![Searching for folders named shop](docs/folders.png)

![Clipboard history with a preview of the selected item](docs/clipboard.png)

The panel uses Liquid Glass on macOS 26 and later, and a blurred background on macOS 14 and 15.

## Shortcuts

| Keys | What they do |
|---|---|
| Control + Option + Space | Open folder search |
| Command + Shift + C | Open clipboard history |
| Tab | Switch between the two |
| Return | Open the folder in Terminal or Finder, or paste the item |
| Command + Return | Open the folder in the other app |
| Shift + Return | Paste without formatting, or paste the text inside an image |
| Command + C | Copy the text you selected in the preview, or the whole item, without pasting |
| Command + P | Pin or unpin the selected clipboard item |
| Command + X or Command + Delete | Delete the selected clipboard item, or remove the selected folder from the list of folders you opened |
| Escape | Close |

Folders open in Terminal unless you pick Finder with the switch at the top of the panel. Nab remembers your choice.

You can change the first two in Settings, from the menu bar icon. Some apps, including Chrome and Finder, use Command + Shift + C themselves; Nab takes it over while it's running.

## Clipboard

- Search finds words inside images too, such as screenshots. The text is read on your Mac.
- Type a kind, such as `image`, `color` or `file`, to see just those.
- Click an item to see it in the preview, or double-click it to paste it.
- To copy part of an item, drag over the text in the preview or double-click a word, then press Command + C. It's saved as its own item.
- Copied files are remembered by location, so they stop working if you move or delete the original.
- Right-click an item to pin or delete it.
- Pinned items stay at the top and are never dropped.

## Folder search

- Use several words to narrow by path: `work mobile` finds a `mobile` folder somewhere inside `Work`.
- Use initials: `sm` finds `shop-mobile`.
- Type a path, such as `~/Work/`, to browse it.
- Folders you open often move up the list.
- Before you type, the list shows folders you opened. Right-click one to remove it from the list. The folder itself isn't touched, and search still finds it.

Nab leaves out Library, hidden folders, and the contents of dependency and build folders such as `node_modules`.
macOS also hides what's inside Desktop, Documents and Downloads until you turn those on in Settings.

## Install

1. Download the zip from the [latest release](https://github.com/iamnabink/nab/releases/latest) and open it.
2. Move Nab to your Applications folder and open it. It shows up in the menu bar, not the Dock.

From then on, Nab opens by itself when you log in. To stop that, turn off Open Nab at login in Settings.

It's signed and notarized by Apple, and runs on macOS 14 or later on Apple silicon and Intel Macs.

### Update

Nab doesn't check for updates, because it makes no network requests. To update, quit Nab from its menu bar icon, download the latest zip and replace Nab in your Applications folder. Your history and settings are kept.

### Build it yourself

You need Xcode 16 or later. Liquid Glass needs Xcode 26 or later.

```bash
git clone https://github.com/iamnabink/nab.git
cd nab
scripts/build-app.sh
cp -R dist/Nab.app /Applications/
open /Applications/Nab.app
```

## Privacy

- Nab makes no network requests and collects nothing.
- Clipboard history is off until you turn it on. You can pause or clear it at any time.
- It keeps your last 1,000 items, plus any you pin, with no time limit. You can set one in Settings. From the menu bar icon you can clear items older than 24 hours, 1 week, 1 month, 3 months or 1 year, or everything. They're in `~/Library/Application Support/Nab`, encrypted with a key kept in your login keychain.
- It skips items that apps mark as private, as many password managers do. A password copied from an app that doesn't mark it will be saved.

Nab pastes the item you pick straight into the app you're using, which needs your permission. Without it, or with pasting turned off in Settings, Nab only copies the item.

To allow it, open clipboard history and click Allow Pasting, then add or turn on Nab in System Settings > Privacy & Security. The page is called System & App Protection Override on macOS 27.3 and later, Device Control and Data Access on 27.0 to 27.2, and Accessibility before that. On 27.3 and later, macOS also asks whether Nab may control only the apps you choose or your whole Mac.

## Develop

```bash
swift test
```

Search, history and storage are in `Sources/NabCore`. The app itself is in `Sources/Nab`.
To redraw the screenshots with sample content, run `dist/Nab.app/Contents/MacOS/Nab --snapshot docs`.

## License

[MIT](LICENSE)

---

Made with ❤️ by Nabraj Khadka · [GitHub](https://github.com/iamnabink) · [nabrajkhadka.com.np](https://www.nabrajkhadka.com.np)
