import Foundation

extension SelfTestRunner {
    /// Window Switcher settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Window Switcher page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testWindowSwitcherSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.windowSwitcher.id,
            "window_switcher",
            "Window Switcher settings layout suite must target the Window Switcher module"
        )
    }
}
