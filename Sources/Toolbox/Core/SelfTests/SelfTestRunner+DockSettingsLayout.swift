import Foundation

extension SelfTestRunner {
    /// Dock settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Dock page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testDockSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.dockMinimize.id,
            "dock_minimize",
            "Dock settings layout suite must target the Dock module"
        )
    }
}
