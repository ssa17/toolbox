import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Custom Commands settings page.
    static func snapshotCustomCommandsPage(outURL: URL) {
        let navCommands = NavigationState()
        navCommands.selection = .module("custom_commands")
        navCommands.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCommands),
            size: NSSize(width: 940, height: 720),
            to: outURL.appendingPathComponent("module_custom_commands.png")
        )
    }
}
