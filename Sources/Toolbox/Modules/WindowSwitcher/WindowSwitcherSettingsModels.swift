import Foundation

/// One of the four "Windows shown" switches. Each one maps to its own config field and
/// works on its own (see `WindowEnumerator.filterAndSort`), so none of them disables another.
enum WindowSwitcherWindowFilter: String, CaseIterable, Identifiable {
    case minimized
    case hiddenApps
    case thisSpace
    case thisDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .minimized: return "Minimized windows"
        case .hiddenApps: return "Windows of hidden apps"
        case .thisSpace: return "This Space only"
        case .thisDisplay: return "This display only"
        }
    }

    var subtitle: String {
        switch self {
        case .minimized: return "Restored when you pick one."
        case .hiddenApps: return "Apps hidden with ⌘ H or from the Dock."
        case .thisSpace: return "Only windows on screen in this desktop Space."
        case .thisDisplay: return "Only windows on the display under the pointer."
        }
    }

    var keyPath: WritableKeyPath<WindowSwitcherConfig, Bool> {
        switch self {
        case .minimized: return \.includeMinimized
        case .hiddenApps: return \.includeHiddenApps
        case .thisSpace: return \.activeSpaceOnly
        case .thisDisplay: return \.activeDisplayOnly
        }
    }
}

/// A key that works while the switcher is open, shown as a key cap on the settings page.
struct WindowSwitcherQuickKey: Identifiable, Equatable {
    let key: String
    let action: String
    /// W / M / H / Q only work with "Quick keys while open" on; "/" (filter) always works.
    let needsQuickActions: Bool

    var id: String { key }
}

/// Copy and small derived values for the Window Switcher settings page (plan G10).
enum WindowSwitcherSettingsSummary {
    // MARK: Open it

    static let openSectionTitle = "Open it"
    static let openSectionSubtitle = "Press Tab to cycle, release to switch."
    static let triggerRowTitle = "Hold"

    static func triggerSubtitle(_ modifier: SwitcherTriggerModifier) -> String {
        switch modifier {
        case .option, .control: return "Add ⇧ Shift to go back."
        case .command: return "Replaces the macOS ⌘ Tab app switcher."
        }
    }

    /// Key cap after the modifier picker: "Tab" for the default key, otherwise the
    /// key's normal label (the trigger key is only editable in the JSON config).
    static func triggerKeyLabel(for config: WindowSwitcherConfig) -> String {
        let key = config.normalizedTriggerKey
        if key == "tab" {
            return "Tab"
        }
        return ShortcutSpec(key: key, modifiers: []).keyDisplayLabel
    }

    static let previewTitle = "Preview"
    static let previewHelp = "Open the switcher now to check its look"
    static let previewPausedHelp = "Resume Toolbox first to preview the switcher"

    static func previewButtonHelp(appEnabled: Bool) -> String {
        appEnabled ? previewHelp : previewPausedHelp
    }

    /// Same registration name as `WindowSwitcherModule.currentAppHotKeyName`, so the
    /// recorder's conflict check knows which shortcut it is editing.
    static let currentAppSourceID = "window_switcher.current_app"
    static let currentAppTitle = "Current app's windows only"
    static let currentAppSubtitle = "Opens the switcher with just the front app."

    // MARK: Look

    static let lookSectionTitle = "Look"
    static let styleTitle = "Style"

    static func styleLabel(_ style: SwitcherLayoutStyle) -> String {
        switch style {
        case .strip: return "Thumbnail strip"
        case .list: return "Compact list"
        }
    }

    static func styleSubtitle(_ style: SwitcherLayoutStyle) -> String {
        switch style {
        case .strip: return "Large previews in a row, like ⌘ Tab."
        case .list: return "Window titles in a short list."
        }
    }

    static let thumbnailsTitle = "Live thumbnails"
    static let thumbnailsSubtitle = "Shows window previews, or app icons without them."
    static let quickKeysTitle = "Quick keys while open"
    static let quickKeysSubtitle = "Act on the selected window without leaving."

    static let quickKeys: [WindowSwitcherQuickKey] = [
        WindowSwitcherQuickKey(key: "W", action: "close", needsQuickActions: true),
        WindowSwitcherQuickKey(key: "M", action: "minimize", needsQuickActions: true),
        WindowSwitcherQuickKey(key: "H", action: "hide", needsQuickActions: true),
        WindowSwitcherQuickKey(key: "Q", action: "quit", needsQuickActions: true),
        WindowSwitcherQuickKey(key: "/", action: "filter", needsQuickActions: false)
    ]

    /// The keys that work right now, as one line (also the key-cap line's VoiceOver label),
    /// e.g. "W close · M minimize · H hide · Q quit · / filter".
    static func quickKeysLine(quickActionsEnabled: Bool) -> String {
        quickKeys
            .filter { quickActionsEnabled || !$0.needsQuickActions }
            .map { "\($0.key) \($0.action)" }
            .joined(separator: " · ")
    }

    // MARK: Windows shown

    static let windowsSectionTitle = "Windows shown"
    static let windowsSectionSubtitle = "Each filter works on its own."

    // MARK: Excluded apps

    static let excludedAppsTitle = "Excluded apps"
    static let excludedAppsEmpty = "None. Every app's windows can show."

    /// Summary line of the collapsed excluded-apps card, from the apps' display names.
    static func excludedAppsSummary(names: [String]) -> String {
        switch names.count {
        case 0: return excludedAppsEmpty
        case 1: return "Hides \(names[0])."
        case 2: return "Hides \(names[0]) and \(names[1])."
        default: return "Hides \(names[0]), \(names[1]) and \(names.count - 2) more."
        }
    }

    /// Every fixed line of copy on the page, for the copy-rule self-test.
    static var allCopy: [String] {
        var copy = [
            openSectionTitle, openSectionSubtitle, triggerRowTitle, previewTitle, previewHelp,
            previewPausedHelp, currentAppTitle, currentAppSubtitle, lookSectionTitle, styleTitle,
            thumbnailsTitle, thumbnailsSubtitle, quickKeysTitle, quickKeysSubtitle,
            windowsSectionTitle, windowsSectionSubtitle, excludedAppsTitle, excludedAppsEmpty
        ]
        copy += SwitcherTriggerModifier.allCases.map(triggerSubtitle)
        copy += SwitcherLayoutStyle.allCases.flatMap { [styleLabel($0), styleSubtitle($0)] }
        copy += WindowSwitcherWindowFilter.allCases.flatMap { [$0.title, $0.subtitle] }
        return copy
    }
}
