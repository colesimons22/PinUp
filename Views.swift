import QuickLookUI
import SwiftUI

struct PanelView: View {
    @Bindable var library: Library
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider().opacity(0.5)
            HStack(spacing: 0) {
                Sidebar(library: library).frame(width: 170)
                Divider().opacity(0.5)
                FileList(library: library).frame(width: 300)
                PreviewPane(library: library).padding([.trailing, .bottom], 12).padding(.top, 10)
            }
        }
        .onAppear { searchFocused = true }
        .onChange(of: library.openCount) { searchFocused = true }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search pinned folders and apps", text: $library.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if library.isSearching {
                Button("Clear search", systemImage: "xmark.circle.fill") { library.query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .font(.title3)
        .padding(.horizontal, 18)
        .frame(height: 50)
    }
}

private struct Sidebar: View {
    let library: Library

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    heading("Folders")
                    ForEach(library.pins, id: \.path) { pin in
                        Button { library.openPin(pin) } label: {
                            Label(pin.lastPathComponent, systemImage: "folder.fill")
                                .lineLimit(1).truncationMode(.middle)
                                .rowStyle(selected: !library.isSearching && pin.path == library.pin?.path)
                        }
                        .buttonStyle(.plain)
                        .onHover { library.hoverPin(pin, $0) }
                        .help(pin.path)
                        .contextMenu {
                            Button("Show in Finder") { library.reveal(pin) }
                            Button("Unpin") { library.unpin(pin) }
                        }
                    }
                    if !library.apps.isEmpty {
                        heading("Apps").padding(.top, 12)
                        ForEach(library.apps, id: \.path) { app in AppRow(library: library, app: app) }
                    }
                }
            }
            .scrollIndicators(.never)
            HStack {
                Menu("Pin something", systemImage: "plus") {
                    Button("Pin a Folder…") { library.chooseFolders() }
                    Button("Pin an App…") { library.chooseApps() }
                }
                .menuIndicator(.hidden).fixedSize()
                .help("Pin a folder or app")
                Spacer()
                Menu("Options", systemImage: "gearshape") {
                    Toggle("Open at Login", isOn: Binding(
                        get: { library.opensAtLogin }, set: { library.setOpensAtLogin($0) }))
                    Divider()
                    Button("Quit PinBar") { NSApp.terminate(nil) }
                }
                .menuIndicator(.hidden).fixedSize()
                .help("Options")
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.top, 6)
        }
        .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 14)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.bottom, 4)
    }
}

private struct AppRow: View {
    let library: Library
    let app: URL
    @State private var hovering = false

    var body: some View {
        Button { library.open(app) } label: {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                    .resizable().frame(width: 18, height: 18)
                Text(app.appName).lineLimit(1).truncationMode(.middle)
            }
            .rowStyle(selected: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open \(app.appName)")
        .contextMenu {
            Button("Show in Finder") { library.reveal(app) }
            Button("Unpin") { library.unpinApp(app) }
        }
    }
}

private struct FileList: View {
    let library: Library

    var body: some View {
        VStack(spacing: 4) {
            header
            if let message {
                Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        .padding(.horizontal, 8).padding(.top, 10)
    }

    private var header: some View {
        HStack(spacing: 6) {
            if library.isSearching {
                Text("Results")
            } else {
                if library.canGoBack {
                    Button("Back", systemImage: "chevron.left") { library.goBack() }.help("Back")
                }
                Text(library.folder?.lastPathComponent ?? "").lineLimit(1).truncationMode(.middle)
                Spacer()
                if let folder = library.folder {
                    Button("Open in Finder", systemImage: "arrow.up.forward.square") { library.open(folder) }
                        .foregroundStyle(.secondary).help("Open in Finder")
                }
            }
            if library.isSearching { Spacer() }
        }
        .font(.headline).labelStyle(.iconOnly).buttonStyle(.plain)
        .padding(.horizontal, 8).frame(height: 22)
    }

    private var message: String? {
        if library.pins.isEmpty, !library.isSearching { return "Pin a folder with the + button to get started." }
        guard library.shown.isEmpty else { return nil }
        if library.isSearching { return library.isIndexing ? "Searching…" : "No matches" }
        return library.canRead ? "This folder is empty" : "PinBar can’t read this folder"
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(library.shown) { entry in row(entry) }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)
            .onChange(of: library.scrollTarget) { _, target in
                if let target { scroller.scrollTo(target) }
            }
        }
        .id(library.isSearching ? "search" : library.folder?.path ?? "")  // start each folder at the top
    }

    private func row(_ entry: Entry) -> some View {
        Button {
            library.activate(entry, inFinder: NSEvent.modifierFlags.contains(.command))
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                    .resizable().frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.name).lineLimit(1).truncationMode(.middle)
                    if !entry.location.isEmpty {
                        Text(entry.location).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.head)
                    }
                }
                Spacer(minLength: 4)
                if entry.isFolder {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                } else if let modified = entry.modified {
                    Text(modified, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                        .font(.caption).foregroundStyle(.secondary).fixedSize()
                }
            }
            .rowStyle(selected: entry.id == library.selection?.id)
        }
        .buttonStyle(.plain)
        .onHover { if $0 { library.hover(entry) } }
        .contextMenu {
            Button("Open") { library.open(entry.url) }
            Button("Show in Finder") { library.reveal(entry.url) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url.path, forType: .string)
            }
        }
    }
}

private struct PreviewPane: View {
    let library: Library

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(0.05))
            QuickLook(url: library.preview).opacity(library.preview == nil ? 0 : 1)
            if library.preview == nil {
                VStack(spacing: 8) {
                    Image(systemName: "eye").font(.largeTitle).foregroundStyle(.tertiary)
                    Text("Hover over a file to preview it")
                    Text("Click to open  ·  ⌘-click to show in Finder").font(.caption)
                }
                .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// The system's Quick Look preview, embedded in the panel.
private struct QuickLook: NSViewRepresentable {
    let url: URL?

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.shouldCloseWithWindow = false  // the panel is reused
        view.autostarts = false  // don't play media just because the mouse passed over it
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if view.previewItem?.previewItemURL != url { view.previewItem = url as NSURL? }
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) { view.close() }
}

private extension View {
    func rowStyle(selected: Bool) -> some View {
        padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(selected ? 0.12 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
    }
}
