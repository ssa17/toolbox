import AppKit
import SwiftUI

@MainActor
final class CallControlsSettingsUIState: ObservableObject {
    @Published var selectedTab: CallControlsSettingsTab
    @Published var showFineTuning: Bool
    @Published var showWhy = false
    /// Call app rows whose extra fields (window title, focus switch, remove) are open.
    @Published var expandedAppIDs: Set<String> = []

    // Add a call app (the builder on the Call Apps tab).
    @Published var isAddingCustomApp = false
    @Published var selectedAppName = ""
    @Published var selectedBundleID = ""
    @Published var selectedAppURL: URL?
    @Published var customMicShortcut: ShortcutSpec = .none
    @Published var customVideoShortcut: ShortcutSpec = .none
    @Published var customAllowFocusRestore = true
    @Published var inspectedControls: CallShortcutRemapper.InspectedAppControls?
    @Published var isLaunchingAndScanning = false
    @Published var addAppError: String?

    init(
        selectedTab: CallControlsSettingsTab = .general,
        showFineTuning: Bool = false,
        expandedAppIDs: Set<String> = []
    ) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
        self.expandedAppIDs = expandedAppIDs
    }
}

/// Call Controls settings: General (live status, feature cards and Fine-tuning), Shortcuts
/// (the four shortcuts and where they work), Call Apps (per-app keys and adding apps), and
/// Audio (headphones in stereo and the device lists). The container shows the header,
/// paused notice and the optional Accessibility line.
struct CallControlsSettingsView: View {
    @ObservedObject var module: CallControlsModule
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var installedApps = ToolboxInstalledApps.shared
    @StateObject var uiState: CallControlsSettingsUIState
    @StateObject var addAppAnchor = ToolboxAppPickerAnchor()

    init(
        module: CallControlsModule,
        initialTab: CallControlsSettingsTab = .general,
        showFineTuning: Bool = false
    ) {
        self.init(
            module: module,
            uiState: CallControlsSettingsUIState(selectedTab: initialTab, showFineTuning: showFineTuning)
        )
    }

    /// Opens the page with prepared UI state (snapshots: an open app row, the add builder).
    init(module: CallControlsModule, uiState: CallControlsSettingsUIState) {
        self.module = module
        _uiState = StateObject(wrappedValue: uiState)
    }

    var body: some View {
        ToolboxTabbedSettingsPage(
            moduleID: module.id,
            accentColor: module.accentColor,
            selection: $uiState.selectedTab
        ) { tab in
            switch tab {
            case .general:
                generalTab
            case .shortcuts:
                shortcutsTab
            case .callApps:
                callAppsTab
            case .audio:
                audioTab
            }
        }
        .onAppear {
            permissions.refresh()
            module.refreshAudioDevices()
            module.refreshMicStreamActivity()
            module.refreshCameraStatus()
        }
    }

    var cfg: CallControlsConfig {
        configManager.config.callControls
    }

    func openTab(_ tab: CallControlsSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    /// Asks for Accessibility when a shortcut or mute while typing needs it and it's missing.
    func promptAccessibilityIfNeeded() {
        if module.needsAccessibilityForConfiguredFeatures(cfg) && !permissions.isAccessibilityGranted {
            permissions.promptAndOpenSettings()
        }
    }

    func switchRow(_ title: String, subtitle: String?, isOn: Binding<Bool>) -> some View {
        SettingRow(title, subtitle: subtitle) {
            ToolboxSwitch(title, isOn: isOn, accentColor: module.accentColor)
        }
    }

    /// Like `FeatureSection`, with buttons at the header's trailing edge (page-local: the
    /// shared `FeatureSection` has no header accessory slot).
    func sectionWithAccessory<Accessory: View, Content: View>(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 12) {
                    FeatureSectionHeader(title: title, subtitle: subtitle)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) { accessory() }
                }
                VStack(alignment: .leading, spacing: 8) {
                    FeatureSectionHeader(title: title, subtitle: subtitle)
                    HStack(spacing: 8) { accessory() }
                        .padding(.horizontal, 4)
                }
            }
            SectionCard {
                content()
            }
        }
    }

    /// One-line warning with a red icon (not orange: orange is only for permissions).
    func warningLine(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .toolboxFont(.caption)
            .foregroundStyle(ToolboxTheme.readableAccentText(for: .red))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A `ToolboxFeatureCard` without the footer link, for features whose settings all fit in
/// the card (page-local: the shared card always has a footer).
struct CallControlsQuietCard<Control: View, Extra: View>: View {
    let title: String
    let detail: String
    let symbol: String
    let accentColor: Color
    let isOn: Bool
    let control: Control
    let extra: Extra

    init(
        title: String,
        detail: String,
        symbol: String,
        accentColor: Color,
        isOn: Bool,
        @ViewBuilder control: () -> Control,
        @ViewBuilder extra: () -> Extra
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.accentColor = accentColor
        self.isOn = isOn
        self.control = control()
        self.extra = extra()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .toolboxFont(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? ToolboxTheme.readableAccentText(for: accentColor) : Color.secondary)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isOn ? accentColor.opacity(0.17) : Color.primary.opacity(0.065))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isOn ? accentColor.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .toolboxFont(.callout.weight(.semibold))
                        .foregroundStyle(isOn ? Color.primary : Color.primary.opacity(0.76))
                    Text(detail)
                        .toolboxFont(.system(size: 12))
                        .foregroundStyle(Color.primary.opacity(isOn ? 0.66 : 0.54))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                control
            }

            extra
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            shape
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                .overlay(shape.fill(Color.primary.opacity(0.03)))
                .overlay {
                    if isOn {
                        shape.fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.045), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(isOn ? accentColor.opacity(0.18) : Color.primary.opacity(0.10), lineWidth: 1))
        .animation(.easeOut(duration: 0.14), value: isOn)
    }
}
