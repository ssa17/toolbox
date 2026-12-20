import Combine
import SwiftUI

// MARK: - Module permission banner (feature pages upgrade, S1)

/// Follows a module's "Waiting…" publishers for each permission kind, and whether the
/// "Not working?" reset is revealed. `@State` needs SwiftUIMacros, so this is an object.
@MainActor
final class ModulePermissionBannerState: ObservableObject {
    @Published private(set) var awaitingKinds: Set<ModulePermissionNeed.Kind> = []
    @Published var revealedResetKinds: Set<ModulePermissionNeed.Kind> = []

    private(set) var boundModuleID: String?
    private var cancellables: [AnyCancellable] = []
    private var refreshTask: Task<Void, Never>?

    /// Subscribes to `module`'s awaiting publishers. Calling it again for the same module
    /// does nothing, so it is safe from `onAppear`.
    func bind(to module: any ToolboxModule) {
        guard boundModuleID != module.id else { return }
        boundModuleID = module.id
        cancellables = []
        awaitingKinds = []
        revealedResetKinds = []
        for kind in ModulePermissionNeed.Kind.allCases {
            guard let publisher = module.permissionAwaitingPublisher(kind) else { continue }
            publisher
                .removeDuplicates()
                .sink { [weak self] isAwaiting in
                    self?.setAwaiting(kind, isAwaiting)
                }
                .store(in: &cancellables)
        }
    }

    func isAwaiting(_ kind: ModulePermissionNeed.Kind) -> Bool {
        awaitingKinds.contains(kind)
    }

    func setAwaiting(_ kind: ModulePermissionNeed.Kind, _ isAwaiting: Bool) {
        if isAwaiting {
            awaitingKinds.insert(kind)
        } else {
            awaitingKinds.remove(kind)
        }
    }

    /// macOS applies a Screen Recording grant asynchronously, so re-read it a few times
    /// after the banner opens (one live probe, then cached checks once a second).
    func startScreenRecordingRefresh() {
        refreshTask?.cancel()
        let permissions = PermissionsManager.shared
        permissions.refreshScreenRecording()
        guard !PermissionsManager.isRunningInDiagnosticMode else { return }
        permissions.probeScreenRecording()
        refreshTask = Task { @MainActor in
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                permissions.refreshScreenRecording()
            }
        }
    }

    func stopRefreshing() {
        refreshTask?.cancel()
        refreshTask = nil
    }
}

/// The one place a feature page asks for macOS permissions. Shows the first missing
/// required need as an orange banner ("Allow Accessibility", one-line reason, **Grant
/// Access…**, **Open Settings**, and "Not working?" → Reset when a grant didn't take).
/// When no required need is missing, each missing optional need gets a slim neutral line
/// with an orange shield and **Allow…**. Shows nothing when every need is granted.
///
/// Requests go through the module (`requestPermission(_:)` etc.), so each feature keeps
/// its own flow: Quit & Reopen bookkeeping, toasts, and awaiting state.
struct ModulePermissionBanner: View {
    enum Style {
        /// Full card, for the top of a feature page (module detail container).
        case card
        /// Tinted box for use inside another section (Hyper Key on Keyboard Shortcuts).
        case embedded
    }

    let module: any ToolboxModule
    var style: Style = .card

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @StateObject private var state = ModulePermissionBannerState()

    init(module: any ToolboxModule, style: Style = .card) {
        self.module = module
        self.style = style
    }

    /// Whether the banner has anything to show for `module` with `config`. Wrap the banner
    /// in this check so an empty banner never adds stack spacing.
    static func isVisible(for module: any ToolboxModule, in config: ToolboxConfig) -> Bool {
        !module.missingPermissionNeeds(in: config).isEmpty
    }

    /// What the banner shows for `missing` needs: the first required one, else every optional one.
    static func displayedNeeds(for missing: [ModulePermissionNeed]) -> (required: ModulePermissionNeed?, optional: [ModulePermissionNeed]) {
        if let required = missing.first(where: { $0.importance == .required }) {
            return (required, [])
        }
        return (nil, missing.filter { $0.importance == .optional })
    }

    var body: some View {
        let needs = module.permissionNeeds(in: configManager.config)
        let missing = needs.filter { !module.isPermissionGranted($0.kind) }
        let shown = Self.displayedNeeds(for: missing)

        VStack(alignment: .leading, spacing: 8) {
            if let required = shown.required {
                requiredBanner(required)
            } else {
                ForEach(shown.optional) { need in
                    optionalLine(need)
                }
            }
        }
        .onAppear {
            state.bind(to: module)
            if needs.contains(where: { $0.kind == .screenRecording }) {
                state.startScreenRecordingRefresh()
            }
        }
        .onDisappear {
            state.stopRefreshing()
        }
    }

    // MARK: Required

    @ViewBuilder
    private func requiredBanner(_ need: ModulePermissionNeed) -> some View {
        switch style {
        case .card:
            SectionCard(accentTint: .toolboxPermission) {
                requiredContent(need, iconSize: 40, controlSize: .regular)
            }
        case .embedded:
            requiredContent(need, iconSize: 32, controlSize: .small)
                .padding(12)
                .background(Color.toolboxPermission.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.toolboxPermission.opacity(0.28), lineWidth: 0.75)
                )
        }
    }

    private func requiredContent(_ need: ModulePermissionNeed, iconSize: CGFloat, controlSize: ControlSize) -> some View {
        let kind = need.kind
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.toolboxPermission.opacity(0.16))
                        .frame(width: iconSize, height: iconSize)
                    Image(systemName: "lock.shield")
                        .toolboxFont(.title3.weight(.semibold))
                        .foregroundStyle(.toolboxPermission)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Allow \(kind.title)")
                            .toolboxFont(.headline)
                        if state.isAwaiting(kind) {
                            StatusBadge(text: "Waiting…", color: .toolboxPermission)
                        }
                    }
                    Text(need.reason)
                        .toolboxFont(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .textSelection(.enabled)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    resetControls(kind, controlSize: controlSize)
                    Spacer(minLength: 0)
                    requiredButtons(kind, controlSize: controlSize)
                }
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        requiredButtons(kind, controlSize: controlSize)
                    }
                    HStack(spacing: 8) {
                        resetControls(kind, controlSize: controlSize)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func requiredButtons(_ kind: ModulePermissionNeed.Kind, controlSize: ControlSize) -> some View {
        Button("Open Settings") {
            module.openPermissionSettings(kind)
        }
        .buttonStyle(.toolboxSecondary)
        .controlSize(controlSize)
        .fixedSize(horizontal: true, vertical: false)
        .help("Open \(kind.title) in System Settings")
        .pointerCursor()

        Button("Grant Access…") {
            module.requestPermission(kind)
        }
        .buttonStyle(.toolboxProminent(.orange))
        .controlSize(controlSize)
        .fixedSize(horizontal: true, vertical: false)
        .help("Ask macOS to allow \(kind.title)")
        .pointerCursor()
    }

    /// "Not working?" link that reveals **Reset Permission**, offered only when a reset can
    /// help (ad-hoc builds, or a grant that didn't take).
    @ViewBuilder
    private func resetControls(_ kind: ModulePermissionNeed.Kind, controlSize: ControlSize) -> some View {
        if kind.supportsReset && permissions.canResetPermission(kind) {
            if state.revealedResetKinds.contains(kind) {
                let isResetting = permissions.isResettingPermission(kind)
                Button(isResetting ? "Resetting…" : "Reset Permission") {
                    module.resetPermission(kind)
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(controlSize)
                .disabled(isResetting)
                .fixedSize(horizontal: true, vertical: false)
                .help("Remove Toolbox from \(kind.title) and ask again")
                .pointerCursor(!isResetting)
            } else {
                Button("Not working?") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        _ = state.revealedResetKinds.insert(kind)
                    }
                }
                .buttonStyle(.borderless)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
                .help("Show Reset Permission")
                .pointerCursor()
            }
        }
    }

    // MARK: Optional

    private func optionalLine(_ need: ModulePermissionNeed) -> some View {
        let kind = need.kind
        return HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .toolboxPermission))
                .frame(width: 18)
            Text(need.reason)
                .toolboxFont(.callout)
                .foregroundStyle(Color.primary.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            if state.isAwaiting(kind) {
                StatusBadge(text: "Waiting…", color: .toolboxPermission)
            }
            Spacer(minLength: 8)
            resetControls(kind, controlSize: .small)
            Button("Allow…") {
                module.requestPermission(kind)
            }
            .buttonStyle(.toolboxSecondary)
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)
            .help("Allow \(kind.title)")
            .pointerCursor()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}
