import SwiftUI

/// Which Developer sidebar groups are open. Remembered between launches; the group holding
/// the page you're on always opens.
@MainActor
final class DeveloperSidebarState: ObservableObject {
    /// Test and snapshot runs keep their own store so they never change your sidebar.
    static let shared = DeveloperSidebarState(
        defaults: ToolboxMotion.isAutomatedRun ? (UserDefaults(suiteName: "com.syed.Toolbox.automated") ?? .standard) : .standard
    )
    static let defaultsKey = "developer.sidebar.expandedGroups"

    @Published private(set) var expanded: Set<DeveloperGroup>
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.stringArray(forKey: Self.defaultsKey) ?? []
        expanded = Set(saved.compactMap(DeveloperGroup.init(rawValue:)))
    }

    func isExpanded(_ group: DeveloperGroup) -> Bool {
        expanded.contains(group)
    }

    var isAllExpanded: Bool {
        expanded.count == DeveloperGroup.allCases.count
    }

    func toggle(_ group: DeveloperGroup) {
        if expanded.contains(group) {
            expanded.remove(group)
        } else {
            expanded.insert(group)
        }
        save()
    }

    func setAll(expanded open: Bool) {
        expanded = open ? Set(DeveloperGroup.allCases) : []
        save()
    }

    /// Opens the group that holds `section`, so the selected row is never hidden.
    func reveal(_ section: DeveloperSection) {
        guard !expanded.contains(section.group) else { return }
        expanded.insert(section.group)
        save()
    }

    private func save() {
        defaults.set(DeveloperGroup.allCases.filter(expanded.contains).map(\.rawValue), forKey: Self.defaultsKey)
    }

    /// What a collapsed group shows: red counts add up and win; otherwise the first status
    /// (SIM, TEST) of its pages.
    static func groupBadge(_ badges: [(text: String, color: Color)]) -> (text: String, color: Color)? {
        let counts = badges.filter { $0.color == .toolboxDanger }.compactMap { Int($0.text) }
        if !counts.isEmpty {
            return (String(counts.reduce(0, +)), .toolboxDanger)
        }
        return badges.first
    }
}

/// The Developer part of the main sidebar: collapsible groups of small pages, then Lock.
struct DeveloperSidebarSection: View {
    @ObservedObject var navState: NavigationState
    @ObservedObject private var state = DeveloperSidebarState.shared
    @ObservedObject private var developerMode = DeveloperModeManager.shared
    @ObservedObject private var updateManager = UpdateManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var permissionHelper = PermissionHelperPanelController.shared
    @ObservedObject private var healthChecks = DeveloperHealthCheckRunner.shared
    @ObservedObject private var hotKeys = HotKeyManager.shared
    @ObservedObject private var callControls = ModuleRegistry.shared.callControls
    @ObservedObject private var screenOCR = ModuleRegistry.shared.screenOCR
    @ObservedObject private var toastLab = HUDToastLab.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Child rows line their icons up with the group's icon.
    private static let childIndent: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header

            ForEach(DeveloperGroup.allCases) { group in
                groupHeader(group)
                if state.isExpanded(group) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(group.sections) { section in
                            let destination = SidebarDestination.developer(section)
                            let badge = badge(for: section)
                            SidebarItemButton(
                                title: section.title,
                                symbol: section.symbolName,
                                isSelected: navState.selection == destination,
                                badge: badge?.text,
                                badgeColor: badge?.color ?? .blue,
                                indent: Self.childIndent
                            ) {
                                navState.navigate(to: destination)
                            }
                            .id(destination)
                        }
                    }
                    .overlay(alignment: .leading) {
                        // A faint guide under the chevron ties the rows to their group.
                        Rectangle()
                            .fill(Color.primary.opacity(0.09))
                            .frame(width: 1)
                            .padding(.leading, 12)
                            .padding(.vertical, 3)
                    }
                    .padding(.bottom, 4)
                    .transition(.opacity)
                }
            }

            Divider()
                .padding(.vertical, 3)

            lockButton
        }
        .animation(ToolboxMotion.animation(ToolboxMotion.normal, reduceMotion: reduceMotion), value: state.expanded)
        .onAppear { revealSelection(navState.selection) }
        .onChange(of: navState.selection) { _, destination in revealSelection(destination) }
    }

    private func revealSelection(_ destination: SidebarDestination) {
        if case .developer(let section) = destination {
            state.reveal(section)
        }
    }

    // MARK: Header and groups

    private var header: some View {
        HStack(spacing: 6) {
            Text("DEVELOPER")
                .toolboxFont(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            Spacer()
            Button {
                state.setAll(expanded: !state.isAllExpanded)
            } label: {
                Image(systemName: state.isAllExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                    .toolboxFont(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 18)
                    .menuRowHover(cornerRadius: 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help(state.isAllExpanded ? "Collapse all groups" : "Expand all groups")
            .pointerCursor()
        }
        .padding(.leading, 8)
    }

    private func groupHeader(_ group: DeveloperGroup) -> some View {
        let isExpanded = state.isExpanded(group)
        let collapsedBadge = isExpanded ? nil : DeveloperSidebarState.groupBadge(group.sections.compactMap(badge(for:)))
        let holdsSelection: Bool = {
            if case .developer(let section) = navState.selection { return section.group == group }
            return false
        }()
        return Button {
            state.toggle(group)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .toolboxFont(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 10)
                Image(systemName: group.symbolName)
                    .foregroundStyle(holdsSelection && !isExpanded ? ToolboxTheme.accentBlue : .secondary)
                    .frame(width: 16)
                Text(group.title)
                    .toolboxFont(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer()
                if let collapsedBadge {
                    Text(collapsedBadge.text)
                        .toolboxFont(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(collapsedBadge.color, in: Capsule())
                } else if !isExpanded {
                    Text("\(group.sections.count)")
                        .toolboxFont(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .menuRowHover(cornerRadius: 8, fillOpacity: 0.055, borderOpacity: 0.08)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(isExpanded ? "Hide \(group.title)" : "Show \(group.title)")
        .accessibilityLabel(group.title)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityAddTraits(.isHeader)
        .pointerCursor()
    }

    // MARK: Badges

    private func badge(for section: DeveloperSection) -> (text: String, color: Color)? {
        switch section {
        case .updateState:
            return updateManager.isSimulatingState ? ("SIM", .toolboxDeveloper) : nil
        case .updateSchedule:
            return updateManager.isUsingCustomScheduleInterval ? ("SIM", .toolboxDeveloper) : nil
        case .toasts:
            return toastLab.isCustomized ? ("LAB", .toolboxDeveloper) : nil
        case .permissions:
            return permissions.hasSimulatedGrant || permissionHelper.isPreview ? ("SIM", .toolboxDeveloper) : nil
        case .callSimulation:
            return callControls.developerSimulation != nil ? ("SIM", .toolboxDeveloper) : nil
        case .ocrPipeline:
            return screenOCR.isRunningPipelineTest ? ("TEST", .toolboxDeveloper) : nil
        case .ocrSelfCheck:
            return screenOCR.isRunningSelfCheck ? ("TEST", .toolboxDeveloper) : nil
        case .hotKeys:
            return hotKeys.registrationErrors.isEmpty ? nil : ("\(hotKeys.registrationErrors.count)", .toolboxDanger)
        case .healthChecks:
            return healthChecks.failCount > 0 ? ("\(healthChecks.failCount)", .toolboxDanger) : nil
        default:
            return nil
        }
    }

    // MARK: Lock

    private var lockButton: some View {
        Button {
            developerMode.lock()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                Text("Lock developer mode")
                    .toolboxFont(.callout.weight(.medium))
                Spacer()
            }
            .foregroundStyle(Color.toolboxDanger)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.toolboxDanger.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.toolboxDanger.opacity(0.30), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Hide Developer Tools until unlocked again")
        .pointerCursor()
    }
}
