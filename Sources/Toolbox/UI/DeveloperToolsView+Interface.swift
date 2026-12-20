import AppKit
import SwiftUI

extension DeveloperToolsView {
    var floatingSurfacesSection: some View {
        let appEnabled = configManager.config.general.appEnabled

        return FeatureSection("Floating surfaces", subtitle: "Open popovers and the call pill.") {
            SettingRow("Popovers", subtitle: "Shown where they normally appear.") {
                HStack(spacing: 6) {
                    Button("Clipboard") {
                        registry.clipboard.showPopover()
                    }
                    .buttonStyle(.toolboxSecondary)
                    .pointerCursor()

                    Button("Port Killer") {
                        registry.portKiller.showPopover()
                    }
                    .buttonStyle(.toolboxSecondary)
                    .pointerCursor()

                    Button(registry.callControls.developerSimulation != nil ? "Hide call pill" : "Call pill") {
                        if registry.callControls.developerSimulation != nil {
                            registry.callControls.clearDeveloperSimulation()
                        } else {
                            registry.callControls.applyDeveloperSimulationPreset(.zoomCall)
                        }
                    }
                    .buttonStyle(.toolboxSecondary)
                    .pointerCursor()
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            Divider()

            SettingRow("Pause", subtitle: appEnabled ? "Toolbox is running." : "Toolbox is paused.") {
                Button(appEnabled ? "Pause app" : "Resume app") {
                    configManager.config.general.appEnabled.toggle()
                }
                .buttonStyle(.toolboxSecondary)
                .pointerCursor()
            }
        }
    }

    var moduleInspectorSection: some View {
        FeatureSection(
            "Module inspector",
            subtitle: "Runtime state; reload or open settings."
        ) {
            VStack(spacing: 10) {
                ForEach(Array(registry.modules.enumerated()), id: \.element.id) { index, module in
                    if index > 0 {
                        Divider()
                    }
                    moduleInspectorRow(module)
                }
            }
        }
    }

    func moduleInspectorRow(_ module: any ToolboxModule) -> some View {
        let isEnabled = module.isEnabled(in: configManager.config)
        let status = module.statusText(in: configManager.config, accessibilityGranted: permissions.actualAccessibilityGranted)

        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(module.accentColor.opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: module.symbolName)
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(module.accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(module.name)
                        .toolboxFont(.callout.weight(.medium))
                    StatusBadge(
                        text: status,
                        color: module.isRunning ? .green : (isEnabled ? .toolboxWarning : .secondary)
                    )
                }
                Text("id: \(module.id) · running: \(module.isRunning ? "true" : "false")")
                    .toolboxFont(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let shortcut = module.shortcutText(in: configManager.config) {
                ShortcutPill(text: shortcut)
            }

            Button("Reload") {
                module.reload(with: configManager.config)
                HUDToast.shared.show(title: "Reloaded \(module.name)", symbol: "arrow.clockwise", tone: .info)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .pointerCursor()

            Button("Open") {
                MainWindowController.shared.show(destination: .module(module.id))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .pointerCursor()
        }
    }
}
