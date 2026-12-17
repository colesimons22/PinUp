import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A borderless panel that can still take typing, without making PinBar the active app.
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(content: some View) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 920, height: 540),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false  // it draws a dark outline and halo around the glass
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let host = NSHostingView(rootView: content)
        host.sizingOptions = []  // the panel decides the size
        let glass = NSGlassEffectView()
        glass.cornerRadius = 24
        glass.contentView = host
        contentView = glass
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let library = Library()
    private var statusItem: NSStatusItem!
    private var panel: GlassPanel!
    private var monitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = statusItem.button!
        button.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "PinBar")
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: .leftMouseDown)

        panel = GlassPanel(content: PanelView(library: library))
        library.closePanel = { [weak self] in self?.close() }
        library.chooseFolders = { [weak self] in self?.chooseFolders() }
        library.chooseApps = { [weak self] in self?.chooseApps() }

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(otherAppActivated),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(close),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    @objc private func toggle() { panel.isVisible ? close() : open() }

    private func open() {
        guard let anchor = statusItem.button?.window, let screen = anchor.screen ?? .main else { return }
        let area = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let size = NSSize(width: min(920, area.width), height: min(540, area.height))
        let x = min(max(anchor.frame.midX - size.width / 2, area.minX), area.maxX - size.width)
        let y = min(anchor.frame.minY - 6, area.maxY) - size.height
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)

        library.panelDidOpen()
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { self.statusItem.button?.highlight(self.panel.isVisible) }

        // Clicks in other apps close the panel; keys drive the list.
        if let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown, handler: { [weak self] in self?.handleKey($0) ?? $0 }) {
            monitors.append(monitor)
        }
    }

    @objc private func close() {
        guard panel.isVisible else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel.orderOut(nil)
        statusItem.button?.highlight(false)
        library.panelDidClose()
    }

    @objc private func otherAppActivated(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app != .current { close() }
    }

    /// Returns nil for keys the panel used, so the search field doesn't see them too.
    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel else { return event }
        // Leave keys alone while composing text, e.g. Japanese input.
        if let text = panel.firstResponder as? NSTextView, text.hasMarkedText() { return event }
        return library.handle(key: event.keyCode, command: event.modifierFlags.contains(.command)) ? nil : event
    }

    private func chooseFolders() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        choose(with: picker) { library.addPins($0) }
    }

    private func chooseApps() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.application]
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        choose(with: picker) { library.addApps($0) }
    }

    private func choose(with picker: NSOpenPanel, pin: ([URL]) -> Void) {
        close()
        picker.allowsMultipleSelection = true
        picker.prompt = "Pin"
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK else { return }
        pin(picker.urls)
        open()
    }
}

extension Library {
    /// True if the key did something.
    func handle(key: UInt16, command: Bool) -> Bool {
        switch key {
        case 125: moveSelection(by: 1)
        case 126: moveSelection(by: -1)
        case 36, 76:
            guard let selection else { return false }
            activate(selection, inFinder: command)
        case 124:
            guard !isSearching, let selection, selection.isFolder else { return false }
            activate(selection)
        case 123:
            guard !isSearching, canGoBack else { return false }
            goBack()
        case 53:
            if isSearching { query = "" } else { closePanel() }
        default: return false
        }
        return true
    }
}
