import AppKit
import SwiftUI

extension CallControlsSettingsView {
    // MARK: - Add a call app

    /// The shared app picker (running, installed, Finder). Picking an app opens the builder,
    /// which reads the app's menu bar for its mic and camera shortcuts.
    func presentAddAppPicker() {
        installedApps.loadIfNeeded()
        guard let view = addAppAnchor.view else { return }
        let configured = cfg.appShortcutMappings.flatMap(\.bundleIdentifiers)
        let menu = ToolboxAppPickerMenu.makeMenu(
            runningApps: ToolboxAppCandidate.runningRegularApps(),
            installedApps: installedApps.apps,
            selectedBundleIDs: uiState.isAddingCustomApp ? [uiState.selectedBundleID] : [],
            disabledBundleIDs: configured,
            onPick: { selectCandidateApp($0) },
            onChooseInFinder: {
                if let app = ToolboxAppPickerMenu.chooseApplicationInFinder(title: "Choose Call Application") {
                    selectCandidateApp(app)
                }
            }
        )
        ToolboxAppPickerMenu.present(menu, in: view)
    }

    var addCallAppBuilder: some View {
        let hasAnyShortcut = !uiState.customMicShortcut.isEmpty || !uiState.customVideoShortcut.isEmpty
        let canAdd = !uiState.selectedBundleID.isEmpty && !uiState.selectedAppName.isEmpty && hasAnyShortcut

        return FeatureSection(Copy.addTitle) {
            addAppHeader

            if !permissions.isAccessibilityGranted {
                accessibilityLine
            }

            if let inspected = uiState.inspectedControls {
                if inspected.isRunning {
                    scanResultLine(inspected)
                } else {
                    launchLine
                }
            }

            Divider()

            builderKeyRow(
                Copy.micKeyLabel,
                shortcut: $uiState.customMicShortcut,
                candidates: uiState.inspectedControls?.micCandidates ?? []
            )

            Divider()

            builderKeyRow(
                Copy.cameraKeyLabel,
                shortcut: $uiState.customVideoShortcut,
                candidates: uiState.inspectedControls?.videoCandidates ?? []
            )

            Divider()

            switchRow(
                Copy.focusRestoreTitle,
                subtitle: Copy.focusRestoreSubtitle,
                isOn: $uiState.customAllowFocusRestore
            )

            if let error = uiState.addAppError {
                warningLine(error)
            }

            HStack(spacing: 8) {
                if !canAdd {
                    Text(Copy.addNeedsKeysHint)
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Cancel") {
                    resetAddAppState()
                }
                .buttonStyle(.toolboxSecondary)
                .focusEffectDisabled()
                .pointerCursor()

                Button("Add App") {
                    addSelectedApp()
                }
                .buttonStyle(.toolboxProminent)
                .focusEffectDisabled()
                .disabled(!canAdd)
                .help(canAdd ? "Add \(uiState.selectedAppName) to your call apps" : Copy.addNeedsKeysHint)
                .pointerCursor(canAdd)
            }
        }
    }

    private var addAppHeader: some View {
        HStack(spacing: 10) {
            Group {
                if let url = uiState.selectedAppURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "app.dashed")
                        .toolboxFont(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(uiState.selectedAppName)
                    .toolboxFont(.callout.weight(.semibold))
                Text(uiState.selectedBundleID)
                    .toolboxFont(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if uiState.inspectedControls?.isRunning == true {
                Button {
                    scanSelectedAppControls()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.toolboxSecondary)
                .focusEffectDisabled()
                .help("Read the app's menu bar shortcuts again")
                .pointerCursor()
            }
        }
    }

    private var accessibilityLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .toolboxPermission))
            Text(Copy.addNeedsAccessibility)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Allow…") {
                permissions.promptAndOpenSettings()
            }
            .buttonStyle(.toolboxSecondary)
            .focusEffectDisabled()
            .pointerCursor()
        }
    }

    private var launchLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "play.circle")
                .foregroundStyle(.secondary)
            Text("Open \(uiState.selectedAppName) so Toolbox can read its menus.")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(uiState.isLaunchingAndScanning ? "Scanning…" : "Open and Scan") {
                launchAndScanSelectedApp()
            }
            .buttonStyle(.toolboxSecondary)
            .focusEffectDisabled()
            .disabled(uiState.isLaunchingAndScanning)
            .pointerCursor(!uiState.isLaunchingAndScanning)
        }
    }

    private func scanResultLine(_ inspected: CallShortcutRemapper.InspectedAppControls) -> some View {
        let count = inspected.allShortcutControls.count
        let text = count == 0
            ? "No menu shortcuts found in \(uiState.selectedAppName). Record its keys below."
            : "Found \(count) menu shortcut\(count == 1 ? "" : "s") in \(uiState.selectedAppName)."
        return Label(text, systemImage: count == 0 ? "info.circle" : "checkmark.circle")
            .toolboxFont(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// "Mic" or "Camera": a menu of detected menu items (when the scan found any) and a
    /// recorder for typing the keys by hand. Both edit the same draft shortcut.
    private func builderKeyRow(
        _ title: String,
        shortcut: Binding<ShortcutSpec>,
        candidates: [CallShortcutRemapper.DetectedMenuControl]
    ) -> some View {
        let all = uiState.inspectedControls?.allShortcutControls ?? []
        let matched = (candidates + all).first { $0.shortcut == shortcut.wrappedValue && !shortcut.wrappedValue.isEmpty }
        let subtitle: String = {
            if let matched { return "From the menu: \(matched.menuPath)" }
            if !shortcut.wrappedValue.isEmpty { return "Your own keys." }
            return Copy.addPickHint
        }()

        return SettingRow(title, subtitle: subtitle) {
            HStack(spacing: 8) {
                if !all.isEmpty {
                    detectedControlMenu(shortcut: shortcut, suggested: candidates, all: all, matched: matched)
                }
                ShortcutRecorderView(
                    shortcut: shortcut.wrappedValue,
                    accentColor: module.accentColor,
                    allowsChordKeyPicker: false,
                    showConflictWarnings: false,
                    checksConflicts: false,
                    prefersCompactLayout: true
                ) { newValue in
                    shortcut.wrappedValue = newValue
                }
            }
        }
    }

    private func detectedControlMenu(
        shortcut: Binding<ShortcutSpec>,
        suggested: [CallShortcutRemapper.DetectedMenuControl],
        all: [CallShortcutRemapper.DetectedMenuControl],
        matched: CallShortcutRemapper.DetectedMenuControl?
    ) -> some View {
        let suggestedIDs = Set(suggested.map(\.id))
        let others = all.filter { !suggestedIDs.contains($0.id) }

        return ToolboxDropdownMenu(
            title: matched?.title ?? "Menu items",
            isPlaceholder: matched == nil,
            accentColor: module.accentColor,
            width: 170
        ) {
            var items: [ToolboxMenuItem] = suggested.map { control -> ToolboxMenuItem in
                .action(
                    title: "\(control.menuPath) · \(control.shortcut.displayString)",
                    symbolName: "star",
                    isSelected: control.shortcut == shortcut.wrappedValue
                ) {
                    shortcut.wrappedValue = control.shortcut
                }
            }
            if !items.isEmpty && !others.isEmpty {
                items.append(.divider)
            }
            items += others.map { control -> ToolboxMenuItem in
                .action(
                    title: "\(control.menuPath) · \(control.shortcut.displayString)",
                    isSelected: control.shortcut == shortcut.wrappedValue
                ) {
                    shortcut.wrappedValue = control.shortcut
                }
            }
            items.append(.divider)
            items.append(.action(title: "None (not supported)", isSelected: shortcut.wrappedValue.isEmpty) {
                shortcut.wrappedValue = .none
            })
            return items
        }
        .help("Pick the app's own menu item for this")
    }

    // MARK: Builder actions

    func resetAddAppState() {
        uiState.isAddingCustomApp = false
        uiState.selectedAppName = ""
        uiState.selectedBundleID = ""
        uiState.selectedAppURL = nil
        uiState.customMicShortcut = .none
        uiState.customVideoShortcut = .none
        uiState.customAllowFocusRestore = true
        uiState.inspectedControls = nil
        uiState.isLaunchingAndScanning = false
        uiState.addAppError = nil
    }

    private func selectCandidateApp(_ app: ToolboxAppCandidate) {
        let alreadyAdded = cfg.appShortcutMappings.contains { $0.matches(bundleID: app.bundleIdentifier) }
        resetAddAppState()
        uiState.isAddingCustomApp = true
        uiState.selectedAppName = app.name
        uiState.selectedBundleID = app.bundleIdentifier
        uiState.selectedAppURL = app.appURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
        if alreadyAdded {
            uiState.addAppError = Copy.addDuplicate
        }
        scanSelectedAppControls(replaceSelections: true)
    }

    private func addSelectedApp() {
        let cleanName = uiState.selectedAppName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBundle = uiState.selectedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanBundle.isEmpty else { return }

        let existing = Set(cfg.appShortcutMappings.flatMap(\.bundleIdentifiers).map { $0.lowercased() })
        guard !existing.contains(cleanBundle.lowercased()) else {
            uiState.addAppError = Copy.addDuplicate
            return
        }

        configManager.config.callControls.appShortcutMappings.append(
            CallAppShortcutMapping(
                appName: cleanName,
                bundleIdentifier: cleanBundle,
                enabled: true,
                micShortcut: uiState.customMicShortcut,
                videoShortcut: uiState.customVideoShortcut,
                allowBriefFocusRestore: uiState.customAllowFocusRestore
            )
        )
        resetAddAppState()
    }

    private func scanSelectedAppControls(replaceSelections: Bool = false) {
        let bundleID = uiState.selectedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else {
            uiState.inspectedControls = nil
            return
        }

        let inspected = CallShortcutRemapper.scanMenuBarControls(forBundleID: bundleID)
        uiState.inspectedControls = inspected

        if replaceSelections || uiState.customMicShortcut.isEmpty {
            uiState.customMicShortcut = inspected.suggestedMic
        }
        if replaceSelections || uiState.customVideoShortcut.isEmpty {
            uiState.customVideoShortcut = inspected.suggestedVideo
        }
    }

    private func launchAndScanSelectedApp() {
        let targetBundleID = uiState.selectedBundleID
        guard !targetBundleID.isEmpty,
              let appURL = uiState.selectedAppURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: targetBundleID)
        else { return }

        uiState.isLaunchingAndScanning = true
        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = false

        let uiState = self.uiState
        NSWorkspace.shared.openApplication(at: appURL, configuration: openConfig) { _, _ in
            Task { @MainActor in
                for attempt in 0..<4 {
                    try? await Task.sleep(nanoseconds: attempt == 0 ? 1_000_000_000 : 750_000_000)
                    guard uiState.selectedBundleID == targetBundleID else { return }
                    let inspected = CallShortcutRemapper.scanMenuBarControls(forBundleID: targetBundleID)
                    uiState.inspectedControls = inspected
                    if inspected.isRunning && (!inspected.allShortcutControls.isEmpty || attempt == 3) {
                        if uiState.customMicShortcut.isEmpty {
                            uiState.customMicShortcut = inspected.suggestedMic
                        }
                        if uiState.customVideoShortcut.isEmpty {
                            uiState.customVideoShortcut = inspected.suggestedVideo
                        }
                        uiState.isLaunchingAndScanning = false
                        return
                    }
                }
                if uiState.selectedBundleID == targetBundleID {
                    uiState.isLaunchingAndScanning = false
                }
            }
        }
    }
}
