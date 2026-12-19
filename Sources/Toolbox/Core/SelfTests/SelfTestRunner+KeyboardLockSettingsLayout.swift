import Foundation

extension SelfTestRunner {
    /// Keyboard Lock settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Keyboard Lock page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testKeyboardLockSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.cleanLock.id,
            "clean_lock",
            "Keyboard Lock settings layout suite must target the Keyboard Lock module"
        )
    }
}
