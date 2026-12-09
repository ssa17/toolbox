import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Tab 3: Profiles (Visual Click-a-Square Profile Builder)

    @ViewBuilder
    var profilesTab: some View {
        if let draft = uiState.editingProfileDraft {
            profileDraftEditor(draft: draft)
        } else {
            displayConnectSection
            profilesListSection
        }
    }

    @ViewBuilder
    var displayConnectSection: some View {
        let cfg = configManager.config.windowSnapper
        let profiles = cfg.profiles
        let hasThreeDisplayProfile = profiles.contains { $0.maxDisplayCount >= 3 }
        let connected = displayRegistry.connectedDisplays
        let hasMultipleConnected = connected.count >= 2 || DisplayRegistry.onlineDisplayIDs().count >= 2
        let setupSummary: String = {
            if connected.isEmpty { return "No displays detected" }
            let names = connected.map(\.signature.localizedName).joined(separator: " + ")
            return "\(connected.count) \(connected.count == 1 ? "Display" : "Displays") Connected · \(names)"
        }()

        FeatureSection(
            "Display Connect & Auto-Setup",
            subtitle: "Control how macOS arranges newly plugged-in monitors and which profile auto-applies."
        ) {
            HStack(spacing: 8) {
                Image(systemName: connected.count >= 2 ? "display.2" : "display")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                Text(setupSummary)
                    .toolboxFont(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if connected.count >= 2 {
                    Button {
                        module.identifyDisplays()
                    } label: {
                        Label("Identify", systemImage: "viewfinder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()
                }
                if let autoID = cfg.autoApplyProfileID,
                   let autoProfile = profiles.first(where: { $0.id == autoID }) {
                    StatusBadge(text: "Auto: \(autoProfile.name)", color: .teal)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))

            Divider()

            SettingRow(
                "On display connect",
                subtitle: cfg.displayConnectMode.explanation
            ) {
                HStack(spacing: 8) {
                    ToolboxSegmentedControl(
                        options: Array(DisplayConnectMode.allCases),
                        selection: Binding(
                            get: { configManager.config.windowSnapper.displayConnectMode },
                            set: { configManager.config.windowSnapper.displayConnectMode = $0 }
                        ),
                        accentColor: module.accentColor,
                        label: { $0.label }
                    )

                    if cfg.displayConnectMode != .systemDefault && hasMultipleConnected {
                        Button("Apply Now") {
                            module.applyDisplayConnectModeNow()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()
                    }
                }
            }

            Divider()

            SettingRow(
                "Auto-apply profile",
                subtitle: "Automatically applies this profile's matching 1, 2, or 3-display layout whenever displays change."
            ) {
                Picker(
                    "",
                    selection: Binding<String?>(
                        get: { configManager.config.windowSnapper.autoApplyProfileID },
                        set: { configManager.config.windowSnapper.autoApplyProfileID = $0 }
                    )
                ) {
                    Text("Off (Manual Only)").tag(String?.none)
                    ForEach(profiles) { profile in
                        Text(profile.name).tag(Optional(profile.id))
                    }
                }
                .labelsHidden()
                .frame(width: 200)
                .pointerCursor()
            }

            if connected.count >= 3 || hasThreeDisplayProfile {
                Divider()

                SettingRow(
                    "External display order",
                    subtitle: "Quickly swap which external monitor acts as External 1 vs External 2 in 3-display layouts."
                ) {
                    HStack(spacing: 8) {
                        StatusBadge(
                            text: cfg.swapExternalDisplays ? "Swapped" : "Default",
                            color: cfg.swapExternalDisplays ? .orange : .secondary
                        )
                        Button {
                            module.swapExternalDisplays()
                        } label: {
                            Label("Swap External 1 & 2", systemImage: "arrow.left.arrow.right")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()
                    }
                }
            }
        }
    }

    @ViewBuilder
    var profilesListSection: some View {
        FeatureSection(
            "Workspace Profiles",
            subtitle: "Launch and arrange assigned apps into a saved multi-window layout in one click, via hotkey, or when connecting a display."
        ) {
            HStack(spacing: 10) {
                Button {
                    beginBlankProfileDraft()
                } label: {
                    Label("New Profile", systemImage: "plus")
                }
                .buttonStyle(.toolboxProminent)
                .controlSize(.regular)
                .pointerCursor()

                Menu("Starter…") {
                    ForEach(WorkspaceProfile.defaultTemplates) { template in
                        Button(template.name) {
                            beginStarterProfileDraft(template)
                        }
                    }
                }
                .menuStyle(.borderedButton)
                .controlSize(.regular)
                .fixedSize()
                .pointerCursor()

                Spacer(minLength: 0)
            }

            if configManager.config.windowSnapper.profiles.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Start with a Template Profile")
                        .toolboxFont(.callout.weight(.semibold))
                    Text("Click a starter profile below or press New Profile to pick a layout and assign apps to each position.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)

                    ToolboxAdaptiveCardGrid(wideColumns: 3, narrowColumns: 1, wideMinWidth: 520, spacing: 10) {
                        ForEach(WorkspaceProfile.defaultTemplates) { template in
                            SelectableOptionCard(
                                title: template.name,
                                subtitle: template.appRules.map(\.appName).joined(separator: " · "),
                                symbolName: template.symbolName,
                                accentColor: module.accentColor,
                                badge: "+ Customize",
                                isSelected: false,
                                isCompact: true
                            ) {
                                beginStarterProfileDraft(template)
                            }
                        }
                    }
                }
            } else {
                ForEach(configManager.config.windowSnapper.profiles.indices, id: \.self) { idx in
                    Divider()
                    profileCardRow(index: idx)
                }
            }
        }
    }

    func beginBlankProfileDraft() {
        let count = configManager.config.windowSnapper.profiles.count + 1
        let defaultDisplay = displayRegistry.mainDisplay() ?? displayRegistry.connectedDisplays.first
        let defaultSig = defaultDisplay?.signature ?? DisplaySignature(localizedName: "Main Display")
        let preset: DisplayPresetKind = .leftMainRightStack
        var draft = WorkspaceProfile(
            name: "Workspace \(count)",
            symbolName: "sparkles.rectangle.stack",
            displayLayoutOverrides: [
                DisplayLayoutConfig(
                    display: defaultSig,
                    presetID: preset.rawValue,
                    division: preset.defaultDivision
                )
            ]
        )
        draft.ensureVariantsUpToMaxDisplayCount()
        uiState.editingProfileDraft = draft
        uiState.isCreatingNewProfile = true
        uiState.showProfileTemplatePicker = true
        uiState.showProfileBehaviorOptions = false
        uiState.editingVariantDisplayCount = min(max(displayRegistry.connectedDisplays.count, 1), draft.maxDisplayCount)
        uiState.editingDisplayRole = .main
        uiState.draftAutoApplyOnConnect = false
    }

    func beginStarterProfileDraft(_ template: WorkspaceProfile) {
        var copy = template
        copy.id = UUID().uuidString
        copy.ensureVariantsUpToMaxDisplayCount()
        uiState.editingProfileDraft = copy
        uiState.isCreatingNewProfile = true
        uiState.showProfileTemplatePicker = false
        uiState.showProfileBehaviorOptions = false
        uiState.editingVariantDisplayCount = min(max(displayRegistry.connectedDisplays.count, 1), copy.maxDisplayCount)
        uiState.editingDisplayRole = .main
        uiState.draftAutoApplyOnConnect = false
    }

    func beginEditingProfile(_ profile: WorkspaceProfile, initialVariantCount: Int? = nil) {
        var copy = profile
        copy.ensureVariantsUpToMaxDisplayCount()
        uiState.editingProfileDraft = copy
        uiState.isCreatingNewProfile = false
        uiState.showProfileTemplatePicker = false
        uiState.showProfileBehaviorOptions = false
        let fallbackCount = min(max(displayRegistry.connectedDisplays.count, 1), copy.maxDisplayCount)
        uiState.editingVariantDisplayCount = min(max(initialVariantCount ?? fallbackCount, 1), copy.maxDisplayCount)
        uiState.editingDisplayRole = .main
        uiState.draftAutoApplyOnConnect = (configManager.config.windowSnapper.autoApplyProfileID == copy.id)
    }

    func saveEditingProfileDraft() {
        guard var draft = uiState.editingProfileDraft else { return }
        let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            draft.name = "Workspace \(configManager.config.windowSnapper.profiles.count + 1)"
        } else {
            draft.name = trimmed
        }

        draft.ensureVariantsUpToMaxDisplayCount()
        if let v1 = draft.displayVariants.first(where: { $0.displayCount == 1 }) {
            draft.appRules = v1.appRules
        }

        if let existingIdx = configManager.config.windowSnapper.profiles.firstIndex(where: { $0.id == draft.id }) {
            configManager.config.windowSnapper.profiles[existingIdx] = draft
        } else {
            configManager.config.windowSnapper.profiles.append(draft)
        }
        if uiState.draftAutoApplyOnConnect {
            configManager.config.windowSnapper.autoApplyProfileID = draft.id
        } else if configManager.config.windowSnapper.autoApplyProfileID == draft.id {
            configManager.config.windowSnapper.autoApplyProfileID = nil
        }
        uiState.editingProfileDraft = nil
        uiState.isCreatingNewProfile = false
        uiState.showProfileTemplatePicker = false
        uiState.showProfileBehaviorOptions = false
        HUDToast.shared.show(
            title: "Saved \(draft.name)",
            subtitle: "Ready to apply",
            symbol: "checkmark.circle.fill",
            tint: .green
        )
    }

    func cancelEditingProfileDraft() {
        if overlayController.isEditingOnScreen {
            overlayController.endOnScreenEditor()
        }
        uiState.editingProfileDraft = nil
        uiState.isCreatingNewProfile = false
        uiState.showProfileTemplatePicker = false
        uiState.showProfileBehaviorOptions = false
    }

    func profileCardRow(index: Int) -> some View {
        let profile = configManager.config.windowSnapper.profiles[index]
        let isActive = configManager.config.windowSnapper.activeProfileID == profile.id
        let isAutoApply = configManager.config.windowSnapper.autoApplyProfileID == profile.id
        let readableAccent = ToolboxTheme.readableAccentText(for: module.accentColor)
        let connectedCount = max(displayRegistry.connectedDisplays.count, 1)

        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    profileCardHeaderButton(profile: profile, isActive: isActive, readableAccent: readableAccent)
                    profileCardActionButtons(profile: profile, index: index)
                }

                VStack(alignment: .leading, spacing: 10) {
                    profileCardHeaderButton(profile: profile, isActive: isActive, readableAccent: readableAccent)
                    profileCardActionButtons(profile: profile, index: index)
                }
            }

            if profile.maxDisplayCount > 1 {
                HStack(spacing: 6) {
                    Text("Views:")
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(1...profile.maxDisplayCount, id: \.self) { count in
                        let isMatched = count == min(connectedCount, profile.maxDisplayCount)
                        let variantApps = profile.effectiveAppRules(forDisplayCount: count).count
                        Button {
                            beginEditingProfile(profile, initialVariantCount: count)
                        } label: {
                            HStack(spacing: 4) {
                                if isMatched {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 5, height: 5)
                                }
                                Text("\(count) \(count == 1 ? "Display" : "Displays")")
                                    .toolboxFont(.caption2.weight(isMatched ? .semibold : .medium))
                                if variantApps > 0 {
                                    Text("· \(variantApps)")
                                        .toolboxFont(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                isMatched ? module.accentColor.opacity(0.14) : Color.primary.opacity(0.05),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isMatched ? module.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                    lineWidth: 1
                                )
                            )
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .pointerCursor()
                    }
                    Spacer(minLength: 0)
                }
            }

            Divider()

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    profileCardAppsSummary(profile: profile)
                    Spacer(minLength: 8)
                    profileCardShortcutControl(profile: profile)
                }

                VStack(alignment: .leading, spacing: 8) {
                    profileCardAppsSummary(profile: profile)
                    HStack {
                        Spacer(minLength: 0)
                        profileCardShortcutControl(profile: profile)
                    }
                }
            }
        }
        .padding(11)
        .background(
            isActive ? module.accentColor.opacity(0.05) : Color.primary.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isAutoApply ? Color.teal.opacity(0.45) : Color.primary.opacity(0.09),
                    lineWidth: 1
                )
        )
    }

    func profileCardHeaderButton(
        profile: WorkspaceProfile,
        isActive: Bool,
        readableAccent: Color
    ) -> some View {
        let connectedCount = max(displayRegistry.connectedDisplays.count, 1)
        let matchedPreset: DisplayPresetKind = profile.resolvedVariant(forDisplayCount: connectedCount)?.layout(for: .main).presetKind
            ?? profile.displayLayoutOverrides.first?.presetKind
            ?? .halves

        return Button {
            beginEditingProfile(profile)
        } label: {
            HStack(spacing: 12) {
                TemplateMiniThumbnailView(
                    preset: matchedPreset,
                    cellFill: module.accentColor.opacity(isActive ? 0.52 : 0.34),
                    cellStroke: readableAccent.opacity(0.85),
                    padding: 5,
                    cellGap: 1.5
                )
                .frame(width: 48, height: 32)
                .background(
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if profile.maxDisplayCount > 1 {
                            StatusBadge(text: "1–\(profile.maxDisplayCount) Displays", color: module.accentColor)
                        } else if let mainSlot = profile.resolvedVariant(forDisplayCount: 1)?.layout(for: .main) {
                            StatusBadge(
                                text: mainSlot.hasCustomDividerProportions
                                    ? "\(mainSlot.presetKind.label) · Adjusted"
                                    : mainSlot.presetKind.label,
                                color: module.accentColor
                            )
                        } else if let firstOverride = profile.displayLayoutOverrides.first {
                            StatusBadge(
                                text: firstOverride.hasCustomDividerProportions
                                    ? "\(firstOverride.presetKind.label) · Adjusted"
                                    : firstOverride.presetKind.label,
                                color: module.accentColor
                            )
                        }
                        if isActive {
                            StatusBadge(text: "Active", color: .green)
                        }
                        if configManager.config.windowSnapper.autoApplyProfileID == profile.id {
                            StatusBadge(text: "Auto-Apply", color: .teal)
                        } else if profile.topologyTriggerMode != .off {
                            StatusBadge(text: profile.topologyTriggerMode.label, color: .teal)
                        }
                    }
                    let effectiveRules = profile.effectiveAppRules(forDisplayCount: displayRegistry.connectedDisplays.count)
                    Text(
                        effectiveRules.isEmpty
                            ? "Layout only · click Edit to assign applications"
                            : "\(effectiveRules.count) app\(effectiveRules.count == 1 ? "" : "s") assigned"
                    )
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .pointerCursor()
    }

    func profileCardActionButtons(profile: WorkspaceProfile, index: Int) -> some View {
        let canRestore = module.restoreAvailableProfileID == profile.id
        let isAutoApply = configManager.config.windowSnapper.autoApplyProfileID == profile.id
        let isActive = configManager.config.windowSnapper.activeProfileID == profile.id
        let isBusy = profileEngine.isApplyingProfile || profileEngine.isRestoringWorkspace

        return HStack(spacing: 6) {
            Button("Edit") {
                beginEditingProfile(profile)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .pointerCursor()

            if canRestore || (profileEngine.isRestoringWorkspace && isActive) {
                Button {
                    module.restorePreviousWorkspace()
                } label: {
                    if profileEngine.isRestoringWorkspace && isActive {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Restoring…")
                        }
                    } else {
                        Label("Restore", systemImage: "arrow.uturn.backward")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Restore windows and hidden apps to their previous layout")
                .disabled(isBusy)
                .pointerCursor(!isBusy)
            }

            Button {
                module.applyProfileDirectly(profile)
            } label: {
                if profileEngine.isApplyingProfile && isActive {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Applying…")
                    }
                } else {
                    Text("Apply")
                }
            }
            .buttonStyle(.toolboxProminent)
            .controlSize(.regular)
            .disabled(isBusy)
            .pointerCursor(!isBusy)

            Menu {
                Button {
                    configManager.config.windowSnapper.autoApplyProfileID = isAutoApply ? nil : profile.id
                } label: {
                    Label(
                        isAutoApply ? "Turn Off Auto-Apply" : "Set as Auto-Apply",
                        systemImage: isAutoApply ? "bolt.slash" : "bolt.fill"
                    )
                }

                Button {
                    module.previewProfile(profile, duration: 3.0)
                } label: {
                    Label("Preview on Screen (3s)", systemImage: "eye")
                }

                if isActive && displayRegistry.connectedDisplays.count >= 3 {
                    Button {
                        module.swapExternalDisplays()
                    } label: {
                        Label("Swap External 1 & 2", systemImage: "arrow.left.arrow.right")
                    }
                }

                Divider()

                Button(role: .destructive) {
                    let removedID = profile.id
                    configManager.config.windowSnapper.profiles.remove(at: index)
                    if configManager.config.windowSnapper.activeProfileID == removedID {
                        configManager.config.windowSnapper.activeProfileID = nil
                    }
                    if configManager.config.windowSnapper.autoApplyProfileID == removedID {
                        configManager.config.windowSnapper.autoApplyProfileID = nil
                    }
                } label: {
                    Label("Delete Profile", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderedButton)
            .controlSize(.regular)
            .fixedSize()
            .pointerCursor()
        }
    }

    @ViewBuilder
    func profileCardAppsSummary(profile: WorkspaceProfile) -> some View {
        let effectiveRules = profile.effectiveAppRules(forDisplayCount: displayRegistry.connectedDisplays.count)
        if effectiveRules.isEmpty {
            Text("No apps assigned · click Edit")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 6) {
                ForEach(effectiveRules.prefix(4)) { rule in
                    HStack(spacing: 5) {
                        appIconView(bundleIdentifier: rule.bundleIdentifier, size: 14)
                        Text(rule.appName)
                            .toolboxFont(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.05), in: Capsule())
                }
                if effectiveRules.count > 4 {
                    Text("+\(effectiveRules.count - 4)")
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                }
            }
        }
    }

    func profileCardShortcutControl(profile: WorkspaceProfile) -> some View {
        HStack(spacing: 8) {
            Text("Shortcut")
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ShortcutRecorderView(
                shortcut: profile.shortcut,
                sourceID: "window_snapper.profile.\(profile.id)",
                registrationKey: "window_snapper.profile.\(profile.id)",
                accentColor: module.accentColor
            ) { newShortcut in
                if let idx = configManager.config.windowSnapper.profiles.firstIndex(where: { $0.id == profile.id }) {
                    configManager.config.windowSnapper.profiles[idx].shortcut = newShortcut
                }
            }
        }
    }

}
