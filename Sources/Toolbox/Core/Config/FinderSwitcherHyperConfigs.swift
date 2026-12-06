import Foundation
import CoreGraphics

enum AutoQuitAppMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case allowlistOnly = "allowlist_only"
    case allExceptExcluded = "all_except_excluded"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .allowlistOnly: return "Allowlist Only"
        case .allExceptExcluded: return "All Except Excluded"
        }
    }

    var explanation: String {
        switch self {
        case .allowlistOnly:
            return "Only apps in your allowlist auto-quit when their last window closes (recommended so browsers, terminals, and IDEs stay running)."
        case .allExceptExcluded:
            return "Any regular app auto-quits when its last window closes unless excluded below. Finder, Dock, Toolbox, and system UI processes are always protected."
        }
    }
}

struct FinderEnhancerConfig: Codable, Equatable, Sendable {
    static let minAutoQuitDelayMs = 200
    static let maxAutoQuitDelayMs = 2000
    static let defaultAutoQuitDelayMs = 500
    static let minMouseButtonNumber = 2
    static let maxMouseButtonNumber = 16
    static let defaultMouseBackButtonNumber = 3
    static let defaultMouseForwardButtonNumber = 4
    static let defaultAllowlistBundleIDs: [String] = [
        "com.apple.Preview",
        "com.apple.TextEdit",
        "com.apple.QuickTimePlayerX",
        "com.apple.systempreferences",
        "com.apple.calculator",
        "com.apple.FontBook"
    ]

    var enabled: Bool = false
    var enableCutAndPaste: Bool = true
    var showCutToast: Bool = true
    var enableReturnToOpen: Bool = false
    var enableF2ToRename: Bool = false
    var enableMouseBackForward: Bool = false
    var mouseBackButtonNumber: Int = FinderEnhancerConfig.defaultMouseBackButtonNumber
    var mouseForwardButtonNumber: Int = FinderEnhancerConfig.defaultMouseForwardButtonNumber
    var enableAutoQuitOnLastWindowClose: Bool = false
    var autoQuitMode: AutoQuitAppMode = .allowlistOnly
    var autoQuitDelayMs: Int = FinderEnhancerConfig.defaultAutoQuitDelayMs
    var autoQuitAllowlistBundleIDs: [String] = FinderEnhancerConfig.defaultAllowlistBundleIDs
    var autoQuitExcludedBundleIDs: [String] = []

    var needsKeyTap: Bool {
        enableCutAndPaste || enableReturnToOpen || enableF2ToRename || enableMouseBackForward
    }

    var hasAnyFeatureEnabled: Bool {
        needsKeyTap || enableAutoQuitOnLastWindowClose
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        enableCutAndPaste = try c.decodeIfPresent(Bool.self, forKey: .enableCutAndPaste) ?? true
        showCutToast = try c.decodeIfPresent(Bool.self, forKey: .showCutToast) ?? true
        enableReturnToOpen = try c.decodeIfPresent(Bool.self, forKey: .enableReturnToOpen) ?? false
        enableF2ToRename = try c.decodeIfPresent(Bool.self, forKey: .enableF2ToRename) ?? false
        enableMouseBackForward = try c.decodeIfPresent(Bool.self, forKey: .enableMouseBackForward) ?? false
        let rawBackButton = try c.decodeIfPresent(Int.self, forKey: .mouseBackButtonNumber) ?? Self.defaultMouseBackButtonNumber
        mouseBackButtonNumber = Self.clampedMouseButtonNumber(rawBackButton)
        let rawForwardButton = try c.decodeIfPresent(Int.self, forKey: .mouseForwardButtonNumber) ?? Self.defaultMouseForwardButtonNumber
        mouseForwardButtonNumber = Self.clampedMouseButtonNumber(rawForwardButton)
        enableAutoQuitOnLastWindowClose = try c.decodeIfPresent(Bool.self, forKey: .enableAutoQuitOnLastWindowClose) ?? false
        autoQuitMode = try c.decodeIfPresent(AutoQuitAppMode.self, forKey: .autoQuitMode) ?? .allowlistOnly
        let rawDelay = try c.decodeIfPresent(Int.self, forKey: .autoQuitDelayMs) ?? Self.defaultAutoQuitDelayMs
        autoQuitDelayMs = Self.clampedAutoQuitDelayMs(rawDelay)
        autoQuitAllowlistBundleIDs = try c.decodeIfPresent([String].self, forKey: .autoQuitAllowlistBundleIDs)
            ?? Self.defaultAllowlistBundleIDs
        autoQuitExcludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .autoQuitExcludedBundleIDs) ?? []
    }

    static func clampedAutoQuitDelayMs(_ ms: Int) -> Int {
        min(max(ms, minAutoQuitDelayMs), maxAutoQuitDelayMs)
    }

    static func clampedMouseButtonNumber(_ number: Int) -> Int {
        min(max(number, minMouseButtonNumber), maxMouseButtonNumber)
    }
}

enum SwitcherTriggerModifier: String, Codable, CaseIterable, Identifiable, Sendable {
    case option
    case control
    case command

    var id: String { rawValue }

    var label: String {
        switch self {
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        case .command: return "⌘ Command"
        }
    }

    var symbol: String {
        switch self {
        case .option: return "⌥"
        case .control: return "⌃"
        case .command: return "⌘"
        }
    }

    var cgEventFlag: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .command: return .maskCommand
        }
    }

    var keyModifier: KeyModifier {
        switch self {
        case .option: return .option
        case .control: return .control
        case .command: return .command
        }
    }

    var explanation: String {
        switch self {
        case .option:
            return "Hold ⌥ Option and press Tab (or ⇧ Tab) to cycle windows without replacing macOS ⌘ Tab."
        case .control:
            return "Hold ⌃ Control and press Tab (or ⇧ Tab) to cycle windows cleanly across apps."
        case .command:
            return "Replaces macOS's built-in ⌘ Tab app switcher with Toolbox's window-level switcher while active."
        }
    }
}

enum SwitcherLayoutStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case strip
    case list

    var id: String { rawValue }

    var label: String {
        switch self {
        case .strip: return "Thumbnail Strip"
        case .list: return "Compact List"
        }
    }

    var symbolName: String {
        switch self {
        case .strip: return "rectangle.split.3x1"
        case .list: return "list.bullet"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? "strip"
        switch raw {
        case "list": self = .list
        case "strip", "grid": self = .strip
        default: self = .strip
        }
    }
}

struct WindowSwitcherConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var triggerModifier: SwitcherTriggerModifier = .option
    var triggerKey: String = "tab"
    var currentAppOnlyShortcut: ShortcutSpec = .none
    var layoutStyle: SwitcherLayoutStyle = .strip
    var showThumbnails: Bool = true
    var includeMinimized: Bool = true
    var includeHiddenApps: Bool = true
    var activeSpaceOnly: Bool = false
    var activeDisplayOnly: Bool = false
    var enableQuickActions: Bool = true
    var excludedBundleIDs: [String] = []

    var normalizedTriggerKey: String {
        let trimmed = triggerKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? "tab" : trimmed
    }

    var triggerShortcutSpec: ShortcutSpec {
        ShortcutSpec(key: normalizedTriggerKey, modifiers: [triggerModifier.keyModifier])
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        triggerModifier = try c.decodeIfPresent(SwitcherTriggerModifier.self, forKey: .triggerModifier) ?? .option
        let rawKey = (try c.decodeIfPresent(String.self, forKey: .triggerKey) ?? "tab")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        triggerKey = rawKey.isEmpty ? "tab" : rawKey
        currentAppOnlyShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .currentAppOnlyShortcut) ?? .none
        layoutStyle = try c.decodeIfPresent(SwitcherLayoutStyle.self, forKey: .layoutStyle) ?? .strip
        showThumbnails = try c.decodeIfPresent(Bool.self, forKey: .showThumbnails) ?? true
        includeMinimized = try c.decodeIfPresent(Bool.self, forKey: .includeMinimized) ?? true
        includeHiddenApps = try c.decodeIfPresent(Bool.self, forKey: .includeHiddenApps) ?? true
        activeSpaceOnly = try c.decodeIfPresent(Bool.self, forKey: .activeSpaceOnly) ?? false
        activeDisplayOnly = try c.decodeIfPresent(Bool.self, forKey: .activeDisplayOnly) ?? false
        enableQuickActions = try c.decodeIfPresent(Bool.self, forKey: .enableQuickActions) ?? true
        excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
    }
}

enum HyperKeyHoldMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case toolboxChord = "toolbox_chord"
    case classicHyper = "classic_hyper"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .toolboxChord: return "⌃ ⌥ ⌘ (Toolbox Chord)"
        case .classicHyper: return "⌃ ⌥ ⇧ ⌘ (Classic Hyper)"
        }
    }

    var shortLabel: String {
        switch self {
        case .toolboxChord: return "⌃ ⌥ ⌘"
        case .classicHyper: return "⌃ ⌥ ⇧ ⌘"
        }
    }

    var modifiers: [KeyModifier] {
        switch self {
        case .toolboxChord: return [.control, .option, .command]
        case .classicHyper: return [.control, .option, .shift, .command]
        }
    }

    var cgEventFlags: CGEventFlags {
        switch self {
        case .toolboxChord: return [.maskControl, .maskAlternate, .maskCommand]
        case .classicHyper: return [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        }
    }
}

enum HyperKeyTapAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case capsLock = "caps_lock"
    case escape = "escape"
    case none = "none"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .capsLock: return "Toggle Caps Lock"
        case .escape: return "Escape"
        case .none: return "Disabled"
        }
    }
}

struct HyperKeyConfig: Codable, Equatable, Sendable {
    static let minTapThresholdMs = 120
    static let maxTapThresholdMs = 400
    static let defaultTapThresholdMs = 250

    var enabled: Bool = false
    var holdMode: HyperKeyHoldMode = .toolboxChord
    var tapAction: HyperKeyTapAction = .capsLock
    var tapThresholdMs: Int = HyperKeyConfig.defaultTapThresholdMs

    init(
        enabled: Bool = false,
        holdMode: HyperKeyHoldMode = .toolboxChord,
        tapAction: HyperKeyTapAction = .capsLock,
        tapThresholdMs: Int = HyperKeyConfig.defaultTapThresholdMs
    ) {
        self.enabled = enabled
        self.holdMode = holdMode
        self.tapAction = tapAction
        self.tapThresholdMs = Self.clampedTapThresholdMs(tapThresholdMs)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        holdMode = try c.decodeIfPresent(HyperKeyHoldMode.self, forKey: .holdMode) ?? .toolboxChord
        tapAction = try c.decodeIfPresent(HyperKeyTapAction.self, forKey: .tapAction) ?? .capsLock
        let decodedThreshold = try c.decodeIfPresent(Int.self, forKey: .tapThresholdMs) ?? Self.defaultTapThresholdMs
        tapThresholdMs = Self.clampedTapThresholdMs(decodedThreshold)
    }

    static func clampedTapThresholdMs(_ ms: Int) -> Int {
        min(max(ms, minTapThresholdMs), maxTapThresholdMs)
    }
}
