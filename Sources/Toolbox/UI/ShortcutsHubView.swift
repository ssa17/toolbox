import AppKit
import SwiftUI

struct ShortcutsHubView: View {
    @ObservedObject var navState: NavigationState

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var registry = ModuleRegistry.shared
    @ObservedObject private var hotKeys = HotKeyManager.shared
    @StateObject private var uiState = ShortcutsHubUIState()

    private struct FeatureGroup: Identifiable {
        let id: String
        let module: any ToolboxModule
        let descriptors: [ShortcutDescriptor]
        /// Built-in shortcuts in this feature (filtered or not) that differ from their defaults.
        let changedCount: Int
        /// Whether the feature is on (the same state its badge and the sidebar dot show).
        let isFeatureOn: Bool
    }

    private func computeFilteredFeatureGroups(
        from descriptors: [ShortcutDescriptor],
        conflicts: Set<String>,
        changed: Set<String>,
        config cfg: ToolboxConfig
    ) -> [FeatureGroup] {
        let query = uiState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groupedByModule = Dictionary(grouping: descriptors, by: \.moduleID)

        return registry.modules.compactMap { module in
            guard module.id != "hyper_key" else { return nil }
            guard let moduleDescriptors = groupedByModule[module.id], !moduleDescriptors.isEmpty else { return nil }
            if uiState.hideDisabledFeatures && !module.isEnabled(in: cfg) {
                return nil
            }

            let matching = moduleDescriptors.filter { descriptor in
                let shortcut = descriptor.read(cfg)
                switch uiState.filter {
                case .all:
                    break
                case .active:
                    guard descriptor.isModuleEnabled(cfg) && !shortcut.isEmpty else { return false }
                case .changed:
                    guard changed.contains(descriptor.id) else { return false }
                case .unassigned:
                    guard shortcut.isEmpty else { return false }
                case .conflicts:
                    guard conflicts.contains(descriptor.id) else { return false }
                }

                guard !query.isEmpty else { return true }
                return descriptor.moduleName.lowercased().contains(query)
                    || descriptor.actionTitle.lowercased().contains(query)
                    || descriptor.subtitle.lowercased().contains(query)
                    || shortcut.displayString.lowercased().contains(query)
                    || shortcut.key.lowercased().contains(query)
            }

            guard !matching.isEmpty else { return nil }
            return FeatureGroup(
                id: module.id,
                module: module,
                descriptors: matching,
                changedCount: moduleDescriptors.filter { changed.contains($0.id) }.count,
                isFeatureOn: module.isEnabled(in: cfg)
            )
        }
    }

    var body: some View {
        let cfg = configManager.config
        let descriptors = ShortcutCatalog.descriptors(in: cfg)
        let conflicts = ShortcutCatalog.activeConflictDescriptorIDs(in: cfg, hotKeyManager: hotKeys)
        let activeCount = descriptors.reduce(0) { count, d in
            count + (d.isModuleEnabled(cfg) && !d.read(cfg).isEmpty ? 1 : 0)
        }
        let changed = Set(descriptors.filter { ShortcutCatalog.isChanged($0, in: cfg) }.map(\.id))
        let groups = computeFilteredFeatureGroups(
            from: descriptors,
            conflicts: conflicts,
            changed: changed,
            config: cfg
        )

        ScrollViewWithTopButton { scrollProxy in
            VStack(alignment: .leading, spacing: 20) {
                headerBanner(
                    activeCount: activeCount,
                    conflicts: conflicts,
                    descriptors: descriptors,
                    scrollProxy: scrollProxy
                )

                searchAndFilterBar(
                    descriptors: descriptors,
                    groups: groups,
                    changedCount: changed.count,
                    scrollProxy: scrollProxy
                )

                CapsLockHyperKeySectionView()
                    .id(ShortcutsHubAnchor.hyperKey.rawValue)

                visualKeyMapSection(descriptors: descriptors, scrollProxy: scrollProxy)

                featureGroupsSection(groups: groups)
            }
            .padding(22)
            .onAppear {
                handlePendingShortcutsAnchor(scrollProxy: scrollProxy)
            }
            .onChange(of: navState.pendingShortcutsAnchor) { _, _ in
                handlePendingShortcutsAnchor(scrollProxy: scrollProxy)
            }
            .onDisappear {
                uiState.stopPressKeyToFind()
            }
        }
        .alert(
            uiState.pendingReset?.title ?? "",
            isPresented: Binding(
                get: { uiState.pendingReset != nil },
                set: { if !$0 { uiState.pendingReset = nil } }
            ),
            presenting: uiState.pendingReset
        ) { request in
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                performReset(request)
            }
        } message: { request in
            Text(request.message)
        }
    }

    private func requestReset(_ scope: ShortcutsHubResetRequest.Scope) {
        uiState.pendingReset = ShortcutsHubResetRequest.make(scope: scope, config: configManager.config)
    }

    private func performReset(_ request: ShortcutsHubResetRequest) {
        var next = configManager.config
        guard ShortcutCatalog.resetShortcutsToDefaults(inModule: request.moduleID, in: &next) > 0 else { return }
        configManager.config = next
        if request.scope == .all {
            uiState.lastFoundShortcut = nil
        }
        HUDToast.shared.show(title: request.doneToast, symbol: "arrow.counterclockwise", tint: .blue)
    }

    // MARK: - Header

    private func headerBanner(
        activeCount: Int,
        conflicts: Set<String>,
        descriptors: [ShortcutDescriptor],
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let conflictCount = conflicts.count

        return SectionCard(accentTint: conflictCount > 0 ? .toolboxWarning : .indigo) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.indigo.opacity(0.18))
                        .frame(width: 44, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11)
                                .strokeBorder(Color.indigo.opacity(0.28), lineWidth: 1)
                        )
                    Image(systemName: "keyboard")
                        .toolboxFont(.title3.weight(.semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: .indigo))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Keyboard Shortcuts")
                        .toolboxFont(.title3.bold())
                    Text("Inspect, search, test, and organize every Toolbox keybind from one command center.")
                        .toolboxFont(.callout)
                        .foregroundStyle(Color.primary.opacity(0.74))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .textSelection(.enabled)

                Spacer(minLength: 8)

                if conflictCount > 0 {
                    Button {
                        uiState.filter = .conflicts
                        if let firstConflict = descriptors.first(where: { conflicts.contains($0.id) }) {
                            jumpToDescriptor(firstConflict, scrollProxy: scrollProxy)
                        }
                    } label: {
                        StatusBadge(
                            text: "\(conflictCount) Conflict\(conflictCount == 1 ? "" : "s")",
                            color: .toolboxWarning
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Filter to conflicting shortcuts")
                    .pointerCursor()
                } else {
                    StatusBadge(text: "\(activeCount) Active · 0 Conflicts", color: .green)
                }
            }
        }
    }

    // MARK: - Search & Filter Bar

    private func searchAndFilterBar(
        descriptors: [ShortcutDescriptor],
        groups: [FeatureGroup],
        changedCount: Int,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("Search feature, action, or shortcut…", text: $uiState.searchQuery)
                            .textFieldStyle(.plain)
                            .toolboxFont(.callout)
                        if !uiState.searchQuery.isEmpty {
                            Button {
                                uiState.searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .pointerCursor()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.75)
                    )

                    Button {
                        uiState.togglePressKeyToFind { captured in
                            handleFoundShortcut(captured, descriptors: descriptors, scrollProxy: scrollProxy)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if uiState.isPressKeyToFindActive {
                                Circle()
                                    .fill(Color.indigo)
                                    .frame(width: 6, height: 6)
                                Text("Press any chord… (Esc)")
                            } else {
                                Image(systemName: "command")
                                Text("Press Key to Find")
                            }
                        }
                        .toolboxFont(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .hubControlSurface(isActive: uiState.isPressKeyToFindActive)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .pointerCursor()
                }

                if let found = uiState.lastFoundShortcut, !found.isEmpty {
                    foundShortcutBanner(found, descriptors: descriptors, scrollProxy: scrollProxy)
                }

                // What to show: the filter, plus hiding features that are off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        filterControl
                        Spacer(minLength: 8)
                        hideDisabledChip(descriptors: descriptors)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        filterControl
                        hideDisabledChip(descriptors: descriptors)
                    }
                }

                // What to do: open or close every card, and reset to defaults.
                HStack(spacing: 10) {
                    expandCollapseGroup(groups: groups)
                    Spacer(minLength: 8)
                    resetToDefaultsButton(changedCount: changedCount)
                }
            }
        }
    }

    private var filterControl: some View {
        ToolboxSegmentedControl(
            options: ShortcutsHubFilter.allCases,
            selection: $uiState.filter,
            accentColor: .indigo,
            label: \.rawValue
        )
    }

    private func hideDisabledChip(descriptors: [ShortcutDescriptor]) -> some View {
        let cfg = configManager.config
        let featureIDs = Set(descriptors.map(\.moduleID))
        let offCount = registry.modules.filter { module in
            module.id != "hyper_key" && featureIDs.contains(module.id) && !module.isEnabled(in: cfg)
        }.count
        let isOn = uiState.hideDisabledFeatures
        let help: String = {
            if isOn { return "Show disabled features again" }
            if offCount == 0 { return "Every feature is on" }
            return offCount == 1 ? "Hide the 1 feature that's off" : "Hide the \(offCount) features that are off"
        }()
        return HubToggleChip(
            title: "Hide Disabled",
            isOn: $uiState.hideDisabledFeatures,
            isEnabled: isOn || offCount > 0,
            help: help
        )
    }

    private func expandCollapseGroup(groups: [FeatureGroup]) -> some View {
        // Filters and searches always show every matching row, so collapsing does nothing then.
        let isAvailable = !groups.isEmpty && !uiState.isShowingAllRows
        let collapsedStates = groups.map { group in
            ShortcutsHubCollapse.isCollapsed(
                moduleID: group.id,
                isFeatureOn: group.isFeatureOn,
                choices: uiState.collapseChoices
            )
        }
        let unavailableHelp = "Clear the search and pick All to expand or collapse features"
        let groupIDs = groups.map(\.id)

        return HubButtonGroup(items: [
            HubButtonGroup.Item(
                id: "expand",
                title: "Expand All",
                systemImage: "rectangle.expand.vertical",
                isEnabled: isAvailable && collapsedStates.contains(true),
                help: isAvailable ? "Open every feature" : unavailableHelp
            ) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    uiState.setCollapsed(false, moduleIDs: groupIDs)
                }
            },
            HubButtonGroup.Item(
                id: "collapse",
                title: "Collapse All",
                systemImage: "rectangle.compress.vertical",
                isEnabled: isAvailable && collapsedStates.contains(false),
                help: isAvailable ? "Close every feature" : unavailableHelp
            ) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    uiState.setCollapsed(true, moduleIDs: groupIDs)
                }
            }
        ])
    }

    /// Always visible so it's easy to find; greyed out while every shortcut is on its default.
    private func resetToDefaultsButton(changedCount: Int) -> some View {
        let hasChanges = changedCount > 0
        return HubToolbarButton(
            title: hasChanges ? "Reset \(changedCount) Changed…" : "Reset to Defaults",
            systemImage: "arrow.counterclockwise",
            isEnabled: hasChanges,
            help: hasChanges ? "Put changed shortcuts back to their defaults" : "Every shortcut is on its default"
        ) {
            requestReset(.all)
        }
    }

    private func foundShortcutBanner(
        _ shortcut: ShortcutSpec,
        descriptors: [ShortcutDescriptor],
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let cfg = configManager.config
        let owners = descriptors.filter { $0.read(cfg) == shortcut }
        let sysConflict = ShortcutCatalog.reservedFeatureConflictDescription(for: shortcut, in: cfg)
            ?? hotKeys.systemOrMenuConflictDescription(for: shortcut)

        return HStack(spacing: 10) {
            ShortcutPill(shortcut: shortcut)

            if let first = owners.first {
                Text(
                    owners.count == 1
                        ? "Bound to \(first.moduleName) · \(first.actionTitle)"
                        : "Bound to \(owners.map { "\($0.moduleName) · \($0.actionTitle)" }.joined(separator: ", "))"
                )
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

                Spacer(minLength: 8)

                Button("Jump") {
                    jumpToDescriptor(first, scrollProxy: scrollProxy)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointerCursor()
            } else {
                Text(sysConflict != nil ? "\(shortcut.displayString): \(sysConflict!)" : "\(shortcut.displayString) is available")
                    .toolboxFont(.caption.weight(.medium))
                    .foregroundStyle(sysConflict != nil ? ToolboxTheme.readableAccentText(for: .toolboxWarning) : ToolboxTheme.readableAccentText(for: .green))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                assignMenu(for: shortcut, descriptors: descriptors, label: "Assign…")
            }

            Button {
                uiState.lastFoundShortcut = nil
            } label: {
                Image(systemName: "xmark")
                    .toolboxFont(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .pointerCursor()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.indigo.opacity(0.26), lineWidth: 0.75)
        )
    }

    // MARK: - Section 2: Visual Key Map

    private func visualKeyMapSection(
        descriptors: [ShortcutDescriptor],
        scrollProxy: ScrollViewProxy
    ) -> some View {
        FeatureSection(
            "Visual Key Map",
            subtitle: "Inspect assigned, available, and macOS-reserved chords across a modifier family."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        uiState.isKeyMapExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "keyboard.badge.ellipsis")
                            .toolboxFont(.subheadline.weight(.semibold))
                            .foregroundStyle(ToolboxTheme.readableAccentText(for: .indigo))
                        Text(uiState.isKeyMapExpanded ? "Hide Availability Matrix" : "Show Availability Matrix")
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        ShortcutPill(text: uiState.selectedKeyMapFamily.rawValue)
                        Image(systemName: "chevron.right")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(uiState.isKeyMapExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .pointerCursor()

                if uiState.isKeyMapExpanded {
                    Divider()

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            ToolboxSegmentedControl(
                                options: KeyMapModifierFamily.allCases,
                                selection: $uiState.selectedKeyMapFamily,
                                accentColor: .indigo,
                                label: \.rawValue
                            )
                            Spacer(minLength: 8)
                            ShortcutsHubKeyMap.legend
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            ToolboxSegmentedControl(
                                options: KeyMapModifierFamily.allCases,
                                selection: $uiState.selectedKeyMapFamily,
                                accentColor: .indigo,
                                label: \.rawValue
                            )
                            ShortcutsHubKeyMap.legend
                        }
                    }

                    keyMapGrid(descriptors: descriptors, scrollProxy: scrollProxy)
                }
            }
        }
    }

    private func keyMapGrid(
        descriptors: [ShortcutDescriptor],
        scrollProxy: ScrollViewProxy
    ) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(ShortcutsHubKeyMap.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.key) { item in
                        keycapCell(
                            key: item.key,
                            label: item.label,
                            weight: item.weight,
                            descriptors: descriptors,
                            scrollProxy: scrollProxy
                        )
                    }
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func keycapCell(
        key: String,
        label: String,
        weight: CGFloat,
        descriptors: [ShortcutDescriptor],
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let spec = ShortcutSpec(key: key, modifiers: uiState.selectedKeyMapFamily.modifiers)
        let cfg = configManager.config
        let matchingDescriptors = descriptors.filter { $0.read(cfg) == spec }
        let preferredOwner = matchingDescriptors.first(where: { $0.isModuleEnabled(cfg) }) ?? matchingDescriptors.first
        let systemDesc = HotKeyManager.wellKnownSystemShortcuts[spec]

        if let owner = preferredOwner {
            let accent = registry.module(withID: owner.moduleID)?.accentColor ?? .indigo
            Button {
                jumpToDescriptor(owner, scrollProxy: scrollProxy)
            } label: {
                ShortcutsHubKeyMap.keycap(
                    label: label,
                    weight: weight,
                    fill: accent.opacity(owner.isModuleEnabled(cfg) ? 0.24 : 0.12),
                    border: accent.opacity(owner.isModuleEnabled(cfg) ? 0.65 : 0.35),
                    textColor: .primary
                )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("\(owner.moduleName): \(owner.actionTitle) (\(spec.displayString))")
            .pointerCursor()
        } else if let systemDesc {
            ShortcutsHubKeyMap.keycap(
                label: label,
                weight: weight,
                fill: Color.toolboxWarning.opacity(0.10),
                border: Color.toolboxWarning.opacity(0.45),
                textColor: ToolboxTheme.readableAccentText(for: .toolboxWarning)
            )
            .help("System Reserved: \(systemDesc) (\(spec.displayString))")
        } else {
            Menu {
                ForEach(descriptors) { descriptor in
                    Button {
                        assignShortcut(spec, to: descriptor)
                    } label: {
                        Text("\(descriptor.moduleName) — \(descriptor.actionTitle)")
                    }
                }
            } label: {
                ShortcutsHubKeyMap.keycap(
                    label: label,
                    weight: weight,
                    fill: Color.primary.opacity(0.04),
                    border: Color.primary.opacity(0.12),
                    textColor: .secondary
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("\(spec.displayString) is available. Click to assign.")
            .pointerCursor()
        }
    }

    // MARK: - Section 3: Feature-by-Feature Keybind Cards

    @ViewBuilder
    private func featureGroupsSection(groups: [FeatureGroup]) -> some View {
        if groups.isEmpty {
            SectionCard {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .toolboxFont(.title3)
                        .foregroundStyle(.secondary)
                    let nothingChanged = uiState.filter == .changed
                        && uiState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Text(nothingChanged ? "No changed shortcuts" : "No matching shortcuts")
                        .toolboxFont(.callout.weight(.semibold))
                    Text(nothingChanged ? "Every shortcut is on its default." : "Try clearing your search query or switching back to All shortcuts.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                    if uiState.filter != .all || !uiState.searchQuery.isEmpty || uiState.hideDisabledFeatures {
                        Button("Show All Shortcuts") {
                            uiState.filter = .all
                            uiState.searchQuery = ""
                            uiState.hideDisabledFeatures = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointerCursor()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
        } else {
            // Eager VStack, not LazyVStack: lazy rows inside a ScrollView keep materializing
            // mid-scroll and SwiftUI's height estimates make the content geometry shift under
            // the gesture, which reads as choppy scrolling on this long, variable-height page.
            VStack(alignment: .leading, spacing: 16) {
                ForEach(groups) { group in
                    featureCard(for: group)
                }
            }
        }
    }

    private func featureCard(for group: FeatureGroup) -> some View {
        let cfg = configManager.config
        let module = group.module
        let isEnabled = module.isEnabled(in: cfg)
        let status = module.statusText(in: cfg, accessibilityGranted: permissions.isAccessibilityGranted)
        let badgeColor: Color = {
            if !isEnabled { return .secondary }
            if !cfg.general.appEnabled { return .toolboxWarning }
            if module.requiresAccessibility && !permissions.isAccessibilityGranted { return .toolboxPermission }
            return .green
        }()

        let forceExpanded = uiState.isShowingAllRows
        let isCollapsed = uiState.isCollapsed(moduleID: module.id, isFeatureOn: group.isFeatureOn)
        let boundShortcuts = (group.descriptors.filter(\.isPrimary) + group.descriptors.filter { !$0.isPrimary })
            .map { $0.read(cfg) }
            .filter { !$0.isEmpty }

        let primary = group.descriptors.filter(\.isPrimary)
        let secondary = group.descriptors.filter { !$0.isPrimary }
        let autoExpandSecondary = forceExpanded
            || primary.isEmpty
            || uiState.expandedSecondaryModules.contains(module.id)

        return SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        guard !forceExpanded else { return }
                        withAnimation(.easeInOut(duration: 0.16)) {
                            uiState.setCollapsed(!isCollapsed, moduleIDs: [module.id])
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "chevron.right")
                                .toolboxFont(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                                .frame(width: 12)

                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(module.accentColor.opacity(0.16))
                                    .frame(width: 28, height: 28)
                                Image(systemName: module.symbolName)
                                    .toolboxFont(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                            }

                            // The name keeps its space first; the collapsed summary shrinks before it does.
                            Text(module.name)
                                .toolboxFont(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .layoutPriority(2)

                            StatusBadge(text: status, color: badgeColor)

                            if isCollapsed {
                                collapsedSummary(boundShortcuts)
                                    .layoutPriority(1)
                            }

                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .pointerCursor(!forceExpanded)

                    if group.changedCount > 0 {
                        Button {
                            requestReset(.feature(moduleID: module.id, name: module.name))
                        } label: {
                            Label("Reset", systemImage: "arrow.counterclockwise")
                                .toolboxFont(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .help("Put \(module.name) shortcuts back to their defaults")
                        .pointerCursor()
                    }

                    Button {
                        navState.navigate(toModule: module.id, focusing: .shortcuts)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Open Feature")
                            Image(systemName: "arrow.right")
                        }
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                        .lineLimit(1)
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .pointerCursor()
                }

                if !isCollapsed {
                    Divider()

                    ForEach(Array(primary.enumerated()), id: \.element.id) { index, descriptor in
                        if index > 0 {
                            Divider()
                        }
                        descriptorRow(descriptor, accentColor: module.accentColor)
                    }

                    if !secondary.isEmpty {
                        if !primary.isEmpty {
                            Divider()

                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    if uiState.expandedSecondaryModules.contains(module.id) {
                                        uiState.expandedSecondaryModules.remove(module.id)
                                    } else {
                                        uiState.expandedSecondaryModules.insert(module.id)
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "chevron.right")
                                        .toolboxFont(.caption.weight(.semibold))
                                        .rotationEffect(.degrees(autoExpandSecondary ? 90 : 0))
                                    Text("More shortcuts (\(secondary.count))")
                                        .toolboxFont(.caption.weight(.semibold))
                                    Spacer()
                                }
                                .foregroundStyle(.secondary)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .pointerCursor()
                        }

                        if autoExpandSecondary {
                            ForEach(Array(secondary.enumerated()), id: \.element.id) { index, descriptor in
                                if index > 0 || !primary.isEmpty {
                                    Divider()
                                }
                                descriptorRow(descriptor, accentColor: module.accentColor)
                            }
                        }
                    }
                }
            }
        }
    }

    /// What a collapsed card shows instead of its rows: its first shortcut, plus how many more.
    @ViewBuilder
    private func collapsedSummary(_ bound: [ShortcutSpec]) -> some View {
        if let first = bound.first {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    ShortcutPill(shortcut: first)
                    if bound.count > 1 {
                        Text("+\(bound.count - 1)")
                            .toolboxFont(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize()

                Text("\(bound.count) set")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()

                EmptyView()
            }
        } else {
            Text("Not set")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func descriptorRow(_ descriptor: ShortcutDescriptor, accentColor: Color) -> some View {
        let currentSpec = descriptor.read(configManager.config)
        let isHighlighted = uiState.highlightedDescriptorID == descriptor.id

        return SettingRow(
            descriptor.actionTitle,
            subtitle: descriptor.subtitle
        ) {
            ShortcutRecorderView(
                shortcut: currentSpec,
                defaultShortcut: descriptor.defaultSpec,
                sourceID: descriptor.id,
                registrationKey: descriptor.registrationKey,
                accentColor: accentColor,
                showConflictWarnings: true
            ) { next in
                assignShortcut(next, to: descriptor)
            }
        }
        .toolboxRowHighlight(isHighlighted, color: accentColor)
        .id(descriptor.id)
    }

    // MARK: - Helpers

    private func assignMenu(
        for shortcut: ShortcutSpec,
        descriptors: [ShortcutDescriptor],
        label: String
    ) -> some View {
        Menu(label) {
            ForEach(descriptors) { descriptor in
                Button("\(descriptor.moduleName) — \(descriptor.actionTitle)") {
                    assignShortcut(shortcut, to: descriptor)
                }
            }
        }
        .controlSize(.small)
        .pointerCursor()
    }

    private func assignShortcut(_ shortcut: ShortcutSpec, to descriptor: ShortcutDescriptor) {
        var next = configManager.config
        descriptor.write(shortcut, &next)
        configManager.config = next
    }

    private func handleFoundShortcut(
        _ shortcut: ShortcutSpec,
        descriptors: [ShortcutDescriptor],
        scrollProxy: ScrollViewProxy
    ) {
        uiState.lastFoundShortcut = shortcut
        let cfg = configManager.config
        if let match = descriptors.first(where: { $0.read(cfg) == shortcut }) {
            jumpToDescriptor(match, scrollProxy: scrollProxy)
        }
    }

    private func jumpToDescriptor(_ descriptor: ShortcutDescriptor, scrollProxy: ScrollViewProxy) {
        if uiState.hideDisabledFeatures && !descriptor.isModuleEnabled(configManager.config) {
            uiState.hideDisabledFeatures = false
        }
        if uiState.filter != .all && uiState.filter != .conflicts {
            uiState.filter = .all
        }
        uiState.setCollapsed(false, moduleIDs: [descriptor.moduleID])
        if !descriptor.isPrimary {
            uiState.expandedSecondaryModules.insert(descriptor.moduleID)
        }
        uiState.flashHighlight(for: descriptor.id)
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.22)) {
                scrollProxy.scrollTo(descriptor.id, anchor: .center)
            }
        }
    }

    private func handlePendingShortcutsAnchor(scrollProxy: ScrollViewProxy) {
        guard let pending = navState.pendingShortcutsAnchor else { return }
        let targetID = pending.anchor.rawValue
        let requestID = pending.id
        let highlightKey = AnchorHighlightState.shortcutsKey(pending.anchor)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            MainActor.assumeIsolated {
                withAnimation(.easeInOut(duration: 0.24)) {
                    scrollProxy.scrollTo(targetID, anchor: .top)
                }
                AnchorHighlightState.shared.flash(key: highlightKey)
                if navState.pendingShortcutsAnchor?.id == requestID {
                    navState.pendingShortcutsAnchor = nil
                }
            }
        }
    }
}
