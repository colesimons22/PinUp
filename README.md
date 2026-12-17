# PinBar

A small macOS menu bar app for getting to your files and apps without opening Finder. Click the pin, hover over a file, and its preview appears right in the panel.

Built with Swift, SwiftUI and AppKit, with no third-party dependencies.

## Features

- **Pinned folders:** hover over a folder to see what's inside. Subfolders come first, then files with the newest at the top.
- **Instant previews:** hover over a file to see it in Quick Look, inside the panel.
- **Pinned apps:** launch your favorite apps with one click.
- **Search:** start typing to search file and folder names across everything you've pinned.
- **Liquid Glass:** uses the native macOS glass effect.

## Requirements

- macOS 26 or later
- Xcode 26 or later, to build it

## Install

```bash
git clone https://github.com/colesimons22/PinBar.git
cd PinBar
./build.sh
```

This builds the app, installs it in `~/Applications`, and starts it. Look for the pin icon in the menu bar. Run `./build.sh` again after changing the code.

On first launch, PinBar pins `~/Developer` if that folder exists.

## Using it

| To do this | Do this |
| --- | --- |
| Preview a file | Hover over it |
| Open a file or go into a folder | Click it |
| Show something in Finder | ⌘-click it |
| Pin a folder or app | Click **+** |
| Unpin | Right-click it in the sidebar |
| Open at Login, or quit | Click the gear |

### Keyboard

| Key | Action |
| --- | --- |
| ↑ ↓ | Move through the list |
| → ← | Go into a folder, or back (when not searching) |
| Return | Open the selected item |
| ⌘ Return | Show the selected item in Finder |
| Esc | Clear the search, or close the panel |

Search skips hidden files and folders that are usually clutter, such as `node_modules`, `build` and `DerivedData`.

## Classic version

The original version, a simple menu with cascading folders, is still here. It doesn't include search or pinned apps.

```bash
./build.sh classic
```

Run `./build.sh` to switch back.

## Code

| File | What it does |
| --- | --- |
| `main.swift` | Starts the app |
| `Panel.swift` | The menu bar icon, the glass panel and keyboard handling |
| `Views.swift` | The interface |
| `Library.swift` | Pins, reading folders, search and selection |
| `classic/main.swift` | The whole classic version |
