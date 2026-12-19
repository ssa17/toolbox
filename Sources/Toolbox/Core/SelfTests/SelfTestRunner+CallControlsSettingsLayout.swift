import Foundation

extension SelfTestRunner {
    /// Call Controls settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Call Controls page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testCallControlsSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.callControls.id,
            "call_controls",
            "Call Controls settings layout suite must target the Call Controls module"
        )
    }
}
