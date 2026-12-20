import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Developer pages.
    static func snapshotDeveloperPages(outURL: URL) {
        let registry = ModuleRegistry.shared

        DeveloperModeManager.shared.unlock()
        DeveloperSidebarState.shared.setAll(expanded: false)

        // The toast design lab and style gallery, at the shipping defaults.
        saveViewSnapshot(
            ScrollView { DeveloperToastLabView().padding(20) }
                .frame(width: 720)
                .background(Color(nsColor: .windowBackgroundColor))
                .toolboxDarkAppearance(),
            size: NSSize(width: 720, height: 3060),
            to: outURL.appendingPathComponent("developer_toast_lab.png")
        )
        // Settings › Toasts, collapsed as people see it (defaults, no overrides).
        saveViewSnapshot(
            ScrollView { SettingsToastsSection().padding(20) }
                .frame(width: 720)
                .background(Color(nsColor: .windowBackgroundColor))
                .toolboxDarkAppearance(),
            size: NSSize(width: 720, height: 200),
            to: outURL.appendingPathComponent("settings_toasts_collapsed.png")
        )
        // Toasts expanded, to check every style and option.
        saveViewSnapshot(
            ScrollView { SettingsToastsSection(initiallyExpanded: true).padding(20) }
                .frame(width: 720)
                .background(Color(nsColor: .windowBackgroundColor))
                .toolboxDarkAppearance(),
            size: NSSize(width: 720, height: 640),
            to: outURL.appendingPathComponent("settings_toasts.png")
        )

        // The Developer sidebar on its own: Interface open (it holds the selection), the
        // rest collapsed, with a simulation badge riding on the collapsed Updates group.
        let navSidebar = NavigationState()
        navSidebar.selection = .developer(.toasts)
        DeveloperSidebarState.shared.reveal(.toasts)
        DeveloperSidebarState.shared.toggle(.diagnostics)
        saveViewSnapshot(
            DeveloperSidebarSection(navState: navSidebar)
                .padding(12)
                .frame(width: 260)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Color(nsColor: .windowBackgroundColor))
                .toolboxDarkAppearance(),
            size: NSSize(width: 260, height: 640),
            to: outURL.appendingPathComponent("developer_sidebar.png")
        )
        DeveloperSidebarState.shared.setAll(expanded: false)

        UpdateManager.shared.applySimulationPreset(.updateAvailable, version: "1.2.0", sizeBytes: 3_565_158)

        let navDevUpdates = NavigationState()
        navDevUpdates.selection = .developer(.updateState)
        navDevUpdates.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevUpdates),
            size: NSSize(width: 940, height: 1280),
            to: outURL.appendingPathComponent("developer_updates.png")
        )

        let navDevUI = NavigationState()
        navDevUI.selection = .developer(.toasts)
        navDevUI.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevUI),
            size: NSSize(width: 940, height: 820),
            to: outURL.appendingPathComponent("developer_toasts.png")
        )

        let permissions = PermissionsManager.shared
        let savedScreenSim = permissions.simulatedGrant(.screenRecording)
        permissions.setSimulatedGrant(.screenRecording, false)
        let navDevPermissions = NavigationState()
        navDevPermissions.selection = .developer(.permissions)
        navDevPermissions.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevPermissions),
            size: NSSize(width: 940, height: 1100),
            to: outURL.appendingPathComponent("developer_permissions.png")
        )
        permissions.setSimulatedGrant(.screenRecording, savedScreenSim)

        registry.callControls.applyDeveloperSimulationPreset(.zoomCall)
        let navDevCallControls = NavigationState()
        navDevCallControls.selection = .developer(.callSimulation)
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
        navDevEvents.selection = .developer(.eventLog)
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
        navDevOCR.selection = .developer(.ocrPipeline)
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
        navDevHotKeys.selection = .developer(.hotKeys)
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
        navDevChecks.selection = .developer(.healthChecks)
        navDevChecks.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDevChecks),
            size: NSSize(width: 940, height: 1750),
            to: outURL.appendingPathComponent("developer_checks.png")
        )

        UpdateManager.shared.clearSimulation()
        DeveloperModeManager.shared.lock()

        saveViewSnapshot(
            ToolboxDialogSnapshotFrame { DeveloperPinPromptView(onUnlocked: {}, onCancel: {}) },
            size: NSSize(width: 460, height: 300),
            to: outURL.appendingPathComponent("developer_pin_prompt.png")
        )
    }
}
