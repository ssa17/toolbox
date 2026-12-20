import Foundation

/// Port Killer settings tabs: setup first, then the favorites and the live list.
enum PortKillerSettingsTab: String, ToolboxSettingsTab {
    case general = "general"
    case ports = "ports"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .ports: return "Ports"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .ports: return "network"
        }
    }

    /// Only the Ports tab shows the live list, so only it keeps the scanner polling.
    var showsLivePorts: Bool { self == .ports }

    /// Tab that owns a deep-link anchor (e.g. "Edit" on the Keyboard Shortcuts hub).
    static func tab(focusing anchor: ModuleFocusAnchor) -> PortKillerSettingsTab? {
        switch anchor {
        case .shortcuts: return .general
        case .floatingPill: return nil
        }
    }
}

/// Size the floating popover opens at (Fine-tuning on the General tab). Same pattern as
/// `ClipboardDropdownSizePreset`.
enum PortKillerPopoverSizePreset: String, CaseIterable, Identifiable {
    case compact = "Compact"
    case standard = "Default"
    case large = "Large"
    case custom = "Custom"

    static let widthRange = 360...760
    static let heightRange = 300...780
    static let step = 20

    var id: String { rawValue }

    var dimensions: (width: Int, height: Int)? {
        switch self {
        case .compact: return (400, 400)
        case .standard: return (480, 500)
        case .large: return (580, 620)
        case .custom: return nil
        }
    }

    var help: String {
        guard let dims = dimensions else { return "Pick your own width and height" }
        return "\(dims.width) × \(dims.height) px"
    }

    static func matching(width: Int, height: Int) -> PortKillerPopoverSizePreset {
        allCases.first { preset in
            guard let dims = preset.dimensions else { return false }
            return dims.width == width && dims.height == height
        } ?? .custom
    }
}

/// How often the open popover or Ports tab rescans (Fine-tuning). 0 means manual only.
enum PortKillerRefreshInterval {
    static let presets = [3, 5, 10, 0]
    static let customRange = 2...600

    static func label(for seconds: Int) -> String {
        seconds == 0 ? "Manual" : "\(seconds)s"
    }

    static func help(for seconds: Int) -> String {
        seconds == 0 ? "Only when you press Refresh" : "Every \(seconds) seconds"
    }
}

/// Favorite ports: the common dev ports offered as one-click picks, and the custom-port
/// field's parsing and validation (Ports tab).
enum PortKillerFavoritePorts {
    static let commonDevPorts = [3000, 3001, 4000, 5000, 5173, 5432, 6379, 8000, 8080, 8888]

    /// Common dev ports that aren't pinned yet, in order.
    static func suggestions(favorites: [Int]) -> [Int] {
        let pinned = Set(favorites)
        return commonDevPorts.filter { !pinned.contains($0) }
    }

    /// A port number from 1 to 65535, or nil.
    static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(trimmed), (1...65535).contains(port) else { return nil }
        return port
    }

    /// Whether "Add Port" can add what's typed.
    static func canAdd(_ text: String, favorites: [Int]) -> Bool {
        guard let port = parse(text) else { return false }
        return !favorites.contains(port)
    }

    /// One-line problem with what's typed, or nil when it's empty or fine.
    static func validationError(_ text: String, favorites: [Int]) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let port = parse(trimmed) else { return "Enter a port from 1 to 65535." }
        if favorites.contains(port) { return "Port \(port) is already a favorite." }
        return nil
    }

    /// `favorites` with `port` added, sorted, without duplicates.
    static func adding(_ port: Int, to favorites: [Int]) -> [Int] {
        Array(Set(favorites + [port])).sorted()
    }
}

/// Turns the scanner's polling on only while the Ports tab is showing on screen. The
/// settings view reports page and tab changes; `apply` forwards the result to
/// `PortKillerModule.setSettingsVisible`, and only when it changes.
@MainActor
final class PortKillerLiveListPolling {
    private(set) var isPageVisible = false
    private(set) var selectedTab: PortKillerSettingsTab
    private(set) var isPolling = false
    private let apply: (Bool) -> Void

    init(selectedTab: PortKillerSettingsTab, apply: @escaping (Bool) -> Void) {
        self.selectedTab = selectedTab
        self.apply = apply
    }

    static func shouldPoll(tab: PortKillerSettingsTab, isPageVisible: Bool) -> Bool {
        isPageVisible && tab.showsLivePorts
    }

    func pageAppeared(tab: PortKillerSettingsTab) {
        isPageVisible = true
        selectedTab = tab
        sync()
    }

    func pageDisappeared() {
        isPageVisible = false
        sync()
    }

    func tabChanged(to tab: PortKillerSettingsTab) {
        selectedTab = tab
        sync()
    }

    private func sync() {
        let next = Self.shouldPoll(tab: selectedTab, isPageVisible: isPageVisible)
        guard next != isPolling else { return }
        isPolling = next
        apply(next)
    }
}

/// One-line texts for the Port Killer settings page (G10: summaries live in model code so
/// self-tests can cover them).
enum PortKillerSettingsSummary {
    /// Status line of the shortcut quick row in the launch card.
    static func shortcutStatus(_ cfg: PortKillerConfig) -> String {
        if cfg.shortcut.isEmpty { return "No keys set. The button still works." }
        return cfg.enabled ? "Opens Port Killer from any app." : "Off. The button still works."
    }

    /// Visible name of a signal in the "Clicking a port" control.
    static func signalTitle(_ signal: PortKillSignal) -> String {
        switch signal {
        case .sigterm: return "Graceful stop"
        case .sigkill: return "Force kill"
        }
    }

    /// Caption under the "Clicking a port" control.
    static func signalCaption(_ signal: PortKillSignal) -> String {
        switch signal {
        case .sigterm: return "Asks the server to clean up and quit. ⌥ Return forces it."
        case .sigkill: return "Ends the server at once, without cleanup."
        }
    }

    /// Footer of the Favorite ports card: up to four ports, then "+n".
    static func favorites(_ cfg: PortKillerConfig, limit: Int = 4) -> String {
        let ports = cfg.favoritePorts
        guard !ports.isEmpty else { return "No favorites yet" }
        let shown = ports.prefix(limit).map(String.init).joined(separator: " · ")
        let extra = ports.count - limit
        return extra > 0 ? "\(shown) +\(extra)" : shown
    }

    /// Summary line of the collapsed Fine-tuning card.
    static func fineTuning(_ cfg: PortKillerConfig) -> String {
        let system = cfg.hideSystemProcesses ? "System processes hidden" : "System processes shown"
        let refresh = cfg.refreshIntervalSeconds == 0
            ? "Manual refresh"
            : "Every \(cfg.refreshIntervalSeconds)s"
        let size = PortKillerPopoverSizePreset.matching(width: cfg.popoverWidth, height: cfg.popoverHeight)
        return "\(system) · \(refresh) · \(size.rawValue) size"
    }

    /// Subtitle of the "Listening now" section. The scanner only polls while the shortcut is
    /// on (the module is running) and an interval is set; otherwise the list updates when the
    /// tab opens and on Refresh.
    static func liveListSubtitle(_ cfg: PortKillerConfig) -> String {
        if cfg.refreshIntervalSeconds == 0 { return "Updates when you press Refresh." }
        if !cfg.enabled { return "Updates when you open this tab or press Refresh." }
        return "Updates every \(cfg.refreshIntervalSeconds)s while this tab is open."
    }

    /// Count badge of the live list.
    static func portCount(visible: Int, total: Int, isFiltered: Bool) -> String {
        if isFiltered { return "\(visible) of \(total) ports" }
        return "\(visible) \(visible == 1 ? "port" : "ports")"
    }
}
