import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - App picking shared by feature pages (feature pages upgrade, S5)

/// An app the picker can offer: running, installed, or chosen in Finder.
struct ToolboxAppCandidate: Identifiable, Hashable, Sendable {
    var id: String { bundleIdentifier }
    let name: String
    let bundleIdentifier: String
    let appURL: URL?

    init(name: String, bundleIdentifier: String, appURL: URL?) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.appURL = appURL
    }

    /// Regular (Dock) apps that are running now, minus Toolbox, sorted by name.
    @MainActor
    static func runningRegularApps() -> [ToolboxAppCandidate] {
        let selfBundleID = Bundle.main.bundleIdentifier?.lowercased()
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .compactMap { app -> ToolboxAppCandidate? in
                guard app.activationPolicy == .regular,
                      let bid = app.bundleIdentifier,
                      bid.lowercased() != selfBundleID,
                      seen.insert(bid.lowercased()).inserted else { return nil }
                return ToolboxAppCandidate(name: app.localizedName ?? bid, bundleIdentifier: bid, appURL: app.bundleURL)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Display name and URL for an app bundle, or nil when it has no bundle ID.
    static func fromAppBundle(at url: URL) -> ToolboxAppCandidate? {
        guard let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return ToolboxAppCandidate(name: name, bundleIdentifier: bid, appURL: url)
    }

    /// Installed app for a bundle ID, if macOS knows one.
    static func installed(bundleIdentifier: String) -> ToolboxAppCandidate? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return nil
        }
        return fromAppBundle(at: url)
    }

    /// Apps in /Applications, /Applications/Utilities and /System/Applications, minus
    /// `excludedBundleID`, de-duplicated and sorted by name. Reads the disk: call off the
    /// main thread (see `ToolboxInstalledApps`).
    static func scanInstalledApps(excluding excludedBundleID: String?) -> [ToolboxAppCandidate] {
        let excluded = excludedBundleID?.lowercased()
        let searchDirs = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Applications")
        ]
        var seen = Set<String>()
        var candidates: [ToolboxAppCandidate] = []
        let fm = FileManager.default
        for dir in searchDirs {
            guard let urls = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in urls where url.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                guard let candidate = fromAppBundle(at: url),
                      candidate.bundleIdentifier.lowercased() != excluded,
                      seen.insert(candidate.bundleIdentifier.lowercased()).inserted else { continue }
                candidates.append(candidate)
            }
        }
        return candidates.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Installed apps, scanned once in the background and shared by every app picker.
@MainActor
final class ToolboxInstalledApps: ObservableObject {
    static let shared = ToolboxInstalledApps()

    @Published private(set) var apps: [ToolboxAppCandidate] = []
    private var isLoading = false

    func loadIfNeeded() {
        guard apps.isEmpty, !isLoading else { return }
        isLoading = true
        let selfBundleID = Bundle.main.bundleIdentifier
        Task.detached(priority: .utility) {
            let scanned = ToolboxAppCandidate.scanInstalledApps(excluding: selfBundleID)
            await MainActor.run {
                ToolboxInstalledApps.shared.apps = scanned
                ToolboxInstalledApps.shared.isLoading = false
            }
        }
    }
}

/// Bundle ID rules shared by every app list: trim, case-insensitive matching, de-dup.
enum ToolboxBundleID {
    enum AddResult: Equatable {
        case added(String)
        case empty
        case invalid(String)
        case duplicate(String)
        case rejected(String, reason: String)

        /// One-line message for the entry field, or nil when the app was added.
        var errorMessage: String? {
            switch self {
            case .added: return nil
            case .empty: return nil
            case .invalid: return "Enter a bundle ID such as com.apple.Preview."
            case .duplicate(let id): return "\(id) is already in the list."
            case .rejected(_, let reason): return reason
            }
        }
    }

    /// Trims whitespace and newlines.
    static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Looks like `com.example.App`: two or more dot-separated parts of letters, digits,
    /// `-` and `_`.
    static func isLikelyValid(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return parts.allSatisfy { part in
            !part.isEmpty && part.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }

    static func contains(_ list: [String], _ bundleID: String) -> Bool {
        list.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    /// Adds `raw` to `list` after trimming. `validateFormat` checks typed IDs (picked apps
    /// are trusted); `reject` can refuse an ID with a reason (e.g. protected system apps).
    @discardableResult
    static func add(
        _ raw: String,
        to list: inout [String],
        validateFormat: Bool,
        reject: ((String) -> String?)? = nil
    ) -> AddResult {
        let id = normalized(raw)
        guard !id.isEmpty else { return .empty }
        if validateFormat && !isLikelyValid(id) { return .invalid(id) }
        if let reason = reject?(id) { return .rejected(id, reason: reason) }
        if contains(list, id) { return .duplicate(id) }
        list.append(id)
        return .added(id)
    }

    /// Removes every case-insensitive match of `bundleID`.
    static func remove(_ bundleID: String, from list: inout [String]) {
        list.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }
}

/// The standard "choose an app" menu: **Running Apps ▸**, **Installed Apps ▸**,
/// **Choose Application in Finder…**, and (optionally) **Enter Bundle ID…**, plus any
/// page-specific items at the end (e.g. "Clear Square"). Apps already chosen show a
/// checkmark; `disabledBundleIDs` grey out (e.g. already in the list).
@MainActor
enum ToolboxAppPickerMenu {
    /// A page-specific item after a separator at the end of the menu.
    struct ExtraItem {
        let title: String
        let handler: () -> Void

        init(_ title: String, handler: @escaping () -> Void) {
            self.title = title
            self.handler = handler
        }
    }

    /// Titles of the top-level items, in order (separators omitted). For self-tests.
    static func topLevelTitles(
        includesEnterBundleID: Bool,
        extraItems: [ExtraItem] = []
    ) -> [String] {
        ["Running Apps", "Installed Apps", "Choose Application in Finder…"]
            + (includesEnterBundleID ? ["Enter Bundle ID…"] : [])
            + extraItems.map(\.title)
    }

    static func makeMenu(
        runningApps: [ToolboxAppCandidate],
        installedApps: [ToolboxAppCandidate],
        selectedBundleIDs: [String] = [],
        disabledBundleIDs: [String] = [],
        onPick: @escaping (ToolboxAppCandidate) -> Void,
        onChooseInFinder: @escaping () -> Void,
        onEnterBundleID: (() -> Void)? = nil,
        extraItems: [ExtraItem] = []
    ) -> NSMenu {
        let menu = NSMenu(title: "Choose App")
        menu.appearance = ToolboxTheme.darkAppearance
        menu.autoenablesItems = false

        let runningIDs = Set(runningApps.map { $0.bundleIdentifier.lowercased() })
        let otherInstalled = installedApps.filter { !runningIDs.contains($0.bundleIdentifier.lowercased()) }

        func appSubmenu(title: String, apps: [ToolboxAppCandidate], emptyTitle: String) -> NSMenuItem {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            submenu.appearance = ToolboxTheme.darkAppearance
            submenu.autoenablesItems = false
            if apps.isEmpty {
                let empty = NSMenuItem(title: emptyTitle, action: nil, keyEquivalent: "")
                empty.isEnabled = false
                submenu.addItem(empty)
            }
            for app in apps {
                let item = actionItem(app.name) { onPick(app) }
                if let url = app.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 18, height: 18)
                    item.image = icon
                }
                if ToolboxBundleID.contains(selectedBundleIDs, app.bundleIdentifier) {
                    item.state = .on
                }
                if ToolboxBundleID.contains(disabledBundleIDs, app.bundleIdentifier) {
                    item.isEnabled = false
                }
                submenu.addItem(item)
            }
            parent.submenu = submenu
            return parent
        }

        menu.addItem(appSubmenu(title: "Running Apps", apps: runningApps, emptyTitle: "No running apps"))
        menu.addItem(appSubmenu(title: "Installed Apps", apps: otherInstalled, emptyTitle: "Looking for apps…"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Choose Application in Finder…", handler: onChooseInFinder))
        if let onEnterBundleID {
            menu.addItem(actionItem("Enter Bundle ID…", handler: onEnterBundleID))
        }
        if !extraItems.isEmpty {
            menu.addItem(.separator())
            for extra in extraItems {
                menu.addItem(actionItem(extra.title, handler: extra.handler))
            }
        }
        return menu
    }

    /// Pops the menu up in `view`, under the pointer when it is inside `view`.
    static func present(_ menu: NSMenu, in view: NSView) {
        let point: NSPoint = {
            if let window = view.window {
                let inWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
                let local = view.convert(inWindow, from: nil)
                if view.bounds.contains(local) {
                    return local
                }
            }
            return NSPoint(x: view.bounds.minX, y: view.isFlipped ? view.bounds.maxY : view.bounds.minY)
        }()
        menu.popUp(positioning: nil, at: point, in: view)
    }

    /// Finder panel limited to apps. Returns the chosen app, or nil when cancelled.
    static func chooseApplicationInFinder(title: String = "Choose Application") -> ToolboxAppCandidate? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return ToolboxAppCandidate.fromAppBundle(at: url)
    }

    private static func actionItem(_ title: String, handler: @escaping () -> Void) -> NSMenuItem {
        let target = ToolboxAppPickerMenuTarget(handler: handler)
        let item = NSMenuItem(
            title: title,
            action: #selector(ToolboxAppPickerMenuTarget.invoke(_:)),
            keyEquivalent: ""
        )
        item.target = target
        // NSMenuItem.target is weak; the represented object keeps the closure alive.
        item.representedObject = target
        return item
    }
}

/// Closure target for AppKit menu items.
@MainActor
final class ToolboxAppPickerMenuTarget: NSObject {
    let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

/// Holds the AppKit view a SwiftUI button pops a menu from.
@MainActor
final class ToolboxAppPickerAnchor: ObservableObject {
    weak var view: NSView?
}

/// Invisible AppKit view used as a menu anchor behind a SwiftUI control.
struct ToolboxAppPickerAnchorView: NSViewRepresentable {
    let anchor: ToolboxAppPickerAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        anchor.view = nsView
    }
}
