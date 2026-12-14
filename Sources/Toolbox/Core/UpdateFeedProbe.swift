import Foundation

/// Reads what a Sparkle appcast advertises without starting a Sparkle update session.
///
/// `UpdatePromptRevalidator` uses it to learn whether a newer release shipped while an
/// "update found" prompt was waiting for an answer, and the release self-tests use
/// `items(inAppcast:)` to guard the one-item invariant of `releases/appcast.xml`.
enum UpdateFeedProbe {
    /// One `<item>` of an appcast, reduced to the fields Toolbox reasons about.
    struct Item: Equatable, Sendable {
        /// `sparkle:version` (the bundle version Sparkle compares against).
        var version: String?
        /// `sparkle:shortVersionString` (the version shown to users).
        var shortVersion: String?
        /// The full-update archive URL from the item's top-level `<enclosure>`.
        var enclosureURL: String?
        /// Number of `<enclosure>` entries inside `<sparkle:deltas>`.
        var deltaCount = 0

        /// The version users see, resolved the way `SUAppcastItem.displayVersionString` does.
        var displayVersion: String? { shortVersion ?? version }
    }

    /// Parses every `<item>` in an appcast. Returns nil when the data is not well-formed XML.
    /// Reads both the element form (`<sparkle:version>`) and the legacy enclosure-attribute form.
    static func items(inAppcast data: Data) -> [Item]? {
        let collector = AppcastItemCollector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        guard parser.parse() else { return nil }
        return collector.items
    }

    /// The highest display version advertised by the appcast, or nil when none can be read.
    static func latestVersion(inAppcast data: Data) -> String? {
        guard let items = items(inAppcast: data) else { return nil }
        var best: String?
        for candidate in items.compactMap(\.displayVersion) {
            if let current = best, !UpdateManager.isNewerVersion(candidate, than: current) { continue }
            best = candidate
        }
        return best
    }

    /// Downloads the feed (bypassing local and proxy caches where they honor it) and reports its
    /// latest version on the main actor. Any network, HTTP, or parse failure reports nil.
    static func fetchLatestVersion(
        feedURL: URL,
        timeout: TimeInterval = 8,
        completion: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let version = (200..<300).contains(status) ? data.flatMap { latestVersion(inAppcast: $0) } : nil
            Task { @MainActor in completion(version) }
        }
        task.resume()
    }
}

/// `XMLParserDelegate` that collects `UpdateFeedProbe.Item`s. Namespace processing stays off,
/// so Sparkle elements arrive with their `sparkle:` prefix.
private final class AppcastItemCollector: NSObject, XMLParserDelegate {
    private(set) var items: [UpdateFeedProbe.Item] = []
    private var current: UpdateFeedProbe.Item?
    private var text = ""
    private var insideDeltas = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        text = ""
        switch elementName {
        case "item":
            current = UpdateFeedProbe.Item()
            insideDeltas = false
        case "sparkle:deltas":
            insideDeltas = true
        case "enclosure":
            guard current != nil else { return }
            if insideDeltas {
                current?.deltaCount += 1
                return
            }
            current?.enclosureURL = attributeDict["url"]
            if current?.version == nil {
                current?.version = attributeDict["sparkle:version"]
            }
            if current?.shortVersion == nil {
                current?.shortVersion = attributeDict["sparkle:shortVersionString"]
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        switch elementName {
        case "sparkle:version" where current != nil && !value.isEmpty:
            current?.version = value
        case "sparkle:shortVersionString" where current != nil && !value.isEmpty:
            current?.shortVersion = value
        case "sparkle:deltas":
            insideDeltas = false
        case "item":
            if let current { items.append(current) }
            current = nil
        default:
            break
        }
    }
}
