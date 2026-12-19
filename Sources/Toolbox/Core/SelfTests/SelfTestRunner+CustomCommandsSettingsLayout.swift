import Foundation

extension SelfTestRunner {
    /// Custom Commands settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Custom Commands page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testCustomCommandsSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.customCommands.id,
            "custom_commands",
            "Custom Commands settings layout suite must target the Custom Commands module"
        )
    }
}
