import Foundation

extension SelfTestRunner {
    /// Finder Enhancer settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Finder Enhancer page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testFinderEnhancerSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.finderEnhancer.id,
            "finder_enhancer",
            "Finder Enhancer settings layout suite must target the Finder Enhancer module"
        )
    }
}
