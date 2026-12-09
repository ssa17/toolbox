import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testKeepAwakePmsetParsing() {
        let current = """
        System-wide power settings:
        Currently in use:
         disksleep            10
         displaysleep         60
         sleep                0
        """
        let custom = """
        Battery Power:
         displaysleep         10
        AC Power:
         displaysleep         60
        """
        let info = KeepAwakeModule.parsePmset(currentOutput: current, customOutput: custom)
        expect(info.activeDisplaySleepMinutes == 60, "Active displaysleep should be 60")
        expect(info.batteryDisplaySleepMinutes == 10, "Battery displaysleep should be 10")
        expect(info.acDisplaySleepMinutes == 60, "AC displaysleep should be 60")
    }
    static func testKeepAwakeLifecycle() {
        let keepAwake = KeepAwakeModule()
        keepAwake.activate(minutes: 15)
        expect(keepAwake.isAwakeActive, "KeepAwake should become active")
        expect(keepAwake.expiresAt != nil, "KeepAwake with 15m should set expiresAt")
        expect(keepAwake.remainingSeconds != nil, "KeepAwake with 15m should set remainingSeconds")
        expect(
            keepAwake.statusText(in: ToolboxConfig(), accessibilityGranted: true).hasPrefix("Awake (15m)"),
            "KeepAwake statusText should report Awake (15m)"
        )
        keepAwake.deactivate()
        expect(!keepAwake.isAwakeActive, "KeepAwake should deactivate cleanly")
        expect(keepAwake.remainingSeconds == nil, "KeepAwake deactivate should clear remainingSeconds")

        // Activity-aware countdown math: normal activity advances, fresh-start floor holds,
        // and synthetic mouse jiggles do not extend the timed session deadline.
        let t0 = Date(timeIntervalSince1970: 1_000)
        let normalNow = t0.addingTimeInterval(30)
        let advanced = KeepAwakeModule.updatedLastKnownActivity(
            currentLastKnownActivity: t0,
            now: normalNow,
            idleSeconds: 2,
            lastSyntheticJiggleAt: .distantPast
        )
        expect(advanced == normalNow.addingTimeInterval(-2), "Real user activity should advance lastKnownActivity")

        let staleMeasured = KeepAwakeModule.updatedLastKnownActivity(
            currentLastKnownActivity: t0,
            now: t0.addingTimeInterval(1),
            idleSeconds: 600,
            lastSyntheticJiggleAt: .distantPast
        )
        expect(staleMeasured == t0, "Fresh-start floor must ignore older pre-activation idle measurements")

        let jiggleTime = t0.addingTimeInterval(300)
        let afterJiggle = KeepAwakeModule.updatedLastKnownActivity(
            currentLastKnownActivity: t0,
            now: jiggleTime.addingTimeInterval(1),
            idleSeconds: 1,
            lastSyntheticJiggleAt: jiggleTime
        )
        expect(afterJiggle == t0, "Synthetic mouse jiggle must not advance lastKnownActivity")

        let realInputAfterJiggle = KeepAwakeModule.updatedLastKnownActivity(
            currentLastKnownActivity: t0,
            now: jiggleTime.addingTimeInterval(5),
            idleSeconds: 0.5,
            lastSyntheticJiggleAt: jiggleTime
        )
        expect(
            realInputAfterJiggle == jiggleTime.addingTimeInterval(4.5),
            "Real user input after the synthetic jiggle grace window should advance lastKnownActivity"
        )

        // Toggle spam protection
        let savedAppEnabled = ConfigManager.shared.config.general.appEnabled
        ConfigManager.shared.config.general.appEnabled = true
        defer {
            keepAwake.deactivate()
            ConfigManager.shared.config.general.appEnabled = savedAppEnabled
        }

        expect(keepAwake.toggleWithCooldown(showToast: false, nowUptime: 100.0), "First toggle should succeed")
        expect(keepAwake.isAwakeActive, "First toggle should activate KeepAwake")
        expect(keepAwake.isTempSessionActive, "Temp toggle should mark the session as a temp session")
        expect(!keepAwake.toggleWithCooldown(showToast: false, nowUptime: 100.1), "Rapid spam toggle inside cooldown should be ignored")
        expect(keepAwake.isAwakeActive, "Ignored spam toggle must leave session active")
        expect(keepAwake.toggleWithCooldown(showToast: false, nowUptime: 100.5), "Toggle after cooldown should succeed")
        expect(!keepAwake.isAwakeActive, "Toggle after cooldown should deactivate KeepAwake")
        expect(!keepAwake.isTempSessionActive, "Deactivation should clear the temp session flag")
    }
    static func testKeepAwakePersistentMode() {
        var cfg = ToolboxConfig()
        cfg.general.appEnabled = true
        cfg.keepAwake.persistentEnabled = true
        cfg.keepAwake.persistentDurationMinutes = 30
        cfg.keepAwake.defaultDurationMinutes = 15

        var disarmedCfg = cfg
        disarmedCfg.keepAwake.persistentEnabled = false

        // 1. Arming, expiry, unrelated reloads after expiry, and wake re-arm.
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            expect(module.isPersistentModeEnabled, "Persistent mode flag should track config")
            expect(module.isEnabled(in: cfg), "isEnabled should reflect the persistent arm")
            expectEqual(module.activeSessionKind, .persistent, "Persistent arm should activate a persistent session")
            expect(module.isAwakeActive, "Persistent arm should activate the session immediately")
            expect(!module.isTempSessionActive, "Persistent arm must NOT light up the Temp Timer control")
            expect(module.isPersistentSessionActive, "Persistent arm should run a persistent (non-temp) session")
            expect(module.statusText(in: cfg, accessibilityGranted: true).hasPrefix("Awake (30m)"), "Persistent arm should use the persistent duration (30m)")
            expectEqual(module.activePresetMinutes, 30, "Persistent arm should activate the persistent duration (30m)")

            // Expiry ends the session but leaves the persistent arm intact.
            module.deactivate()
            expectEqual(module.activeSessionKind, nil, "Expiry should end the session")
            expect(!module.isAwakeActive, "Expiry should end the session")
            expect(module.isPersistentModeEnabled, "Persistent flag should survive session expiry")
            expect(
                module.statusText(in: cfg, accessibilityGranted: true).hasPrefix("Armed (30m)"),
                "Status should report the armed persistent mode after expiry"
            )

            // Unrelated or unchanged config reloads after expiry must not re-arm.
            var changedCfg = cfg
            changedCfg.keepAwake.jiggleLeadSeconds = 25
            module.reload(with: changedCfg)
            expectEqual(module.activeSessionKind, nil, "Unrelated reload after expiry must not re-arm the persistent session")
            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, nil, "Unchanged reload after expiry must not re-arm the persistent session")

            // System wake re-arms the persistent session.
            module.handleSystemWake()
            expectEqual(module.activeSessionKind, .persistent, "Wake should re-arm the persistent session")
            expect(!module.isTempSessionActive, "Wake re-arm must stay a persistent (non-temp) session")
            expectEqual(module.activePresetMinutes, 30, "Wake should re-arm with the persistent duration (30m)")
        }

        // 2. Disarming persistent, setEnabled, and wake while disarmed.
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, .persistent, "Persistent session should start when armed")

            module.reload(with: disarmedCfg)
            expectEqual(module.activeSessionKind, nil, "Disarming persistent mode should end the persistent session")
            expect(!module.isPersistentModeEnabled, "Persistent flag should clear when disarmed")
            expect(!module.isEnabled(in: disarmedCfg), "isEnabled should clear when disarmed")

            var toggleCfg = disarmedCfg
            module.setEnabled(true, in: &toggleCfg)
            expect(toggleCfg.keepAwake.persistentEnabled, "setEnabled(true) should arm the persistent mode")
            module.setEnabled(false, in: &toggleCfg)
            expect(!toggleCfg.keepAwake.persistentEnabled, "setEnabled(false) should disarm the persistent mode")

            module.handleSystemWake()
            expectEqual(module.activeSessionKind, nil, "Wake must not re-arm without the persistent arm")
        }

        // 3. Pause (stop) and resume (reload).
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, .persistent, "Persistent session should start before pause")

            module.stop()
            expectEqual(module.activeSessionKind, nil, "Pausing (stop) should end the session")

            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, .persistent, "Resume from pause should re-arm the persistent session")
            expect(!module.isTempSessionActive, "Resumed persistent session must not light Temp Timer")
            expectEqual(module.activePresetMinutes, 30, "Resumed persistent session should use persistent duration (30m)")
        }

        let savedAppEnabled = ConfigManager.shared.config.general.appEnabled
        ConfigManager.shared.config.general.appEnabled = true
        defer { ConfigManager.shared.config.general.appEnabled = savedAppEnabled }

        // 4. Temp Timer override while persistent is running + stop-while-armed guard.
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, .persistent, "Persistent session should be active before Temp toggle")
            expectEqual(module.activePresetMinutes, 30, "Persistent session should use 30m before Temp toggle")

            let firstToggleOK = module.toggleWithCooldown(showToast: false, nowUptime: 10_000.0)
            expect(firstToggleOK, "Temp Timer press while persistent is running should succeed")
            expectEqual(module.activeSessionKind, .temp, "Temp Timer press while persistent is running should start a temp session immediately")
            expect(module.isTempSessionActive, "Temp toggle should light up Temp Timer")
            expect(!module.isPersistentSessionActive, "Temp session must not report as a persistent session")
            expectEqual(module.activePresetMinutes, 15, "Temp toggle should use the temp duration (15m)")
            expect(module.statusText(in: disarmedCfg, accessibilityGranted: true).hasPrefix("Awake (15m)"), "Temp session should report the temp duration (15m)")

            let secondToggleOK = module.toggleWithCooldown(showToast: false, nowUptime: 10_010.0)
            expect(secondToggleOK, "Second Temp Timer press should stop the temp session")
            expectEqual(module.activeSessionKind, nil, "Second Temp Timer press should stop the session")

            var unrelatedCfg = cfg
            unrelatedCfg.keepAwake.jiggleLeadSeconds = 30
            module.reload(with: unrelatedCfg)
            expectEqual(module.activeSessionKind, nil, "Reload after the user stopped the session must not re-arm it")

            var rearmCfg = unrelatedCfg
            rearmCfg.keepAwake.persistentEnabled = false
            module.reload(with: rearmCfg)
            rearmCfg.keepAwake.persistentEnabled = true
            module.reload(with: rearmCfg)
            expectEqual(module.activeSessionKind, .persistent, "Re-arming persistent mode should restart a persistent session")
            expect(!module.isTempSessionActive, "Re-armed session must not report as a temp session")
            expectEqual(module.activePresetMinutes, 30, "Re-armed session should use persistent duration (30m)")
        }

        // 5. Temp session immunity to persistent arm/disarm and unrelated reloads + default .temp on activate(minutes:).
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: disarmedCfg)
            module.activate(minutes: 15)
            expectEqual(module.activeSessionKind, .temp, "activate(minutes:) should default to a temp session")
            expect(module.isTempSessionActive, "Default activate(minutes:) should mark session as temp")

            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, .temp, "Arming persistent mode must not relabel a running temp session")
            expect(!module.isPersistentSessionActive, "Running temp session must stay non-persistent when persistent arms")

            var unrelatedCfg = cfg
            unrelatedCfg.keepAwake.jiggleLeadSeconds = 40
            module.reload(with: unrelatedCfg)
            expectEqual(module.activeSessionKind, .temp, "Unrelated reload must not disturb a running temp session")

            module.reload(with: disarmedCfg)
            expectEqual(module.activeSessionKind, .temp, "Disarming persistent mode must leave an active temp session running")
            expectEqual(module.activePresetMinutes, 15, "Disarming persistent mode must preserve temp session duration")
        }

        // 6. Wake refresh on active persistent session, 2s debounce, temp immunity, and paused no-op.
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            expectEqual(module.activeSessionKind, .persistent, "Persistent session should start when armed")
            let initialExpiresAt = module.expiresAt
            expect(initialExpiresAt != nil, "Persistent session should set expiresAt")

            module.handleSystemWake(now: Date().addingTimeInterval(0.5))
            expectEqual(module.expiresAt, initialExpiresAt, "Back-to-back wake inside 2s debounce window must not re-activate")

            module.handleSystemWake(now: Date().addingTimeInterval(3.0))
            expectEqual(module.activeSessionKind, .persistent, "Wake refresh must preserve persistent session kind")
            if let initialExpiresAt, let refreshedExpiresAt = module.expiresAt {
                expect(refreshedExpiresAt > initialExpiresAt, "Wake after 2s debounce should refresh persistent session deadline")
            } else {
                expect(false, "Refreshed persistent session must keep expiresAt")
            }

            module.activate(minutes: 15, kind: .temp)
            module.handleSystemWake(now: Date().addingTimeInterval(3.0))
            expectEqual(module.activeSessionKind, .temp, "Wake must leave an active temp session untouched")
            expectEqual(module.activePresetMinutes, 15, "Wake must preserve active temp session duration")

            module.stop()
            module.handleSystemWake(now: Date().addingTimeInterval(3.0))
            expectEqual(module.activeSessionKind, nil, "Wake must be a no-op while paused")
        }

        // 7. Return-activity re-arm guard math.
        do {
            let expiry = Date(timeIntervalSince1970: 5_000)
            let jiggleAt = expiry.addingTimeInterval(-20)

            expect(
                !KeepAwakeModule.shouldRearmOnUserActivity(
                    watchSince: expiry,
                    now: expiry.addingTimeInterval(5),
                    idleSeconds: 600,
                    lastSyntheticJiggleAt: jiggleAt
                ),
                "Pre-expiry idle activity must not re-arm persistent session"
            )
            expect(
                !KeepAwakeModule.shouldRearmOnUserActivity(
                    watchSince: expiry,
                    now: expiry.addingTimeInterval(2),
                    idleSeconds: 1.0,
                    lastSyntheticJiggleAt: expiry.addingTimeInterval(0.5)
                ),
                "Synthetic jiggle inside grace window must not re-arm persistent session"
            )
            expect(
                KeepAwakeModule.shouldRearmOnUserActivity(
                    watchSince: expiry,
                    now: expiry.addingTimeInterval(5),
                    idleSeconds: 1.0,
                    lastSyntheticJiggleAt: jiggleAt
                ),
                "Real user input after expiry must re-arm persistent session"
            )
        }

        // 8. Live persistentDurationMinutes change updates active persistent session.
        do {
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            expectEqual(module.activePresetMinutes, 30, "Initial persistent session should use 30m")

            var updatedCfg = cfg
            updatedCfg.keepAwake.persistentDurationMinutes = 60
            module.reload(with: updatedCfg)
            expectEqual(module.activeSessionKind, .persistent, "Duration change should keep persistent session active")
            expectEqual(module.activePresetMinutes, 60, "Duration change should immediately update active persistent duration to 60m")
        }
    }
}
