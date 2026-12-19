import Foundation

extension SelfTestRunner {
    /// Keep Awake settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Keep Awake page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testKeepAwakeSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.keepAwake.id,
            "keep_awake",
            "Keep Awake settings layout suite must target the Keep Awake module"
        )
    }
}
