import Foundation

extension SelfTestRunner {
    /// Hyper Key section on the Keyboard Shortcuts hub: row order for each state, tap speed
    /// presets and Custom range, one-line summaries, the deep-link highlight key, permission
    /// needs, and the copy rules.
    static func testHyperKeySettingsLayout() {
        typealias Copy = HyperKeySettingsSummary
        typealias Layout = HyperKeySectionLayout

        expectEqual(
            ModuleRegistry.shared.hyperKey.id,
            "hyper_key",
            "Hyper Key settings layout suite must target the Hyper Key module"
        )

        // Row order: off keeps the switch and tap speed (still editable), nothing else.
        let off = Layout.resolve(isEnabled: false, needsPermission: true, hasExternalWarning: true)
        expectEqual(off.rows, [.toggle, .tapSpeed], "Off: switch, then tap speed")
        expect(!off.showsTroubleshooting, "Off: no Not working? disclosure")

        let onPlain = Layout.resolve(isEnabled: true, needsPermission: false, hasExternalWarning: false)
        expectEqual(onPlain.rows, [.toggle, .tapSpeed, .tryIt], "On: switch, tap speed, live tester")
        expect(onPlain.showsTroubleshooting, "On: Not working? disclosure shows")

        let onPermission = Layout.resolve(isEnabled: true, needsPermission: true, hasExternalWarning: false)
        expectEqual(
            onPermission.rows,
            [.toggle, .permissionBanner, .tapSpeed, .tryIt],
            "Missing permission: banner right under the switch"
        )

        let onWarning = Layout.resolve(isEnabled: true, needsPermission: false, hasExternalWarning: true)
        expectEqual(
            onWarning.rows,
            [.toggle, .externalWarning, .tapSpeed, .tryIt],
            "External remap: notice right under the switch"
        )

        let onBoth = Layout.resolve(isEnabled: true, needsPermission: true, hasExternalWarning: true)
        expectEqual(
            onBoth.rows,
            [.toggle, .permissionBanner, .externalWarning, .tapSpeed, .tryIt],
            "Permission banner comes before the external remap notice"
        )
        expect(onBoth.rows.first == .toggle, "The switch is always the first row (G1)")

        // Tap speed: Quick, Normal (the default), Relaxed, then Custom over the old slider range.
        expectEqual(Copy.tapSpeedPresets.map(\.label), ["Quick", "Normal", "Relaxed"], "Tap speed chip labels")
        expectEqual(Copy.tapSpeedPresets.map(\.milliseconds), [180, 250, 350], "Tap speed chip values")
        expectEqual(
            Copy.tapSpeedPresets.first { $0.label == "Normal" }?.milliseconds,
            HyperKeyConfig.defaultTapThresholdMs,
            "Normal is the default tap threshold"
        )
        expectEqual(
            Copy.customTapRange,
            HyperKeyConfig.minTapThresholdMs...HyperKeyConfig.maxTapThresholdMs,
            "Custom keeps the full configurable range"
        )
        expectEqual(Copy.customTapStep, 10, "Custom field steps by 10 ms like the old slider")
        for preset in Copy.tapSpeedPresets {
            expect(Copy.customTapRange.contains(preset.milliseconds), "Preset \(preset.label) must be in range")
            expectEqual(
                Copy.committedTapThreshold(preset.milliseconds),
                preset.milliseconds,
                "Preset \(preset.label) commits unchanged"
            )
            expectEqual(Copy.tapSpeedLabel(preset.milliseconds), preset.label, "Saved \(preset.milliseconds) ms shows \(preset.label)")
        }
        expectEqual(Copy.committedTapThreshold(20), HyperKeyConfig.minTapThresholdMs, "Too-short values clamp up")
        expectEqual(Copy.committedTapThreshold(9_999), HyperKeyConfig.maxTapThresholdMs, "Too-long values clamp down")
        expectEqual(Copy.tapSpeedLabel(300), "Custom", "Values between presets show Custom")

        let options = Copy.tapSpeedPresets.map { ToolboxChipOption($0.label, value: $0.milliseconds) }
        expect(
            !ToolboxChipPicker<Int>.isCustomValue(HyperKeyConfig().tapThresholdMs, options: options),
            "A fresh config opens on a preset chip, not Custom"
        )
        expect(ToolboxChipPicker<Int>.isCustomValue(300, options: options), "300 ms opens with Custom selected")

        // Fresh config writes: a preset lands in config exactly, an out-of-range value clamps.
        var config = HyperKeyConfig()
        config.tapThresholdMs = Copy.committedTapThreshold(180)
        expectEqual(config.tapThresholdMs, 180, "Quick writes 180 ms")
        var clampedConfig = HyperKeyConfig()
        clampedConfig.tapThresholdMs = Copy.committedTapThreshold(1)
        expectEqual(clampedConfig.tapThresholdMs, HyperKeyConfig.minTapThresholdMs, "Custom below range clamps")

        // One-line summaries.
        expectEqual(Copy.switchSubtitle(isEnabled: true), "Hold Caps Lock for ⌃ ⌥ ⌘. Tap it for Caps Lock.", "On subtitle")
        expectEqual(Copy.switchSubtitle(isEnabled: false), "Off. Caps Lock works as usual.", "Off subtitle")
        expectEqual(Copy.tapSpeedSubtitle(250), "Presses under 250 ms toggle Caps Lock.", "Tap speed subtitle")
        expectEqual(Copy.permissionsStatus(missing: []), "Accessibility and Input Monitoring are allowed.", "Both allowed")
        expectEqual(Copy.permissionsStatus(missing: [.inputMonitoring]), "Input Monitoring is not allowed yet.", "One missing")
        expectEqual(
            Copy.permissionsStatus(missing: [.accessibility, .inputMonitoring]),
            "Accessibility and Input Monitoring are not allowed yet.",
            "Both missing"
        )
        expectEqual(
            Copy.troubleshootingSummary(missing: [], hasExternalWarning: false),
            "Modifier keys, permissions, and Shift shortcuts.",
            "Disclosure summary when all is well"
        )
        expectEqual(
            Copy.troubleshootingSummary(missing: [.accessibility], hasExternalWarning: false),
            "Accessibility is not allowed yet.",
            "Disclosure summary names a missing permission"
        )
        expectEqual(
            Copy.troubleshootingSummary(missing: [.accessibility], hasExternalWarning: true),
            "Caps Lock is mapped to another key.",
            "Disclosure summary leads with an external remap"
        )
        expectEqual(Copy.permissionKinds, [.accessibility, .inputMonitoring], "Permissions row covers both kinds")
        expectEqual(Copy.tryItStatus(isRunning: true), "Listening", "Live tester running badge")
        expectEqual(Copy.tryItStatus(isRunning: false), "Standby", "Live tester idle badge")

        // Deep link: Hyper Key tip "Set Up" goes to the hub anchor whose card flashes this key.
        expectEqual(Copy.highlightKey, AnchorHighlightState.shortcutsKey(.hyperKey), "Section highlight key matches the hub anchor")
        let nav = NavigationState()
        nav.navigate(toShortcutsAnchor: .hyperKey)
        expect(nav.selection == .shortcuts, "Hyper Key deep link opens Keyboard Shortcuts")
        expect(nav.pendingShortcutsAnchor?.anchor == .hyperKey, "Hyper Key deep link targets the Hyper Key section")

        // Permission needs feed the shared banner: both required while on, none while off.
        var toolboxConfig = ToolboxConfig()
        toolboxConfig.hyperKey.enabled = false
        expect(ModuleRegistry.shared.hyperKey.permissionNeeds(in: toolboxConfig).isEmpty, "Off: no permission needs")
        toolboxConfig.hyperKey.enabled = true
        let needs = ModuleRegistry.shared.hyperKey.permissionNeeds(in: toolboxConfig)
        expectEqual(needs.map(\.kind), [.accessibility, .inputMonitoring], "On: Accessibility and Input Monitoring")
        expect(needs.allSatisfy { $0.importance == .required }, "Both Hyper Key permissions are required")

        // UI state: snapshot flag opens the disclosure; default stays closed.
        expect(!CapsLockHyperKeySectionUIState().showTroubleshooting, "Not working? starts collapsed")
        expect(CapsLockHyperKeySectionUIState(showTroubleshooting: true).showTroubleshooting, "Snapshot flag opens Not working?")
        expect(CapsLockHyperKeySectionUIState().pendingPermissionReset == nil, "No permission reset waits to be confirmed")

        // Reset asks first only when the permission is still allowed.
        expect(Copy.needsResetConfirmation(isGranted: true), "Resetting an allowed permission asks first")
        expect(!Copy.needsResetConfirmation(isGranted: false), "Resetting a missing permission runs at once")

        // Copy rules: no em dashes, short lines, sentence-case titles.
        var allCopy = Copy.allStaticCopy
        allCopy += Copy.tapSpeedPresets.map(Copy.tapSpeedHelp)
        allCopy += Copy.permissionKinds.map(Copy.openPermissionTitle) + Copy.permissionKinds.map(Copy.resetPermissionTitle)
        allCopy += Copy.permissionKinds.map(Copy.resetConfirmTitle) + Copy.permissionKinds.map(Copy.resetConfirmMessage)
        for text in allCopy {
            expect(!text.contains("—"), "No em dashes in Hyper Key copy: \(text)")
            let words = text.split(separator: " ").count
            expect(words <= 12, "Hyper Key copy stays short (\(words) words): \(text)")
        }
        for title in [Copy.sectionTitle, Copy.switchTitle, Copy.tapSpeedTitle, Copy.tryItTitle,
                      Copy.troubleshootingTitle, Copy.modifierKeysTitle, Copy.shiftTitle, Copy.hubRowTitle] {
            let words = title.split(separator: " ").dropFirst()
            let allowed: Set<String> = ["Caps", "Lock", "Hyper", "Key", "Shift"]
            for word in words where word.first?.isUppercase == true {
                expect(allowed.contains(String(word)), "Sentence case title: \(title)")
            }
        }
    }
}
