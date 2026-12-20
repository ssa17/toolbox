import AppKit
import Carbon
import SwiftUI

@MainActor
final class CustomCommandsModule: ToolboxModule, ObservableObject {
    let id = "custom_commands"
    let name = "Custom Commands"
    let tagline = "Bind global shortcuts to shell scripts, apps, URLs, or text snippets."
    let aboutSummary = "Create your own global keyboard shortcuts to run zsh commands, launch apps, open URLs, or paste reusable text snippets. Everything is saved cleanly in ~/.config/toolbox/config.json so you can version-control your shortcuts."
    let featureTips = [
        "Enable 'Show toast' on silent shell commands (like flushing DNS) for instant confirmation.",
        "All enabled commands also appear under Quick Commands in the Status Bar popover.",
        "Toolbox warns inline if a shortcut conflicts with another app or macOS system hotkey."
    ]
    let symbolName = "terminal"
    let accentColor = Color.purple
    let category: ModuleCategory = .automation
    let requiresAccessibility = false
    let accessibilityReason = "Optional: only required if a 'Paste Text Snippet' command synthesizes ⌘ V."

    @Published private(set) var isRunning = false
    /// The most recent run started from a shortcut, the menu bar or the settings page.
    @Published private(set) var lastRun: CustomCommandRun?

    /// Output (or confirmation) of the most recent run.
    var lastOutput: String? { lastRun?.output }

    func clearLastOutput() {
        lastRun = nil
    }

    /// Sets the last run directly (snapshots and self-tests).
    func replaceLastRun(_ run: CustomCommandRun?) {
        lastRun = run
    }

    private let hotKeyPrefix = "custom_command."
    private var config = CustomCommandsConfig()

    func isEnabled(in config: ToolboxConfig) -> Bool {
        config.customCommands.enabled
    }

    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig) {
        config.customCommands.enabled = enabled
    }

    func shortcutText(in config: ToolboxConfig) -> String? {
        let count = config.customCommands.commands.filter(\.enabled).count
        return count == 0 ? nil : "\(count) active"
    }

    func reload(with fullConfig: ToolboxConfig) {
        self.config = fullConfig.customCommands
        if config.enabled {
            isRunning = true
            registerAllCommands()
        } else {
            stop()
        }
    }

    func start() {
        isRunning = true
        registerAllCommands()
    }

    func stop() {
        HotKeyManager.shared.unregisterAll(prefix: hotKeyPrefix)
        isRunning = false
    }

    func runCommand(_ command: CustomCommand) {
        switch command.kind {
        case .shell:
            let payload = command.payload
            let name = command.name
            let notify = command.showNotification
            Task.detached(priority: .userInitiated) {
                let result = Self.executeShellSync(payload)
                await MainActor.run {
                    let message = result.output.isEmpty
                        ? "Ran '\(name)' (exit \(result.exitCode))"
                        : result.output
                    self.lastRun = CustomCommandRun(
                        commandName: name,
                        output: message,
                        exitCode: result.exitCode
                    )
                    if notify || result.exitCode != 0 {
                        HUDToast.shared.show(
                            title: result.exitCode == 0 ? "\(name) done" : "\(name) failed (exit \(result.exitCode))",
                            symbol: result.exitCode == 0 ? "terminal" : "exclamationmark.triangle.fill",
                            tone: result.exitCode == 0 ? .accent(.purple) : .error
                        )
                    }
                }
            }

        case .openApp:
            let url = URL(fileURLWithPath: command.payload)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            lastRun = CustomCommandRun(commandName: command.name, output: "Opened \(url.lastPathComponent)")
            if command.showNotification {
                HUDToast.shared.show(title: "Opened \(url.lastPathComponent)", symbol: "app.badge.checkmark", tone: .accent(.purple))
            }

        case .openURL:
            if let url = URL(string: command.payload) {
                NSWorkspace.shared.open(url)
                lastRun = CustomCommandRun(commandName: command.name, output: "Opened \(command.payload)")
                if command.showNotification {
                    HUDToast.shared.show(title: "Opened \(url.host ?? command.name)", symbol: "safari", tone: .accent(.purple))
                }
            } else {
                lastRun = CustomCommandRun(
                    commandName: command.name,
                    output: "Invalid URL: \(command.payload)",
                    succeeded: false
                )
                HUDToast.shared.show(title: "Invalid URL", symbol: "exclamationmark.triangle.fill", tone: .error)
            }

        case .pasteText:
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(command.payload, forType: .string)
            if PermissionsManager.isProcessTrusted() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    let source = CGEventSource(stateID: .hidSystemState)
                    let vDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
                    let vUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
                    vDown?.flags = .maskCommand
                    vUp?.flags = .maskCommand
                    vDown?.setIntegerValueField(.eventSourceUserData, value: HyperKeyStateMachine.syntheticEventTag)
                    vUp?.setIntegerValueField(.eventSourceUserData, value: HyperKeyStateMachine.syntheticEventTag)
                    vDown?.post(tap: .cghidEventTap)
                    vUp?.post(tap: .cghidEventTap)
                }
            }
            lastRun = CustomCommandRun(commandName: command.name, output: "Copied snippet '\(command.name)'")
            if command.showNotification {
                HUDToast.shared.show(title: "Pasted '\(command.name)'", symbol: "text.insert", tone: .accent(.purple))
            }
        }
    }

    nonisolated static func executeShellSync(_ command: String, timeoutSeconds: TimeInterval = 30) -> (exitCode: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            exitSem.signal()
        }

        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }

        // Close parent's write end so EOF is observed once the child exits.
        try? pipe.fileHandleForWriting.close()

        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let dataBox = DataBox()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            dataBox.data = pipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let effectiveTimeout = max(0.1, timeoutSeconds)
        if exitSem.wait(timeout: .now() + effectiveTimeout) == .timedOut {
            process.terminate()
            if exitSem.wait(timeout: .now() + 0.2) == .timedOut {
                let pid = process.processIdentifier
                if pid > 0 {
                    _ = Darwin.kill(pid, SIGKILL)
                }
                _ = exitSem.wait(timeout: .now() + 0.2)
            }
            _ = readGroup.wait(timeout: .now() + 0.5)
            let formattedTimeout = effectiveTimeout.rounded() == effectiveTimeout
                ? "\(Int(effectiveTimeout))s"
                : String(format: "%.2fs", effectiveTimeout)
            return (-1, "Command timed out after \(formattedTimeout)")
        }

        readGroup.wait()
        let output = String(data: dataBox.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (process.terminationStatus, output)
    }

    func makeSettingsView() -> AnyView {
        AnyView(CustomCommandsSettingsView(module: self))
    }

    private func registerAllCommands() {
        HotKeyManager.shared.unregisterAll(prefix: hotKeyPrefix)
        for command in config.commands where command.enabled {
            let key = hotKeyPrefix + command.id
            HotKeyManager.shared.register(name: key, shortcut: command.shortcut) { [weak self] in
                self?.runCommand(command)
            }
        }
    }
}
