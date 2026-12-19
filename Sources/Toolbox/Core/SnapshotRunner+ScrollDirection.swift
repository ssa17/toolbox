import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Scroll Direction settings page.
    static func snapshotScrollDirectionPage(outURL: URL) {
        let navScroll = NavigationState()
        navScroll.selection = .module("scroll_direction")
        navScroll.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScroll),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("module_scroll.png")
        )
    }
}
