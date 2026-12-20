import AppKit
import SwiftUI

// MARK: - Command rows and their in-place editor

extension CustomCommandsSettingsView {
    func commandRow(_ binding: Binding<CustomCommand>) -> some View {
        let command = binding.wrappedValue
        let isOpen = uiState.editor.isEditing(commandID: command.id)
        let sourceID = CustomCommandsSettingsSummary.sourceID(for: command.id)
        let title = CustomCommandsSettingsSummary.displayTitle(command)
        let accentText = ToolboxTheme.readableAccentText(for: module.accentColor)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        uiState.toggleRow(command.id)
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(module.accentColor.opacity(command.enabled ? 0.15 : 0.07))
                                .frame(width: 30, height: 30)
                            Image(systemName: CustomCommandsSettingsSummary.kindSymbol(command.kind))
                                .toolboxFont(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(command.enabled ? accentText : .secondary)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .toolboxFont(.callout.weight(.semibold))
                                .opacity(command.enabled ? 1.0 : 0.65)
                                .lineLimit(1)
                            Text(CustomCommandsSettingsSummary.rowDetail(command))
                                .toolboxFont(.system(size: 12))
                                .foregroundStyle(Color.primary.opacity(0.62))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel(title)
                .accessibilityHint(isOpen ? "Closes the editor" : "Opens the editor")
                .pointerCursor()

                // Saved commands: conflicts and Assign Here move the combo to this row.
                ShortcutRecorderView(
                    shortcut: command.shortcut,
                    defaultShortcut: ShortcutSpec.none,
                    sourceID: sourceID,
                    registrationKey: sourceID,
                    accentColor: module.accentColor,
                    showConflictWarnings: false,
                    prefersCompactLayout: true
                ) { newShortcut in
                    binding.wrappedValue.shortcut = newShortcut
                }

                ToolboxSwitch(title, isOn: binding.enabled, accentColor: module.accentColor)

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        uiState.toggleRow(command.id)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(isOpen ? accentText : Color.secondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 22, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(isOpen ? "Close editor" : "Edit command")
                .accessibilityLabel(isOpen ? "Close editor for \(title)" : "Edit \(title)")
                .pointerCursor()
            }

            if !command.shortcut.isEmpty {
                ShortcutConflictStatusView(
                    shortcut: command.shortcut,
                    sourceID: sourceID,
                    registrationKey: sourceID,
                    onAssignHere: nil
                )
            }

            if isOpen {
                rowEditor(binding)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isOpen ? module.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                    lineWidth: isOpen ? 1 : 0.75
                )
        )
    }

    private func rowEditor(_ binding: Binding<CustomCommand>) -> some View {
        let command = binding.wrappedValue
        let canRun = !command.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 10) {
            Divider()
                .opacity(0.6)

            kindPicker(binding.kind)

            TextField("Name", text: binding.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Command name")

            payloadField(
                text: binding.payload,
                kind: command.kind,
                onPickApp: { path, _ in binding.wrappedValue.payload = path }
            )

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    toastSwitch(binding.showNotification)
                    Spacer(minLength: 8)
                    rowEditorActions(command, canRun: canRun)
                }

                VStack(alignment: .leading, spacing: 10) {
                    toastSwitch(binding.showNotification)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        rowEditorActions(command, canRun: canRun)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func rowEditorActions(_ command: CustomCommand, canRun: Bool) -> some View {
        Button("Test") {
            module.runCommand(command)
        }
        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
        .controlSize(.small)
        .disabled(!canRun)
        .focusEffectDisabled()
        .help(canRun ? "Run this command now" : "Enter \(CustomCommandsSettingsSummary.payloadNoun(command.kind)) first")
        .pointerCursor(canRun)

        Button {
            uiState.duplicate(command, in: &configManager.config.customCommands.commands)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        .buttonStyle(.toolboxSecondary)
        .controlSize(.small)
        .focusEffectDisabled()
        .help("Add an off copy without a shortcut")
        .pointerCursor()

        Button(role: .destructive) {
            uiState.delete(command.id, from: &configManager.config.customCommands.commands)
        } label: {
            Label("Delete", systemImage: "trash")
        }
        .buttonStyle(.toolboxDestructive)
        .controlSize(.small)
        .focusEffectDisabled()
        .pointerCursor()

        Button("Done") {
            withAnimation(.easeInOut(duration: 0.16)) {
                uiState.editor = .none
            }
        }
        .buttonStyle(.toolboxProminent(.purple))
        .controlSize(.small)
        .focusEffectDisabled()
        .pointerCursor()
    }

    // MARK: - Shared editor fields

    func kindPicker(_ selection: Binding<CustomCommandKind>) -> some View {
        ToolboxSegmentedControl(
            options: Array(CustomCommandKind.allCases),
            selection: selection,
            accentColor: module.accentColor,
            isFullWidth: true,
            label: { CustomCommandsSettingsSummary.kindLabel($0) },
            symbol: { CustomCommandsSettingsSummary.kindSymbol($0) }
        )
    }

    func payloadField(
        text: Binding<String>,
        kind: CustomCommandKind,
        onSubmit: (() -> Void)? = nil,
        onPickApp: @escaping (_ path: String, _ appName: String) -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            TextField(kind.placeholder, text: text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .toolboxFont(.system(.callout, design: .monospaced))
                .accessibilityLabel(CustomCommandsSettingsSummary.kindLabel(kind))
                .onSubmit { onSubmit?() }

            if kind == .openApp {
                CustomCommandAppPickerButton(
                    accentColor: module.accentColor,
                    currentPath: text.wrappedValue,
                    onPick: onPickApp
                )
            }
        }
    }

    func toastSwitch(_ isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            ToolboxSwitch("Show toast", isOn: isOn, accentColor: module.accentColor)
            Text("Show toast")
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .help("Show a short note each time it runs")
    }
}
