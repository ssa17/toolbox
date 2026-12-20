import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Scroll Direction settings page: the first screen in the main window, the page with the
    /// test pad open, and the full page height.
    static func snapshotScrollDirectionPage(outURL: URL) {
        let module = ModuleRegistry.shared.scrollDirection

        saveFeaturePageSnapshot(moduleID: module.id, file: "module_scroll", outURL: outURL)
        saveSettingsTabSnapshot(
            ScrollDirectionSettingsView(module: module, showTestPad: true),
            file: "module_scroll_test_pad",
            outURL: outURL
        )
        saveSettingsTabSnapshot(
            ScrollDirectionSettingsView(module: module, showTestPad: true),
            file: "module_scroll_test_pad_narrow",
            outURL: outURL,
            height: 900,
            width: 460
        )
        saveFullHeightSnapshot(
            ScrollDirectionSettingsView(module: module),
            file: "module_scroll_full",
            outURL: outURL
        )
    }
}
