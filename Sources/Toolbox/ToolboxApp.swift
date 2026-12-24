import AppKit
import IOKit.hidsystem

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var allowImmediateTermination = false
    private var menuBarController: MenuBarController?
    private var lastAppliedConfig: ToolboxConfig?

    static func terminateNow() {
        allowImmediateTermination = true
        NSApp.terminate(nil)
    }

    /// Whether launch should show the Dashboard. Debug (`--fast`) builds accept `--no-dashboard`
    /// to override `openDashboardOnLaunch` and permission-reopen paths for that launch only.
    /// Release builds ignore `--no-dashboard`.
    static func shouldShowDashboardOnLaunch(
        openDashboardOnLaunch: Bool,
        didReopenAfterScreenGrant: Bool,
        screenGrantFromDashboard: Bool,
        didReopenAfterInputGrant: Bool,
        arguments: [String] = CommandLine.arguments
    ) -> Bool {
#if DEBUG
        if arguments.contains("--no-dashboard") {
            return false
        }
#else
        _ = arguments
#endif
        return openDashboardOnLaunch
            || (didReopenAfterScreenGrant && screenGrantFromDashboard)
            || didReopenAfterInputGrant
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Self.allowImmediateTermination = true
            }
        }
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared
        let permissions = PermissionsManager.shared
        _ = UpdateManager.shared

        self.menuBarController = MenuBarController()
        applyGeneralPreferences(configManager.config.general)

        configManager.onConfigChanged = { [weak self] newConfig in
            if let prev = self?.lastAppliedConfig {
                let iconChanged = prev.general.appIconPreset != newConfig.general.appIconPreset
                    || prev.general.appIconInlayStyle != newConfig.general.appIconInlayStyle
                    || prev.general.appIconFollowsAppearance != newConfig.general.appIconFollowsAppearance
                if iconChanged {
                    SupportState.shared.syncDockIconBadge()
                }
                if prev.general.menuBarIconStyle != newConfig.general.menuBarIconStyle {
                    self?.menuBarController?.updateAppearance(isActive: newConfig.general.appEnabled)
                }
                if prev.runtimeBehaviorEquals(newConfig) {
                    self?.lastAppliedConfig = newConfig
                    return
                }
            }
            self?.lastAppliedConfig = newConfig
            self?.applyGeneralPreferences(newConfig.general)
            registry.reloadAll(with: newConfig)
        }

        // Reload all modules when the Accessibility permission state changes in either
        // direction, so permission gated modules (event taps) start/stop and report correctly.
        permissions.onAccessibilityChanged = { _ in
            registry.reloadAll(with: configManager.config)
        }
        permissions.onInputMonitoringChanged = { _ in
            registry.hyperKey.reload(with: configManager.config)
        }

        // Start all enabled modules immediately (Accessibility-gated modules wait gracefully without blocking launch).
        registry.reloadAll(with: configManager.config)
        self.lastAppliedConfig = configManager.config

        // Screen OCR & Quick Screenshot: remove capture artifacts left behind by the previous session
        // (failed OCR captures are intentionally kept on disk for diagnosis, so they must
        // not accumulate across launches).
        ScreenOCRModule.sweepStaleTempFiles()
        QuickScreenshotModule.sweepStaleTempFiles()
        ImageCompressorModule.sweepStaleTempFiles()

        let pendingReopenAt = UserDefaults.standard.double(forKey: ScreenOCRModule.pendingReopenToastKey)
        let didReopenAfterScreenGrant = pendingReopenAt > 0
            && (Date().timeIntervalSince1970 - pendingReopenAt) <= 30
            && registry.screenOCR.screenRecordingGranted
        // After "Quit & Reopen", come back to the Dashboard only if the request started there.
        // Both markers are written together when the grant lands, so they're consumed together.
        var screenGrantFromDashboard = false
        if pendingReopenAt > 0 {
            screenGrantFromDashboard = UserDefaults.standard.bool(forKey: ScreenOCRModule.pendingReopenFromDashboardKey)
            UserDefaults.standard.removeObject(forKey: ScreenOCRModule.pendingReopenToastKey)
            UserDefaults.standard.removeObject(forKey: ScreenOCRModule.pendingReopenFromDashboardKey)
        }

        let pendingInputReopenAt = UserDefaults.standard.double(forKey: PermissionsManager.pendingInputMonitoringReadyToastKey)
        let didReopenAfterInputGrant = pendingInputReopenAt > 0
            && (Date().timeIntervalSince1970 - pendingInputReopenAt) <= 30
            && permissions.actualInputMonitoringGranted
        let inputGrantFromDashboard = UserDefaults.standard.bool(forKey: PermissionsManager.pendingInputMonitoringFromDashboardKey)
        if pendingInputReopenAt > 0 {
            UserDefaults.standard.removeObject(forKey: PermissionsManager.pendingInputMonitoringReadyToastKey)
            UserDefaults.standard.removeObject(forKey: PermissionsManager.pendingInputMonitoringFromDashboardKey)
        }
        SupportState.shared.syncDockIconBadge()
        SupportState.shared.startObservingSystemAppearance()

        let shouldShowDashboard = Self.shouldShowDashboardOnLaunch(
            openDashboardOnLaunch: configManager.config.general.openDashboardOnLaunch,
            didReopenAfterScreenGrant: didReopenAfterScreenGrant,
            screenGrantFromDashboard: screenGrantFromDashboard,
            didReopenAfterInputGrant: didReopenAfterInputGrant && inputGrantFromDashboard
        )
        if shouldShowDashboard {
            MainWindowController.shared.show(destination: didReopenAfterInputGrant ? .shortcuts : .dashboard)
            if !PermissionsManager.isRunningInDiagnosticMode,
               !configManager.config.general.hasSeenAccessibilityOnboarding,
               !permissions.actualAccessibilityGranted,
               !didReopenAfterInputGrant {
                permissions.presentOnboardingModal()
            } else if didReopenAfterScreenGrant && !PermissionsManager.isRunningInDiagnosticMode {
                HUDToast.shared.show(
                    title: "Screen Recording allowed. Screen OCR is ready.",
                    symbol: "checkmark.shield.fill",
                    tone: .success
                )
            } else if didReopenAfterInputGrant && !PermissionsManager.isRunningInDiagnosticMode {
                HUDToast.shared.show(
                    title: "Input Monitoring allowed. Caps Lock Hyper Key is ready.",
                    symbol: "checkmark.shield.fill",
                    tone: .success
                )
            }
        } else {
            if didReopenAfterScreenGrant && !PermissionsManager.isRunningInDiagnosticMode {
                HUDToast.shared.show(
                    title: "Screen Recording allowed. Screen OCR is ready.",
                    symbol: "checkmark.shield.fill",
                    tone: .success
                )
            }
            if didReopenAfterInputGrant && !PermissionsManager.isRunningInDiagnosticMode {
                HUDToast.shared.show(
                    title: "Input Monitoring allowed. Caps Lock Hyper Key is ready.",
                    symbol: "checkmark.shield.fill",
                    tone: .success
                )
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if ConfigManager.shared.config.general.openDashboardOnDockClick {
            MainWindowController.shared.show(destination: nil)
        } else if let toolWindow = MainWindowController.shared.stackGuard.frontmostToolWindow() {
            // "Open Dashboard on Dock click" is off: bring back the tool window you were using
            // (Image Studio, a Screenshot Editor) rather than the Dashboard.
            toolWindow.makeKeyAndOrderFront(nil)
        } else if flag || MainWindowController.shared.stackGuard.isPutAway {
            // Only the Dashboard is open, so the Dock click is asking for it.
            MainWindowController.shared.show(destination: nil)
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.allowImmediateTermination
            || ModuleRegistry.shared.screenOCR.shouldAllowSystemQuitAndReopen
            || ModuleRegistry.shared.quickScreenshot.shouldAllowSystemQuitAndReopen
            || ModuleRegistry.shared.windowSwitcher.shouldAllowSystemQuitAndReopen
            || PermissionsManager.shared.isAwaitingAccessibilityGrant
            || PermissionsManager.shared.shouldAllowSystemQuitAndReopenForInputMonitoring
            || Self.isExternalSystemQuitRequest() {
            return .terminateNow
        }
        if ConfigManager.shared.config.general.dockQuitBehavior == .closeWindow,
           let win = MainWindowController.shared.currentWindow,
           win.isVisible {
            win.close()
            return .terminateCancel
        }
        return .terminateNow
    }

    /// Returns `true` when an external process other than the Dock (such as System Settings'
    /// "Quit & Reopen" button after granting Screen Recording) sends `kAEQuitApplication`.
    private static func isExternalSystemQuitRequest() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else {
            return false
        }
        guard let pidDesc = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)) else {
            return false
        }
        let senderPID = pidDesc.int32Value
        guard senderPID > 0, senderPID != ProcessInfo.processInfo.processIdentifier else {
            return false
        }
        let senderBundleID = NSRunningApplication(processIdentifier: senderPID)?.bundleIdentifier
        return senderBundleID != "com.apple.dock"
    }

    func applicationWillTerminate(_ notification: Notification) {
        ModuleRegistry.shared.cleanLock.stop()
        ModuleRegistry.shared.callControls.stop()
        ModuleRegistry.shared.screenOCR.stop()
        ModuleRegistry.shared.quickScreenshot.stop()
        ModuleRegistry.shared.imageCompressor.stop()
        ModuleRegistry.shared.windowSnapper.stop()
        ModuleRegistry.shared.finderEnhancer.stop()
        ModuleRegistry.shared.windowSwitcher.stop()
        ModuleRegistry.shared.hyperKey.stop()
    }

    private func applyGeneralPreferences(_ general: GeneralConfig) {
        let policy: NSApplication.ActivationPolicy = general.showInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
        menuBarController?.setVisible(general.showInMenuBar, isActive: general.appEnabled)
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Toolbox", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}

@main
enum ToolboxMain {
    static func main() {
        if CommandLine.arguments.contains("--check-screen-recording") {
            if #available(macOS 10.15, *) {
                exit(CGPreflightScreenCaptureAccess() ? 0 : 1)
            }
            exit(0)
        }

        if CommandLine.arguments.contains("--check-input-monitoring") {
            exit(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted ? 0 : 1)
        }

        if CommandLine.arguments.contains("--version") || CommandLine.arguments.contains("-v") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            print("Toolbox \(version)")
            return
        }

        if let testIdx = CommandLine.arguments.firstIndex(of: "--self-test") {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            let nextIdx = testIdx + 1
            if nextIdx < CommandLine.arguments.count {
                let arg = CommandLine.arguments[nextIdx]
                if arg == "--list" {
                    SelfTestRunner.listSuites()
                    exit(0)
                } else if arg == "--filter" {
                    let filterValue = nextIdx + 1 < CommandLine.arguments.count ? CommandLine.arguments[nextIdx + 1] : ""
                    exit(SelfTestRunner.run(filter: filterValue))
                } else if !arg.hasPrefix("-") {
                    exit(SelfTestRunner.run(filter: arg))
                }
            }
            exit(SelfTestRunner.run(filter: nil))
        }

        if let snapIdx = CommandLine.arguments.firstIndex(of: "--snapshot-ui") {
            let outPath: String
            if snapIdx + 1 < CommandLine.arguments.count {
                outPath = CommandLine.arguments[snapIdx + 1]
            } else {
                outPath = FileManager.default.currentDirectoryPath + "/.work/snapshots"
            }
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            exit(SnapshotRunner.run(outputDir: outPath))
        }

        if let ocrIdx = CommandLine.arguments.firstIndex(of: "--ocr-file") {
            let path: String?
            if ocrIdx + 1 < CommandLine.arguments.count {
                path = CommandLine.arguments[ocrIdx + 1]
            } else {
                path = nil
            }
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            exit(OCRCliRunner.runFile(path: path))
        }

        if CommandLine.arguments.contains("--ocr-capture") {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            exit(OCRCliRunner.runCapture())
        }

        // Single-instance guard: focus an already-running Toolbox.app instead of spawning duplicates,
        // while allowing a brief overlap window if macOS "Quit & Reopen" is replacing a terminating instance.
        if let bundleID = Bundle.main.bundleIdentifier {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            var otherInstance = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first(where: { $0.processIdentifier != currentPID && !$0.isTerminated })
            if otherInstance != nil {
                for _ in 0..<20 {
                    usleep(40_000)
                    otherInstance = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                        .first(where: { $0.processIdentifier != currentPID && !$0.isTerminated })
                    if otherInstance == nil {
                        break
                    }
                }
            }
            if let existing = otherInstance {
                existing.activate()
                return
            }
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
