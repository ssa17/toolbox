import AppKit
import Combine
import SwiftUI

/// Self-tests for the shared building blocks of the feature pages upgrade (Phase 0):
/// tabs (S6), form controls (S7), quick rows (S4), shortcut rows (S3), the Hyper Key tip
/// (S8), error notices (S2), and app lists (S5). Permissions (S1) live in
/// `SelfTestRunner+ModulePermissions.swift`.
extension SelfTestRunner {
    static func testFeaturePageBuildingBlocks() {
        // Shortcut quick row: "on" needs keys and (when it has a switch) the switch on.
        expect(ToolboxShortcutQuickRow.isActive(shortcut: ShortcutSpec(key: "0", modifiers: [.command]), isOn: nil), "Quick row with keys and no switch must read as on")
        expect(!ToolboxShortcutQuickRow.isActive(shortcut: ShortcutSpec(key: "0", modifiers: [.command]), isOn: false), "Quick row with its switch off must read as off")
        expect(!ToolboxShortcutQuickRow.isActive(shortcut: .none, isOn: true), "Quick row without keys must read as off")

        // S6: tab bar thresholds match the Clipboard (4 tabs) and Window Snapper (5 tabs) bars.
        expectEqual(ToolboxSettingsTabBar<ClipboardSettingsTab>.defaultIconAndTitleMinWidth(tabCount: 4), 460, "4 tabs: icons + titles from 460 pt")
        expectEqual(ToolboxSettingsTabBar<ClipboardSettingsTab>.defaultTitleMinWidth(tabCount: 4), 320, "4 tabs: titles from 320 pt")
        expectEqual(ToolboxSettingsTabBar<WindowSnapperSettingsTab>.defaultIconAndTitleMinWidth(tabCount: 5), 560, "5 tabs: icons + titles from 560 pt")
        expectEqual(ToolboxSettingsTabBar<WindowSnapperSettingsTab>.defaultTitleMinWidth(tabCount: 5), 400, "5 tabs: titles from 400 pt")
        expectEqual(ToolboxSettingsTabBar<ClipboardSettingsTab>.defaultIconAndTitleMinWidth(tabCount: 2), 460, "Few tabs keep the 460 pt floor")
        expectEqual(
            ToolboxTabbedSettingsPage<ClipboardSettingsTab, EmptyView, EmptyView>.tab(for: .shortcuts),
            .general,
            "Clipboard deep link to its shortcut opens General"
        )
        expectEqual(
            ToolboxTabbedSettingsPage<WindowSnapperSettingsTab, EmptyView, EmptyView>.tab(for: .shortcuts),
            .keyboard,
            "Window Snapper deep link to its shortcut opens Keyboard"
        )
        expectEqual(
            ToolboxTabbedSettingsPage<WindowSnapperSettingsTab, EmptyView, EmptyView>.tab(for: .floatingPill),
            nil,
            "Anchors a page doesn't own keep the current tab"
        )
        expect(ClipboardSettingsTab.allCases.allSatisfy { !$0.title.isEmpty && !$0.symbolName.isEmpty }, "Every Clipboard tab has a title and symbol")

        // S7: number field commit rules.
        expectEqual(ToolboxNumberField.committedValue(for: "42", current: 10, in: 1...100), 42, "In-range number commits as typed")
        expectEqual(ToolboxNumberField.committedValue(for: "500", current: 10, in: 1...100), 100, "Too large clamps to the top")
        expectEqual(ToolboxNumberField.committedValue(for: "0", current: 10, in: 1...100), 1, "Too small clamps to the bottom")
        expectEqual(ToolboxNumberField.committedValue(for: "", current: 10, in: 1...100), 10, "Empty draft keeps the value")
        expectEqual(ToolboxNumberField.committedValue(for: "abc", current: 10, in: 1...100), 10, "Non-number keeps the value")
        expectEqual(ToolboxNumberField.digitsOnly("1a2-3 "), "123", "Typing keeps digits only")
        expectEqual(ToolboxNumberField.rangeSubtitle(100...5000, unit: "ms"), "100–5000 ms", "Range subtitle")

        let chipOptions = [ToolboxChipOption("1 min", value: 1), ToolboxChipOption("5 min", value: 5)]
        expect(!ToolboxChipPicker<Int>.isCustomValue(5, options: chipOptions), "A preset value opens on its chip")
        expect(ToolboxChipPicker<Int>.isCustomValue(7, options: chipOptions), "An off-preset value opens on Custom")
        expectEqual(ToolboxChipCustomField(range: 1...60).label, "Custom", "Custom chip label defaults to Custom")

        // S4: quick row tones.
        expectEqual(ToolboxCardQuickRow<EmptyView, EmptyView>.statusColor(for: .normal, accentColor: .teal), Color.secondary, "Normal status is secondary text")
        expectEqual(
            ToolboxCardQuickRow<EmptyView, EmptyView>.statusColor(for: .permission, accentColor: .teal),
            ToolboxTheme.readableAccentText(for: .orange),
            "Permission status is readable orange"
        )
        expectEqual(
            ToolboxCardQuickRow<EmptyView, EmptyView>.statusColor(for: .attention, accentColor: .indigo),
            ToolboxTheme.readableAccentText(for: .indigo),
            "Attention status uses the readable accent"
        )
        expectEqual(ToolboxCardQuickRowAppearance.standard(isOn: false, accentColor: .teal).iconTint, Color.secondary, "Off quick row icon is secondary")

        // S3: shortcut row deep-link highlight key matches the container's.
        expectEqual(
            ToolboxShortcutRow.highlightKey(moduleID: "screen_ocr"),
            AnchorHighlightState.moduleKey(moduleID: "screen_ocr", anchor: .shortcuts),
            "Shortcut row flashes with the container's highlight key"
        )
    }

    /// S8: the Hyper Key tip is short, dismissible, and dismissing it never restarts features.
    static func testHyperKeyTipDismissal() {
        let config = ToolboxConfig()
        expect(!config.general.hyperKeyTipDismissed, "Tip starts visible")
        expect(HyperKeyHintStrip.isVisible(in: config), "Tip shows while Hyper Key is off")

        var hyperOn = ToolboxConfig()
        hyperOn.hyperKey.enabled = true
        expect(!HyperKeyHintStrip.isVisible(in: hyperOn), "Tip hides while Hyper Key is on")

        var dismissed = ToolboxConfig()
        dismissed.general.hyperKeyTipDismissed = true
        expect(!HyperKeyHintStrip.isVisible(in: dismissed), "Dismissed tip stays hidden")

        expect(HyperKeyHintStrip.defaultMessage.hasPrefix("Tip:"), "Default tip reads as a tip")
        expect(!HyperKeyHintStrip.defaultMessage.contains("—"), "Tip copy has no em dash")

        // Lenient decoding: older configs without the key decode as not dismissed.
        if let decoded = try? JSONDecoder().decode(GeneralConfig.self, from: Data("{}".utf8)) {
            expect(!decoded.hyperKeyTipDismissed, "Missing key decodes as not dismissed")
        } else {
            fail("Empty general config must decode")
        }
        if let decoded = try? JSONDecoder().decode(GeneralConfig.self, from: Data(#"{"hyperKeyTipDismissed":true}"#.utf8)) {
            expect(decoded.hyperKeyTipDismissed, "Saved dismissal decodes")
        } else {
            fail("General config with hyperKeyTipDismissed must decode")
        }
        var roundTrip = GeneralConfig()
        roundTrip.hyperKeyTipDismissed = true
        if let data = try? JSONEncoder().encode(roundTrip),
           let back = try? JSONDecoder().decode(GeneralConfig.self, from: data) {
            expect(back.hyperKeyTipDismissed, "Dismissal survives a save and load")
        } else {
            fail("General config must round-trip")
        }

        // Dismissing is UI-only: no module reload.
        let base = ToolboxConfig()
        var tipOnly = base
        tipOnly.general.hyperKeyTipDismissed = true
        expect(base.runtimeBehaviorEquals(tipOnly), "Dismissing the tip must not count as a runtime change")
        var realChange = tipOnly
        realChange.general.appEnabled = false
        expect(!base.runtimeBehaviorEquals(realChange), "Real changes still count alongside a dismissed tip")
    }

    /// S5: bundle ID rules and the shared app picker menu, each on a fresh list.
    static func testAppListBundleIDs() {
        do {
            // The picker menu leaves out apps the page would refuse.
            let finder = ToolboxAppCandidate(name: "Finder", bundleIdentifier: "com.apple.finder", appURL: nil)
            let notes = ToolboxAppCandidate(name: "Notes", bundleIdentifier: "com.apple.Notes", appURL: nil)
            let offerable = ToolboxAppListEditor.offerable(reject: { $0.lowercased() == "com.apple.finder" ? "Finder never quits." : nil })
            expect(!offerable(finder), "Refused apps are not offered in the picker")
            expect(offerable(notes), "Other apps are still offered")
            expect(ToolboxAppListEditor.offerable(reject: nil)(finder), "Without a reject rule every app is offered")
        }
        do {
            var list: [String] = []
            expectEqual(ToolboxBundleID.add("  com.apple.Preview \n", to: &list, validateFormat: true), .added("com.apple.Preview"), "Typed IDs are trimmed")
            expectEqual(list, ["com.apple.Preview"], "Trimmed ID is stored")
        }
        do {
            var list = ["com.apple.Preview"]
            expectEqual(ToolboxBundleID.add("COM.APPLE.PREVIEW", to: &list, validateFormat: true), .duplicate("COM.APPLE.PREVIEW"), "Duplicates match case-insensitively")
            expectEqual(list.count, 1, "Duplicate is not added")
        }
        do {
            var list: [String] = []
            expectEqual(ToolboxBundleID.add("not a bundle id", to: &list, validateFormat: true), .invalid("not a bundle id"), "Bad typed IDs are refused")
            expectEqual(ToolboxBundleID.add("Preview", to: &list, validateFormat: false), .added("Preview"), "Picked apps skip the format check")
            expectEqual(ToolboxBundleID.add("   ", to: &list, validateFormat: true), .empty, "Blank input does nothing")
            expectEqual(ToolboxBundleID.AddResult.empty.errorMessage, nil, "Blank input shows no error")
        }
        do {
            var list: [String] = []
            let result = ToolboxBundleID.add("com.apple.finder", to: &list, validateFormat: true) { id in
                id == "com.apple.finder" ? "Finder can't be added." : nil
            }
            expectEqual(result, .rejected("com.apple.finder", reason: "Finder can't be added."), "Pages can refuse apps with a reason")
            expect(list.isEmpty, "Refused app is not added")
        }
        do {
            var list = ["com.apple.Preview", "com.example.App"]
            ToolboxBundleID.remove("COM.APPLE.preview", from: &list)
            expectEqual(list, ["com.example.App"], "Remove matches case-insensitively")
        }
        expect(ToolboxBundleID.isLikelyValid("com.example.my-app_2"), "Dashes, underscores and digits are allowed")
        expect(!ToolboxBundleID.isLikelyValid("com..example"), "Empty parts are refused")
        expect(!ToolboxBundleID.isLikelyValid("single"), "One part is refused")
        expectEqual(ToolboxAppListEditor.collapsedTitle("Excluded Apps", count: 3), "Excluded Apps (3)", "Collapsed title shows the count")
        expectEqual(ToolboxAppListEditor.collapsedTitle("Excluded Apps", count: 0), "Excluded Apps", "Empty list shows no count")

        let running = [ToolboxAppCandidate(name: "Preview", bundleIdentifier: "com.apple.Preview", appURL: nil)]
        let installed = [
            ToolboxAppCandidate(name: "Preview", bundleIdentifier: "com.apple.preview", appURL: nil),
            ToolboxAppCandidate(name: "Notes", bundleIdentifier: "com.apple.Notes", appURL: nil)
        ]
        let menu = ToolboxAppPickerMenu.makeMenu(
            runningApps: running,
            installedApps: installed,
            selectedBundleIDs: ["com.apple.PREVIEW"],
            disabledBundleIDs: ["com.apple.notes"],
            onPick: { _ in },
            onChooseInFinder: {},
            onEnterBundleID: {},
            extraItems: [ToolboxAppPickerMenu.ExtraItem("Clear Square") {}]
        )
        let topTitles = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        expectEqual(
            topTitles,
            ToolboxAppPickerMenu.topLevelTitles(includesEnterBundleID: true, extraItems: [ToolboxAppPickerMenu.ExtraItem("Clear Square") {}]),
            "Picker menu: Running, Installed, Finder, Bundle ID, then page items"
        )
        let runningItems = menu.items.first?.submenu?.items ?? []
        expectEqual(runningItems.map(\.title), ["Preview"], "Running Apps lists running apps")
        expectEqual(runningItems.first?.state, .on, "Chosen app is checked")
        let installedItems = menu.items.dropFirst().first?.submenu?.items ?? []
        expectEqual(installedItems.map(\.title), ["Notes"], "Installed Apps skips apps already under Running")
        expectEqual(installedItems.first?.isEnabled, false, "Apps already in the list are disabled")
        let noBundleEntry = ToolboxAppPickerMenu.makeMenu(runningApps: [], installedApps: [], onPick: { _ in }, onChooseInFinder: {})
        expect(!noBundleEntry.items.contains { $0.title == "Enter Bundle ID…" }, "Enter Bundle ID is optional")
    }
}
