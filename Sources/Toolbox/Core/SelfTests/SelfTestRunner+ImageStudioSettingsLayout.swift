import Foundation

extension SelfTestRunner {
    /// Image Studio settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Image Studio page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testImageStudioSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.imageCompressor.id,
            "image_compressor",
            "Image Studio settings layout suite must target the Image Studio module"
        )
    }
}
