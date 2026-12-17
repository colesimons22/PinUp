import AppKit
import CryptoKit

/// A pinned website.
struct Site: Codable, Identifiable, Hashable, Sendable {
    var url: URL
    var name: String

    var id: String { url.absoluteString }

    init(url: URL) {
        self.url = url
        name = Site.hostName(url)
    }

    /// Where this site's icon is kept between launches.
    var iconFile: URL {
        let digest = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "Pin Up/Icons/\(digest).png")
    }

    /// Accepts what people actually type: "youtube.com", "www.youtube.com" or a full link.
    static func url(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.contains("://") { text = (text.hasPrefix("localhost") ? "http://" : "https://") + text }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme), parts.user == nil, let host = parts.host,
              host == "localhost" || host.split(separator: ".").count > 1 else { return nil }
        return parts.url
    }

    /// A name from the address alone: "https://www.youtube.com" gives "Youtube".
    static func hostName(_ url: URL) -> String {
        var labels = bareHost(url).split(separator: ".").map(String.init)
        // Skip prefixes like "en." and "m.", but not the "bt" in "bt.co.uk".
        if labels.count > 2, labels[0].count <= 2, labels[1].count > 3 { labels.removeFirst() }
        let label = labels.first ?? url.absoluteString
        return label.prefix(1).uppercased() + label.dropFirst()
    }

    static func bareHost(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Finds a website's name and icon by asking the site itself. No other service is involved.
enum SiteLookup {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        // Many sites only send their normal page to something that looks like a browser.
        config.httpAdditionalHeaders = ["User-Agent":
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"]
        return URLSession(configuration: config)
    }()

    /// Either part is nil if it couldn't be found.
    static func find(_ url: URL) async -> (name: String?, icon: Data?) {
        var name: String?
        var icons: [URL] = []
        if let (data, response) = try? await session.data(from: url),
           (response as? HTTPURLResponse)?.statusCode == 200 {
            let page = Page(html: String(decoding: data, as: UTF8.self), url: response.url ?? url)
            // Sent to another site, such as a sign-in page? Its name and icon would be wrong.
            // "notion.so" to "notion.com" is fine.
            if Site.hostName(page.url) == Site.hostName(url) {
                name = page.name(for: url)
                icons = page.icons
            }
        }
        if let fallback = URL(string: "/favicon.ico", relativeTo: url) { icons.append(fallback) }
        return (name, await bestIcon(icons))
    }

    /// The first sharp icon, or else the largest one found.
    private static func bestIcon(_ urls: [URL]) async -> Data? {
        var best: (data: Data, size: Int)?
        for url in urls.prefix(6) {
            guard let (data, response) = try? await session.data(from: url), data.count < 2_000_000,
                  (response as? HTTPURLResponse)?.statusCode ?? 200 == 200,
                  let image = NSImage(data: data), image.isValid, let png = png(image) else { continue }
            // Vector images report no pixels and are sharp at any size.
            let size = image.representations.map { $0.pixelsWide == 0 ? 128 : $0.pixelsWide }.max() ?? 0
            if size >= 48 { return png }
            if size > best?.size ?? 0 { best = (png, size) }
        }
        return best?.data
    }

    private static func png(_ image: NSImage) -> Data? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 128, pixelsHigh: 128, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: 128, height: 128))
        context.flushGraphics()
        if let backing = backing(for: bitmap) {
            context.compositingOperation = .destinationOver
            backing.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 128, height: 128)).fill()
            context.flushGraphics()
        }
        return bitmap.representation(using: .png, properties: [:])
    }

    /// A see-through icon that is nearly black or white would vanish in dark or light mode,
    /// so it gets a contrasting background.
    private static func backing(for bitmap: NSBitmapImageRep) -> NSColor? {
        var (clear, solid, brightness) = (0, 0, 0.0)
        for x in stride(from: 2, to: 128, by: 4) {
            for y in stride(from: 2, to: 128, by: 4) {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                if color.alphaComponent < 0.5 { clear += 1; continue }
                solid += 1
                brightness += 0.3 * color.redComponent + 0.59 * color.greenComponent + 0.11 * color.blueComponent
            }
        }
        guard solid > 0, clear > 100 else { return nil }
        let average = brightness / Double(solid)
        return average < 0.25 ? .white : average > 0.9 ? NSColor(white: 0.15, alpha: 1) : nil
    }

    /// The few parts of a web page that matter here.
    private struct Page {
        let url: URL
        let title: String?
        let siteName: String?
        let icons: [URL]

        init(html: String, url: URL) {
            self.url = url
            title = html.firstMatch(of: #/(?is)<title[^>]*>(.*?)</title>/#).flatMap { Page.clean(String($0.1)) }

            var names: [String: String] = [:]
            var found: [(url: URL, score: Int)] = []
            for tag in html.matches(of: #/(?i)<(?:meta|link)\s[^>]*>/#) {
                var attributes: [String: String] = [:]
                for match in tag.0.matches(of: #/([A-Za-z:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/#) {
                    attributes[match.1.lowercased()] = String(match.2 ?? match.3 ?? match.4 ?? "")
                }
                if let key = attributes["property"] ?? attributes["name"], let content = attributes["content"] {
                    names[key.lowercased()] = Page.clean(content)
                }
                let rel = (attributes["rel"] ?? "").lowercased().split(separator: " ")
                guard let href = attributes["href"].flatMap(Page.clean),
                      let link = URL(string: href, relativeTo: url)?.absoluteURL,
                      ["http", "https", "data"].contains(link.scheme) else { continue }
                if rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed") {
                    found.append((link, 1000))
                } else if rel.contains("icon") {
                    let size = attributes["sizes"]?.split(separator: "x").first.flatMap { Int($0) } ?? 16
                    found.append((link, link.pathExtension == "svg" ? 500 : size))
                }
            }
            siteName = names["og:site_name"] ?? names["application-name"] ?? names["apple-mobile-web-app-title"]
            icons = found.sorted { $0.score > $1.score }.map(\.url)
        }

        /// The site's name for a home page, or the page's own title for a deeper link.
        func name(for address: URL) -> String? {
            let parts = (title ?? "").split(separator: #/\s+[-|–—·•]\s+|:\s+/#).map(String.init)
            if address.path.count > 1 { return parts.first ?? siteName }
            if let siteName, siteName.count <= 30 { return siteName }
            // "Home | Example" on example.com: choose the part that matches the address.
            let host = Page.letters(Site.hostName(address))
            if let match = parts.first(where: { Page.letters($0) == host }) { return match }
            if let title, title.count <= 20 { return title }
            return nil
        }

        private static func letters(_ text: String) -> String {
            text.lowercased().filter { $0.isLetter || $0.isNumber }
        }

        /// Turns "&amp;" into "&" and tidies spacing.
        private static func clean(_ text: String) -> String? {
            let plain = CFXMLCreateStringByUnescapingEntities(nil, text as CFString, nil) as String? ?? text
            let tidy = plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return tidy.isEmpty ? nil : tidy
        }
    }
}

/// Opens websites in the default browser.
@MainActor
enum Browser {
    private static let newWindowKey = "openSitesInNewWindow"

    static var usesNewWindow: Bool {
        get { UserDefaults.standard.bool(forKey: newWindowKey) }
        set { UserDefaults.standard.set(newValue, forKey: newWindowKey) }
    }

    /// Browsers that accept "--new-window" when launched.
    private static let acceptsNewWindow: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
        "org.mozilla.firefox",
    ]

    static func open(_ url: URL) {
        guard usesNewWindow, let app = NSWorkspace.shared.urlForApplication(toOpen: url),
              let id = Bundle(url: app)?.bundleIdentifier else {
            NSWorkspace.shared.open(url)
            return
        }
        if id == "com.apple.Safari" {
            if !openSafariWindow(url) { NSWorkspace.shared.open(url) }
        } else if acceptsNewWindow.contains(id) {
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = ["--new-window", url.absoluteString]
            config.createsNewApplicationInstance = true  // hands the request to the running browser
            NSWorkspace.shared.openApplication(at: app, configuration: config)
        } else {
            NSWorkspace.shared.open(url)  // no known way to ask this browser for a window
        }
    }

    /// Safari only opens a new window by script. macOS asks the user to allow that the first time.
    private static func openSafariWindow(_ url: URL) -> Bool {
        var error: NSDictionary?
        NSAppleScript(source: safariScript(url))?.executeAndReturnError(&error)
        return error == nil
    }

    static func safariScript(_ url: URL) -> String {
        let address = url.absoluteString
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
            tell application id "com.apple.Safari"
                make new document with properties {URL:"\(address)"}
                activate
            end tell
            """
    }
}
