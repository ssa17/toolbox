import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Profiles

    @ViewBuilder
    var profilesTab: some View {
        if let draft = uiState.editingProfileDraft {
            profileDraftEditor(draft: draft)
        } else {
            displayConnectSection
            profilesListSection
            profileOptionsSection
        }
    }

    func autoApplyState(in profiles: [WorkspaceProfile]) -> AutoApplyOnConnectState {
        AutoApplyOnConnectState.resolve(
            profiles: profiles,
            autoApplyProfileID: configManager.config.windowSnapper.autoApplyProfileID,
            awaitingProfilePick: uiState.awaitingAutoApplyProfilePick
        )
    }

    func autoApplyToggle(profiles: [WorkspaceProfile]) -> some View {
        let state = autoApplyState(in: profiles)
        return Toggle(
            "",
            isOn: Binding<Bool>(
                get: { state.isToggleOn },
                set: { enabled in
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if enabled {
                            guard !profiles.isEmpty else { return }
                            uiState.awaitingAutoApplyProfilePick = true
                        } else {
                            uiState.awaitingAutoApplyProfilePick = false
                            configManager.config.windowSnapper.autoApplyProfileID = nil
                        }
                    }
                }
            )
        )
        .labelsHidden()
        .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
        .disabled(profiles.isEmpty)
        .help(
            profiles.isEmpty
                ? "Create a profile first"
                : (state.isToggleOn ? "Turn off automatic apply on display connect" : "Turn on and choose a profile to apply when a display connects")
        )
        .pointerCursor(!profiles.isEmpty)
    }

    func selectAutoApplyProfile(_ profile: WorkspaceProfile) {
        withAnimation(.easeInOut(duration: 0.14)) {
            configManager.config.windowSnapper.autoApplyProfileID = profile.id
            uiState.awaitingAutoApplyProfilePick = false
        }
    }

    func autoApplyProfilePicker(
        profiles: [WorkspaceProfile],
        state: AutoApplyOnConnectState,
        width: CGFloat = 210
    ) -> some View {
        let selected = state.selectedProfile
        return ToolboxDropdownMenu(
            title: selected?.name ?? "Choose a profile…",
            isPlaceholder: selected == nil,
            symbolName: selected != nil ? "sparkles.rectangle.stack" : "cursorarrow.click",
            accentColor: state.needsProfilePick ? module.accentColor : .teal,
            isEmphasized: state.needsProfilePick,
            width: width
        ) {
            profiles.map { profile in
                ToolboxMenuItem.action(
                    title: profile.name,
                    symbolName: profile.symbolName,
                    isSelected: selected?.id == profile.id
                ) {
                    selectAutoApplyProfile(profile)
                }
            }
        }
        .disabled(profiles.isEmpty)
        .help(
            profiles.isEmpty
                ? "Create a profile first"
                : "Choose which profile runs when a display connects"
        )
    }

    @ViewBuilder
    var profilesListSection: some View {
        let profiles = configManager.config.windowSnapper.profiles

        FeatureSection(
            "Profiles",
            subtitle: "Open and arrange a set of apps in one click, with a shortcut, or when a display connects."
        ) {
            let countView = Group {
                if profiles.isEmpty {
                    Text("Pick a starter below or create a blank profile.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    StatusBadge(
                        text: "\(profiles.count) \(profiles.count == 1 ? "profile" : "profiles")",
                        color: module.accentColor
                    )
                }
            }

            let actions = HStack(spacing: 8) {
                ToolboxMenuButton(title: "Start from…", symbolName: "sparkles") {
                    WorkspaceProfile.defaultTemplates.map { template in
                        ToolboxMenuItem.action(
                            title: template.name,
                            symbolName: template.symbolName
                        ) {
                            beginStarterProfileDraft(template)
                        }
                    }
                }
                .controlSize(.regular)
                .help("Start from a ready-made profile")

                Button {
                    beginBlankProfileDraft()
                } label: {
                    Label("New Profile", systemImage: "plus")
                }
                .buttonStyle(.toolboxProminent)
                .controlSize(.regular)
                .pointerCursor()
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    countView
                    Spacer(minLength: 8)
                    actions
                }
                VStack(alignment: .leading, spacing: 10) {
                    countView
                    actions
                }
            }

            if profiles.isEmpty {
                Divider()
                ToolboxAdaptiveCardGrid(wideColumns: 3, narrowColumns: 1, wideMinWidth: 520, spacing: 10) {
                    ForEach(WorkspaceProfile.defaultTemplates) { template in
                        SelectableOptionCard(
                            title: template.name,
                            subtitle: template.appRules.map(\.appName).joined(separator: " · "),
                            symbolName: template.symbolName,
                            accentColor: module.accentColor,
                            badge: "Customize",
                            isSelected: false,
                            isCompact: true
                        ) {
                            beginStarterProfileDraft(template)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(profiles.indices, id: \.self) { idx in
                        profileCardRow(index: idx)
                    }
                }
            }
        }
        .alert(
            uiState.pendingDeleteProfile.map { "Delete \"\($0.name)\"?" } ?? "",
            isPresented: Binding(
                get: { uiState.pendingDeleteProfile != nil },
                set: { if !$0 { uiState.pendingDeleteProfile = nil } }
            ),
            presenting: uiState.pendingDeleteProfile
        ) { profile in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                deleteProfile(profile)
            }
        } message: { _ in
            Text("Its layouts, app assignments, and shortcut will be removed.")
        }
    }

    func deleteProfile(_ profile: WorkspaceProfile) {
        let removedID = profile.id
        configManager.config.windowSnapper.profiles.removeAll { $0.id == removedID }
        if configManager.config.windowSnapper.activeProfileID == removedID {
            configManager.config.windowSnapper.activeProfileID = nil
        }
        if configManager.config.windowSnapper.autoApplyProfileID == removedID {
            configManager.config.windowSnapper.autoApplyProfileID = nil
            uiState.awaitingAutoApplyProfilePick = false
        }
        if configManager.config.windowSnapper.profiles.isEmpty {
            uiState.awaitingAutoApplyProfilePick = false
        }
        if uiState.pendingDeleteProfile?.id == removedID {
            uiState.pendingDeleteProfile = nil
        }
    }

    /// Display-connect options sit at the top of the Profiles tab: they are the
    /// profile settings people look for most.
    @ViewBuilder
    var displayConnectSection: some View {
        let cfg = configManager.config.windowSnapper
        let profiles = cfg.profiles
        let connected = displayRegistry.connectedDisplays
        let hasMultipleConnected = connected.count >= 2 || DisplayRegistry.onlineDisplayIDs().count >= 2
        let showsExternalOrder = connected.count >= 3 || profiles.contains { $0.maxDisplayCount >= 3 }
        let state = autoApplyState(in: profiles)

        FeatureSection("When a Display Connects") {
            VStack(alignment: .leading, spacing: 10) {
                SettingRow(
                    "Apply a profile automatically",
                    subtitle: {
                        switch state {
                        case .unavailable:
                            return "Create a profile below to apply one automatically when a display connects."
                        case .off:
                            return "Automatically open and arrange a chosen profile when a display connects."
                        case .awaitingProfilePick:
                            return "Pick a profile below to run automatically when a display connects."
                        case .active(let profile):
                            return "Automatically opens and arranges \(profile.name) when a display connects."
                        }
                    }()
                ) {
                    autoApplyToggle(profiles: profiles)
                }

                if state.isToggleOn {
                    let pickerLabel = HStack(spacing: 10) {
                        Image(systemName: "bolt.fill")
                            .toolboxFont(.system(size: 11, weight: .bold))
                            .foregroundStyle(state.needsProfilePick ? readableAccent : Color.teal)
                            .frame(width: 24, height: 24)
                            .background(
                                (state.needsProfilePick ? module.accentColor.opacity(0.16) : Color.teal.opacity(0.16)),
                                in: Circle()
                            )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Profile to apply")
                                .toolboxFont(.callout.weight(.medium))
                            Text(
                                state.needsProfilePick
                                    ? "Choose which profile runs automatically when a display connects."
                                    : "Runs its matching 1, 2, or 3-display layout automatically."
                            )
                            .toolboxFont(.caption)
                            .foregroundStyle(state.needsProfilePick ? readableAccent : .secondary)
                        }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            pickerLabel
                            Spacer(minLength: 8)
                            autoApplyProfilePicker(profiles: profiles, state: state, width: 215)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            pickerLabel
                            autoApplyProfilePicker(profiles: profiles, state: state, width: 215)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                state.needsProfilePick ? readableAccent.opacity(0.42) : Color.teal.opacity(0.32),
                                lineWidth: 1
                            )
                    )
                }
            }
            .animation(.easeInOut(duration: 0.16), value: state.isToggleOn)

            Divider()

            SettingRow("Arrange displays", subtitle: cfg.displayConnectMode.explanation) {
                HStack(spacing: 8) {
                    ToolboxSegmentedControl(
                        options: Array(DisplayConnectMode.allCases),
                        selection: Binding(
                            get: { configManager.config.windowSnapper.displayConnectMode },
                            set: { configManager.config.windowSnapper.displayConnectMode = $0 }
                        ),
                        accentColor: module.accentColor,
                        label: { $0.shortLabel },
                        helpText: { $0.label }
                    )

                    if cfg.displayConnectMode != .systemDefault && hasMultipleConnected {
                        Button("Apply Now") {
                            module.applyDisplayConnectModeNow()
                        }
                        .buttonStyle(.toolboxSecondary)
                        .controlSize(.regular)
                        .pointerCursor()
                    }
                }
            }

            if showsExternalOrder {
                Divider()

                SettingRow(
                    "External display order",
                    subtitle: cfg.swapExternalDisplays
                        ? "Swapped: External 1 and 2 trade places in 3-display layouts."
                        : "Which monitor counts as External 1 or 2 in 3-display layouts."
                ) {
                    HStack(spacing: 8) {
                        if connected.count >= 2 {
                            Button {
                                module.identifyDisplays()
                            } label: {
                                Label("Identify", systemImage: "viewfinder")
                            }
                            .buttonStyle(.toolboxSecondary)
                            .controlSize(.regular)
                            .help("Show each display's name on screen")
                            .pointerCursor()
                        }
                        Button {
                            module.swapExternalDisplays()
                        } label: {
                            Label("Swap", systemImage: "arrow.left.arrow.right")
                        }
                        .buttonStyle(.toolboxSecondary)
                        .controlSize(.regular)
                        .help("Swap External 1 and 2")
                        .pointerCursor()
                    }
                }
            }
        }
    }

    @ViewBuilder
    var profileOptionsSection: some View {
        FeatureSection("Options") {
            restoreProfileShortcutSettingRow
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
        uiState.editingVariantDisplayCount = min(max(displayRegistry.connectedDisplays.count, 1), draft.maxDisplayCount)
        uiState.editingDisplayRole = .main
    }

    func beginStarterProfileDraft(_ template: WorkspaceProfile) {
        var copy = template
        copy.id = UUID().uuidString
        copy.ensureVariantsUpToMaxDisplayCount()
        uiState.editingProfileDraft = copy
        uiState.isCreatingNewProfile = true
        uiState.showProfileTemplatePicker = false
        uiState.editingVariantDisplayCount = min(max(displayRegistry.connectedDisplays.count, 1), copy.maxDisplayCount)
        uiState.editingDisplayRole = .main
    }

    func beginEditingProfile(_ profile: WorkspaceProfile, initialVariantCount: Int? = nil) {
        var copy = profile
        copy.ensureVariantsUpToMaxDisplayCount()
        uiState.editingProfileDraft = copy
        uiState.isCreatingNewProfile = false
        uiState.showProfileTemplatePicker = false
        let fallbackCount = min(max(displayRegistry.connectedDisplays.count, 1), copy.maxDisplayCount)
        uiState.editingVariantDisplayCount = min(max(initialVariantCount ?? fallbackCount, 1), copy.maxDisplayCount)
        uiState.editingDisplayRole = .main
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
        uiState.editingProfileDraft = nil
        uiState.isCreatingNewProfile = false
        uiState.showProfileTemplatePicker = false
        HUDToast.shared.show(
            title: "Saved \(draft.name)",
            subtitle: "Ready to apply",
            symbol: "checkmark.circle.fill",
            tone: .success
        )
    }

    func cancelEditingProfileDraft() {
        if overlayController.isEditingOnScreen {
            overlayController.endOnScreenEditor()
        }
        uiState.editingProfileDraft = nil
        uiState.isCreatingNewProfile = false
        uiState.showProfileTemplatePicker = false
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
                    profileCardActionButtons(profile: profile)
                }

                VStack(alignment: .leading, spacing: 10) {
                    profileCardHeaderButton(profile: profile, isActive: isActive, readableAccent: readableAccent)
                    profileCardActionButtons(profile: profile)
                }
            }

            if profile.maxDisplayCount > 1 {
                HStack(spacing: 6) {
                    Text("Displays:")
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
                            .menuRowHover(cornerRadius: 999, fillOpacity: 0.06, borderOpacity: 0.16)
                        }
                        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.97, pressOpacity: 0.9))
                        .focusEffectDisabled()
                        .pointerCursor()
                    }
                    Spacer(minLength: 0)
                }
            }

            Divider()
                .opacity(0.65)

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
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isActive ? module.accentColor.opacity(0.055) : Color.primary.opacity(0.03))
                .overlay {
                    if isActive {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [module.accentColor.opacity(0.06), .clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isAutoApply
                        ? Color.teal.opacity(0.45)
                        : (isActive ? module.accentColor.opacity(0.32) : Color.primary.opacity(0.10)),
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
                        .strokeBorder(isActive ? readableAccent.opacity(0.35) : Color.primary.opacity(0.16), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isActive {
                            StatusBadge(text: "Active", color: .green)
                        }
                        if configManager.config.windowSnapper.autoApplyProfileID == profile.id {
                            StatusBadge(text: "On Connect", color: .teal)
                                .help("Applied automatically when a display connects")
                        } else if profile.topologyTriggerMode != .off {
                            StatusBadge(text: profile.topologyTriggerMode.label, color: .teal)
                        }
                    }
                    Text(profileLayoutSummary(profile))
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .menuRowHover(cornerRadius: 8, fillOpacity: 0.05, borderOpacity: 0.10)
            .padding(.horizontal, -5)
            .padding(.vertical, -3)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Edit \(profile.name)")
        .pointerCursor()
    }

    func profileLayoutSummary(_ profile: WorkspaceProfile) -> String {
        let connectedCount = max(displayRegistry.connectedDisplays.count, 1)
        let slot = profile.resolvedVariant(forDisplayCount: min(connectedCount, profile.maxDisplayCount))?.layout(for: .main)
        let layoutText: String
        if let slot {
            layoutText = slot.hasCustomDividerProportions ? "\(slot.presetKind.label) · Adjusted" : slot.presetKind.label
        } else if let firstOverride = profile.displayLayoutOverrides.first {
            layoutText = firstOverride.hasCustomDividerProportions
                ? "\(firstOverride.presetKind.label) · Adjusted"
                : firstOverride.presetKind.label
        } else {
            layoutText = DisplayPresetKind.halves.label
        }
        if profile.maxDisplayCount > 1 {
            return "\(layoutText) · 1–\(profile.maxDisplayCount) displays"
        }
        return layoutText
    }

    func profileCardActionButtons(profile: WorkspaceProfile) -> some View {
        let canRestore = module.restoreAvailableProfileID == profile.id
        let isActive = configManager.config.windowSnapper.activeProfileID == profile.id
        let isBusy = profileEngine.isApplyingProfile || profileEngine.isRestoringWorkspace

        return HStack(spacing: 7) {
            Button {
                module.previewProfile(profile, duration: 3.0)
            } label: {
                Image(systemName: "eye")
                    .toolboxFont(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.toolboxSecondaryIcon)
            .controlSize(.regular)
            .help("Preview layout on screen (3s)")
            .accessibilityLabel("Preview \(profile.name)")
            .pointerCursor()

            if isActive && displayRegistry.connectedDisplays.count >= 3 {
                Button {
                    module.swapExternalDisplays()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .toolboxFont(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.toolboxSecondaryIcon)
                .controlSize(.regular)
                .help("Swap External 1 & 2")
                .accessibilityLabel("Swap External 1 and 2")
                .pointerCursor()
            }

            Button {
                beginEditingProfile(profile)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .buttonStyle(.toolboxSecondary)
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
                .buttonStyle(.toolboxSecondary)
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

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 1)

            Button {
                uiState.pendingDeleteProfile = profile
            } label: {
                Image(systemName: "trash")
                    .toolboxFont(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.toolboxDestructiveIcon)
            .controlSize(.regular)
            .help("Delete \(profile.name)")
            .accessibilityLabel("Delete \(profile.name)")
            .pointerCursor()
        }
    }

    @ViewBuilder
    func profileCardAppsSummary(profile: WorkspaceProfile) -> some View {
        let effectiveRules = profile.effectiveAppRules(forDisplayCount: displayRegistry.connectedDisplays.count)
        if effectiveRules.isEmpty {
            Text("No apps yet · click Edit to add some")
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
                    .padding(.vertical, 3.5)
                    .background(Color.primary.opacity(0.05), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
                }
                if effectiveRules.count > 4 {
                    Text("+\(effectiveRules.count - 4)")
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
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
                accentColor: module.accentColor,
                prefersCompactLayout: true
            ) { newShortcut in
                if let idx = configManager.config.windowSnapper.profiles.firstIndex(where: { $0.id == profile.id }) {
                    configManager.config.windowSnapper.profiles[idx].shortcut = newShortcut
                }
            }
        }
    }

}
