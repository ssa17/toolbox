import SwiftUI

/// Developer › Interface › Toasts: override the Settings style and placement for every
/// toast, see where it lands, and compare all styles side by side.
struct DeveloperToastLabView: View {
    @ObservedObject private var lab = HUDToastLab.shared
    @ObservedObject private var configManager = ConfigManager.shared

    private var style: HUDToastStyle { lab.styleOverride ?? lab.settingsStyle }
    private var placement: HUDToastPlacement { lab.placementOverride ?? lab.settingsPlacement }

    private var styleBinding: Binding<HUDToastStyle> {
        Binding(get: { style }, set: { lab.styleOverride = $0 == lab.settingsStyle ? nil : $0 })
    }

    private var placementBinding: Binding<HUDToastPlacement> {
        Binding(get: { placement }, set: { lab.placementOverride = $0 == lab.settingsPlacement ? nil : $0 })
    }

    private var settingsLine: String {
        "Settings: \(lab.settingsStyle.title), \(lab.settingsPlacement.title.lowercased())."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            labSection
            gallerySection
        }
    }

    // MARK: Design lab

    private var labSection: some View {
        FeatureSection("Design lab", subtitle: "Overrides Settings for every toast while unlocked.") {
            SettingRow("Style", subtitle: style.summary) {
                ToolboxChipPicker(
                    "Toast style",
                    selection: styleBinding,
                    options: HUDToastStyle.allCases.map { ToolboxChipOption($0.title, value: $0, help: $0.summary) },
                    accentColor: .toolboxDeveloper
                )
            }

            Divider()

            SettingRow("Placement", subtitle: style.ignoresPlacement ? "Island ignores this; it sits at the notch." : placement.summary) {
                ToolboxChipPicker(
                    "Toast placement",
                    selection: placementBinding,
                    options: HUDToastPlacement.allCases.map { ToolboxChipOption($0.title, value: $0, help: $0.summary) },
                    accentColor: .toolboxDeveloper
                )
            }

            Divider()

            SettingRow(
                "Pretend there's no notch",
                subtitle: "Try the island's no-notch looks on this Mac. "
                    + "Settings: \(configManager.config.general.toastIslandWithoutNotch.title)."
            ) {
                Toggle("", isOn: $lab.pretendNoNotchRequested)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(.toolboxDeveloper)
                    .help("Treat every screen as having no notch until you turn this off")
                    .pointerCursor()
            }

            Divider()

            HStack(alignment: .center, spacing: 18) {
                ToastPlacementDiagram(placement: placement, style: style)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Try the combination")
                        .toolboxFont(.callout.weight(.semibold))
                    Text(lab.isCustomized ? "Overriding. \(settingsLine)" : "Following Settings. \(settingsLine)")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Try it") { tryCombination() }
                            .buttonStyle(.toolboxProminent(.purple))
                            .help("Show sample toasts with this style and placement")
                            .pointerCursor()
                        Button("Follow settings") { lab.reset() }
                            .buttonStyle(.toolboxSecondary)
                            .disabled(!lab.isCustomized)
                            .help(lab.isCustomized ? "Drop the overrides and use Settings" : "Already following Settings")
                            .pointerCursor()
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func tryCombination() {
        HUDToast.shared.show(title: "Snapped left", symbol: "rectangle.lefthalf.filled", tone: .accent(.indigo), duration: 1.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            HUDToast.shared.show(
                title: "Copied",
                subtitle: "Auto-paste needs Accessibility.",
                symbol: "doc.on.clipboard",
                tone: .permission,
                action: HUDToastAction(title: "Turn on") {
                    HUDToast.shared.show(title: "Button pressed", tone: .success)
                }
            )
        }
    }

    // MARK: Gallery

    private var gallerySection: some View {
        FeatureSection("Style gallery", subtitle: "Each style with a few tones and a card.") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(HUDToastStyle.allCases.enumerated()), id: \.element) { index, style in
                    if index > 0 { Divider() }
                    galleryRow(style)
                }
            }
        }
    }

    private func galleryRow(_ style: HUDToastStyle) -> some View {
        let inUse = self.style == style
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(style.title)
                    .toolboxFont(.callout.weight(.semibold))
                if inUse {
                    StatusBadge(text: "In use", color: .toolboxDeveloper)
                }
                if style.isOfferedInSettings {
                    StatusBadge(text: "In Settings", color: .toolboxInfo)
                }
                Text(style.summary)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button(inUse ? "In use" : "Use") { styleBinding.wrappedValue = style }
                    .buttonStyle(.toolboxSecondary(tint: .purple))
                    .controlSize(.small)
                    .disabled(inUse)
                    .help(inUse ? "Toasts already use \(style.title)" : "Use \(style.title) for every toast")
                    .pointerCursor()
            }

            samples(style)
        }
        .padding(.vertical, 12)
    }
}

extension DeveloperToastLabView {
    @ViewBuilder
    fileprivate func samples(_ style: HUDToastStyle) -> some View {
        if style == .island {
            // Islands hang from the top of the screen, so each gets its own strip.
            VStack(alignment: .leading, spacing: 10) {
                islandStrip(HUDToast.content(title: "Snapped left", symbol: "rectangle.lefthalf.filled", tone: .accent(.indigo), style: .island), height: 60)
                islandStrip(HUDToast.content(title: "Shortcut in use", tone: .warning, style: .island), height: 60)
                islandStrip(HUDToast.content(
                    title: "Copied",
                    subtitle: "Auto-paste needs Accessibility.",
                    symbol: "doc.on.clipboard",
                    tone: .permission,
                    action: HUDToastAction(title: "Turn on") {},
                    style: .island
                ), height: 60)
                islandStrip(HUDToast.content(
                    title: "Copied",
                    subtitle: "Auto-paste needs Accessibility.",
                    symbol: "doc.on.clipboard",
                    tone: .permission,
                    action: HUDToastAction(title: "Turn on") {},
                    style: .island
                ), height: 170, expanded: true)
                Text("Without a notch: top of screen, then floating")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                islandStrip(HUDToast.content(title: "Copied", symbol: "doc.on.clipboard", tone: .success, style: .island), height: 60, metrics: .noNotch)
                islandStrip(HUDToast.content(title: "Copied", symbol: "doc.on.clipboard", tone: .success, style: .island), height: 70, metrics: .floatingPill)
                islandStrip(HUDToast.content(
                    title: "Copied",
                    subtitle: "Auto-paste needs Accessibility.",
                    symbol: "doc.on.clipboard",
                    tone: .permission,
                    action: HUDToastAction(title: "Turn on") {},
                    style: .island
                ), height: 170, metrics: .floatingPill, expanded: true)
            }
            .allowsHitTesting(false)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    HUDToast.makeToastView(title: "Snapped left", symbol: "rectangle.lefthalf.filled", tone: .accent(.indigo), style: style)
                    HUDToast.makeToastView(title: "Shortcut in use", tone: .warning, style: style)
                    HUDToast.makeToastView(title: "Could not compress", tone: .error, style: style)
                }
                HUDToast.makeToastView(
                    title: "Copied",
                    subtitle: "Auto-paste needs Accessibility.",
                    symbol: "doc.on.clipboard",
                    tone: .permission,
                    action: HUDToastAction(title: "Turn on") {},
                    style: style
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ToastBackdrop() }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .allowsHitTesting(false)
        }
    }

    /// The top of a screen: a menu bar strip with the island hanging from it.
    private func islandStrip(
        _ content: HUDToastContent,
        height: CGFloat,
        metrics: HUDToastIslandMetrics = .sampleNotch,
        expanded: Bool = false
    ) -> some View {
        ZStack(alignment: .top) {
            ToastBackdrop()
            VStack(spacing: 0) {
                Rectangle().fill(Color.black.opacity(0.4)).frame(height: metrics.hasNotch ? metrics.bandHeight : 24)
                Spacer(minLength: 0)
            }
            HUDToastIslandPreview(content: content, metrics: metrics, expanded: expanded)
                .padding(.top, metrics.floating ? 24 + HUDToastIslandAnchor.floatingGap : 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
