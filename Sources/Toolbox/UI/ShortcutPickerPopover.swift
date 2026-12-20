import SwiftUI

/// Visual key layout & conflict lookup helpers for `ShortcutPickerPopover`.
enum ShortcutPickerCatalog {
    enum KeyUsage: Equatable {
        case inApp(String)
        case system(String)
    }

    static let letters: [String] = "abcdefghijklmnopqrstuvwxyz".map { String($0) }
    static let numbers: [String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    static let specials: [(key: String, label: String, weight: CGFloat)] = [
        ("space", "Space", 2.4),
        ("return", "↩", 1.1),
        ("delete", "⌫", 1.1),
        ("left", "←", 1),
        ("up", "↑", 1),
        ("down", "↓", 1),
        ("right", "→", 1)
    ]

    static let allGridKeys: Set<String> = Set(letters + numbers + specials.map(\.key))

    static func preferredInitialChord(for shortcut: ShortcutSpec) -> ShortcutModifierLevel {
        ShortcutModifierLevel.level(for: shortcut.modifiers) == .advanced ? .advanced : .basic
    }

    @MainActor
    static func keyUsageMap(
        for chord: ShortcutModifierLevel,
        excludingSourceID sourceID: String?,
        in config: ToolboxConfig
    ) -> [String: KeyUsage] {
        var result: [String: KeyUsage] = [:]
        let chordSet = Set(chord.modifiers)
        let descriptors = ShortcutCatalog.descriptors(in: config)

        for descriptor in descriptors {
            guard descriptor.id != sourceID,
                  descriptor.participatesInConflicts(config, sourceID) else {
                continue
            }
            let spec = descriptor.read(config)
            guard !spec.isEmpty, Set(spec.modifiers) == chordSet else { continue }
            if result[spec.key] == nil {
                result[spec.key] = .inApp(descriptor.conflictDisplayLabel)
            }
        }

        for key in allGridKeys where result[key] == nil {
            let candidate = ShortcutSpec(key: key, modifiers: chord.modifiers)
            if let sysDesc = HotKeyManager.wellKnownSystemShortcuts[candidate] {
                result[key] = .system(sysDesc)
            }
        }

        return result
    }
}

@MainActor
private final class ShortcutPickerPopoverState: ObservableObject {
    @Published var selectedChord: ShortcutModifierLevel = .basic
}

struct ShortcutPickerPopover: View {
    let shortcut: ShortcutSpec
    var defaultShortcut: ShortcutSpec? = nil
    var sourceID: String? = nil
    var registrationKey: String? = nil
    var accentColor: Color = ToolboxTheme.accentBlue
    var showConflictWarnings: Bool = true
    /// Asks for a second click on a taken combo (see `ShortcutConflictGate`).
    var checksConflicts: Bool = true
    /// The field edits an unsaved draft (see `KeyCapShortcutRecorder.editsDraft`).
    var editsDraft: Bool = false
    let onChange: (ShortcutSpec) -> Void
    let onStartRecording: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @StateObject private var state = ShortcutPickerPopoverState()
    @StateObject private var confirmation = ShortcutClickConfirmation()

    private var readableAccent: Color {
        ToolboxTheme.readableAccentText(for: accentColor)
    }

    var body: some View {
        let cfg = configManager.config
        let hyperEnabled = cfg.hyperKey.enabled
        let currentLevel = ShortcutModifierLevel.level(for: shortcut.modifiers)
        let usageMap = ShortcutPickerCatalog.keyUsageMap(
            for: state.selectedChord,
            excludingSourceID: sourceID,
            in: cfg
        )

        VStack(alignment: .leading, spacing: 12) {
            headerRow

            Divider().opacity(0.6)

            chordSection(hyperEnabled: hyperEnabled, currentLevel: currentLevel)

            keyGridSection(usageMap: usageMap)

            if let pickPrompt = confirmation.message {
                ShortcutConflictNotice(message: pickPrompt)
            } else if showConflictWarnings && !shortcut.isEmpty {
                ShortcutConflictStatusView(
                    shortcut: shortcut,
                    sourceID: sourceID,
                    registrationKey: registrationKey,
                    editsDraft: editsDraft,
                    onAssignHere: { onChange(shortcut) }
                )
            }

            if !hyperEnabled {
                hyperKeyTipBanner
            }

            Divider().opacity(0.6)

            footerRow
        }
        .padding(14)
        .frame(width: 352)
        .toolboxDarkAppearance()
        .onAppear {
            state.selectedChord = ShortcutPickerCatalog.preferredInitialChord(for: shortcut)
        }
        .onChange(of: shortcut) { _, next in
            confirmation.reset()
            let level = ShortcutModifierLevel.level(for: next.modifiers)
            if level == .basic || level == .advanced {
                state.selectedChord = level
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text("Shortcut Picker")
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if !shortcut.isEmpty {
                ShortcutPill(shortcut: shortcut)
            } else {
                Text("Not set")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func chordSection(hyperEnabled: Bool, currentLevel: ShortcutModifierLevel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MODIFIER CHORD")
                .toolboxFont(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.5)

            HStack(spacing: 8) {
                chordOptionCard(
                    level: .basic,
                    tokens: ["⌃", "⌥", "⌘"],
                    title: "Basic",
                    subtitle: hyperEnabled ? "Hold Caps Lock" : "Toolbox chord"
                )
                chordOptionCard(
                    level: .advanced,
                    tokens: ["⇧", "⌃", "⌥", "⌘"],
                    title: "Advanced",
                    subtitle: hyperEnabled ? "Caps Lock + ⇧" : "Hyper + Shift"
                )
            }

            if !shortcut.isEmpty && currentLevel == .custom {
                Text("Custom modifiers active (\(shortcut.modifiers.map(\.symbol).joined(separator: " "))). Pick Basic or Advanced to switch.")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func chordOptionCard(
        level: ShortcutModifierLevel,
        tokens: [String],
        title: String,
        subtitle: String
    ) -> some View {
        let isSelected = state.selectedChord == level
        let isPending = !shortcut.isEmpty
            && confirmation.pending == ShortcutSpec(key: shortcut.key, modifiers: level.modifiers)

        return Button {
            // Always switch the grid layer, so a taken combo here doesn't stop browsing its keys.
            state.selectedChord = level
            if shortcut.isEmpty {
                confirmation.reset()
            } else {
                pick(ShortcutSpec(key: shortcut.key, modifiers: level.modifiers))
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    ShortcutPill(tokens: tokens)
                    Spacer(minLength: 2)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .toolboxFont(.system(size: 12, weight: .semibold))
                            .foregroundStyle(readableAccent)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? accentColor.opacity(0.16) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isPending
                            ? Color.toolboxWarning.opacity(0.85)
                            : (isSelected ? readableAccent.opacity(0.65) : Color.primary.opacity(0.12)),
                        lineWidth: isSelected || isPending ? 1.15 : 0.75
                    )
            )
            .menuRowHover(cornerRadius: 8, fillOpacity: isSelected ? 0 : 0.05, borderOpacity: isSelected ? 0 : 0.14)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .pointerCursor()
    }

    private func keyGridSection(usageMap: [String: ShortcutPickerCatalog.KeyUsage]) -> some View {
        let letterColumns = Array(repeating: GridItem(.flexible(minimum: 22), spacing: 5), count: 9)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text("KEY")
                    .toolboxFont(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)

                Spacer(minLength: 4)

                if !shortcut.isEmpty && !ShortcutPickerCatalog.allGridKeys.contains(shortcut.key) {
                    Text("Current: \(shortcut.keyDisplayLabel)")
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(readableAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.14), in: Capsule())
                }
            }

            VStack(spacing: 5) {
                LazyVGrid(columns: letterColumns, spacing: 5) {
                    ForEach(ShortcutPickerCatalog.letters, id: \.self) { key in
                        keycapButton(
                            key: key,
                            label: key.uppercased(),
                            usage: usageMap[key]
                        )
                    }
                }

                HStack(spacing: 4) {
                    ForEach(ShortcutPickerCatalog.numbers, id: \.self) { key in
                        keycapButton(
                            key: key,
                            label: key,
                            usage: usageMap[key]
                        )
                    }
                }

                HStack(spacing: 5) {
                    ForEach(ShortcutPickerCatalog.specials, id: \.key) { item in
                        keycapButton(
                            key: item.key,
                            label: item.label,
                            usage: usageMap[item.key],
                            minWidth: item.key == "space" ? 72 : nil
                        )
                    }
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
        }
    }

    private func keycapButton(
        key: String,
        label: String,
        usage: ShortcutPickerCatalog.KeyUsage?,
        minWidth: CGFloat? = nil
    ) -> some View {
        let isSelected = !shortcut.isEmpty
            && shortcut.key == key
            && Set(shortcut.modifiers) == Set(state.selectedChord.modifiers)
        let candidate = ShortcutSpec(key: key, modifiers: state.selectedChord.modifiers)
        let isPending = !isSelected && confirmation.pending == candidate

        let helpText: String = {
            switch usage {
            case .inApp(let owner):
                return "\(candidate.displayString): in use by \(owner)"
            case .system(let sys):
                return "\(candidate.displayString): used by macOS (\(sys))"
            case nil:
                return candidate.displayString
            }
        }()

        let dotColor: Color? = {
            switch usage {
            case .inApp: return .toolboxWarning
            case .system: return .toolboxWarning.opacity(0.72)
            case nil: return nil
            }
        }()

        return Button {
            pick(candidate)
        } label: {
            Text(label)
                .toolboxFont(.system(size: 11, weight: isSelected ? .bold : .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.84))
                .lineLimit(1)
                .frame(minWidth: minWidth, maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    isSelected ? accentColor.opacity(0.28) : Color.primary.opacity(0.065),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isPending
                                ? Color.toolboxWarning.opacity(0.85)
                                : (isSelected ? readableAccent.opacity(0.75) : Color.primary.opacity(0.13)),
                            lineWidth: isSelected || isPending ? 1.15 : 0.65
                        )
                )
                .overlay(alignment: .topTrailing) {
                    if let dotColor, !isSelected {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 4.5, height: 4.5)
                            .padding(3)
                    }
                }
                .menuRowHover(cornerRadius: 6, fillOpacity: isSelected ? 0 : 0.06, borderOpacity: isSelected ? 0 : 0.16)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(helpText)
        .pointerCursor()
    }

    private var hyperKeyTipBanner: some View {
        Button {
            onDismiss()
            MainWindowController.shared.navState.navigate(toShortcutsAnchor: .hyperKey)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "capslock.fill")
                    .toolboxFont(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .indigo))
                Text("Use Caps Lock as Hyper Key for ⌃ ⌥ ⌘")
                    .toolboxFont(.caption2)
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text("Set up →")
                    .toolboxFont(.caption2.weight(.semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .indigo))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.indigo.opacity(0.24), lineWidth: 0.75)
            )
            .menuRowHover(cornerRadius: 7, color: .indigo, fillOpacity: 0.06, borderOpacity: 0.22)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .pointerCursor()
    }

    private var footerRow: some View {
        HStack(spacing: 8) {
            Button {
                onStartRecording()
            } label: {
                Label("Record Custom…", systemImage: "record.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .focusEffectDisabled()
            .pointerCursor()

            Spacer(minLength: 4)

            if let defaultShortcut, !defaultShortcut.isEmpty, shortcut != defaultShortcut {
                Button("Reset") {
                    pick(defaultShortcut)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focusEffectDisabled()
                .help("Reset to default (\(defaultShortcut.displayString))")
                .pointerCursor()
            }

            if !shortcut.isEmpty {
                Button("Clear") {
                    confirmation.reset()
                    onChange(.none)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focusEffectDisabled()
                .pointerCursor()
            }
        }
    }

    /// Saves a clicked combo; a taken one needs a second click (`ShortcutConflictGate`).
    private func pick(_ candidate: ShortcutSpec) {
        guard candidate != shortcut else {
            confirmation.reset()
            return
        }
        if checksConflicts,
           !confirmation.confirmPick(candidate, sourceID: sourceID, editsDraft: editsDraft) {
            return
        }
        onChange(candidate)
    }
}
