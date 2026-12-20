import Foundation

extension SelfTestRunner {
    /// Quick Screenshot settings page: tab order and deep links, card and Fine-tuning
    /// summaries, Capture Now availability, the disabled rules (close after copy, JPEG
    /// quality, strength, box color, backdrop), the editor reset, and the short copy.
    static func testQuickScreenshotSettingsLayout() {
        testQuickScreenshotTabsAndFocus()
        testQuickScreenshotShortcutAndAvailability()
        testQuickScreenshotSummaries()
        testQuickScreenshotDisabledRules()
        testQuickScreenshotJPEGQualityAndStroke()
        testQuickScreenshotEditorReset()
        testQuickScreenshotCopy()
    }

    private static func testQuickScreenshotTabsAndFocus() {
        expectEqual(
            QuickScreenshotSettingsTab.allCases.map(\.title),
            ["General", "Editor", "Saving"],
            "Tabs: General first, then Editor and Saving"
        )
        expectEqual(QuickScreenshotSettingsTab.tab(focusing: .shortcuts), .general, "Shortcut deep link lands on General")
        expectEqual(QuickScreenshotSettingsTab.tab(focusing: .floatingPill), nil, "No floating pill on this page")
        for tab in QuickScreenshotSettingsTab.allCases {
            expect(!tab.symbolName.isEmpty, "Tab \(tab.title) has an icon for the wide tab bar")
        }

        let state = QuickScreenshotSettingsUIState()
        expectEqual(state.selectedTab, .general, "Page opens on General")
        expect(!state.showFineTuning, "Fine-tuning starts collapsed")
        let saving = QuickScreenshotSettingsUIState(selectedTab: .saving, showFineTuning: true)
        expectEqual(saving.selectedTab, .saving, "initialTab is honored for snapshots")
        expect(saving.showFineTuning, "showFineTuning is honored for snapshots")
    }

    private static func testQuickScreenshotShortcutAndAvailability() {
        typealias S = QuickScreenshotSettingsSummary

        let off = QuickScreenshotConfig()
        expectEqual(S.shortcutStatus(off), "Off. Capture Now still works.", "Shortcut off (the default)")
        var on = QuickScreenshotConfig()
        on.enabled = true
        expectEqual(S.shortcutStatus(on), "Works from any app.", "Shortcut on")
        var empty = QuickScreenshotConfig()
        empty.enabled = true
        empty.shortcut = ShortcutSpec(key: "", modifiers: [])
        expectEqual(S.shortcutStatus(empty), "No keys set. Capture Now still works.", "No keys recorded")

        expectEqual(S.captureAvailability(appEnabled: true, screenRecordingGranted: true, isCaptureInFlight: false), .ready, "Ready")
        expectEqual(S.captureAvailability(appEnabled: true, screenRecordingGranted: false, isCaptureInFlight: false), .needsScreenRecording, "Missing Screen Recording disables Capture Now")
        expectEqual(S.captureAvailability(appEnabled: false, screenRecordingGranted: false, isCaptureInFlight: false), .paused, "Paused wins over the permission")
        expectEqual(S.captureAvailability(appEnabled: true, screenRecordingGranted: true, isCaptureInFlight: true), .busy, "Busy while a capture runs")
        expect(QuickScreenshotCaptureAvailability.ready.isEnabled, "Ready enables the button")
        for state in [QuickScreenshotCaptureAvailability.busy, .paused, .needsScreenRecording] {
            expect(!state.isEnabled, "\(state) keeps Capture Now visible but disabled")
            expect(!state.help.isEmpty, "\(state) explains itself in a tooltip")
        }
        expect(QuickScreenshotCaptureAvailability.needsScreenRecording.help.contains("Screen Recording"), "Permission tooltip names Screen Recording")

        // The container asks for Screen Recording: required while the shortcut is on, optional while off.
        var config = ToolboxConfig()
        config.quickScreenshot = on
        expectEqual(ModuleRegistry.shared.quickScreenshot.permissionNeeds(in: config).map(\.importance), [.required], "Shortcut on: banner")
        config.quickScreenshot = off
        expectEqual(ModuleRegistry.shared.quickScreenshot.permissionNeeds(in: config).map(\.importance), [.optional], "Shortcut off: slim optional line")
    }

    private static func testQuickScreenshotSummaries() {
        typealias S = QuickScreenshotSettingsSummary

        let defaults = QuickScreenshotConfig()
        expectEqual(S.editorCard(defaults), "Starts with Arrow · Pixelate · Beautify off", "Editor card, defaults")
        expectEqual(S.savingCard(defaults), "PNG · Desktop", "Saving card, defaults")
        expectEqual(S.fineTuning(defaults), "Window shadow kept · Toast on", "Fine-tuning, defaults")

        var custom = QuickScreenshotConfig()
        custom.defaultTool = .lastUsed
        custom.defaultRedactMode = .solidBlack
        custom.toolPresets.beautify.enabled = true
        custom.toolPresets.beautify.backdrop = .sunset
        custom.saveFormat = .jpeg
        custom.jpegQuality = 0.85
        custom.defaultSaveDirectory = "~/Pictures/Screenshots"
        custom.omitWindowShadow = true
        custom.showToast = false
        expectEqual(custom.toolPresets.redact.style, .solidBlack, "Redaction style mirrors defaultRedactMode")
        expectEqual(S.editorCard(custom), "Starts with Last used · Solid box · Beautify Sunset", "Editor card, customized")
        expectEqual(S.savingCard(custom), "JPEG 85% · Screenshots", "Saving card, JPEG and a custom folder")
        expectEqual(S.fineTuning(custom), "Window shadow left out · Toast off", "Fine-tuning, customized")

        expectEqual(S.folderName("~"), "Home", "Home folder")
        expectEqual(S.folderName("/Volumes/Shots/"), "Shots", "Trailing slash")

        expectEqual(QuickScreenshotAfterCapture(defaults), .openEditor, "Default: the editor opens")
        var copyOnly = QuickScreenshotConfig()
        copyOnly.openEditorAfterCapture = false
        expectEqual(QuickScreenshotAfterCapture(copyOnly), .copyToClipboard, "Editor off: copy to clipboard")
        expect(QuickScreenshotAfterCapture.openEditor.opensEditor && !QuickScreenshotAfterCapture.copyToClipboard.opensEditor, "After-capture mode maps back to the flag")
    }

    private static func testQuickScreenshotDisabledRules() {
        typealias S = QuickScreenshotSettingsSummary

        let defaults = QuickScreenshotConfig()
        expect(S.isCloseAfterCopyEnabled(defaults), "Close after copy is live while the editor opens")
        var copyOnly = QuickScreenshotConfig()
        copyOnly.openEditorAfterCapture = false
        expect(!S.isCloseAfterCopyEnabled(copyOnly), "Close after copy is disabled for Copy to clipboard")

        expect(!S.isJPEGQualityEnabled(defaults), "JPEG quality is disabled for PNG")
        var jpeg = QuickScreenshotConfig()
        jpeg.saveFormat = .jpeg
        expect(S.isJPEGQualityEnabled(jpeg), "JPEG quality is live for JPEG")

        for style in RedactStyle.allCases {
            var cfg = QuickScreenshotConfig()
            cfg.defaultRedactMode = style
            expectEqual(S.isStrengthEnabled(cfg), style == .pixelate || style == .blur, "Strength only for Pixelate and Blur (\(style))")
            expectEqual(S.isBoxColorEnabled(cfg), style == .solidBlack, "Box color only for Solid box (\(style))")
            expect(!style.settingsCaption.isEmpty && style.settingsCaption.split(separator: " ").count <= 10, "Redact caption stays short (\(style))")
        }

        expect(!S.isBackdropEnabled(defaults), "Backdrop is disabled while the frame is off")
        var framed = QuickScreenshotConfig()
        framed.toolPresets.beautify.enabled = true
        expect(S.isBackdropEnabled(framed), "Backdrop is live while the frame is on")
    }

    private static func testQuickScreenshotJPEGQualityAndStroke() {
        expectEqual(QuickScreenshotJPEGQuality.presetsPercent, [70, 80, 90, 100], "JPEG chips")
        expectEqual(QuickScreenshotJPEGQuality.percent(0.9), 90, "0.9 shows as 90%")
        expectEqual(QuickScreenshotJPEGQuality.percent(0.05), 10, "Values below the range clamp to 10%")
        expectEqual(QuickScreenshotJPEGQuality.quality(percent: 75), 0.75, "75% saves as 0.75")
        expectEqual(QuickScreenshotJPEGQuality.quality(percent: 400), 1.0, "Custom values clamp to 1.0")
        expect(
            ToolboxChipPicker<Int>.isCustomValue(
                QuickScreenshotJPEGQuality.percent(0.85),
                options: QuickScreenshotJPEGQuality.presetsPercent.map { ToolboxChipOption("\($0)%", value: $0) }
            ),
            "85% opens with Custom selected"
        )

        expectEqual(QuickScreenshotStrokeWidth.presets, [2, 4, 7, 11], "Line widths match the editor's strip")
        expectEqual(QuickScreenshotStrokeWidth.displayed(4), 4, "Default width selects 4 px")
        expectEqual(QuickScreenshotStrokeWidth.displayed(7.5), 7, "Close widths snap like the editor (1.1 px)")
        expectEqual(QuickScreenshotStrokeWidth.displayed(20), 20, "Widths far from a preset select no chip")
        expectEqual(QuickScreenshotStrokeWidth.label(11), "11 px", "Width label")
    }

    private static func testQuickScreenshotEditorReset() {
        typealias S = QuickScreenshotSettingsSummary

        let defaults = QuickScreenshotConfig()
        expect(!S.canResetEditorDefaults(defaults), "Reset is disabled when nothing changed")

        var tool = QuickScreenshotConfig()
        tool.defaultTool = .text
        expect(S.canResetEditorDefaults(tool), "A different first tool enables Reset")

        var redact = QuickScreenshotConfig()
        redact.defaultRedactMode = .blur
        expect(S.canResetEditorDefaults(redact), "A different redaction style enables Reset")

        var colors = QuickScreenshotConfig()
        colors.toolPresets.highlighter.color = .green
        colors.lastUsedTool = .crop
        colors.rememberLastToolSettings = false
        colors.saveFormat = .jpeg
        expect(S.canResetEditorDefaults(colors), "A different tool preset enables Reset")
        S.resetEditorDefaults(&colors)
        expect(!S.canResetEditorDefaults(colors), "Reset restores the tool presets")
        expectEqual(colors.lastUsedTool, .arrow, "Reset also resets the last used tool (as before)")
        expectEqual(colors.defaultRedactMode, .pixelate, "Redaction style mirror follows the reset")
        expect(!colors.rememberLastToolSettings, "Reset leaves Remember tool settings alone (as before)")
        expectEqual(colors.saveFormat, .jpeg, "Reset leaves saving alone")
    }

    private static func testQuickScreenshotCopy() {
        let module = ModuleRegistry.shared.quickScreenshot
        expectEqual(module.tagline, "Capture, mark up, and redact screenshots fast.", "Short tagline")
        expect(module.aboutSummary.contains("share"), "About keeps sharing, which the tagline dropped")
        expect(module.aboutSummary.contains("Auto-Redact"), "About keeps Auto-Redact")

        var texts: [String] = QuickScreenshotSettingsTab.allCases.map(\.title)
        texts += QuickScreenshotAfterCapture.allCases.flatMap { [$0.title, $0.explanation] }
        texts += RedactStyle.allCases.flatMap { [$0.settingsTitle, $0.settingsCaption] }
        texts += ScreenshotStartingTool.allCases.map(\.settingsTitle)
        texts += [QuickScreenshotCaptureAvailability.ready, .busy, .paused, .needsScreenRecording].map(\.help)
        var shortcutOn = QuickScreenshotConfig()
        shortcutOn.enabled = true
        texts += [QuickScreenshotConfig(), shortcutOn].map(QuickScreenshotSettingsSummary.shortcutStatus)
        for text in texts {
            expect(!text.contains("\u{2014}"), "No em dash in Quick Screenshot settings copy: \(text)")
            expect(text.split(separator: " ").count <= 10, "Quick Screenshot settings copy stays short: \(text)")
        }
    }
}
