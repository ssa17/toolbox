import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testPortScannerParsersAndElevatedMerge() {
        let syntheticLsof = """
        p1234
        cnode
        u501
        f19
        n127.0.0.1:3000
        f20
        n[::1]:3000
        f21
        n127.0.0.1:9229
        p5678
        cpython3.11
        u501
        f5
        n*:8080
        """

        let syntheticNetstat = """
        Active Internet connections (including servers)
        Proto Recv-Q Send-Q  Local Address          Foreign Address        (state)          rxbytes      txbytes  rhiwat  shiwat          process:pid    state
        tcp4       0      0  127.0.0.1.3000         *.*                    LISTEN                 0            0  131072  131072             node:1234   00100
        tcp6       0      0  ::1.3000               *.*                    LISTEN                 0            0  131072  131072             node:1234   00100
        tcp4       0      0  *.80                   *.*                    LISTEN                 0            0  131072  131072            nginx:412    00100
        tcp4       0      0  127.0.0.1.49401        *.*                    LISTEN                 0            0  131072  131072 Antigravity Help:1616   00100
        tcp4       0      0  127.0.0.1.8000         127.0.0.1.51603        ESTABLISHED          760         2122  408000  146988       python3.11:1384   00102
        """

        let lsofRecs = PortScanner.parseLsofOutput(syntheticLsof)
        let netstatRecs = PortScanner.parseNetstatOutput(syntheticNetstat)

        expect(lsofRecs.count == 4, "Expected 4 lsof socket records, got \(lsofRecs.count)")
        expect(netstatRecs.count == 4, "Expected 4 netstat LISTEN records (ignoring ESTABLISHED), got \(netstatRecs.count)")
        expect(netstatRecs.contains(where: { $0.pid == 1616 && $0.command == "Antigravity Help" && $0.port == 49401 }), "netstat parser should preserve spaces in process names")

        let merged = PortScanner.mergeAndDeduplicate(
            lsofRecords: lsofRecs,
            netstatRecords: netstatRecs,
            currentUID: 501
        ) { pid in
            if pid == 412 {
                return ProcessMetadata(command: "nginx", uid: 0, executablePath: "/opt/homebrew/bin/nginx", workingDirectory: "/etc/nginx")
            }
            if pid == 1234 {
                return ProcessMetadata(command: "node", uid: 501, executablePath: "/usr/local/bin/node", workingDirectory: "/Users/dev/myapp")
            }
            return ProcessMetadata(command: nil, uid: nil, executablePath: nil, workingDirectory: nil)
        }

        // Expect: 412:80, 1234:3000 (deduped), 5678:8080, 1234:9229, 1616:49401 -> 5 entries
        expect(merged.count == 5, "Expected 5 deduplicated entries, got \(merged.count)")

        if let node3000 = merged.first(where: { $0.pid == 1234 && $0.port == 3000 }) {
            expect(node3000.addresses == ["127.0.0.1", "[::1]"], "Dual-stack node:3000 should collapse IPv4+IPv6: \(node3000.addresses)")
            expect(node3000.bindDisplay == "localhost (IPv4 + IPv6)", "bindDisplay mismatch: \(node3000.bindDisplay)")
            expect(!node3000.requiresElevation, "Same-UID process must not require elevation")
            expect(node3000.cwdBasename == "myapp", "cwdBasename mismatch: \(node3000.cwdBasename ?? "nil")")
        } else {
            failures.append("Missing merged entry for node:3000")
        }

        expect(merged.contains(where: { $0.pid == 1234 && $0.port == 9229 }), "Multi-port process should keep distinct (pid, port) entries")

        if let nginx80 = merged.first(where: { $0.pid == 412 && $0.port == 80 }) {
            expect(nginx80.requiresElevation, "Root-owned nginx:80 must be marked requiresElevation = true")
            expect(nginx80.ownerLabel == "root", "Root-owned nginx:80 ownerLabel should be 'root'")
            expect(!nginx80.seenInLsof, "Root-owned nginx:80 was surfaced via netstat, not lsof")
            expect(!nginx80.isSystemDaemon, "Root dev server nginx must not be hidden as an Apple system daemon")
        } else {
            failures.append("Missing root-owned nginx:80 entry from netstat merge")
        }
    }
    static func testPortKillerSafetyAndLiveLoopbackListener() {
        expect(!PortKillerModule.validateKillTarget(pid: 0), "Must refuse PID 0")
        expect(!PortKillerModule.validateKillTarget(pid: 1), "Must refuse PID 1 (launchd)")
        expect(!PortKillerModule.validateKillTarget(pid: -1), "Must refuse negative PID")
        expect(!PortKillerModule.validateKillTarget(pid: ProcessInfo.processInfo.processIdentifier), "Must refuse self PID")
        expect(PortKillerModule.validateKillTarget(pid: 999_999), "Should allow normal non-self PID > 1")

        let module = PortKillerModule()
        let panel = module.ensurePanel()
        expect(!panel.hidesOnDeactivate, "PortKiller nonactivatingPanel must set hidesOnDeactivate = false")
        expect(panel.acceptsMouseMovedEvents, "PortKiller panel must accept mouse moved events for hover tooltips and cursors")
        expect(
            panel.contentView?.subviews.contains(where: { $0 is PointerCursorHostingView<PortKillerPopoverView> }) == true,
            "PortKiller panel must use PointerCursorHostingView to preserve hover cursors across layout and cursorUpdate"
        )

        // Verify PortKillerTooltipState respects 0.5s delay and exit-after-enter race protection
        let tipState = PortKillerTooltipState()
        var presented: HoverTooltipTarget?
        tipState.onPresent = { presented = $0 }
        tipState.setTooltip(HoverTooltipTarget(id: "btnA", text: "A", screenRect: CGRect(x: 10, y: 10, width: 20, height: 20)))
        expect(presented == nil, "Tooltip must wait 0.5s before presenting")
        tipState.setTooltip(HoverTooltipTarget(id: "btnB", text: "B", screenRect: CGRect(x: 40, y: 10, width: 20, height: 20)))
        tipState.setTooltip(nil, clearingID: "btnA") // Delayed exit from A must NOT cancel B
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
        expect(presented?.id == "btnB", "Delayed exit for previous control must not cancel newer hovered tooltip")
        tipState.setTooltip(nil)
        expect(presented == nil, "Clearing tooltip state must hide presented tooltip")

        // Verify tooltip presents in an ignoresMouseEvents child NSPanel without mutating the popover hosting view
        panel.setFrame(NSRect(x: -5000, y: -5000, width: 400, height: 400), display: true)
        panel.orderFrontRegardless()
        let hostingView = panel.contentView?.subviews.first { $0 is PointerCursorHostingView<PortKillerPopoverView> }
        let hostingSubviewsBefore = hostingView?.subviews.count ?? -1
        module.updateTooltipPanel(
            with: HoverTooltipTarget(
                id: "test.tip",
                text: "Graceful Stop (SIGTERM)",
                screenRect: CGRect(x: -4720, y: -4760, width: 44, height: 20)
            ),
            requireMouseInside: false
        )
        let tipPanel = module.tooltipPanel
        expect(tipPanel != nil, "Tooltip must allocate a dedicated child NSPanel")
        expect(tipPanel?.ignoresMouseEvents == true, "Tooltip panel must ignore mouse events so hover stays on button")
        expect(tipPanel?.parent === panel, "Tooltip panel must attach as a child window of the popover panel")
        expect((hostingView?.subviews.count ?? -1) == hostingSubviewsBefore, "Presenting tooltip must not mutate popover hosting view")
        module.updateTooltipPanel(with: nil)
        expect(tipPanel?.parent == nil && tipPanel?.isVisible == false, "Clearing tooltip must detach and hide child panel")
        panel.orderOut(nil)

        // Bind a real ephemeral TCP loopback socket and verify PortScanner detects it live
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        expect(fd >= 0, "Should create test loopback socket")
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        expect(bindResult == 0, "Should bind test loopback socket to 127.0.0.1:0")
        expect(Darwin.listen(fd, 1) == 0, "Should listen on test loopback socket")

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.getsockname(fd, saPtr, &len)
            }
        }
        expect(nameResult == 0, "getsockname should succeed")
        let assignedPort = Int(UInt16(bigEndian: boundAddr.sin_port))
        expect(assignedPort > 0, "Assigned ephemeral port should be > 0")

        let scannedPorts = PortScanner.scanListeningPortsSync()

        let selfPID = ProcessInfo.processInfo.processIdentifier
        expect(
            scannedPorts.contains(where: { $0.pid == selfPID && $0.port == assignedPort }),
            "Live PortScanner.scanListeningPortsSync() should detect self PID \(selfPID) listening on :\(assignedPort)"
        )
    }
    static func testDeveloperModeAndSimulations() {
        let suiteName = "com.toolbox.selftest.devmode.\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            failures.append("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let devMode = DeveloperModeManager(userDefaults: testDefaults, isSessionOnly: false)
        expect(!devMode.isUnlocked, "Developer mode must be locked by default")
        expect(!devMode.isPinPromptPresented, "PIN prompt must be hidden by default")
        expect(!devMode.stayUnlockedAcrossLaunches, "Session-only unlock should default to false")
        expect(devMode.unlockProgressHint == nil, "No hint should show before 2 taps")

        expect(!devMode.registerAboutHeaderTap(), "Tap 1 must not trigger PIN prompt")
        expect(devMode.unlockProgressHint == nil, "Tap 1 must not show hint yet")
        expect(!devMode.registerAboutHeaderTap(), "Tap 2 must not trigger PIN prompt")
        expect(devMode.unlockProgressHint == "3 more clicks to enter developer PIN", "Tap 2 hint mismatch: \(devMode.unlockProgressHint ?? "nil")")
        expect(!devMode.registerAboutHeaderTap(), "Tap 3 must not trigger PIN prompt")
        expect(!devMode.registerAboutHeaderTap(), "Tap 4 must not trigger PIN prompt")
        expect(devMode.unlockProgressHint == "1 more click to enter developer PIN", "Tap 4 hint mismatch: \(devMode.unlockProgressHint ?? "nil")")
        expect(devMode.registerAboutHeaderTap(), "Tap 5 must trigger PIN prompt")
        expect(devMode.isPinPromptPresented, "Tap 5 should present PIN prompt")
        expect(!devMode.isUnlocked, "Tap 5 must NOT bypass the PIN gate")
        expect(devMode.unlockProgressHint == nil, "Hint must clear once PIN prompt triggers")

        // Verify PIN validation, brute-force rate limiting, and cooldown recovery
        expect(!devMode.verifyPIN("0000") && devMode.verifyPIN("1708"), "PIN verification mismatch")
        let t0 = Date()
        expect(devMode.submitPIN("1111", now: t0) == .wrongPin(remainingAttempts: 4), "Attempt 1 wrong PIN mismatch")
        expect(devMode.submitPIN("2222", now: t0) == .wrongPin(remainingAttempts: 3), "Attempt 2 wrong PIN mismatch")
        expect(devMode.submitPIN("3333", now: t0) == .wrongPin(remainingAttempts: 2), "Attempt 3 wrong PIN mismatch")
        expect(devMode.submitPIN("4444", now: t0) == .wrongPin(remainingAttempts: 1), "Attempt 4 wrong PIN mismatch")
        expect(devMode.submitPIN("5555", now: t0) == .lockedOut(remainingSeconds: 15), "Attempt 5 should trigger 15s lockout")
        expect(devMode.submitPIN("1708", now: t0.addingTimeInterval(2)) == .lockedOut(remainingSeconds: 13), "Even correct PIN must be blocked during lockout")
        expect(!devMode.isUnlocked, "Must stay locked during cooldown")

        expect(devMode.submitPIN("1708", now: t0.addingTimeInterval(16)) == .unlocked, "Correct PIN after cooldown should unlock")
        expect(devMode.isUnlocked && !devMode.isPinPromptPresented, "Unlock should dismiss PIN prompt")

        // Window Snapper fit-dip preview: an in-memory simulation that only acts while unlocked
        let lockedDev = DeveloperModeManager(userDefaults: testDefaults, isSessionOnly: false)
        lockedDev.previewSnapFitDip = true
        expect(!lockedDev.isPreviewingSnapFitDip, "Fit-dip preview must not act while Developer Tools is locked")
        devMode.previewSnapFitDip = true
        expect(devMode.isPreviewingSnapFitDip, "Fit-dip preview acts while unlocked")
        expect(devMode.hasActiveSimulation, "Fit-dip preview counts as an active simulation")
        devMode.resetAllSimulations()
        expect(!devMode.previewSnapFitDip, "Reset Simulations turns the fit-dip preview off")

        // Session-only by default (does not persist unless opt-in is enabled)
        let sessionReload = DeveloperModeManager(userDefaults: testDefaults, isSessionOnly: false)
        expect(!sessionReload.isUnlocked, "Developer mode must re-lock across launches by default")

        // Opt-in persistent unlock
        devMode.stayUnlockedAcrossLaunches = true
        let persistedReload = DeveloperModeManager(userDefaults: testDefaults, isSessionOnly: false)
        expect(persistedReload.isUnlocked, "Developer mode should persist when stayUnlockedAcrossLaunches is enabled")
        persistedReload.lock()
        let postLockReload = DeveloperModeManager(userDefaults: testDefaults, isSessionOnly: false)
        expect(!postLockReload.isUnlocked, "Explicit lock() must require PIN on next launch")

        // Developer sections, presets, and release notes templates
        expect(DeveloperSection.allCases.count == 8 && DeveloperSection.allCases.contains(.screenOCR) && DeveloperSection.allCases.contains(.callControls) && DeveloperSection.allCases.contains(.permissions), "Expected 8 DeveloperSection cases including .screenOCR, .callControls and .permissions")
        expect(
            UpdateSimulationPreset.allCases.allSatisfy { !$0.summary.isEmpty },
            "All UpdateSimulationPreset cases should have non-empty summaries"
        )
        devMode.selectedReleaseNotesPreset = .longScrollable
        expect(
            devMode.effectiveReleaseNotes(for: "2.0.0").contains("Bug Fixes & Hardening"),
            "Long release notes preset should populate extended changelog"
        )
        devMode.selectedErrorPreset = .eddsaSignatureInvalid
        expect(
            devMode.simulatedUpdateError.contains("SUPublicEDKey"),
            "Selecting UpdateErrorPreset should update simulatedUpdateError"
        )
        devMode.selectedErrorPreset = .networkTimeout
        devMode.selectedReleaseNotesPreset = .standard

        // Navigation pruning when locking
        let nav = NavigationState()
        nav.navigate(to: .settings)
        nav.navigate(to: .developer(.eventsAndTaps))
        nav.navigate(to: .developer(.hotKeysAndConfig))
        expect(nav.selection == .developer(.hotKeysAndConfig), "NavigationState should allow .developer subsections")
        nav.pruneDeveloperDestinations(fallback: .settings)
        expect(nav.selection == .settings, "pruneDeveloperDestinations should navigate away from .developer destinations")
        expect(
            !nav.history.contains {
                if case .developer = $0 { return true }
                return false
            },
            "pruneDeveloperDestinations should remove all .developer destinations from history"
        )

        // UpdateManager simulation presets
        let updateMgr = UpdateManager.shared
        updateMgr.applySimulationPreset(.updateAvailable, version: "2.4.0", sizeBytes: 4_200_000)
        expect(updateMgr.isSimulatingState, "isSimulatingState should be true during preset simulation")
        expect(updateMgr.activeSimulationPreset == .updateAvailable, "activeSimulationPreset mismatch")
        expect(updateMgr.pendingUpdateVersion == "2.4.0", "Simulated pendingUpdateVersion mismatch")
        expect(updateMgr.pendingReleaseNotes?.contains("Toolbox v2.4.0") == true, "Simulated release notes should reference simulated version")

        updateMgr.applySimulationPreset(.checking)
        expect(updateMgr.isChecking && updateMgr.checkProgress == 0.62, "Checking preset should hold at 62%")

        updateMgr.applySimulationPreset(.checkFailed, errorMessage: "Simulated timeout")
        expect(updateMgr.lastCheckFailed && updateMgr.lastCheckError == "Simulated timeout", "Check failed preset mismatch")

        // One-shot 5s background schedule test & cancel/restore
        updateMgr.setDeveloperScheduleInterval(5)
        expect(
            updateMgr.isUsingCustomScheduleInterval
                && Int(updateMgr.scheduledCheckIntervalSeconds) == 5
                && updateMgr.customScheduleNextFireDate != nil,
            "5s dev schedule test should set scheduledCheckIntervalSeconds and start a live countdown"
        )
        updateMgr.setDeveloperScheduleInterval(nil)
        expect(
            !updateMgr.isUsingCustomScheduleInterval
                && Int(updateMgr.scheduledCheckIntervalSeconds) == Int(UpdateManager.defaultCheckIntervalSeconds)
                && updateMgr.customScheduleNextFireDate == nil,
            "Clearing dev schedule interval should restore default and clear custom countdown"
        )
        let initialBgCount = updateMgr.backgroundChecksCount
        updateMgr.recordBackgroundCheckOutcome("Up to date (v1.1)")
        expect(
            updateMgr.backgroundChecksCount == initialBgCount + 1 && updateMgr.lastBackgroundCheckAt != nil && updateMgr.lastBackgroundCheckOutcome == "Up to date (v1.1)",
            "recordBackgroundCheckOutcome should increment counter and store timestamp/outcome"
        )

        // Update dialog centering over app window and screen fallback
        let screenVisible = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let appFrame = NSRect(x: 300, y: 120, width: 960, height: 680)
        let centeredOnApp = ToolboxUpdateWindowController.centeredOrigin(
            for: NSSize(width: 468, height: 344),
            relativeTo: appFrame,
            within: screenVisible
        )
        expect(
            centeredOnApp.x == 546 && centeredOnApp.y == 288,
            "Update dialog should center over Toolbox window, got \(centeredOnApp)"
        )
        let centeredOnScreen = ToolboxUpdateWindowController.centeredOrigin(
            for: NSSize(width: 468, height: 196),
            relativeTo: nil,
            within: screenVisible
        )
        expect(
            centeredOnScreen.x == 486 && centeredOnScreen.y == 340,
            "Update dialog should center vertically on screen when main window is closed, got \(centeredOnScreen)"
        )
        let clampedOrigin = ToolboxUpdateWindowController.centeredOrigin(
            for: NSSize(width: 468, height: 344),
            relativeTo: NSRect(x: 1300, y: 800, width: 400, height: 300),
            within: screenVisible
        )
        expect(
            clampedOrigin.x == screenVisible.maxX - 468 && clampedOrigin.y == screenVisible.maxY - 344,
            "Update dialog centering should clamp inside screen visibleFrame, got \(clampedOrigin)"
        )

        // PermissionsManager UI override
        let perms = PermissionsManager.shared
        let liveActual = perms.actualAccessibilityGranted
        perms.setSimulatedAccessibilityGranted(!liveActual)
        expect(perms.isAccessibilityGranted == !liveActual, "Simulated accessibility override must update UI state")
        expect(perms.actualAccessibilityGranted == liveActual, "Simulated accessibility override must not alter actualAccessibilityGranted")

        // Health checks & appcast XML parsing
        let checks = DeveloperHealthCheckRunner.shared.runAllChecks()
        expect(checks.count == 11, "Expected 11 preflight health checks, got \(checks.count)")
        expect(checks.contains(where: { $0.id == "security_hardening" }), "Expected security_hardening health check")
        expect(checks.contains(where: { $0.id == "login_app_policy" }), "Expected login_app_policy health check")
        expect(checks.contains(where: { $0.id == "simulation_guard" && $0.severity == .warning }), "Simulation guard check should warn while overrides are active")
        if let lifecycleCheck = checks.first(where: { $0.id == "module_lifecycle" }) {
            expect(
                lifecycleCheck.detail?.contains("Keyboard Lock") != true,
                "Module Lifecycle Consistency must not flag idle on-demand Keyboard Lock (got: \(lifecycleCheck.detail ?? "nil"))"
            )
        } else {
            failures.append("Expected module_lifecycle health check")
        }
        expect(
            DeveloperHealthCheckRunner.moduleLifecycleMismatch(
                for: ModuleRegistry.shared.cleanLock,
                config: ToolboxConfig(),
                actualAX: true
            ) == nil,
            "Idle on-demand CleanLockModule must pass lifecycle consistency check"
        )
        let scenarios = ToastTestScenario.allCases
        expect(scenarios.count == 4, "Expected 4 HUD toast visual test scenarios (got \(scenarios.count))")
        if scenarios.count == 4 {
            expect(
                scenarios[0].title.count < scenarios[1].title.count
                    && scenarios[1].title.count < scenarios[2].title.count
                    && scenarios[2].title.count < scenarios[3].title.count,
                "ToastTestScenario titles must increase strictly in length (short < standard < long < overflow)"
            )
        }

        let sampleSpctl = "/Applications/Toolbox.app: accepted\nsource=Notarized Developer ID\norigin=Developer ID Application: Example (TEAMID)"
        expect(
            DeveloperHealthCheckRunner.parseGatekeeperSource(from: sampleSpctl) == "Notarized Developer ID",
            "Gatekeeper source parser mismatch"
        )

        let sampleAppcast = """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <item>
              <sparkle:shortVersionString>1.3.0</sparkle:shortVersionString>
              <enclosure url="https://example.com/Toolbox.zip" sparkle:version="1.3.0" />
            </item>
          </channel>
        </rss>
        """.data(using: .utf8)!
        let parsedVersions = DeveloperHealthCheckRunner.parseAppcastVersions(from: sampleAppcast)
        expect(parsedVersions == ["1.3.0"], "Appcast XML version parser mismatch: \(parsedVersions)")

        // Runtime diagnostics snapshot & signing report
        let diag = RuntimeDiagnosticsSnapshot.capture()
        let report = diag.formattedReport(healthChecks: checks)
        let signingReport = diag.formattedSigningReport()
        expect(!diag.signing.signingIdentifier.isEmpty, "CodeSigningInspection should populate signingIdentifier")
        expect(!diag.architectureSummary.isEmpty && diag.pid > 0, "RuntimeDiagnosticsSnapshot should populate architecture and PID")
        expect(!diag.version.isEmpty && report.contains("Toolbox Diagnostics Report") && report.contains("Health Checks:") && report.contains("CDHash:"), "Diagnostics report should include header, CDHash, version, and health checks")
        expect(signingReport.contains("Toolbox Signing & Packaging Details") && signingReport.contains("Hardened Runtime:"), "Signing report should include hardened runtime and details")

        // Event log ring buffer, filtering, and export
        let eventLog = DeveloperEventLog.shared
        eventLog.clear()
        for idx in 0..<(DeveloperEventLog.maxEntries + 12) {
            eventLog.record(.dock, "Event \(idx)", detail: idx % 2 == 0 ? "tag-even" : nil)
        }
        expect(eventLog.entries.count == DeveloperEventLog.maxEntries, "DeveloperEventLog should cap at \(DeveloperEventLog.maxEntries) entries")
        expect(eventLog.entries.first?.message == "Event \(DeveloperEventLog.maxEntries + 11)", "DeveloperEventLog should store newest entries first")
        let filteredEvents = eventLog.filteredEntries(category: .dock, query: "tag-even")
        expect(!filteredEvents.isEmpty && filteredEvents.allSatisfy { $0.detail == "tag-even" }, "Event log filter mismatch")
        expect(eventLog.formattedExport(category: .dock, query: "tag-even").contains("Toolbox Event Log"), "Event log export mismatch")
        eventLog.clear()

        // Config checkpoint, diff, and section reset
        let checkpointStore = ConfigCheckpointStore.shared
        var baseCfg = ToolboxConfig()
        baseCfg.clipboard.maxItems = 50
        var modifiedCfg = baseCfg
        modifiedCfg.clipboard.maxItems = 99
        let diffs = ConfigCheckpointStore.diff(from: baseCfg, to: modifiedCfg)
        expect(
            diffs == [ConfigDiffItem(keyPath: "clipboard.maxItems", baselineValue: "50", currentValue: "99")],
            "Config diff mismatch: \(diffs)"
        )
        checkpointStore.saveCheckpoint(from: baseCfg)
        expect(!checkpointStore.diffsAgainstCheckpoint(current: modifiedCfg).isEmpty, "Checkpoint diff should detect changes")
        checkpointStore.clearCheckpoint()

        // HotKeyManager snapshot & simulated trigger
        let hkMgr = HotKeyManager.shared
        var didFireSimulatedHotKey = false
        _ = hkMgr.register(name: "dev.self_test.trigger", shortcut: ShortcutSpec.none) {}
        expect(!hkMgr.registeredHotKeys.contains(where: { $0.name == "dev.self_test.trigger" }), "Empty shortcut should not register")
        let regOK = hkMgr.register(name: "dev.self_test.trigger", shortcut: ShortcutSpec(key: "F19", modifiers: [.control, .option])) {
            didFireSimulatedHotKey = true
        }
        expect(regOK && hkMgr.registeredHotKeys.contains(where: { $0.name == "dev.self_test.trigger" }), "Registered hotkey should appear in snapshot")
        expect(hkMgr.simulateTrigger(name: "dev.self_test.trigger") && didFireSimulatedHotKey, "simulateTrigger should invoke registered handler")
        hkMgr.unregister(name: "dev.self_test.trigger")
        eventLog.clear()

        // Locking cleans up all simulations
        devMode.lock()
        expect(!devMode.isUnlocked, "lock() must disable Developer Tools")
        expect(!updateMgr.isSimulatingState && updateMgr.pendingUpdateVersion == nil, "lock() must clear UpdateManager simulation")
        expect(perms.simulatedAccessibilityGranted == nil, "lock() must clear PermissionsManager simulation")
    }
    static func testCleanLockEventFilteringAndLifecycle() {
        // Config defaults & duration clamping
        let defaultCleanLock = CleanLockConfig()
        expect(!ModuleRegistry.shared.cleanLock.supportsEnableToggle, "CleanLock should not expose an enable/disable toggle")
        expect(!ModuleRegistry.shared.cleanLock.supportsMenuBar, "CleanLock should not appear in the Status Bar menu")
        expect(defaultCleanLock.durationSeconds == 60, "CleanLock default duration should be 60s")
        expect(defaultCleanLock.lockMouseAndTrackpad, "CleanLock should lock mouse & trackpad by default")
        expect(CleanLockConfig.clampedDuration(2) == 10, "Duration below 10s must clamp to 10s")
        expect(CleanLockConfig.clampedDuration(999) == 300, "Duration above 300s must clamp to 300s")
        expect(CleanLockConfig.clampedDuration(45) == 45, "In-range duration should be preserved")

        // Pure event filtering & kill-switch hold tests using synthesized CGEvents
        let tap = InputLockTap()
        let t0: TimeInterval = 1000.0
        tap.configureSession(lockMouseAndTrackpad: true, now: t0)

        // Sticky modifier grace (< 150ms) lets flagsChanged through without incrementing blockedCount
        if let flagsRelease = CGEvent(source: nil) {
            flagsRelease.type = .flagsChanged
            let decision = tap.evaluateEvent(flagsRelease, now: t0 + 0.05)
            expect(decision == .passThrough, "flagsChanged within sticky grace period should passThrough")
            expect(tap.currentBlockedCount == 0, "Grace period flagsChanged should not increment blockedCount")
        } else {
            failures.append("Failed to synthesize CGEvent for sticky modifier test")
        }

        // Keyboard keyDown ('A' = keyCode 0) after grace period should swallow & increment blockedCount
        if let keyA = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
            let decision = tap.evaluateEvent(keyA, now: t0 + 0.5)
            expect(decision == .swallow, "keyDown('A') should be swallowed during Clean Lock")
            expect(tap.currentBlockedCount == 1, "Swallowed keyDown should increment blockedCount to 1")
        } else {
            failures.append("Failed to synthesize CGEvent for keyDown('A')")
        }

        // mouseMoved must always passThrough
        if let moveEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: CGPoint(x: 100, y: 100),
            mouseButton: .left
        ) {
            expect(tap.evaluateEvent(moveEvent, now: t0 + 0.6) == .passThrough, "mouseMoved must passThrough")
        }

        // Mouse click & scroll when lockMouseAndTrackpad == true -> swallow
        if let clickEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: CGPoint(x: 100, y: 100),
            mouseButton: .left
        ) {
            expect(tap.evaluateEvent(clickEvent, now: t0 + 0.7) == .swallow, "leftMouseDown should swallow when lockMouseAndTrackpad is true")
        }
        if let scrollEvent = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 1,
            wheel1: 3,
            wheel2: 0,
            wheel3: 0
        ) {
            expect(tap.evaluateEvent(scrollEvent, now: t0 + 0.8) == .swallow, "scrollWheel should swallow when lockMouseAndTrackpad is true")
        }

        // Mouse click & scroll when lockMouseAndTrackpad == false -> passThrough
        tap.configureSession(lockMouseAndTrackpad: false, now: t0)
        if let clickEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: CGPoint(x: 100, y: 100),
            mouseButton: .left
        ) {
            expect(tap.evaluateEvent(clickEvent, now: t0 + 0.7) == .passThrough, "leftMouseDown should passThrough when lockMouseAndTrackpad is false")
        }
        if let scrollEvent = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 1,
            wheel1: 3,
            wheel2: 0,
            wheel3: 0
        ) {
            expect(tap.evaluateEvent(scrollEvent, now: t0 + 0.8) == .passThrough, "scrollWheel should passThrough when lockMouseAndTrackpad is false")
        }

        // Quick tap of Ctrl+Opt+Cmd+Esc released before 3s -> resets hold progress & stays locked
        tap.configureSession(lockMouseAndTrackpad: true, now: t0)
        let killFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
        if let escDown1 = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(InputLockTap.escapeKeyCode), keyDown: true),
           let escUp1 = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(InputLockTap.escapeKeyCode), keyDown: false),
           let escDown2 = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(InputLockTap.escapeKeyCode), keyDown: true) {
            escDown1.flags = killFlags
            escUp1.flags = killFlags
            escDown2.flags = killFlags

            expect(tap.evaluateEvent(escDown1, now: t0 + 1.0) == .swallow, "Initial kill switch keyDown should swallow")
            expect(tap.currentKillSwitchProgress(now: t0 + 2.5) > 0.4, "Kill switch progress should advance while held")
            expect(tap.evaluateEvent(escUp1, now: t0 + 2.6) == .swallow, "Early Esc keyUp should swallow and reset")
            expect(tap.currentKillSwitchProgress(now: t0 + 2.7) == 0.0, "Early Esc release must reset kill switch progress")

            // Continuous hold >= 3s -> triggers .unlock while swallowing Esc
            expect(tap.evaluateEvent(escDown2, now: t0 + 3.0) == .swallow, "Restarted kill switch hold should swallow at 0s")
            expect(tap.evaluateEvent(escDown2, now: t0 + 5.9) == .swallow, "Kill switch hold at 2.9s should still swallow")
            expect(tap.evaluateEvent(escDown2, now: t0 + 6.0) == .unlock, "Kill switch hold >= 3.0s must trigger .unlock")

            // Post-unlock Esc release grace: swallow held Esc repeats/keyUp (avoiding macOS beep) while passing other keys through
            expect(tap.evaluateEvent(escDown2, now: t0 + 6.1) == .swallow, "Held Esc repeat right after unlock should be swallowed")
            if let keyA = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
                expect(tap.evaluateEvent(keyA, now: t0 + 6.2) == .passThrough, "Other keys must passThrough immediately after unlock")
            }
            expect(tap.evaluateEvent(escUp1, now: t0 + 6.3) == .swallow, "Final Esc keyUp after unlock should be swallowed")
        } else {
            failures.append("Failed to synthesize Esc CGEvents for kill switch test")
        }

        // Countdown timer expiration & stop() teardown
        let module = ModuleRegistry.shared.cleanLock
        module.beginCountdownSession(durationSeconds: 10, lockMouseAndTrackpad: true, showHUD: false)
        expect(module.isLocked && module.remainingSeconds == 10, "Countdown session should enter locked state with 10s remaining")
        module.tickCountdown(now: Date().addingTimeInterval(11))
        expect(!module.isLocked && module.remainingSeconds == 0, "Timer reaching 0 must clear locked state")

        module.beginCountdownSession(durationSeconds: 15, lockMouseAndTrackpad: true, showHUD: false)
        expect(module.isLocked, "Countdown session should be locked before stop()")
        module.stop()
        expect(!module.isLocked, "stop() must cancel countdown and clear locked state")

        let prevAppEnabled = ConfigManager.shared.config.general.appEnabled
        ConfigManager.shared.config.general.appEnabled = false
        expect(!module.lock(), "CleanLockModule.lock() must refuse when general.appEnabled is false")
        ConfigManager.shared.config.general.appEnabled = prevAppEnabled
    }
}
