import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Quick Screenshot settings page (first screen, min width, large text, Screen Recording
    /// denied with the shortcut on and off, each tab, Fine-tuning open, the disabled states)
    /// and the editor.
    static func snapshotQuickScreenshot(outURL: URL) {
        snapshotQuickScreenshotPage(outURL: outURL)
        snapshotQuickScreenshotEditor(outURL: outURL)
    }

    private static func snapshotQuickScreenshotPage(outURL: URL) {
        let configManager = ConfigManager.shared
        let permissions = PermissionsManager.shared
        let module = ModuleRegistry.shared.quickScreenshot
        let savedConfig = configManager.config.quickScreenshot
        let savedTextSize = configManager.config.general.textSize
        let savedSimulatedGrant = permissions.simulatedScreenRecordingGranted

        // Pin Screen Recording: the real TCC grant varies between machines.
        var cfg = QuickScreenshotConfig()
        cfg.enabled = true
        configManager.config.quickScreenshot = cfg
        permissions.setSimulatedScreenRecordingGranted(true)

        // First screen (the acceptance image), the narrowest window, and large text.
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_quick_screenshot", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_quick_screenshot_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 1000)
        )
        configManager.config.general.textSize = .large
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_quick_screenshot_large_text", outURL: outURL)
        configManager.config.general.textSize = savedTextSize

        // Screen Recording denied, shortcut on: the container's banner; Capture Now disabled.
        permissions.setSimulatedScreenRecordingGranted(false)
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_quick_screenshot_denied", outURL: outURL)

        // Denied with the shortcut off: the container's slim optional line.
        configManager.config.quickScreenshot.enabled = false
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_quick_screenshot_denied_shortcut_off",
            outURL: outURL
        )
        permissions.setSimulatedScreenRecordingGranted(true)
        configManager.config.quickScreenshot = cfg

        // General with Fine-tuning open.
        saveSettingsTabSnapshot(
            QuickScreenshotSettingsView(module: module, showFineTuning: true),
            file: "module_quick_screenshot_fine_tuning",
            outURL: outURL,
            height: 820
        )

        // Editor and Saving tabs with the defaults (strength live, box color and backdrop
        // disabled; JPEG quality disabled for PNG; Reset disabled).
        saveSettingsTabSnapshot(
            QuickScreenshotSettingsView(module: module, initialTab: .editor),
            file: "module_quick_screenshot_editor_tab",
            outURL: outURL,
            height: 980
        )
        saveSettingsTabSnapshot(
            QuickScreenshotSettingsView(module: module, initialTab: .saving),
            file: "module_quick_screenshot_saving_tab",
            outURL: outURL,
            height: 480
        )

        // Customized: Copy to clipboard (close after copy disabled), Solid box, frame on,
        // JPEG with a custom quality and folder; narrow content width.
        var custom = cfg
        custom.openEditorAfterCapture = false
        custom.defaultTool = .lastUsed
        custom.defaultRedactMode = .solidBlack
        custom.toolPresets.beautify.enabled = true
        custom.toolPresets.beautify.backdrop = .sunset
        custom.toolPresets.highlighter.mode = .box
        custom.saveFormat = .jpeg
        custom.jpegQuality = 0.85
        custom.defaultSaveDirectory = "~/Pictures/Screenshots/Work"
        configManager.config.quickScreenshot = custom
        saveSettingsTabSnapshot(
            QuickScreenshotSettingsView(module: module),
            file: "module_quick_screenshot_general_custom",
            outURL: outURL,
            height: 700
        )
        saveSettingsTabSnapshot(
            QuickScreenshotSettingsView(module: module, initialTab: .editor),
            file: "module_quick_screenshot_editor_custom_narrow",
            outURL: outURL,
            height: 1000,
            width: 600
        )
        saveSettingsTabSnapshot(
            QuickScreenshotSettingsView(module: module, initialTab: .saving),
            file: "module_quick_screenshot_saving_jpeg_narrow",
            outURL: outURL,
            height: 560,
            width: 600
        )

        configManager.config.quickScreenshot = savedConfig
        permissions.setSimulatedScreenRecordingGranted(savedSimulatedGrant)
    }

    private static func snapshotQuickScreenshotEditor(outURL: URL) {
        if let editorSample = syntheticQuickScreenshotSample() {
            let editorSession = ScreenshotEditorSession(image: editorSample, defaultRedactStyle: .pixelate)
            editorSession.addStepBadge(at: CGPoint(x: 92, y: 170))
            editorSession.addAnnotation(
                AnnotationItem(
                    kind: .arrow,
                    startPoint: CGPoint(x: 112, y: 170),
                    endPoint: CGPoint(x: 344, y: 228),
                    color: .red,
                    strokeWidth: 4,
                    arrowStyle: .tapered
                ),
                selectAfterAdd: false
            )
            editorSession.addAnnotation(
                AnnotationItem(
                    kind: .highlighter,
                    rect: CGRect(x: 356, y: 212, width: 386, height: 48),
                    color: .yellow,
                    highlighterMode: .box,
                    highlighterOpacity: .normal
                ),
                selectAfterAdd: false
            )
            editorSession.applyAutoRedactSuggestions([
                AutoRedactCandidate(
                    category: .apiKey,
                    rect: CGRect(x: 244, y: 318, width: 332, height: 32),
                    maskedSnippet: "sk-proj-••••9a2f",
                    confidence: 0.98
                ),
                AutoRedactCandidate(
                    category: .email,
                    rect: CGRect(x: 210, y: 368, width: 172, height: 30),
                    maskedSnippet: "al•••@acme.dev",
                    confidence: 0.96
                )
            ])
            editorSession.updateRedactStyleForExistingSelectionOrTool(.pixelate)
            editorSession.addAnnotation(
                AnnotationItem(
                    kind: .redact,
                    rect: CGRect(x: 452, y: 220, width: 280, height: 34),
                    redactStyle: .pixelate,
                    redactStrength: .medium
                ),
                selectAfterAdd: true
            )
            editorSession.activeTool = .redact
            saveViewSnapshot(
                QuickScreenshotEditorView(
                    session: editorSession,
                    onCopy: {},
                    onSave: {},
                    onSaveAs: {},
                    onShare: { _ in },
                    onPin: {},
                    onAutoRedact: {},
                    onCopyOCR: {},
                    onRequestClose: {}
                )
                .frame(width: 1160, height: 780),
                size: NSSize(width: 1160, height: 780),
                to: outURL.appendingPathComponent("quick_screenshot_editor.png")
            )

            let beautifySession = ScreenshotEditorSession(image: editorSample, defaultRedactStyle: .smartErase)
            beautifySession.updateBeautify {
                $0.enabled = true
                $0.backdrop = .midnight
                $0.padding = 48
                $0.cornerRadius = 14
                $0.shadowEnabled = true
            }
            beautifySession.addAnnotation(
                AnnotationItem(
                    kind: .rectangle,
                    rect: CGRect(x: 118, y: 190, width: 650, height: 180),
                    color: .blue,
                    strokeWidth: 3,
                    fillStyle: .spotlight,
                    cornerRadius: .rounded
                ),
                selectAfterAdd: false
            )
            beautifySession.addAnnotation(
                AnnotationItem(
                    kind: .text,
                    startPoint: CGPoint(x: 130, y: 138),
                    color: .black,
                    text: "API Response",
                    textFontSize: 22,
                    textBackgroundStyle: .filled,
                    textWeightStyle: .semibold,
                    textCornerRadius: .large
                ),
                selectAfterAdd: false
            )
            beautifySession.activeTool = .rectangle
            saveViewSnapshot(
                QuickScreenshotEditorView(
                    session: beautifySession,
                    onCopy: {},
                    onSave: {},
                    onSaveAs: {},
                    onShare: { _ in },
                    onPin: {},
                    onAutoRedact: {},
                    onCopyOCR: {},
                    onRequestClose: {}
                )
                .frame(width: 1160, height: 780),
                size: NSSize(width: 1160, height: 780),
                to: outURL.appendingPathComponent("quick_screenshot_editor_beautify.png")
            )
        }
    }
}
