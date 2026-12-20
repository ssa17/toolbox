import AppKit
import SwiftUI

@MainActor
final class CustomCommandsSettingsUIState: ObservableObject {
    @Published var editor: CustomCommandsEditor
    @Published var draft = CustomCommandDraft()
    @Published var showLastOutput: Bool
    @Published var showFineTuning: Bool
    @Published var copiedOutput = false

    private var copiedOutputTask: Task<Void, Never>?

    init(editor: CustomCommandsEditor = .none, showLastOutput: Bool = false, showFineTuning: Bool = false) {
        self.editor = editor
        self.showLastOutput = showLastOutput
        self.showFineTuning = showFineTuning
    }

    /// Opens the builder: blank, or filled from a template (the toast choice stays).
    func startNewCommand(from template: CustomCommandTemplate?) {
        if let template {
            draft.apply(template)
        } else {
            draft = CustomCommandDraft()
        }
        editor = .newCommand
    }

    /// Closes the builder and keeps what was typed for next time.
    func cancelNewCommand() {
        if editor == .newCommand {
            editor = .none
        }
    }

    func toggleRow(_ commandID: String) {
        editor = editor.togglingRow(commandID)
    }

    /// Saves the draft as an enabled command at the end of the list, then resets the builder.
    /// Returns false (and changes nothing) while the name or payload is empty.
    @discardableResult
    func addDraft(to commands: inout [CustomCommand]) -> Bool {
        guard let command = draft.makeCommand() else { return false }
        commands.append(command)
        draft = CustomCommandDraft()
        editor = .none
        return true
    }

    /// Appends an off copy without a shortcut and opens it.
    func duplicate(_ command: CustomCommand, in commands: inout [CustomCommand]) {
        let copy = CustomCommand(
            name: "\(command.name) Copy",
            enabled: false,
            shortcut: .none,
            kind: command.kind,
            payload: command.payload,
            showNotification: command.showNotification
        )
        commands.append(copy)
        editor = .command(id: copy.id)
    }

    func delete(_ commandID: String, from commands: inout [CustomCommand]) {
        if editor.isEditing(commandID: commandID) {
            editor = .none
        }
        commands.removeAll { $0.id == commandID }
    }

    func markOutputCopied() {
        copiedOutput = true
        copiedOutputTask?.cancel()
        copiedOutputTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.copiedOutput = false
        }
    }
}

/// Custom Commands settings: the command list (each row opens its editor in place), the
/// last run's output folded away, then Fine-tuning. The container renders the header switch,
/// About and the paused notice.
struct CustomCommandsSettingsView: View {
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var module: CustomCommandsModule
    @StateObject var uiState: CustomCommandsSettingsUIState

    init(
        module: CustomCommandsModule,
        editor: CustomCommandsEditor = .none,
        showLastOutput: Bool = false,
        showFineTuning: Bool = false
    ) {
        self.module = module
        _uiState = StateObject(
            wrappedValue: CustomCommandsSettingsUIState(
                editor: editor,
                showLastOutput: showLastOutput,
                showFineTuning: showFineTuning
            )
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            commandsSection

            if let run = module.lastRun {
                lastOutputCard(run)
            }

            ToolboxDisclosureCard(
                title: "Fine-tuning",
                summary: CustomCommandsSettingsSummary.fineTuning(
                    showInMenuBar: configManager.config.general.showQuickCommandsInMenuBar
                ),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                SettingRow(
                    "Show in the menu bar",
                    subtitle: "Lists up to \(CustomCommandsSettingsSummary.menuBarCommandLimit) enabled commands."
                ) {
                    ToolboxSwitch(
                        "Show in the menu bar",
                        isOn: $configManager.config.general.showQuickCommandsInMenuBar,
                        accentColor: module.accentColor
                    )
                }
            }
        }
    }

    // MARK: - Commands

    private var commandsSection: some View {
        let commands = configManager.config.customCommands.commands

        return FeatureSection(
            "Commands",
            subtitle: commands.isEmpty ? nil : "Click a command to edit it.",
            highlightKey: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
            highlightColor: module.accentColor
        ) {
            HStack(spacing: 10) {
                if let count = CustomCommandsSettingsSummary.enabledCount(commands) {
                    StatusBadge(
                        text: count,
                        color: commands.contains(where: \.enabled) ? module.accentColor : .secondary
                    )
                }
                Spacer(minLength: 8)
                addMenu
            }

            if uiState.editor == .newCommand {
                newCommandBuilder
            }

            if commands.isEmpty {
                if uiState.editor != .newCommand {
                    emptyState
                }
            } else {
                VStack(spacing: 8) {
                    ForEach($configManager.config.customCommands.commands) { $command in
                        commandRow($command)
                    }
                }
            }

            HyperKeyHintStrip()
        }
        .id(ModuleFocusAnchor.shortcuts.rawValue)
    }

    private var addMenu: some View {
        ToolboxMenuButton(title: "Add", symbolName: "plus", tint: module.accentColor) {
            var items: [ToolboxMenuItem] = [
                .action(title: "Blank command", symbolName: "square.and.pencil") {
                    uiState.startNewCommand(from: nil)
                },
                .divider
            ]
            for template in CustomCommandTemplate.all {
                items.append(
                    .action(
                        title: template.name,
                        symbolName: CustomCommandsSettingsSummary.kindSymbol(template.kind)
                    ) {
                        uiState.startNewCommand(from: template)
                    }
                )
            }
            return items
        }
        .controlSize(.small)
        .help("Add a blank command or start from a template")
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("No commands yet.")
                .toolboxFont(.callout.weight(.medium))
                .foregroundStyle(.secondary)
            Text("Start blank, or pick a template from Add.")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
            Button("Add Command") {
                uiState.startNewCommand(from: nil)
            }
            .buttonStyle(.toolboxProminent(.purple))
            .controlSize(.small)
            .focusEffectDisabled()
            .pointerCursor()
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    // MARK: - Last output

    private func lastOutputCard(_ run: CustomCommandRun) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ToolboxDisclosureCard(
                title: "Last output",
                summary: CustomCommandsSettingsSummary.lastOutput(run, now: context.date),
                symbol: "text.alignleft",
                accentColor: module.accentColor,
                isExpanded: $uiState.showLastOutput
            ) {
                ScrollView(.vertical) {
                    Text(run.output)
                        .toolboxFont(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 8) {
                    Spacer(minLength: 8)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(run.output, forType: .string)
                        uiState.markOutputCopied()
                    } label: {
                        if uiState.copiedOutput {
                            Label("Copied", systemImage: "checkmark")
                        } else {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
                    .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                    .controlSize(.small)
                    .focusEffectDisabled()
                    .pointerCursor()

                    Button {
                        uiState.showLastOutput = false
                        module.clearLastOutput()
                    } label: {
                        Label("Clear", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.toolboxSecondary)
                    .controlSize(.small)
                    .focusEffectDisabled()
                    .help("Forget the last output")
                    .pointerCursor()
                }
            }
        }
    }
}
