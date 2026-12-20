import Foundation
import CoreGraphics

enum DockActionMode: String, Codable, CaseIterable, Sendable {
    case hideApp = "hide_app"
    case sendToBack = "send_to_back"
    case minimizeAll = "minimize_all"
    case minimizeFrontWindow = "minimize_front_window"

    var label: String {
        switch self {
        case .hideApp: return "Hide & Restore Windows (Windows Style)"
        case .sendToBack: return "Send Behind Previous App (Keep Visible)"
        case .minimizeAll: return "Minimize All to Dock Tray"
        case .minimizeFrontWindow: return "Minimize Front Window to Dock Tray"
        }
    }

    var explanation: String {
        switch self {
        case .hideApp:
            return "Hides the active app completely without minimizing, then brings it back when clicked again."
        case .sendToBack:
            return "Switches focus to the window behind the active app while keeping it open underneath."
        case .minimizeAll:
            return "Minimizes all windows of the active app into the Dock tray and focuses the window underneath."
        case .minimizeFrontWindow:
            return "Minimizes only the frontmost window into the Dock tray while keeping its other windows open."
        }
    }
}

enum DockClickMode: String, Codable, CaseIterable, Sendable {
    case singleClick = "single_click"
    case doubleClick = "double_click"

    var label: String {
        switch self {
        case .singleClick: return "Single Click"
        case .doubleClick: return "Double Click"
        }
    }
}

enum KeepAwakeStrategy: String, Codable, CaseIterable, Sendable {
    case smartMouseJiggle = "smart_mouse_jiggle"
    case powerAssertion = "power_assertion"
    case both = "both"

    var label: String {
        switch self {
        case .smartMouseJiggle: return "Smart Mouse Jiggle (Before Screen Off)"
        case .powerAssertion: return "Power Assertion (IOKit)"
        case .both: return "Both (Assertion + Smart Jiggle)"
        }
    }
}

enum ScrollTarget: String, Codable, CaseIterable, Sendable {
    case mouse = "mouse"
    case trackpad = "trackpad"

    var label: String {
        switch self {
        case .mouse: return "Mouse"
        case .trackpad: return "Trackpad"
        }
    }

    var explanation: String {
        switch self {
        case .mouse:
            return "Inverts classic mouse wheels. Line based scroll events are flipped; the trackpad keeps the system setting."
        case .trackpad:
            return "Inverts trackpad style (pixel based) scroll events, including high resolution mice such as the Magic Mouse."
        }
    }
}

enum DockQuitBehavior: String, Codable, CaseIterable, Sendable {
    case quitApp = "quit_app"
    case closeWindow = "close_window"

    var displayName: String {
        switch self {
        case .quitApp: return "Quit Toolbox"
        case .closeWindow: return "Close Window (Keep Running)"
        }
    }
}

enum AppTextSize: String, Codable, CaseIterable, Sendable {
    case small = "small"
    case standard = "standard"
    case large = "large"
    case extraLarge = "extra_large"

    var label: String {
        switch self {
        case .small: return "Small"
        case .standard: return "Standard"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }

    var summary: String {
        switch self {
        case .small: return "Compact typography for denser layouts."
        case .standard: return "Default macOS-balanced text sizing."
        case .large: return "Larger, easier-to-read text across windows, popovers, and HUDs."
        case .extraLarge: return "Maximum readability across windows, popovers, and HUDs."
        }
    }

    var scaleFactor: CGFloat {
        switch self {
        case .small: return 0.90
        case .standard: return 1.0
        case .large: return 1.15
        case .extraLarge: return 1.28
        }
    }

    func scaledPointSize(_ base: CGFloat) -> CGFloat {
        guard self != .standard else { return base }
        return max(8.0, (base * scaleFactor * 2.0).rounded() / 2.0)
    }
}

/// Selectable monochrome macOS status bar icon silhouette.
enum MenuBarIconStyle: String, Codable, Equatable, CaseIterable, Sendable, Identifiable {
    case gearSpanner = "gear_spanner"
    case spannerOnly = "spanner_only"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gearSpanner: return "Gear & Spanner"
        case .spannerOnly: return "Spanner"
        }
    }
}

/// Selectable spanner shaft inlay finish (Supporter perk; normal users get TOYO Red).
enum AppIconInlayStyle: String, Codable, Equatable, CaseIterable, Sendable, Identifiable {
    case red = "red"
    case muted = "muted"
    case gold = "gold"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .red: return "Red"
        case .muted: return "Muted"
        case .gold: return "Gold"
        }
    }
}

/// Selectable curated colorways for the Toolbox app icon (Dock, Cmd+Tab, Dashboard, Settings).
/// Normal users get the signature TOYO Red icon; Supporters unlock curated light, dark,
/// muted minimalist, and studio colorways plus the Red / Muted / Gold inlay finishes.
enum AppIconPreset: String, Codable, Equatable, CaseIterable, Sendable, Identifiable {
    case toyoRed = "toyo_red"
    case paperLight = "paper_light"
    case graphiteDark = "graphite_dark"
    case muted = "muted"
    case slate = "slate"
    case cobalt = "cobalt"
    case teal = "teal"
    case pine = "pine"
    case olive = "olive"
    case amber = "amber"
    case copper = "copper"
    case violet = "violet"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .toyoRed: return "TOYO Red"
        case .paperLight: return "Paper"
        case .graphiteDark: return "Graphite"
        case .muted: return "Muted"
        case .slate: return "Slate"
        case .cobalt: return "Cobalt"
        case .teal: return "Teal"
        case .pine: return "Pine"
        case .olive: return "Olive"
        case .amber: return "Marigold"
        case .copper: return "Copper"
        case .violet: return "Violet"
        }
    }

    var requiresSupporter: Bool {
        self != .toyoRed
    }
}

struct GeneralConfig: Codable, Equatable, Sendable {
    static let defaultMenuBarModuleOrder: [String] = [
        "dock_minimize",
        "clipboard",
        "port_killer",
        "screen_ocr",
        "keep_awake",
        "custom_commands",
        "scroll_direction",
        "call_controls",
        "window_snapper",
        "finder_enhancer",
        "window_switcher",
        "quick_screenshot",
        "image_compressor"
    ]

    /// Modules hidden from the status bar menu by default. They remain available
    /// in the Settings → Status Bar Menu customizer (and in the Dashboard).
    static let defaultHiddenMenuBarModules: [String] = [
        "clipboard",
        "dock_minimize",
        "port_killer",
        "custom_commands",
        "scroll_direction",
        "call_controls",
        "window_snapper",
        "finder_enhancer",
        "window_switcher",
        "image_compressor"
    ]

    /// The default hidden set as of schema v21 (includes Keep Awake). Used only by the
    /// v21 → v22 migration to detect untouched layouts; new defaults do not include it.
    static let legacyDefaultHiddenMenuBarModules: [String] = [
        "clipboard",
        "keep_awake",
        "dock_minimize",
        "port_killer",
        "custom_commands",
        "scroll_direction",
        "call_controls",
        "window_snapper",
        "finder_enhancer",
        "window_switcher",
        "image_compressor"
    ]

    var appEnabled: Bool = true
    var showInMenuBar: Bool = true
    var showInDock: Bool = true
    var openDashboardOnLaunch: Bool = true
    var openDashboardOnDockClick: Bool = true
    var dockQuitBehavior: DockQuitBehavior = .closeWindow
    var launchAtLogin: Bool = false
    var hasSeenAccessibilityOnboarding: Bool = false
    var menuBarModuleOrder: [String] = GeneralConfig.defaultMenuBarModuleOrder
    var menuBarHiddenModules: [String] = GeneralConfig.defaultHiddenMenuBarModules
    var showQuickActionsInMenuBar: Bool = true
    var showQuickCommandsInMenuBar: Bool = true
    var showModuleCardDetails: Bool = true
    var textSize: AppTextSize = .standard
    var appIconPreset: AppIconPreset = .toyoRed
    var appIconInlayStyle: AppIconInlayStyle = .gold
    var appIconFollowsAppearance: Bool = false
    var menuBarIconStyle: MenuBarIconStyle = .gearSpanner
    /// How toasts look and where they appear (Settings › Toasts).
    var toastStyle: HUDToastStyle = HUDToastStyle.defaultStyle
    var toastPlacement: HUDToastPlacement = HUDToastPlacement.defaultPlacement
    /// What the Island style does on screens without a notch.
    var toastIslandWithoutNotch: HUDToastIslandFallback = HUDToastIslandFallback.defaultFallback
    /// Show each toast on every connected display instead of the working one only.
    var toastAllDisplays: Bool = true
    /// The Caps Lock Hyper Key tip on feature pages was dismissed. UI-only: ignored by
    /// `ToolboxConfig.runtimeBehaviorEquals`, so dismissing it never restarts features.
    var hyperKeyTipDismissed: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appEnabled = try c.decodeIfPresent(Bool.self, forKey: .appEnabled) ?? true
        showInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? true
        showInDock = try c.decodeIfPresent(Bool.self, forKey: .showInDock) ?? true
        openDashboardOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .openDashboardOnLaunch) ?? true
        openDashboardOnDockClick = try c.decodeIfPresent(Bool.self, forKey: .openDashboardOnDockClick) ?? true
        dockQuitBehavior = try c.decodeIfPresent(DockQuitBehavior.self, forKey: .dockQuitBehavior) ?? .closeWindow
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        hasSeenAccessibilityOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasSeenAccessibilityOnboarding) ?? false
        let decodedOrder = try c.decodeIfPresent([String].self, forKey: .menuBarModuleOrder) ?? Self.defaultMenuBarModuleOrder
        menuBarModuleOrder = decodedOrder.map { id in
            if id == "audio_guard" { return "call_controls" }
            if id == "window_snapping" { return "window_snapper" }
            return id
        }.filter { $0 != "hyper_key" }
        let decodedHidden = try c.decodeIfPresent([String].self, forKey: .menuBarHiddenModules) ?? []
        menuBarHiddenModules = decodedHidden.map { id in
            if id == "audio_guard" { return "call_controls" }
            if id == "window_snapping" { return "window_snapper" }
            return id
        }.filter { $0 != "hyper_key" }
        showQuickActionsInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showQuickActionsInMenuBar) ?? true
        showQuickCommandsInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showQuickCommandsInMenuBar) ?? true
        showModuleCardDetails = try c.decodeIfPresent(Bool.self, forKey: .showModuleCardDetails) ?? true
        textSize = try c.decodeIfPresent(AppTextSize.self, forKey: .textSize) ?? .standard
        if let rawPreset = try c.decodeIfPresent(String.self, forKey: .appIconPreset),
           let parsedPreset = AppIconPreset(rawValue: rawPreset) {
            appIconPreset = parsedPreset
        } else {
            appIconPreset = .toyoRed
        }
        if let rawInlay = try c.decodeIfPresent(String.self, forKey: .appIconInlayStyle),
           let parsedInlay = AppIconInlayStyle(rawValue: rawInlay) {
            appIconInlayStyle = parsedInlay
        } else {
            appIconInlayStyle = .gold
        }
        appIconFollowsAppearance = try c.decodeIfPresent(Bool.self, forKey: .appIconFollowsAppearance) ?? false
        if let rawMenuIcon = try c.decodeIfPresent(String.self, forKey: .menuBarIconStyle),
           let parsedMenuIcon = MenuBarIconStyle(rawValue: rawMenuIcon) {
            menuBarIconStyle = parsedMenuIcon
        } else {
            menuBarIconStyle = .gearSpanner
        }
        hyperKeyTipDismissed = try c.decodeIfPresent(Bool.self, forKey: .hyperKeyTipDismissed) ?? false
        // Unknown values (a removed candidate style) fall back to the defaults.
        toastStyle = (try? c.decodeIfPresent(String.self, forKey: .toastStyle))
            .flatMap { $0 }.flatMap(HUDToastStyle.init(rawValue:)) ?? HUDToastStyle.defaultStyle
        toastPlacement = (try? c.decodeIfPresent(String.self, forKey: .toastPlacement))
            .flatMap { $0 }.flatMap(HUDToastPlacement.init(rawValue:)) ?? HUDToastPlacement.defaultPlacement
        toastIslandWithoutNotch = (try? c.decodeIfPresent(String.self, forKey: .toastIslandWithoutNotch))
            .flatMap { $0 }.flatMap(HUDToastIslandFallback.init(rawValue:)) ?? HUDToastIslandFallback.defaultFallback
        toastAllDisplays = try c.decodeIfPresent(Bool.self, forKey: .toastAllDisplays) ?? true
    }

    func normalizedMenuBarModuleOrder(allModuleIDs: [String] = GeneralConfig.defaultMenuBarModuleOrder) -> [String] {
        let validSet = Set(allModuleIDs)
        var seen = Set<String>()
        var result: [String] = []

        for id in menuBarModuleOrder where validSet.contains(id) && !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        for id in allModuleIDs where !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        return result
    }

    func isModuleVisibleInMenuBar(_ id: String) -> Bool {
        !menuBarHiddenModules.contains(id)
    }

    mutating func setModuleVisibleInMenuBar(_ id: String, visible: Bool) {
        if visible {
            menuBarHiddenModules.removeAll { $0 == id }
        } else if !menuBarHiddenModules.contains(id) {
            menuBarHiddenModules.append(id)
        }
    }

    mutating func moveModuleInMenuBar(
        id: String,
        direction: Int,
        allModuleIDs: [String] = GeneralConfig.defaultMenuBarModuleOrder
    ) {
        var order = normalizedMenuBarModuleOrder(allModuleIDs: allModuleIDs)
        guard direction != 0,
              let index = order.firstIndex(of: id) else { return }
        let targetIndex = index + direction
        guard targetIndex >= 0 && targetIndex < order.count else { return }
        order.swapAt(index, targetIndex)
        menuBarModuleOrder = order
    }

    mutating func moveModuleInMenuBar(
        fromId: String,
        toId: String,
        allModuleIDs: [String] = GeneralConfig.defaultMenuBarModuleOrder
    ) {
        var order = normalizedMenuBarModuleOrder(allModuleIDs: allModuleIDs)
        guard let fromIndex = order.firstIndex(of: fromId),
              let toIndex = order.firstIndex(of: toId),
              fromIndex != toIndex else { return }
        let item = order.remove(at: fromIndex)
        order.insert(item, at: toIndex)
        menuBarModuleOrder = order
    }

    var hasCustomMenuBarLayout: Bool {
        normalizedMenuBarModuleOrder() != Self.defaultMenuBarModuleOrder
            || Set(menuBarHiddenModules) != Set(Self.defaultHiddenMenuBarModules)
            || !showQuickActionsInMenuBar
            || !showQuickCommandsInMenuBar
    }

    mutating func resetMenuBarLayout() {
        menuBarModuleOrder = Self.defaultMenuBarModuleOrder
        menuBarHiddenModules = Self.defaultHiddenMenuBarModules
        showQuickActionsInMenuBar = true
        showQuickCommandsInMenuBar = true
    }
}

struct DockMinimizeConfig: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var actionMode: DockActionMode = .hideApp
    var clickMode: DockClickMode = .singleClick
    var ignoreModifiedClicks: Bool = true
    var excludedBundleIDs: [String] = []
    var shortcut: ShortcutSpec = .none

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        if let mode = try c.decodeIfPresent(DockActionMode.self, forKey: .actionMode) {
            actionMode = mode
        } else if let legacyHide = try c.decodeIfPresent(Bool.self, forKey: .hideInsteadOfMinimize) {
            actionMode = legacyHide ? .hideApp : .minimizeAll
        } else {
            actionMode = .hideApp
        }
        clickMode = try c.decodeIfPresent(DockClickMode.self, forKey: .clickMode) ?? .singleClick
        ignoreModifiedClicks = try c.decodeIfPresent(Bool.self, forKey: .ignoreModifiedClicks) ?? true
        excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut) ?? .none
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(actionMode, forKey: .actionMode)
        try c.encode(clickMode, forKey: .clickMode)
        try c.encode(ignoreModifiedClicks, forKey: .ignoreModifiedClicks)
        try c.encode(excludedBundleIDs, forKey: .excludedBundleIDs)
        try c.encode(shortcut, forKey: .shortcut)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, actionMode, clickMode, ignoreModifiedClicks, excludedBundleIDs, shortcut
        case hideInsteadOfMinimize
    }
}

struct ClipboardConfig: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var shortcut: ShortcutSpec = ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
    var maxItems: Int = 25
    var pollIntervalMs: Int = 300
    var pasteAutomatically: Bool = true
    var deduplicate: Bool = true
    var ignoreConcealedTypes: Bool = true
    var persistHistory: Bool = true
    var popoverWidth: Int = 420
    var popoverHeight: Int = 460
    var captureImages: Bool = true
    var maxImageItems: Int = 15
    var maxImageSizeMB: Int = 20

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut)
            ?? ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? 25
        pollIntervalMs = try c.decodeIfPresent(Int.self, forKey: .pollIntervalMs) ?? 300
        pasteAutomatically = try c.decodeIfPresent(Bool.self, forKey: .pasteAutomatically) ?? true
        deduplicate = try c.decodeIfPresent(Bool.self, forKey: .deduplicate) ?? true
        ignoreConcealedTypes = try c.decodeIfPresent(Bool.self, forKey: .ignoreConcealedTypes) ?? true
        persistHistory = try c.decodeIfPresent(Bool.self, forKey: .persistHistory) ?? true
        popoverWidth = try c.decodeIfPresent(Int.self, forKey: .popoverWidth) ?? 420
        popoverHeight = try c.decodeIfPresent(Int.self, forKey: .popoverHeight) ?? 460
        captureImages = try c.decodeIfPresent(Bool.self, forKey: .captureImages) ?? true
        maxImageItems = try c.decodeIfPresent(Int.self, forKey: .maxImageItems) ?? 15
        maxImageSizeMB = try c.decodeIfPresent(Int.self, forKey: .maxImageSizeMB) ?? 20
    }
}

/// Persistent module config: the toggle (dashboard, menu bar, module header) arms
/// persistent mode, while the temp timer (button, shortcut, quick-start, or launch)
/// stays on demand.
struct KeepAwakeConfig: Codable, Equatable, Sendable {
    var activeOnLaunch: Bool = false
    var strategy: KeepAwakeStrategy = .both
    var shortcut: ShortcutSpec = ShortcutSpec(key: "k", modifiers: [.control, .option, .command])
    var defaultDurationMinutes: Int = 60 // 0 = indefinite (temp session)
    var persistentDurationMinutes: Int = 60 // 0 = indefinite (persistent mode)
    var preventDisplaySleep: Bool = true
    var jiggleLeadSeconds: Int = 20
    var fallbackJiggleIntervalSeconds: Int = 240
    /// Persistent mode: the Mac stays awake for `persistentDurationMinutes` after each
    /// wake, then the Mac is allowed to sleep; the timer restarts when the Mac wakes.
    var persistentEnabled: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activeOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .activeOnLaunch) ?? false
        persistentEnabled = try c.decodeIfPresent(Bool.self, forKey: .persistentEnabled) ?? false
        strategy = try c.decodeIfPresent(KeepAwakeStrategy.self, forKey: .strategy) ?? .both
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut)
            ?? ShortcutSpec(key: "k", modifiers: [.control, .option, .command])
        defaultDurationMinutes = try c.decodeIfPresent(Int.self, forKey: .defaultDurationMinutes) ?? 60
        persistentDurationMinutes = try c.decodeIfPresent(Int.self, forKey: .persistentDurationMinutes) ?? defaultDurationMinutes
        preventDisplaySleep = try c.decodeIfPresent(Bool.self, forKey: .preventDisplaySleep) ?? true
        jiggleLeadSeconds = try c.decodeIfPresent(Int.self, forKey: .jiggleLeadSeconds) ?? 20
        fallbackJiggleIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .fallbackJiggleIntervalSeconds) ?? 240
    }
}

enum CustomCommandKind: String, Codable, CaseIterable, Sendable {
    case shell = "shell"
    case openApp = "open_app"
    case openURL = "open_url"
    case pasteText = "paste_text"

    var label: String {
        switch self {
        case .shell: return "Shell Command"
        case .openApp: return "Open Application"
        case .openURL: return "Open URL"
        case .pasteText: return "Paste Text Snippet"
        }
    }

    var placeholder: String {
        switch self {
        case .shell: return "e.g. open ~/Projects"
        case .openApp: return "e.g. /Applications/Visual Studio Code.app"
        case .openURL: return "e.g. https://github.com"
        case .pasteText: return "e.g. Best regards,"
        }
    }
}

struct CustomCommand: Codable, Equatable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var enabled: Bool = true
    var shortcut: ShortcutSpec
    var kind: CustomCommandKind
    var payload: String
    var showNotification: Bool = false

    static var defaults: [CustomCommand] {
        [
            CustomCommand(
                id: "open-terminal",
                name: "Open Terminal",
                enabled: false,
                shortcut: ShortcutSpec(key: "t", modifiers: [.control, .option, .command]),
                kind: .openApp,
                payload: "/System/Applications/Utilities/Terminal.app",
                showNotification: false
            ),
            CustomCommand(
                id: "copy-local-ip",
                name: "Copy Local IP",
                enabled: false,
                shortcut: ShortcutSpec(key: "n", modifiers: [.control, .option, .command]),
                kind: .shell,
                payload: "(ipconfig getifaddr en0 || ipconfig getifaddr en1) | tr -d '\\n' | pbcopy",
                showNotification: true
            ),
            CustomCommand(
                id: "copy-iso-timestamp",
                name: "Copy ISO Timestamp",
                enabled: false,
                shortcut: ShortcutSpec(key: "d", modifiers: [.control, .option, .command]),
                kind: .shell,
                payload: "date -u +\"%Y-%m-%dT%H:%M:%SZ\" | tr -d '\\n' | pbcopy",
                showNotification: true
            )
        ]
    }
}

struct CustomCommandsConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var commands: [CustomCommand] = CustomCommand.defaults

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        commands = try c.decodeIfPresent([CustomCommand].self, forKey: .commands) ?? CustomCommand.defaults
    }
}

struct ScrollDirectionConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var target: ScrollTarget = .mouse
    var shortcut: ShortcutSpec = .none

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        target = try c.decodeIfPresent(ScrollTarget.self, forKey: .target) ?? .mouse
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut) ?? .none
    }
}

enum PortKillSignal: String, Codable, CaseIterable, Sendable {
    case sigterm = "sigterm"
    case sigkill = "sigkill"

    var label: String {
        switch self {
        case .sigterm: return "Graceful Stop (SIGTERM)"
        case .sigkill: return "Force Kill (SIGKILL)"
        }
    }

    var shortLabel: String {
        switch self {
        case .sigterm: return "Stop"
        case .sigkill: return "Kill"
        }
    }

    var posixSignal: Int32 {
        switch self {
        case .sigterm: return SIGTERM
        case .sigkill: return SIGKILL
        }
    }

    var posixNumber: Int32 {
        posixSignal
    }
}

struct PortKillerConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var shortcut: ShortcutSpec = ShortcutSpec(key: "p", modifiers: [.control, .option, .command])
    var refreshIntervalSeconds: Int = 5
    var hideSystemProcesses: Bool = true
    var favoritePorts: [Int] = [3000, 5173, 8000, 8080]
    var defaultSignal: PortKillSignal = .sigterm
    var popoverWidth: Int = 480
    var popoverHeight: Int = 500

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut)
            ?? ShortcutSpec(key: "p", modifiers: [.control, .option, .command])
        refreshIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .refreshIntervalSeconds) ?? 5
        hideSystemProcesses = try c.decodeIfPresent(Bool.self, forKey: .hideSystemProcesses) ?? true
        favoritePorts = try c.decodeIfPresent([Int].self, forKey: .favoritePorts) ?? [3000, 5173, 8000, 8080]
        defaultSignal = try c.decodeIfPresent(PortKillSignal.self, forKey: .defaultSignal) ?? .sigterm
        popoverWidth = try c.decodeIfPresent(Int.self, forKey: .popoverWidth) ?? 480
        popoverHeight = try c.decodeIfPresent(Int.self, forKey: .popoverHeight) ?? 500
    }
}

struct ScreenOCRConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var shortcut: ShortcutSpec = ShortcutSpec(key: "0", modifiers: [.control, .option, .command])
    var preserveLineBreaks: Bool = true
    var detectQRCodes: Bool = true
    var showToast: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut)
            ?? ShortcutSpec(key: "0", modifiers: [.control, .option, .command])
        preserveLineBreaks = try c.decodeIfPresent(Bool.self, forKey: .preserveLineBreaks) ?? true
        detectQRCodes = try c.decodeIfPresent(Bool.self, forKey: .detectQRCodes) ?? true
        showToast = try c.decodeIfPresent(Bool.self, forKey: .showToast) ?? true
    }
}

struct CleanLockConfig: Codable, Equatable, Sendable {
    static let minDurationSeconds = 10
    static let maxDurationSeconds = 300

    var durationSeconds: Int = 60
    var lockMouseAndTrackpad: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedDuration = try c.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 60
        durationSeconds = Self.clampedDuration(decodedDuration)
        lockMouseAndTrackpad = try c.decodeIfPresent(Bool.self, forKey: .lockMouseAndTrackpad) ?? true
    }

    static func clampedDuration(_ seconds: Int) -> Int {
        min(max(seconds, minDurationSeconds), maxDurationSeconds)
    }
}
