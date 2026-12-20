import AppKit
import ApplicationServices

/// System Settings and TCC window helpers shared by the permission flows.
extension PermissionsManager {
    static func openSystemSettings(primaryURL: URL, fallbackURL: URL) {
        guard !isRunningInDiagnosticMode else { return }
        if NSApp.isActive,
           let settingsApp = NSWorkspace.shared.runningApplications.first(where: {
               $0.bundleIdentifier == "com.apple.systempreferences" && !$0.isTerminated
           }) {
            NSApp.yieldActivation(to: settingsApp)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(primaryURL, configuration: config) { _, error in
            if error != nil {
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(fallbackURL)
                }
            }
        }
        // Every privacy pane Toolbox opens gets the drag card, whichever button opened it.
        if let kind = PermissionHelperRoute.kind(forSettingsURL: primaryURL) {
            PermissionHelperPanelController.shared.show(kind)
        }
    }

    /// Detects whether macOS is currently displaying a TCC permission prompt window
    /// (typically owned by `UserNotificationCenter`, `CoreServicesUIAgent`, or `universalAccessAuthWarn`).
    static func hasSystemPermissionPromptWindow() -> Bool {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let promptOwners: Set<String> = [
            "UserNotificationCenter",
            "CoreServicesUIAgent",
            "universalAccessAuthWarn"
        ]
        for window in info {
            guard let owner = window[kCGWindowOwnerName as String] as? String,
                  promptOwners.contains(owner) else {
                continue
            }
            if let boundsDict = window[kCGWindowBounds as String] as? [String: Any],
               let width = boundsDict["Width"] as? Double,
               let height = boundsDict["Height"] as? Double,
               width > 120 && height > 60 {
                return true
            }
        }
        return false
    }

    /// Detects whether System Settings is currently presenting a modal alert sheet
    /// (such as macOS's "Quit & Reopen / Later" prompt after enabling Screen Recording).
    static func hasSystemSettingsAlertSheet() -> Bool {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var settingsWindowCount = 0
        for window in info {
            guard let owner = window[kCGWindowOwnerName as String] as? String,
                  owner == "System Settings" || owner == "System Preferences" else {
                continue
            }
            guard let boundsDict = window[kCGWindowBounds as String] as? [String: Any],
                  let width = boundsDict["Width"] as? Double,
                  let height = boundsDict["Height"] as? Double,
                  width > 120 && height > 80 else {
                continue
            }
            settingsWindowCount += 1
            if width <= 520 && height <= 450 {
                return true
            }
        }
        return settingsWindowCount >= 2
    }

    nonisolated static func clearUniversalAccessWarningSuppression(
        bundleID: String,
        bundlePath: String,
        executablePath: String
    ) {
        let domain = "com.apple.universalaccessAuthWarning" as CFString
        let baseKeys = [bundleID, bundlePath, executablePath].filter { !$0.isEmpty }
        var allKeys: [String] = []
        for base in baseKeys {
            allKeys.append(base)
            for prefix in 0...4 {
                allKeys.append("\(prefix)::\(base)")
            }
        }
        for key in allKeys {
            CFPreferencesSetValue(
                key as CFString,
                nil,
                domain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            )
        }
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}
