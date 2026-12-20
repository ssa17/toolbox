import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - New command builder

extension CustomCommandsSettingsView {
    var newCommandBuilder: some View {
        let draft = uiState.draft

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("New command")
                    .toolboxFont(.callout.weight(.semibold))
                Spacer(minLength: 8)
                Button("Cancel") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        uiState.cancelNewCommand()
                    }
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(.small)
                .focusEffectDisabled()
                .pointerCursor()
            }

            kindPicker($uiState.draft.kind)

            TextField("Name, like Open VS Code", text: $uiState.draft.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Command name")

            payloadField(
                text: $uiState.draft.payload,
                kind: draft.kind,
                onSubmit: addDraftCommand,
                onPickApp: { path, appName in
                    uiState.draft.payload = path
                    if uiState.draft.trimmedName.isEmpty {
                        uiState.draft.name = "Open \(appName)"
                    }
                }
            )

            HStack(spacing: 10) {
                Text("Shortcut")
                    .toolboxFont(.callout)
                    .foregroundStyle(.secondary)

                // A draft has no source ID: a taken combo asks for a second press but never
                // clears the other shortcut, and Assign Here stays hidden until it is saved.
                ShortcutRecorderView(
                    shortcut: draft.shortcut,
                    defaultShortcut: CustomCommandDraft.defaultShortcut,
                    sourceID: nil,
                    accentColor: module.accentColor,
                    showConflictWarnings: false,
                    prefersCompactLayout: true
                ) { newShortcut in
                    uiState.draft.shortcut = newShortcut
                }

                Spacer(minLength: 8)

                toastSwitch($uiState.draft.showNotification)
            }

            if !draft.shortcut.isEmpty {
                ShortcutConflictStatusView(
                    shortcut: draft.shortcut,
                    sourceID: nil,
                    onAssignHere: nil
                )
            }

            HStack(spacing: 8) {
                if let hint = draft.missingFieldsHint {
                    Text(hint)
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Button("Test") {
                    if let command = uiState.draft.makeTestCommand() {
                        module.runCommand(command)
                    }
                }
                .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                .controlSize(.small)
                .disabled(!draft.canTest)
                .focusEffectDisabled()
                .help(draft.canTest ? "Run it once without saving" : "Enter \(CustomCommandsSettingsSummary.payloadNoun(draft.kind)) first")
                .pointerCursor(draft.canTest)

                Button("Add Command") {
                    addDraftCommand()
                }
                .buttonStyle(.toolboxProminent(.purple))
                .controlSize(.small)
                .disabled(!draft.canAdd)
                .focusEffectDisabled()
                .help(draft.missingFieldsHint ?? "Save this command")
                .pointerCursor(draft.canAdd)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(module.accentColor.opacity(0.40), lineWidth: 1)
        )
    }

    func addDraftCommand() {
        withAnimation(.easeInOut(duration: 0.16)) {
            _ = uiState.addDraft(to: &configManager.config.customCommands.commands)
        }
    }
}

// MARK: - "Choose App…" for Open app commands

/// "Choose App ▾" button that pops the shared app menu (`ToolboxAppPickerMenu`: running apps,
/// installed apps, Finder) and hands back the chosen app's path and name.
struct CustomCommandAppPickerButton: View {
    let accentColor: Color
    let currentPath: String
    let onPick: (_ path: String, _ appName: String) -> Void

    @StateObject private var anchor = ToolboxAppPickerAnchor()
    @ObservedObject private var installedApps = ToolboxInstalledApps.shared

    var body: some View {
        Button {
            presentMenu()
        } label: {
            HStack(spacing: 5) {
                Text("Choose App…")
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .toolboxFont(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.toolboxSecondary(tint: accentColor))
        .focusEffectDisabled()
        .fixedSize()
        .background(ToolboxAppPickerAnchorView(anchor: anchor))
        .accessibilityHint("Opens a menu")
        .pointerCursor()
        .onAppear { installedApps.loadIfNeeded() }
    }

    private func presentMenu() {
        installedApps.loadIfNeeded()
        guard let view = anchor.view else { return }
        let selected = Bundle(path: currentPath)?.bundleIdentifier.map { [$0] } ?? []
        let menu = ToolboxAppPickerMenu.makeMenu(
            runningApps: ToolboxAppCandidate.runningRegularApps(),
            installedApps: installedApps.apps,
            selectedBundleIDs: selected,
            onPick: { app in pick(app) },
            onChooseInFinder: { chooseInFinder() }
        )
        ToolboxAppPickerMenu.present(menu, in: view)
    }

    private func pick(_ app: ToolboxAppCandidate) {
        let url = app.appURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
        guard let url else { return }
        onPick(url.path, app.name)
    }

    /// Any `.app` bundle, with or without a bundle ID (the payload is a path).
    private func chooseInFinder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Application"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        onPick(url.path, url.deletingPathExtension().lastPathComponent)
    }
}
