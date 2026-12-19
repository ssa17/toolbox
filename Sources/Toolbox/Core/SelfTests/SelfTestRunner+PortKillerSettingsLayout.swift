import Foundation

extension SelfTestRunner {
    /// Port Killer settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Port Killer page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testPortKillerSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.portKiller.id,
            "port_killer",
            "Port Killer settings layout suite must target the Port Killer module"
        )
    }
}
