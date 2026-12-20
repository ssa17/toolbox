import AppKit
import SwiftUI

@MainActor
final class DeveloperToolsUIState: ObservableObject {
    @Published var selectedAnimatedResult: UpdateSimulationPreset = .updateAvailable
    @Published var isDesignatedRequirementExpanded = false
}

/// One Developer Tools page: a shared header, then the page's own sections. Pages live in
/// `DeveloperToolsView+<Group>.swift` or their own `Developer<Area>View`.
struct DeveloperToolsView: View {
    let section: DeveloperSection

    @ObservedObject var developerMode = DeveloperModeManager.shared
    @ObservedObject var updateManager = UpdateManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var registry = ModuleRegistry.shared
    @ObservedObject var hotKeys = HotKeyManager.shared
    @ObservedObject var healthChecks = DeveloperHealthCheckRunner.shared
    // hasActiveSimulation reads the drag card preview; observe it so the header refreshes.
    @ObservedObject var permissionHelper = PermissionHelperPanelController.shared
    @ObservedObject var toastLab = HUDToastLab.shared
    @StateObject var uiState = DeveloperToolsUIState()

    var diagnostics: RuntimeDiagnosticsSnapshot {
        _ = registry.revision
        _ = hotKeys.registrationErrors
        _ = permissions.isAccessibilityGranted
        _ = updateManager.isSparkleAvailable
        return RuntimeDiagnosticsSnapshot.capture()
    }

    var body: some View {
        ScrollViewWithTopButton { _ in
            VStack(alignment: .leading, spacing: 20) {
                headerCard
                page
            }
            .padding(22)
        }
        .id(section)
        .onAppear {
            permissions.refresh()
            if section == .healthChecks {
                healthChecks.runAllChecks()
            }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch section {
        case .updateState: updateSimulationSection
        case .updateDialog: updateDialogSection
        case .updateSchedule:
            backgroundScheduleSection
            liveAppcastProbeSection
        case .toasts: DeveloperToastsView()
        case .floatingSurfaces:
            floatingSurfacesSection
            DeveloperWindowSnapperPreviewSection()
        case .permissions: DeveloperPermissionsView()
        case .modules: moduleInspectorSection
        case .callSimulation: DeveloperCallControlsView(page: .simulation)
        case .callRouting: DeveloperCallControlsView(page: .routing)
        case .callTelemetry: DeveloperCallControlsView(page: .telemetry)
        case .ocrPipeline: DeveloperScreenOCRView(page: .pipeline)
        case .ocrSelfCheck: DeveloperScreenOCRView(page: .selfCheck)
        case .eventLog: DeveloperEventsAndTapsView(page: .eventLog)
        case .scrollAndPower: DeveloperEventsAndTapsView(page: .scrollAndPower)
        case .windowStack: DeveloperEventsAndTapsView(page: .windowStack)
        case .hotKeys: DeveloperHotKeysAndConfigView(page: .hotKeys)
        case .configCheckpoints: DeveloperHotKeysAndConfigView(page: .config)
        case .healthChecks: healthChecksSection
        case .signing: signingAndPackagingSection
        case .runtime: diagnosticsSection
        case .security: securitySessionSection
        }
    }

    // MARK: - Header

    private var headerCard: some View {
        SectionCard {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.toolboxDeveloper.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: section.symbolName)
                        .toolboxFont(.title3.weight(.semibold))
                        .foregroundStyle(Color.toolboxDeveloper)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: section.group.symbolName)
                        Text(section.group.title)
                    }
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Text(section.title)
                            .toolboxFont(.title3.bold())
                        StatusBadge(
                            text: developerMode.hasActiveSimulation ? "Simulation active" : "Developer",
                            color: .toolboxDeveloper
                        )
                    }
                    Text(section.subtitle)
                        .toolboxFont(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                if developerMode.hasActiveSimulation {
                    Button("Reset simulations") {
                        developerMode.resetAllSimulations()
                    }
                    .buttonStyle(.toolboxProminent(.purple))
                    .controlSize(.small)
                    .pointerCursor()
                }
            }
        }
    }
}
