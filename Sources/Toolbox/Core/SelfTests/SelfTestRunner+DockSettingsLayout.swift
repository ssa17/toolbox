import Foundation

extension SelfTestRunner {
    /// Dock Click to Minimize settings page: action card titles and captions, Click labels,
    /// the excluded-apps summary and title, the Fine-tuning summary, and the bundle-ID rules
    /// the shared app list keeps from the old editor.
    static func testDockSettingsLayout() {
        expectEqual(
            ModuleRegistry.shared.dockMinimize.id,
            "dock_minimize",
            "Dock settings layout suite must target the Dock module"
        )

        // Action cards: short sentence-case titles in today's order, one caption each.
        expectEqual(
            DockActionMode.allCases.map(DockSettingsSummary.actionTitle),
            ["Hide", "Send behind", "Minimize all", "Minimize front"],
            "Action card titles"
        )
        for mode in DockActionMode.allCases {
            let caption = DockSettingsSummary.actionCaption(mode)
            expectEqual(caption, mode.explanation, "Caption for \(mode.rawValue) comes from DockActionMode.explanation")
            expect(!caption.isEmpty, "Caption for \(mode.rawValue) must not be empty")
            expect(!caption.contains("\u{2014}"), "Caption for \(mode.rawValue) must not use an em dash")
            expect(!DockSettingsSummary.actionSymbol(mode).isEmpty, "Action \(mode.rawValue) needs a symbol")
        }
        expectEqual(
            Set(DockActionMode.allCases.map(DockSettingsSummary.actionCaption)).count,
            DockActionMode.allCases.count,
            "Each action has its own caption"
        )
        expect(
            DockSettingsSummary.actionCaption(.hideApp).contains("clicked again"),
            "Hide caption says a second click brings the app back"
        )

        // Click control.
        expectEqual(
            DockClickMode.allCases.map(DockSettingsSummary.clickLabel),
            ["Single click", "Double click"],
            "Click labels are sentence case"
        )

        // Excluded apps: count in the collapsed title, one-line summary.
        expectEqual(
            ToolboxAppListEditor.collapsedTitle(DockSettingsSummary.excludedAppsTitle, count: 0),
            "Excluded apps",
            "No count while the list is empty"
        )
        expectEqual(
            ToolboxAppListEditor.collapsedTitle(DockSettingsSummary.excludedAppsTitle, count: 2),
            "Excluded apps (2)",
            "Count shows in the collapsed title"
        )
        expectEqual(DockSettingsSummary.excludedApps([]), "Works in every app, including Finder.", "Empty summary")
        expectEqual(DockSettingsSummary.excludedApps(["com.apple.finder"]), "1 app keeps the normal Dock click.", "One app")
        expectEqual(
            DockSettingsSummary.excludedApps(["com.apple.finder", "com.apple.Terminal"]),
            "2 apps keep the normal Dock click.",
            "Two apps"
        )

        // Fine-tuning summary follows ignoreModifiedClicks.
        var cfg = DockMinimizeConfig()
        expect(cfg.ignoreModifiedClicks, "Modified clicks are ignored by default")
        expectEqual(DockSettingsSummary.fineTuning(cfg), "Hold ⌘ ⌥ ⌃ ⇧ for the normal Dock click.", "Fine-tuning summary (on)")
        cfg.ignoreModifiedClicks = false
        expectEqual(DockSettingsSummary.fineTuning(cfg), "Modifier keys don't change the click action.", "Fine-tuning summary (off)")

        // Page copy: no em dashes.
        let copy = DockActionMode.allCases.map(DockSettingsSummary.actionTitle)
            + DockClickMode.allCases.map(DockSettingsSummary.clickLabel)
            + [
                DockSettingsSummary.excludedAppsTitle,
                DockSettingsSummary.excludedAppsEmpty,
                DockSettingsSummary.modifierRowTitle,
                DockSettingsSummary.modifierRowSubtitle,
                DockSettingsSummary.fineTuning(DockMinimizeConfig()),
                DockSettingsSummary.fineTuning(cfg)
            ]
        for text in copy {
            expect(!text.contains("\u{2014}"), "Em dash in Dock page copy: \(text)")
        }

        // Bundle-ID rules the shared list keeps from the old Dock editor, each on a fresh list.
        do {
            var list: [String] = []
            expectEqual(
                ToolboxBundleID.add("  com.apple.finder \n", to: &list, validateFormat: true),
                .added("com.apple.finder"),
                "Typed bundle IDs are trimmed"
            )
            expectEqual(list, ["com.apple.finder"], "Trimmed ID is stored")
        }
        do {
            var list = ["com.apple.finder"]
            expectEqual(
                ToolboxBundleID.add("COM.APPLE.FINDER", to: &list, validateFormat: true),
                .duplicate("COM.APPLE.FINDER"),
                "Duplicates are case-insensitive"
            )
            expectEqual(list, ["com.apple.finder"], "Duplicate is not added")
        }
        do {
            var list: [String] = []
            expectEqual(ToolboxBundleID.add("finder", to: &list, validateFormat: true), .invalid("finder"), "Typed IDs need a dot")
            expectEqual(ToolboxBundleID.add("com..finder", to: &list, validateFormat: true), .invalid("com..finder"), "No empty parts")
            expectEqual(ToolboxBundleID.add("finder", to: &list, validateFormat: false), .added("finder"), "Picked apps skip the format check")
        }
        do {
            var list = ["com.apple.finder", "com.apple.Terminal"]
            ToolboxBundleID.remove("COM.apple.FINDER", from: &list)
            expectEqual(list, ["com.apple.Terminal"], "Remove matches case-insensitively")
        }
    }
}
