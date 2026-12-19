import Foundation

extension SelfTestRunner {
    /// Screen OCR settings page layout: tab order, deep links, presets and one-line
    /// summaries. Placeholder until the Screen OCR page is upgraded (see
    /// docs/feature-pages-upgrade-plan.md); the page's own work fills this suite in.
    static func testScreenOCRSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.screenOCR.id,
            "screen_ocr",
            "Screen OCR settings layout suite must target the Screen OCR module"
        )
    }
}
