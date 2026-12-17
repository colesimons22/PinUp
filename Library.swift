import AppKit
import Observation
import ServiceManagement

/// The folders, apps and websites the user has pinned, saved between launches.
enum Pins {
    private static let key = "pinnedFolders"
    private static let appsKey = "pinnedApps"

    private static let sitesKey = "pinnedSites"

    static var sites: [Site] {
        get {
            UserDefaults.standard.data(forKey: sitesKey)
                .flatMap { try? JSONDecoder().decode([Site].self, from: $0) } ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: sitesKey) }
    }

    static var apps: [URL] {
        get { (UserDefaults.standard.stringArray(forKey: appsKey) ?? []).map { URL(fileURLWithPath: $0) } }
        set { UserDefaults.standard.set(newValue.map(\.path), forKey: appsKey) }
    }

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

/// One row in a list: a file or folder, or a pinned app or website found by searching.
struct Entry: Identifiable, Hashable, Sendable {
    enum Kind { case file, folder, app, site }

    let url: URL
    let name: String
    let kind: Kind
    let modified: Date?
    /// Where a search result lives, e.g. "Developer/PinUp". Empty when browsing.
    var location = ""

    var id: String { kind == .site ? url.absoluteString : url.path }
    var isFolder: Bool { kind == .folder }
    /// Apps and websites the user pinned, rather than something inside a pinned folder.
    var isPinnedItem: Bool { kind == .app || kind == .site }

    static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]

    init(_ url: URL, location: String = "") {
        let values = try? url.resourceValues(forKeys: Entry.keys)
        self.url = url
        self.location = location
        name = url.lastPathComponent
        kind = values?.isDirectory == true && values?.isPackage != true ? .folder : .file
        modified = values?.contentModificationDate
    }

    init(app: URL) {
        url = app
        name = app.appName
        kind = .app
        modified = nil
        location = "App"
    }

    init(site: Site) {
        url = site.url
        name = site.name
        kind = .site
        modified = nil
        location = Site.bareHost(site.url)
    }
}

extension URL {
    /// "Spotify" rather than "Spotify.app".
    var appName: String { deletingPathExtension().lastPathComponent }
}

/// Reading folders and searching. None of this touches the interface.
enum Disk {
    /// Folders first by name, then files with the newest first. Nil if the folder can't be read.
    static func contents(of folder: URL) -> [Entry]? {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(Entry.keys), options: .skipsHiddenFiles)
        else { return nil }
        let entries = urls.map { Entry($0) }
        let folders = entries.filter(\.isFolder)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let files = entries.filter { !$0.isFolder }
            .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        return folders + files
    }

    /// Generated folders that would bury real results.
    private static let skipped: Set<String> = [
        "node_modules", "build", "DerivedData", "Pods", "__pycache__", "venv", "Library",
    ]
    private static let limit = 50_000

    /// Lists everything inside the pinned folders, for searching.
    static func index(_ pins: [URL]) -> [Entry] {
        var found: [Entry] = []
        var seen: Set<String> = []
        for pin in pins {
            guard let walker = FileManager.default.enumerator(
                at: pin, includingPropertiesForKeys: Array(Entry.keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            let root = pin.deletingLastPathComponent().path
            while let url = walker.nextObject() as? URL {
                if Task.isCancelled || found.count >= limit { return found }
                let parent = url.deletingLastPathComponent().path
                let location = parent.hasPrefix(root)
                    ? String(parent.dropFirst(root.count)).trimmingCharacters(in: ["/"]) : parent
                let entry = Entry(url, location: location)
                if entry.isFolder, skipped.contains(entry.name) {
                    walker.skipDescendants()
                } else if seen.insert(entry.id).inserted {
                    found.append(entry)
                }
            }
        }
        return found
    }

    /// Every word must appear in the name or location. Pinned apps and websites rank first, then name matches, then newest.
    static func search(_ query: String, in index: [Entry]) -> [Entry] {
        let words = query.split(separator: " ").map(String.init)
        guard let first = words.first else { return [] }
        var ranked: [(entry: Entry, rank: Int)] = []
        for entry in index {
            if Task.isCancelled { return [] }
            let name = entry.name
            func inName(_ word: String) -> Bool { name.range(of: word, options: .caseInsensitive) != nil }
            guard words.allSatisfy({
                inName($0) || entry.location.range(of: $0, options: .caseInsensitive) != nil
            }) else { continue }
            let starts = name.range(of: first, options: [.caseInsensitive, .anchored]) != nil
            let rank = entry.isPinnedItem ? -1 : words.allSatisfy(inName) ? (starts ? 0 : 1) : 2
            ranked.append((entry, rank))
        }
        ranked.sort {
            $0.rank != $1.rank ? $0.rank < $1.rank
                : ($0.entry.modified ?? .distantPast) > ($1.entry.modified ?? .distantPast)
        }
        return ranked.prefix(100).map(\.entry)
    }
}

/// The text field in the sidebar for adding a website, or renaming one.
enum SiteEdit: Equatable { case add, rename(Site) }

/// What the panel is showing.
@MainActor @Observable
final class Library {
    private(set) var pins = Pins.all
    private(set) var apps = Pins.apps
    private(set) var sites = Pins.sites
    private(set) var siteIcons: [String: NSImage] = [:]
    var siteEdit: SiteEdit?
    private(set) var pin: URL?
    private(set) var folder: URL?
    private(set) var canRead = true
    private(set) var selection: Entry?
    private(set) var preview: URL?
    private(set) var isIndexing = false
    private(set) var openCount = 0
    /// Set only when the keyboard moves the selection, so the list scrolls to follow it.
    private(set) var scrollTarget: String?
    var query = "" { didSet { if query != oldValue { runSearch() } } }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    var shown: [Entry] { isSearching ? results : entries }
    var canGoBack: Bool { folder != nil && folder?.path != pin?.path }

    @ObservationIgnored var closePanel: () -> Void = {}
    @ObservationIgnored var chooseFolders: () -> Void = {}
    @ObservationIgnored var chooseApps: () -> Void = {}

    private var entries: [Entry] = []
    private var results: [Entry] = []
    @ObservationIgnored private var index: [Entry] = []
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var mouseAtLastKey: NSPoint?

    // MARK: Opening and closing

    func panelDidOpen() {
        openCount += 1
        siteEdit = nil
        for site in sites where siteIcons[site.id] == nil {
            siteIcons[site.id] = NSImage(contentsOf: site.iconFile)
        }
        query = ""
        let current = folder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        if let start = current ?? pin ?? pins.first { show(start) }
        rebuildIndex()
    }

    func panelDidClose() {
        for task in [indexTask, searchTask, previewTask, hoverTask] { task?.cancel() }
        isIndexing = false
        select(nil)
    }

    // MARK: Moving around

    func openPin(_ url: URL) {
        hoverTask?.cancel()
        query = ""
        pin = url
        show(url)
    }

    /// Waits a moment, so crossing the sidebar on the way elsewhere changes nothing.
    func hoverPin(_ url: URL, _ inside: Bool) {
        hoverTask?.cancel()
        guard inside, !isSearching, url.path != pin?.path else { return }
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { openPin(url) }
        }
    }

    func goBack() {
        guard canGoBack, let child = folder else { return }
        show(child.deletingLastPathComponent())
        if let entry = entries.first(where: { $0.url.path == child.path }) {
            select(entry)
            scrollTarget = entry.id
        }
    }

    func activate(_ entry: Entry, inFinder: Bool = false) {
        if entry.kind == .site {
            openSite(entry.url)
        } else if inFinder {
            reveal(entry.url)
        } else if entry.isFolder {
            if isSearching, let home = pins.first(where: { entry.url.path.hasPrefix($0.path + "/") }) { pin = home }
            query = ""
            show(entry.url)
        } else {
            open(entry.url)
        }
    }

    func open(_ url: URL) {
        closePanel()
        NSWorkspace.shared.open(url)
    }

    func openSite(_ url: URL) {
        closePanel()
        Browser.open(url)
    }

    func reveal(_ url: URL) {
        closePanel()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func show(_ url: URL) {
        if pin == nil { pin = pins.first }
        folder = url
        let contents = Disk.contents(of: url)
        canRead = contents != nil
        entries = contents ?? []
        select(nil)
    }

    // MARK: Selecting and previewing

    func hover(_ entry: Entry) {
        // When the keyboard scrolls the list, rows slide under a still mouse. Ignore those.
        if mouseAtLastKey == NSEvent.mouseLocation { return }
        mouseAtLastKey = nil
        select(entry)
    }

    func moveSelection(by step: Int) {
        let list = shown
        guard !list.isEmpty else { return }
        mouseAtLastKey = NSEvent.mouseLocation
        let current = selection.flatMap { chosen in list.firstIndex { $0.id == chosen.id } }
        let next = current.map { min(max($0 + step, 0), list.count - 1) } ?? (step > 0 ? 0 : list.count - 1)
        select(list[next])
        scrollTarget = list[next].id
    }

    private func select(_ entry: Entry?) {
        if entry == selection, entry != nil { return }
        selection = entry
        previewTask?.cancel()
        guard let entry, entry.kind != .site else {  // Quick Look can't show web pages
            preview = nil
            if entry == nil { scrollTarget = nil }
            return
        }
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { preview = entry.url }
        }
    }

    // MARK: Search

    private func rebuildIndex() {
        indexTask?.cancel()
        isIndexing = true
        let pins = pins
        indexTask = Task {
            let work = Task.detached(priority: .userInitiated) { Disk.index(pins) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            let appPaths = Set(apps.map(\.path))
            index = found.filter { !appPaths.contains($0.id) }
            isIndexing = false
            if isSearching { runSearch() }
        }
    }

    private func runSearch() {
        searchTask?.cancel()
        guard isSearching else {
            results = []
            select(nil)
            return
        }
        let query = query
        let index = apps.map { Entry(app: $0) } + sites.map { Entry(site: $0) } + index
        searchTask = Task {
            let work = Task.detached(priority: .userInitiated) { Disk.search(query, in: index) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            results = found
            select(found.first)  // so Return opens the best match
            scrollTarget = found.first?.id
        }
    }

    // MARK: Pins and settings

    func addPins(_ urls: [URL]) {
        pins += urls.filter { url in !pins.contains { $0.path == url.path } }
        Pins.all = pins
        if let url = urls.first { pin = url; folder = url }
    }

    func unpin(_ url: URL) {
        pins.removeAll { $0.path == url.path }
        Pins.all = pins
        if pin?.path == url.path {
            pin = pins.first
            folder = nil
            entries = []
            select(nil)
            if let pin { show(pin) }
        }
        rebuildIndex()
    }

    func addApps(_ urls: [URL]) {
        apps += urls.filter { url in !apps.contains { $0.path == url.path } }
        Pins.apps = apps
    }

    func unpinApp(_ url: URL) {
        apps.removeAll { $0.path == url.path }
        Pins.apps = apps
        rebuildIndex()
    }

    /// False if the text isn't a web address.
    func addSite(_ text: String) -> Bool {
        guard let url = Site.url(from: text) else { return false }
        siteEdit = nil
        guard !sites.contains(where: { $0.url == url }) else { return true }
        let site = Site(url: url)
        sites.append(site)
        Pins.sites = sites
        lookUp(site)
        return true
    }

    func renameSite(_ site: Site, to name: String) {
        siteEdit = nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let spot = sites.firstIndex(where: { $0.id == site.id }) else { return }
        sites[spot].name = name
        Pins.sites = sites
    }

    func unpinSite(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        Pins.sites = sites
        siteIcons[site.id] = nil
        try? FileManager.default.removeItem(at: site.iconFile)
    }

    /// Fills in the real name and icon once the website answers.
    func lookUp(_ site: Site) {
        Task {
            let (name, icon) = await SiteLookup.find(site.url)
            guard let spot = sites.firstIndex(where: { $0.id == site.id }) else { return }  // unpinned meanwhile
            if let name, sites[spot].name == Site.hostName(site.url) {  // keep a name the user chose
                sites[spot].name = name
                Pins.sites = sites
            }
            if let icon {
                siteIcons[site.id] = NSImage(data: icon)
                try? FileManager.default.createDirectory(
                    at: site.iconFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? icon.write(to: site.iconFile)
            }
        }
    }

    var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            closePanel()
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }
}
