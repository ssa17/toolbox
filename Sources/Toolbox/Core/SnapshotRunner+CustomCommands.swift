import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Custom Commands settings page: first screen, full height (last output and Fine-tuning
    /// open), an open row, the new-command builder, and the empty state.
    static func snapshotCustomCommandsPage(outURL: URL) {
        let configManager = ConfigManager.shared
        let module = ModuleRegistry.shared.customCommands
        let savedConfig = configManager.config.customCommands
        let savedMenuBar = configManager.config.general.showQuickCommandsInMenuBar
        let savedRun = module.lastRun

        configManager.config.customCommands.enabled = true
        configManager.config.customCommands.commands = [
            CustomCommand(
                id: "snap-build",
                name: "Build project",
                enabled: true,
                shortcut: ShortcutSpec(key: "b", modifiers: [.control, .option, .command]),
                kind: .shell,
                payload: "cd ~/Projects/toolbox && make build",
                showNotification: true
            ),
            CustomCommand(
                id: "snap-jira",
                name: "Open Jira",
                enabled: true,
                shortcut: ShortcutSpec(key: "j", modifiers: [.control, .option, .command]),
                kind: .openURL,
                payload: "https://jira.example.com/",
                showNotification: false
            ),
            CustomCommand(
                id: "snap-terminal",
                name: "Open Terminal",
                enabled: true,
                shortcut: ShortcutSpec(key: "t", modifiers: [.control, .option, .command]),
                kind: .openApp,
                payload: "/System/Applications/Utilities/Terminal.app",
                showNotification: false
            ),
            CustomCommand(
                id: "snap-signoff",
                name: "Email sign-off",
                enabled: false,
                shortcut: .none,
                kind: .pasteText,
                payload: "Best regards,\nSam",
                showNotification: false
            )
        ]
        module.replaceLastRun(
            CustomCommandRun(
                commandName: "Build project",
                output: "Compiling 214 files…\nLinking Toolbox\nBuild complete in 41.2s",
                exitCode: 0,
                finishedAt: Date().addingTimeInterval(-130)
            )
        )

        saveFeaturePageSnapshot(moduleID: "custom_commands", file: "module_custom_commands", outURL: outURL)
        saveFullHeightSnapshot(
            CustomCommandsSettingsView(module: module, showLastOutput: true, showFineTuning: true),
            file: "module_custom_commands_full",
            outURL: outURL
        )
        saveSettingsTabSnapshot(
            CustomCommandsSettingsView(module: module, editor: .command(id: "snap-build")),
            file: "module_custom_commands_open_row",
            outURL: outURL
        )
        saveSettingsTabSnapshot(
            CustomCommandsSettingsView(module: module, editor: .newCommand),
            file: "module_custom_commands_new",
            outURL: outURL
        )

        configManager.config.customCommands.commands = []
        module.replaceLastRun(nil)
        saveSettingsTabSnapshot(
            CustomCommandsSettingsView(module: module),
            file: "module_custom_commands_empty",
            outURL: outURL
        )

        configManager.config.customCommands = savedConfig
        configManager.config.general.showQuickCommandsInMenuBar = savedMenuBar
        module.replaceLastRun(savedRun)
    }
}
