import Foundation

/// The most recent command run, shown in the settings page's "Last output" card.
struct CustomCommandRun: Equatable, Sendable {
    let commandName: String
    let output: String
    /// Shell exit code; nil for app, URL and snippet commands.
    let exitCode: Int32?
    let succeeded: Bool
    let finishedAt: Date

    init(
        commandName: String,
        output: String,
        exitCode: Int32? = nil,
        succeeded: Bool? = nil,
        finishedAt: Date = Date()
    ) {
        self.commandName = commandName
        self.output = output
        self.exitCode = exitCode
        self.succeeded = succeeded ?? (exitCode.map { $0 == 0 } ?? true)
        self.finishedAt = finishedAt
    }
}

/// Which editor is open on the page. Only one at a time: the new-command builder or one row.
enum CustomCommandsEditor: Equatable {
    case none
    case newCommand
    case command(id: String)

    func isEditing(commandID: String) -> Bool {
        self == .command(id: commandID)
    }

    /// Clicking a row opens it, or closes it when it is already open.
    func togglingRow(_ commandID: String) -> CustomCommandsEditor {
        isEditing(commandID: commandID) ? .none : .command(id: commandID)
    }
}

/// A ready-made command offered in the "Add" menu.
struct CustomCommandTemplate: Equatable {
    let name: String
    let kind: CustomCommandKind
    let payload: String
    let shortcut: ShortcutSpec

    static let all: [CustomCommandTemplate] = [
        CustomCommandTemplate(
            name: "Copy Local IP",
            kind: .shell,
            payload: "(ipconfig getifaddr en0 || ipconfig getifaddr en1) | tr -d '\\n' | pbcopy",
            shortcut: ShortcutSpec(key: "n", modifiers: [.control, .option, .command])
        ),
        CustomCommandTemplate(
            name: "Copy ISO Timestamp",
            kind: .shell,
            payload: "date -u +\"%Y-%m-%dT%H:%M:%SZ\" | tr -d '\\n' | pbcopy",
            shortcut: ShortcutSpec(key: "d", modifiers: [.control, .option, .command])
        ),
        CustomCommandTemplate(
            name: "Open Downloads",
            kind: .shell,
            payload: "open ~/Downloads",
            shortcut: ShortcutSpec(key: "l", modifiers: [.control, .option, .command])
        ),
        CustomCommandTemplate(
            name: "Open Activity Monitor",
            kind: .openApp,
            payload: "/System/Applications/Utilities/Activity Monitor.app",
            shortcut: ShortcutSpec(key: "a", modifiers: [.control, .option, .command])
        ),
        CustomCommandTemplate(
            name: "Open GitHub",
            kind: .openURL,
            payload: "https://github.com",
            shortcut: ShortcutSpec(key: "g", modifiers: [.control, .option, .command])
        ),
        CustomCommandTemplate(
            name: "Email Sign-off",
            kind: .pasteText,
            payload: "Best regards,",
            shortcut: ShortcutSpec(key: "e", modifiers: [.control, .option, .command])
        )
    ]
}

/// Fields of the new-command builder before "Add Command" saves them.
struct CustomCommandDraft: Equatable {
    static let defaultShortcut = ShortcutSpec(key: "r", modifiers: [.control, .option, .command])

    var name = ""
    var kind: CustomCommandKind = .shell
    var payload = ""
    var shortcut = CustomCommandDraft.defaultShortcut
    var showNotification = true

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedPayload: String { payload.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canAdd: Bool { !trimmedName.isEmpty && !trimmedPayload.isEmpty }
    var canTest: Bool { !trimmedPayload.isEmpty }

    /// Fills name, kind, payload and shortcut from a template; the toast choice stays.
    mutating func apply(_ template: CustomCommandTemplate) {
        name = template.name
        kind = template.kind
        payload = template.payload
        shortcut = template.shortcut
    }

    /// The saved command, or nil while the name or payload is empty.
    func makeCommand() -> CustomCommand? {
        guard canAdd else { return nil }
        return CustomCommand(
            name: trimmedName,
            enabled: true,
            shortcut: shortcut,
            kind: kind,
            payload: trimmedPayload,
            showNotification: showNotification
        )
    }

    /// A throwaway command for "Test", or nil while the payload is empty.
    func makeTestCommand() -> CustomCommand? {
        guard canTest else { return nil }
        return CustomCommand(
            name: trimmedName.isEmpty ? "Test" : name,
            enabled: true,
            shortcut: shortcut,
            kind: kind,
            payload: trimmedPayload,
            showNotification: showNotification
        )
    }

    /// One line under the builder saying what is still missing, or nil when it can be added.
    var missingFieldsHint: String? {
        let noun = CustomCommandsSettingsSummary.payloadNoun(kind)
        switch (trimmedName.isEmpty, trimmedPayload.isEmpty) {
        case (true, true): return "Enter a name and \(noun)."
        case (true, false): return "Enter a name."
        case (false, true): return "Enter \(noun)."
        case (false, false): return nil
        }
    }
}

/// One-line texts for the Custom Commands settings page (G10: summaries live in model code
/// so self-tests can cover them).
enum CustomCommandsSettingsSummary {
    /// Menu bar list length (`MenuBarController` shows the first four enabled commands).
    static let menuBarCommandLimit = 4

    /// Hot key name and conflict source of a saved command (`CustomCommandsModule` registers
    /// `custom_command.<id>`). Rows pass it as both `sourceID` and `registrationKey`.
    static func sourceID(for commandID: String) -> String {
        "custom_command.\(commandID)"
    }

    /// Label in the kind segmented control.
    static func kindLabel(_ kind: CustomCommandKind) -> String {
        switch kind {
        case .shell: return "Shell"
        case .openApp: return "Open app"
        case .openURL: return "Open URL"
        case .pasteText: return "Text snippet"
        }
    }

    /// Short tag at the start of a row's detail line.
    static func kindTag(_ kind: CustomCommandKind) -> String {
        switch kind {
        case .shell: return "Shell"
        case .openApp: return "App"
        case .openURL: return "Link"
        case .pasteText: return "Snippet"
        }
    }

    static func kindSymbol(_ kind: CustomCommandKind) -> String {
        switch kind {
        case .shell: return "terminal"
        case .openApp: return "app.badge"
        case .openURL: return "globe"
        case .pasteText: return "doc.on.clipboard"
        }
    }

    /// What the payload field holds, for the builder's hint line.
    static func payloadNoun(_ kind: CustomCommandKind) -> String {
        switch kind {
        case .shell: return "a command"
        case .openApp: return "an app"
        case .openURL: return "a URL"
        case .pasteText: return "some text"
        }
    }

    static func displayTitle(_ command: CustomCommand) -> String {
        let trimmed = command.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled command" : trimmed
    }

    /// The payload as it reads in a row: one line, apps by name, links without the scheme.
    static func payloadPreview(_ command: CustomCommand) -> String {
        let flattened = command.payload
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !flattened.isEmpty else { return "Not set" }
        switch command.kind {
        case .openApp:
            let name = URL(fileURLWithPath: flattened).deletingPathExtension().lastPathComponent
            return name.isEmpty ? flattened : name
        case .openURL:
            var link = flattened
            for scheme in ["https://", "http://"] where link.lowercased().hasPrefix(scheme) {
                link = String(link.dropFirst(scheme.count))
            }
            if link.hasSuffix("/") {
                link = String(link.dropLast())
            }
            return link.isEmpty ? flattened : link
        case .shell, .pasteText:
            return flattened
        }
    }

    /// Row detail line: "Shell · make build", "Link · github.com".
    static func rowDetail(_ command: CustomCommand) -> String {
        "\(kindTag(command.kind)) · \(payloadPreview(command))"
    }

    /// Count next to the Add menu: "3 of 4 on", or nil with no commands.
    static func enabledCount(_ commands: [CustomCommand]) -> String? {
        guard !commands.isEmpty else { return nil }
        return "\(commands.filter(\.enabled).count) of \(commands.count) on"
    }

    /// Titles of the "Add" menu: Blank, then every template.
    static func addMenuTitles(templates: [CustomCommandTemplate] = CustomCommandTemplate.all) -> [String] {
        ["Blank command"] + templates.map(\.name)
    }

    static func runStatus(_ run: CustomCommandRun) -> String {
        if run.succeeded { return "Done" }
        if let code = run.exitCode { return "Failed (exit \(code))" }
        return "Failed"
    }

    /// "just now", "5 min ago", "2 h ago", "3 d ago".
    static func relativeAge(of date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "just now" }
        if seconds < 3_600 { return "\(seconds / 60) min ago" }
        if seconds < 86_400 { return "\(seconds / 3_600) h ago" }
        return "\(seconds / 86_400) d ago"
    }

    /// Summary of the collapsed "Last output" card: "Build project · Done · 2 min ago".
    static func lastOutput(_ run: CustomCommandRun, now: Date = Date()) -> String {
        let trimmed = run.commandName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Untitled command" : trimmed
        return "\(name) · \(runStatus(run)) · \(relativeAge(of: run.finishedAt, now: now))"
    }

    /// Summary of the collapsed Fine-tuning card.
    static func fineTuning(showInMenuBar: Bool) -> String {
        showInMenuBar ? "Shown in the menu bar." : "Hidden from the menu bar."
    }
}
