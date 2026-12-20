import AppKit

/// Where the permission drag card is in its life (`docs/feature-specs/permission_drag_guide.md`).
enum PermissionHelperPhase: Equatable {
    /// Opened System Settings; waiting for its window to come to the front. Card not shown yet.
    case waitingForSettings
    /// System Settings is in front; the card sits under its app list.
    case showing
    /// The user is dragging Toolbox's icon; the card stays put even if Settings loses the front.
    case dragging
    /// The permission was granted; the card shows a check, then closes.
    case granted
}

/// The pane each privacy URL opens, so the one place that opens System Settings can show the card.
enum PermissionHelperRoute {
    static func kind(forSettingsURL url: URL) -> ModulePermissionNeed.Kind? {
        let text = url.absoluteString
        if text.contains("Privacy_Accessibility") { return .accessibility }
        if text.contains("Privacy_ScreenCapture") { return .screenRecording }
        if text.contains("Privacy_ListenEvent") { return .inputMonitoring }
        return nil
    }
}

/// Card placement next to System Settings. The inset numbers fit the Privacy & Security
/// layout: a sidebar of about 243 pt on the left, the app list in the rest of the window.
enum PermissionHelperPlacement {
    static let listLeadingInset: CGFloat = 243
    static let listTrailingInset: CGFloat = 20
    /// How far the card's top reaches up into the Settings window from its bottom edge.
    static let overlapIntoSettings: CGFloat = 44
    static let screenMargin: CGFloat = 12

    /// Centered under the app list column, its top 44 pt inside Settings' bottom edge,
    /// kept fully on the screen that holds Settings.
    static func cardFrame(settingsFrame: CGRect, cardSize: CGSize, visibleFrame: CGRect) -> CGRect {
        let listCenterX = settingsFrame.minX
            + (settingsFrame.width + listLeadingInset - listTrailingInset) / 2
        var x = (listCenterX - cardSize.width / 2).rounded()
        var y = (settingsFrame.minY + overlapIntoSettings - cardSize.height).rounded()
        let maxX = visibleFrame.maxX - cardSize.width - screenMargin
        let maxY = visibleFrame.maxY - cardSize.height - screenMargin
        x = min(max(x, visibleFrame.minX + screenMargin), maxX)
        y = min(max(y, visibleFrame.minY + screenMargin), maxY)
        return CGRect(origin: CGPoint(x: x, y: y), size: cardSize)
    }
}

/// Decides, on each tick, whether the card waits, follows System Settings, hides, or closes.
struct PermissionHelperTracker {
    /// How long to wait for System Settings to come to the front after opening it.
    static let startupGrace: TimeInterval = 6
    /// The pane title is pinned once the card has been up this long (a cold launch shows
    /// "Privacy & Security" first, then the pane).
    static let titlePinDelay: TimeInterval = 1
    /// Gives up when Settings stays behind other windows this long.
    static let hiddenTimeout: TimeInterval = 180

    enum Decision: Equatable {
        /// Not shown yet; keep waiting.
        case wait
        /// Show (or move) the card next to this Settings frame (AppKit coordinates).
        case follow(CGRect)
        /// Settings isn't in front; hide the card but keep tracking.
        case hide
        /// Leave the card where it is.
        case keep
        case close
    }

    private(set) var phase: PermissionHelperPhase = .waitingForSettings
    let startedAt: Date
    private(set) var windowNumber: Int?
    private(set) var pinnedTitle: String?
    private(set) var shownSince: Date?
    private(set) var lastVisibleAt: Date?

    init(startedAt: Date) {
        self.startedAt = startedAt
    }

    mutating func beginDrag() {
        if phase == .showing { phase = .dragging }
    }

    mutating func endDrag() {
        if phase == .dragging { phase = .showing }
    }

    mutating func step(
        settings: SystemSettingsWindowLocator.SettingsWindow?,
        settingsRunning: Bool,
        granted: Bool,
        now: Date
    ) -> Decision {
        if granted || phase == .granted {
            let wasShown = phase != .waitingForSettings
            phase = .granted
            // Granted before the card ever appeared: nothing to celebrate on screen.
            guard wasShown else { return .close }
            return settings.map { .follow($0.frame) } ?? .keep
        }

        guard phase != .waitingForSettings else {
            guard let settings else {
                return now.timeIntervalSince(startedAt) > Self.startupGrace ? .close : .wait
            }
            phase = .showing
            windowNumber = settings.number
            shownSince = now
            lastVisibleAt = now
            return .follow(settings.frame)
        }

        guard settingsRunning else { return .close }
        guard let settings else {
            if phase == .dragging { return .keep }
            if let lastVisibleAt, now.timeIntervalSince(lastVisibleAt) > Self.hiddenTimeout {
                return .close
            }
            return .hide
        }
        // A different Settings window, or the user moved to another pane.
        if settings.number != windowNumber { return .close }
        if let pinnedTitle, let title = settings.title, title != pinnedTitle { return .close }
        if pinnedTitle == nil, let title = settings.title, let shownSince,
           now.timeIntervalSince(shownSince) >= Self.titlePinDelay {
            pinnedTitle = title
        }
        lastVisibleAt = now
        return .follow(settings.frame)
    }
}

/// Card copy, kept short and in one place.
enum PermissionHelperSummary {
    static func title(for kind: ModulePermissionNeed.Kind) -> String {
        kind.title
    }

    static func badge(granted: Bool) -> String {
        granted ? "Granted" : "Not granted"
    }

    static func detail(appName: String, granted: Bool) -> String {
        granted ? "\(appName) can use it now." : "Turn on the switch next to \(appName)."
    }

    static let wellCaption = "Not in the list? Drag it in."
    static let waitingStatus = "Waiting for the switch"
    static let grantedStatus = "All set"
    static let finderLink = "Show in Finder"
    static let doneLink = "Done"
    static let dragHelp = "Drag into System Settings, or click to show in Finder"
    static let closeHelp = "Close"
    static let successCaption = "You can close System Settings."

    static func successTitle(for kind: ModulePermissionNeed.Kind) -> String {
        "\(kind.title) is on"
    }

    /// Same symbols as the permission rows on Settings & About.
    static func symbol(for kind: ModulePermissionNeed.Kind) -> String {
        switch kind {
        case .accessibility: return "hand.raised.fill"
        case .screenRecording: return "text.viewfinder"
        case .inputMonitoring: return "keyboard"
        }
    }

    static var appName: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? "Toolbox"
    }
}
