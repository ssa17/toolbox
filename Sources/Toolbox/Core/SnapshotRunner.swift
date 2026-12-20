import AppKit
import SwiftUI

/// Headless visual snapshot utility (`Toolbox --snapshot-ui <dir>`).
/// Renders key Toolbox views offscreen into PNG files so agents and developers can
/// visually inspect spacing, card hierarchy, contrast, and icon states without
/// touching user configuration or stealing desktop focus.
@MainActor
enum SnapshotRunner {
    static func run(outputDir: String) -> Int32 {
        let fm = FileManager.default
        let outURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        do {
            try fm.createDirectory(at: outURL, withIntermediateDirectories: true)
        } catch {
            fputs("SnapshotRunner failed to create directory \(outputDir): \(error)\n", stderr)
            return 1
        }

        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        // Reset clean temporary state for deterministic screenshots
        configManager.config = ToolboxConfig()
        registry.reloadAll(with: configManager.config)

        // HUD toast pill: verify size, font, and material rendering.
        saveViewSnapshot(
            HUDToast.makeToastView(title: "Copied to clipboard", symbol: "doc.on.clipboard", tint: .green),
            size: NSSize(width: 280, height: 88),
            to: outURL.appendingPathComponent("hud_toast.png")
        )
        saveViewSnapshot(
            HUDToast.makeToastView(
                title: "Copied (grant Accessibility for auto-paste)",
                symbol: "exclamationmark.triangle.fill",
                tint: .orange
            ),
            size: NSSize(width: 460, height: 88),
            to: outURL.appendingPathComponent("hud_toast_long.png")
        )

        let navDashboard = NavigationState()
        navDashboard.selection = .dashboard
        navDashboard.isSidebarVisible = true

        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_active.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 1140, height: 1040),
            to: outURL.appendingPathComponent("dashboard_active_default_width.png")
        )

        // README hero Dashboard: show a clean, unclipped full grid with flagship modules active.
        let prevReadmeConfig = configManager.config
        let prevReadmeSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        let prevReadmeOCRScreen = registry.screenOCR.screenRecordingGranted
        let prevReadmeShotScreen = registry.quickScreenshot.screenRecordingGranted
        let prevReadmeSwitcherScreen = registry.windowSwitcher.screenRecordingGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        registry.screenOCR.setScreenRecordingGrantedForTesting(true)
        registry.quickScreenshot.setScreenRecordingGrantedForTesting(true)
        registry.windowSwitcher.setScreenRecordingGrantedForTesting(true)
        configManager.config.dockMinimize.enabled = true
        configManager.config.clipboard.enabled = true
        configManager.config.portKiller.enabled = true
        configManager.config.windowSnapper.enabled = true
        configManager.config.windowSwitcher.enabled = true
        configManager.config.quickScreenshot.enabled = true
        configManager.config.callControls.enabled = true
        registry.reloadAll(with: configManager.config)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 1140, height: 1040),
            to: outURL.appendingPathComponent("dashboard_readme.png")
        )
        configManager.config = prevReadmeConfig
        registry.reloadAll(with: configManager.config)
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevReadmeSimAX)
        registry.screenOCR.setScreenRecordingGrantedForTesting(prevReadmeOCRScreen)
        registry.quickScreenshot.setScreenRecordingGrantedForTesting(prevReadmeShotScreen)
        registry.windowSwitcher.setScreenRecordingGrantedForTesting(prevReadmeSwitcherScreen)

        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 420, height: 680),
            to: outURL.appendingPathComponent("dashboard_compact.png")
        )

        configManager.config.general.showModuleCardDetails = false
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_active_compact.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 820, height: 560),
            to: outURL.appendingPathComponent("dashboard_active_compact_minwidth.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 1140, height: 760),
            to: outURL.appendingPathComponent("dashboard_active_compact_default_width.png")
        )
        configManager.config.general.showModuleCardDetails = true

        let prevSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(false)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("dashboard_needs_accessibility.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 820, height: 560),
            to: outURL.appendingPathComponent("dashboard_needs_accessibility_compact.png")
        )
        saveViewSnapshot(
            AccessibilityOnboardingModalView(permissions: PermissionsManager.shared),
            size: NSSize(width: 540, height: 470),
            to: outURL.appendingPathComponent("accessibility_onboarding_modal.png")
        )
        let navModuleNeedsAX = NavigationState()
        navModuleNeedsAX.selection = .module("dock_minimize")
        navModuleNeedsAX.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navModuleNeedsAX),
            size: NSSize(width: 940, height: 660),
            to: outURL.appendingPathComponent("module_dock_needs_accessibility.png")
        )
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAX)

        // macOS tiling tip on the dashboard. Pin Apple's defaults (every tiling option on),
        // since this Mac may already have tiling off. The second shot puts it under the
        // Accessibility banner, to check the two no longer look alike.
        let prevTipWindowSnapper = configManager.config.windowSnapper
        let prevTipSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        registry.windowSnapper.setSequoiaConflictStatusForTesting(snapshotTilingAllOn)
        configManager.config.windowSnapper.enabled = true
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_macos_tiling_tip.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 420, height: 680),
            to: outURL.appendingPathComponent("dashboard_macos_tiling_tip_compact.png")
        )
        PermissionsManager.shared.setSimulatedAccessibilityGranted(false)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("dashboard_macos_tiling_tip_with_accessibility.png")
        )
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevTipSimAX)
        configManager.config.windowSnapper = prevTipWindowSnapper
        registry.windowSnapper.setSequoiaConflictStatusForTesting(nil)

        let navModule = NavigationState()
        navModule.selection = .module("dock_minimize")
        navModule.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navModule),
            size: NSSize(width: 940, height: 820),
            to: outURL.appendingPathComponent("module_dock.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navModule),
            size: NSSize(width: 820, height: 900),
            to: outURL.appendingPathComponent("module_dock_minwidth.png")
        )

        let navScroll = NavigationState()
        navScroll.selection = .module("scroll_direction")
        navScroll.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScroll),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("module_scroll.png")
        )

        let navClipboard = NavigationState()
        navClipboard.selection = .module("clipboard")
        navClipboard.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navClipboard),
            size: NSSize(width: 940, height: 1320),
            to: outURL.appendingPathComponent("module_clipboard.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navClipboard),
            size: NSSize(width: 820, height: 1420),
            to: outURL.appendingPathComponent("module_clipboard_minwidth.png")
        )

        // Seed deterministic sample entries so the dropdown renders richly (the
        // snapshot run is routed into a temporary config dir, so this never touches
        // the user's real clipboard files).
        let clipboardModule = registry.clipboard
        clipboardModule.clearHistory(keepPinned: false)
        clipboardModule.recordText(#"func greet(_ name: String) -> String { return \(name)! }"#)
        clipboardModule.recordText("git commit -m \"feat: reorder pinned clipboard items\"")
        clipboardModule.recordText("SELECT id, email FROM users WHERE active = true;")
        clipboardModule.recordText("⌃ ⌥ ⌘ V - Toolbox clipboard hotkey")
        clipboardModule.togglePin(clipboardModule.entries[3]) // func
        clipboardModule.togglePin(clipboardModule.entries[3]) // git (lands on top)
        let swiftHelper = clipboardModule.entries[1]
        clipboardModule.renameEntry(swiftHelper, title: "Swift helper")
        if let imageContext = CGContext(
            data: nil,
            width: 640,
            height: 360,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            imageContext.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.16, alpha: 1))
            imageContext.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
            imageContext.setFillColor(CGColor(red: 0.12, green: 0.65, blue: 0.67, alpha: 1))
            imageContext.fill(CGRect(x: 44, y: 48, width: 552, height: 42))
            imageContext.setFillColor(CGColor(red: 0.25, green: 0.40, blue: 0.85, alpha: 1))
            imageContext.fillEllipse(in: CGRect(x: 62, y: 142, width: 150, height: 150))
            imageContext.setFillColor(CGColor(red: 0.80, green: 0.84, blue: 0.92, alpha: 1))
            for index in 0..<3 {
                imageContext.fill(CGRect(x: 252, y: CGFloat(152 + index * 48), width: CGFloat(290 - index * 38), height: 18))
            }
            if let cgImage = imageContext.makeImage() {
                let imageStore = ClipboardImageStore(
                    directoryURL: ConfigManager.shared.configURL
                        .deletingLastPathComponent()
                        .appendingPathComponent("clipboard-images", isDirectory: true)
                )
                if let metadata = try? imageStore.saveImage(cgImage) {
                    clipboardModule.recordImage(metadata)
                }
            }
        }
        let clipboardUI = ClipboardPopoverUIState()
        clipboardUI.resetForOpen(entries: clipboardModule.entries)
        saveViewSnapshot(
            ClipboardPopoverView(
                module: clipboardModule,
                uiState: clipboardUI,
                onSelect: { _ in },
                onClose: {}
            )
            .background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 440, height: 500),
            to: outURL.appendingPathComponent("popover_clipboard.png")
        )

        // Clipboard settings tabs (rendered after seeding so counts and disk usage show).
        let clipboardTabSnapshots: [(tab: ClipboardSettingsTab, fineTuning: Bool, height: CGFloat, name: String)] = [
            (.general, true, 1020, "module_clipboard_fine_tuning.png"),
            (.history, false, 820, "module_clipboard_history.png"),
            (.images, false, 620, "module_clipboard_images.png"),
            (.dropdown, false, 820, "module_clipboard_dropdown.png")
        ]
        for snapshot in clipboardTabSnapshots {
            saveViewSnapshot(
                ScrollView {
                    ClipboardSettingsView(
                        module: clipboardModule,
                        initialTab: snapshot.tab,
                        showFineTuning: snapshot.fineTuning
                    )
                    .padding(22)
                },
                size: NSSize(width: 940, height: snapshot.height),
                to: outURL.appendingPathComponent(snapshot.name)
            )
        }
        let prevCaptureImages = configManager.config.clipboard.captureImages
        configManager.config.clipboard.captureImages = false
        saveViewSnapshot(
            ScrollView {
                ClipboardSettingsView(module: clipboardModule, initialTab: .images)
                    .padding(22)
            },
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("module_clipboard_images_off.png")
        )
        configManager.config.clipboard.captureImages = prevCaptureImages

        let navPortKiller = NavigationState()
        navPortKiller.selection = .module("port_killer")
        navPortKiller.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navPortKiller),
            size: NSSize(width: 940, height: 1160),
            to: outURL.appendingPathComponent("module_port_killer.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navPortKiller),
            size: NSSize(width: 820, height: 1220),
            to: outURL.appendingPathComponent("module_port_killer_minwidth.png")
        )

        // Seed a couple of recent captures so the Screen OCR settings page renders richly.
        let ocrModule = registry.screenOCR
        ocrModule.replaceRecentCaptures([
            RecentOCRCapture(
                id: "snap-qr",
                text: "https://github.com/toolbox/releases",
                lineCount: 1,
                isQR: true,
                createdAt: Date()
            ),
            RecentOCRCapture(
                id: "snap-text",
                text: "EADDRINUSE: address already in use 127.0.0.1:5173\nnode:events:1796\n(Use `node --trace-uncaught` to show where the code was most likely originated)",
                lineCount: 3,
                isQR: false,
                createdAt: Date()
            )
        ])
        // Pin the Screen Recording badge to a deterministic state: the module otherwise
        // reflects the machine's real TCC grant, which varies between CI boxes and laptops.
        ocrModule.setScreenRecordingGrantedForTesting(true)

        let navScreenOCR = NavigationState()
        navScreenOCR.selection = .module("screen_ocr")
        navScreenOCR.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScreenOCR),
            size: NSSize(width: 940, height: 920),
            to: outURL.appendingPathComponent("module_screen_ocr.png")
        )
        ocrModule.replaceRecentCaptures([])

        let quickScreenshotModule = registry.quickScreenshot
        quickScreenshotModule.setScreenRecordingGrantedForTesting(true)
        let navQuickScreenshot = NavigationState()
        navQuickScreenshot.selection = .module("quick_screenshot")
        navQuickScreenshot.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navQuickScreenshot),
            size: NSSize(width: 940, height: 1460),
            to: outURL.appendingPathComponent("module_quick_screenshot.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navQuickScreenshot),
            size: NSSize(width: 820, height: 1560),
            to: outURL.appendingPathComponent("module_quick_screenshot_minwidth.png")
        )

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

        // Image Compressor module settings & batch/crop popovers
        let navImageCompressor = NavigationState()
        navImageCompressor.selection = .module("image_compressor")
        navImageCompressor.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navImageCompressor),
            size: NSSize(width: 940, height: 1180),
            to: outURL.appendingPathComponent("module_image_compressor.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navImageCompressor),
            size: NSSize(width: 820, height: 1260),
            to: outURL.appendingPathComponent("module_image_compressor_minwidth.png")
        )

        let imgCompModule = registry.imageCompressor
        imgCompModule.batchRunner.clearSession()
        if let sampleImg = syntheticQuickScreenshotSample(),
           let pngData = ImageEncoding.encodePNG(sampleImg) {
            let uiState = imgCompModule.popoverState
            uiState.syncFromConfig(configManager.config.imageCompressor)
            uiState.outputFormat = .jpeg
            uiState.sizingMode = .percentage
            uiState.resizePercent = 50
            _ = imgCompModule.batchRunner.addPastedImageData(
                pngData,
                suggestedName: "design-mockup.png",
                sourceExtension: "png",
                maxBatchItems: 50,
                options: uiState.currentOptions()
            )
            _ = imgCompModule.batchRunner.addPastedImageData(
                Data(pngData + [0]), // distinct SHA for second synthetic row
                suggestedName: "hero-banner.png",
                sourceExtension: "png",
                maxBatchItems: 50,
                options: uiState.currentOptions()
            )
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
            saveViewSnapshot(
                ImageCompressorPopoverView(
                    module: imgCompModule,
                    uiState: uiState,
                    batchRunner: imgCompModule.batchRunner,
                    onClose: {}
                )
                .background(Color(nsColor: .windowBackgroundColor)),
                size: NSSize(width: 960, height: 640),
                to: outURL.appendingPathComponent("popover_image_compressor_batch.png")
            )

            // Compress-To preset + aggressive warning snapshot
            uiState.sizingMode = .targetSize
            uiState.targetSizeBytes = 100 * 1024
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
            saveViewSnapshot(
                ImageCompressorPopoverView(
                    module: imgCompModule,
                    uiState: uiState,
                    batchRunner: imgCompModule.batchRunner,
                    onClose: {}
                )
                .background(Color(nsColor: .windowBackgroundColor)),
                size: NSSize(width: 960, height: 640),
                to: outURL.appendingPathComponent("popover_image_compressor_compress_to.png")
            )
            uiState.sizingMode = .percentage
            uiState.resizePercent = 50

            if let firstID = imgCompModule.batchRunner.items.first?.id {
                uiState.activeCropItemID = firstID
                saveViewSnapshot(
                    ImageCompressorPopoverView(
                        module: imgCompModule,
                        uiState: uiState,
                        batchRunner: imgCompModule.batchRunner,
                        onClose: {}
                    )
                    .background(Color(nsColor: .windowBackgroundColor)),
                    size: NSSize(width: 960, height: 640),
                    to: outURL.appendingPathComponent("popover_image_compressor_crop.png")
                )
                uiState.activeCropItemID = nil
            }
            uiState.syncFromConfig(configManager.config.imageCompressor)
            imgCompModule.batchRunner.clearSession()
        }

        let navCommands = NavigationState()
        navCommands.selection = .module("custom_commands")
        navCommands.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCommands),
            size: NSSize(width: 940, height: 720),
            to: outURL.appendingPathComponent("module_custom_commands.png")
        )

        let navKeepAwake = NavigationState()
        navKeepAwake.selection = .module("keep_awake")
        navKeepAwake.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 940, height: 1040),
            to: outURL.appendingPathComponent("module_keep_awake.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 820, height: 1100),
            to: outURL.appendingPathComponent("module_keep_awake_minwidth.png")
        )

        // Active Keep Awake (Smart Mouse Jiggle): verify the prominent nudge
        // countdown card renders. The session is activated briefly (the same
        // enable-then-reload pattern as the README snapshot) and torn down right
        // after the snapshot, so no state leaks into the real app.
        let prevKeepAwakeConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .smartMouseJiggle
        configManager.config.keepAwake.activeOnLaunch = false
        registry.reloadAll(with: configManager.config)
        registry.keepAwake.activate(minutes: 15)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 940, height: 1040),
            to: outURL.appendingPathComponent("module_keep_awake_active.png")
        )
        registry.keepAwake.deactivate()
        configManager.config.keepAwake = prevKeepAwakeConfig
        registry.reloadAll(with: configManager.config)

        // Persistent Keep Awake: verify the persistent toggle renders on with an
        // active session, then restore the previous config so no state leaks into the real app.
        // Smart Mouse Jiggle (not the default .both) so no real power assertion is acquired.
        let prevPersistentConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .smartMouseJiggle
        configManager.config.keepAwake.persistentEnabled = true
        configManager.config.keepAwake.persistentDurationMinutes = 60
        configManager.config.keepAwake.defaultDurationMinutes = 15
        registry.reloadAll(with: configManager.config)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 940, height: 1040),
            to: outURL.appendingPathComponent("module_keep_awake_persistent.png")
        )
        configManager.config.keepAwake = prevPersistentConfig
        registry.reloadAll(with: configManager.config)

        let navCleanLock = NavigationState()
        navCleanLock.selection = .module("clean_lock")
        navCleanLock.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCleanLock),
            size: NSSize(width: 940, height: 720),
            to: outURL.appendingPathComponent("module_clean_lock.png")
        )

        let hudState = CleanLockHUDState()
        hudState.totalSeconds = 60
        hudState.remainingSeconds = 42
        hudState.remainingInterval = 42
        hudState.lockMouseAndTrackpad = true
        hudState.blockedCount = 14
        hudState.killSwitchProgress = 0.35
        saveViewSnapshot(
            CleanLockHUDCardView(state: hudState),
            size: NSSize(width: 320, height: 340),
            to: outURL.appendingPathComponent("clean_lock_hud.png")
        )

        let prevCallMicShortcut = configManager.config.callControls.micShortcut
        let prevCallVideoShortcut = configManager.config.callControls.videoShortcut
        let prevBluetoothMicLock = configManager.config.callControls.preventBluetoothMicSwitch
        configManager.config.callControls.micShortcut = CallControlsConfig.defaultMicShortcut
        configManager.config.callControls.videoShortcut = CallControlsConfig.defaultVideoShortcut
        configManager.config.callControls.preventBluetoothMicSwitch = true
        #if DEBUG
        ModuleRegistry.shared.callControls.setPinnedBluetoothMicAppsForDiagnostics(["Microsoft Teams"])
        #endif

        let navCallControls = NavigationState()
        navCallControls.selection = .module("call_controls")
        navCallControls.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCallControls),
            size: NSSize(width: 940, height: 2380),
            to: outURL.appendingPathComponent("module_call_controls.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCallControls),
            size: NSSize(width: 820, height: 2660),
            to: outURL.appendingPathComponent("module_call_controls_minwidth.png")
        )
        configManager.config.callControls.micShortcut = prevCallMicShortcut
        configManager.config.callControls.videoShortcut = prevCallVideoShortcut
        configManager.config.callControls.preventBluetoothMicSwitch = prevBluetoothMicLock
        #if DEBUG
        ModuleRegistry.shared.callControls.setPinnedBluetoothMicAppsForDiagnostics(nil)
        #endif

        let micPillState = FloatingMicIndicatorState()
        micPillState.isMuted = true
        micPillState.isTypingMuted = false
        micPillState.inputDeviceName = "MacBook Pro Microphone"
        micPillState.hasInputDevice = true
        micPillState.showVideoStatus = true
        micPillState.isCameraActive = true
        micPillState.cameraDeviceName = "FaceTime HD"
        micPillState.hasCameraDevice = true
        micPillState.canToggleVideo = false
        micPillState.videoUnavailableAppName = "FaceTime"
        saveViewSnapshot(
            FloatingMicIndicatorView(state: micPillState)
                .padding(8),
            size: NSSize(width: 420, height: 68),
            to: outURL.appendingPathComponent("call_controls_floating_pill.png")
        )

        let prevWindowSnapper = configManager.config.windowSnapper
        configManager.config.windowSnapper.enabled = true
        DisplayRegistry.shared.refresh(gaps: configManager.config.windowSnapper.gaps)
        if configManager.config.windowSnapper.profiles.isEmpty {
            var templates = WorkspaceProfile.defaultTemplates
            if let mainDisp = DisplayRegistry.shared.mainDisplay() ?? DisplayRegistry.shared.connectedDisplays.first,
               !templates.isEmpty {
                templates[0].displayLayoutOverrides = [
                    DisplayLayoutConfig(
                        display: mainDisp.signature,
                        presetID: DisplayPresetKind.leftMainRightStack.rawValue,
                        division: DisplayPresetKind.leftMainRightStack.defaultDivision
                    )
                ]
            }
            configManager.config.windowSnapper.profiles = templates
        }
        configManager.config.windowSnapper.activeProfileID = configManager.config.windowSnapper.profiles.first?.id

        let navWindowSnapper = NavigationState()
        navWindowSnapper.selection = .module("window_snapper")
        navWindowSnapper.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 940, height: 1460),
            to: outURL.appendingPathComponent("module_window_snapper.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 820, height: 1580),
            to: outURL.appendingPathComponent("module_window_snapper_minwidth.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 420, height: 820),
            to: outURL.appendingPathComponent("module_window_snapper_compact.png")
        )
        registry.windowSnapper.setSequoiaConflictStatusForTesting(snapshotTilingAllOn)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("module_window_snapper_macos_tiling_tip.png")
        )
        saveViewSnapshot(
            ScrollView {
                MacOSTilingTipBanner(module: registry.windowSnapper, showsSettingNames: true)
                    .padding(16)
            },
            size: NSSize(width: 760, height: 220),
            to: outURL.appendingPathComponent("macos_tiling_tip_expanded.png")
        )
        saveViewSnapshot(
            ScrollView {
                MacOSTilingTipBanner(module: registry.windowSnapper, showsSettingNames: true)
                    .padding(16)
            },
            size: NSSize(width: 420, height: 280),
            to: outURL.appendingPathComponent("macos_tiling_tip_expanded_narrow.png")
        )
        registry.windowSnapper.setSequoiaConflictStatusForTesting(nil)
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .topEdgePanel
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1660),
            to: outURL.appendingPathComponent("module_window_snapper_top_panel.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .zones
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1960),
            to: outURL.appendingPathComponent("module_window_snapper_zones.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .profiles
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1120),
            to: outURL.appendingPathComponent("module_window_snapper_profiles.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .profiles,
                    awaitingAutoApplyProfilePick: true
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1180),
            to: outURL.appendingPathComponent("module_window_snapper_profiles_auto_pick.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .general,
                    awaitingAutoApplyProfilePick: true
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1060),
            to: outURL.appendingPathComponent("module_window_snapper_general_auto_pick.png")
        )
        if let firstProfile = configManager.config.windowSnapper.profiles.first {
            var dualProfile = firstProfile
            dualProfile.maxDisplayCount = 2
            dualProfile.ensureVariantsUpToMaxDisplayCount()
            saveViewSnapshot(
                ScrollView {
                    WindowSnapperSettingsView(
                        module: ModuleRegistry.shared.windowSnapper,
                        initialTab: .profiles,
                        initialEditingProfile: dualProfile,
                        initialVariantDisplayCount: 2
                    )
                    .padding(22)
                },
                size: NSSize(width: 940, height: 1180),
                to: outURL.appendingPathComponent("module_window_snapper_profile_editor.png")
            )

            configManager.config.windowSnapper.autoApplyProfileID = firstProfile.id
            saveViewSnapshot(
                ScrollView {
                    WindowSnapperSettingsView(
                        module: ModuleRegistry.shared.windowSnapper,
                        initialTab: .profiles
                    )
                    .padding(22)
                },
                size: NSSize(width: 940, height: 1180),
                to: outURL.appendingPathComponent("module_window_snapper_profiles_auto_active.png")
            )
            configManager.config.windowSnapper.autoApplyProfileID = nil
        }
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .keyboard
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1320),
            to: outURL.appendingPathComponent("module_window_snapper_shortcuts.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .general,
                    showFineTuning: true
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1500),
            to: outURL.appendingPathComponent("module_window_snapper_fine_tuning.png")
        )
        configManager.config.windowSnapper.keyboardSnappingEnabled = false
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .keyboard
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 520),
            to: outURL.appendingPathComponent("module_window_snapper_keyboard_off.png")
        )
        configManager.config.windowSnapper = prevWindowSnapper

        let prevFinderEnhancer = configManager.config.finderEnhancer
        let prevSimAXFinder = PermissionsManager.shared.simulatedAccessibilityGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        configManager.config.finderEnhancer.enabled = true
        configManager.config.finderEnhancer.enableCutAndPaste = true
        configManager.config.finderEnhancer.showCutToast = true
        configManager.config.finderEnhancer.enableReturnToOpen = true
        configManager.config.finderEnhancer.enableF2ToRename = false
        configManager.config.finderEnhancer.enableMouseBackForward = true
        configManager.config.finderEnhancer.enableAutoQuitOnLastWindowClose = true
        let navFinderEnhancer = NavigationState()
        navFinderEnhancer.selection = .module("finder_enhancer")
        navFinderEnhancer.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navFinderEnhancer),
            size: NSSize(width: 940, height: 1420),
            to: outURL.appendingPathComponent("module_finder_enhancer.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navFinderEnhancer),
            size: NSSize(width: 820, height: 1480),
            to: outURL.appendingPathComponent("module_finder_enhancer_minwidth.png")
        )
        configManager.config.finderEnhancer = prevFinderEnhancer
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAXFinder)

        let prevWindowSwitcher = configManager.config.windowSwitcher
        let prevSimAXSwitcher = PermissionsManager.shared.simulatedAccessibilityGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        registry.windowSwitcher.setScreenRecordingGrantedForTesting(true)
        configManager.config.windowSwitcher.enabled = true
        configManager.config.windowSwitcher.showThumbnails = true
        configManager.config.windowSwitcher.includeMinimized = true
        configManager.config.windowSwitcher.includeHiddenApps = true
        let navWindowSwitcher = NavigationState()
        navWindowSwitcher.selection = .module("window_switcher")
        navWindowSwitcher.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSwitcher),
            size: NSSize(width: 940, height: 1080),
            to: outURL.appendingPathComponent("module_window_switcher.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSwitcher),
            size: NSSize(width: 820, height: 1160),
            to: outURL.appendingPathComponent("module_window_switcher_minwidth.png")
        )
        configManager.config.windowSwitcher = prevWindowSwitcher
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAXSwitcher)

        let navShortcuts = NavigationState()
        navShortcuts.selection = .shortcuts
        navShortcuts.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1200),
            to: outURL.appendingPathComponent("shortcuts_hub.png")
        )

        // Changed shortcuts: toolbar "Reset N Changed…" chip and per-feature Reset buttons.
        let prevPortKillerShortcut = configManager.config.portKiller.shortcut
        let prevWindowSnapperForHub = configManager.config.windowSnapper
        configManager.config.portKiller.shortcut = ShortcutSpec(key: "j", modifiers: [.control, .option, .command])
        configManager.config.windowSnapper.hotKeys.leftHalf = ShortcutSpec(key: "h", modifiers: [.control, .option, .command])
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1200),
            to: outURL.appendingPathComponent("shortcuts_hub_changed.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 820, height: 2600),
            to: outURL.appendingPathComponent("shortcuts_hub_changed_minwidth.png")
        )
        configManager.config.portKiller.shortcut = prevPortKillerShortcut
        configManager.config.windowSnapper = prevWindowSnapperForHub

        // Scrolled down a long page: the floating Top button appears bottom-center.
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 900),
            to: outURL.appendingPathComponent("shortcuts_hub_scrolled.png"),
            prepare: { scrollMainScrollView(in: $0, by: 1400) }
        )

        // Every state of the Shortcuts page toolbar controls, plus the floating Top button.
        let noop: () -> Void = {}
        saveViewSnapshot(
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    HubToggleChip(title: "Hide Disabled", isOn: .constant(false), help: "")
                    HubToggleChip(title: "Hide Disabled", isOn: .constant(true), help: "")
                    HubToggleChip(title: "Hide Disabled", isOn: .constant(false), isEnabled: false, help: "")
                }
                HStack(spacing: 12) {
                    HubButtonGroup(items: [
                        .init(id: "e", title: "Expand All", systemImage: "rectangle.expand.vertical", isEnabled: true, help: "", action: noop),
                        .init(id: "c", title: "Collapse All", systemImage: "rectangle.compress.vertical", isEnabled: false, help: "", action: noop)
                    ])
                    HubToolbarButton(title: "Reset 2 Changed…", systemImage: "arrow.counterclockwise", help: "", action: noop)
                    HubToolbarButton(title: "Reset to Defaults", systemImage: "arrow.counterclockwise", isEnabled: false, help: "", action: noop)
                }
                ScrollToTopButton(action: noop)
            }
            .padding(24)
            .background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 620, height: 200),
            to: outURL.appendingPathComponent("shortcuts_hub_controls.png")
        )

        saveViewSnapshot(
            ShortcutPickerPopover(
                shortcut: configManager.config.clipboard.shortcut,
                defaultShortcut: ClipboardConfig().shortcut,
                sourceID: "clipboard",
                registrationKey: "clipboard.toggle",
                accentColor: .teal,
                onChange: { _ in },
                onStartRecording: {},
                onDismiss: {}
            )
            .background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 352, height: 420),
            to: outURL.appendingPathComponent("shortcut_picker_popover.png")
        )

        let prevHyperKey = configManager.config.hyperKey
        let prevSimAXHyper = PermissionsManager.shared.simulatedAccessibilityGranted
        let prevSimInputHyper = PermissionsManager.shared.simulatedInputMonitoringGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        PermissionsManager.shared.setSimulatedInputMonitoringGranted(true)
        configManager.config.hyperKey.enabled = true
        configManager.config.hyperKey.tapThresholdMs = 250
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1400),
            to: outURL.appendingPathComponent("shortcuts_hub_hyperkey_expanded.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 980, height: 960),
            to: outURL.appendingPathComponent("shortcuts_hub_readme.png")
        )
        configManager.config.hyperKey = prevHyperKey
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAXHyper)
        PermissionsManager.shared.setSimulatedInputMonitoringGranted(prevSimInputHyper)

        let switcherPreviewWindows: [SwitcherWindowItem] = [
            SwitcherWindowItem(
                id: "snap-term",
                pid: 9001,
                windowNumber: 9101,
                bundleIdentifier: "com.apple.Terminal",
                appName: "Terminal",
                title: "zsh — toolbox",
                frameAX: CGRect(x: 40, y: 40, width: 1000, height: 640),
                isMinimized: false,
                isHiddenApp: false,
                isOnActiveSpace: true,
                zOrderRank: 0
            ),
            SwitcherWindowItem(
                id: "snap-safari",
                pid: 9002,
                windowNumber: 9102,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "Apple Developer Documentation — ScreenCaptureKit",
                frameAX: CGRect(x: 100, y: 80, width: 1020, height: 660),
                isMinimized: false,
                isHiddenApp: false,
                isOnActiveSpace: true,
                zOrderRank: 1
            ),
            SwitcherWindowItem(
                id: "snap-notes",
                pid: 9003,
                windowNumber: 9103,
                bundleIdentifier: "com.apple.Notes",
                appName: "Notes",
                title: "Window Switcher Release Checklist",
                frameAX: CGRect(x: 140, y: 120, width: 720, height: 520),
                isMinimized: true,
                isHiddenApp: false,
                isOnActiveSpace: false,
                zOrderRank: Int.max
            ),
            SwitcherWindowItem(
                id: "snap-finder",
                pid: 9004,
                windowNumber: 9104,
                bundleIdentifier: "com.apple.finder",
                appName: "Finder",
                title: "Downloads",
                frameAX: CGRect(x: 200, y: 140, width: 800, height: 520),
                isMinimized: false,
                isHiddenApp: true,
                isOnActiveSpace: false,
                zOrderRank: Int.max
            )
        ]
        var switcherIcons: [pid_t: NSImage] = [:]
        for w in switcherPreviewWindows {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: w.bundleIdentifier) {
                switcherIcons[w.pid] = NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        let switcherThumbs: [Int: NSImage] = [
            9101: syntheticSnapshotThumbnail(
                size: NSSize(width: 320, height: 200),
                headerTitle: "zsh — toolbox",
                accent: NSColor.systemTeal,
                lines: ["./scripts/build-app.sh --fast", "./build/Toolbox.app/... --self-test", "All 51 self-test suites passed."]
            ),
            9102: syntheticSnapshotThumbnail(
                size: NSSize(width: 320, height: 200),
                headerTitle: "Safari — ScreenCaptureKit",
                accent: NSColor.systemBlue,
                lines: ["developer.apple.com", "SCShareableContent", "SCScreenshotManager.captureImage"]
            ),
            9103: syntheticSnapshotThumbnail(
                size: NSSize(width: 320, height: 200),
                headerTitle: "Notes — Checklist",
                accent: NSColor.systemYellow,
                lines: ["- Thumbnail Strip HUD", "- Quick Actions W/M/H/Q", "- Type-to-filter mode"]
            )
        ]
        let switcherStore = WindowSwitcherHUDStore()
        switcherStore.showThumbnails = true
        switcherStore.enableQuickActions = true
        switcherStore.triggerModifier = .option
        switcherStore.triggerKeyLabel = "⇥"
        switcherStore.iconsByPID = switcherIcons
        switcherStore.thumbnailsByWindowNumber = switcherThumbs
        switcherStore.state.open(windows: switcherPreviewWindows, reverse: false, layoutStyle: .strip)
        saveViewSnapshot(
            WindowSwitcherPanelView(
                store: switcherStore,
                onSelectIndex: { _ in },
                onHoverIndex: { _ in },
                onToggleLayout: { _ in },
                onToggleFilterMode: {},
                onClearFilter: {},
                onQuickAction: { _, _ in },
                onCancel: {}
            )
            .frame(width: 780, height: 230),
            size: NSSize(width: 780, height: 230),
            to: outURL.appendingPathComponent("popover_window_switcher.png")
        )
        switcherStore.state.open(windows: switcherPreviewWindows, reverse: false, layoutStyle: .list)
        saveViewSnapshot(
            WindowSwitcherPanelView(
                store: switcherStore,
                onSelectIndex: { _ in },
                onHoverIndex: { _ in },
                onToggleLayout: { _ in },
                onToggleFilterMode: {},
                onClearFilter: {},
                onQuickAction: { _, _ in },
                onCancel: {}
            )
            .frame(width: 560, height: 390),
            size: NSSize(width: 560, height: 390),
            to: outURL.appendingPathComponent("popover_window_switcher_list.png")
        )

        let previewDisplayFrame = CGRect(x: 0, y: 0, width: 1280, height: 760)
        let previewUsableAX = CGRect(x: 0, y: 24, width: 1280, height: 736)
        let previewLayout = DisplayLayoutConfig(
            display: DisplaySignature(
                uuidString: "SNAP-PREVIEW",
                vendorNumber: 1,
                modelNumber: 1,
                serialNumber: 1,
                localizedName: "Studio Display",
                arrangementIndex: 0
            ),
            presetID: DisplayPresetKind.thirds.rawValue,
            division: DisplayPresetKind.thirds.defaultDivision
        )
        let previewZones = SnapGeometry.resolveZones(
            layout: previewLayout,
            usableAXRect: previewUsableAX,
            primaryScreenHeight: 760,
            gaps: GapConfig(outerMarginPoints: 12, innerGapPoints: 10)
        )
        if previewZones.count >= 3 {
            let previewItems = [
                ProfilePreviewOverlayItem(
                    id: "rule-terminal",
                    appName: "Terminal",
                    bundleIdentifier: "com.apple.Terminal",
                    zone: previewZones[0],
                    status: .ready
                ),
                ProfilePreviewOverlayItem(
                    id: "rule-xcode",
                    appName: "Xcode",
                    bundleIdentifier: "com.apple.dt.Xcode",
                    zone: previewZones[1],
                    status: .willLaunch
                ),
                ProfilePreviewOverlayItem(
                    id: "rule-safari",
                    appName: "Safari",
                    bundleIdentifier: "com.apple.Safari",
                    zone: previewZones[2],
                    status: .alreadyPlaced
                )
            ]
            saveViewSnapshot(
                ZStack {
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0))
                    ZoneOverlayPreviewCanvasView(
                        mode: .profileDryRun(
                            profileName: "Coding",
                            items: previewItems,
                            displayTitle: "Studio Display · 3 Columns",
                            style: OverlayStyleConfig()
                        ),
                        displayFrameAX: previewDisplayFrame,
                        usableAXRect: previewUsableAX
                    )
                }
                .frame(width: 1280, height: 760),
                size: NSSize(width: 1280, height: 760),
                to: outURL.appendingPathComponent("window_snapper_overlay_preview.png")
            )
        }

        let topPanelConnected = ConnectedDisplay(
            displayID: 707,
            signature: DisplaySignature(
                uuidString: "SNAP-TOP-PANEL",
                vendorNumber: 1,
                modelNumber: 1,
                serialNumber: 1,
                localizedName: "Studio Display",
                arrangementIndex: 0
            ),
            frameAppKit: previewDisplayFrame,
            visibleFrameAppKit: CGRect(x: 0, y: 0, width: 1280, height: 736),
            frameAX: previewDisplayFrame,
            usableAppKit: CGRect(x: 0, y: 0, width: 1280, height: 736),
            usableAX: previewUsableAX,
            safeAreaInsets: SafeAreaInsets(),
            isMain: true,
            primaryScreenHeight: 760
        )
        let pickerSlots = TopEdgePanelGeometry.visibleSlots(for: TopEdgePanelConfig())
        let pickerLayout = TopEdgePanelGeometry.pickerLayout(for: topPanelConnected, slots: pickerSlots)
        let stackPreviewZones = SnapGeometry.resolveTemplateZones(
            preset: .leftMainRightStack,
            usableAXRect: previewUsableAX,
            primaryScreenHeight: 760,
            gaps: GapConfig(outerMarginPoints: 8, innerGapPoints: 8)
        )
        saveViewSnapshot(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0)),
                        Color(nsColor: NSColor(calibratedRed: 0.13, green: 0.11, blue: 0.22, alpha: 1.0))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ZoneOverlayPreviewCanvasView(
                    mode: .topEdgeTemplatePicker(
                        layout: pickerLayout,
                        activeSlot: .template(.leftMainRightStack),
                        hoveredCellIndex: 1,
                        previewZones: stackPreviewZones,
                        highlightedZone: stackPreviewZones.dropFirst().first,
                        style: OverlayStyleConfig()
                    ),
                    displayFrameAX: previewDisplayFrame,
                    usableAXRect: previewUsableAX
                )
            }
            .frame(width: 1280, height: 760),
            size: NSSize(width: 1280, height: 760),
            to: outURL.appendingPathComponent("window_snapper_top_panel_picker.png")
        )

        let quartersPreviewZones = SnapGeometry.resolveTemplateZones(
            preset: .quarters,
            usableAXRect: previewUsableAX,
            primaryScreenHeight: 760,
            gaps: GapConfig(outerMarginPoints: 8, innerGapPoints: 8)
        )
        if quartersPreviewZones.count == 4 {
            let terminalThumb = syntheticSnapshotThumbnail(
                size: NSSize(width: 360, height: 220),
                headerTitle: "zsh — toolbox",
                accent: NSColor.systemTeal,
                lines: ["swift build", "Build complete! (2.41s)", "./build/Toolbox --self-test", "All 41 suites passed."]
            )
            let safariDocsThumb = syntheticSnapshotThumbnail(
                size: NSSize(width: 340, height: 220),
                headerTitle: "Safari — API Docs",
                accent: NSColor.systemBlue,
                lines: ["developer.apple.com", "ApplicationServices / AXUIElement", "SCShareableContent & CGWindowList"]
            )
            let notesThumb = syntheticSnapshotThumbnail(
                size: NSSize(width: 320, height: 220),
                headerTitle: "Notes — Sprint Checklist",
                accent: NSColor.systemYellow,
                lines: ["- Template picker", "- Glass panes", "- App cards + fallback"]
            )
            let mockCandidates: [AppCardCandidate] = [
                AppCardCandidate(
                    pid: 5001,
                    bundleIdentifier: "com.apple.Terminal",
                    appName: "Terminal",
                    windowTitle: "zsh — toolbox",
                    windowNumber: 8001,
                    windowFrameAX: CGRect(x: 40, y: 40, width: 1080, height: 660),
                    isMinimized: false,
                    zOrderRank: 0
                ),
                AppCardCandidate(
                    pid: 5004,
                    bundleIdentifier: "com.apple.Safari",
                    appName: "Safari",
                    windowTitle: "API Docs",
                    windowNumber: 8004,
                    windowFrameAX: CGRect(x: 80, y: 60, width: 960, height: 620),
                    isMinimized: false,
                    zOrderRank: 1
                ),
                AppCardCandidate(
                    pid: 5002,
                    bundleIdentifier: "com.apple.Notes",
                    appName: "Notes",
                    windowTitle: "Sprint Checklist",
                    windowNumber: 8002,
                    windowFrameAX: CGRect(x: 120, y: 80, width: 780, height: 480),
                    isMinimized: false,
                    zOrderRank: 2
                ),
                AppCardCandidate(
                    pid: 5003,
                    bundleIdentifier: "com.apple.calculator",
                    appName: "Calculator",
                    windowTitle: "Basic",
                    windowNumber: 8003,
                    windowFrameAX: CGRect(x: 200, y: 120, width: 320, height: 240),
                    isMinimized: false,
                    zOrderRank: 3
                )
            ]
            var mockIcons: [pid_t: NSImage] = [:]
            for c in mockCandidates {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: c.bundleIdentifier) {
                    mockIcons[c.pid] = NSWorkspace.shared.icon(forFile: url.path)
                }
            }
            let mockThumbs: [Int: NSImage] = [
                8001: terminalThumb,
                8004: safariDocsThumb,
                8002: notesThumb
            ]
            let firstPaneFrame = quartersPreviewZones[0].frameInAX

            saveViewSnapshot(
                ZStack(alignment: .topLeading) {
                    LinearGradient(
                        colors: [
                            Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.18, alpha: 1.0)),
                            Color(nsColor: NSColor(calibratedRed: 0.14, green: 0.11, blue: 0.22, alpha: 1.0))
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    // Occupied cell 0 showing a snapped app window
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Circle().fill(Color.red.opacity(0.85)).frame(width: 9, height: 9)
                            Circle().fill(Color.yellow.opacity(0.85)).frame(width: 9, height: 9)
                            Circle().fill(Color.green.opacity(0.85)).frame(width: 9, height: 9)
                            Text("Safari — Snapped Window")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 10)

                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.06))
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                    }
                    .frame(width: firstPaneFrame.width, height: firstPaneFrame.height)
                    .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    )
                    .offset(x: firstPaneFrame.minX, y: firstPaneFrame.minY)

                    // Remaining 3 cells as Glass Panes (1 active showing cards, 2 inactive)
                    ForEach(Array(quartersPreviewZones.dropFirst().enumerated()), id: \.element.id) { idx, zone in
                        let paneItem = GlassPaneItem(id: zone.id, zone: zone)
                        GlassPaneSurfaceView(
                            pane: paneItem,
                            isActive: idx == 0,
                            candidates: mockCandidates,
                            thumbnailsByWindowNumber: mockThumbs,
                            iconsByPID: mockIcons,
                            style: OverlayStyleConfig(),
                            showThumbnails: true,
                            isEmbeddedInBackdrop: true,
                            onActivate: {},
                            onSelectCandidate: { _ in },
                            onDismiss: {}
                        )
                        .frame(width: zone.frameInAX.width, height: zone.frameInAX.height)
                        .offset(x: zone.frameInAX.minX, y: zone.frameInAX.minY)
                    }
                }
                .frame(width: 1280, height: 760, alignment: .topLeading),
                size: NSSize(width: 1280, height: 760),
                to: outURL.appendingPathComponent("window_snapper_glass_panes.png")
            )
        }

        let flashTriggerRect = TopEdgePanelGeometry.triggerZoneRectAX(
            for: topPanelConnected,
            layout: pickerLayout,
            triggerDistancePoints: 24,
            cornerBandPoints: 48
        )
        saveViewSnapshot(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0)),
                        Color(nsColor: NSColor(calibratedRed: 0.13, green: 0.11, blue: 0.22, alpha: 1.0))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ZoneOverlayPreviewCanvasView(
                    mode: .triggerZoneFlash(
                        regions: [
                            TriggerFlashRegion(
                                id: "top-edge-trigger",
                                frameAX: flashTriggerRect,
                                isZeroHairline: false,
                                cornerRadius: 8
                            )
                        ],
                        bannerText: "Top-Edge Trigger · 24 pt",
                        bannerAnchorAX: CGPoint(x: flashTriggerRect.midX, y: flashTriggerRect.maxY + 20),
                        style: OverlayStyleConfig()
                    ),
                    displayFrameAX: previewDisplayFrame,
                    usableAXRect: previewUsableAX
                )
            }
            .frame(width: 1280, height: 760),
            size: NSSize(width: 1280, height: 760),
            to: outURL.appendingPathComponent("window_snapper_trigger_flash.png")
        )

        let edgePullFlashRects = SnapGeometry.edgePullFlashRectsAX(
            usableAX: previewUsableAX,
            edgeProximityPoints: 12,
            cornerBandPoints: 48
        )
        let edgeLabels = ["left", "right", "top"]
        saveViewSnapshot(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0)),
                        Color(nsColor: NSColor(calibratedRed: 0.13, green: 0.11, blue: 0.22, alpha: 1.0))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ZoneOverlayPreviewCanvasView(
                    mode: .triggerZoneFlash(
                        regions: zip(edgeLabels, edgePullFlashRects).map { label, rect in
                            TriggerFlashRegion(
                                id: "edge-\(label)",
                                frameAX: rect,
                                isZeroHairline: false,
                                cornerRadius: 6
                            )
                        },
                        bannerText: "Edge Magnetic Pull · 12 pt",
                        bannerAnchorAX: CGPoint(x: previewUsableAX.midX, y: previewUsableAX.minY + 36),
                        style: OverlayStyleConfig()
                    ),
                    displayFrameAX: previewDisplayFrame,
                    usableAXRect: previewUsableAX
                )
            }
            .frame(width: 1280, height: 760),
            size: NSSize(width: 1280, height: 760),
            to: outURL.appendingPathComponent("window_snapper_edge_pull_flash.png")
        )

        let styleFlashZones = SnapGeometry.stylePreviewZonesAX(
            usableAXRect: previewUsableAX,
            primaryScreenHeight: 760,
            gaps: GapConfig(outerMarginPoints: 12, innerGapPoints: 12)
        )
        saveViewSnapshot(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0)),
                        Color(nsColor: NSColor(calibratedRed: 0.13, green: 0.11, blue: 0.22, alpha: 1.0))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ZoneOverlayPreviewCanvasView(
                    mode: .zoneStyleFlash(
                        zones: styleFlashZones,
                        bannerText: "Tile Spacing · Relaxed (12 pt)",
                        style: OverlayStyleConfig(borderWidthPoints: 4.0)
                    ),
                    displayFrameAX: previewDisplayFrame,
                    usableAXRect: previewUsableAX
                )
            }
            .frame(width: 1280, height: 760),
            size: NSSize(width: 1280, height: 760),
            to: outURL.appendingPathComponent("window_snapper_style_flash.png")
        )

        let editorInitialLayout = DisplayLayoutConfig(
            display: topPanelConnected.signature,
            presetID: DisplayPresetKind.leftMainRightStack.rawValue,
            division: DisplayDivision(columnWeights: [1.3, 0.7], rowWeights: [0.8, 1.2])
        )
        saveViewSnapshot(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0)),
                        Color(nsColor: NSColor(calibratedRed: 0.13, green: 0.11, blue: 0.22, alpha: 1.0))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ZoneOnScreenEditorView(
                    display: topPanelConnected,
                    initialLayout: editorInitialLayout,
                    gaps: GapConfig(outerMarginPoints: 8, innerGapPoints: 8),
                    style: OverlayStyleConfig(),
                    onSave: { _ in },
                    onCancel: {}
                )
            }
            .frame(width: 1280, height: 760),
            size: NSSize(width: 1280, height: 760),
            to: outURL.appendingPathComponent("window_snapper_onscreen_editor.png")
        )

        let navJSON = NavigationState()
        navJSON.selection = .jsonConfig
        navJSON.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navJSON),
            size: NSSize(width: 940, height: 660),
            to: outURL.appendingPathComponent("json_config.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navJSON),
            size: NSSize(width: 820, height: 680),
            to: outURL.appendingPathComponent("json_config_minwidth.png")
        )

        let navSupport = NavigationState()
        navSupport.selection = .support
        navSupport.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSupport),
            size: NSSize(width: 940, height: 840),
            to: outURL.appendingPathComponent("support.png")
        )
        saveViewSnapshot(
            SupporterUnlockSheet(onCustomize: {}, onDismiss: {}),
            size: NSSize(width: 488, height: 560),
            to: outURL.appendingPathComponent("supporter_unlock_sheet.png")
        )

        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let baseIcon = NSImage(contentsOf: icnsURL) {
            let supporterIcon = SupportState.makeSupporterDockIcon(from: baseIcon)
            saveViewSnapshot(
                Image(nsImage: supporterIcon)
                    .resizable()
                    .frame(width: 256, height: 256)
                    .padding(16),
                size: NSSize(width: 288, height: 288),
                to: outURL.appendingPathComponent("supporter_dock_icon.png")
            )
        }

        let navSettings = NavigationState()
        navSettings.selection = .settings
        navSettings.isSidebarVisible = true
        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: nil,
            lastCheckedAt: Date()
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 1800),
            to: outURL.appendingPathComponent("settings_up_to_date.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 900),
            to: outURL.appendingPathComponent("settings_scrolled.png"),
            prepare: { scrollMainScrollView(in: $0, by: 5000) }
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 820, height: 1920),
            to: outURL.appendingPathComponent("settings_minwidth.png")
        )
        saveViewSnapshot(
            SettingsView(iconPickerInitiallyExpanded: true),
            size: NSSize(width: 940, height: 1000),
            to: outURL.appendingPathComponent("settings_icon_picker.png")
        )

        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: true,
            checkProgress: 0.62,
            pendingUpdateVersion: nil,
            lastCheckedAt: Date().addingTimeInterval(-3600)
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 1720),
            to: outURL.appendingPathComponent("settings_checking.png")
        )

        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: "1.1",
            pendingUpdateSizeBytes: 3_420_000,
            lastCheckedAt: Date()
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 1720),
            to: outURL.appendingPathComponent("settings_update_available.png")
        )

        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 470),
            to: outURL.appendingPathComponent("menubar_update_available.png")
        )

        saveUpdateDialogSnapshot(to: outURL.appendingPathComponent("update_dialog.png"))

        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: nil,
            lastCheckedAt: nil
        )

        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 470),
            to: outURL.appendingPathComponent("menubar_active.png")
        )

        let pkModule = ModuleRegistry.shared.portKiller
        let prevPorts = pkModule.ports
        let prevFavoritePorts = configManager.config.portKiller.favoritePorts
        let samplePorts: [ListeningPort] = [
            ListeningPort(
                pid: 42108,
                port: 3000,
                processName: "node",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/bin/node",
                workingDirectory: "/Users/dev/projects/web-app",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 42415,
                port: 5173,
                processName: "vite",
                uid: nil,
                addresses: ["127.0.0.1", "[::1]"],
                executablePath: "/opt/homebrew/bin/node",
                workingDirectory: "/Users/dev/projects/frontend",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 43012,
                port: 8000,
                processName: "python3",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/bin/python3",
                workingDirectory: "/Users/dev/projects/api-server",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 19204,
                port: 5432,
                processName: "postgres",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/opt/postgresql/bin/postgres",
                workingDirectory: "/opt/homebrew/var/postgresql",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 19410,
                port: 6379,
                processName: "redis-server",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/bin/redis-server",
                workingDirectory: "/opt/homebrew/var/db/redis",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 812,
                port: 80,
                processName: "nginx",
                uid: 0,
                addresses: ["*"],
                executablePath: "/opt/homebrew/bin/nginx",
                workingDirectory: "/opt/homebrew/etc/nginx",
                isSystemDaemon: false,
                requiresElevation: true,
                seenInLsof: true
            )
        ]
        configManager.config.portKiller.favoritePorts = [3000, 5173]
        pkModule.reload(with: configManager.config)
        pkModule.replacePortsForTesting(samplePorts)
        pkModule.popoverState.resetForOpen(ports: samplePorts)
        saveViewSnapshot(
            ZStack(alignment: .topLeading) {
                PortKillerPopoverView(
                    module: pkModule,
                    uiState: pkModule.popoverState,
                    onClose: {}
                )
                .background(Color(nsColor: .windowBackgroundColor))

                PortKillerTooltipBubbleView(text: "Graceful Stop (SIGTERM) on PID 42108 (↩)")
                    .offset(x: 212, y: 114)
            },
            size: NSSize(width: 480, height: 500),
            to: outURL.appendingPathComponent("popover_port_killer.png")
        )
        configManager.config.portKiller.favoritePorts = prevFavoritePorts
        pkModule.reload(with: configManager.config)
        pkModule.replacePortsForTesting(prevPorts)

        configManager.config.general.appEnabled = false
        registry.reloadAll(with: configManager.config)

        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 470),
            to: outURL.appendingPathComponent("menubar_paused.png")
        )

        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_paused.png")
        )

        configManager.config.general.appEnabled = true
        registry.reloadAll(with: configManager.config)
        DeveloperModeManager.shared.unlock()
        UpdateManager.shared.applySimulationPreset(.updateAvailable, version: "1.2.0", sizeBytes: 3_565_158)

        let navDevUpdates = NavigationState()
        navDevUpdates.selection = .developer(.updates)
        navDevUpdates.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevUpdates),
            size: NSSize(width: 940, height: 1280),
            to: outURL.appendingPathComponent("developer_updates.png")
        )

        let navDevUI = NavigationState()
        navDevUI.selection = .developer(.uiAndModules)
        navDevUI.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevUI),
            size: NSSize(width: 940, height: 820),
            to: outURL.appendingPathComponent("developer_ui_modules.png")
        )

        registry.callControls.applyDeveloperSimulationPreset(.zoomCall)
        let navDevCallControls = NavigationState()
        navDevCallControls.selection = .developer(.callControls)
        navDevCallControls.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevCallControls),
            size: NSSize(width: 940, height: 1320),
            to: outURL.appendingPathComponent("developer_call_controls.png")
        )
        registry.callControls.clearDeveloperSimulation()

        DeveloperEventLog.shared.clear()
        DeveloperEventLog.shared.record(.hotkeys, "Triggered hotkey: clipboard.toggle", detail: "⌃⌥⌘V")
        DeveloperEventLog.shared.record(.dock, "Handled dock click on Safari", detail: "mode: hide_app · wasFrontmost: true")
        DeveloperEventLog.shared.record(.updates, "Applied update preset: Update Available", detail: "version: 1.2.0")
        let navDevEvents = NavigationState()
        navDevEvents.selection = .developer(.eventsAndTaps)
        navDevEvents.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevEvents),
            size: NSSize(width: 940, height: 960),
            to: outURL.appendingPathComponent("developer_events.png")
        )

        // Screen OCR developer section: seed a failed interactive pipeline run (red stage
        // states render) plus a passing offline self-check, and the matching OCR event.
        let devOCR = registry.screenOCR
        devOCR.clearPipelineReport()
        devOCR.setPipelineReportForTesting(OCRPipelineReport(
            kind: .interactive,
            stages: [
                OCRPipelineStage(id: "permission", name: "Screen Recording Permission", status: .pass, detail: "granted"),
                OCRPipelineStage(id: "tempdir", name: "Temp Directory", status: .pass, detail: "/var/folders/5s/…/T"),
                OCRPipelineStage(id: "launch", name: "Launch screencapture", status: .pass, detail: "pid 48213 · -i -x /var/folders/5s/…/toolbox-ocr-pipetest-9F2A….png"),
                OCRPipelineStage(id: "file", name: "Capture File", status: .pass, detail: "toolbox-ocr-pipetest-9F2A….png · 184,220 bytes (kept)"),
                OCRPipelineStage(id: "decode", name: "Image Decode", status: .pass, detail: "812x504 px · kCGColorSpaceSRGB · alpha=1 · near-black 2.4%"),
                OCRPipelineStage(id: "prepare", name: "Image Prep", status: .skipped, detail: "no upscale (height ≥ 32)"),
                OCRPipelineStage(id: "vision", name: "Vision Recognition", status: .fail, detail: "0 observation(s) · 318 ms · near-black 2.4%"),
                OCRPipelineStage(id: "barcode", name: "QR / Barcode Detection", status: .pass, detail: "0 payload(s)"),
                OCRPipelineStage(id: "output", name: "Combined Output", status: .fail, detail: "empty — no text or QR in the captured region")
            ],
            startedAt: Date(),
            artifactPath: "/var/folders/5s/…/T/toolbox-ocr-pipetest-9F2A….png",
            outputPreview: nil
        ))
        DeveloperEventLog.shared.record(.ocr, "No text found in selection", detail: "image 812x504 · 0 observation(s) · near-black 2.4% · file kept: /var/folders/5s/…/toolbox-ocr-9F2A….png")
        devOCR.setLastFailedCaptureForTesting(
            path: "/var/folders/5s/…/T/toolbox-ocr-9F2A….png",
            note: "812x504 px · near-black 2.4% · 0 observation(s) · still empty"
        )
        let navDevOCR = NavigationState()
        navDevOCR.selection = .developer(.screenOCR)
        navDevOCR.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevOCR),
            size: NSSize(width: 940, height: 1380),
            to: outURL.appendingPathComponent("developer_screen_ocr.png")
        )
        devOCR.setPipelineReportForTesting(nil)
        DeveloperEventLog.shared.clear()

        ConfigCheckpointStore.shared.saveCheckpoint()
        let navDevHotKeys = NavigationState()
        navDevHotKeys.selection = .developer(.hotKeysAndConfig)
        navDevHotKeys.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevHotKeys),
            size: NSSize(width: 940, height: 900),
            to: outURL.appendingPathComponent("developer_hotkeys_config.png")
        )
        ConfigCheckpointStore.shared.clearCheckpoint()
        DeveloperEventLog.shared.clear()

        DeveloperHealthCheckRunner.shared.runAllChecks()
        let navDevChecks = NavigationState()
        navDevChecks.selection = .developer(.checksAndDiagnostics)
        navDevChecks.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevChecks),
            size: NSSize(width: 940, height: 1750),
            to: outURL.appendingPathComponent("developer_checks.png")
        )

        UpdateManager.shared.clearSimulation()
        DeveloperModeManager.shared.lock()

        saveViewSnapshot(
            DeveloperPinPromptView(onUnlocked: {}, onCancel: {}),
            size: NSSize(width: 360, height: 220),
            to: outURL.appendingPathComponent("developer_pin_prompt.png")
        )

        renderStatusBarPreview(to: outURL.appendingPathComponent("statusbar_icons.png"))

        // Text Size snapshot pass (.large & .extraLarge)
        let prevTextSize = configManager.config.general.textSize
        let navScaledSettings = NavigationState()
        navScaledSettings.selection = .settings
        navScaledSettings.isSidebarVisible = true

        configManager.config.general.textSize = .large
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("text_size_large_dashboard.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScaledSettings),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("text_size_large_settings.png")
        )
        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 540),
            to: outURL.appendingPathComponent("text_size_large_menubar.png")
        )
        saveViewSnapshot(
            HUDToast.makeToastView(title: "Copied to clipboard", symbol: "doc.on.clipboard", tint: .green),
            size: NSSize(width: 340, height: 88),
            to: outURL.appendingPathComponent("text_size_large_hud_toast.png")
        )

        configManager.config.general.textSize = .extraLarge
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScaledSettings),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("text_size_xlarge_settings.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("text_size_xlarge_dashboard.png")
        )
        configManager.config.general.textSize = prevTextSize

        // Clean up temp config dir created by ConfigManager isolated mode
        let tempDir = configManager.configURL.deletingLastPathComponent()
        if tempDir.path.contains("toolbox-isolated-") {
            try? fm.removeItem(at: tempDir)
        }

        print("Saved UI snapshots to \(outURL.path)")
        return 0
    }

    /// Apple's tiling defaults on macOS 15+ (every option on), for the tiling tip snapshots.
    private static let snapshotTilingAllOn = SnapGeometry.evaluateSequoiaTilingConflict(
        windowManagerDefaults: [:],
        macOSMajorVersion: 15
    )

    /// Scrolls the widest scroll view in `root` down by `offset` points, stopping at the bottom
    /// (to snapshot mid-page UI such as the floating Top button).
    private static func scrollMainScrollView(in root: NSView, by offset: CGFloat) {
        func scrollViews(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews(in:))
        }
        guard let scrollView = scrollViews(in: root).max(by: { $0.frame.width < $1.frame.width }) else { return }
        let clip = scrollView.contentView
        let maxOffset = max(0, (scrollView.documentView?.frame.height ?? 0) - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: min(offset, maxOffset)))
        scrollView.reflectScrolledClipView(clip)
    }

    private static func saveViewSnapshot<V: View>(
        _ view: V,
        size: NSSize,
        to url: URL,
        prepare: ((NSView) -> Void)? = nil
    ) {
        let darkWrapped = ZStack {
            Color(red: 0.145, green: 0.149, blue: 0.165)
            view
        }
        .toolboxDarkAppearance()

        let hosting = NSHostingView(rootView: darkWrapped)
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedRed: 0.145, green: 0.149, blue: 0.165, alpha: 1.0)
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
        hosting.layoutSubtreeIfNeeded()

        if let prepare {
            prepare(hosting)
            // Long enough for the floating Top button's spring (0.28s response) to settle
            // before the bitmap is captured.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.60))
            hosting.layoutSubtreeIfNeeded()
        }

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            fputs("SnapshotRunner could not allocate bitmap rep for \(url.lastPathComponent)\n", stderr)
            window.close()
            return
        }
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.close()
    }

    private static func renderStatusBarPreview(to url: URL) {
        let size = NSSize(width: 520, height: 116)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.17, alpha: 1.0).setFill()
        NSRect(origin: .zero, size: size).fill()

        let specs: [(image: NSImage, label: String, alpha: CGFloat)] = [
            (MenuBarController.makeStatusBarIcon(isActive: true, style: .gearSpanner), "Gear Active", 1.0),
            (MenuBarController.makeStatusBarIcon(isActive: false, style: .gearSpanner), "Gear Paused", 0.55),
            (MenuBarController.makeStatusBarIcon(isActive: true, style: .spannerOnly), "Spanner Active", 1.0),
            (MenuBarController.makeStatusBarIcon(isActive: false, style: .spannerOnly), "Spanner Paused", 0.55)
        ]
        let centers: [CGFloat] = [64, 192, 320, 448]

        let attr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor(white: 0.9, alpha: 1.0)
        ]
        for (index, spec) in specs.enumerated() {
            let center = centers[index]
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
                spec.image.draw(
                    in: NSRect(x: center - 20, y: 46, width: 40, height: 40),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: spec.alpha
                )
            }
            let label = NSAttributedString(string: spec.label, attributes: attr)
            let labelSize = label.size()
            label.draw(at: NSPoint(x: center - labelSize.width / 2, y: 20))
        }

        NSGraphicsContext.restoreGraphicsState()

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }

    private static func syntheticSnapshotThumbnail(
        size: NSSize,
        headerTitle: String,
        accent: NSColor,
        lines: [String]
    ) -> NSImage {
        let img = NSImage(size: size)
        img.lockFocus()
        defer { img.unlockFocus() }

        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.16, alpha: 1.0).setFill()
        NSRect(origin: .zero, size: size).fill()

        let headerH: CGFloat = 28
        NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.22, alpha: 1.0).setFill()
        NSRect(x: 0, y: size.height - headerH, width: size.width, height: headerH).fill()

        accent.withAlphaComponent(0.24).setFill()
        NSRect(x: 0, y: size.height - headerH - 2, width: size.width, height: 2).fill()

        let dotColors: [NSColor] = [.systemRed, .systemYellow, .systemGreen]
        for (i, dot) in dotColors.enumerated() {
            dot.setFill()
            NSBezierPath(ovalIn: NSRect(x: 10 + CGFloat(i) * 14, y: size.height - 19, width: 9, height: 9)).fill()
        }

        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 0.90, alpha: 1.0)
        ]
        NSAttributedString(string: headerTitle, attributes: headerAttrs)
            .draw(at: NSPoint(x: 58, y: size.height - 21))

        let lineAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(white: 0.78, alpha: 1.0)
        ]
        for (idx, line) in lines.enumerated() {
            let y = size.height - headerH - 28 - CGFloat(idx) * 20
            if y > 16 {
                NSAttributedString(string: line, attributes: lineAttrs)
                    .draw(at: NSPoint(x: 14, y: y))
            }
        }
        return img
    }

    private static func syntheticQuickScreenshotSample() -> CGImage? {
        let width = 920
        let height = 540
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep, let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx

        NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.18, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.25, alpha: 1.0).setFill()
        NSRect(x: 44, y: 44, width: width - 88, height: height - 88).fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 24, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        ("Production Deploy Config" as NSString).draw(at: NSPoint(x: 80, y: 420), withAttributes: titleAttrs)

        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .medium),
            .foregroundColor: NSColor(white: 0.85, alpha: 1.0)
        ]
        ("ENDPOINT=https://api.acme.dev/v2" as NSString).draw(at: NSPoint(x: 365, y: 292), withAttributes: bodyAttrs)
        ("OPENAI_API_KEY=sk-proj-examplekey12349a2f" as NSString).draw(at: NSPoint(x: 84, y: 192), withAttributes: bodyAttrs)
        ("OWNER_EMAIL=alex@acme.dev" as NSString).draw(at: NSPoint(x: 84, y: 142), withAttributes: bodyAttrs)

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    private static func saveUpdateDialogSnapshot(to url: URL) {
        let controller = ToolboxUpdateWindowController()
        controller.populatePreviewAvailable(
            version: "1.6.10",
            currentVersion: "1.6.9",
            sizeBytes: 10_593_803,
            notes: """
            ### Added
            - **Shortcut Picker & Chord Switch** — every shortcut row now features a Basic / Advanced chord switch and visual keycap grid, with Hyper Key (`⌃ ⌥ ⌘`) defaults.

            ### Changed
            - **Window Snapper** — Workspace Profile Editor now uses a single primary **Save** button, and active profiles keep a dedicated **Restore** action.
            - **Keep Awake** — redesigned as an on-demand timer with live countdown and inactivity reset.

            ### Fixed
            - **Window Snapper** — connecting an external monitor reliably triggers auto-apply Workspace Profiles even after lock or sleep transitions.
            - **Port Killer** — floating popover closes automatically after stopping a port.
            """
        )
        guard let view = controller.window.contentView else { return }
        controller.window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}
