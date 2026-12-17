import AppKit
import QuickLookUI
import ServiceManagement

/// The folders the user has pinned, saved between launches.
enum Pins {
    private static let key = "pinnedFolders"

    static var all: [URL] {
        get {
            let saved = UserDefaults.standard.stringArray(forKey: key)
            // First launch: start with ~/Developer if it exists.
            let paths = saved ?? [NSHomeDirectory() + "/Developer"].filter(FileManager.default.fileExists)
            return paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        }
        set { UserDefaults.standard.set(newValue.map(\.path), forKey: key) }
    }
}

/// A submenu that reads its folder from disk only when it is about to open.
final class FolderMenu: NSMenu {
    let folder: URL
    let isPin: Bool

    init(folder: URL, isPin: Bool, delegate: NSMenuDelegate) {
        self.folder = folder
        self.isPin = isPin
        super.init(title: folder.lastPathComponent)
        self.delegate = delegate
    }

    required init(coder: NSCoder) { fatalError("not used") }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, @preconcurrency QLPreviewPanelDataSource {
    private var statusItem: NSStatusItem!
    private var previewURL: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pin Up")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    // MARK: Building menus

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let menu = menu as? FolderMenu { fill(menu) } else { fillRoot(menu) }
    }

    // Stops AppKit from reading every folder just to look for keyboard shortcuts.
    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent,
                              target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool { false }

    private func fillRoot(_ menu: NSMenu) {
        let pins = Pins.all
        for pin in pins { menu.addItem(folderItem(pin, isPin: true)) }
        if pins.isEmpty { menu.addItem(note("No pinned folders yet")) }

        menu.addItem(.separator())
        menu.addItem(action("Pin a Folder…", #selector(pinFolder)))
        let login = action("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(note("Click: preview   ⌥: open   ⌘: show in Finder"))
        menu.addItem(action("Quit Pin Up", #selector(quit)))
    }

    private func fill(_ menu: FolderMenu) {
        menu.addItem(action("Open in Finder", #selector(openFolder), menu.folder))
        if menu.isPin { menu.addItem(action("Unpin", #selector(unpin), menu.folder)) }
        menu.addItem(.separator())

        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(
                at: menu.folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        } catch {
            menu.addItem(note("Can’t read this folder"))
            return
        }

        var folders: [URL] = []
        var files: [(url: URL, modified: Date)] = []
        for url in contents {
            let values = try? url.resourceValues(forKeys: keys)
            if values?.isDirectory == true, values?.isPackage != true {
                folders.append(url)
            } else {
                files.append((url, values?.contentModificationDate ?? .distantPast))
            }
        }
        folders.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        files.sort { $0.modified > $1.modified }

        for folder in folders { menu.addItem(folderItem(folder, isPin: false)) }
        if !folders.isEmpty, !files.isEmpty { menu.addItem(.separator()) }
        for file in files {
            let item = action(file.url.lastPathComponent, #selector(openFile), file.url)
            item.image = icon(file.url)
            item.toolTip = "Modified " + file.modified.formatted(.relative(presentation: .named))
            menu.addItem(item)
        }
        if contents.isEmpty { menu.addItem(note("Empty")) }
    }

    private func folderItem(_ url: URL, isPin: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: url.lastPathComponent, action: nil, keyEquivalent: "")
        item.image = icon(url)
        item.submenu = FolderMenu(folder: url, isPin: isPin, delegate: self)
        return item
    }

    private func action(_ title: String, _ selector: Selector, _ url: URL? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.representedObject = url
        return item
    }

    private func note(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func icon(_ url: URL) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    // MARK: Actions

    @objc private func openFile(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else { return }
        let modifiers = NSApp.currentEvent?.modifierFlags ?? []
        if modifiers.contains(.command) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if modifiers.contains(.option) {
            NSWorkspace.shared.open(url)
        } else {
            preview(url)
        }
    }

    @objc private func openFolder(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func pinFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Pin"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        var pins = Pins.all
        for url in panel.urls where !pins.contains(where: { $0.path == url.path }) { pins.append(url) }
        Pins.all = pins
    }

    @objc private func unpin(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else { return }
        Pins.all = Pins.all.filter { $0.path != url.path }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Quick Look

    private func preview(_ url: URL) {
        previewURL = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.hidesOnDeactivate = false  // a menu bar app is rarely the active app
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.reloadData()
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURL == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewURL as NSURL?
    }
}

// The main thread is the main actor; this just tells the compiler so.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
