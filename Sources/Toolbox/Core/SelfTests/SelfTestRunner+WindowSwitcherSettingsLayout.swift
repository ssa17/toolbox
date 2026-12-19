import CoreGraphics
import Foundation

extension SelfTestRunner {
    /// Window Switcher settings page: the four independent window filters bound to the
    /// right config fields (and doing what their titles say), the quick-key line, trigger
    /// and style copy, the current-app shortcut's conflict wiring, excluded-apps summary,
    /// and the copy rules (plan G7).
    static func testWindowSwitcherSettingsLayout() {
        typealias Summary = WindowSwitcherSettingsSummary
        let module = ModuleRegistry.shared.windowSwitcher
        expectEqual(module.id, "window_switcher", "Window Switcher settings layout suite must target the Window Switcher module")

        testWindowSwitcherFilterSwitches()

        // Quick-key line: W / M / H / Q follow the switch, "/" filter always works (as in
        // WindowSwitcherEventTap, where "/" is not gated by enableQuickActions).
        expectEqual(Summary.quickKeys.map(\.key), ["W", "M", "H", "Q", "/"], "Quick keys in order")
        expectEqual(
            Summary.quickKeys.filter { !$0.needsQuickActions }.map(\.key),
            ["/"],
            "Only / (filter) works with quick keys off"
        )
        expectEqual(
            Summary.quickKeysLine(quickActionsEnabled: true),
            "W close · M minimize · H hide · Q quit · / filter",
            "Quick-key line with quick keys on"
        )
        expectEqual(
            Summary.quickKeysLine(quickActionsEnabled: false),
            "/ filter",
            "Quick-key line with quick keys off"
        )
        expectEqual(Set(Summary.quickKeys.map(\.id)).count, Summary.quickKeys.count, "Each quick key appears once")

        // Trigger: the key cap follows triggerKey; ⌘ warns that it replaces ⌘ Tab.
        expectEqual(Summary.triggerKeyLabel(for: WindowSwitcherConfig()), "Tab", "Default trigger key cap")
        var blankKey = WindowSwitcherConfig()
        blankKey.triggerKey = "  "
        expectEqual(Summary.triggerKeyLabel(for: blankKey), "Tab", "Blank trigger key falls back to Tab")
        var customKey = WindowSwitcherConfig()
        customKey.triggerKey = "space"
        expectEqual(Summary.triggerKeyLabel(for: customKey), "Space", "Custom trigger key cap")
        expect(
            Summary.triggerSubtitle(.command).contains("⌘ Tab"),
            "⌘ Command trigger must say it replaces the macOS ⌘ Tab switcher"
        )
        expect(
            !Summary.triggerSubtitle(.option).contains("Replaces"),
            "⌥ Option trigger must not claim to replace ⌘ Tab"
        )

        // Style labels are sentence case and distinct.
        expectEqual(
            SwitcherLayoutStyle.allCases.map(Summary.styleLabel),
            ["Thumbnail strip", "Compact list"],
            "Style segment labels"
        )

        // Preview stays visible; the tooltip explains why it is greyed out while paused.
        expectEqual(Summary.previewButtonHelp(appEnabled: true), Summary.previewHelp, "Preview tooltip while running")
        expectEqual(Summary.previewButtonHelp(appEnabled: false), Summary.previewPausedHelp, "Preview tooltip while paused")

        // Current-app shortcut: same ID as the catalog and the hotkey registration, so the
        // recorder still refuses the trigger combo and other taken shortcuts.
        expectEqual(Summary.currentAppSourceID, module.currentAppHotKeyName, "Current-app recorder source ID must match its registration name")
        expect(
            ShortcutCatalog.descriptors(in: ToolboxConfig()).contains { $0.id == Summary.currentAppSourceID },
            "Current-app shortcut must be in the shortcut catalog for conflict checks"
        )
        var reservedConfig = ToolboxConfig()
        reservedConfig.windowSwitcher.enabled = true
        expect(
            ShortcutCatalog.reservedFeatureConflictDescription(
                for: reservedConfig.windowSwitcher.triggerShortcutSpec,
                in: reservedConfig
            ) != nil,
            "Recorders must still refuse the Window Switcher trigger combo"
        )

        // Excluded apps: collapsed title with count, summary from app names.
        expectEqual(
            ToolboxAppListEditor.collapsedTitle(Summary.excludedAppsTitle, count: 0),
            "Excluded apps",
            "Collapsed title without apps"
        )
        expectEqual(
            ToolboxAppListEditor.collapsedTitle(Summary.excludedAppsTitle, count: 3),
            "Excluded apps (3)",
            "Collapsed title shows the count"
        )
        expectEqual(Summary.excludedAppsSummary(names: []), Summary.excludedAppsEmpty, "Empty excluded-apps summary")
        expectEqual(Summary.excludedAppsSummary(names: ["Safari"]), "Hides Safari.", "One excluded app")
        expectEqual(Summary.excludedAppsSummary(names: ["Safari", "Notes"]), "Hides Safari and Notes.", "Two excluded apps")
        expectEqual(
            Summary.excludedAppsSummary(names: ["Safari", "Notes", "Mail", "Music"]),
            "Hides Safari, Notes and 2 more.",
            "Many excluded apps"
        )

        // Copy rules: no em dashes, short lines, one-line tagline.
        for text in Summary.allCopy {
            expect(!text.contains("\u{2014}"), "Em dash in Window Switcher copy: \(text)")
            expect(text.split(separator: " ").count <= 12, "Window Switcher copy over 12 words: \(text)")
        }
        expect(module.tagline.split(separator: " ").count <= 10, "Window Switcher tagline must fit on one line: \(module.tagline)")
        expect(module.aboutSummary.contains("minimized"), "About must keep what the short tagline drops (minimized windows)")
        expect(module.aboutSummary.contains("thumbnails"), "About must keep what the short tagline drops (live thumbnails)")
    }

    /// Each "Windows shown" switch writes only its own field, defaults match the config,
    /// and turning it the non-default way filters the window it names.
    private static func testWindowSwitcherFilterSwitches() {
        let filters = WindowSwitcherWindowFilter.allCases
        expectEqual(
            filters.map(\.title),
            ["Minimized windows", "Windows of hidden apps", "This Space only", "This display only"],
            "Filter switch order"
        )

        let expectedFields: [WindowSwitcherWindowFilter: WritableKeyPath<WindowSwitcherConfig, Bool>] = [
            .minimized: \.includeMinimized,
            .hiddenApps: \.includeHiddenApps,
            .thisSpace: \.activeSpaceOnly,
            .thisDisplay: \.activeDisplayOnly
        ]
        let defaults = WindowSwitcherConfig()
        expectEqual(filters.map { defaults[keyPath: $0.keyPath] }, [true, true, false, false], "Filter defaults")

        for filter in filters {
            expect(filter.keyPath == expectedFields[filter], "\(filter.title) must be bound to its own config field")

            // Fresh config per filter: flipping one switch changes only that field.
            var flipped = WindowSwitcherConfig()
            flipped[keyPath: filter.keyPath].toggle()
            for other in filters where other != filter {
                expectEqual(
                    flipped[keyPath: other.keyPath],
                    defaults[keyPath: other.keyPath],
                    "Flipping \(filter.title) must not change \(other.title)"
                )
            }
        }

        // The switches do what they say in the real filter.
        let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
        func item(_ id: String, minimized: Bool = false, hidden: Bool = false, onSpace: Bool = true, x: CGFloat = 100) -> SwitcherWindowItem {
            SwitcherWindowItem(
                id: id,
                pid: 4242,
                windowNumber: nil,
                bundleIdentifier: "com.example.app",
                appName: "Example",
                title: id,
                frameAX: CGRect(x: x, y: 100, width: 300, height: 200),
                isMinimized: minimized,
                isHiddenApp: hidden,
                isOnActiveSpace: onSpace,
                zOrderRank: 0
            )
        }
        let items = [
            item("plain"),
            item("minimized", minimized: true, onSpace: false),
            item("hidden", hidden: true, onSpace: false),
            item("otherSpace", onSpace: false),
            item("otherDisplay", x: 3000)
        ]
        func shown(_ filter: WindowSwitcherWindowFilter) -> Set<String> {
            var config = WindowSwitcherConfig()
            config[keyPath: filter.keyPath].toggle()
            return Set(WindowEnumerator.filterAndSort(
                items: items,
                config: config,
                mruTracker: WindowMRUTracker(),
                activeDisplayBoundsAX: display,
                currentAppOnlyPID: nil,
                query: ""
            ).map(\.id))
        }
        let all = Set(items.map(\.id))
        expectEqual(shown(.minimized), all.subtracting(["minimized"]), "Minimized windows off hides minimized windows")
        expectEqual(shown(.hiddenApps), all.subtracting(["hidden"]), "Windows of hidden apps off hides hidden apps")
        expectEqual(shown(.thisSpace), ["plain", "otherDisplay"], "This Space only keeps on-screen windows of this Space")
        expectEqual(shown(.thisDisplay), all.subtracting(["otherDisplay"]), "This display only hides other displays")
    }
}
