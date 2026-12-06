import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WindowSnapperSettingsTab: String, CaseIterable, Identifiable {
    case general = "general"
    case topEdgePanel = "top_edge_panel"
    case zonesAndDisplays = "zones_displays"
    case profiles = "profiles"
    case shortcutsAndHistory = "shortcuts_history"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .general: return "General"
        case .topEdgePanel: return "Top Edge Panel"
        case .zonesAndDisplays: return "Display Zones"
        case .profiles: return "Profiles"
        case .shortcutsAndHistory: return "Shortcuts"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .topEdgePanel: return "dock.arrow.down.rectangle"
        case .zonesAndDisplays: return "rectangle.3.group"
        case .profiles: return "sparkles.rectangle.stack"
        case .shortcutsAndHistory: return "keyboard"
        }
    }
}

enum WindowSnapperShortcutCategory: String, CaseIterable, Identifiable {
    case halvesAndCore = "halves_core"
    case quarters = "quarters"
    case multiDisplay = "multi_display"
    case all = "all"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .halvesAndCore: return "Halves & Core"
        case .quarters: return "Quarters"
        case .multiDisplay: return "Multi-Display"
        case .all: return "All (13)"
        }
    }

    var actions: [WindowSnapperHotKeyAction] {
        switch self {
        case .halvesAndCore:
            return [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .maximize, .center, .restorePreSnap]
        case .quarters:
            return [.topLeft, .topRight, .bottomLeft, .bottomRight]
        case .multiDisplay:
            return [.previousDisplay, .nextDisplay]
        case .all:
            return Array(WindowSnapperHotKeyAction.allCases)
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
        case .all: return "All Templates"
        case .one: return "1 App"
        case .two: return "2 Apps"
        case .three: return "3 Apps"
        case .fourOrSix: return "4 & 6 Apps"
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

@MainActor
final class WindowSnapperSettingsUIState: ObservableObject {
    @Published var selectedTab: WindowSnapperSettingsTab
    @Published var selectedDisplayID: CGDirectDisplayID? = nil
    @Published var editingProfileDraft: WorkspaceProfile? = nil
    @Published var isCreatingNewProfile: Bool = false
    @Published var profileBuilderDisplayID: CGDirectDisplayID? = nil
    @Published var editingVariantDisplayCount: Int = 1
    @Published var editingDisplayRole: ProfileDisplayRole = .main
    @Published var draftAutoApplyOnConnect: Bool = false
    @Published var profileTemplateFilter: ProfileTemplateFilterCount = .all
    @Published var showProfileTemplatePicker: Bool = false
    @Published var showProfileBehaviorOptions: Bool = false
    @Published var shortcutCategory: WindowSnapperShortcutCategory = .halvesAndCore
    @Published var selectedTopEdgeSlotIndex: Int = 0
    @Published var installedApps: [InstalledAppCandidate] = []
    let animationPreview = WindowAnimationPreviewState()

    init(selectedTab: WindowSnapperSettingsTab = .general) {
        self.selectedTab = selectedTab
    }
}

struct WindowSnapperSettingsView: View {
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
        initialTab: WindowSnapperSettingsTab = .general
    ) {
        self.module = module
        _profileEngine = ObservedObject(wrappedValue: module.profileEngine)
        _uiState = StateObject(
            wrappedValue: WindowSnapperSettingsUIState(selectedTab: initialTab)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if module.sequoiaConflictStatus.hasConflictWithToolboxDrag && configManager.config.windowSnapper.drag.enabled {
                macOSTilingConflictBanner
            }

            ViewThatFits(in: .horizontal) {
                ToolboxSegmentedControl(
                    options: Array(WindowSnapperSettingsTab.allCases),
                    selection: $uiState.selectedTab,
                    accentColor: module.accentColor,
                    isFullWidth: true,
                    label: { $0.label },
                    symbol: { $0.symbolName }
                )
                .frame(minWidth: 640)

                ToolboxSegmentedControl(
                    options: Array(WindowSnapperSettingsTab.allCases),
                    selection: $uiState.selectedTab,
                    accentColor: module.accentColor,
                    isFullWidth: true,
                    label: { tab in
                        switch tab {
                        case .general: return "General"
                        case .topEdgePanel: return "Top"
                        case .zonesAndDisplays: return "Zones"
                        case .profiles: return "Profiles"
                        case .shortcutsAndHistory: return "Keys"
                        }
                    }
                )

                ToolboxSegmentedControl(
                    options: Array(WindowSnapperSettingsTab.allCases),
                    selection: $uiState.selectedTab,
                    accentColor: module.accentColor,
                    isFullWidth: true,
                    label: { tab in
                        switch tab {
                        case .general: return "Gen"
                        case .topEdgePanel: return "Top"
                        case .zonesAndDisplays: return "Zone"
                        case .profiles: return "Prof"
                        case .shortcutsAndHistory: return "Key"
                        }
                    }
                )
            }

            switch uiState.selectedTab {
            case .general:
                generalTab
            case .topEdgePanel:
                topEdgePanelTab
            case .zonesAndDisplays:
                zonesAndDisplaysTab
            case .profiles:
                profilesTab
            case .shortcutsAndHistory:
                shortcutsAndHistoryTab
            }
        }
        .onAppear {
            if let pending = navState.pendingModuleFocus,
               pending.moduleID == "window_snapper",
               pending.anchor == .shortcuts {
                uiState.selectedTab = .shortcutsAndHistory
                uiState.shortcutCategory = .all
            }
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
            if let pending,
               pending.moduleID == "window_snapper",
               pending.anchor == .shortcuts {
                uiState.selectedTab = .shortcutsAndHistory
                uiState.shortcutCategory = .all
            }
        }
    }

    var macOSTilingConflictBanner: some View {
        let activeLabels = module.sequoiaConflictStatus.activeSettingLabels
        return SectionCard(accentTint: .orange) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .toolboxFont(.title3)
                        .foregroundStyle(.orange)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("macOS Native Window Tiling Is Enabled")
                            .toolboxFont(.headline)
                        Text("Turn off macOS's built-in tiling options in System Settings > Desktop & Dock > Windows so Toolbox Window Snapper handles every drag cleanly without competing overlays.")
                            .toolboxFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !activeLabels.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Currently enabled in Desktop & Dock:")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(ToolboxTheme.readableAccentText(for: .orange))
                        ForEach(activeLabels, id: \.self) { label in
                            HStack(spacing: 6) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 5))
                                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .orange))
                                Text(label)
                                    .toolboxFont(.caption)
                                    .foregroundStyle(.primary.opacity(0.88))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Button("Re-check") {
                            module.refreshSequoiaConflictStatus()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()

                        Button("Desktop & Dock Settings…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.toolboxProminent(.orange))
                        .controlSize(.regular)
                        .pointerCursor()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Button("Desktop & Dock Settings…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.toolboxProminent(.orange))
                        .controlSize(.regular)
                        .pointerCursor()

                        Button("Re-check") {
                            module.refreshSequoiaConflictStatus()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()
                    }
                }
            }
        }
    }

    // MARK: - Tab 1: General

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.windowSnapper

        FeatureCardGridSection(
            "Drag Snapping Behaviors",
            subtitle: "Choose how dragging windows triggers snap zones. Snapped windows automatically restore their original size when dragged away."
        ) {
            ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 460, spacing: 10) {
                SelectableOptionCard(
                    title: "Edge & Corner Magnetic Snap",
                    subtitle: "Drag windows to left or right edges for halves, corners for quarters, or the top edge to maximize.",
                    symbolName: "rectangle.lefthalf.inset.filled",
                    accentColor: module.accentColor,
                    badge: cfg.drag.enabled ? "On · \(DragSnapConfig.edgeProximityLabel(for: cfg.drag.edgeProximityPoints))" : "Off",
                    isSelected: cfg.drag.enabled
                ) {
                    configManager.config.windowSnapper.drag.enabled.toggle()
                }

                SelectableOptionCard(
                    title: "Top Edge Panel",
                    subtitle: "Drag near the top center and drop straight onto any cell in a template tile, with optional glass panes for empty remaining cells.",
                    symbolName: "dock.arrow.down.rectangle",
                    accentColor: module.accentColor,
                    badge: cfg.topEdgePanel.enabled ? "On · \(TopEdgePanelConfig.triggerDistanceLabel(for: cfg.topEdgePanel.triggerDistancePoints))" : "Off",
                    isSelected: cfg.topEdgePanel.enabled
                ) {
                    configManager.config.windowSnapper.topEdgePanel.enabled.toggle()
                }
            }
        }

        FeatureSection(
            "Edge & Corner Magnetic Pull",
            subtitle: "Fine-tune how close the pointer must get to edges and corners to trigger a snap."
        ) {
            SettingRow(
                "Edge magnetic pull distance",
                subtitle: "How close the pointer must get to Left, Right, or Top edges to preview a snap (Bottom stays free for the Dock)."
            ) {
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
                        .help(pts == 0 ? "0 pt (Requires touching edge)" : "\(pts) pt from edge")
                    }
                }
            }

            Divider()

            SettingRow(
                "Corner quadrant band",
                subtitle: "Corner target size used to trigger Top-Left, Top-Right, Bottom-Left, and Bottom-Right quarters."
            ) {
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
                        .help("\(pts) × \(pts) pt corner region")
                    }
                }
            }
        }

        FeatureSection(
            "Overlay Appearance & Animation",
            subtitle: "Customize zone outline styling, labels, and window glide animation."
        ) {
            SettingRow(
                "Outline color & fill opacity",
                subtitle: "Tint color and interior translucency of highlighted zone rectangles."
            ) {
                let swatches = HStack(spacing: 7) {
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

                let opacityChips = HStack(spacing: 5) {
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

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        swatches
                        opacityChips
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        swatches
                        opacityChips
                    }
                }
            }

            Divider()

            SettingRow(
                "Outline thickness",
                subtitle: "Line weight of highlighted zone borders on screen."
            ) {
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
                        .help("\(Int(round(pts))) pt highlighted zone border")
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                SettingRow(
                    "Window animation",
                    subtitle: "Control how fast windows expand or glide when snapping into zones or pulling out of snapped positions."
                ) {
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
                            .help(speed.isAnimated ? String(format: "%.2f s snap glide", speed.snapDuration) : "Instant snap with no glide")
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

            Divider()

            SettingRow(
                "Zone labels",
                subtitle: "Show zone dimensions inside previews."
            ) {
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
    }

    func spacingAndOutlinePreviewBanner(cfg: WindowSnapperConfig) -> some View {
        let style = cfg.overlayStyle
        let previewTint: Color = style.tintColor.swatchColor
        let strokeColor: Color = style.tintColor.readableStrokeColor
        let scaledOuter = CGFloat(min(12.0, max(2.0, cfg.gaps.outerMarginPoints * 0.55)))
        let scaledInner = CGFloat(min(12.0, max(0.0, cfg.gaps.innerGapPoints * 0.55)))
        let scaledRadius = CGFloat(min(10.0, max(2.0, style.cornerRadiusPoints * 0.55)))
        let previewBorderWidth = CGFloat(min(5.0, max(0.8, style.borderWidthPoints * 0.72)))

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                spacingPreviewCanvas(
                    tint: previewTint,
                    stroke: strokeColor,
                    fillOpacity: style.fillOpacity,
                    borderWidth: previewBorderWidth,
                    outer: scaledOuter,
                    inner: scaledInner,
                    radius: scaledRadius,
                    showLabels: style.showZoneLabelsAndDimensions
                )
                spacingControlsColumn(cfg: cfg)
            }

            VStack(alignment: .leading, spacing: 12) {
                spacingPreviewCanvas(
                    tint: previewTint,
                    stroke: strokeColor,
                    fillOpacity: style.fillOpacity,
                    borderWidth: previewBorderWidth,
                    outer: scaledOuter,
                    inner: scaledInner,
                    radius: scaledRadius,
                    showLabels: style.showZoneLabelsAndDimensions
                )
                spacingControlsColumn(cfg: cfg)
            }
        }
    }

    func spacingPreviewCanvas(
        tint: Color,
        stroke: Color,
        fillOpacity: Double,
        borderWidth: CGFloat,
        outer: CGFloat,
        inner: CGFloat,
        radius: CGFloat,
        showLabels: Bool
    ) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                )

            HStack(spacing: inner) {
                ForEach(["1 · Left", "2 · Right"], id: \.self) { label in
                    ZStack {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(tint.opacity(fillOpacity))
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(stroke.opacity(0.88), lineWidth: borderWidth)
                        if showLabels {
                            Text(label)
                                .toolboxFont(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(outer)
        }
        .frame(width: 186, height: 82)
    }

    func spacingControlsColumn(cfg: WindowSnapperConfig) -> some View {
        let chipForPoints = { (pts: Int) in
            let matches = Int(round(cfg.gaps.outerMarginPoints)) == pts
                && Int(round(cfg.gaps.innerGapPoints)) == pts
            return ToolboxPresetChip(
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
            .help(pts == 0 ? "0 pt (Flush against screen edges)" : "\(pts) pt outer margin & inner gap")
        }

        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Text("Spacing presets:")
                        .toolboxFont(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    ForEach([0, 4, 8, 12, 16], id: \.self) { pts in
                        chipForPoints(pts)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Spacing presets:")
                        .toolboxFont(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach([0, 4, 8], id: \.self) { pts in
                            chipForPoints(pts)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach([12, 16], id: \.self) { pts in
                            chipForPoints(pts)
                        }
                    }
                }
            }

            Text("Sets uniform outer desktop margins and inner gaps between tiled windows. Maximize always fills edge-to-edge.")
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}
