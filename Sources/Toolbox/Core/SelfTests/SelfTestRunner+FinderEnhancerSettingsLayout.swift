import Foundation
import SwiftUI

extension SelfTestRunner {
    /// Finder Enhancer settings page: tab order and deep links, the auto-quit card and
    /// Fine-tuning summaries, wait chips and clamping, mode switching that keeps both app
    /// lists, the protected-app rule, the mouse button clash warning, and short copy.
    static func testFinderEnhancerSettingsLayout() {
        let module = ModuleRegistry.shared.finderEnhancer
        expectEqual(module.id, "finder_enhancer", "Finder Enhancer settings layout suite must target the Finder Enhancer module")

        // Tabs: General first, then Auto-Quit.
        expectEqual(
            FinderEnhancerSettingsTab.allCases,
            [.general, .autoQuit],
            "Tabs must be General then Auto-Quit"
        )
        expectEqual(
            FinderEnhancerSettingsTab.allCases.map(\.title),
            ["General", "Auto-Quit"],
            "Tab titles"
        )
        expectEqual(
            Set(FinderEnhancerSettingsTab.allCases.map(\.symbolName)).count,
            FinderEnhancerSettingsTab.allCases.count,
            "Each tab needs its own icon for the icon-only tab bar"
        )
        expectEqual(FinderEnhancerSettingsTab.tab(focusing: .shortcuts), .general, "Shortcuts link must land on the Finder keys")
        expectEqual(FinderEnhancerSettingsTab.tab(focusing: .floatingPill), nil, "Finder Enhancer owns no floating pill")
        expectEqual(
            ToolboxTabbedSettingsPage<FinderEnhancerSettingsTab, EmptyView, EmptyView>.tab(for: .shortcuts),
            .general,
            "The tabbed page must follow the tab's own focus mapping"
        )

        testFinderEnhancerAutoQuitSummaries()
        testFinderEnhancerAutoQuitDelay()
        testFinderEnhancerAutoQuitLists()
        testFinderEnhancerFineTuningAndMouse()
        testFinderEnhancerSettingsCopy(module: module)
    }

    private static func testFinderEnhancerAutoQuitSummaries() {
        let defaults = FinderEnhancerConfig()
        expectEqual(
            FinderEnhancerSettingsSummary.autoQuit(defaults),
            "Only 6 listed apps · 0.5 s wait",
            "Default auto-quit summary"
        )

        var excluded = FinderEnhancerConfig()
        excluded.autoQuitMode = .allExceptExcluded
        excluded.autoQuitExcludedBundleIDs = ["com.apple.Safari", "com.apple.Terminal"]
        excluded.autoQuitDelayMs = 1000
        expectEqual(
            FinderEnhancerSettingsSummary.autoQuit(excluded),
            "All apps except 2 · 1 s wait",
            "Exclusions summary"
        )

        var noExclusions = FinderEnhancerConfig()
        noExclusions.autoQuitMode = .allExceptExcluded
        expectEqual(FinderEnhancerSettingsSummary.appScope(noExclusions), "All apps", "No exclusions scope")

        var emptyAllowlist = FinderEnhancerConfig()
        emptyAllowlist.autoQuitAllowlistBundleIDs = []
        expectEqual(FinderEnhancerSettingsSummary.appScope(emptyAllowlist), "No apps listed", "Empty allowlist scope")

        var oneApp = FinderEnhancerConfig()
        oneApp.autoQuitAllowlistBundleIDs = ["com.apple.Preview"]
        expectEqual(FinderEnhancerSettingsSummary.appScope(oneApp), "Only 1 listed app", "Singular allowlist scope")
    }

    private static func testFinderEnhancerAutoQuitDelay() {
        expectEqual(
            FinderEnhancerAutoQuitDelay.presetsMs.map(FinderEnhancerAutoQuitDelay.label(ms:)),
            ["0.2 s", "0.5 s", "1 s", "2 s"],
            "Wait chip labels"
        )
        expectEqual(FinderEnhancerAutoQuitDelay.label(ms: 750), "0.75 s", "Custom wait label")
        expectEqual(FinderEnhancerAutoQuitDelay.label(ms: 1250), "1.25 s", "Custom wait label over a second")
        expectEqual(FinderEnhancerAutoQuitDelay.label(ms: 1500), "1.5 s", "Trailing zeros are trimmed")

        for ms in FinderEnhancerAutoQuitDelay.presetsMs {
            expect(FinderEnhancerAutoQuitDelay.range.contains(ms), "Wait preset \(ms) must be inside the config range")
        }
        expect(
            FinderEnhancerAutoQuitDelay.presetsMs.contains(FinderEnhancerConfig.defaultAutoQuitDelayMs),
            "The default wait must be one of the chips"
        )
        expectEqual(
            FinderEnhancerAutoQuitDelay.range,
            200...2000,
            "Custom wait range must match the config's clamp"
        )
        let options = FinderEnhancerAutoQuitDelay.presetsMs.map { ToolboxChipOption("\($0)", value: $0) }
        expect(ToolboxChipPicker<Int>.isCustomValue(750, options: options), "750 ms must open with Custom selected")
        expect(!ToolboxChipPicker<Int>.isCustomValue(500, options: options), "500 ms must select its chip")

        var low = FinderEnhancerConfig()
        FinderEnhancerAutoQuitDelay.set(50, in: &low)
        expectEqual(low.autoQuitDelayMs, 200, "Wait below the range clamps to 200 ms")

        var high = FinderEnhancerConfig()
        FinderEnhancerAutoQuitDelay.set(9000, in: &high)
        expectEqual(high.autoQuitDelayMs, 2000, "Wait above the range clamps to 2000 ms")

        var inside = FinderEnhancerConfig()
        FinderEnhancerAutoQuitDelay.set(850, in: &inside)
        expectEqual(inside.autoQuitDelayMs, 850, "Wait inside the range is kept")
    }

    private static func testFinderEnhancerAutoQuitLists() {
        // Each mode edits its own list, and switching modes keeps both.
        expect(AutoQuitAppMode.allowlistOnly.bundleIDsKeyPath == \FinderEnhancerConfig.autoQuitAllowlistBundleIDs, "Allowlist mode edits the allowlist")
        expect(AutoQuitAppMode.allExceptExcluded.bundleIDsKeyPath == \FinderEnhancerConfig.autoQuitExcludedBundleIDs, "Exclusion mode edits the exclusions")

        var config = FinderEnhancerConfig()
        config[keyPath: AutoQuitAppMode.allExceptExcluded.bundleIDsKeyPath] = ["com.apple.Safari"]
        config.autoQuitMode = .allExceptExcluded
        config.autoQuitMode = .allowlistOnly
        expectEqual(config.autoQuitAllowlistBundleIDs, FinderEnhancerConfig.defaultAllowlistBundleIDs, "Switching modes must keep the allowlist")
        expectEqual(config.autoQuitExcludedBundleIDs, ["com.apple.Safari"], "Switching modes must keep the exclusions")

        // Protected apps are refused with a reason, case-insensitively; normal apps pass.
        expect(FinderEnhancerAutoQuitRules.rejectReason(for: "com.apple.finder") != nil, "Finder must be refused")
        expect(FinderEnhancerAutoQuitRules.rejectReason(for: "COM.APPLE.DOCK") != nil, "Protected check must ignore case")
        if let selfID = Bundle.main.bundleIdentifier {
            expect(FinderEnhancerAutoQuitRules.rejectReason(for: selfID) != nil, "Toolbox itself must be refused")
        }
        expectEqual(FinderEnhancerAutoQuitRules.rejectReason(for: "com.apple.Preview"), nil, "Preview must be allowed")

        var list = FinderEnhancerConfig.defaultAllowlistBundleIDs
        let rejected = ToolboxBundleID.add(
            "com.apple.finder",
            to: &list,
            validateFormat: true,
            reject: FinderEnhancerAutoQuitRules.rejectReason(for:)
        )
        if case .rejected = rejected {} else {
            expect(false, "Adding Finder through the list editor must be rejected, got \(rejected)")
        }
        let duplicate = ToolboxBundleID.add(
            "COM.APPLE.PREVIEW",
            to: &list,
            validateFormat: true,
            reject: FinderEnhancerAutoQuitRules.rejectReason(for:)
        )
        expectEqual(duplicate, .duplicate("COM.APPLE.PREVIEW"), "Duplicate check must ignore case")
        expectEqual(list, FinderEnhancerConfig.defaultAllowlistBundleIDs, "Refused adds must leave the list alone")

        for mode in AutoQuitAppMode.allCases {
            expect(!FinderEnhancerAutoQuitRules.emptyMessage(for: mode).isEmpty, "Empty message for \(mode.rawValue)")
        }
    }

    private static func testFinderEnhancerFineTuningAndMouse() {
        let defaults = FinderEnhancerConfig()
        expectEqual(
            FinderEnhancerSettingsSummary.fineTuning(defaults),
            "Toast after cut · Back 3, forward 4",
            "Default Fine-tuning summary"
        )
        var noToast = FinderEnhancerConfig()
        noToast.showCutToast = false
        noToast.mouseBackButtonNumber = 5
        expectEqual(
            FinderEnhancerSettingsSummary.fineTuning(noToast),
            "No toast after cut · Back 5, forward 4",
            "Fine-tuning summary follows edits"
        )

        expectEqual(
            FinderEnhancerSettingsSummary.mouseSubtitle(defaults),
            "Buttons 3 and 4 go back and forward.",
            "Mouse row names its buttons"
        )
        var clash = FinderEnhancerConfig()
        clash.mouseForwardButtonNumber = 3
        expect(FinderEnhancerSettingsSummary.mouseButtonsClash(clash), "Same numbers must count as a clash")
        expect(!FinderEnhancerSettingsSummary.mouseButtonsClash(defaults), "Default numbers must not clash")
        expect(
            FinderEnhancerSettingsSummary.mouseSubtitle(clash).contains("Fine-tuning"),
            "A clash must point to Fine-tuning from General"
        )
    }

    private static func testFinderEnhancerSettingsCopy(module: FinderEnhancerModule) {
        let emDash = "\u{2014}"
        let allCopy = FinderEnhancerSettingsCopy.titles + FinderEnhancerSettingsCopy.subtitles + [
            FinderEnhancerAutoQuitRules.protectedNote,
            FinderEnhancerAutoQuitRules.safetyNote,
            FinderEnhancerSettingsSummary.mouseClashWarning,
            FinderEnhancerSettingsSummary.autoQuit(FinderEnhancerConfig()),
            FinderEnhancerSettingsSummary.fineTuning(FinderEnhancerConfig())
        ]
        for text in allCopy {
            expect(!text.contains(emDash), "Em dash in Finder Enhancer settings copy: \(text)")
        }
        for subtitle in FinderEnhancerSettingsCopy.subtitles {
            expect(subtitle.split(separator: " ").count <= 12, "Finder Enhancer subtitle too long: \(subtitle)")
        }
        // Sentence case: no capitalized word after the first, except key names and proper nouns.
        let allowedCapitals: Set<String> = ["⌘", "X", "V", "F2", "Finder", "Finder's", "Return", "Auto-Quit"]
        for title in FinderEnhancerSettingsCopy.titles {
            let words = title.split(separator: " ").dropFirst()
            for word in words {
                guard let first = word.first, first.isUppercase else { continue }
                expect(allowedCapitals.contains(String(word)), "Title not in sentence case: \(title)")
            }
        }
        expect(module.tagline.split(separator: " ").count <= 10, "Finder Enhancer tagline must fit on one line: \(module.tagline)")
        expect(module.aboutSummary.contains("mouse back/forward"), "About must keep the mouse buttons the tagline dropped")
    }
}
