import Foundation

extension SelfTestRunner {
    /// Keyboard Lock settings page: why the Lock button is greyed out (and its tooltip),
    /// button and status copy, duration chips, the visible safety line and the
    /// "Other ways to unlock" list, checked against the module's real unlock rules.
    static func testKeyboardLockSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.cleanLock.id,
            "clean_lock",
            "Keyboard Lock settings layout suite must target the Keyboard Lock module"
        )

        // Button state: a running lock wins, then paused, then missing Accessibility.
        expectEqual(
            CleanLockActionState.resolve(appEnabled: true, accessibilityGranted: true, isLocked: false, remainingSeconds: 0),
            .ready,
            "Running and trusted must be ready to lock"
        )
        expectEqual(
            CleanLockActionState.resolve(appEnabled: false, accessibilityGranted: true, isLocked: false, remainingSeconds: 0),
            .paused,
            "Paused Toolbox must disable the Lock button"
        )
        expectEqual(
            CleanLockActionState.resolve(appEnabled: true, accessibilityGranted: false, isLocked: false, remainingSeconds: 0),
            .needsAccessibility,
            "Missing Accessibility must disable the Lock button"
        )
        expectEqual(
            CleanLockActionState.resolve(appEnabled: false, accessibilityGranted: false, isLocked: false, remainingSeconds: 0),
            .paused,
            "Paused must take precedence over missing Accessibility"
        )
        expectEqual(
            CleanLockActionState.resolve(appEnabled: false, accessibilityGranted: false, isLocked: true, remainingSeconds: 12),
            .locked(remainingSeconds: 12),
            "A running lock must keep Unlock now available whatever else changed"
        )

        expect(CleanLockActionState.ready.isActionAllowed, "Ready state must allow locking")
        expect(CleanLockActionState.locked(remainingSeconds: 5).isActionAllowed, "Locked state must allow unlocking")
        expect(!CleanLockActionState.paused.isActionAllowed, "Paused state must grey out the button")
        expect(!CleanLockActionState.needsAccessibility.isActionAllowed, "No-Accessibility state must grey out the button")

        // Tooltips explain the greyed-out button (same wording as before the redesign).
        expectEqual(
            CleanLockSettingsSummary.buttonHelp(state: .paused),
            "Resume Toolbox first to use Keyboard Lock",
            "Paused tooltip"
        )
        expectEqual(
            CleanLockSettingsSummary.buttonHelp(state: .needsAccessibility),
            "Grant Accessibility permission first to use Keyboard Lock",
            "No-Accessibility tooltip"
        )
        expect(
            !CleanLockSettingsSummary.statusDetail(state: .paused, lockMouseAndTrackpad: true).isEmpty
                && !CleanLockSettingsSummary.statusDetail(state: .needsAccessibility, lockMouseAndTrackpad: true).isEmpty,
            "Disabled states must say why on the page, not only in the tooltip"
        )

        // Button and status copy.
        let defaults = CleanLockConfig()
        expectEqual(
            CleanLockSettingsSummary.buttonTitle(state: .ready, durationSeconds: defaults.durationSeconds),
            "Lock for 1 min",
            "Default Lock button title"
        )
        expectEqual(CleanLockSettingsSummary.buttonTitle(state: .ready, durationSeconds: 30), "Lock for 30 sec", "30-second title")
        expectEqual(CleanLockSettingsSummary.buttonTitle(state: .paused, durationSeconds: 300), "Lock for 5 min", "Greyed-out button keeps its title")
        expectEqual(CleanLockSettingsSummary.buttonTitle(state: .ready, durationSeconds: 2), "Lock for 10 sec", "Title must use the clamped duration")
        expectEqual(
            CleanLockSettingsSummary.buttonTitle(state: .locked(remainingSeconds: 42), durationSeconds: 60),
            "Unlock now (42s)",
            "Locked button title"
        )
        expectEqual(CleanLockSettingsSummary.buttonSymbol(state: .ready), "lock.fill", "Ready button symbol")
        expectEqual(CleanLockSettingsSummary.buttonSymbol(state: .locked(remainingSeconds: 3)), "lock.open.fill", "Locked button symbol")
        expectEqual(
            CleanLockSettingsSummary.statusTitle(state: .locked(remainingSeconds: 3), lockMouseAndTrackpad: true),
            "Keyboard and mouse locked",
            "Locked status with pointer"
        )
        expectEqual(
            CleanLockSettingsSummary.statusTitle(state: .locked(remainingSeconds: 3), lockMouseAndTrackpad: false),
            "Keyboard locked",
            "Locked status without pointer"
        )
        expect(
            CleanLockSettingsSummary.statusDetail(state: .locked(remainingSeconds: 3), lockMouseAndTrackpad: true)
                .contains("⌃ ⌥ ⌘ Esc for \(Int(InputLockTap.killSwitchHoldDuration)) seconds"),
            "Locked detail must name the kill switch and its real hold time"
        )

        // Duration chips: unchanged presets, all inside the allowed range.
        expectEqual(CleanLockSettingsSummary.durationPresets, [15, 30, 60, 120, 180, 300], "Duration presets")
        expect(
            CleanLockSettingsSummary.durationPresets.allSatisfy {
                $0 >= CleanLockConfig.minDurationSeconds && $0 <= CleanLockConfig.maxDurationSeconds
            },
            "Duration chips must sit inside 10s...5m"
        )
        expect(CleanLockSettingsSummary.durationPresets.contains(defaults.durationSeconds), "Default duration must be a chip")
        expectEqual(
            CleanLockSettingsSummary.durationPresets.map(CleanLockSettingsSummary.durationChipLabel),
            ["15s", "30s", "1m", "2m", "3m", "5m"],
            "Duration chip labels"
        )
        expectEqual(
            CleanLockSettingsSummary.durationChipValues(for: 60),
            CleanLockSettingsSummary.durationPresets,
            "Preset value adds no extra chip"
        )
        expectEqual(
            CleanLockSettingsSummary.durationChipValues(for: 45),
            [15, 30, 45, 60, 120, 180, 300],
            "Off-preset value gets its own chip, in order"
        )
        expectEqual(
            CleanLockSettingsSummary.durationChipValues(for: 9_999),
            CleanLockSettingsSummary.durationPresets,
            "Out-of-range value clamps to the 5m chip"
        )
        expectEqual(CleanLockSettingsSummary.durationChipLabel(90), "90s", "Odd minute values show seconds")
        expect(
            CleanLockConfig.minDurationSeconds == 10 && CleanLockConfig.maxDurationSeconds == 300,
            "Duration subtitle says 10 seconds to 5 minutes; update it if the bounds change"
        )

        // Safety copy: one visible line, plus the three other ways out.
        expectEqual(CleanLockSettingsSummary.safetyLine, "Unlocks by itself when the timer ends.", "Visible safety line")
        let methods = CleanLockSettingsSummary.unlockMethods
        expectEqual(methods.count, 3, "Other ways to unlock must list timer, kill switch and system keys")
        expectEqual(Set(methods.map(\.id)).count, methods.count, "Each unlock method appears once")
        expect(
            methods.contains { $0.keys == ["⌃", "⌥", "⌘", "Esc"] && $0.detail.contains("\(Int(InputLockTap.killSwitchHoldDuration)) seconds") },
            "Kill switch row must show ⌃ ⌥ ⌘ Esc and the real hold time"
        )
        expect(
            methods.contains { $0.detail.contains("Touch ID") && $0.detail.contains("quitting Toolbox") },
            "System row must keep Touch ID, Lock Screen and quitting Toolbox"
        )

        // Copy rules (plan G7): no em dashes, short subtitles.
        let shortCopy = [
            CleanLockSettingsSummary.safetyLine,
            CleanLockSettingsSummary.durationSubtitle,
            CleanLockSettingsSummary.otherWaysTitle,
            CleanLockSettingsSummary.otherWaysSummary
        ] + methods.flatMap { [$0.title, $0.detail] }
            + [CleanLockActionState.ready, .paused, .needsAccessibility, .locked(remainingSeconds: 1)].flatMap { state in
                [true, false].flatMap { pointer in
                    [
                        CleanLockSettingsSummary.statusTitle(state: state, lockMouseAndTrackpad: pointer),
                        CleanLockSettingsSummary.statusDetail(state: state, lockMouseAndTrackpad: pointer),
                        CleanLockSettingsSummary.buttonHelp(state: state)
                    ]
                }
            }
        for text in shortCopy {
            expect(!text.contains("\u{2014}"), "Em dash in Keyboard Lock copy: \(text)")
            expect(text.split(separator: " ").count <= 12, "Keyboard Lock copy over 12 words: \(text)")
        }
        let tagline = ModuleRegistry.shared.cleanLock.tagline
        expect(tagline.split(separator: " ").count <= 10, "Keyboard Lock tagline must fit on one line: \(tagline)")
    }
}
