<p align="center"><img src="docs/icon.png" width="128" alt="Pin Up icon"></p>
<h1 align="center">Pin Up</h1>
<p align="center">Your folders, apps and websites, one click away in the Mac menu bar.</p>

![The Pin Up panel, with pinned folders, apps and websites on the left and the files in a folder beside them](docs/browse.png)

Pin Up is a small macOS app for getting to the things you use all the time without digging through Finder. Click the pin in the menu bar, hover over a file, and its preview appears right in the panel.

It's built with Swift, SwiftUI and AppKit, and has no third-party dependencies.

- [Features](#features)
- [Install](#install)
- [Using Pin Up](#using-pin-up)
- [Privacy](#privacy)
- [Build it yourself](#build-it-yourself)
- [How the code is organized](#how-the-code-is-organized)

## Features

### Folders with instant previews

Pin the folders you use most. Hover over one to see what's inside: subfolders first, then files with the newest at the top, so whatever you just saved is easy to find. Hover over a file to see it in Quick Look, without opening another window.

### Search

Start typing as soon as the panel opens. Pin Up searches the names of everything inside your pinned folders, along with your pinned apps and websites. Press Return to open the top result.

![Searching for "pasta" finds files in two different folders](docs/search.png)

Search skips hidden files and folders that are usually clutter, such as `node_modules`, `build` and `DerivedData`.

### Websites

Type an address like `youtube.com` and Pin Up finds the site's name and icon for you. Sites open in your default browser.

![Adding a website in the sidebar, below YouTube, GitHub and Wikipedia](docs/websites.png)

### Apps

Pin your favorite apps and launch them with one click.

## Install

Pin Up needs **macOS 26 or later**, on Apple silicon or Intel.

1. Open `Pin Up.dmg` and drag **Pin Up** onto the **Applications** folder.
2. Open **Pin Up** from your Applications folder.
3. The first time, macOS will say it can't verify the app, because it isn't registered with Apple. Click **Done**, then go to **System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway**.

The panel opens by itself the first time. After that, look for the pin in the menu bar. If the icon is hidden, for example by the notch, opening Pin Up again also shows the panel.

## Using Pin Up

| To do this | Do this |
| --- | --- |
| Pin a folder, app or website | Click **+** |
| Preview a file | Hover over it |
| Open a file, or go into a folder | Click it |
| Show a file or folder in Finder | ⌘-click it in the list |
| Unpin something | Right-click it in the sidebar |
| Rename a website, or refresh its icon | Right-click it in the sidebar |
| Change settings, or quit | Click the gear |

### Keyboard

| Key | Action |
| --- | --- |
| ↑ ↓ | Move through the list |
| → ← | Go into a folder, or back (when not searching) |
| Return | Open the selected item |
| ⌘ Return | Show the selected file or folder in Finder |
| Esc | Clear the search, or close the panel |

### Settings

Click the gear to find these:

- **Open Websites In:** a new tab or a new window.
  - New Window works with Safari, Chrome, Edge, Brave, Vivaldi, Opera, Chromium and Firefox. Other browsers open the site their usual way.
  - With Safari, macOS asks once for permission to let Pin Up control it. If you say no, sites still open, just not in a new window.
  - New Tab follows your browser's own settings for links from other apps.
- **Open at Login:** start Pin Up when you log in.

## Privacy

Pin Up has no accounts, analytics or tracking. Your pins stay on your Mac. It only goes online when you add a website or refresh its icon, and then it contacts that website to get the name and icon.

## Build it yourself

You'll need Xcode 26 or later.

```bash
git clone https://github.com/colesimons22/PinUp.git
cd PinUp
./build.sh
```

| Command | What it does |
| --- | --- |
| `./build.sh` | Builds Pin Up, installs it in `~/Applications` and starts it |
| `./build.sh package` | Makes `dist/Pin Up.dmg`, ready to share |
| `./build.sh classic` | Installs the original version: a simple menu of cascading folders, without search, apps or websites |

## How the code is organized

| File | What it does |
| --- | --- |
| `main.swift` | Starts the app |
| `Panel.swift` | The menu bar icon, the glass panel and keyboard handling |
| `Views.swift` | The interface |
| `Library.swift` | Pins, reading folders, search and selection |
| `Websites.swift` | Website names and icons, and opening sites in the browser |
| `make-icon.swift` | Draws the app icon |
| `classic/main.swift` | The whole classic version |
