import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var navState = MainWindowController.shared.navState
    @ObservedObject private var updateManager = UpdateManager.shared
    @ObservedObject private var registry = ModuleRegistry.shared
    @ObservedObject private var screenOCR = ModuleRegistry.shared.screenOCR
    @ObservedObject private var developerMode = DeveloperModeManager.shared
    @ObservedObject private var supportState = SupportState.shared
    @StateObject private var dragState = VerticalDragReorderState<String>()
    @StateObject private var iconPickerState = SettingsDisclosureState()
    @StateObject private var menuFeaturesState = SettingsDisclosureState()
    private let iconPickerInitiallyExpanded: Bool
    private let menuFeaturesInitiallyExpanded: Bool

    init(iconPickerInitiallyExpanded: Bool = false, menuFeaturesInitiallyExpanded: Bool = false) {
        self.iconPickerInitiallyExpanded = iconPickerInitiallyExpanded
        self.menuFeaturesInitiallyExpanded = menuFeaturesInitiallyExpanded
    }

    private var versionString: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? short
        return build == short ? "v\(short)" : "v\(short) (build \(build))"
    }

    /// The version whose release notes we link to — the latest release available
    /// (a pending update if one exists, otherwise the installed version).
    private var latestVersion: String {
        updateManager.pendingUpdateVersion ?? updateManager.currentVersion
    }

    var body: some View {
        ScrollViewWithTopButton { scrollProxy in
            LazyVStack(alignment: .leading, spacing: 22) {
                SectionCard(accentTint: ToolboxTheme.accentBlue) {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11)
                                .fill(ToolboxTheme.accentBlue.opacity(0.18))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11)
                                        .strokeBorder(ToolboxTheme.accentBlue.opacity(0.28), lineWidth: 1)
                                )
                            Image(systemName: "gearshape.fill")
                                .toolboxFont(.title3.weight(.semibold))
                                .foregroundStyle(ToolboxTheme.accentBlue)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Settings & About")
                                .toolboxFont(.title3.bold())
                            Text("Appearance, startup, menu bar, permissions, and updates.")
                                .toolboxFont(.callout)
                                .foregroundStyle(Color.primary.opacity(0.74))
                        }
                        .textSelection(.enabled)

                        Spacer()
                    }
                }

                FeatureSection(
                    "Appearance",
                    subtitle: "Text size, app icon, and menu bar icon.",
                    highlightKey: AnchorHighlightState.settingsKey(AppearanceAnchorID),
                    highlightColor: ToolboxTheme.accentBlue
                ) {
                    SettingRow(
                        "Text size",
                        subtitle: configManager.config.general.textSize.summary
                    ) {
                        ToolboxSegmentedControl(
                            options: AppTextSize.allCases,
                            selection: $configManager.config.general.textSize,
                            accentColor: ToolboxTheme.accentBlue,
                            label: { $0.label }
                        )
                    }

                    if supportState.isSupporterUnlocked {
                        Divider()

                        appIconCustomizer
                    }

                    Divider()

                    SettingRow(
                        "Menu bar icon",
                        subtitle: "Shown in the macOS menu bar."
                    ) {
                        HStack(spacing: 12) {
                            ForEach(MenuBarIconStyle.allCases) { style in
                                MenuBarIconStyleTile(
                                    style: style,
                                    isSelected: configManager.config.general.menuBarIconStyle == style
                                ) {
                                    configManager.config.general.menuBarIconStyle = style
                                }
                            }
                        }
                    }
                }
                .id(AppearanceAnchorID)

                FeatureSection("App Presence & Startup", subtitle: "Choose where Toolbox appears and when it opens.") {
                    SettingRow("Show in menu bar", subtitle: "Quick toggles and shortcuts from the menu bar.") {
                        Toggle("", isOn: Binding(
                            get: { configManager.config.general.showInMenuBar },
                            set: { newVal in
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                                    configManager.config.general.showInMenuBar = newVal
                                    if !newVal && !configManager.config.general.showInDock {
                                        configManager.config.general.showInDock = true
                                    }
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                        .pointerCursor()
                    }

                    Divider()

                    SettingRow("Show in Dock", subtitle: "Switch with ⌘ Tab or click to reopen.") {
                        Toggle("", isOn: Binding(
                            get: { configManager.config.general.showInDock },
                            set: { newVal in
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                                    configManager.config.general.showInDock = newVal
                                    if !newVal && !configManager.config.general.showInMenuBar {
                                        configManager.config.general.showInMenuBar = true
                                    }
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                        .pointerCursor()
                    }

                    if configManager.config.general.showInDock {
                        dockOptionsGroup
                            .transition(.settingsDisclosurePanel)
                    }

                    Divider()

                    SettingRow("Open Dashboard on launch", subtitle: "Show the Dashboard when Toolbox starts.") {
                        Toggle("", isOn: $configManager.config.general.openDashboardOnLaunch)
                            .labelsHidden()
                            .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                            .pointerCursor()
                    }

                    Divider()

                    SettingRow("Open at login", subtitle: "Start Toolbox when you log in.") {
                        Toggle("", isOn: Binding(
                            get: { configManager.config.general.launchAtLogin },
                            set: { newVal in
                                configManager.config.general.launchAtLogin = newVal
                                updateLoginItem(enabled: newVal)
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                        .pointerCursor()
                    }
                }

                FeatureSection(
                    "Status Bar Menu",
                    subtitle: "Choose which features appear in the popover.",
                    highlightKey: AnchorHighlightState.settingsKey(StatusBarMenuAnchorID),
                    highlightColor: ToolboxTheme.accentBlue
                ) {
                    statusBarMenuCustomizer
                }
                .id(StatusBarMenuAnchorID)

                FeatureCardGridSection("Permissions", subtitle: "System access, used only on your Mac.") {
                    VStack(spacing: 10) {
                        accessibilityPermissionCard
                        screenRecordingPermissionCard
                        if shouldShowInputMonitoringCard {
                            inputMonitoringPermissionCard
                        }
                    }
                }

                FeatureSection(
                    "Software Updates",
                    subtitle: "Checks GitHub Releases in the background.",
                    highlightKey: AnchorHighlightState.settingsKey(SoftwareUpdatesAnchorID),
                    highlightColor: ToolboxTheme.accentBlue
                ) {
                    SoftwareUpdateStatusContent()

                    if updateManager.isSparkleAvailable {
                        Divider()

                        SettingRow("Check for updates automatically", subtitle: "Hourly, with an alert when one is ready.") {
                            Toggle("", isOn: Binding(
                                get: { updateManager.automaticallyChecksForUpdates },
                                set: { updateManager.automaticallyChecksForUpdates = $0 }
                            ))
                            .labelsHidden()
                            .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                            .pointerCursor()
                        }
                    }
                }
                .id(SoftwareUpdatesAnchorID)

                FeatureSection("About Toolbox") {
                    HStack(spacing: 14) {
                        Button {
                            developerMode.registerAboutHeaderTap()
                        } label: {
                            ToolboxAppIconView(size: 44)
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .pointerCursor()

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text("Toolbox \(versionString)")
                                    .toolboxFont(.headline)
                                    .onTapGesture {
                                        developerMode.registerAboutHeaderTap()
                                    }

                                if supportState.isSupporterUnlocked {
                                    StatusBadge(text: "Supporter ♥", color: .pink)
                                }

                                if let hint = developerMode.unlockProgressHint {
                                    Text(hint)
                                        .toolboxFont(.caption2.weight(.medium))
                                        .foregroundStyle(ToolboxTheme.readableAccentText(for: .purple))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.purple.opacity(0.12), in: Capsule())
                                }
                            }
                            Text("Extensible, lightweight macOS quality-of-life toolkit.")
                                .toolboxFont(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Button {
                                SupportLinks.open(SupportLinks.githubReleaseNotesURL(version: latestVersion))
                            } label: {
                                Text("View release notes on GitHub")
                                    .toolboxFont(.caption2.weight(.semibold))
                                    .foregroundStyle(ToolboxTheme.accentBlue)
                            }
                            .buttonStyle(.plain)
                            .pointerCursor()
                        }
                        Spacer()
                    }
                }
            }
            .padding(22)
            .onAppear {
                permissions.refreshInBackground()
                if iconPickerInitiallyExpanded {
                    iconPickerState.setExpanded(true, animated: false, reduceMotion: true)
                }
                if menuFeaturesInitiallyExpanded {
                    menuFeaturesState.setExpanded(true, animated: false, reduceMotion: true)
                }
                handlePendingSettingsAnchor(scrollProxy: scrollProxy)
            }
            .onChange(of: navState.pendingSettingsAnchor) { _, _ in
                handlePendingSettingsAnchor(scrollProxy: scrollProxy)
            }
            .sheet(isPresented: $developerMode.isPinPromptPresented) {
                DeveloperPinPromptView(
                    onUnlocked: {
                        HUDToast.shared.show(
                            title: "Developer Tools unlocked",
                            symbol: "wrench.and.screwdriver.fill",
                            tint: .purple
                        )
                        MainWindowController.shared.show(destination: .developer(.updates))
                    },
                    onCancel: {
                        developerMode.dismissPinPrompt()
                    }
                )
            }
        }
    }

    private func handlePendingSettingsAnchor(scrollProxy: ScrollViewProxy) {
        guard let pending = navState.pendingSettingsAnchor else { return }
        let targetID = pending.anchorID
        let requestID = pending.id
        let highlightKey = AnchorHighlightState.settingsKey(targetID)
        switch targetID {
        case StatusBarMenuAnchorID:
            menuFeaturesState.setExpanded(true, animated: false, reduceMotion: true)
        case AppearanceAnchorID where supportState.isSupporterUnlocked:
            iconPickerState.setExpanded(true, animated: false, reduceMotion: true)
        default:
            break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            MainActor.assumeIsolated {
                withAnimation(.easeInOut(duration: 0.24)) {
                    scrollProxy.scrollTo(targetID, anchor: .top)
                }
                AnchorHighlightState.shared.flash(key: highlightKey)
                if navState.pendingSettingsAnchor?.id == requestID {
                    navState.pendingSettingsAnchor = nil
                }
            }
        }
    }

    /// Dock-only options, nested under "Show in Dock" and shown only while it is on.
    private var dockOptionsGroup: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow("Reopen on Dock click", subtitle: "Show the Dashboard when you click the icon.") {
                Toggle("", isOn: $configManager.config.general.openDashboardOnDockClick)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                    .pointerCursor()
            }

            Divider()

            SettingRow("Quit from Dock", subtitle: "Close the window or quit the app.") {
                ToolboxSegmentedControl(
                    options: [DockQuitBehavior.closeWindow, DockQuitBehavior.quitApp],
                    selection: $configManager.config.general.dockQuitBehavior,
                    accentColor: ToolboxTheme.accentBlue,
                    label: { $0 == .closeWindow ? "Close window" : "Quit app" }
                )
            }
        }
        .padding(.leading, 16)
        .padding(.vertical, 2)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(ToolboxTheme.accentBlue.opacity(0.35))
                .frame(width: 2)
                .padding(.vertical, 4)
        }
    }

    private var appIconCustomizer: some View {
        let followsAppearance = configManager.config.general.appIconFollowsAppearance
        let activePreset = ToolboxIconRenderer.effectivePreset(
            requested: configManager.config.general.appIconPreset,
            isSupporter: true,
            followsAppearance: followsAppearance
        )
        let activeInlay = ToolboxIconRenderer.effectiveInlayStyle(
            requested: configManager.config.general.appIconInlayStyle,
            isSupporter: true
        )
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

        return VStack(alignment: .leading, spacing: 12) {
            SettingsDisclosureHeader(
                state: iconPickerState,
                expandHelp: "Show app icon colorways and inlays",
                collapseHelp: "Hide app icon options"
            ) { isHovered in
                HStack(alignment: .center, spacing: 12) {
                    ToolboxAppIconView(size: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("App icon")
                                .toolboxFont(.body.weight(.medium))

                            Text(followsAppearance ? "Auto (Light/Dark)" : activePreset.label)
                                .toolboxFont(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            if activeInlay == .gold {
                                StatusBadge(text: "Gold inlay", color: .orange)
                            } else if activeInlay == .muted {
                                StatusBadge(text: "Muted inlay", color: .gray)
                            }
                        }

                        Text(
                            followsAppearance
                                ? "Paper in Light Mode, Graphite in Dark Mode."
                                : "12 colorways with a Red, Muted, or Gold inlay."
                        )
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    SettingsDisclosurePill(
                        isExpanded: iconPickerState.isExpanded,
                        isHovered: isHovered
                    ) { spread in
                        AppIconFanPreview(
                            inlayStyle: configManager.config.general.appIconInlayStyle,
                            spread: spread
                        )
                    }
                }
            }

            if iconPickerState.isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(Array(AppIconPreset.allCases.enumerated()), id: \.element) { index, preset in
                            AppIconColorwayTile(
                                preset: preset,
                                isSelected: !followsAppearance && activePreset == preset,
                                inlayStyle: configManager.config.general.appIconInlayStyle,
                                revealOrder: index % 6 + index / 6,
                                isRevealed: iconPickerState.contentRevealed
                            ) {
                                configManager.config.general.appIconFollowsAppearance = false
                                configManager.config.general.appIconPreset = preset
                            }
                        }
                    }
                    .opacity(followsAppearance ? 0.45 : 1.0)

                    VStack(alignment: .leading, spacing: 12) {
                        Divider()

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Match system appearance")
                                    .toolboxFont(.callout.weight(.medium))
                                Text("Paper in Light Mode, Graphite in Dark Mode.")
                                    .toolboxFont(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            Toggle("", isOn: $configManager.config.general.appIconFollowsAppearance)
                                .labelsHidden()
                                .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                                .pointerCursor()
                        }

                        Divider()

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Spanner inlay")
                                    .toolboxFont(.callout.weight(.medium))
                                Text("Red, Muted, or Gold.")
                                    .toolboxFont(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            if !followsAppearance && configManager.config.general.appIconPreset != .toyoRed {
                                Button("Reset color") {
                                    configManager.config.general.appIconPreset = .toyoRed
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .focusEffectDisabled()
                                .pointerCursor()
                            }

                            ToolboxSegmentedControl(
                                options: AppIconInlayStyle.allCases,
                                selection: $configManager.config.general.appIconInlayStyle,
                                accentColor: activeInlay == .gold ? .orange : ToolboxTheme.accentBlue,
                                label: { $0.label }
                            )
                        }
                    }
                    .disclosureReveal(iconPickerState.contentRevealed, order: 7, step: 0.03, lift: 6)
                }
                .padding(.top, 4)
                .transition(.settingsDisclosurePanel)
            }
        }
    }

    private var accessibilityPermissionCard: some View {
        let granted = permissions.isAccessibilityGranted

        return PermissionStatusCard(
            title: "Accessibility",
            symbol: "hand.raised.fill",
            isGranted: granted,
            isWaiting: permissions.isAwaitingAccessibilityGrant,
            summary: granted
                ? "Window, mouse, and shortcut features are allowed."
                : "Needed for window, mouse, and shortcut features.",
            features: registry.modules.filter(\.requiresAccessibility)
        ) {
            if granted {
                Button("Open Settings") {
                    permissions.openAccessibilitySettings()
                }
                .buttonStyle(ToolboxQuietPillButtonStyle())
                .focusEffectDisabled()
                .help("Open Accessibility in System Settings")
                .pointerCursor()
            } else {
                if permissions.isAdHocSigned || permissions.hasAttemptedGrantWithoutSuccess {
                    Button(permissions.isResettingAccessibility ? "Resetting…" : "Reset") {
                        permissions.resetAndRegrantAccessibility()
                    }
                    .buttonStyle(ToolboxQuietPillButtonStyle())
                    .focusEffectDisabled()
                    .disabled(permissions.isResettingAccessibility)
                    .help("Clear the stale grant and ask again")
                    .pointerCursor(!permissions.isResettingAccessibility)
                }

                Button(permissions.isAwaitingAccessibilityGrant ? "Open Settings…" : "Grant access…") {
                    permissions.promptAndOpenSettings()
                }
                .buttonStyle(.toolboxProminent(.orange))
                .controlSize(.regular)
                .pointerCursor()
            }
        }
    }

    private static let screenRecordingFeatureIDs: Set<String> = [
        "screen_ocr", "quick_screenshot", "window_switcher", "window_snapper"
    ]

    private var screenRecordingPermissionCard: some View {
        let granted = screenOCR.screenRecordingGranted

        return PermissionStatusCard(
            title: "Screen Recording",
            symbol: "text.viewfinder",
            isGranted: granted,
            isWaiting: screenOCR.isAwaitingScreenPermission,
            summary: granted
                ? "Captures only the region or window you pick."
                : "Needed to capture the region or window you pick.",
            features: registry.modules.filter { Self.screenRecordingFeatureIDs.contains($0.id) }
        ) {
            if granted {
                Button("Open Settings") {
                    ScreenCapturePermission.openSystemSettings()
                }
                .buttonStyle(ToolboxQuietPillButtonStyle())
                .focusEffectDisabled()
                .help("Open Screen Recording in System Settings")
                .pointerCursor()
            } else {
                Button(screenOCR.isAwaitingScreenPermission ? "Open Settings…" : "Grant access…") {
                    if screenOCR.isAwaitingScreenPermission {
                        screenOCR.openScreenSettings()
                    } else {
                        screenOCR.requestScreenAccess()
                    }
                }
                .buttonStyle(.toolboxProminent(.orange))
                .controlSize(.regular)
                .pointerCursor()
            }
        }
    }

    private var shouldShowInputMonitoringCard: Bool {
        PermissionsManager.needsSeparateInputMonitoringGrant(
            hyperKeyEnabled: configManager.config.hyperKey.enabled,
            accessibilityGranted: permissions.isAccessibilityGranted,
            inputMonitoringGranted: permissions.isInputMonitoringGranted
        )
    }

    /// Shown only when Hyper Key is enabled, Accessibility is granted, and this macOS version
    /// still requires a separate Input Monitoring grant. On newer macOS versions Accessibility
    /// satisfies Input Monitoring, so no extra card appears.
    private var inputMonitoringPermissionCard: some View {
        PermissionStatusCard(
            title: "Input Monitoring",
            symbol: "keyboard",
            isGranted: false,
            isWaiting: permissions.isAwaitingInputMonitoringGrant,
            summary: "Hyper Key needs this on this macOS version.",
            features: registry.modules.filter { $0.id == "hyper_key" }
        ) {
            if permissions.isAdHocSigned || permissions.hasAttemptedInputMonitoringGrantWithoutSuccess {
                Button(permissions.isResettingInputMonitoring ? "Resetting…" : "Reset") {
                    permissions.resetAndRegrantInputMonitoring()
                }
                .buttonStyle(ToolboxQuietPillButtonStyle())
                .focusEffectDisabled()
                .disabled(permissions.isResettingInputMonitoring)
                .help("Clear the stale grant and ask again")
                .pointerCursor(!permissions.isResettingInputMonitoring)
            }

            Button(permissions.isAwaitingInputMonitoringGrant ? "Open Settings…" : "Grant access…") {
                if permissions.isAwaitingInputMonitoringGrant {
                    permissions.openInputMonitoringSettingsPanel()
                } else {
                    permissions.requestInputMonitoringAccess()
                }
            }
            .buttonStyle(.toolboxProminent(.orange))
            .controlSize(.regular)
            .pointerCursor()
        }
    }

    private func updateLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Toolbox: SMAppService update failed: \(error.localizedDescription)")
            configManager.config.general.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    @ViewBuilder
    private var statusBarMenuCustomizer: some View {
        let eligibleIDs = registry.modules.filter(\.supportsMenuBar).map(\.id)
        let orderedModules = registry.orderedMenuBarModules(for: configManager.config)
        let orderedIDs = orderedModules.map(\.id)
        let visibleModules = orderedModules.filter {
            configManager.config.general.isModuleVisibleInMenuBar($0.id)
        }
        let menuPositions = Dictionary(
            uniqueKeysWithValues: visibleModules.enumerated().map { ($0.element.id, $0.offset + 1) }
        )

        VStack(alignment: .leading, spacing: 12) {
            SettingsDisclosureHeader(
                state: menuFeaturesState,
                expandHelp: "Choose and reorder the features in the menu",
                collapseHelp: "Hide the feature list"
            ) { isHovered in
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Displayed features")
                                .toolboxFont(.callout.weight(.semibold))
                            StatusBadge(
                                text: "\(visibleModules.count) of \(orderedModules.count) shown",
                                color: visibleModules.isEmpty ? .orange : .blue
                            )
                        }
                        Text("Pick and order the rows in the menu.")
                            .toolboxFont(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    SettingsDisclosurePill(
                        isExpanded: menuFeaturesState.isExpanded,
                        isHovered: isHovered,
                        collapsedLabel: "Edit"
                    ) { spread in
                        FeatureSymbolStack(modules: visibleModules, spread: spread)
                    }
                }
            }

            if menuFeaturesState.isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 12) {
                        Text("Hidden features keep running. Drag rows to reorder.")
                            .toolboxFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 12)

                        if configManager.config.general.hasCustomMenuBarLayout {
                            Button("Reset layout") {
                                dragState.cancelActiveDrag()
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    configManager.config.general.resetMenuBarLayout()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .focusEffectDisabled()
                            .help("Restore the default order and visibility")
                            .pointerCursor()
                        }
                    }
                    .disclosureReveal(menuFeaturesState.contentRevealed, order: 0, lift: 4)

                VStack(spacing: 8) {
                    ForEach(Array(orderedModules.enumerated()), id: \.element.id) { index, module in
                        menuBarModuleRow(
                            module: module,
                            index: index,
                            menuPosition: menuPositions[module.id],
                            totalCount: orderedModules.count,
                            eligibleIDs: eligibleIDs,
                            orderedIDs: orderedIDs
                        )
                        .disclosureReveal(menuFeaturesState.contentRevealed, order: index + 1, step: 0.022, lift: 6)
                    }
                }
                .animation(dragState.animatedReorder ? .easeInOut(duration: 0.16) : nil, value: orderedIDs)
                .onPreferenceChange(MenuBarModuleRowHeightKey.self) { heights in
                    MainActor.assumeIsolated {
                        dragState.rowHeights = heights
                    }
                }
                .onChange(of: orderedIDs) { _, newIDs in
                    if let layout = dragState.layout, layout.items.map(\.id) != newIDs {
                        dragState.cancelActiveDrag()
                    }
                }
                .onDisappear {
                    dragState.clearDragState()
                }
                }
                .transition(.settingsDisclosurePanel)
            }

            Divider()

            SettingRow(
                "Show quick action buttons",
                subtitle: "Clipboard, Keep Awake, and mic buttons at the bottom."
            ) {
                Toggle("", isOn: $configManager.config.general.showQuickActionsInMenuBar)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Show quick commands",
                subtitle: "Active Custom Commands, when that feature is on."
            ) {
                Toggle("", isOn: $configManager.config.general.showQuickCommandsInMenuBar)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                    .pointerCursor()
            }
        }
    }

    private func menuBarModuleRow(
        module: any ToolboxModule,
        index: Int,
        menuPosition: Int?,
        totalCount: Int,
        eligibleIDs: [String],
        orderedIDs: [String]
    ) -> some View {
        let isVisible = configManager.config.general.isModuleVisibleInMenuBar(module.id)
        let isModuleEnabled = module.isEnabled(in: configManager.config)
        let canMoveUp = index > 0
        let canMoveDown = index < totalCount - 1
        let canDrag = orderedIDs.count > 1
        let isDragged = dragState.draggedID == module.id
        let isSettling = !isDragged && dragState.settlingID == module.id
        let dragShift = dragState.restingShift(for: module.id)
        let rowOffsetY = isDragged ? dragState.dragOffsetY : (isSettling ? dragState.settlingOffsetY : dragShift)

        return HStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "line.3.horizontal")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(isDragged ? Color.blue : Color.secondary.opacity(0.6))
                    .frame(width: 14, height: 36)

                MenuFeatureIconTile(
                    symbolName: module.symbolName,
                    accentColor: module.accentColor,
                    isVisible: isVisible,
                    menuPosition: menuPosition
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(module.name)
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(isVisible ? .primary : .secondary)

                        if !isModuleEnabled {
                            Text("Off")
                                .toolboxFont(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                                .help("This feature is turned off. Its menu row shows it as off.")
                        }
                    }

                    Text(module.tagline)
                        .toolboxFont(.caption)
                        .foregroundStyle(Color.primary.opacity(isVisible ? 0.6 : 0.42))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .menuRowHover(cornerRadius: 6)
            .contentShape(Rectangle())
            .overlay(
                ReorderRowDragSurface(
                    canDrag: canDrag,
                    dragThreshold: 2,
                    hoverCursor: canDrag ? .openHand : .arrow,
                    toolTip: dragState.isDragging ? nil : "Drag to reorder",
                    onClick: nil,
                    onDragStart: { [weak dragState] _, cancelHook in
                        dragState?.beginDrag(
                            id: module.id,
                            itemIDs: orderedIDs,
                            spacing: 8,
                            topInset: 0,
                            fallbackHeight: 60,
                            onExternalCancel: cancelHook
                        )
                    },
                    onDragMove: { [weak dragState] startDocY, currentDocY in
                        dragState?.updateDrag(rawDeltaY: currentDocY - startDocY)
                    },
                    onDragEnd: { [weak dragState] in
                        dragState?.finishDrag { draggedID, targetID, _ in
                            configManager.config.general.moveModuleInMenuBar(
                                fromId: draggedID,
                                toId: targetID,
                                allModuleIDs: eligibleIDs
                            )
                        }
                    },
                    onEscapeCancel: { [weak dragState] in
                        dragState?.cancelActiveDrag()
                    }
                )
            )

            HStack(spacing: 10) {
                HStack(spacing: 0) {
                    Button {
                        dragState.cancelActiveDrag()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            configManager.config.general.moveModuleInMenuBar(
                                id: module.id,
                                direction: -1,
                                allModuleIDs: eligibleIDs
                            )
                        }
                    } label: {
                        Image(systemName: "chevron.up")
                            .toolboxFont(.system(size: 10, weight: .bold))
                            .foregroundStyle(canMoveUp ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: 28, height: 26)
                            .contentShape(Rectangle())
                            .menuRowHover(cornerRadius: 5)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .disabled(!canMoveUp)
                    .help("Move Up")
                    .pointerCursor(canMoveUp)

                    Divider()
                        .frame(height: 16)

                    Button {
                        dragState.cancelActiveDrag()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            configManager.config.general.moveModuleInMenuBar(
                                id: module.id,
                                direction: 1,
                                allModuleIDs: eligibleIDs
                            )
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .toolboxFont(.system(size: 10, weight: .bold))
                            .foregroundStyle(canMoveDown ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: 28, height: 26)
                            .contentShape(Rectangle())
                            .menuRowHover(cornerRadius: 5)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .disabled(!canMoveDown)
                    .help("Move Down")
                    .pointerCursor(canMoveDown)
                }
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                )

                Toggle("", isOn: Binding(
                    get: { configManager.config.general.isModuleVisibleInMenuBar(module.id) },
                    set: { newVal in
                        dragState.cancelActiveDrag()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            configManager.config.general.setModuleVisibleInMenuBar(module.id, visible: newVal)
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(StatusBarSwitchToggleStyle(onColor: .blue))
                .help(isVisible ? "Hide from Status Bar Menu" : "Show in Status Bar Menu")
                .pointerCursor()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            if isDragged {
                shape
                    .fill(.regularMaterial)
                    .overlay(shape.fill(Color.blue.opacity(0.10)))
            } else {
                shape
                    .fill(Color.primary.opacity(isVisible ? 0.035 : 0.015))
                    .overlay(
                        shape.fill(
                            LinearGradient(
                                colors: [module.accentColor.opacity(isVisible ? 0.10 : 0), .clear],
                                startPoint: .leading,
                                endPoint: .init(x: 0.55, y: 0.5)
                            )
                        )
                    )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDragged ? Color.blue.opacity(0.65) : Color.primary.opacity(isVisible ? 0.10 : 0.05),
                    lineWidth: isDragged ? 1.5 : 0.75
                )
        )
        .animation(.spring(response: 0.34, dampingFraction: 0.8), value: isVisible)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: MenuBarModuleRowHeightKey.self, value: [module.id: proxy.size.height])
            }
        )
        .scaleEffect(isDragged ? 1.015 : 1.0)
        .shadow(color: .black.opacity(isDragged ? 0.22 : 0), radius: isDragged ? 10 : 0, y: isDragged ? 4 : 0)
        .animation(.easeOut(duration: 0.12), value: isDragged)
        .offset(y: rowOffsetY)
        .animation(
            dragState.layout != nil && !isDragged
                ? .interactiveSpring(response: 0.22, dampingFraction: 0.86)
                : nil,
            value: dragShift
        )
        .zIndex(isDragged ? 100 : (isSettling ? 50 : 0))
    }
}

private struct MenuBarModuleRowHeightKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Feature icon for a Displayed features row: accent tile when the feature is in the
/// menu (with its menu position), greyed out when hidden.
private struct MenuFeatureIconTile: View {
    let symbolName: String
    let accentColor: Color
    let isVisible: Bool
    let menuPosition: Int?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        Image(systemName: symbolName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isVisible ? ToolboxTheme.readableAccentText(for: accentColor) : Color.secondary)
            .frame(width: 36, height: 36)
            .background(
                shape.fill(
                    LinearGradient(
                        colors: isVisible
                            ? [accentColor.opacity(0.28), accentColor.opacity(0.14)]
                            : [Color.primary.opacity(0.06), Color.primary.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(shape.strokeBorder(isVisible ? accentColor.opacity(0.32) : Color.primary.opacity(0.08), lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if let menuPosition {
                    Text("\(menuPosition)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Circle().fill(ToolboxTheme.accentBlue))
                        .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        .offset(x: 6, y: -6)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                        .help("Position \(menuPosition) in the menu")
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.7), value: menuPosition)
            .animation(.easeOut(duration: 0.2), value: isVisible)
    }
}
