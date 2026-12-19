import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Screen OCR settings page: first screen, full height, min width, Screen Recording
    /// denied (shortcut on: container banner; shortcut off: the capture card's row), and
    /// the empty recent list.
    static func snapshotScreenOCRPage(outURL: URL) {
        let configManager = ConfigManager.shared
        let permissions = PermissionsManager.shared
        let ocrModule = ModuleRegistry.shared.screenOCR
        let savedOCRConfig = configManager.config.screenOCR
        let savedSimulatedGrant = permissions.simulatedScreenRecordingGranted

        // Five captures so the Recent section shows its "Show all (5)" button.
        let now = Date()
        ocrModule.replaceRecentCaptures([
            RecentOCRCapture(
                id: "snap-qr",
                text: "https://github.com/toolbox/releases",
                lineCount: 1,
                isQR: true,
                createdAt: now
            ),
            RecentOCRCapture(
                id: "snap-text",
                text: "EADDRINUSE: address already in use 127.0.0.1:5173\nnode:events:1796\n(Use `node --trace-uncaught` to show where the code was most likely originated)",
                lineCount: 3,
                isQR: false,
                createdAt: now.addingTimeInterval(-90)
            ),
            RecentOCRCapture(
                id: "snap-invoice",
                text: "Invoice #20481 · Due 12 Jan 2027",
                lineCount: 1,
                isQR: false,
                createdAt: now.addingTimeInterval(-600)
            ),
            RecentOCRCapture(
                id: "snap-error",
                text: "error: cannot find 'ScreenOCRSettingsSummary' in scope",
                lineCount: 1,
                isQR: false,
                createdAt: now.addingTimeInterval(-1800)
            ),
            RecentOCRCapture(
                id: "snap-wifi",
                text: "WIFI:S:Guest;T:WPA;P:hunter2;;",
                lineCount: 1,
                isQR: true,
                createdAt: now.addingTimeInterval(-3600)
            )
        ])

        // Pin Screen Recording: the real TCC grant varies between machines.
        configManager.config.screenOCR.enabled = true
        permissions.setSimulatedScreenRecordingGranted(true)

        saveFeaturePageSnapshot(moduleID: "screen_ocr", file: "module_screen_ocr", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: "screen_ocr",
            file: "module_screen_ocr_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 1100)
        )
        saveFullHeightSnapshot(
            ScreenOCRSettingsView(module: ocrModule, showAllRecent: true, showFineTuning: true),
            file: "module_screen_ocr_full",
            outURL: outURL
        )

        // Screen Recording denied, shortcut on: the container's banner asks.
        permissions.setSimulatedScreenRecordingGranted(false)
        saveFeaturePageSnapshot(moduleID: "screen_ocr", file: "module_screen_ocr_denied", outURL: outURL)

        // Denied with the shortcut off: no banner, so the capture card asks instead.
        configManager.config.screenOCR.enabled = false
        saveFeaturePageSnapshot(moduleID: "screen_ocr", file: "module_screen_ocr_denied_shortcut_off", outURL: outURL)

        // Granted, no captures yet.
        permissions.setSimulatedScreenRecordingGranted(true)
        configManager.config.screenOCR.enabled = true
        ocrModule.replaceRecentCaptures([])
        saveSettingsTabSnapshot(
            ScreenOCRSettingsView(module: ocrModule),
            file: "module_screen_ocr_empty",
            outURL: outURL
        )

        configManager.config.screenOCR = savedOCRConfig
        permissions.setSimulatedScreenRecordingGranted(savedSimulatedGrant)
    }
}
