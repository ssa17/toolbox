import Foundation

extension SelfTestRunner {
    /// The reorganized Clipboard History settings: tab order and deep links, preset
    /// matching for the chips, the General cards' one-line footers, and the key reference.
    static func testClipboardSettingsLayout() {
        expectEqual(
            ClipboardSettingsTab.allCases,
            [.general, .history, .images, .dropdown],
            "Tabs must follow the General > History > Images > Dropdown order"
        )
        expectEqual(
            ClipboardSettingsTab.tab(focusing: .shortcuts),
            .general,
            "Shortcuts anchor must open the General tab, where the shortcut lives"
        )
        expectEqual(
            ClipboardSettingsTab.tab(focusing: .floatingPill),
            nil,
            "Anchors Clipboard doesn't own must not switch tabs"
        )

        // Copy-check chips: each preset matches its own interval; anything else is Custom.
        for preset in ClipboardPollSpeedPreset.allCases {
            if let ms = preset.intervalMs {
                expectEqual(ClipboardPollSpeedPreset.matching(ms: ms), preset, "Poll preset \(preset.rawValue) must match \(ms) ms")
            }
        }
        expectEqual(ClipboardPollSpeedPreset.matching(ms: ClipboardConfig().pollIntervalMs), .balanced, "Default poll interval must show Balanced")
        expectEqual(ClipboardPollSpeedPreset.matching(ms: 420), .custom, "Off-preset poll interval must show Custom")
        for preset in ClipboardPollSpeedPreset.allCases {
            if let ms = preset.intervalMs {
                expect(preset.chipLabel.contains("\(ms) ms"), "Poll chip \(preset.rawValue) must show its interval")
            } else {
                expectEqual(preset.chipLabel, "Custom", "Custom poll chip stays plain")
            }
        }

        // Dropdown size control.
        let defaults = ClipboardConfig()
        expectEqual(
            ClipboardDropdownSizePreset.matching(width: defaults.popoverWidth, height: defaults.popoverHeight),
            .standard,
            "Default dropdown size must show Default"
        )
        expectEqual(ClipboardDropdownSizePreset.matching(width: 520, height: 580), .large, "520 × 580 must show Large")
        expectEqual(ClipboardDropdownSizePreset.matching(width: 520, height: 460), .custom, "Mixed dimensions must show Custom")

        // History size chips.
        expect(ClipboardHistorySizePresets.isPreset(defaults.maxItems), "Default history size must be one of the chips")
        expect(!ClipboardHistorySizePresets.isPreset(37), "Off-preset history size must show Custom")
        expect(
            ClipboardHistorySizePresets.values.allSatisfy { ClipboardHistorySizePresets.range.contains($0) },
            "History chips must sit inside the allowed range"
        )

        // General tab card footers stay one short line.
        expectEqual(ClipboardSettingsSummary.history(defaults), "Up to 25 clips · Kept after quitting", "History card footer")
        var memoryOnly = ClipboardConfig()
        memoryOnly.persistHistory = false
        memoryOnly.maxItems = 100
        expectEqual(ClipboardSettingsSummary.history(memoryOnly), "Up to 100 clips · Not saved after quitting", "Not-saved history footer")
        expectEqual(ClipboardSettingsSummary.images(defaults), "Up to 15 · 20 MB each", "Images card footer")
        var noImages = ClipboardConfig()
        noImages.captureImages = false
        expectEqual(ClipboardSettingsSummary.images(noImages), "Off", "Images card footer when off")
        expectEqual(ClipboardSettingsSummary.dropdown(defaults), "Default · 420 × 460 px", "Dropdown card footer")
        var customSize = ClipboardConfig()
        customSize.popoverWidth = 500
        customSize.popoverHeight = 600
        expectEqual(ClipboardSettingsSummary.dropdown(customSize), "Custom · 500 × 600 px", "Custom dropdown footer")

        // Key reference: every dropdown key listed once, with at least one key each.
        let keys = ClipboardDropdownKeyGroup.allCases.flatMap(\.items)
        expectEqual(keys.count, 10, "Dropdown key reference must list all 10 actions")
        expectEqual(Set(keys.map(\.label)).count, keys.count, "Each dropdown action must appear once")
        expect(keys.allSatisfy { !$0.keys.isEmpty }, "Each dropdown action needs at least one key")
    }
}
