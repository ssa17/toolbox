import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Window Snapper settings tabs, ordered the way people move windows:
/// the overview first, then each snapping method, then saved profiles.
enum WindowSnapperSettingsTab: String, CaseIterable, Identifiable {
    case general = "general"
    case topEdgePanel = "top_edge_panel"
    case zones = "zones"
    case keyboard = "keyboard"
    case profiles = "profiles"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .general: return "General"
        case .topEdgePanel: return "Top Panel"
        case .zones: return "Zones"
        case .keyboard: return "Keyboard"
        case .profiles: return "Profiles"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .topEdgePanel: return "dock.arrow.down.rectangle"
        case .zones: return "rectangle.3.group"
        case .keyboard: return "keyboard"
        case .profiles: return "sparkles.rectangle.stack"
        }
    }

    /// Tab that owns a deep-link anchor (e.g. "Edit in Window Snapper" from the Keyboard Shortcuts hub).
    static func tab(focusing anchor: ModuleFocusAnchor) -> WindowSnapperSettingsTab? {
        switch anchor {
        case .shortcuts: return .keyboard
        case .floatingPill: return nil
        }
    }
}

/// Groups shown on the Keyboard tab. Every hotkey action appears in exactly one group.
enum WindowSnapperShortcutGroup: String, CaseIterable, Identifiable {
    case basics = "basics"
    case quarters = "quarters"
    case displays = "displays"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .basics: return "Halves & Basics"
        case .quarters: return "Quarters"
        case .displays: return "Displays"
        }
    }

    var actions: [WindowSnapperHotKeyAction] {
        switch self {
        case .basics:
            return [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .maximize, .center, .restorePreSnap]
        case .quarters:
            return [.topLeft, .topRight, .bottomLeft, .bottomRight]
        case .displays:
            return [.previousDisplay, .nextDisplay]
        }
    }
}

extension WindowSnapperShortcutPreset {
    var hotKeys: WindowSnapperHotKeys {
        switch self {
        case .toolboxSafe: return .toolboxSafe
        case .rectangleStyle: return .rectangleStyle
        case .manual: return .unbound
        }
    }

    /// Short chip label for the Keyboard tab's preset row.
    var chipLabel: String {
        switch self {
        case .toolboxSafe: return "Toolbox ⌃⌥⌘"
        case .rectangleStyle: return "Rectangle ⌃⌥"
        case .manual: return "None"
        }
    }

    var chipHelp: String {
        switch self {
        case .toolboxSafe: return "⌃⌥⌘ chords that avoid macOS, Terminal, and IDE shortcuts"
        case .rectangleStyle: return "Classic ⌃⌥ arrow keys, Return to maximize"
        case .manual: return "Clear every shortcut so you can set only the ones you want"
        }
    }

    /// The preset whose bindings exactly match `hotKeys`, or nil once any shortcut is customized.
    static func matching(_ hotKeys: WindowSnapperHotKeys) -> WindowSnapperShortcutPreset? {
        allCases.first { $0.hotKeys == hotKeys }
    }

    /// One-line summary for the General tab's Keyboard card, e.g. "Toolbox ⌃⌥⌘ keys" or "Custom · 9 of 13 set".
    static func statusSummary(for hotKeys: WindowSnapperHotKeys) -> String {
        let actions = WindowSnapperShortcutGroup.allCases.flatMap(\.actions)
        let setCount = actions.filter { !hotKeys.shortcut(for: $0).isEmpty }.count
        if setCount == 0 {
            return "No shortcuts set"
        }
        switch matching(hotKeys) {
        case .toolboxSafe: return "Toolbox ⌃⌥⌘ keys"
        case .rectangleStyle: return "Rectangle ⌃⌥ keys"
        case .manual, .none: return "Custom · \(setCount) of \(actions.count) set"
        }
    }
}

enum ProfileTemplateFilterCount: String, CaseIterable, Identifiable {
    case all = "all"
    case one = "1"
    case two = "2"
    case three = "3"
    case fourOrSix = "4_6"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .one: return "1 App"
        case .two: return "2 Apps"
        case .three: return "3 Apps"
        case .fourOrSix: return "4+ Apps"
        }
    }

    func matches(_ preset: DisplayPresetKind) -> Bool {
        switch self {
        case .all: return preset != .custom
        case .one: return preset.zoneCount == 1
        case .two: return preset.zoneCount == 2
        case .three: return preset.zoneCount == 3
        case .fourOrSix: return preset.zoneCount >= 4
        }
    }
}

struct InstalledAppCandidate: Identifiable, Hashable, Sendable {
    var id: String { bundleIdentifier }
    let name: String
    let bundleIdentifier: String
    let appURL: URL
}

@MainActor
final class WindowAnimationPreviewState: ObservableObject {
    /// 0 = Floating, 1 = Left Half, 2 = Right Half
    @Published var pose: Int = 0

    func play(speed: WindowAnimationSpeed) {
        let nextPose = (pose + 1) % 3
        if speed.isAnimated {
            withAnimation(.easeOut(duration: speed.snapDuration)) {
                pose = nextPose
            }
        } else {
            var tx = Transaction(animation: nil)
            tx.disablesAnimations = true
            withTransaction(tx) {
                pose = nextPose
            }
        }
    }

    var currentPoseLabel: String {
        switch pose {
        case 1: return "Left Half"
        case 2: return "Right Half"
        default: return "Floating"
        }
    }
}

/// Explicit state for the higher-level "Apply when a display connects" toggle.
/// Turning the toggle on reveals the profile picker and requires picking a profile before auto-apply activates.
enum AutoApplyOnConnectState: Equatable {
    case unavailable
    case off
    case awaitingProfilePick
    case active(WorkspaceProfile)

    var isToggleOn: Bool {
        switch self {
        case .unavailable, .off: return false
        case .awaitingProfilePick, .active: return true
        }
    }

    var selectedProfile: WorkspaceProfile? {
        if case .active(let profile) = self { return profile }
        return nil
    }

    var needsProfilePick: Bool {
        if case .awaitingProfilePick = self { return true }
        return false
    }

    static func resolve(
        profiles: [WorkspaceProfile],
        autoApplyProfileID: String?,
        awaitingProfilePick: Bool
    ) -> AutoApplyOnConnectState {
        guard !profiles.isEmpty else { return .unavailable }
        if let id = autoApplyProfileID, let matched = profiles.first(where: { $0.id == id }) {
            return .active(matched)
        }
        return awaitingProfilePick ? .awaitingProfilePick : .off
    }
}

@MainActor
final class WindowSnapperSettingsUIState: ObservableObject {
    @Published var selectedTab: WindowSnapperSettingsTab
    @Published var showFineTuning: Bool
    /// True after the user flips the higher-level "Apply on display connect" toggle on
    /// and before they choose a profile from the revealed picker.
    @Published var awaitingAutoApplyProfilePick: Bool
    /// Key the zone grid goes back to when it is switched on again from the General tab.
    @Published var lastGridModifier: DragModifierChoice = .shift
    @Published var selectedDisplayID: CGDirectDisplayID? = nil
    @Published var editingProfileDraft: WorkspaceProfile? = nil
    @Published var pendingDeleteProfile: WorkspaceProfile? = nil
    @Published var isCreatingNewProfile: Bool = false
    @Published var profileBuilderDisplayID: CGDirectDisplayID? = nil
    @Published var editingVariantDisplayCount: Int = 1
    @Published var editingDisplayRole: ProfileDisplayRole = .main
    @Published var profileTemplateFilter: ProfileTemplateFilterCount = .all
    @Published var showProfileTemplatePicker: Bool = false
    @Published var selectedTopEdgeSlotIndex: Int = 0
    @Published var installedApps: [InstalledAppCandidate] = []
    let animationPreview = WindowAnimationPreviewState()

    init(
        selectedTab: WindowSnapperSettingsTab = .general,
        showFineTuning: Bool = false,
        awaitingAutoApplyProfilePick: Bool = false,
        editingProfileDraft: WorkspaceProfile? = nil,
        editingVariantDisplayCount: Int = 1
    ) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
        self.awaitingAutoApplyProfilePick = awaitingAutoApplyProfilePick
        self.editingProfileDraft = editingProfileDraft
        self.editingVariantDisplayCount = editingVariantDisplayCount
    }
}

struct WindowSnapperSettingsView: View {
    @Environment(\.toolboxScrollToAnchor) var scrollToAnchor
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var displayRegistry = DisplayRegistry.shared
    @ObservedObject var overlayController = ZoneOverlayController.shared
    @ObservedObject var screenOCR = ModuleRegistry.shared.screenOCR
    @ObservedObject var navState = MainWindowController.shared.navState
    @ObservedObject var module: WindowSnapperModule
    @ObservedObject var profileEngine: ProfileEngine
    @StateObject var uiState: WindowSnapperSettingsUIState

    init(
        module: WindowSnapperModule,
        initialTab: WindowSnapperSettingsTab = .general,
        showFineTuning: Bool = false,
        awaitingAutoApplyProfilePick: Bool = false,
        initialEditingProfile: WorkspaceProfile? = nil,
        initialVariantDisplayCount: Int = 1
    ) {
        self.module = module
        _profileEngine = ObservedObject(wrappedValue: module.profileEngine)
        _uiState = StateObject(
            wrappedValue: WindowSnapperSettingsUIState(
                selectedTab: initialTab,
                showFineTuning: showFineTuning,
                awaitingAutoApplyProfilePick: awaitingAutoApplyProfilePick,
                editingProfileDraft: initialEditingProfile,
                editingVariantDisplayCount: initialVariantDisplayCount
            )
        )
    }

    var readableAccent: Color {
        ToolboxTheme.readableAccentText(for: module.accentColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if module.sequoiaConflictStatus.shouldWarn(for: configManager.config.windowSnapper) {
                MacOSTilingTipBanner(module: module)
            }

            ViewThatFits(in: .horizontal) {
                settingsTabBar(.iconAndLabel)
                    .frame(minWidth: 560)
                settingsTabBar(.label)
                    .frame(minWidth: 400)
                settingsTabBar(.iconOnly)
            }

            switch uiState.selectedTab {
            case .general:
                generalTab
            case .topEdgePanel:
                topEdgePanelTab
            case .zones:
                zonesTab
            case .keyboard:
                keyboardTab
            case .profiles:
                profilesTab
            }
        }
        .onAppear {
            applyPendingFocus(navState.pendingModuleFocus)
            displayRegistry.refresh(gaps: configManager.config.windowSnapper.gaps)
            module.refreshSequoiaConflictStatus()
            if !PermissionsManager.isRunningInDiagnosticMode {
                screenOCR.refreshScreenPermission()
            }
            if uiState.selectedDisplayID == nil {
                uiState.selectedDisplayID = displayRegistry.mainDisplay()?.displayID
            }
            if uiState.profileBuilderDisplayID == nil {
                uiState.profileBuilderDisplayID = displayRegistry.mainDisplay()?.displayID
            }
            if uiState.installedApps.isEmpty {
                loadInstalledAppsAsync()
            }
        }
        .onDisappear {
            if !overlayController.isEditingOnScreen {
                overlayController.hideAllPreviews()
            }
        }
        .onChange(of: navState.pendingModuleFocus) { _, pending in
            applyPendingFocus(pending)
        }
    }

    enum TabBarStyle {
        case iconAndLabel, label, iconOnly
    }

    func settingsTabBar(_ style: TabBarStyle) -> some View {
        let symbolProvider: ((WindowSnapperSettingsTab) -> String?)? = style == .label
            ? nil
            : { tab in tab.symbolName }
        return ToolboxSegmentedControl(
            options: Array(WindowSnapperSettingsTab.allCases),
            selection: $uiState.selectedTab,
            accentColor: module.accentColor,
            isFullWidth: true,
            label: { style == .iconOnly ? "" : $0.label },
            symbol: symbolProvider,
            helpText: { $0.label }
        )
    }

    func applyPendingFocus(_ pending: PendingModuleFocus?) {
        guard let pending,
              pending.moduleID == module.id,
              let tab = WindowSnapperSettingsTab.tab(focusing: pending.anchor) else {
            return
        }
        uiState.selectedTab = tab
    }

    func openTab(_ tab: WindowSnapperSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    // MARK: - General

    static let fineTuningAnchorID = "windowSnapper.general.fineTuning"

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.windowSnapper

        VStack(alignment: .leading, spacing: 18) {
            FeatureCardGridSection("Ways to Snap") {
                ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 560, spacing: 12) {
                    screenEdgesCard(cfg: cfg) {
                        revealFineTuning()
                    }
                    topEdgePanelCard(cfg: cfg)
                    zoneGridCard(cfg: cfg)
                    keyboardCard(cfg: cfg)
                }
            }

            FeatureCardGridSection("Workspaces") {
                profilesOverviewCard(cfg: cfg)
            }

            FeatureSection("Windows") {
                SettingRow("Space between windows", subtitle: "Margin and gap around snapped windows.") {
                    spacingChips(cfg: cfg)
                }

                Divider()

                SettingRow("Snap notices", subtitle: "Show a short label after each snap.") {
                    settingsSwitch($configManager.config.windowSnapper.showSnapHUDToasts)
                }

                Divider()

                animationRows(cfg: cfg)
            }

            WindowSnapperDisclosureCard(
                title: "Fine-tuning",
                summary: "Edge sensitivity and highlight style.",
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                highlightKey: Self.fineTuningAnchorID,
                isExpanded: $uiState.showFineTuning
            ) {
                fineTuningRows(cfg: cfg)
            }
            .id(Self.fineTuningAnchorID)
        }
    }

    /// Opens the Fine-tuning card and scrolls the outer settings ScrollView to it.
    func revealFineTuning() {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.showFineTuning = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            MainActor.assumeIsolated {
                scrollToAnchor(Self.fineTuningAnchorID, anchor: .top)
                AnchorHighlightState.shared.flash(key: Self.fineTuningAnchorID)
            }
        }
    }

    func screenEdgesCard(cfg: WindowSnapperConfig, onOpen: @escaping () -> Void) -> some View {
        let isOn = cfg.drag.enabled
        let edge = DragSnapConfig.edgeProximityLabel(for: cfg.drag.edgeProximityPoints)
        let corner = DragSnapConfig.cornerBandLabel(for: cfg.drag.cornerBandPoints)

        return WindowSnapperFeatureCard(
            title: "Screen Edges",
            detail: "Drag to a side, a corner, or the top of the screen.",
            symbol: "rectangle.lefthalf.inset.filled",
            accentColor: module.accentColor,
            isOn: isOn,
            onOpen: onOpen
        ) {
            settingsSwitch($configManager.config.windowSnapper.drag.enabled)
        } status: {
            Text(isOn ? "Edges: \(edge) · Corners: \(corner)" : "Off")
        }
    }

    func topEdgePanelCard(cfg: WindowSnapperConfig) -> some View {
        let panel = cfg.topEdgePanel
        let layoutCount = TopEdgePanelConfig.normalizedSlots(panel.slots).compactMap { $0 }.count

        return WindowSnapperFeatureCard(
            title: "Top Edge Panel",
            detail: "Drag to the top center, then drop onto a layout.",
            symbol: "dock.arrow.down.rectangle",
            accentColor: module.accentColor,
            isOn: panel.enabled,
            onOpen: { openTab(.topEdgePanel) }
        ) {
            settingsSwitch($configManager.config.windowSnapper.topEdgePanel.enabled)
        } status: {
            Text(
                panel.enabled
                    ? "\(layoutCount) layout\(layoutCount == 1 ? "" : "s") · App cards \(panel.showAppCards ? "on" : "off")"
                    : "Off"
            )
        }
    }

    func zoneGridCard(cfg: WindowSnapperConfig) -> some View {
        let modifier = cfg.drag.gridModifier
        let isOn = modifier != .none

        return WindowSnapperFeatureCard(
            title: "Zone Grid",
            detail: "Hold a key while dragging to drop into your own zones.",
            symbol: "rectangle.3.group",
            accentColor: module.accentColor,
            isOn: isOn,
            onOpen: { openTab(.zones) }
        ) {
            settingsSwitch(zoneGridEnabledBinding)
        } status: {
            Text(isOn ? "Hold \(modifier.label) · \(zoneLayoutSummary(cfg: cfg))" : "Off")
        }
    }

    func keyboardCard(cfg: WindowSnapperConfig) -> some View {
        let isOn = cfg.keyboardSnappingEnabled

        return WindowSnapperFeatureCard(
            title: "Keyboard Shortcuts",
            detail: "Move the front window without touching the mouse.",
            symbol: "keyboard",
            accentColor: module.accentColor,
            isOn: isOn,
            onOpen: { openTab(.keyboard) }
        ) {
            settingsSwitch($configManager.config.windowSnapper.keyboardSnappingEnabled)
        } status: {
            Text(isOn ? WindowSnapperShortcutPreset.statusSummary(for: cfg.hotKeys) : "Off")
        }
    }

    func profilesOverviewCard(cfg: WindowSnapperConfig) -> some View {
        let profiles = cfg.profiles
        let active = cfg.activeProfileID.flatMap { id in profiles.first { $0.id == id } }
        let statusText: String
        if profiles.isEmpty {
            statusText = "No profiles yet"
        } else if let active {
            statusText = "\(profiles.count) saved · \(active.name) is active"
        } else {
            statusText = "\(profiles.count) saved"
        }

        return WindowSnapperFeatureCard(
            title: "Profiles",
            detail: "Open and arrange a set of apps in one click, with a shortcut, or when a display connects.",
            symbol: "sparkles.rectangle.stack",
            accentColor: module.accentColor,
            isOn: !profiles.isEmpty,
            linkTitle: profiles.isEmpty ? "Create a Profile" : "Manage Profiles",
            onOpen: { openTab(.profiles) }
        ) {
            EmptyView()
        } extra: {
            displayConnectQuickRow(profiles: profiles)
        } status: {
            Text(statusText)
        }
    }

    /// Higher-level "Apply when a display connects" toggle inside the General tab's Profiles card.
    /// Turning it on reveals the profile dropdown so the user chooses which profile to apply.
    func displayConnectQuickRow(profiles: [WorkspaceProfile]) -> some View {
        let state = autoApplyState(in: profiles)
        let iconTint: Color = {
            switch state {
            case .active: return .teal
            case .awaitingProfilePick: return readableAccent
            case .off, .unavailable: return .secondary
            }
        }()
        let iconBackground: Color = {
            switch state {
            case .active: return Color.teal.opacity(0.16)
            case .awaitingProfilePick: return module.accentColor.opacity(0.18)
            case .off, .unavailable: return Color.primary.opacity(0.07)
            }
        }()
        let borderTint: Color = {
            switch state {
            case .active: return Color.teal.opacity(0.36)
            case .awaitingProfilePick: return readableAccent.opacity(0.45)
            case .off, .unavailable: return Color.primary.opacity(0.08)
            }
        }()
        let subtitle: String = {
            switch state {
            case .unavailable: return "Create a profile to apply one automatically when a display connects."
            case .off: return "Automatically open and arrange a chosen profile when a display connects."
            case .awaitingProfilePick: return "Pick a profile below to run automatically when a display connects."
            case .active(let profile): return "Automatically opens and arranges \(profile.name) when a display connects."
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.fill")
                    .toolboxFont(.system(size: 11, weight: .bold))
                    .foregroundStyle(iconTint)
                    .frame(width: 26, height: 26)
                    .background(iconBackground, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Apply a profile when a display connects")
                        .toolboxFont(.callout.weight(.medium))
                    Text(subtitle)
                        .toolboxFont(.caption)
                        .foregroundStyle(state.needsProfilePick ? readableAccent : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                autoApplyToggle(profiles: profiles)
            }

            if state.isToggleOn {
                Divider()
                    .opacity(0.55)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text("Profile to apply")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        autoApplyProfilePicker(profiles: profiles, state: state, width: 215)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Profile to apply")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        autoApplyProfilePicker(profiles: profiles, state: state, width: 215)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(borderTint, lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.16), value: state.isToggleOn)
    }

    func zoneLayoutSummary(cfg: WindowSnapperConfig) -> String {
        let displays = displayRegistry.connectedDisplays
        if displays.count > 1 {
            return "\(displays.count) displays"
        }
        guard let display = displays.first else {
            return "Your zones"
        }
        let layout = DisplayRegistry.layout(for: display.signature, in: cfg.displayLayouts)
            ?? DisplayLayoutConfig(display: display.signature)
        return layout.presetKind.label
    }

    @ViewBuilder
    func animationRows(cfg: WindowSnapperConfig) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow("Animation", subtitle: "How windows glide into place.") {
                HStack(spacing: 6) {
                    ForEach(WindowAnimationSpeed.allCases) { speed in
                        ToolboxPresetChip(
                            label: speed.label,
                            isSelected: cfg.windowAnimationSpeed == speed,
                            accentColor: module.accentColor
                        ) {
                            configManager.config.windowSnapper.windowAnimationSpeed = speed
                            uiState.animationPreview.play(speed: speed)
                        }
                        .help(speed.isAnimated ? String(format: "%.2f s glide", speed.snapDuration) : "Snap instantly")
                    }
                }
            }

            WindowAnimationPreviewStrip(
                speed: cfg.windowAnimationSpeed,
                tintColor: cfg.overlayStyle.tintColor,
                accentColor: module.accentColor,
                previewState: uiState.animationPreview
            ) {
                uiState.animationPreview.play(speed: cfg.windowAnimationSpeed)
            }
        }
    }

    @ViewBuilder
    func fineTuningRows(cfg: WindowSnapperConfig) -> some View {
        SettingRow("Edge distance", subtitle: "How close to an edge before a snap shows.") {
            HStack(spacing: 6) {
                ForEach([0, 8, 12, 20], id: \.self) { pts in
                    ToolboxPresetChip(
                        label: DragSnapConfig.edgeProximityLabel(for: Double(pts)),
                        isSelected: Int(round(cfg.drag.edgeProximityPoints)) == pts,
                        accentColor: module.accentColor
                    ) {
                        configManager.config.windowSnapper.drag.edgeProximityPoints = Double(pts)
                        module.flashEdgePullTriggerZone(distancePoints: Double(pts))
                    }
                    .help(pts == 0 ? "Pointer must touch the edge" : "\(pts) pt from the edge")
                }
            }
        }

        Divider()

        SettingRow("Corner size", subtitle: "Target area for corner quarters.") {
            HStack(spacing: 6) {
                ForEach([32, 48, 64, 80], id: \.self) { pts in
                    ToolboxPresetChip(
                        label: DragSnapConfig.cornerBandLabel(for: Double(pts)),
                        isSelected: Int(round(cfg.drag.cornerBandPoints)) == pts,
                        accentColor: module.accentColor
                    ) {
                        configManager.config.windowSnapper.drag.cornerBandPoints = Double(pts)
                        module.flashCornerBandTriggerZone(bandPoints: Double(pts))
                    }
                    .help("\(pts) × \(pts) pt corner area")
                }
            }
        }

        Divider()

        SettingRow("Highlight color", subtitle: "Color of zone previews.") {
            highlightSwatches(cfg: cfg)
        }

        Divider()

        SettingRow("Highlight fill", subtitle: "How solid zone previews look.") {
            HStack(spacing: 5) {
                ForEach([0.0, 0.10, 0.16, 0.24, 0.32], id: \.self) { val in
                    ToolboxPresetChip(
                        label: "\(Int(round(val * 100)))%",
                        isSelected: abs(cfg.overlayStyle.fillOpacity - val) < 0.02,
                        accentColor: module.accentColor
                    ) {
                        configManager.config.windowSnapper.overlayStyle.fillOpacity = val
                        module.flashOutlineStylePreview(fillOpacity: val)
                    }
                }
            }
        }

        Divider()

        SettingRow("Outline", subtitle: "Border thickness of zone previews.") {
            HStack(spacing: 6) {
                ForEach([1.0, 2.0, 4.0, 7.0], id: \.self) { pts in
                    ToolboxPresetChip(
                        label: OverlayStyleConfig.borderThicknessLabel(for: pts),
                        isSelected: abs(cfg.overlayStyle.borderWidthPoints - pts) < 0.45,
                        accentColor: module.accentColor
                    ) {
                        configManager.config.windowSnapper.overlayStyle.borderWidthPoints = pts
                        module.flashOutlineThicknessPreview(borderWidthPoints: pts)
                    }
                    .help("\(Int(round(pts))) pt border")
                }
            }
        }

        Divider()

        SettingRow("Zone sizes", subtitle: "Show each zone's size in previews.") {
            Toggle("", isOn: Binding(
                get: { configManager.config.windowSnapper.overlayStyle.showZoneLabelsAndDimensions },
                set: { next in
                    configManager.config.windowSnapper.overlayStyle.showZoneLabelsAndDimensions = next
                    module.flashZoneLabelsPreview(showLabels: next)
                }
            ))
            .labelsHidden()
            .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
            .pointerCursor()
        }
    }

    func highlightSwatches(cfg: WindowSnapperConfig) -> some View {
        HStack(spacing: 7) {
            ForEach(OverlayTintColor.allCases) { tint in
                let isSelected = cfg.overlayStyle.tintColor == tint
                Button {
                    configManager.config.windowSnapper.overlayStyle.tintColor = tint
                    module.flashOutlineStylePreview(tintColor: tint)
                } label: {
                    ZStack {
                        Circle()
                            .fill(tint.swatchColor.gradient)
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        Color.white.opacity(tint == .neutral ? 0.55 : 0.25),
                                        lineWidth: 1
                                    )
                            )
                        if isSelected {
                            Image(systemName: "checkmark")
                                .toolboxFont(.system(size: 10, weight: .bold))
                                .foregroundStyle(tint == .neutral ? .black : .white)
                        }
                    }
                    .padding(2)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isSelected ? Color.white.opacity(0.9) : Color.clear,
                                lineWidth: 1.5
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tint.label)
                .help(tint.label)
                .pointerCursor()
            }
        }
    }

    func spacingChips(cfg: WindowSnapperConfig) -> some View {
        HStack(spacing: 6) {
            ForEach([0, 4, 8, 12, 16], id: \.self) { pts in
                let matches = Int(round(cfg.gaps.outerMarginPoints)) == pts
                    && Int(round(cfg.gaps.innerGapPoints)) == pts
                ToolboxPresetChip(
                    label: GapConfig.spacingPresetLabel(for: Double(pts)),
                    isSelected: matches,
                    accentColor: module.accentColor
                ) {
                    var nextGaps = configManager.config.windowSnapper.gaps
                    nextGaps.outerMarginPoints = Double(pts)
                    nextGaps.innerGapPoints = Double(pts)
                    configManager.config.windowSnapper.gaps = nextGaps
                    module.flashTileSpacingPreview(spacingPoints: Double(pts))
                }
                .help(pts == 0 ? "No gaps (Maximize always fills the screen)" : "\(pts) pt margin and gap")
            }
        }
    }

    // MARK: - Shared row helpers

    func settingsSwitch(_ isOn: Binding<Bool>) -> some View {
        Toggle("", isOn: isOn)
            .labelsHidden()
            .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
            .pointerCursor()
    }

    /// The General tab's Zone Grid switch. Off clears the drag key; on brings back the last key used.
    var zoneGridEnabledBinding: Binding<Bool> {
        Binding(
            get: { configManager.config.windowSnapper.drag.gridModifier != .none },
            set: { isOn in
                let current = configManager.config.windowSnapper.drag.gridModifier
                if isOn {
                    if current == .none {
                        configManager.config.windowSnapper.drag.gridModifier = uiState.lastGridModifier
                    }
                } else {
                    if current != .none {
                        uiState.lastGridModifier = current
                    }
                    configManager.config.windowSnapper.drag.gridModifier = .none
                }
            }
        )
    }

    /// Key to hold while dragging, on the Zones tab. Turning the grid off is the General
    /// tab's switch, so "Off" is not listed; the chips stay visible but disabled while off.
    var gridModifierPicker: some View {
        let current = configManager.config.windowSnapper.drag.gridModifier
        let isOff = current == .none
        let activeChoice = isOff ? uiState.lastGridModifier : current

        return HStack(spacing: 6) {
            ForEach(DragModifierChoice.allCases.filter { $0 != .none }) { choice in
                ToolboxPresetChip(
                    label: gridModifierChipLabel(for: choice),
                    isSelected: activeChoice == choice,
                    accentColor: module.accentColor
                ) {
                    uiState.lastGridModifier = choice
                    configManager.config.windowSnapper.drag.gridModifier = choice
                }
                .disabled(isOff)
                .help(isOff ? "Turn on the zone grid to choose a key" : "Hold \(choice.label) while dragging to show the zone grid")
            }
        }
    }

    func gridModifierChipLabel(for choice: DragModifierChoice) -> String {
        switch choice {
        case .none: return "Off"
        case .shift: return "⇧ Shift"
        case .option: return "⌥ Option"
        case .controlOption: return "⌃⌥"
        case .optionCommand: return "⌥⌘"
        }
    }
}
