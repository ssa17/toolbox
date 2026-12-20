import Foundation

extension SelfTestRunner {
    /// Keep Awake settings page: the main button's state for both session kinds, method
    /// order and captions, duration chips, the "After every wake" note, the live line, the
    /// disabled rows per method, and the Fine-tuning summary.
    static func testKeepAwakeSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.keepAwake.id,
            "keep_awake",
            "Keep Awake settings layout suite must target the Keep Awake module"
        )

        testKeepAwakeActionStates()
        testKeepAwakeMethodCopy()
        testKeepAwakeDurationsAndNotes()
        testKeepAwakeLiveStats()
        testKeepAwakeFineTuning()
        testKeepAwakePageCopy()
    }

    private static func testKeepAwakeActionStates() {
        typealias S = KeepAwakeSettingsSummary

        // Idle: "Keep Awake" in the neutral blue tone, clickable.
        let idle = KeepAwakeActionState.resolve(
            appEnabled: true, sessionKind: nil, activeMinutes: nil, timerMinutes: 60, persistentMinutes: 30
        )
        expectEqual(idle, .idle(minutes: 60), "No session resolves to idle with the timer length")
        expectEqual(S.statusTitle(idle), "Sleeping normally", "Idle title")
        expectEqual(S.buttonTitle(idle), "Keep Awake", "Idle button title")
        expectEqual(S.buttonTone(idle), .accent, "Idle button uses the neutral blue tone")
        expect(idle.isActionAllowed && !idle.isAwake, "Idle button is clickable, no live line")
        expectEqual(S.buttonHelp(idle), "Start a 1 h timer", "Idle tooltip names the length")

        // Paused: button stays visible but greyed out.
        let paused = KeepAwakeActionState.resolve(
            appEnabled: false, sessionKind: nil, activeMinutes: nil, timerMinutes: 60, persistentMinutes: 30
        )
        expectEqual(paused, .paused, "Paused with no timer")
        expect(!paused.isActionAllowed, "Paused button is greyed out")
        expectEqual(S.buttonTitle(paused), "Keep Awake", "Paused button keeps its title")
        expectEqual(S.buttonHelp(paused), "Resume Toolbox first to start the timer", "Paused tooltip explains why")

        // Timer running: "Allow Sleep", grey, live line; still clickable while paused.
        let timer = KeepAwakeActionState.resolve(
            appEnabled: true, sessionKind: .temp, activeMinutes: 60, timerMinutes: 60, persistentMinutes: 30
        )
        expectEqual(timer, .timer(minutes: 60, pendingMinutes: 60), "Temp session resolves to timer")
        expectEqual(S.statusTitle(timer), "Awake · ends after 1 h idle", "Timer title")
        expectEqual(S.buttonTitle(timer), "Allow Sleep", "Timer button title")
        expectEqual(S.buttonTone(timer), .neutral, "Timer button turns grey")
        expect(timer.isAwake, "Timer shows the live line")
        let pausedTimer = KeepAwakeActionState.resolve(
            appEnabled: false, sessionKind: .temp, activeMinutes: 15, timerMinutes: 60, persistentMinutes: 30
        )
        expect(pausedTimer.isActionAllowed && pausedTimer.isTimerRunning, "A running timer can stop while paused")
        expectEqual(S.statusDetail(pausedTimer), "New length applies next time.", "Changed length waits for the next start")
        let neverTimer = KeepAwakeActionState.timer(minutes: 0, pendingMinutes: 0)
        expectEqual(S.statusTitle(neverTimer), "Awake until you stop it", "Timer without an end")

        // After-wake session: the button still says "Keep Awake" (it starts the timer).
        let afterWake = KeepAwakeActionState.resolve(
            appEnabled: true, sessionKind: .persistent, activeMinutes: 30, timerMinutes: 60, persistentMinutes: 30
        )
        expectEqual(afterWake, .afterWake(minutes: 30), "Persistent session resolves to after-wake")
        expectEqual(S.statusTitle(afterWake), "Awake after wake", "After-wake title")
        expectEqual(S.statusDetail(afterWake), "Ends after 30 min idle. Keep Awake starts the timer.", "After-wake detail")
        expectEqual(S.buttonTitle(afterWake), "Keep Awake", "After-wake session does not light up Allow Sleep")
        expect(!afterWake.isTimerRunning && afterWake.isAwake, "After-wake is awake but not the timer")
        expectEqual(
            S.statusDetail(.afterWake(minutes: 0)),
            "No end time. Keep Awake starts the timer.",
            "After-wake without an end"
        )

        // A fresh module: an armed persistent session must not read as the timer, and the
        // page's toggle() then starts the timer over it.
        do {
            var cfg = ToolboxConfig()
            cfg.general.appEnabled = true
            cfg.keepAwake.strategy = .smartMouseJiggle
            cfg.keepAwake.persistentEnabled = true
            cfg.keepAwake.persistentDurationMinutes = 45
            cfg.keepAwake.defaultDurationMinutes = 15
            let module = KeepAwakeModule()
            defer { module.stop() }
            module.start()
            module.reload(with: cfg)
            func live() -> KeepAwakeActionState {
                KeepAwakeActionState.resolve(
                    appEnabled: true,
                    sessionKind: module.activeSessionKind,
                    activeMinutes: module.activePresetMinutes,
                    timerMinutes: 15,
                    persistentMinutes: 45
                )
            }
            expectEqual(live(), .afterWake(minutes: 45), "Armed persistent session shows as after-wake on the page")
            expect(module.toggleWithCooldown(showToast: false, nowUptime: 1_000), "Keep Awake starts the timer over an after-wake session")
            expectEqual(live(), .timer(minutes: 15, pendingMinutes: 15), "The page then shows the timer")
        }
    }

    private static func testKeepAwakeMethodCopy() {
        typealias S = KeepAwakeSettingsSummary
        expectEqual(S.methodOrder, [.both, .smartMouseJiggle, .powerAssertion], "Automatic comes first")
        expectEqual(Set(S.methodOrder), Set(KeepAwakeStrategy.allCases), "Every strategy has a segment")
        expectEqual(
            S.methodOrder.map(S.methodLabel),
            ["Automatic", "Mouse nudge", "Power assertion"],
            "Method labels are sentence case"
        )
        expectEqual(S.methodCaption(.both), "Holds the Mac awake and nudges the cursor if needed.", "Automatic caption")
        expectEqual(S.methodCaption(.smartMouseJiggle), "Moves the cursor 1 px just before the screen sleeps.", "Mouse nudge caption")
        expectEqual(S.methodCaption(.powerAssertion), "Holds the Mac awake without moving the cursor.", "Power assertion caption")
        for strategy in KeepAwakeStrategy.allCases {
            expect(!S.methodSymbol(strategy).isEmpty, "Method \(strategy.rawValue) needs a symbol")
        }

        // Rows that have no effect stay visible but disabled.
        expect(S.nudgesApply(.both) && S.nudgesApply(.smartMouseJiggle), "Nudge rows apply to nudging methods")
        expect(!S.nudgesApply(.powerAssertion), "Nudge rows are disabled for Power assertion")
        expect(S.screenSwitchApplies(.both) && S.screenSwitchApplies(.powerAssertion), "Screen switch applies to assertion methods")
        expect(!S.screenSwitchApplies(.smartMouseJiggle), "Screen switch is disabled for Mouse nudge")
        expectEqual(S.screenOnSubtitle(.smartMouseJiggle), "Mouse nudge keeps the screen on by itself.", "Disabled screen subtitle")
    }

    private static func testKeepAwakeDurationsAndNotes() {
        typealias S = KeepAwakeSettingsSummary
        expectEqual(
            S.durationPresets.map(S.durationChipLabel),
            ["15m", "30m", "1h", "2h", "4h", "Never"],
            "Duration chips"
        )
        expect(S.durationPresets.contains(KeepAwakeConfig().defaultDurationMinutes), "Default timer length has a chip")
        expect(S.durationPresets.contains(KeepAwakeConfig().persistentDurationMinutes), "Default after-wake length has a chip")
        expectEqual(S.durationChipLabel(90), "90m", "Odd minutes stay in minutes")
        expectEqual(S.durationPhrase(120), "2 h", "Whole hours read as hours")
        expectEqual(S.customDurationRange, 1...1440, "Custom length keeps the old 1 to 1440 minute range")
        expect(
            ToolboxChipPicker<Int>.isCustomValue(
                45,
                options: S.durationPresets.map { ToolboxChipOption(S.durationChipLabel($0), value: $0) }
            ),
            "A saved length between presets opens with Custom selected"
        )

        expectEqual(S.stayAwakeSubtitle(persistentEnabled: true), "On. Restarts each time the Mac wakes.", "After-wake note (on)")
        expectEqual(S.stayAwakeSubtitle(persistentEnabled: false), "Off. Used once you turn it on.", "After-wake note (off)")
        expectEqual(S.afterWakeSubtitle, "Turned on with the switch at the top of this page.", "After-wake section names the header switch")
    }

    private static func testKeepAwakeLiveStats() {
        typealias S = KeepAwakeSettingsSummary
        expectEqual(
            S.liveStats(remainingSeconds: 3552, strategy: .smartMouseJiggle, preventDisplaySleep: true,
                        nextNudgeSeconds: 130, idleSeconds: 12, nudgeCount: 4),
            "Ends in 59:12 · Next nudge 2:10 · Idle 12 s · 4 nudges",
            "Live line while nudging"
        )
        expectEqual(
            S.liveStats(remainingSeconds: nil, strategy: .both, preventDisplaySleep: true,
                        nextNudgeSeconds: nil, idleSeconds: 0, nudgeCount: 1),
            "No end time · Idle 0 s · 1 nudge",
            "Live line without an end or a nudge countdown"
        )
        expectEqual(
            S.liveStats(remainingSeconds: 3723, strategy: .powerAssertion, preventDisplaySleep: false,
                        nextNudgeSeconds: nil, idleSeconds: 5, nudgeCount: 0),
            "Ends in 1:02:03 · Screen can sleep · Idle 5 s",
            "Live line for Power assertion"
        )
        expectEqual(S.clock(5), "0:05", "Clock under a minute")
        expect(
            S.liveStats(remainingSeconds: 60, strategy: .both, preventDisplaySleep: true,
                        nextNudgeSeconds: 16, idleSeconds: 564, nudgeCount: 0).contains("Idle 9:24"),
            "Idle over a minute reads as a clock"
        )
    }

    private static func testKeepAwakeFineTuning() {
        typealias S = KeepAwakeSettingsSummary
        var cfg = KeepAwakeConfig()
        expectEqual(S.fineTuning(cfg), "Nudge 20 s before sleep · backup every 4 min", "Fine-tuning summary (defaults)")
        cfg.activeOnLaunch = true
        expectEqual(
            S.fineTuning(cfg),
            "Starts when Toolbox opens · Nudge 20 s before sleep · backup every 4 min",
            "Fine-tuning summary (start on open)"
        )
        cfg.persistentEnabled = true
        expectEqual(S.fineTuning(cfg), "Nudge 20 s before sleep · backup every 4 min", "Start on open is moot while after-wake is on")
        cfg.strategy = .powerAssertion
        expectEqual(S.fineTuning(cfg), "Start on open and display sleep.", "Power assertion hides nudge values")

        expect(S.leadPresets.contains(KeepAwakeConfig().jiggleLeadSeconds), "Default lead time has a chip")
        expect(S.fallbackPresets.contains(KeepAwakeConfig().fallbackJiggleIntervalSeconds), "Default backup interval has a chip")
        expectEqual(S.leadRange, 5...300, "Lead time keeps its range")
        expectEqual(S.fallbackRange, 15...600, "Backup interval keeps its range")
        expectEqual(S.leadPresets.map(S.leadChipLabel), ["10s", "20s", "30s", "60s"], "Lead chips")
        expectEqual(S.fallbackPresets.map(S.secondsChipLabel), ["1m", "2m", "4m", "8m"], "Backup chips")

        expectEqual(
            S.displaySleepSummary(MacPowerSleepInfo(activeDisplaySleepMinutes: 10, acDisplaySleepMinutes: 0, batteryDisplaySleepMinutes: 2)),
            "10 min now · Never on power · 2 min on battery",
            "Display sleep summary"
        )
        expectEqual(S.displaySleepSummary(MacPowerSleepInfo()), "Couldn't read the display sleep setting.", "Unknown display sleep")
        expectEqual(S.launchSubtitle(persistentEnabled: true), "After every wake already starts on open.", "Launch row note while after-wake is on")
        expectEqual(
            S.launchHelp(persistentEnabled: true),
            "Turn off After every wake to change this.",
            "Launch row tooltip while after-wake is on"
        )
        expectEqual(
            S.launchHelp(persistentEnabled: false),
            "Starts the timer when Toolbox opens.",
            "Launch row tooltip when after-wake is off"
        )
    }

    private static func testKeepAwakePageCopy() {
        typealias S = KeepAwakeSettingsSummary
        let states: [KeepAwakeActionState] = [
            .idle(minutes: 60), .idle(minutes: 0), .paused,
            .timer(minutes: 60, pendingMinutes: 60), .timer(minutes: 60, pendingMinutes: 15),
            .afterWake(minutes: 60), .afterWake(minutes: 0)
        ]
        var copy: [String] = states.flatMap { [S.statusTitle($0), S.statusDetail($0), S.buttonTitle($0), S.buttonHelp($0)] }
        copy += KeepAwakeStrategy.allCases.flatMap { [S.methodLabel($0), S.methodCaption($0), S.screenOnSubtitle($0)] }
        copy += [
            S.rightNowTitle, S.endsAfterTitle, S.endsAfterSubtitle, S.afterWakeTitle, S.afterWakeSubtitle,
            S.stayAwakeTitle, S.howTitle, S.methodTitle, S.screenOnTitle, S.screenOnDisabledHelp,
            S.shortcutTitle, S.shortcutSubtitle, S.fineTuningTitle, S.launchTitle, S.displaySleepTitle,
            S.refreshHelp, S.nudgeDisabledSubtitle, S.nudgeDisabledHelp, S.leadTitle, S.leadSubtitle,
            S.fallbackTitle, S.fallbackSubtitle,
            S.stayAwakeSubtitle(persistentEnabled: true), S.stayAwakeSubtitle(persistentEnabled: false),
            S.launchSubtitle(persistentEnabled: true), S.launchSubtitle(persistentEnabled: false),
            S.launchHelp(persistentEnabled: true), S.launchHelp(persistentEnabled: false)
        ]
        for text in copy {
            expect(!text.contains("\u{2014}"), "Em dash in Keep Awake page copy: \(text)")
            expect(text.split(separator: " ").count <= 12, "Keep Awake page copy is short: \(text)")
        }
        let module = ModuleRegistry.shared.keepAwake
        expectEqual(module.tagline, "Keep your Mac awake for a while or after every wake.", "Short tagline (plan §6)")
        expect(module.accentColor == .orange, "Brand color stays orange (decision 5)")
        expect(S.controlTint != .orange, "Page controls use a neutral tint (decision 5)")
    }
}
