import AppKit
import CoreGraphics

/// Finds System Settings' frontmost window for the permission drag card
/// (`docs/feature-specs/permission_drag_guide.md`). The selection and geometry are
/// pure functions over plain values so self-tests can cover multi-display layouts.
enum SystemSettingsWindowLocator {
    static let bundleIdentifier = "com.apple.systempreferences"

    /// Windows smaller than this (tool tips, small floating bits) don't count as "in front".
    static let ignoredBelowSize = CGSize(width: 320, height: 200)
    /// A System Settings window smaller than this is a sheet or alert ("Quit & Reopen"),
    /// not the pane with the app list.
    static let minimumPaneSize = CGSize(width: 560, height: 440)

    /// One `CGWindowListCopyWindowInfo` entry. `bounds` is in CoreGraphics global
    /// coordinates (origin at the primary screen's top-left, y down).
    struct WindowInfo: Equatable {
        let number: Int
        let ownerPID: pid_t
        let layer: Int
        let bounds: CGRect
        /// Needs Screen Recording to be readable; nil otherwise.
        let title: String?
    }

    /// The System Settings window that's in front, already in AppKit coordinates.
    struct SettingsWindow: Equatable {
        let number: Int
        let frame: CGRect
        let title: String?
    }

    // MARK: Selection

    /// The first normal (layer 0) window of a useful size, if System Settings owns it and
    /// it's large enough to be a pane. Toolbox's own floating panels sit above layer 0 and
    /// are skipped by the layer check.
    static func frontmostSettingsWindow(
        in windows: [WindowInfo],
        settingsPIDs: Set<pid_t>
    ) -> WindowInfo? {
        for window in windows where window.layer == 0 {
            guard window.bounds.width >= ignoredBelowSize.width,
                  window.bounds.height >= ignoredBelowSize.height else {
                continue
            }
            guard settingsPIDs.contains(window.ownerPID),
                  window.bounds.width >= minimumPaneSize.width,
                  window.bounds.height >= minimumPaneSize.height else {
                return nil
            }
            return window
        }
        return nil
    }

    // MARK: Geometry

    /// CoreGraphics global rect → AppKit global rect. Both share the primary screen's
    /// origin; only the y axis flips.
    static func appKitFrame(fromCG rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryScreenHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// The visible frame of the screen that holds most of `frame`. Falls back to the first
    /// screen when `frame` is off every screen.
    static func visibleFrame(
        containing frame: CGRect,
        screens: [(frame: CGRect, visibleFrame: CGRect)]
    ) -> CGRect? {
        var best: (area: CGFloat, visible: CGRect)?
        for screen in screens {
            let overlap = screen.frame.intersection(frame)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if best == nil || area > best!.area {
                best = (area, screen.visibleFrame)
            }
        }
        return best?.visible
    }

    // MARK: Live read

    /// Reads the live window list. Cheap enough for a 5 Hz timer (no images, on-screen only).
    @MainActor
    static func current() -> SettingsWindow? {
        let settingsPIDs = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
                .filter { !$0.isTerminated }
                .map(\.processIdentifier)
        )
        guard !settingsPIDs.isEmpty else { return nil }
        let windows = liveWindows()
        guard let match = frontmostSettingsWindow(in: windows, settingsPIDs: settingsPIDs),
              let primaryHeight = NSScreen.screens.first?.frame.height else {
            return nil
        }
        return SettingsWindow(
            number: match.number,
            frame: appKitFrame(fromCG: match.bounds, primaryScreenHeight: primaryHeight),
            title: match.title
        )
    }

    /// Every on-screen window, front to back. Bounds and owners need no permission.
    static func liveWindows() -> [WindowInfo] {
        let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        return raw.compactMap(windowInfo(from:))
    }

    @MainActor
    static var isSettingsRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .contains { !$0.isTerminated }
    }

    private static func windowInfo(from entry: [String: Any]) -> WindowInfo? {
        guard let number = entry[kCGWindowNumber as String] as? Int,
              let pid = entry[kCGWindowOwnerPID as String] as? Int,
              let layer = entry[kCGWindowLayer as String] as? Int,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
            return nil
        }
        let title = (entry[kCGWindowName as String] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return WindowInfo(number: number, ownerPID: pid_t(pid), layer: layer, bounds: bounds, title: title)
    }
}
