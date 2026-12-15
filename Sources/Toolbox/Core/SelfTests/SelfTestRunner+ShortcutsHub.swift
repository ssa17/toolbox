import Foundation

extension SelfTestRunner {
    private static let hubChord: [KeyModifier] = [.control, .option, .command]

    /// A fresh config has nothing "changed", so the Reset button and Changed filter start empty.
    static func testShortcutDefaultsReportNothingChanged() {
        let cfg = ToolboxConfig()
        let changed = ShortcutCatalog.changedDescriptors(in: cfg).map(\.id)
        expect(changed.isEmpty, "A default config must report no changed shortcuts (got: \(changed))")
        expectEqual(
            ShortcutsHubResetRequest.make(scope: .all, config: cfg),
            nil,
            "Nothing to reset in a default config"
        )
    }

    /// Reset All puts built-in shortcuts back and keeps the ones on the user's own commands, profiles, and zones.
    static func testShortcutResetKeepsUserCreatedShortcuts() {
        var cfg = ToolboxConfig()
        let ownCommand = CustomCommand(
            id: "selftest-own-command",
            name: "My Command",
            shortcut: ShortcutSpec(key: "y", modifiers: hubChord),
            kind: .shell,
            payload: "true"
        )
        cfg.customCommands.commands.append(ownCommand)
        let ownProfile = WorkspaceProfile(
            id: "selftest-own-profile",
            name: "Desk",
            shortcut: ShortcutSpec(key: "u", modifiers: hubChord)
        )
        cfg.windowSnapper.profiles.append(ownProfile)

        cfg.portKiller.shortcut = ShortcutSpec(key: "j", modifiers: hubChord)
        guard let builtInIndex = cfg.customCommands.commands.firstIndex(where: { $0.id == "open-terminal" }) else {
            expect(false, "Default config must include the built-in Open Terminal command")
            return
        }
        cfg.customCommands.commands[builtInIndex].shortcut = ShortcutSpec(key: "g", modifiers: hubChord)

        let changedIDs = Set(ShortcutCatalog.changedDescriptors(in: cfg).map(\.id))
        expectEqual(
            changedIDs,
            ["port_killer", "custom_command.open-terminal"],
            "Only built-in shortcuts that differ from their defaults count as changed"
        )

        let request = ShortcutsHubResetRequest.make(scope: .all, config: cfg)
        expectEqual(request?.count, 2, "Reset All must offer the 2 changed shortcuts")
        expectEqual(request?.title, "Reset 2 Shortcuts?", "Reset All title")
        expect(request?.keepsOwnShortcuts == true, "Reset All must say the user's own shortcuts stay")

        let resetCount = ShortcutCatalog.resetShortcutsToDefaults(in: &cfg)
        expectEqual(resetCount, 2, "resetShortcutsToDefaults must report how many it reset")
        expectEqual(cfg.portKiller.shortcut, PortKillerConfig().shortcut, "Port Killer goes back to its default")
        expectEqual(
            cfg.customCommands.commands.first(where: { $0.id == "open-terminal" })?.shortcut,
            CustomCommand.defaults.first(where: { $0.id == "open-terminal" })?.shortcut,
            "A built-in custom command goes back to its default"
        )
        expectEqual(
            cfg.customCommands.commands.first(where: { $0.id == ownCommand.id })?.shortcut,
            ownCommand.shortcut,
            "A user-created command keeps its shortcut"
        )
        expectEqual(
            cfg.windowSnapper.profiles.first(where: { $0.id == ownProfile.id })?.shortcut,
            ownProfile.shortcut,
            "A user-created snap profile keeps its shortcut"
        )
        expect(ShortcutCatalog.changedDescriptors(in: cfg).isEmpty, "Nothing is changed after Reset All")
    }

    /// Resetting one feature leaves every other feature's changes alone.
    static func testShortcutResetOneFeature() {
        var cfg = ToolboxConfig()
        cfg.portKiller.shortcut = ShortcutSpec(key: "j", modifiers: hubChord)
        cfg.clipboard.shortcut = ShortcutSpec(key: "b", modifiers: hubChord)

        let request = ShortcutsHubResetRequest.make(
            scope: .feature(moduleID: "port_killer", name: "Port Killer"),
            config: cfg
        )
        expectEqual(request?.count, 1, "Port Killer has one changed shortcut")
        expectEqual(request?.title, "Reset Port Killer Shortcuts?", "Per-feature reset title")
        expectEqual(request?.message, "1 shortcut goes back to its default.", "Per-feature reset message")
        expect(
            ShortcutsHubResetRequest.make(scope: .feature(moduleID: "screen_ocr", name: "Screen OCR"), config: cfg) == nil,
            "An unchanged feature has nothing to reset"
        )

        let resetCount = ShortcutCatalog.resetShortcutsToDefaults(inModule: "port_killer", in: &cfg)
        expectEqual(resetCount, 1, "Only Port Killer is reset")
        expectEqual(cfg.portKiller.shortcut, PortKillerConfig().shortcut, "Port Killer goes back to its default")
        expectEqual(cfg.clipboard.shortcut, ShortcutSpec(key: "b", modifiers: hubChord), "Clipboard keeps its change")
    }

    /// Features that are off start collapsed; the user's own choice wins and is remembered.
    static func testShortcutsHubCollapseDefaultsAndMemory() {
        expect(
            ShortcutsHubCollapse.isCollapsed(moduleID: "a", isFeatureOn: false, choices: [:]),
            "A feature that is off starts collapsed"
        )
        expect(
            !ShortcutsHubCollapse.isCollapsed(moduleID: "a", isFeatureOn: true, choices: [:]),
            "A feature that is on starts expanded"
        )
        expect(
            !ShortcutsHubCollapse.isCollapsed(moduleID: "a", isFeatureOn: false, choices: ["a": false]),
            "An expanded choice beats the off default"
        )
        expect(
            ShortcutsHubCollapse.isCollapsed(moduleID: "a", isFeatureOn: true, choices: ["a": true]),
            "A collapsed choice beats the on default"
        )

        let suiteName = "selftest.shortcutsHub.\(UUID().uuidString)"
        guard let store = UserDefaults(suiteName: suiteName) else {
            expect(false, "Could not create a scratch UserDefaults suite")
            return
        }
        defer { store.removePersistentDomain(forName: suiteName) }

        let first = ShortcutsHubUIState(store: store)
        first.setCollapsed(false, moduleIDs: ["window_snapper"])
        first.setCollapsed(true, moduleIDs: ["clipboard"])
        let reopened = ShortcutsHubUIState(store: store)
        expectEqual(
            reopened.collapseChoices,
            ["window_snapper": false, "clipboard": true],
            "Collapse choices are remembered across visits"
        )
        expect(reopened.isCollapsed(moduleID: "clipboard", isFeatureOn: true), "Remembered collapse applies")

        reopened.filter = .changed
        expect(!reopened.isCollapsed(moduleID: "clipboard", isFeatureOn: true), "A filter shows every matching row")
        reopened.filter = .all
        reopened.searchQuery = "clip"
        expect(!reopened.isCollapsed(moduleID: "clipboard", isFeatureOn: true), "A search shows every matching row")

        let unsaved = ShortcutsHubUIState(store: nil)
        unsaved.setCollapsed(true, moduleIDs: ["clipboard"])
        expectEqual(ShortcutsHubUIState(store: nil).collapseChoices, [:], "Without a store nothing is saved")
    }
}
