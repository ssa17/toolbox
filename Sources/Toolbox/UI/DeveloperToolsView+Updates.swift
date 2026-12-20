import AppKit
import SwiftUI

extension DeveloperToolsView {
    // MARK: - Updates Section

    var updateSimulationSection: some View {
        FeatureSection(
            "Update state",
            subtitle: "Fake states for banners, badges and Settings."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                SettingRow(
                    "Simulated Release Metadata",
                    subtitle: "Version string and package size used when simulating an available update."
                ) {
                    HStack(spacing: 8) {
                        TextField("1.2.0", text: $developerMode.simulatedUpdateVersion)
                            .textFieldStyle(.roundedBorder)
                            .toolboxFont(.system(.callout, design: .monospaced))
                            .frame(width: 96)

                        Stepper(
                            value: $developerMode.simulatedUpdateSizeMB,
                            in: 0.5...50.0,
                            step: 0.5
                        ) {
                            Text(String(format: "%.1f MB", developerMode.simulatedUpdateSizeMB))
                                .toolboxFont(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 54, alignment: .trailing)
                        }
                        .pointerCursor()
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Simulate State")
                            .toolboxFont(.callout.weight(.medium))
                        Spacer()
                        Button("View in Settings →") {
                            MainWindowController.shared.show(settingsAnchor: SoftwareUpdatesAnchorID)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointerCursor()

                        if updateManager.isSimulatingState {
                            Button("Restore Live State") {
                                updateManager.clearSimulation()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointerCursor()
                        }
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 132), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(UpdateSimulationPreset.allCases) { preset in
                            let isActive = updateManager.isSimulatingState && updateManager.activeSimulationPreset == preset
                            Button {
                                updateManager.applySimulationPreset(
                                    preset,
                                    version: developerMode.simulatedUpdateVersion,
                                    sizeBytes: developerMode.simulatedUpdateSizeBytes,
                                    errorMessage: developerMode.simulatedUpdateError
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(isActive ? Color.white : presetColor(preset))
                                        .frame(width: 6, height: 6)
                                    Text(preset.label)
                                        .toolboxFont(.caption.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .foregroundStyle(isActive ? Color.white : Color.primary)
                                .background(
                                    isActive ? Color.blue : Color.primary.opacity(0.055),
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(
                                            isActive ? Color.blue : Color.primary.opacity(0.10),
                                            lineWidth: 0.75
                                        )
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .pointerCursor()
                        }
                    }

                    Text(
                        updateManager.activeSimulationPreset?.summary
                            ?? "Live state active. Pick any preset above to preview how Settings, the top banner, and the menu bar popover render."
                    )
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                // Embedded live preview of Settings' Software Updates card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("SETTINGS CARD LIVE PREVIEW")
                            .toolboxFont(.system(size: 10, weight: .semibold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)
                        Spacer()
                        StatusBadge(
                            text: updateManager.isSimulatingState ? "Simulated" : "Live",
                            color: updateManager.isSimulatingState ? .toolboxDeveloper : .green
                        )
                    }

                    SoftwareUpdateStatusContent(showActionButton: false)
                }
                .padding(12)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )

                Divider()

                SettingRow(
                    "Animated Check Transition",
                    subtitle: "Watch the inline progress bar fill from 0% to 100% before settling into the chosen outcome."
                ) {
                    HStack(spacing: 8) {
                        Picker("", selection: $uiState.selectedAnimatedResult) {
                            Text("Update Available").tag(UpdateSimulationPreset.updateAvailable)
                            Text("Up to Date").tag(UpdateSimulationPreset.upToDate)
                            Text("Check Failed").tag(UpdateSimulationPreset.checkFailed)
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        .pointerCursor()

                        Button("Run Check") {
                            updateManager.runAnimatedSimulatedCheck(
                                result: uiState.selectedAnimatedResult,
                                version: developerMode.simulatedUpdateVersion,
                                sizeBytes: developerMode.simulatedUpdateSizeBytes,
                                errorMessage: developerMode.simulatedUpdateError
                            )
                        }
                        .buttonStyle(.toolboxProminent)
                        .controlSize(.small)
                        .pointerCursor()
                    }
                }
            }
        }
    }

    var updateDialogSection: some View {
        FeatureSection(
            "Update window",
            subtitle: "Every stage; Update available runs a fake install."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                SettingRow(
                    "Interactive Update Flow",
                    subtitle: "Opens the release-notes dialog. Clicking \"Update and relaunch\" simulates download, verification, and restart safely."
                ) {
                    HStack(spacing: 8) {
                        Button("Dismiss Dialog") {
                            updateManager.dismissUpdateDialog()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointerCursor()

                        Button("Open Update Dialog…") {
                            updateManager.presentUpdateDialogPreview(
                                .updateAvailable,
                                version: developerMode.simulatedUpdateVersion,
                                sizeBytes: developerMode.simulatedUpdateSizeBytes,
                                errorMessage: developerMode.simulatedUpdateError,
                                releaseNotesHTML: developerMode.effectiveReleaseNotes(for: developerMode.simulatedUpdateVersion)
                            )
                        }
                        .buttonStyle(.toolboxProminent)
                        .controlSize(.small)
                        .pointerCursor()
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Jump to Specific Dialog State")
                        .toolboxFont(.callout.weight(.medium))

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 132), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(UpdateDialogPreviewKind.allCases) { kind in
                            Button {
                                updateManager.presentUpdateDialogPreview(
                                    kind,
                                    version: developerMode.simulatedUpdateVersion,
                                    sizeBytes: developerMode.simulatedUpdateSizeBytes,
                                    errorMessage: developerMode.simulatedUpdateError,
                                    releaseNotesHTML: developerMode.effectiveReleaseNotes(for: developerMode.simulatedUpdateVersion)
                                )
                            } label: {
                                Text(kind.label)
                                    .toolboxFont(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .pointerCursor()
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    SettingRow(
                        "Release Notes Content",
                        subtitle: "Test standard, long scrollable, or custom HTML release notes inside the update dialog."
                    ) {
                        Picker("", selection: $developerMode.selectedReleaseNotesPreset) {
                            ForEach(ReleaseNotesPreset.allCases) { preset in
                                Text(preset.label).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 175)
                        .pointerCursor()
                    }

                    if developerMode.selectedReleaseNotesPreset == .custom {
                        TextEditor(text: $developerMode.customReleaseNotesHTML)
                            .toolboxFont(.caption.monospaced())
                            .frame(height: 92)
                            .padding(6)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                            )
                    }
                }

                Divider()

                SettingRow(
                    "Simulated Error Scenario",
                    subtitle: "Message shown by \"Check Failed\" and \"Update Error\" presets."
                ) {
                    Picker("", selection: $developerMode.selectedErrorPreset) {
                        ForEach(UpdateErrorPreset.allCases) { errPreset in
                            Text(errPreset.label).tag(errPreset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                    .pointerCursor()
                }
            }
        }
    }

    var backgroundScheduleSection: some View {
        let interval = Int(updateManager.scheduledCheckIntervalSeconds)
        let intervalLabel: String = {
            if interval < 60 { return "\(interval)s" }
            if interval % 3600 == 0 { return "\(interval / 3600)h" }
            if interval % 60 == 0 { return "\(interval / 60)m" }
            return "\(interval)s"
        }()

        return FeatureSection(
            "Background checks",
            subtitle: "Watch the countdown or shorten the interval."
        ) {
            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                let nextText: String = {
                    guard updateManager.automaticallyChecksForUpdates else { return "Automatic checks disabled" }
                    guard let next = updateManager.nextScheduledCheckDate else { return "Pending first check" }
                    let remaining = next.timeIntervalSince(context.date)
                    if remaining <= 0 {
                        return updateManager.isUsingCustomScheduleInterval ? "Checking…" : "Due now"
                    }
                    let totalSecs = Int(ceil(remaining))
                    let mins = totalSecs / 60
                    let secs = totalSecs % 60
                    let countdown = mins > 0 ? "in \(mins)m \(secs)s" : "in \(secs)s"
                    return "\(next.formatted(date: .omitted, time: .shortened)) (\(countdown))"
                }()

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sparkle Auto-Check Cycle")
                                .toolboxFont(.callout.weight(.medium))
                            Text("Last: \(updateManager.formattedLastChecked(relativeTo: context.date)) · Next: \(nextText)")
                                .toolboxFont(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        StatusBadge(
                            text: updateManager.isUsingCustomScheduleInterval
                                ? "Every \(intervalLabel) (Dev)"
                                : "Every \(intervalLabel)",
                            color: updateManager.isUsingCustomScheduleInterval ? .toolboxDeveloper : (updateManager.automaticallyChecksForUpdates ? .green : .secondary)
                        )
                    }

                    // Live activity & outcome banner for scheduled/triggered background checks
                    HStack(spacing: 8) {
                        if updateManager.isBackgroundCheckActive {
                            ProgressView()
                                .controlSize(.small)
                            Text("Running background check…")
                                .toolboxFont(.caption.weight(.medium))
                                .foregroundStyle(.blue)
                        } else if let bgAt = updateManager.lastBackgroundCheckAt,
                                  let outcome = updateManager.lastBackgroundCheckOutcome {
                            Image(systemName: "checkmark.circle.fill")
                                .toolboxFont(.caption)
                                .foregroundStyle(.green)
                            Text("Last background check at \(bgAt.formatted(date: .omitted, time: .standard)): \(outcome)")
                                .toolboxFont(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "clock")
                                .toolboxFont(.caption)
                                .foregroundStyle(.tertiary)
                            Text("No background check observed yet this session. Schedule in 5s or click Run Background Check.")
                                .toolboxFont(.caption)
                                .foregroundStyle(.tertiary)
                        }

                        Spacer(minLength: 8)

                        StatusBadge(
                            text: "\(updateManager.backgroundChecksCount) check\(updateManager.backgroundChecksCount == 1 ? "" : "s")",
                            color: updateManager.backgroundChecksCount > 0 ? .green : .secondary
                        )
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )

                    Divider()

                    SettingRow(
                        "Scheduled Check Test (5s)",
                        subtitle: "Counts down 5 seconds, runs Sparkle's background check once, then returns to the 1h default."
                    ) {
                        if updateManager.isUsingCustomScheduleInterval {
                            Button("Cancel") {
                                updateManager.setDeveloperScheduleInterval(nil)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointerCursor()
                        } else {
                            Button("Schedule in 5s") {
                                updateManager.setDeveloperScheduleInterval(5)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointerCursor()
                        }
                    }

                    Divider()

                    SettingRow(
                        "Run Background Check Now",
                        subtitle: "Calls SPUUpdater.checkForUpdatesInBackground() directly (silent unless a release is found)."
                    ) {
                        Button("Run Background Check") {
                            updateManager.triggerBackgroundUpdateCheck()
                            HUDToast.shared.show(
                                title: updateManager.isSparkleAvailable
                                    ? "Sparkle background check triggered"
                                    : "Sparkle requires running from Toolbox.app",
                                symbol: "arrow.clockwise.circle.fill",
                                tone: updateManager.isSparkleAvailable ? .info : .warning
                            )
                        }
                        .buttonStyle(.toolboxProminent)
                        .controlSize(.small)
                        .pointerCursor()
                    }
                }
            }
        }
    }

    var liveAppcastProbeSection: some View {
        FeatureSection(
            "Appcast probe",
            subtitle: "Fetch and parse the live feed, read-only."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                SettingRow(
                    "Appcast Endpoint",
                    subtitle: (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String) ?? "Available when running from packaged Toolbox.app"
                ) {
                    Button(healthChecks.isProbingAppcast ? "Checking…" : "Ping Live Feed") {
                        Task {
                            await healthChecks.probeLiveAppcastFeed()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(healthChecks.isProbingAppcast)
                    .pointerCursor(!healthChecks.isProbingAppcast)
                }

                if let probe = healthChecks.appcastProbe {
                    Divider()

                    HStack(spacing: 10) {
                        StatusBadge(
                            text: probe.errorMessage == nil ? "HTTP \(probe.httpStatus ?? 200)" : "Error",
                            color: probe.errorMessage == nil ? .green : .toolboxWarning
                        )

                        if let latest = probe.latestVersion {
                            Text("Latest feed version: v\(latest) (\(probe.itemCount) item\(probe.itemCount == 1 ? "" : "s"))")
                                .toolboxFont(.caption.weight(.medium))
                            Spacer()
                            Text(probe.isNewerThanCurrent ? "Newer than v\(updateManager.currentVersion)" : "Matches/older than v\(updateManager.currentVersion)")
                                .toolboxFont(.caption2.weight(.semibold))
                                .foregroundStyle(probe.isNewerThanCurrent ? .blue : .secondary)
                        } else if let err = probe.errorMessage {
                            Text(err)
                                .toolboxFont(.caption)
                                .foregroundStyle(Color.toolboxWarning)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                    }
                }
            }
        }
    }
}
