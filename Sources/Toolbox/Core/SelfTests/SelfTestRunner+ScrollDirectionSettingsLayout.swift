import Foundation

extension SelfTestRunner {
    /// Scroll Direction settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Scroll Direction page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testScrollDirectionSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.scrollDirection.id,
            "scroll_direction",
            "Scroll Direction settings layout suite must target the Scroll Direction module"
        )
    }
}
