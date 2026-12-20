import AppKit
import SwiftUI

/// What a toast means. Picks its colour from the colour roles and its fallback icon, and
/// how long it stays up. `accent` is a feature's own colour for plain "done" toasts
/// (Window Snapper indigo, Image Compressor teal…), so you can tell which feature acted.
enum HUDToastTone: Equatable {
    case success
    case info
    case warning
    case permission
    case error
    case neutral
    case accent(Color)

    var color: Color {
        switch self {
        case .success: return .toolboxSuccess
        case .info: return .toolboxInfo
        case .warning: return .toolboxWarning
        case .permission: return .toolboxPermission
        case .error: return .toolboxDanger
        case .neutral: return .secondary
        case .accent(let color): return color
        }
    }

    var defaultSymbol: String {
        switch self {
        case .success, .accent: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .permission: return "lock.shield.fill"
        case .error: return "xmark.octagon.fill"
        case .neutral: return "circle.fill"
        }
    }

    /// Warnings, missing permissions and failures stay up longer than confirmations.
    var needsAttention: Bool {
        switch self {
        case .warning, .permission, .error: return true
        default: return false
        }
    }
}

/// One button on a toast. A toast with an action becomes a card that takes clicks;
/// every other toast stays click-through.
struct HUDToastAction {
    let title: String
    let perform: @MainActor () -> Void

    /// Opens the permission's pane in System Settings, which also brings up the drag card.
    static func turnOn(_ kind: ModulePermissionNeed.Kind) -> HUDToastAction {
        HUDToastAction(title: "Turn on") {
            PermissionsManager.shared.openPermissionSettings(kind)
        }
    }
}

enum HUDToastLayout: Equatable {
    /// The quick confirmation: one line, click-through.
    case pill
    /// Wrapping text plus a button and a close button; takes clicks.
    case card
}

extension HUDToastTone {
    /// The word on the island's status chip; nil shows the glyph alone.
    var islandStatus: String? {
        switch self {
        case .success: return "Done"
        case .warning: return "Check"
        case .error: return "Failed"
        case .permission: return "Needs access"
        case .info, .neutral, .accent: return nil
        }
    }
}

struct HUDToastContent: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let symbol: String
    let tone: HUDToastTone
    let isLoading: Bool
    let action: HUDToastAction?
    var style: HUDToastStyle = .classic
    /// The size the panel settles at; set once measured.
    var size: CGSize = .zero
    /// When it was made; animated rims run from here.
    var shownAt = Date()
    /// The notch it wraps, for the island style; set when presented.
    var island: HUDToastIslandMetrics?

    var layout: HUDToastLayout { action == nil ? .pill : .card }

    var hasSubtitle: Bool { !(subtitle?.isEmpty ?? true) }

    /// What VoiceOver reads when the toast appears.
    var announcement: String {
        [title, subtitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

extension HUDToast {
    // MARK: Timing

    /// How long a toast stays up when the caller doesn't say: 2 s for a short confirmation,
    /// 3.5 s for anything that needs attention, plus reading time past six words, capped.
    /// A toast with a button stays at least 6 s (and pauses while hovered).
    static func readingDuration(
        title: String,
        subtitle: String?,
        tone: HUDToastTone,
        hasAction: Bool
    ) -> TimeInterval {
        let words = ([title, subtitle ?? ""].joined(separator: " "))
            .split(whereSeparator: \.isWhitespace).count
        let base = tone.needsAttention ? attentionDuration : defaultDuration
        let reading = base + Double(max(0, words - 6)) * secondsPerExtraWord
        return hasAction ? min(max(reading, actionMinimumDuration), 10) : min(reading, 6)
    }

    // MARK: Placement

    /// The visible frame to show a toast on: the screen holding the window you're working
    /// in, else the one under the pointer, else the first. `focusedWindow` and `mouse` are
    /// AppKit global coordinates.
    static func preferredVisibleFrame(
        focusedWindow: CGRect?,
        mouse: CGPoint,
        screens: [(frame: CGRect, visibleFrame: CGRect)]
    ) -> CGRect? {
        if let window = focusedWindow,
           screens.contains(where: { $0.frame.intersects(window) }),
           let visible = SystemSettingsWindowLocator.visibleFrame(containing: window, screens: screens) {
            return visible
        }
        if let underMouse = screens.first(where: { $0.frame.contains(mouse) }) {
            return underMouse.visibleFrame
        }
        return screens.first?.visibleFrame
    }

    /// The frontmost normal window of `pid`, in AppKit coordinates. `windows` is front to back.
    static func focusedWindowFrame(
        in windows: [SystemSettingsWindowLocator.WindowInfo],
        ownerPID: pid_t,
        primaryScreenHeight: CGFloat
    ) -> CGRect? {
        guard let window = windows.first(where: {
            $0.ownerPID == ownerPID && $0.layer == 0 && $0.bounds.width >= 120 && $0.bounds.height >= 80
        }) else { return nil }
        return SystemSettingsWindowLocator.appKitFrame(fromCG: window.bounds, primaryScreenHeight: primaryScreenHeight)
    }

    @MainActor
    static func liveVisibleFrame() -> CGRect? {
        let screens = NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) }
        var focused: CGRect?
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let primaryHeight = NSScreen.screens.first?.frame.height {
            focused = focusedWindowFrame(
                in: SystemSettingsWindowLocator.liveWindows(),
                ownerPID: pid,
                primaryScreenHeight: primaryHeight
            )
        }
        return preferredVisibleFrame(focusedWindow: focused, mouse: NSEvent.mouseLocation, screens: screens)
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
    }

    /// The screen whose visible frame `liveVisibleFrame()` picked.
    static func liveScreen() -> NSScreen? {
        guard let visible = liveVisibleFrame() else { return NSScreen.main ?? NSScreen.screens.first }
        return NSScreen.screens.first { $0.visibleFrame == visible } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Top-center placement: horizontally centered, clamped within `screenHorizontalMargin`,
    /// with `topInset` of space above the toast.
    static func defaultTopCenterFrame(forSize size: NSSize, inVisibleFrame frame: NSRect) -> NSRect {
        HUDToastPlacement.standard.frame(forSize: size, inVisibleFrame: frame)
    }
}
