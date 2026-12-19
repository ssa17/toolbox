import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Dock settings page.
    static func snapshotDockPage(outURL: URL) {
        let navModule = NavigationState()
        navModule.selection = .module("dock_minimize")
        navModule.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navModule),
            size: NSSize(width: 940, height: 820),
            to: outURL.appendingPathComponent("module_dock.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navModule),
            size: NSSize(width: 820, height: 900),
            to: outURL.appendingPathComponent("module_dock_minwidth.png")
        )
    }
}
