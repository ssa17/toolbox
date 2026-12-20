import Foundation

/// Card titles, symbols and one-line summaries for the Dock Click to Minimize page.
/// Kept in model code so self-tests cover the copy (plan G10).
enum DockSettingsSummary {
    /// Short card title for each click action.
    static func actionTitle(_ mode: DockActionMode) -> String {
        switch mode {
        case .hideApp: return "Hide"
        case .sendToBack: return "Send behind"
        case .minimizeAll: return "Minimize all"
        case .minimizeFrontWindow: return "Minimize front"
        }
    }

    static func actionSymbol(_ mode: DockActionMode) -> String {
        switch mode {
        case .hideApp: return "eye.slash.fill"
        case .sendToBack: return "square.2.layers.3d.bottom.filled"
        case .minimizeAll: return "rectangle.stack.badge.minus"
        case .minimizeFrontWindow: return "rectangle.badge.minus"
        }
    }

    /// The one caption under the action cards: what the selected action does.
    static func actionCaption(_ mode: DockActionMode) -> String {
        mode.explanation
    }

    /// Sentence-case label for the Click segmented control.
    static func clickLabel(_ mode: DockClickMode) -> String {
        switch mode {
        case .singleClick: return "Single click"
        case .doubleClick: return "Double click"
        }
    }

    static func clickSymbol(_ mode: DockClickMode) -> String {
        switch mode {
        case .singleClick: return "cursorarrow.click"
        case .doubleClick: return "cursorarrow.click.2"
        }
    }

    static let excludedAppsTitle = "Excluded apps"
    static let excludedAppsEmpty = "Works in every app, including Finder."

    /// Summary line of the collapsed excluded-apps card.
    static func excludedApps(_ bundleIDs: [String]) -> String {
        switch bundleIDs.count {
        case 0: return excludedAppsEmpty
        case 1: return "1 app keeps the normal Dock click."
        default: return "\(bundleIDs.count) apps keep the normal Dock click."
        }
    }

    static let modifierRowTitle = "Modifier keys keep the normal click"
    static let modifierRowSubtitle = "Hold ⌘ ⌥ ⌃ or ⇧ while clicking the Dock."

    /// Summary line of the collapsed Fine-tuning card.
    static func fineTuning(_ config: DockMinimizeConfig) -> String {
        config.ignoreModifiedClicks
            ? "Hold ⌘ ⌥ ⌃ ⇧ for the normal Dock click."
            : "Modifier keys don't change the click action."
    }
}
