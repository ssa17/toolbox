import Foundation

/// Finder Enhancer settings tabs: the Finder keys and an overview card first, then auto-quit.
enum FinderEnhancerSettingsTab: String, ToolboxSettingsTab {
    case general = "general"
    case autoQuit = "auto_quit"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .autoQuit: return "Auto-Quit"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .autoQuit: return "xmark.app"
        }
    }

    /// Finder Enhancer has no recorded shortcut; a `.shortcuts` link lands on the Finder
    /// keys on General. It has no floating pill.
    static func tab(focusing anchor: ModuleFocusAnchor) -> FinderEnhancerSettingsTab? {
        switch anchor {
        case .shortcuts: return .general
        case .floatingPill: return nil
        }
    }
}

/// Short, page-local names for the auto-quit modes (the config's own labels are longer).
extension AutoQuitAppMode {
    var settingsTitle: String {
        switch self {
        case .allowlistOnly: return "Only these apps"
        case .allExceptExcluded: return "All apps except these"
        }
    }

    var settingsSymbol: String {
        switch self {
        case .allowlistOnly: return "checkmark.shield"
        case .allExceptExcluded: return "nosign"
        }
    }

    var settingsExplanation: String {
        switch self {
        case .allowlistOnly: return "Only the apps below quit. Browsers and editors stay open."
        case .allExceptExcluded: return "Every app quits except the ones below."
        }
    }

    /// The list this mode edits. Switching modes never touches the other list.
    var bundleIDsKeyPath: WritableKeyPath<FinderEnhancerConfig, [String]> {
        switch self {
        case .allowlistOnly: return \.autoQuitAllowlistBundleIDs
        case .allExceptExcluded: return \.autoQuitExcludedBundleIDs
        }
    }
}

/// Wait-time chips on the Auto-Quit tab, plus the Custom field's range.
enum FinderEnhancerAutoQuitDelay {
    static let presetsMs = [200, 500, 1000, 2000]
    static let range = FinderEnhancerConfig.minAutoQuitDelayMs...FinderEnhancerConfig.maxAutoQuitDelayMs
    static let customStepMs = 50

    /// "0.2 s", "0.5 s", "1 s", "1.25 s".
    static func label(ms: Int) -> String {
        if ms % 1000 == 0 { return "\(ms / 1000) s" }
        var text = String(format: "%.2f", Double(ms) / 1000)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "\(text) s"
    }

    static func isPreset(_ ms: Int) -> Bool {
        presetsMs.contains(ms)
    }

    /// Writes a wait time, clamped to the config's 200–2000 ms.
    static func set(_ ms: Int, in config: inout FinderEnhancerConfig) {
        config.autoQuitDelayMs = FinderEnhancerConfig.clampedAutoQuitDelayMs(ms)
    }
}

/// Which apps the auto-quit lists refuse, with the one-line reason shown under the list.
enum FinderEnhancerAutoQuitRules {
    /// Finder, the Dock, Toolbox and system UI apps can never be added (today's rule).
    static func rejectReason(for bundleID: String) -> String? {
        guard LastWindowQuitPolicy.isProtected(bundleID: bundleID) else { return nil }
        return "\(bundleID) is a protected system app and can't be added."
    }

    static let protectedNote = "Finder, the Dock, Toolbox and system apps never quit."
    static let safetyNote = "Apps with unsaved work still ask first. Minimized and full-screen windows keep an app open."

    static func emptyMessage(for mode: AutoQuitAppMode) -> String {
        switch mode {
        case .allowlistOnly: return "No apps yet. Nothing quits until you add one."
        case .allExceptExcluded: return "No exceptions. Every app quits when its last window closes."
        }
    }

    static func listTitle(for mode: AutoQuitAppMode) -> String {
        switch mode {
        case .allowlistOnly: return "Apps that quit"
        case .allExceptExcluded: return "Apps that stay open"
        }
    }
}

/// One-line summaries and the copy that depends on the config, kept out of the view so
/// self-tests can check them.
enum FinderEnhancerSettingsSummary {
    /// Footer of the auto-quit card, e.g. "Only 6 listed apps · 0.5 s wait".
    static func autoQuit(_ config: FinderEnhancerConfig) -> String {
        "\(appScope(config)) · \(FinderEnhancerAutoQuitDelay.label(ms: config.autoQuitDelayMs)) wait"
    }

    static func appScope(_ config: FinderEnhancerConfig) -> String {
        switch config.autoQuitMode {
        case .allowlistOnly:
            let count = config.autoQuitAllowlistBundleIDs.count
            if count == 0 { return "No apps listed" }
            return "Only \(count) listed \(count == 1 ? "app" : "apps")"
        case .allExceptExcluded:
            let count = config.autoQuitExcludedBundleIDs.count
            return count == 0 ? "All apps" : "All apps except \(count)"
        }
    }

    /// Fine-tuning disclosure summary, e.g. "Toast after cut · Back 3, forward 4".
    static func fineTuning(_ config: FinderEnhancerConfig) -> String {
        let toast = config.showCutToast ? "Toast after cut" : "No toast after cut"
        return "\(toast) · Back \(config.mouseBackButtonNumber), forward \(config.mouseForwardButtonNumber)"
    }

    static func mouseButtonsClash(_ config: FinderEnhancerConfig) -> Bool {
        config.mouseBackButtonNumber == config.mouseForwardButtonNumber
    }

    /// Subtitle of the mouse row on General; warns when both buttons share a number.
    static func mouseSubtitle(_ config: FinderEnhancerConfig) -> String {
        if mouseButtonsClash(config) {
            return "Both use button \(config.mouseBackButtonNumber). Change one in Fine-tuning."
        }
        return "Buttons \(config.mouseBackButtonNumber) and \(config.mouseForwardButtonNumber) go back and forward."
    }

    static let mouseClashWarning = "Back and forward can't share a button. Pick two numbers."
}

/// Fixed page copy, checked by the layout self-test for length and em dashes.
enum FinderEnhancerSettingsCopy {
    static let finderSectionTitle = "In Finder"
    static let finderSectionSubtitle = "Only while Finder is in front. Typing is left alone."

    static let cutTitle = "Cut and paste with ⌘ X and ⌘ V"
    static let cutSubtitle = "Moves files with Finder's own Move Item Here."
    static let returnTitle = "Return opens the selection"
    static let returnSubtitle = "Opens files and folders instead of renaming."
    static let renameTitle = "F2 renames"
    static let renameSubtitle = "Starts renaming the selected item."
    static let mouseTitle = "Mouse back and forward buttons"

    static let appsSectionTitle = "Apps"
    static let autoQuitCardTitle = "Quit apps when their last window closes"
    static let autoQuitCardDetail = "Apps with unsaved work still ask first."

    static let fineTuningTitle = "Fine-tuning"
    static let toastTitle = "Toast after cut"
    static let toastSubtitle = "Shows how many items are ready to move."
    static let backButtonTitle = "Back button"
    static let forwardButtonTitle = "Forward button"
    static let mouseButtonSubtitle = "Most mice use 3 for back and 4 for forward."

    static let offTitle = "Auto-quit is off"
    static let offDetail = "Turn it on to quit apps when their last window closes."
    static let whichAppsTitle = "Which apps"
    static let modeRowTitle = "Quit"
    static let waitTitle = "Wait"
    static let waitRowTitle = "Wait before quitting"
    static let waitRowSubtitle = "After an app's last window closes."

    /// Every subtitle-like string, for the word-count check.
    static var subtitles: [String] {
        [
            finderSectionSubtitle, cutSubtitle, returnSubtitle, renameSubtitle,
            autoQuitCardDetail, toastSubtitle, mouseButtonSubtitle, offDetail, waitRowSubtitle
        ]
        + AutoQuitAppMode.allCases.map(\.settingsExplanation)
    }

    /// Every title, for the sentence-case and em dash checks.
    static var titles: [String] {
        [
            finderSectionTitle, cutTitle, returnTitle, renameTitle, mouseTitle, appsSectionTitle,
            autoQuitCardTitle, fineTuningTitle, toastTitle, backButtonTitle, forwardButtonTitle,
            offTitle, whichAppsTitle, modeRowTitle, waitTitle, waitRowTitle
        ]
        + AutoQuitAppMode.allCases.map(\.settingsTitle)
        + AutoQuitAppMode.allCases.map(FinderEnhancerAutoQuitRules.listTitle(for:))
    }
}
