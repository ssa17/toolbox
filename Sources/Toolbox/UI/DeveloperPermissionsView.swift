import SwiftUI

/// What Toolbox shows for one permission in Developer Tools: the real grant, or a forced one.
enum DeveloperGrantOverride: String, CaseIterable, Identifiable {
    case live
    case granted
    case denied

    var id: String { rawValue }

    init(simulated: Bool?) {
        switch simulated {
        case nil: self = .live
        case true?: self = .granted
        case false?: self = .denied
        }
    }

    var simulated: Bool? {
        switch self {
        case .live: return nil
        case .granted: return true
        case .denied: return false
        }
    }

    var label: String {
        switch self {
        case .live: return "Live"
        case .granted: return "Granted"
        case .denied: return "Not granted"
        }
    }
}

/// Copy and status for the Developer › Permissions page.
enum DeveloperPermissionsSummary {
    static func macOSLine(actual: Bool) -> String {
        actual ? "macOS: granted" : "macOS: not granted"
    }

    /// "Play granted" needs a preview card that has appeared: granting before it shows
    /// closes the card without the check (`PermissionHelperTracker`).
    static func canPlayGrant(isPreview: Bool, phase: PermissionHelperPhase?) -> Bool {
        isPreview && (phase == .showing || phase == .dragging)
    }

    /// The drag card's state as a badge.
    static func cardStatus(
        kind: ModulePermissionNeed.Kind?,
        phase: PermissionHelperPhase?,
        isOnScreen: Bool
    ) -> (text: String, color: Color) {
        guard let kind, let phase else { return ("Closed", .secondary) }
        switch phase {
        case .waitingForSettings: return ("Waiting for System Settings", .toolboxInfo)
        case .showing: return isOnScreen ? ("Showing \(kind.title)", .toolboxPermission) : ("Hidden behind a window", .secondary)
        case .dragging: return ("Dragging", .toolboxPermission)
        case .granted: return ("Granted", .toolboxSuccess)
        }
    }
}

@MainActor
private final class DeveloperPermissionsUIState: ObservableObject {
    @Published var previewKind: ModulePermissionNeed.Kind = .accessibility
}

/// Developer › Permissions: grant overrides for every permission, the drag card preview,
/// and the first-run Accessibility prompt.
struct DeveloperPermissionsView: View {
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var helper = PermissionHelperPanelController.shared
    @ObservedObject private var configManager = ConfigManager.shared
    @StateObject private var uiState = DeveloperPermissionsUIState()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            grantsSection
            dragCardSection
            firstRunSection
        }
    }

    // MARK: Grants

    private var grantsSection: some View {
        FeatureSection("Grants", subtitle: "Change what Toolbox shows. macOS access is untouched.") {
            ForEach(Array(ModulePermissionNeed.Kind.allCases.enumerated()), id: \.element) { index, kind in
                if index > 0 { Divider() }
                grantRow(kind)
            }
        }
    }

    private func grantRow(_ kind: ModulePermissionNeed.Kind) -> some View {
        let shown = permissions.isGranted(kind)
        let isSimulated = permissions.simulatedGrant(kind) != nil
        let tint: Color = shown ? .toolboxSuccess : .toolboxPermission

        return HStack(spacing: 12) {
            ToolboxIconTile(symbol: PermissionHelperSummary.symbol(for: kind), tint: tint)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(kind.title)
                        .toolboxFont(.callout.weight(.semibold))
                    StatusBadge(text: PermissionHelperSummary.badge(granted: shown), color: tint)
                    if isSimulated {
                        StatusBadge(text: "Simulated", color: .toolboxDeveloper)
                    }
                }
                Text(DeveloperPermissionsSummary.macOSLine(actual: permissions.actualGrant(kind)))
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.66))
            }

            Spacer(minLength: 12)

            ToolboxSegmentedControl(
                options: DeveloperGrantOverride.allCases,
                selection: Binding(
                    get: { DeveloperGrantOverride(simulated: permissions.simulatedGrant(kind)) },
                    set: { permissions.setSimulatedGrant(kind, $0.simulated) }
                ),
                accentColor: .toolboxDeveloper,
                label: \.label
            )
            .fixedSize()
        }
        .padding(.vertical, 2)
    }

    // MARK: Drag card

    private var dragCardSection: some View {
        let status = DeveloperPermissionsSummary.cardStatus(
            kind: helper.activeKind,
            phase: helper.activePhase,
            isOnScreen: helper.isCardOnScreen
        )
        let canPlayGrant = DeveloperPermissionsSummary.canPlayGrant(isPreview: helper.isPreview, phase: helper.activePhase)

        return FeatureSection("Drag card", subtitle: "Opens the pane with the card, even when granted.") {
            SettingRow("Permission", subtitle: "The pane to open.") {
                ToolboxSegmentedControl(
                    options: ModulePermissionNeed.Kind.allCases,
                    selection: $uiState.previewKind,
                    label: \.title,
                    symbol: { PermissionHelperSummary.symbol(for: $0) }
                )
                .fixedSize()
            }

            Divider()

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Card")
                        .toolboxFont(.callout.weight(.semibold))
                    StatusBadge(text: status.text, color: status.color)
                }

                Spacer(minLength: 12)

                Button("Close") {
                    helper.close()
                }
                .buttonStyle(.toolboxSecondary)
                .disabled(helper.activePhase == nil)
                .help(helper.activePhase == nil ? "No card is open" : "Close the card")
                .pointerCursor(helper.activePhase != nil)

                Button("Play granted") {
                    helper.previewGrant()
                }
                .buttonStyle(.toolboxSecondary(tint: .toolboxSuccess))
                .disabled(!canPlayGrant)
                .help(canPlayGrant ? "Show the check, then close" : "Open a preview and wait for the card")
                .pointerCursor(canPlayGrant)

                Button("Open with card") {
                    helper.preview(uiState.previewKind)
                }
                .buttonStyle(.toolboxProminent)
                .pointerCursor()
            }
        }
    }

    // MARK: First-run prompt

    private var firstRunSection: some View {
        let hasSeen = configManager.config.general.hasSeenAccessibilityOnboarding

        return FeatureSection("First-run prompt", subtitle: "The Accessibility explainer shown on first open.") {
            SettingRow("Explainer", subtitle: "Shows it over the main window.") {
                Button("Preview") {
                    permissions.presentOnboardingModal()
                }
                .buttonStyle(.toolboxSecondary)
                .pointerCursor()
            }

            Divider()

            SettingRow("Dashboard banner", subtitle: "Shows Accessibility as missing.") {
                Button("Show") {
                    permissions.setSimulatedGrant(.accessibility, false)
                    MainWindowController.shared.show(destination: .dashboard)
                }
                .buttonStyle(.toolboxSecondary)
                .pointerCursor()
            }

            Divider()

            SettingRow("Seen flag", subtitle: hasSeen ? "Seen. It won't show again." : "Not seen. It shows on next open.") {
                Button("Reset") {
                    configManager.config.general.hasSeenAccessibilityOnboarding = false
                    HUDToast.shared.show(
                        title: "First-run prompt reset",
                        symbol: "arrow.counterclockwise",
                        tint: .toolboxInfo
                    )
                }
                .buttonStyle(.toolboxSecondary)
                .disabled(!hasSeen)
                .help(hasSeen ? "Show the prompt again on next open" : "Already reset")
                .pointerCursor(hasSeen)
            }
        }
    }
}
