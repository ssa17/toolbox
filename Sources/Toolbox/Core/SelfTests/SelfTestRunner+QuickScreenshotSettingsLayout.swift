import Foundation

extension SelfTestRunner {
    /// Quick Screenshot settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Quick Screenshot page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testQuickScreenshotSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.quickScreenshot.id,
            "quick_screenshot",
            "Quick Screenshot settings layout suite must target the Quick Screenshot module"
        )
    }
}
