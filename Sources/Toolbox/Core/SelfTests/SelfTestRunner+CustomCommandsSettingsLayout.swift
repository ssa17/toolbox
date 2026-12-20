import Foundation

extension SelfTestRunner {
    /// Custom Commands settings page: row detail per kind, the Add menu and template
    /// insertion, the builder draft, the one-editor-at-a-time state, the last-output summary,
    /// Fine-tuning, and the recorder source IDs the conflict check relies on.
    static func testCustomCommandsSettingsLayout() {
        testCustomCommandsRowDetail()
        testCustomCommandsEnabledCount()
        testCustomCommandsTemplateInsertion()
        testCustomCommandsDraftRules()
        testCustomCommandsEditorState()
        testCustomCommandsDuplicateAndDelete()
        testCustomCommandsLastOutputSummary()
        testCustomCommandsLastRunOnModule()
        testCustomCommandsFineTuningAndIDs()
    }

    private static func customCommand(
        _ kind: CustomCommandKind,
        payload: String,
        name: String = "Sample",
        enabled: Bool = true
    ) -> CustomCommand {
        CustomCommand(name: name, enabled: enabled, shortcut: .none, kind: kind, payload: payload)
    }

    private static func testCustomCommandsRowDetail() {
        typealias S = CustomCommandsSettingsSummary
        expectEqual(S.rowDetail(customCommand(.shell, payload: "make build")), "Shell · make build", "Shell row shows the command")
        expectEqual(
            S.rowDetail(customCommand(.shell, payload: "echo one\necho two")),
            "Shell · echo one echo two",
            "Multi-line shell commands read on one line"
        )
        expectEqual(
            S.rowDetail(customCommand(.openApp, payload: "/System/Applications/Utilities/Terminal.app")),
            "App · Terminal",
            "Open app rows show the app's name, not its path"
        )
        expectEqual(
            S.rowDetail(customCommand(.openURL, payload: "https://jira.example.com/")),
            "Link · jira.example.com",
            "Link rows drop the scheme and trailing slash"
        )
        expectEqual(
            S.rowDetail(customCommand(.openURL, payload: "http://localhost:3000/dash")),
            "Link · localhost:3000/dash",
            "Plain http links drop the scheme too"
        )
        expectEqual(S.rowDetail(customCommand(.pasteText, payload: "Best regards,")), "Snippet · Best regards,", "Snippet row shows the text")
        expectEqual(S.rowDetail(customCommand(.shell, payload: "   ")), "Shell · Not set", "Empty payload says so")

        expectEqual(S.displayTitle(customCommand(.shell, payload: "x", name: "  ")), "Untitled command", "Blank names get a sentence-case fallback")
        expectEqual(S.displayTitle(customCommand(.shell, payload: "x", name: " Build ")), "Build", "Names are trimmed")

        for kind in CustomCommandKind.allCases {
            let label = S.kindLabel(kind)
            expect(!label.isEmpty && !label.contains("—"), "Kind label for \(kind.rawValue) is short copy")
            expect(!S.kindSymbol(kind).isEmpty, "Kind \(kind.rawValue) has a symbol")
        }
        expectEqual(
            CustomCommandKind.allCases.map(S.kindLabel),
            ["Shell", "Open app", "Open URL", "Text snippet"],
            "Kind segmented labels in sentence case, in config order"
        )
    }

    private static func testCustomCommandsEnabledCount() {
        typealias S = CustomCommandsSettingsSummary
        expectEqual(S.enabledCount([]), nil, "No count without commands")
        let commands = [
            customCommand(.shell, payload: "a"),
            customCommand(.shell, payload: "b", enabled: false),
            customCommand(.openURL, payload: "https://x.y"),
            customCommand(.pasteText, payload: "c")
        ]
        expectEqual(S.enabledCount(commands), "3 of 4 on", "Count of enabled commands")
        expectEqual(S.enabledCount(CustomCommand.defaults), "0 of 3 on", "Default commands start off")
    }

    private static func testCustomCommandsTemplateInsertion() {
        let templates = CustomCommandTemplate.all
        expectEqual(templates.count, 6, "Six templates, as before")
        expectEqual(
            CustomCommandsSettingsSummary.addMenuTitles(),
            ["Blank command", "Copy Local IP", "Copy ISO Timestamp", "Open Downloads", "Open Activity Monitor", "Open GitHub", "Email Sign-off"],
            "Add menu: Blank first, then the templates"
        )
        expectEqual(Set(templates.map(\.kind)), Set(CustomCommandKind.allCases), "Templates cover every kind")

        // A template fills the builder but keeps the toast choice.
        let ui = CustomCommandsSettingsUIState()
        ui.draft.showNotification = false
        let github = templates.first { $0.name == "Open GitHub" }!
        ui.startNewCommand(from: github)
        expectEqual(ui.editor, .newCommand, "Picking a template opens the builder")
        expectEqual(ui.draft.name, "Open GitHub", "Template name")
        expectEqual(ui.draft.kind, .openURL, "Template kind")
        expectEqual(ui.draft.payload, "https://github.com", "Template payload")
        expectEqual(ui.draft.shortcut, github.shortcut, "Template shortcut")
        expect(!ui.draft.showNotification, "Template keeps the toast choice")

        var commands: [CustomCommand] = []
        expect(ui.addDraft(to: &commands), "A template draft can be added")
        expectEqual(commands.count, 1, "Template inserted once")
        expectEqual(commands.first?.name, "Open GitHub", "Inserted command name")
        expectEqual(commands.first?.kind, .openURL, "Inserted command kind")
        expectEqual(commands.first?.payload, "https://github.com", "Inserted command payload")
        expectEqual(commands.first?.shortcut, github.shortcut, "Inserted command shortcut")
        expectEqual(commands.first?.enabled, true, "New commands start on")
        expectEqual(commands.first?.showNotification, false, "Inserted command keeps the toast choice")
        expectEqual(ui.editor, .none, "Adding closes the builder")
        expectEqual(ui.draft, CustomCommandDraft(), "Adding resets the builder")

        // Blank resets a half-filled draft.
        let blank = CustomCommandsSettingsUIState()
        blank.draft.name = "Leftover"
        blank.draft.kind = .pasteText
        blank.startNewCommand(from: nil)
        expectEqual(blank.draft, CustomCommandDraft(), "Blank starts from an empty draft")
        expectEqual(blank.draft.shortcut, CustomCommandDraft.defaultShortcut, "Blank keeps the default ⌃⌥⌘R shortcut")
        expect(blank.draft.showNotification, "Blank drafts show a toast by default")
    }

    private static func testCustomCommandsDraftRules() {
        var draft = CustomCommandDraft()
        expect(!draft.canAdd && !draft.canTest, "Empty draft can't be added or tested")
        expectEqual(draft.missingFieldsHint, "Enter a name and a command.", "Hint names both missing fields")
        expectEqual(draft.makeCommand(), nil, "No command from an empty draft")

        draft.payload = "  open ~/Projects  "
        expect(draft.canTest && !draft.canAdd, "Payload alone can be tested, not added")
        expectEqual(draft.missingFieldsHint, "Enter a name.", "Hint asks for the name")
        expectEqual(draft.makeTestCommand()?.name, "Test", "Unnamed test runs are called Test")
        expectEqual(draft.makeTestCommand()?.payload, "open ~/Projects", "Test runs a trimmed payload")

        draft.name = "  Projects "
        draft.payload = ""
        draft.kind = .openApp
        expectEqual(draft.missingFieldsHint, "Enter an app.", "Hint follows the kind")
        draft.kind = .openURL
        expectEqual(draft.missingFieldsHint, "Enter a URL.", "URL hint")

        draft.payload = " https://example.com "
        expect(draft.canAdd, "Name and payload can be added")
        expectEqual(draft.missingFieldsHint, nil, "No hint once complete")
        let saved = draft.makeCommand()
        expectEqual(saved?.name, "Projects", "Saved name is trimmed")
        expectEqual(saved?.payload, "https://example.com", "Saved payload is trimmed")

        for kind in CustomCommandKind.allCases {
            var d = CustomCommandDraft()
            d.kind = kind
            let hint = d.missingFieldsHint ?? ""
            expect(!hint.contains("—") && hint.split(separator: " ").count <= 10, "Builder hint for \(kind.rawValue) stays short")
        }
    }

    private static func testCustomCommandsEditorState() {
        let ui = CustomCommandsSettingsUIState()
        expectEqual(ui.editor, .none, "Nothing open by default")

        ui.toggleRow("a")
        expectEqual(ui.editor, .command(id: "a"), "Clicking a row opens it")
        expect(ui.editor.isEditing(commandID: "a") && !ui.editor.isEditing(commandID: "b"), "Only that row is open")

        ui.toggleRow("b")
        expectEqual(ui.editor, .command(id: "b"), "Opening another row closes the first")

        ui.toggleRow("b")
        expectEqual(ui.editor, .none, "Clicking the open row closes it")

        ui.toggleRow("a")
        ui.startNewCommand(from: nil)
        expectEqual(ui.editor, .newCommand, "The builder replaces an open row")

        ui.draft.name = "Kept"
        ui.toggleRow("a")
        expectEqual(ui.editor, .command(id: "a"), "Opening a row closes the builder")
        expectEqual(ui.draft.name, "Kept", "Closing the builder keeps what was typed")

        ui.cancelNewCommand()
        expectEqual(ui.editor, .command(id: "a"), "Cancel only closes the builder")

        ui.startNewCommand(from: nil)
        ui.cancelNewCommand()
        expectEqual(ui.editor, .none, "Cancel closes the builder")

        let preset = CustomCommandsSettingsUIState(editor: .command(id: "x"), showLastOutput: true, showFineTuning: true)
        expect(preset.editor == .command(id: "x") && preset.showLastOutput && preset.showFineTuning, "Snapshot init opens what it is asked to")
    }

    private static func testCustomCommandsDuplicateAndDelete() {
        let ui = CustomCommandsSettingsUIState()
        var original = customCommand(.shell, payload: "make", name: "Build")
        original.shortcut = ShortcutSpec(key: "b", modifiers: [.control, .option, .command])
        original.showNotification = true
        var commands = [original]

        ui.duplicate(original, in: &commands)
        expectEqual(commands.count, 2, "Duplicate appends a copy")
        let copy = commands[1]
        expect(copy.id != original.id, "Copy gets its own ID")
        expectEqual(copy.name, "Build Copy", "Copy name")
        expect(!copy.enabled, "Copy starts off")
        expect(copy.shortcut.isEmpty, "Copy has no shortcut, so it can't clash")
        expect(copy.kind == original.kind && copy.payload == original.payload, "Copy keeps kind and payload")
        expectEqual(copy.showNotification, true, "Copy keeps the toast choice")
        expectEqual(ui.editor, .command(id: copy.id), "The copy opens for editing")

        ui.delete(copy.id, from: &commands)
        expectEqual(commands.map(\.id), [original.id], "Delete removes only that command")
        expectEqual(ui.editor, .none, "Deleting the open command closes the editor")

        ui.toggleRow(original.id)
        ui.delete("missing", from: &commands)
        expectEqual(ui.editor, .command(id: original.id), "Deleting another command leaves the open row open")
        expectEqual(commands.count, 1, "Unknown IDs change nothing")
    }

    private static func testCustomCommandsLastOutputSummary() {
        typealias S = CustomCommandsSettingsSummary
        let now = Date(timeIntervalSince1970: 1_000_000)
        let ok = CustomCommandRun(commandName: "Build project", output: "ok", exitCode: 0, finishedAt: now.addingTimeInterval(-125))
        expectEqual(S.lastOutput(ok, now: now), "Build project · Done · 2 min ago", "Success summary")
        let failed = CustomCommandRun(commandName: "Deploy", output: "boom", exitCode: 2, finishedAt: now.addingTimeInterval(-5))
        expectEqual(S.lastOutput(failed, now: now), "Deploy · Failed (exit 2) · just now", "Shell failure shows the exit code")
        let badURL = CustomCommandRun(commandName: " ", output: "Invalid URL: x", succeeded: false, finishedAt: now.addingTimeInterval(-7_300))
        expectEqual(S.lastOutput(badURL, now: now), "Untitled command · Failed · 2 h ago", "Non-shell failure, unnamed")
        let app = CustomCommandRun(commandName: "Open Terminal", output: "Opened Terminal.app", finishedAt: now.addingTimeInterval(-3 * 86_400))
        expect(app.succeeded && app.exitCode == nil, "App runs succeed without an exit code")
        expectEqual(S.lastOutput(app, now: now), "Open Terminal · Done · 3 d ago", "Days ago")
        expectEqual(S.relativeAge(of: now.addingTimeInterval(10), now: now), "just now", "Clock skew never reads negative")
    }

    private static func testCustomCommandsLastRunOnModule() {
        let module = CustomCommandsModule()
        expectEqual(module.lastOutput, nil, "No output before any run")
        let run = CustomCommandRun(commandName: "Build", output: "done", exitCode: 0)
        module.replaceLastRun(run)
        expectEqual(module.lastRun, run, "Last run is kept")
        expectEqual(module.lastOutput, "done", "lastOutput mirrors the last run")
        module.clearLastOutput()
        expectEqual(module.lastRun, nil, "Clear forgets the last run")
        expectEqual(module.lastOutput, nil, "Clear empties the output")
    }

    private static func testCustomCommandsFineTuningAndIDs() {
        typealias S = CustomCommandsSettingsSummary
        expectEqual(S.fineTuning(showInMenuBar: true), "Shown in the menu bar.", "Fine-tuning summary on")
        expectEqual(S.fineTuning(showInMenuBar: false), "Hidden from the menu bar.", "Fine-tuning summary off")
        expectEqual(S.menuBarCommandLimit, 4, "Menu bar lists up to four commands")

        // Saved rows pass this as sourceID and registrationKey; it must match the module's
        // hot key names or conflicts and registration errors would point at nothing.
        expectEqual(S.sourceID(for: "copy-local-ip"), "custom_command.copy-local-ip", "Row source ID matches the hot key name")
        expectEqual(CustomCommandDraft.defaultShortcut, ShortcutSpec(key: "r", modifiers: [.control, .option, .command]), "Builder default shortcut unchanged")

        let module = ModuleRegistry.shared.customCommands
        expectEqual(module.id, "custom_commands", "Suite targets the Custom Commands module")
        expectEqual(module.tagline, "Bind global shortcuts to shell scripts, apps, URLs, or text snippets.", "Tagline stays (plan §6)")
    }
}
