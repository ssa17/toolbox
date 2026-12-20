import AppKit
import SwiftUI

extension CallControlsSettingsView {
    // MARK: - Call Apps

    @ViewBuilder
    var callAppsTab: some View {
        let mappings = cfg.appShortcutMappings
        let presetsUnchanged = Summary.presetsAreUnchanged(mappings)

        VStack(alignment: .leading, spacing: 18) {
            if uiState.isAddingCustomApp {
                addCallAppBuilder
            }

            sectionWithAccessory(Copy.callAppsTitle, subtitle: Copy.callAppsSubtitle) {
                Button("Reset Presets") {
                    module.resetMappingsToDefaults()
                    uiState.expandedAppIDs = []
                }
                .buttonStyle(.toolboxSecondary)
                .focusEffectDisabled()
                .disabled(presetsUnchanged)
                .help(presetsUnchanged ? "The list already matches the built-in presets" : "Restore the built-in call apps and their keys")
                .pointerCursor(!presetsUnchanged)

                Button {
                    presentAddAppPicker()
                } label: {
                    Label("Add Call App…", systemImage: "plus")
                }
                .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                .focusEffectDisabled()
                .background(ToolboxAppPickerAnchorView(anchor: addAppAnchor))
                .help("Add a running or installed app")
                .pointerCursor()
            } content: {
                if mappings.isEmpty {
                    Text("No call apps. Add one or reset the presets.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array($configManager.config.callControls.appShortcutMappings.enumerated()), id: \.element.id) { index, $mapping in
                        if index > 0 {
                            Divider()
                        }
                        callAppRow($mapping)
                    }
                }
            }
        }
    }

    // MARK: App row

    @ViewBuilder
    private func callAppRow(_ mapping: Binding<CallAppShortcutMapping>) -> some View {
        let value = mapping.wrappedValue
        let isExpanded = uiState.expandedAppIDs.contains(value.id)

        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    appTitle(value)
                    Spacer(minLength: 8)
                    appKeyRecorders(mapping)
                    appRowControls(mapping, isExpanded: isExpanded)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        appTitle(value)
                        Spacer(minLength: 8)
                        appRowControls(mapping, isExpanded: isExpanded)
                    }
                    appKeyRecorders(mapping)
                        .padding(.leading, 36)
                }
            }

            if isExpanded {
                appDetails(mapping)
                    .padding(.leading, 36)
            }
        }
    }

    private func appTitle(_ mapping: CallAppShortcutMapping) -> some View {
        HStack(spacing: 10) {
            appIcon(for: mapping)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Summary.displayName(mapping))
                        .toolboxFont(.callout.weight(.medium))
                        .foregroundStyle(mapping.enabled ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    if module.isAppRunning(for: mapping) {
                        StatusBadge(text: "Running", color: .green)
                    }
                }
                Text([Summary.capability(mapping), Summary.titleGate(mapping)].compactMap { $0 }.joined(separator: " · "))
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func appKeyRecorders(_ mapping: Binding<CallAppShortcutMapping>) -> some View {
        HStack(spacing: 12) {
            appKeyRecorder(Copy.micKeyLabel, shortcut: mapping.wrappedValue.micShortcut) {
                mapping.wrappedValue.micShortcut = $0
            }
            appKeyRecorder(Copy.cameraKeyLabel, shortcut: mapping.wrappedValue.videoShortcut) {
                mapping.wrappedValue.videoShortcut = $0
            }
        }
        .opacity(mapping.wrappedValue.enabled ? 1 : 0.6)
    }

    /// Keys sent to the call app: any combo is valid, so conflict checks stay off.
    func appKeyRecorder(_ label: String, shortcut: ShortcutSpec, onChange: @escaping (ShortcutSpec) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
            ShortcutRecorderView(
                shortcut: shortcut,
                accentColor: module.accentColor,
                allowsChordKeyPicker: false,
                showConflictWarnings: false,
                checksConflicts: false,
                prefersCompactLayout: true,
                onChange: onChange
            )
            .frame(minWidth: 160, alignment: .leading)
        }
        .fixedSize()
    }

    private func appRowControls(_ mapping: Binding<CallAppShortcutMapping>, isExpanded: Bool) -> some View {
        let name = Summary.displayName(mapping.wrappedValue)
        let id = mapping.wrappedValue.id
        return HStack(spacing: 8) {
            ToolboxSwitch(name, isOn: mapping.enabled, accentColor: module.accentColor)
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    if isExpanded {
                        uiState.expandedAppIDs.remove(id)
                    } else {
                        uiState.expandedAppIDs.insert(id)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .toolboxFont(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.toolboxSecondaryIcon)
            .focusEffectDisabled()
            .help(isExpanded ? "Hide options for \(name)" : "More options for \(name)")
            .accessibilityLabel(isExpanded ? "Hide options for \(name)" : "More options for \(name)")
            .pointerCursor()
        }
        .fixedSize()
    }

    /// Window title gate, brief focus switch, bundle IDs and (for added apps) Remove.
    @ViewBuilder
    private func appDetails(_ mapping: Binding<CallAppShortcutMapping>) -> some View {
        let value = mapping.wrappedValue
        VStack(alignment: .leading, spacing: 10) {
            SettingRow(Copy.titleGateTitle, subtitle: Copy.titleGateSubtitle) {
                ToolboxTextField(
                    placeholder: "Any title",
                    text: Binding(
                        get: { mapping.wrappedValue.requiredWindowTitleSubstring ?? "" },
                        set: { Summary.setTitleGate($0, in: &mapping.wrappedValue) }
                    ),
                    accentColor: module.accentColor
                )
                .frame(width: 160)
                .accessibilityLabel("Window title for \(Summary.displayName(value))")
            }

            Divider()

            SettingRow(Copy.focusRestoreTitle, subtitle: Copy.focusRestoreSubtitle) {
                ToolboxSwitch(Copy.focusRestoreTitle, isOn: mapping.allowBriefFocusRestore, accentColor: module.accentColor)
            }

            Divider()

            HStack(spacing: 8) {
                Text(value.bundleIdentifiers.joined(separator: ", "))
                    .toolboxFont(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                if !Summary.isBuiltIn(value) {
                    Button("Remove", role: .destructive) {
                        let id = value.id
                        uiState.expandedAppIDs.remove(id)
                        configManager.config.callControls.appShortcutMappings.removeAll { $0.id == id }
                    }
                    .buttonStyle(.toolboxDestructive)
                    .focusEffectDisabled()
                    .help("Remove \(Summary.displayName(value))")
                    .pointerCursor()
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    func appIcon(for mapping: CallAppShortcutMapping) -> some View {
        let icon: NSImage? = mapping.bundleIdentifiers.lazy.compactMap { bundleID -> NSImage? in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return nil
            }
            return NSWorkspace.shared.icon(forFile: url.path)
        }.first

        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: mapping.videoShortcut.isEmpty ? "mic.fill" : "video.fill")
                    .toolboxFont(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(width: 26, height: 26)
        .opacity(mapping.enabled ? 1.0 : 0.5)
    }
}
