import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Visual Profile Draft Editor

    func resolvedBuilderDisplay(for role: ProfileDisplayRole) -> (display: ConnectedDisplay, isPhysicallyConnected: Bool) {
        let roles = DisplayRegistry.assignLogicalRoles(
            for: displayRegistry.connectedDisplays,
            swapExternalDisplays: configManager.config.windowSnapper.swapExternalDisplays
        )
        if let matched = roles[role] {
            return (matched, true)
        }
        return (
            ConnectedDisplay(
                displayID: role == .main ? 1 : (role == .external1 ? 2 : 3),
                signature: DisplaySignature(
                    localizedName: "\(role.label) (Preview)",
                    arrangementIndex: role == .main ? 0 : (role == .external1 ? 1 : 2)
                ),
                frameAppKit: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                visibleFrameAppKit: CGRect(x: 0, y: 0, width: 1920, height: 1055),
                frameAX: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                usableAppKit: CGRect(x: 0, y: 0, width: 1920, height: 1055),
                usableAX: CGRect(x: 0, y: 25, width: 1920, height: 1055),
                safeAreaInsets: SafeAreaInsets(),
                isMain: role == .main,
                primaryScreenHeight: 1080
            ),
            false
        )
    }

    @ViewBuilder
    func profileDraftEditor(draft: WorkspaceProfile) -> some View {
        let variantCount = min(max(uiState.editingVariantDisplayCount, 1), draft.maxDisplayCount)
        let allowedRoles = ProfileDisplayRole.roles(forDisplayCount: variantCount)
        let activeRole = allowedRoles.contains(uiState.editingDisplayRole) ? uiState.editingDisplayRole : .main
        let builderTarget = resolvedBuilderDisplay(for: activeRole)
        let builderDisplay = builderTarget.display
        let activeVariant = draft.displayVariants.first(where: { $0.displayCount == variantCount })
            ?? ProfileDisplayVariant(displayCount: variantCount)
        let slotLayout = activeVariant.layout(for: activeRole)
        let activeLayout = slotLayout.asDisplayLayoutConfig(for: builderDisplay.signature)
        let resolvedZones = SnapGeometry.resolveZones(
            layout: activeLayout,
            usableAXRect: builderDisplay.usableAX,
            primaryScreenHeight: builderDisplay.primaryScreenHeight,
            gaps: configManager.config.windowSnapper.gaps
        )
        let editorTitle = uiState.isCreatingNewProfile
            ? "New Profile"
            : "Edit Profile: \(draft.name.isEmpty ? "Untitled" : draft.name)"

        FeatureSection(
            editorTitle,
            subtitle: "Choose a display setup, pick a layout, and click or drag apps into screen zones."
        ) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    TextField(
                        "Workspace Name",
                        text: Binding(
                            get: { uiState.editingProfileDraft?.name ?? draft.name },
                            set: { uiState.editingProfileDraft?.name = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)

                    Spacer()

                    Button {
                        module.previewProfile(draft, duration: 3.0)
                    } label: {
                        Image(systemName: "eye")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .help("Preview layout on screen (3s)")
                    .pointerCursor()

                    Button("Cancel") {
                        cancelEditingProfileDraft()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .pointerCursor()

                    Button {
                        saveEditingProfileDraft()
                    } label: {
                        Label("Save", systemImage: "checkmark")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .pointerCursor()

                    Button {
                        saveEditingProfileDraft(andApply: true)
                    } label: {
                        Label("Save & Apply", systemImage: "play.fill")
                    }
                    .buttonStyle(.toolboxProminent)
                    .controlSize(.regular)
                    .pointerCursor()
                }

                VStack(alignment: .leading, spacing: 10) {
                    TextField(
                        "Workspace Name",
                        text: Binding(
                            get: { uiState.editingProfileDraft?.name ?? draft.name },
                            set: { uiState.editingProfileDraft?.name = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)

                    HStack(spacing: 8) {
                        Spacer()
                        Button {
                            module.previewProfile(draft, duration: 3.0)
                        } label: {
                            Image(systemName: "eye")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .help("Preview layout on screen (3s)")
                        .pointerCursor()

                        Button("Cancel") {
                            cancelEditingProfileDraft()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()

                        Button {
                            saveEditingProfileDraft()
                        } label: {
                            Label("Save", systemImage: "checkmark")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()

                        Button {
                            saveEditingProfileDraft(andApply: true)
                        } label: {
                            Label("Save & Apply", systemImage: "play.fill")
                        }
                        .buttonStyle(.toolboxProminent)
                        .controlSize(.regular)
                        .pointerCursor()
                    }
                }
            }

            Divider()

            // Step 1: Unified Display Setup Views Cards (1, 2, 3 Displays)
            let connectedCount = max(displayRegistry.connectedDisplays.count, 1)
            let currentMatchedCount = min(connectedCount, draft.maxDisplayCount)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("1. Display Setup Views")
                        .toolboxFont(.callout.weight(.semibold))
                    Text("Pick which view to edit, or add 2- and 3-display layouts.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                ToolboxAdaptiveCardGrid(wideColumns: 3, narrowColumns: 1, wideMinWidth: 520, spacing: 10) {
                    ForEach(1...3, id: \.self) { count in
                        let isEnabled = count <= draft.maxDisplayCount
                        let isSelected = isEnabled && variantCount == count
                        let isCurrentSetup = isEnabled && count == currentMatchedCount
                        let variant = draft.displayVariants.first(where: { $0.displayCount == count })
                        let appCount = variant.map { ProfileDisplayVariant.deduplicatedRules($0.appRules).count } ?? 0
                        let mainPresetLabel = variant?.layout(for: .main).presetKind.label ?? "Halves"

                        ProfileVariantSelectionCard(
                            displayCount: count,
                            isEnabled: isEnabled,
                            isSelected: isSelected,
                            isCurrentSetup: isCurrentSetup,
                            canRemove: isEnabled && count == draft.maxDisplayCount && count > 1,
                            appCount: appCount,
                            mainPresetLabel: mainPresetLabel,
                            accentColor: module.accentColor,
                            onSelect: {
                                if !isEnabled {
                                    guard var current = uiState.editingProfileDraft else { return }
                                    current.maxDisplayCount = count
                                    current.ensureVariantsUpToMaxDisplayCount()
                                    uiState.editingProfileDraft = current
                                }
                                uiState.editingVariantDisplayCount = count
                                let nextRoles = ProfileDisplayRole.roles(forDisplayCount: count)
                                if !nextRoles.contains(uiState.editingDisplayRole) {
                                    uiState.editingDisplayRole = .main
                                }
                            },
                            onRemove: {
                                guard var current = uiState.editingProfileDraft else { return }
                                let nextMax = max(1, count - 1)
                                current.maxDisplayCount = nextMax
                                current.ensureVariantsUpToMaxDisplayCount()
                                uiState.editingProfileDraft = current
                                if uiState.editingVariantDisplayCount > nextMax {
                                    uiState.editingVariantDisplayCount = nextMax
                                }
                                let nextRoles = ProfileDisplayRole.roles(forDisplayCount: uiState.editingVariantDisplayCount)
                                if !nextRoles.contains(uiState.editingDisplayRole) {
                                    uiState.editingDisplayRole = .main
                                }
                            }
                        )
                    }
                }
            }

            if variantCount > 1 {
                Divider()

                let rolesMap = DisplayRegistry.assignLogicalRoles(
                    for: displayRegistry.connectedDisplays,
                    swapExternalDisplays: configManager.config.windowSnapper.swapExternalDisplays
                )
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("2. Select Screen to Configure")
                            .toolboxFont(.callout.weight(.semibold))
                        Spacer()
                        if displayRegistry.connectedDisplays.count >= 2 {
                            Button {
                                module.identifyDisplays()
                            } label: {
                                Label("Identify", systemImage: "viewfinder")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointerCursor()
                        }
                        if variantCount == 3 {
                            Button {
                                module.swapExternalDisplays()
                            } label: {
                                Label("Swap External 1 & 2", systemImage: "arrow.left.arrow.right")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointerCursor()
                        }
                    }

                    ToolboxAdaptiveCardGrid(
                        wideColumns: variantCount == 2 ? 2 : 3,
                        narrowColumns: 1,
                        wideMinWidth: 460,
                        spacing: 10
                    ) {
                        ForEach(allowedRoles) { role in
                            let roleLayout = activeVariant.layout(for: role)
                            let roleAppCount = activeVariant.appRules.filter {
                                $0.enabled && ruleMatchesRole($0.targetDisplay, role: role)
                            }.count
                            let connectedName = rolesMap[role]?.signature.localizedName

                            ProfileMonitorSelectorCard(
                                role: role,
                                preset: roleLayout.presetKind,
                                connectedDisplayName: connectedName,
                                appCount: roleAppCount,
                                isSelected: activeRole == role,
                                accentColor: module.accentColor
                            ) {
                                uiState.editingDisplayRole = role
                            }
                        }
                    }
                }
            }

            Divider()

            // Step 3: Interactive Template Squares Canvas + Auto-Collapsing Layout Switcher + Drag Tray
            VStack(alignment: .leading, spacing: 10) {
                let assignedCount = resolvedZones.filter { zone in
                    matchingRuleIndex(in: draft, variantCount: variantCount, role: activeRole, for: zone.id) != nil
                }.count

                let layoutToggleBtn = Button {
                    withAnimation(.easeOut(duration: 0.12)) {
                        uiState.showProfileTemplatePicker.toggle()
                    }
                } label: {
                    Label(
                        uiState.showProfileTemplatePicker ? "Done" : "Layout: \(activeLayout.presetKind.label)",
                        systemImage: uiState.showProfileTemplatePicker ? "chevron.up" : "rectangle.3.group"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .pointerCursor()

                let toolsMenu = Menu {
                    Button {
                        module.captureOpenWindowsForVariant(displayCount: variantCount) { captured in
                            guard var current = uiState.editingProfileDraft else { return }
                            current.ensureVariantsUpToMaxDisplayCount()
                            if let vIdx = current.displayVariants.firstIndex(where: { $0.displayCount == variantCount }) {
                                current.displayVariants[vIdx] = captured
                            }
                            if variantCount == 1 {
                                current.appRules = captured.appRules
                            }
                            uiState.editingProfileDraft = current
                            HUDToast.shared.show(
                                title: "Captured Open Windows",
                                subtitle: "\(captured.appRules.count) app\(captured.appRules.count == 1 ? "" : "s") assigned",
                                symbol: "camera.viewfinder",
                                tint: .green
                            )
                        }
                    } label: {
                        Label("Capture Open Windows", systemImage: "camera.viewfinder")
                    }

                    Button {
                        let copied = DisplayRegistry.layout(
                            for: builderDisplay.signature,
                            in: configManager.config.windowSnapper.displayLayouts
                        ) ?? DisplayLayoutConfig(display: builderDisplay.signature)
                        applyLayoutToDraft(copied, variantCount: variantCount, role: activeRole, on: builderDisplay)
                        HUDToast.shared.show(
                            title: "Copied Layout",
                            subtitle: copied.presetKind.label,
                            symbol: "rectangle.3.group",
                            tint: .indigo
                        )
                    } label: {
                        Label("Copy from Display Zones", systemImage: "rectangle.3.group")
                    }

                    Button {
                        module.beginOnScreenLayoutEditor(
                            for: builderDisplay,
                            initialLayout: activeLayout
                        ) { updated in
                            applyLayoutToDraft(updated, variantCount: variantCount, role: activeRole, on: builderDisplay)
                        }
                    } label: {
                        Label("Adjust Dividers on Screen", systemImage: "slider.horizontal.3")
                    }
                    .disabled(!builderTarget.isPhysicallyConnected)

                    if assignedCount > 0 {
                        Divider()
                        Button(role: .destructive) {
                            clearAllDraftRules(variantCount: variantCount, role: activeRole)
                        } label: {
                            Label("Clear All Apps", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderedButton)
                .controlSize(.regular)
                .fixedSize()
                .pointerCursor()

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(variantCount > 1 ? "3. Assign Apps (\(activeRole.label))" : "2. Assign Apps & Layout")
                            .toolboxFont(.callout.weight(.semibold))
                        StatusBadge(
                            text: "\(assignedCount) of \(resolvedZones.count) filled",
                            color: assignedCount > 0 ? module.accentColor : .secondary
                        )
                        Spacer()
                        layoutToggleBtn
                        toolsMenu
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(variantCount > 1 ? "3. Assign Apps (\(activeRole.label))" : "2. Assign Apps & Layout")
                                .toolboxFont(.callout.weight(.semibold))
                            StatusBadge(
                                text: "\(assignedCount) of \(resolvedZones.count) filled",
                                color: assignedCount > 0 ? module.accentColor : .secondary
                            )
                        }
                        HStack(spacing: 8) {
                            layoutToggleBtn
                            toolsMenu
                        }
                    }
                }

                if uiState.showProfileTemplatePicker {
                    VStack(alignment: .leading, spacing: 10) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                Text("Pick a Layout Template")
                                    .toolboxFont(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                ToolboxSegmentedControl(
                                    options: Array(ProfileTemplateFilterCount.allCases),
                                    selection: $uiState.profileTemplateFilter,
                                    accentColor: module.accentColor,
                                    label: { $0.label }
                                )
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                ToolboxSegmentedControl(
                                    options: Array(ProfileTemplateFilterCount.allCases),
                                    selection: $uiState.profileTemplateFilter,
                                    accentColor: module.accentColor,
                                    label: { $0.label }
                                )
                            }
                        }

                        let filteredTemplates = DisplayPresetKind.builtInTemplates.filter {
                            uiState.profileTemplateFilter.matches($0)
                        }
                        ToolboxAdaptiveCardGrid(wideColumns: 4, narrowColumns: 2, wideMinWidth: 520, spacing: 8) {
                            ForEach(filteredTemplates) { preset in
                                TemplateDiagramCard(
                                    preset: preset,
                                    accentColor: module.accentColor,
                                    isSelected: activeLayout.presetID == preset.rawValue
                                ) {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        applyTemplateToDraft(preset, variantCount: variantCount, role: activeRole, on: builderDisplay)
                                        uiState.showProfileTemplatePicker = false
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                }

                profileDraftSquaresCanvas(
                    draft: draft,
                    variantCount: variantCount,
                    role: activeRole,
                    display: builderDisplay,
                    zones: resolvedZones
                )

                if !runningRegularApps.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Drag an app onto a zone above, or click any zone to choose.")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(runningRegularApps, id: \.processIdentifier) { app in
                                    if let bid = app.bundleIdentifier {
                                        let appName = app.localizedName ?? bid
                                        HStack(spacing: 5) {
                                            appIconView(bundleIdentifier: bid, size: 14)
                                            Text(appName)
                                                .toolboxFont(.caption.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color.primary.opacity(0.05), in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                                        )
                                        .onDrag {
                                            NSItemProvider(object: "toolbox-app::\(bid)::\(appName)" as NSString)
                                        }
                                        .pointerCursor()
                                    }
                                }
                            }
                            .padding(.vertical, 1)
                        }
                    }
                }
            }

            Divider()

            // Step 4: Collapsible Behavior & Options (Progressive Disclosure)
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeOut(duration: 0.12)) {
                        uiState.showProfileBehaviorOptions.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: uiState.showProfileBehaviorOptions ? "chevron.down" : "chevron.right")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12)
                        Text("Behavior & Options")
                            .toolboxFont(.callout.weight(.semibold))
                        Spacer()
                        if !uiState.showProfileBehaviorOptions {
                            HStack(spacing: 6) {
                                if !draft.shortcut.isEmpty {
                                    ShortcutPill(text: draft.shortcut.displayString)
                                }
                                if uiState.draftAutoApplyOnConnect {
                                    StatusBadge(text: "Auto-Apply", color: .teal)
                                }
                                if draft.shortcut.isEmpty && !uiState.draftAutoApplyOnConnect {
                                    StatusBadge(text: "Default", color: .secondary)
                                }
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .pointerCursor()

                if uiState.showProfileBehaviorOptions {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingRow("Global shortcut", subtitle: "Apply or toggle this profile from anywhere.") {
                            ShortcutRecorderView(
                                shortcut: draft.shortcut,
                                sourceID: "window_snapper.profile.\(draft.id)",
                                registrationKey: "window_snapper.profile.\(draft.id)",
                                accentColor: module.accentColor
                            ) { newShortcut in
                                uiState.editingProfileDraft?.shortcut = newShortcut
                            }
                        }

                        Divider()

                        restoreProfileShortcutSettingRow

                        Divider()

                        SettingRow(
                            "Auto-apply on display connect",
                            subtitle: "Automatically apply this profile when monitors connect, and keep unset displays as you left them on disconnect."
                        ) {
                            Toggle("", isOn: $uiState.draftAutoApplyOnConnect)
                                .labelsHidden()
                                .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                                .pointerCursor()
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    func profileDraftSquaresCanvas(
        draft: WorkspaceProfile,
        variantCount: Int,
        role: ProfileDisplayRole,
        display: ConnectedDisplay,
        zones: [ResolvedZone]
    ) -> some View {
        let canvasHeight: CGFloat = zones.count >= 6 ? 256 : 240
        let compactSquare = zones.count >= 4

        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Color.white.opacity(0.28)).frame(width: 5, height: 5)
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.22)).frame(width: 24, height: 4)
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.14)).frame(width: 18, height: 4)
                Spacer()
                let headerTitle = display.signature.localizedName.hasPrefix(role.label)
                    ? display.signature.localizedName
                    : "\(role.label) · \(display.signature.localizedName)"
                Text(headerTitle)
                    .toolboxFont(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            .padding(.horizontal, 10)
            .frame(height: 18)
            .background(Color.black.opacity(0.35))

            GeometryReader { geo in
                let canvasW = geo.size.width
                let canvasH = geo.size.height

                ZStack(alignment: .topLeading) {
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0))

                    ForEach(zones) { zone in
                        let nx = (zone.frameInAX.minX - display.usableAX.minX) / max(1, display.usableAX.width)
                        let ny = (zone.frameInAX.minY - display.usableAX.minY) / max(1, display.usableAX.height)
                        let nw = zone.frameInAX.width / max(1, display.usableAX.width)
                        let nh = zone.frameInAX.height / max(1, display.usableAX.height)
                        let w = max(60, nw * canvasW)
                        let h = max(54, nh * canvasH)
                        let matchedIdx = matchingRuleIndex(in: draft, variantCount: variantCount, role: role, for: zone.id)
                        let variantRules = draft.displayVariants.first(where: { $0.displayCount == variantCount })?.appRules ?? []
                        let assignedRule = matchedIdx.map { variantRules[$0] }

                        InteractiveTemplateSquareButton(
                            zone: zone,
                            rule: assignedRule,
                            compact: compactSquare,
                            accentColor: module.accentColor,
                            width: w,
                            height: h,
                            runningApps: runningRegularApps,
                            installedApps: uiState.installedApps,
                            onAssignApp: { bid, name in
                                assignAppToDraftSquare(
                                    bundleIdentifier: bid,
                                    appName: name,
                                    zone: zone,
                                    variantCount: variantCount,
                                    role: role
                                )
                            },
                            onPickFromFinder: {
                                pickAppForDraftSquare(zone: zone, variantCount: variantCount, role: role)
                            },
                            onClear: {
                                removeDraftRule(zoneID: zone.id, variantCount: variantCount, role: role)
                            },
                            onDropZoneSwap: { sourceZoneID in
                                swapOrMoveDraftRule(
                                    fromZoneID: sourceZoneID,
                                    toZone: zone,
                                    variantCount: variantCount,
                                    role: role
                                )
                            }
                        )
                        .offset(x: nx * canvasW, y: ny * canvasH)
                    }
                }
            }
            .frame(height: canvasHeight)
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
        )
    }

    func ruleMatchesRole(_ ruleTarget: ProfileTargetDisplay, role: ProfileDisplayRole) -> Bool {
        switch (ruleTarget, role) {
        case (.main, .main):
            return true
        case (.externalSlot(0), .external1), (.anyExternal, .external1):
            return true
        case (.externalSlot(1), .external2):
            return true
        default:
            return false
        }
    }

    func matchingRuleIndex(
        in profile: WorkspaceProfile,
        variantCount: Int,
        role: ProfileDisplayRole,
        for zoneID: String
    ) -> Int? {
        guard let variant = profile.displayVariants.first(where: { $0.displayCount == variantCount }) else {
            return nil
        }
        return variant.appRules.firstIndex { rule in
            rule.enabled
                && rule.targetZoneID == zoneID
                && ruleMatchesRole(rule.targetDisplay, role: role)
        }
    }

    func assignAppToDraftSquare(
        bundleIdentifier: String,
        appName: String,
        zone: ResolvedZone,
        variantCount: Int,
        role: ProfileDisplayRole
    ) {
        guard var draft = uiState.editingProfileDraft else { return }
        draft.ensureVariantsUpToMaxDisplayCount()
        guard let vIdx = draft.displayVariants.firstIndex(where: { $0.displayCount == variantCount }) else { return }
        draft.displayVariants[vIdx].appRules.removeAll { rule in
            rule.targetZoneID == zone.id && ruleMatchesRole(rule.targetDisplay, role: role)
        }
        let rule = ProfileAppRule(
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            targetDisplay: role.targetDisplay,
            targetZoneID: zone.id,
            fallbackRect: zone.normalizedRect,
            windowPolicy: .frontmost,
            launchIfNotRunning: true
        )
        draft.displayVariants[vIdx].appRules.append(rule)
        if variantCount == 1 {
            draft.appRules = draft.displayVariants[vIdx].appRules
        }
        uiState.editingProfileDraft = draft
    }

    func removeDraftRule(
        zoneID: String,
        variantCount: Int,
        role: ProfileDisplayRole
    ) {
        guard var draft = uiState.editingProfileDraft else { return }
        guard let vIdx = draft.displayVariants.firstIndex(where: { $0.displayCount == variantCount }) else { return }
        draft.displayVariants[vIdx].appRules.removeAll { rule in
            rule.targetZoneID == zoneID && ruleMatchesRole(rule.targetDisplay, role: role)
        }
        if variantCount == 1 {
            draft.appRules = draft.displayVariants[vIdx].appRules
        }
        uiState.editingProfileDraft = draft
    }

    func swapOrMoveDraftRule(
        fromZoneID: String,
        toZone: ResolvedZone,
        variantCount: Int,
        role: ProfileDisplayRole
    ) {
        guard fromZoneID != toZone.id,
              var draft = uiState.editingProfileDraft else { return }
        draft.ensureVariantsUpToMaxDisplayCount()
        guard let vIdx = draft.displayVariants.firstIndex(where: { $0.displayCount == variantCount }) else { return }
        guard let srcIdx = draft.displayVariants[vIdx].appRules.firstIndex(where: {
            $0.enabled && $0.targetZoneID == fromZoneID && ruleMatchesRole($0.targetDisplay, role: role)
        }) else { return }

        if let dstIdx = draft.displayVariants[vIdx].appRules.firstIndex(where: {
            $0.enabled && $0.targetZoneID == toZone.id && ruleMatchesRole($0.targetDisplay, role: role)
        }) {
            let srcFallback = draft.displayVariants[vIdx].appRules[srcIdx].fallbackRect
            draft.displayVariants[vIdx].appRules[srcIdx].targetZoneID = toZone.id
            draft.displayVariants[vIdx].appRules[srcIdx].fallbackRect = toZone.normalizedRect
            draft.displayVariants[vIdx].appRules[dstIdx].targetZoneID = fromZoneID
            draft.displayVariants[vIdx].appRules[dstIdx].fallbackRect = srcFallback
        } else {
            draft.displayVariants[vIdx].appRules[srcIdx].targetZoneID = toZone.id
            draft.displayVariants[vIdx].appRules[srcIdx].fallbackRect = toZone.normalizedRect
        }

        if variantCount == 1 {
            draft.appRules = draft.displayVariants[vIdx].appRules
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
            uiState.editingProfileDraft = draft
        }
    }

    func clearAllDraftRules(variantCount: Int, role: ProfileDisplayRole) {
        guard var draft = uiState.editingProfileDraft else { return }
        guard let vIdx = draft.displayVariants.firstIndex(where: { $0.displayCount == variantCount }) else { return }
        draft.displayVariants[vIdx].appRules.removeAll { rule in
            ruleMatchesRole(rule.targetDisplay, role: role)
        }
        if variantCount == 1 {
            draft.appRules = draft.displayVariants[vIdx].appRules
        }
        uiState.editingProfileDraft = draft
    }

    func applyTemplateToDraft(
        _ preset: DisplayPresetKind,
        variantCount: Int,
        role: ProfileDisplayRole,
        on display: ConnectedDisplay
    ) {
        let layout = DisplayLayoutConfig(
            display: display.signature,
            presetID: preset.rawValue,
            division: preset.defaultDivision
        )
        applyLayoutToDraft(layout, variantCount: variantCount, role: role, on: display)
    }

    func applyLayoutToDraft(
        _ sourceLayout: DisplayLayoutConfig,
        variantCount: Int,
        role: ProfileDisplayRole,
        on display: ConnectedDisplay
    ) {
        guard var draft = uiState.editingProfileDraft else { return }
        draft.ensureVariantsUpToMaxDisplayCount()
        guard let vIdx = draft.displayVariants.firstIndex(where: { $0.displayCount == variantCount }) else { return }

        let newSlot = ProfileDisplaySlotLayout(
            role: role,
            presetID: sourceLayout.presetID,
            division: sourceLayout.division,
            customZones: sourceLayout.customZones,
            outerMarginPoints: sourceLayout.outerMarginPoints,
            innerGapPoints: sourceLayout.innerGapPoints
        )
        if let sIdx = draft.displayVariants[vIdx].slotLayouts.firstIndex(where: { $0.role == role }) {
            draft.displayVariants[vIdx].slotLayouts[sIdx] = newSlot
        } else {
            draft.displayVariants[vIdx].slotLayouts.append(newSlot)
        }

        let newLayout = newSlot.asDisplayLayoutConfig(for: display.signature)
        let newZones = SnapGeometry.resolveZones(
            layout: newLayout,
            usableAXRect: display.usableAX,
            primaryScreenHeight: display.primaryScreenHeight,
            gaps: configManager.config.windowSnapper.gaps
        )
        let validIDs = Set(newZones.map(\.id))

        // Preserve any rules matching validIDs; remap orphaned rules on this screen onto open squares,
        // and drop any excess orphaned rules that no longer have a zone (e.g. Halves -> Maximized).
        var occupiedIDs = Set(
            draft.displayVariants[vIdx].appRules
                .filter { ruleMatchesRole($0.targetDisplay, role: role) && validIDs.contains($0.targetZoneID) }
                .map(\.targetZoneID)
        )
        let openZones = newZones.filter { !occupiedIDs.contains($0.id) }
        var nextOpenIdx = 0
        var orphanedIndicesToRemove: [Int] = []

        for idx in draft.displayVariants[vIdx].appRules.indices {
            guard ruleMatchesRole(draft.displayVariants[vIdx].appRules[idx].targetDisplay, role: role) else { continue }
            let zid = draft.displayVariants[vIdx].appRules[idx].targetZoneID
            if let matched = newZones.first(where: { $0.id == zid }) {
                draft.displayVariants[vIdx].appRules[idx].fallbackRect = matched.normalizedRect
            } else if nextOpenIdx < openZones.count {
                let targetZone = openZones[nextOpenIdx]
                nextOpenIdx += 1
                occupiedIDs.insert(targetZone.id)
                draft.displayVariants[vIdx].appRules[idx].targetZoneID = targetZone.id
                draft.displayVariants[vIdx].appRules[idx].fallbackRect = targetZone.normalizedRect
            } else {
                orphanedIndicesToRemove.append(idx)
            }
        }

        for idx in orphanedIndicesToRemove.reversed() {
            draft.displayVariants[vIdx].appRules.remove(at: idx)
        }
        draft.displayVariants[vIdx].appRules = ProfileDisplayVariant.deduplicatedRules(
            draft.displayVariants[vIdx].appRules
        )

        if variantCount == 1 && role == .main {
            draft.appRules = draft.displayVariants[vIdx].appRules
            if let firstOverrideIdx = draft.displayLayoutOverrides.firstIndex(where: {
                DisplayRegistry.matchDisplay(for: $0.display, among: [display.signature]) != nil
            }) {
                draft.displayLayoutOverrides[firstOverrideIdx] = newLayout
            } else {
                draft.displayLayoutOverrides = [newLayout]
            }
        }

        uiState.editingProfileDraft = draft
    }

    func pickAppForDraftSquare(
        zone: ResolvedZone,
        variantCount: Int,
        role: ProfileDisplayRole
    ) {
        let panel = NSOpenPanel()
        panel.title = "Choose App for \(zone.name)"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier {
            let appName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            assignAppToDraftSquare(
                bundleIdentifier: bid,
                appName: appName,
                zone: zone,
                variantCount: variantCount,
                role: role
            )
        }
    }

    func loadInstalledAppsAsync() {
        let selfBundleID = Bundle.main.bundleIdentifier?.lowercased()
        Task.detached(priority: .utility) {
            let searchDirs = [
                URL(fileURLWithPath: "/Applications"),
                URL(fileURLWithPath: "/Applications/Utilities"),
                URL(fileURLWithPath: "/System/Applications")
            ]
            var seen = Set<String>()
            var candidates: [InstalledAppCandidate] = []
            let fm = FileManager.default

            for dir in searchDirs {
                guard let urls = try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for url in urls where url.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                    guard let bundle = Bundle(url: url),
                          let bid = bundle.bundleIdentifier,
                          bid.lowercased() != selfBundleID,
                          seen.insert(bid.lowercased()).inserted else { continue }
                    let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                        ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                        ?? url.deletingPathExtension().lastPathComponent
                    candidates.append(InstalledAppCandidate(name: name, bundleIdentifier: bid, appURL: url))
                }
            }

            let sorted = candidates.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            await MainActor.run {
                uiState.installedApps = sorted
            }
        }
    }

}
