import Foundation

extension SelfTestRunner {
    /// Screen OCR settings page: recent-list truncation, the shortcut quick row's summary,
    /// Capture Now availability, the on-demand Screen Recording row, and Fine-tuning.
    static func testScreenOCRSettingsLayout() {
        testScreenOCRRecentTruncation()
        testScreenOCRShortcutSummary()
        testScreenOCRCaptureAvailability()
        testScreenOCRPermissionRowAndFineTuning()
        testScreenOCRTaglineCopy()
    }

    private static func screenOCRSampleCaptures(_ count: Int) -> [RecentOCRCapture] {
        (0..<count).map { index in
            RecentOCRCapture(
                id: "capture-\(index)",
                text: "Line \(index)",
                lineCount: 1,
                isQR: false,
                createdAt: Date(timeIntervalSince1970: TimeInterval(1_000 - index))
            )
        }
    }

    private static func testScreenOCRRecentTruncation() {
        expectEqual(ScreenOCRSettingsSummary.collapsedRecentLimit, 3, "Recent shows the latest three captures by default")

        let none = screenOCRSampleCaptures(0)
        expectEqual(ScreenOCRSettingsSummary.visibleCaptures(none, showAll: false).count, 0, "No captures, nothing listed")
        expectEqual(ScreenOCRSettingsSummary.showAllTitle(count: 0, showAll: false), nil, "No Show all without captures")

        let three = screenOCRSampleCaptures(3)
        expectEqual(ScreenOCRSettingsSummary.visibleCaptures(three, showAll: false).map(\.id), three.map(\.id), "Three captures all show")
        expectEqual(ScreenOCRSettingsSummary.showAllTitle(count: 3, showAll: false), nil, "No Show all when every capture already shows")

        let twelve = screenOCRSampleCaptures(12)
        expectEqual(
            ScreenOCRSettingsSummary.visibleCaptures(twelve, showAll: false).map(\.id),
            ["capture-0", "capture-1", "capture-2"],
            "Collapsed list keeps the newest three, in order"
        )
        expectEqual(ScreenOCRSettingsSummary.visibleCaptures(twelve, showAll: true).count, 12, "Show all lists every capture")
        expectEqual(ScreenOCRSettingsSummary.showAllTitle(count: 12, showAll: false), "Show all (12)", "Show all names the count")
        expectEqual(ScreenOCRSettingsSummary.showAllTitle(count: 12, showAll: true), "Show fewer", "Expanded list offers Show fewer")

        // The list stays session only: the module caps it and Clear empties it.
        let module = ScreenOCRModule()
        module.replaceRecentCaptures(screenOCRSampleCaptures(4))
        expectEqual(module.recentCaptures.count, 4, "Seeded captures are kept in memory")
        module.clearRecentCaptures()
        expectEqual(module.recentCaptures.count, 0, "Clear empties this session's captures")

        let qr = RecentOCRCapture(id: "qr", text: "https://example.com", lineCount: 1, isQR: true, createdAt: Date())
        expectEqual(ScreenOCRSettingsSummary.captureKindLabel(qr), "QR code", "QR captures are tagged in sentence case")
        let one = RecentOCRCapture(id: "one", text: "a", lineCount: 1, isQR: false, createdAt: Date())
        expectEqual(ScreenOCRSettingsSummary.captureKindLabel(one), "1 line", "Single line tag")
        let many = RecentOCRCapture(id: "many", text: "a\nb\nc", lineCount: 3, isQR: false, createdAt: Date())
        expectEqual(ScreenOCRSettingsSummary.captureKindLabel(many), "3 lines", "Plural line tag")
    }

    private static func testScreenOCRShortcutSummary() {
        var on = ScreenOCRConfig()
        on.enabled = true
        expectEqual(ScreenOCRSettingsSummary.shortcutStatus(on), "Works from any app.", "Shortcut on")
        expect(ScreenOCRSettingsSummary.isShortcutActive(on), "Shortcut on with keys is active")

        let off = ScreenOCRConfig()
        expectEqual(ScreenOCRSettingsSummary.shortcutStatus(off), "Off. Capture Now still works.", "Shortcut off (the default)")
        expect(!ScreenOCRSettingsSummary.isShortcutActive(off), "Shortcut off is not active")

        var empty = ScreenOCRConfig()
        empty.enabled = true
        empty.shortcut = ShortcutSpec(key: "", modifiers: [])
        expect(empty.shortcut.isEmpty, "Test setup: an empty shortcut")
        expectEqual(ScreenOCRSettingsSummary.shortcutStatus(empty), "No keys set. Capture Now still works.", "No keys recorded")
        expect(!ScreenOCRSettingsSummary.isShortcutActive(empty), "No keys means not active, even when switched on")

        expectEqual(ScreenOCRSettingsView.defaultShortcut, ScreenOCRConfig().shortcut, "Recorder reset matches the config default")

        for cfg in [on, off, empty] {
            let status = ScreenOCRSettingsSummary.shortcutStatus(cfg)
            expect(!status.contains("\u{2014}"), "Shortcut status must not use an em dash: \(status)")
            expect(status.split(separator: " ").count <= 10, "Shortcut status stays short: \(status)")
        }
    }

    private static func testScreenOCRCaptureAvailability() {
        typealias S = ScreenOCRSettingsSummary
        expectEqual(S.captureAvailability(appEnabled: true, screenRecordingGranted: true, isCaptureInFlight: false), .ready, "Ready")
        expectEqual(S.captureAvailability(appEnabled: true, screenRecordingGranted: false, isCaptureInFlight: false), .needsScreenRecording, "Missing Screen Recording disables Capture Now")
        expectEqual(S.captureAvailability(appEnabled: false, screenRecordingGranted: false, isCaptureInFlight: false), .paused, "Paused wins over the permission")
        expectEqual(S.captureAvailability(appEnabled: true, screenRecordingGranted: true, isCaptureInFlight: true), .busy, "Busy while a capture runs")

        expect(ScreenOCRCaptureAvailability.ready.isEnabled, "Ready enables the button")
        for state in [ScreenOCRCaptureAvailability.busy, .paused, .needsScreenRecording] {
            expect(!state.isEnabled, "\(state) keeps the button visible but disabled")
            expect(!state.help.isEmpty, "\(state) explains itself in a tooltip")
        }
        expect(ScreenOCRCaptureAvailability.needsScreenRecording.help.contains("Screen Recording"), "Permission tooltip names Screen Recording")
    }

    private static func testScreenOCRPermissionRowAndFineTuning() {
        var on = ScreenOCRConfig()
        on.enabled = true
        let off = ScreenOCRConfig()

        // The container banner covers "shortcut on"; the card row covers "shortcut off".
        expect(!ScreenOCRSettingsSummary.showsOnDemandPermissionRow(on, screenRecordingGranted: false), "Shortcut on: the container banner asks, not the card")
        expect(ScreenOCRSettingsSummary.showsOnDemandPermissionRow(off, screenRecordingGranted: false), "Shortcut off: the card asks so Capture Now can work")
        expect(!ScreenOCRSettingsSummary.showsOnDemandPermissionRow(off, screenRecordingGranted: true), "Granted: no permission row")

        var config = ToolboxConfig()
        config.screenOCR = on
        expectEqual(ModuleRegistry.shared.screenOCR.permissionNeeds(in: config).map(\.kind), [.screenRecording], "Banner need while the shortcut is on")
        config.screenOCR = off
        expect(ModuleRegistry.shared.screenOCR.permissionNeeds(in: config).isEmpty, "No banner need while the shortcut is off")

        var quiet = ScreenOCRConfig()
        quiet.showToast = false
        expectEqual(ScreenOCRSettingsSummary.fineTuning(ScreenOCRConfig()), "Confirmation toast on.", "Fine-tuning summary, default")
        expectEqual(ScreenOCRSettingsSummary.fineTuning(quiet), "Confirmation toast off.", "Fine-tuning summary, toast off")

        let state = ScreenOCRSettingsUIState()
        expect(!state.showFineTuning && !state.showAllRecent, "Fine-tuning and the full recent list start collapsed")
        let opened = ScreenOCRSettingsUIState(showAllRecent: true, showFineTuning: true)
        expect(opened.showFineTuning && opened.showAllRecent, "Snapshot init can open both")
    }

    private static func testScreenOCRTaglineCopy() {
        let module = ModuleRegistry.shared.screenOCR
        expectEqual(module.id, "screen_ocr", "Suite targets the Screen OCR module")
        expectEqual(module.tagline, "Copy text or QR codes from anywhere on screen.", "Short one-line tagline")
        let about = module.aboutSummary.lowercased()
        for detail in ["offline", "select", "session"] {
            expect(about.contains(detail), "About keeps what the short tagline dropped: \(detail)")
        }
    }
}
