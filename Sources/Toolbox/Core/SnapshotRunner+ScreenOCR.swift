import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Screen OCR settings page.
    static func snapshotScreenOCRPage(outURL: URL) {
        let registry = ModuleRegistry.shared

        // Seed a couple of recent captures so the Screen OCR settings page renders richly.
        let ocrModule = registry.screenOCR
        ocrModule.replaceRecentCaptures([
            RecentOCRCapture(
                id: "snap-qr",
                text: "https://github.com/toolbox/releases",
                lineCount: 1,
                isQR: true,
                createdAt: Date()
            ),
            RecentOCRCapture(
                id: "snap-text",
                text: "EADDRINUSE: address already in use 127.0.0.1:5173\nnode:events:1796\n(Use `node --trace-uncaught` to show where the code was most likely originated)",
                lineCount: 3,
                isQR: false,
                createdAt: Date()
            )
        ])
        // Pin the Screen Recording badge to a deterministic state: the module otherwise
        // reflects the machine's real TCC grant, which varies between CI boxes and laptops.
        ocrModule.setScreenRecordingGrantedForTesting(true)

        let navScreenOCR = NavigationState()
        navScreenOCR.selection = .module("screen_ocr")
        navScreenOCR.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScreenOCR),
            size: NSSize(width: 940, height: 920),
            to: outURL.appendingPathComponent("module_screen_ocr.png")
        )
        ocrModule.replaceRecentCaptures([])
    }
}
