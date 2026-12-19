import SwiftUI

@MainActor
private final class ModuleAboutState: ObservableObject {
    static let shared = ModuleAboutState()
    @Published var expandedModules: Set<String> = []

    func isExpanded(_ id: String) -> Bool {
        expandedModules.contains(id)
    }

    func toggle(_ id: String) {
        if expandedModules.contains(id) {
            expandedModules.remove(id)
        } else {
            expandedModules.insert(id)
        }
    }
}

struct ModuleDetailContainerView: View {
    let module: any ToolboxModule

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var registry = ModuleRegistry.shared
    @ObservedObject private var aboutState = ModuleAboutState.shared
    @ObservedObject private var navState = MainWindowController.shared.navState
    @StateObject private var errorState = ModuleLastErrorState()

    private var isEnabled: Bool {
        module.isEnabled(in: configManager.config)
    }

    private var isAboutExpanded: Bool {
        aboutState.isExpanded(module.id)
    }

    private var statusBadgeColor: Color {
        if !isEnabled { return .secondary }
        if module.needsAttention(in: configManager.config) { return .orange }
        if !module.supportsEnableToggle {
            if module is CleanLockModule {
                return module.isRunning ? .red : .blue
            }
            return module.isRunning ? .green : .blue
        }
        return .green
    }

    var body: some View {
        ScrollViewWithTopButton { scrollProxy in
                VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11)
                                .fill(module.accentColor.opacity(0.18))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11)
                                        .strokeBorder(module.accentColor.opacity(0.28), lineWidth: 1)
                                )
                            Image(systemName: module.symbolName)
                                .toolboxFont(.title3.weight(.semibold))
                                .foregroundStyle(module.accentColor)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    Text(module.name)
                                        .toolboxFont(.title3.bold())
                                    StatusBadge(
                                        text: module.statusText(
                                            in: configManager.config,
                                            accessibilityGranted: permissions.isAccessibilityGranted
                                        ),
                                        color: statusBadgeColor
                                    )
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(module.name)
                                        .toolboxFont(.title3.bold())
                                    StatusBadge(
                                        text: module.statusText(
                                            in: configManager.config,
                                            accessibilityGranted: permissions.isAccessibilityGranted
                                        ),
                                        color: statusBadgeColor
                                    )
                                }
                            }
                            Text(module.tagline)
                                .toolboxFont(.callout)
                                .foregroundStyle(Color.primary.opacity(0.74))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .textSelection(.enabled)

                        Spacer()

                        if module.supportsEnableToggle {
                            Toggle("", isOn: Binding(
                                get: { module.isEnabled(in: configManager.config) },
                                set: { newVal in
                                    module.setEnabled(newVal, in: &configManager.config)
                                    if newVal && needsRequiredAccessibilityPrompt {
                                        module.requestPermission(.accessibility)
                                    }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(StatusBarSwitchToggleStyle(onColor: .green))
                            .accessibilityLabel(Text("\(module.name) on or off"))
                            .pointerCursor()
                        }
                    }
                    .padding(16)

                    Divider()
                        .opacity(0.55)

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            aboutState.toggle(module.id)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                                .toolboxFont(.subheadline.weight(.semibold))
                                .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                            Text("About This Feature")
                                .toolboxFont(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(isAboutExpanded ? "Hide" : "Show details")
                                .toolboxFont(.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .toolboxFont(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(isAboutExpanded ? 90 : 0))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 0, fillOpacity: 0.065, borderOpacity: 0)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .pointerCursor()

                    if isAboutExpanded {
                        VStack(alignment: .leading, spacing: 10) {
                            Divider()
                                .opacity(0.55)

                            Text(module.aboutSummary)
                                .toolboxFont(.callout)
                                .foregroundStyle(Color.primary.opacity(0.76))

                            if !module.featureTips.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(module.featureTips, id: \.self) { tip in
                                        HStack(alignment: .top, spacing: 7) {
                                            Circle()
                                                .fill(module.accentColor)
                                                .frame(width: 5, height: 5)
                                                .padding(.top, 5)
                                            Text(tip)
                                                .toolboxFont(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                        .overlay(
                            RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                                .fill(Color.primary.opacity(0.03))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                                .fill(
                                    LinearGradient(
                                        colors: [module.accentColor.opacity(0.06), .clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        )
                )
                .clipShape(RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                        .strokeBorder(
                            isEnabled ? module.accentColor.opacity(0.22) : Color.primary.opacity(0.11),
                            lineWidth: 1
                        )
                )

                if !configManager.config.general.appEnabled && isEnabled {
                    ToolboxOffNotice(
                        title: "Toolbox is paused",
                        detail: "Features won't run until you resume.",
                        accentColor: module.accentColor,
                        symbol: "pause.fill",
                        buttonTitle: "Resume"
                    ) {
                        configManager.config.general.appEnabled = true
                    }
                }

                if ModulePermissionBanner.isVisible(for: module, in: configManager.config) {
                    ModulePermissionBanner(module: module)
                }

                if let errorMessage = errorState.message,
                   errorState.boundModuleID == module.id,
                   !module.isMissingRequiredPermission(in: configManager.config) {
                    ModuleErrorNotice(message: errorMessage)
                }

                module.makeSettingsView()
            }
            .padding(22)
            .onAppear {
                errorState.bind(to: module)
                handlePendingFocusIfNeeded(scrollProxy: scrollProxy)
            }
            .onChange(of: navState.pendingModuleFocus) { _, _ in
                handlePendingFocusIfNeeded(scrollProxy: scrollProxy)
            }
        }
        .id(module.id)
    }

    /// Turning the feature on while a required Accessibility grant is missing asks for it.
    private var needsRequiredAccessibilityPrompt: Bool {
        module.missingPermissionNeeds(in: configManager.config)
            .contains { $0.kind == .accessibility && $0.importance == .required }
    }

    private func handlePendingFocusIfNeeded(scrollProxy: ScrollViewProxy) {
        guard let pending = navState.pendingModuleFocus,
              pending.moduleID == module.id else {
            return
        }
        let targetID = pending.anchor.rawValue
        let requestID = pending.id
        let highlightKey = AnchorHighlightState.moduleKey(moduleID: module.id, anchor: pending.anchor)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            MainActor.assumeIsolated {
                withAnimation(.easeInOut(duration: 0.24)) {
                    scrollProxy.scrollTo(targetID, anchor: .top)
                }
                AnchorHighlightState.shared.flash(key: highlightKey)
                if navState.pendingModuleFocus?.id == requestID {
                    navState.pendingModuleFocus = nil
                }
            }
        }
    }
}

/// Prominent, separated first item for feature pages whose global hotkey
/// enables or disables the feature. Sits above every other setting so the
/// enable/disable binding is the first thing on the page.
struct FeatureToggleShortcutCard<Content: View>: View {
    let accentColor: Color
    let title: String
    let subtitle: String
    var highlightKey: String? = nil
    var showHyperKeyHint: Bool = true
    let content: () -> Content

    @ObservedObject private var configManager = ConfigManager.shared

    var body: some View {
        let card = SectionCard(accentTint: accentColor) {
            SettingRowLayout(spacing: 14, verticalSpacing: 12, minLabelWidth: 180) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(accentColor.opacity(0.18))
                            .frame(width: 36, height: 36)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(accentColor.opacity(0.28), lineWidth: 1)
                            )
                        Image(systemName: "power")
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(ToolboxTheme.readableAccentText(for: accentColor))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .toolboxFont(.headline)
                            .textSelection(.enabled)
                        Text(subtitle)
                            .toolboxFont(.callout)
                            .foregroundStyle(Color.primary.opacity(0.72))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                content()
            }

            if showHyperKeyHint && HyperKeyHintStrip.isVisible(in: configManager.config) {
                HyperKeyHintStrip()
            }
        }
        .id(ModuleFocusAnchor.shortcuts.rawValue)

        if let highlightKey {
            card.toolboxSectionAnchorHighlight(key: highlightKey, color: accentColor)
        } else {
            card
        }
    }
}
