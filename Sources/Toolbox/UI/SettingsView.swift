import ServiceManagement
import SwiftUI

@MainActor
private final class SettingsIconPickerState: ObservableObject {
    @Published var isExpanded = false
}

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
    @StateObject private var iconPickerState = SettingsIconPickerState()
    private let iconPickerInitiallyExpanded: Bool

    init(iconPickerInitiallyExpanded: Bool = false) {
        self.iconPickerInitiallyExpanded = iconPickerInitiallyExpanded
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
            VStack(alignment: .leading, spacing: 22) {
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
                            Text("Manage appearance, app presence, menu bar layout, permissions, and updates.")
                                .toolboxFont(.callout)
                                .foregroundStyle(Color.primary.opacity(0.74))
                        }
                        .textSelection(.enabled)

                        Spacer()
                    }
                }

                FeatureSection(
                    "Appearance",
                    subtitle: supportState.isSupporterUnlocked
                        ? "Customize the app icon colorway and text size across windows, popovers, and HUDs."
                        : "Adjust text size across windows, popovers, and floating HUDs."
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
                }

                FeatureSection("App Presence & Startup", subtitle: "Choose where Toolbox appears and when it opens.") {
                    SettingRow("Show icon in Menu Bar", subtitle: "Quick toggles and shortcuts from the top status bar.") {
                        Toggle("", isOn: Binding(
                            get: { configManager.config.general.showInMenuBar },
                            set: { newVal in
                                configManager.config.general.showInMenuBar = newVal
                                if !newVal && !configManager.config.general.showInDock {
                                    configManager.config.general.showInDock = true
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                        .pointerCursor()
                    }

                    Divider()

                    SettingRow("Show icon in Dock", subtitle: "Switch quickly with ⌘ Tab or click the Dock icon to reopen.") {
                        Toggle("", isOn: Binding(
                            get: { configManager.config.general.showInDock },
                            set: { newVal in
                                configManager.config.general.showInDock = newVal
                                if !newVal && !configManager.config.general.showInMenuBar {
                                    configManager.config.general.showInMenuBar = true
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                        .pointerCursor()
                    }

                    Divider()

                    SettingRow("Open Dashboard on launch", subtitle: "Show the Dashboard window when Toolbox starts.") {
                        Toggle("", isOn: $configManager.config.general.openDashboardOnLaunch)
                            .labelsHidden()
                            .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                            .pointerCursor()
                    }

                    Divider()

                    let dockEnabled = configManager.config.general.showInDock
                    SettingRow(
                        "Open Dashboard on Dock click",
                        subtitle: dockEnabled
                            ? "Reopen the window when clicking the Dock icon while Toolbox runs in the background."
                            : "Reopen the window when clicking the Dock icon. Requires \"Show icon in Dock\" above."
                    ) {
                        Toggle("", isOn: $configManager.config.general.openDashboardOnDockClick)
                            .labelsHidden()
                            .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                            .pointerCursor(dockEnabled)
                    }
                    .disabled(!dockEnabled)
                    .opacity(dockEnabled ? 1.0 : 0.48)

                    Divider()

                    SettingRow(
                        "When clicking Quit on Dock",
                        subtitle: dockEnabled
                            ? "Close the Dashboard window when open (keep running in background), or quit Toolbox."
                            : "Choose Dock Quit behavior. Requires \"Show icon in Dock\" above."
                    ) {
                        ToolboxSegmentedControl(
                            options: [DockQuitBehavior.closeWindow, DockQuitBehavior.quitApp],
                            selection: $configManager.config.general.dockQuitBehavior,
                            accentColor: ToolboxTheme.accentBlue,
                            label: { $0 == .closeWindow ? "Close Window" : "Quit Toolbox" }
                        )
                    }
                    .disabled(!dockEnabled)
                    .opacity(dockEnabled ? 1.0 : 0.48)

                    Divider()

                    SettingRow("Launch Toolbox at login") {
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
                    subtitle: "Choose the menu bar icon and which features appear in the popover.",
                    highlightKey: AnchorHighlightState.settingsKey(StatusBarMenuAnchorID),
                    highlightColor: ToolboxTheme.accentBlue
                ) {
                    SettingRow(
                        "Menu bar icon",
                        subtitle: "Choose the monochrome silhouette shown in the macOS menu bar."
                    ) {
                        HStack(spacing: 10) {
                            Image(nsImage: MenuBarController.makeStatusBarIcon(
                                isActive: true,
                                style: configManager.config.general.menuBarIconStyle
                            ))
                            .renderingMode(.template)
                            .foregroundStyle(.primary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

                            ToolboxSegmentedControl(
                                options: MenuBarIconStyle.allCases,
                                selection: $configManager.config.general.menuBarIconStyle,
                                accentColor: ToolboxTheme.accentBlue,
                                label: { $0.label }
                            )
                        }
                    }

                    Divider()

                    statusBarMenuCustomizer
                }
                .id(StatusBarMenuAnchorID)

                FeatureCardGridSection("Permissions", subtitle: "System access used locally on your Mac.") {
                    Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                        GridRow {
                            accessibilityPermissionCard
                            screenRecordingPermissionCard
                        }
                        if shouldShowInputMonitoringCard {
                            GridRow {
                                inputMonitoringPermissionCard
                            }
                        }
                    }
                }

                FeatureSection(
                    "Software Updates",
                    subtitle: "Checks GitHub Releases silently in the background.",
                    highlightKey: AnchorHighlightState.settingsKey(SoftwareUpdatesAnchorID),
                    highlightColor: ToolboxTheme.accentBlue
                ) {
                    SoftwareUpdateStatusContent()

                    if updateManager.isSparkleAvailable {
                        Divider()

                        SettingRow("Automatically check for updates", subtitle: "Checks hourly in the background and alerts you when an update is ready.") {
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
                            HStack(spacing: 6) {
                                Text("Config file: \(configManager.configURL.path)")
                                    .toolboxFont(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(configManager.configURL.path)
                                    .textSelection(.enabled)
                                Button("Reveal") {
                                    NSWorkspace.shared.activateFileViewerSelecting([configManager.configURL])
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .focusEffectDisabled()
                                .pointerCursor()
                            }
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
                permissions.refresh()
                if iconPickerInitiallyExpanded {
                    iconPickerState.isExpanded = true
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
                            StatusBadge(text: "Gold Inlay", color: .orange)
                        } else if activeInlay == .muted {
                            StatusBadge(text: "Muted Inlay", color: .gray)
                        }
                    }

                    Text(
                        followsAppearance
                            ? "Automatically uses Paper in Light Mode and Graphite in Dark Mode."
                            : "Choose from 12 curated colorways and Red, Muted, or Gold spanner inlay."
                    )
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        iconPickerState.isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(iconPickerState.isExpanded ? "Hide" : "Customize")
                            .toolboxFont(.caption.weight(.semibold))
                        Image(systemName: iconPickerState.isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focusEffectDisabled()
                .pointerCursor()
            }

            if iconPickerState.isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(AppIconPreset.allCases) { preset in
                            let isSelected = !followsAppearance && activePreset == preset

                            Button {
                                configManager.config.general.appIconFollowsAppearance = false
                                configManager.config.general.appIconPreset = preset
                            } label: {
                                VStack(spacing: 4) {
                                    ZStack(alignment: .bottomTrailing) {
                                        ToolboxAppIconView(
                                            size: 40,
                                            overridePreset: preset,
                                            overrideSupporter: true,
                                            overrideInlayStyle: configManager.config.general.appIconInlayStyle,
                                            applySupporterGating: false
                                        )
                                        .padding(4)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(isSelected ? ToolboxTheme.accentBlue.opacity(0.14) : Color.primary.opacity(0.04))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(
                                                    isSelected ? ToolboxTheme.accentBlue : Color.primary.opacity(0.10),
                                                    lineWidth: isSelected ? 2 : 1
                                                )
                                        )

                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(3.5)
                                                .background(Circle().fill(ToolboxTheme.accentBlue))
                                                .offset(x: 2, y: 2)
                                        }
                                    }

                                    Text(preset.label)
                                        .toolboxFont(.caption2.weight(isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .help("Use \(preset.label) app icon colorway.")
                            .pointerCursor()
                        }
                    }
                    .opacity(followsAppearance ? 0.45 : 1.0)

                    Divider()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Match system appearance")
                                .toolboxFont(.callout.weight(.medium))
                            Text("Automatically switch between Paper (Light) and Graphite (Dark).")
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
                            Text("Switch between signature Red, understated Muted, or Supporter Gold.")
                                .toolboxFont(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        if !followsAppearance && configManager.config.general.appIconPreset != .toyoRed {
                            Button("Reset Color") {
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
                .padding(.top, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var accessibilityPermissionCard: some View {
        let granted = permissions.isAccessibilityGranted
        let tint: Color = granted ? .green : .orange

        return SectionCard(accentTint: tint) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(tint.opacity(0.15))
                        .frame(width: 38, height: 38)
                    Image(systemName: "hand.raised.fill")
                        .toolboxFont(.body.weight(.semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Accessibility")
                        .toolboxFont(.callout.weight(.semibold))
                    StatusBadge(
                        text: granted
                            ? "Granted"
                            : (permissions.isAwaitingAccessibilityGrant ? "Waiting…" : "Not Granted"),
                        color: tint
                    )
                }

                Spacer(minLength: 0)
            }

            Text(
                granted
                    ? "All Accessibility-powered features (window and mouse control, shortcut interception, auto-paste, and Caps Lock Hyper Key) are authorized."
                    : "Used locally for Dock Click to Minimize, Scroll Direction, Keyboard Lock, Auto-Paste (⌘ V), call keybind relays, Finder Enhancer, Window Switcher, Window Snapper, and Caps Lock Hyper Key."
            )
            .toolboxFont(.caption)
            .foregroundStyle(Color.primary.opacity(0.72))
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)

            Spacer(minLength: 0)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    accessibilityPermissionButtons(granted: granted)
                }
                VStack(alignment: .leading, spacing: 8) {
                    accessibilityPermissionButtons(granted: granted)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func accessibilityPermissionButtons(granted: Bool) -> some View {
        if granted {
            Button("Open Settings…") {
                permissions.openAccessibilitySettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .pointerCursor()
        } else {
            if permissions.isAdHocSigned || permissions.hasAttemptedGrantWithoutSuccess {
                Button(permissions.isResettingAccessibility ? "Resetting…" : "Reset Permission") {
                    permissions.resetAndRegrantAccessibility()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(permissions.isResettingAccessibility)
                .pointerCursor(!permissions.isResettingAccessibility)
            }

            Button(permissions.isAwaitingAccessibilityGrant ? "Open Settings…" : "Grant Access…") {
                permissions.promptAndOpenSettings()
            }
            .buttonStyle(.toolboxProminent(.orange))
            .controlSize(.regular)
            .pointerCursor()
        }
    }

    private var screenRecordingPermissionCard: some View {
        let granted = screenOCR.screenRecordingGranted
        let tint: Color = granted ? .green : .orange

        return SectionCard(accentTint: tint) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(tint.opacity(0.15))
                        .frame(width: 38, height: 38)
                    Image(systemName: "text.viewfinder")
                        .toolboxFont(.body.weight(.semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Screen Recording")
                        .toolboxFont(.callout.weight(.semibold))
                    StatusBadge(
                        text: granted
                            ? "Granted"
                            : (screenOCR.isAwaitingScreenPermission ? "Waiting…" : "Not Granted"),
                        color: tint
                    )
                }

                Spacer(minLength: 0)
            }

            Text(
                granted
                    ? "Screen capture features (Screen OCR, Quick Screenshot, and optional window thumbnails) are authorized to capture only what you select."
                    : "Used locally by Screen OCR, Quick Screenshot, and optional Window Switcher / Window Snapper thumbnails to capture the region or window you select."
            )
            .toolboxFont(.caption)
            .foregroundStyle(Color.primary.opacity(0.72))
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if !granted {
                    Button(screenOCR.isAwaitingScreenPermission ? "Open Settings…" : "Grant Screen Access…") {
                        if screenOCR.isAwaitingScreenPermission {
                            screenOCR.openScreenSettings()
                        } else {
                            screenOCR.requestScreenAccess()
                        }
                    }
                    .buttonStyle(.toolboxProminent(.orange))
                    .controlSize(.regular)
                    .pointerCursor()
                } else {
                    Button("Open Settings…") {
                        ScreenCapturePermission.openSystemSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .pointerCursor()
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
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
        let tint: Color = .orange

        return SectionCard(accentTint: tint) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(tint.opacity(0.15))
                        .frame(width: 38, height: 38)
                    Image(systemName: "keyboard")
                        .toolboxFont(.body.weight(.semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Input Monitoring")
                        .toolboxFont(.callout.weight(.semibold))
                    StatusBadge(
                        text: permissions.isAwaitingInputMonitoringGrant ? "Waiting…" : "Not Granted",
                        color: tint
                    )
                }

                Spacer(minLength: 0)
            }

            Text("Caps Lock Hyper Key needs an additional Input Monitoring grant on this macOS version. All other features work without it.")
                .toolboxFont(.caption)
                .foregroundStyle(Color.primary.opacity(0.72))
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Spacer(minLength: 0)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    inputMonitoringPermissionButtons
                }
                VStack(alignment: .leading, spacing: 8) {
                    inputMonitoringPermissionButtons
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var inputMonitoringPermissionButtons: some View {
        if permissions.isAdHocSigned || permissions.hasAttemptedInputMonitoringGrantWithoutSuccess {
            Button(permissions.isResettingInputMonitoring ? "Resetting…" : "Reset Permission") {
                permissions.resetAndRegrantInputMonitoring()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(permissions.isResettingInputMonitoring)
            .pointerCursor(!permissions.isResettingInputMonitoring)
        }

        Button(permissions.isAwaitingInputMonitoringGrant ? "Open Settings…" : "Grant Access…") {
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

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Displayed Features")
                            .toolboxFont(.callout.weight(.semibold))
                        StatusBadge(
                            text: "\(visibleModules.count) of \(orderedModules.count) shown",
                            color: visibleModules.isEmpty ? .orange : .blue
                        )
                    }
                    Text("Hiding a feature removes its row (and, for Call Controls, its one-click Mic/Cycle Output actions) from the status bar menu. Enabled features keep running in the background.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                if configManager.config.general.hasCustomMenuBarLayout {
                    Button("Reset Layout") {
                        dragState.cancelActiveDrag()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            configManager.config.general.resetMenuBarLayout()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()
                }
            }

            VStack(spacing: 8) {
                ForEach(Array(orderedModules.enumerated()), id: \.element.id) { index, module in
                    menuBarModuleRow(
                        module: module,
                        index: index,
                        totalCount: orderedModules.count,
                        eligibleIDs: eligibleIDs,
                        orderedIDs: orderedIDs
                    )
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

            Divider()

            SettingRow(
                "Show Quick Action buttons",
                subtitle: "Include the one-click Clipboard, Keep Awake, and Call Controls (Mic/Cycle Output) buttons at the bottom of the menu."
            ) {
                Toggle("", isOn: $configManager.config.general.showQuickActionsInMenuBar)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Show Quick Commands list",
                subtitle: "Include active Custom Commands in the menu when Custom Commands is enabled."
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
                    .foregroundStyle(isDragged ? Color.blue : Color.secondary)
                    .frame(width: 14, height: 28)

                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(module.accentColor.opacity(isVisible ? 0.16 : 0.08))
                        .frame(width: 28, height: 28)
                    Image(systemName: module.symbolName)
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(isVisible ? module.accentColor : Color.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(module.name)
                        .toolboxFont(.callout.weight(.medium))
                        .foregroundStyle(isVisible ? .primary : .secondary)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(isModuleEnabled ? Color.green : Color.secondary.opacity(0.45))
                            .frame(width: 5, height: 5)
                        Text(isModuleEnabled ? "Module enabled" : "Module disabled")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(isVisible ? "Shown in menu" : "Hidden from menu")
                            .toolboxFont(.caption2.weight(.medium))
                            .foregroundStyle(isVisible ? ToolboxTheme.readableAccentText(for: .blue) : Color.secondary)
                    }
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
                            fallbackHeight: 52,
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
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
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
        .padding(.vertical, 8)
        .background {
            if isDragged {
                RoundedRectangle(cornerRadius: 9)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(Color.blue.opacity(0.10))
                    )
            } else {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.primary.opacity(isVisible ? 0.045 : 0.02))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(
                    isDragged ? Color.blue.opacity(0.65) : Color.primary.opacity(isVisible ? 0.09 : 0.04),
                    lineWidth: isDragged ? 1.5 : 0.75
                )
        )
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
