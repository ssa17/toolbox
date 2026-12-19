import Foundation

/// Whether the settings page's "Capture Now" button can run, and why not.
enum ScreenOCRCaptureAvailability: Equatable {
    case ready
    /// A capture, recognition, or the developer pipeline test is already running.
    case busy
    /// Toolbox is paused (the container shows the paused notice).
    case paused
    /// Screen Recording is missing (the container banner, or the capture card's
    /// Screen Recording row while the shortcut is off, asks for it).
    case needsScreenRecording

    var isEnabled: Bool { self == .ready }

    /// Tooltip for the button, so a disabled button still says why.
    var help: String {
        switch self {
        case .ready: return "Drag over an area to copy its text"
        case .busy: return "A capture is already running"
        case .paused: return "Resume Toolbox to capture"
        case .needsScreenRecording: return "Allow Screen Recording to capture"
        }
    }
}

/// One-line texts and list rules for the Screen OCR settings page (G10: summaries live in
/// model code so self-tests can cover them).
enum ScreenOCRSettingsSummary {
    /// Recent captures shown before "Show all (n)".
    static let collapsedRecentLimit = 3

    static func captureAvailability(
        appEnabled: Bool,
        screenRecordingGranted: Bool,
        isCaptureInFlight: Bool
    ) -> ScreenOCRCaptureAvailability {
        if !appEnabled { return .paused }
        if !screenRecordingGranted { return .needsScreenRecording }
        if isCaptureInFlight { return .busy }
        return .ready
    }

    /// Status line of the shortcut quick row in the capture card.
    static func shortcutStatus(_ cfg: ScreenOCRConfig) -> String {
        if cfg.shortcut.isEmpty { return "No keys set. Capture Now still works." }
        return cfg.enabled ? "Works from any app." : "Off. Capture Now still works."
    }

    /// Whether the shortcut quick row looks "on".
    static func isShortcutActive(_ cfg: ScreenOCRConfig) -> Bool {
        cfg.enabled && !cfg.shortcut.isEmpty
    }

    /// The container's permission banner only asks for Screen Recording while the shortcut
    /// is on (`permissionNeeds`). With the shortcut off, the capture card asks instead, so
    /// "Capture Now" never ends up disabled with nowhere to grant access.
    static func showsOnDemandPermissionRow(_ cfg: ScreenOCRConfig, screenRecordingGranted: Bool) -> Bool {
        !cfg.enabled && !screenRecordingGranted
    }

    /// Summary line of the collapsed Fine-tuning card.
    static func fineTuning(_ cfg: ScreenOCRConfig) -> String {
        cfg.showToast ? "Confirmation toast on." : "Confirmation toast off."
    }

    /// The captures the Recent section lists: the newest three, or all of them.
    static func visibleCaptures(_ captures: [RecentOCRCapture], showAll: Bool) -> [RecentOCRCapture] {
        showAll ? captures : Array(captures.prefix(collapsedRecentLimit))
    }

    /// Title of the expand/collapse button, or nil when every capture already shows.
    static func showAllTitle(count: Int, showAll: Bool) -> String? {
        guard count > collapsedRecentLimit else { return nil }
        return showAll ? "Show fewer" : "Show all (\(count))"
    }

    /// Small tag under a recent capture: "QR code", "1 line", "3 lines".
    static func captureKindLabel(_ capture: RecentOCRCapture) -> String {
        if capture.isQR { return "QR code" }
        return "\(capture.lineCount) \(capture.lineCount == 1 ? "line" : "lines")"
    }
}
