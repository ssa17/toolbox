import Foundation

extension SelfTestRunner {
    /// Hyper Key settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Hyper Key page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testHyperKeySettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.hyperKey.id,
            "hyper_key",
            "Hyper Key settings layout suite must target the Hyper Key module"
        )
    }
}
