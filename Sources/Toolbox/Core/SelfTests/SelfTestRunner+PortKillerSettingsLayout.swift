import Foundation

extension SelfTestRunner {
    /// Port Killer settings page: tab order and deep links, the polling flag following the
    /// Ports tab, popover size presets, favorites editing, and the one-line summaries.
    static func testPortKillerSettingsLayout() {
        testPortKillerTabsAndFocus()
        testPortKillerPollingFollowsTab()
        testPortKillerSizePresets()
        testPortKillerFavoritesEditing()
        testPortKillerSummaries()
        testPortKillerTaglineCopy()
    }

    private static func testPortKillerTabsAndFocus() {
        expectEqual(PortKillerSettingsTab.allCases, [.general, .ports], "Tabs: General first, then Ports")
        expectEqual(PortKillerSettingsTab.allCases.map(\.title), ["General", "Ports"], "Tab titles in sentence case")
        expectEqual(PortKillerSettingsTab.tab(focusing: .shortcuts), .general, "Shortcut deep link lands on General")
        expectEqual(PortKillerSettingsTab.tab(focusing: .floatingPill), nil, "Port Killer has no floating pill anchor")
        expect(PortKillerSettingsTab.ports.showsLivePorts, "Ports tab shows the live list")
        expect(!PortKillerSettingsTab.general.showsLivePorts, "General has no live list")

        let state = PortKillerSettingsUIState()
        expectEqual(state.selectedTab, .general, "Page opens on General")
        expect(!state.showFineTuning, "Fine-tuning starts collapsed")
        let snapshot = PortKillerSettingsUIState(selectedTab: .ports, showFineTuning: true)
        expect(snapshot.selectedTab == .ports && snapshot.showFineTuning, "Snapshot init opens a tab and Fine-tuning")
        expectEqual(PortKillerSettingsView.defaultShortcut, PortKillerConfig().shortcut, "Recorder reset matches the config default")
    }

    private static func testPortKillerPollingFollowsTab() {
        expect(!PortKillerLiveListPolling.shouldPoll(tab: .general, isPageVisible: true), "General never polls")
        expect(PortKillerLiveListPolling.shouldPoll(tab: .ports, isPageVisible: true), "Ports polls while on screen")
        expect(!PortKillerLiveListPolling.shouldPoll(tab: .ports, isPageVisible: false), "Nothing polls off screen")

        // Page opens on General: no polling until the Ports tab shows.
        var calls: [Bool] = []
        let fromGeneral = PortKillerLiveListPolling(selectedTab: .general) { calls.append($0) }
        fromGeneral.pageAppeared(tab: .general)
        expectEqual(calls, [], "Opening on General does not start polling")
        fromGeneral.tabChanged(to: .ports)
        expectEqual(calls, [true], "Switching to Ports starts polling")
        fromGeneral.tabChanged(to: .ports)
        expectEqual(calls, [true], "Re-selecting Ports does not restart polling")
        fromGeneral.tabChanged(to: .general)
        expectEqual(calls, [true, false], "Leaving Ports stops polling")
        fromGeneral.pageDisappeared()
        expectEqual(calls, [true, false], "Leaving the page from General changes nothing")

        // Page opens on Ports (deep link or snapshot), then the page goes away.
        var portsCalls: [Bool] = []
        let fromPorts = PortKillerLiveListPolling(selectedTab: .ports) { portsCalls.append($0) }
        expect(!fromPorts.isPolling, "Nothing polls before the page appears")
        fromPorts.pageAppeared(tab: .ports)
        expectEqual(portsCalls, [true], "Opening on Ports starts polling")
        fromPorts.pageDisappeared()
        expectEqual(portsCalls, [true, false], "Leaving the page stops polling")
        expect(!fromPorts.isPolling && !fromPorts.isPageVisible, "State is off after leaving")
        fromPorts.tabChanged(to: .general)
        fromPorts.tabChanged(to: .ports)
        expectEqual(portsCalls, [true, false], "Tab changes off screen never start polling")

        // The UI state forwards to the module hook it was given.
        var forwarded: [Bool] = []
        let state = PortKillerSettingsUIState(selectedTab: .general) { forwarded.append($0) }
        state.polling.pageAppeared(tab: .ports)
        state.polling.pageDisappeared()
        expectEqual(forwarded, [true, false], "UI state forwards polling changes to the module hook")
    }

    private static func testPortKillerSizePresets() {
        typealias P = PortKillerPopoverSizePreset
        expectEqual(P.allCases.map(\.rawValue), ["Compact", "Default", "Large", "Custom"], "Size chips in order")
        expectEqual(P.matching(width: 480, height: 500), .standard, "Config default is the Default preset")
        let defaults = PortKillerConfig()
        expectEqual(P.matching(width: defaults.popoverWidth, height: defaults.popoverHeight), .standard, "Default config maps to Default")
        expectEqual(P.matching(width: 400, height: 400), .compact, "Compact preset")
        expectEqual(P.matching(width: 580, height: 620), .large, "Large preset")
        expectEqual(P.matching(width: 500, height: 500), .custom, "Anything else is Custom")
        expect(P.custom.dimensions == nil, "Custom has no fixed size")
        for preset in P.allCases {
            guard let dims = preset.dimensions else { continue }
            expect(P.widthRange.contains(dims.width), "\(preset.rawValue) width stays in the custom range")
            expect(P.heightRange.contains(dims.height), "\(preset.rawValue) height stays in the custom range")
            expectEqual(dims.width % P.step, 0, "\(preset.rawValue) width lands on a stepper step")
        }
        expectEqual(P.widthRange, 360...760, "Width range kept from the old steppers")
        expectEqual(P.heightRange, 300...780, "Height range kept from the old steppers")

        expectEqual(PortKillerRefreshInterval.presets, [3, 5, 10, 0], "Refresh chips kept from the old control")
        expect(PortKillerRefreshInterval.presets.contains(defaults.refreshIntervalSeconds), "Default interval is a chip")
        expectEqual(PortKillerRefreshInterval.label(for: 0), "Manual", "0 reads as Manual")
        expectEqual(PortKillerRefreshInterval.label(for: 5), "5s", "Seconds label")
    }

    private static func testPortKillerFavoritesEditing() {
        typealias F = PortKillerFavoritePorts
        let favorites = [3000, 5173, 8000, 8080]
        expectEqual(F.suggestions(favorites: favorites), [3001, 4000, 5000, 5432, 6379, 8888], "Suggestions skip pinned ports, in order")
        expectEqual(F.suggestions(favorites: F.commonDevPorts), [], "No suggestions once every common port is pinned")

        expectEqual(F.parse(" 9229 "), 9229, "Whitespace is trimmed")
        expectEqual(F.parse("0"), nil, "Port 0 is refused")
        expectEqual(F.parse("65536"), nil, "Ports above 65535 are refused")
        expectEqual(F.parse("abc"), nil, "Letters are refused")

        expect(F.canAdd("9229", favorites: favorites), "A new port can be added")
        expect(!F.canAdd("3000", favorites: favorites), "A pinned port can't be added twice")
        expect(!F.canAdd("", favorites: favorites), "Empty field can't add")

        expectEqual(F.validationError("", favorites: favorites), nil, "No error while empty")
        expectEqual(F.validationError("9229", favorites: favorites), nil, "No error for a valid new port")
        expectEqual(F.validationError("99999", favorites: favorites), "Enter a port from 1 to 65535.", "Range error")
        expectEqual(F.validationError("3000", favorites: favorites), "Port 3000 is already a favorite.", "Duplicate error")

        expectEqual(F.adding(9229, to: favorites), [3000, 5173, 8000, 8080, 9229], "Added ports stay sorted")
        expectEqual(F.adding(1234, to: [8080, 3000]), [1234, 3000, 8080], "Adding sorts the whole list")
        expectEqual(F.adding(3000, to: favorites), favorites, "Adding a pinned port changes nothing")
    }

    private static func testPortKillerSummaries() {
        typealias S = PortKillerSettingsSummary
        var on = PortKillerConfig()
        on.enabled = true
        let off = PortKillerConfig()
        var empty = PortKillerConfig()
        empty.enabled = true
        empty.shortcut = ShortcutSpec(key: "", modifiers: [])

        expectEqual(S.shortcutStatus(on), "Opens Port Killer from any app.", "Shortcut on")
        expectEqual(S.shortcutStatus(off), "Off. The button still works.", "Shortcut off (the default)")
        expect(empty.shortcut.isEmpty, "Test setup: an empty shortcut")
        expectEqual(S.shortcutStatus(empty), "No keys set. The button still works.", "No keys recorded")

        expectEqual(S.signalTitle(.sigterm), "Graceful stop", "Signal title, SIGTERM")
        expectEqual(S.signalTitle(.sigkill), "Force kill", "Signal title, SIGKILL")

        expectEqual(S.favorites(off), "3000 · 5173 · 8000 · 8080", "Default favorites summary")
        var many = PortKillerConfig()
        many.favoritePorts = [3000, 3001, 4000, 5000, 5173, 8080]
        expectEqual(S.favorites(many), "3000 · 3001 · 4000 · 5000 +2", "Long lists end with +n")
        var none = PortKillerConfig()
        none.favoritePorts = []
        expectEqual(S.favorites(none), "No favorites yet", "Empty favorites")

        expectEqual(S.fineTuning(off), "System processes hidden · Every 5s · Default size", "Fine-tuning summary, defaults")
        var tuned = PortKillerConfig()
        tuned.hideSystemProcesses = false
        tuned.refreshIntervalSeconds = 0
        tuned.popoverWidth = 600
        expectEqual(S.fineTuning(tuned), "System processes shown · Manual refresh · Custom size", "Fine-tuning summary, changed")

        expectEqual(S.liveListSubtitle(on), "Updates every 5s while this tab is open.", "Polling subtitle")
        expectEqual(S.liveListSubtitle(off), "Updates when you open this tab or press Refresh.", "Shortcut off: no timer runs")
        var manual = on
        manual.refreshIntervalSeconds = 0
        expectEqual(S.liveListSubtitle(manual), "Updates when you press Refresh.", "Manual refresh subtitle")

        expectEqual(S.portCount(visible: 1, total: 1, isFiltered: false), "1 port", "Singular count")
        expectEqual(S.portCount(visible: 4, total: 4, isFiltered: false), "4 ports", "Plural count")
        expectEqual(S.portCount(visible: 2, total: 6, isFiltered: true), "2 of 6 ports", "Filtered count")

        let texts = [S.shortcutStatus(on), S.shortcutStatus(off), S.shortcutStatus(empty),
                     S.signalCaption(.sigterm), S.signalCaption(.sigkill),
                     S.liveListSubtitle(on), S.liveListSubtitle(off), S.liveListSubtitle(manual)]
        for text in texts {
            expect(!text.contains("\u{2014}"), "No em dash: \(text)")
            expect(text.split(separator: " ").count <= 12, "Stays short: \(text)")
        }
    }

    private static func testPortKillerTaglineCopy() {
        let module = ModuleRegistry.shared.portKiller
        expectEqual(module.id, "port_killer", "Suite targets the Port Killer module")
        expectEqual(module.tagline, "See which ports are busy and stop stuck servers.", "Short one-line tagline")
        let about = module.aboutSummary.lowercased()
        for detail in ["tcp", "root", "administrator", "force"] {
            expect(about.contains(detail), "About keeps what the short tagline dropped: \(detail)")
        }
    }
}
