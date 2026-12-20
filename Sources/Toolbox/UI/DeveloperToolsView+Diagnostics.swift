import AppKit
import SwiftUI

extension DeveloperToolsView {
    // MARK: - Checks & Diagnostics Section

    var healthChecksSection: some View {
        FeatureSection(
            "Health checks",
            subtitle: "Signing, Sparkle, config, hotkeys and modules."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatusBadge(text: "\(healthChecks.passCount) Passed", color: .green)
                    if healthChecks.warningCount > 0 {
                        StatusBadge(text: "\(healthChecks.warningCount) Warning\(healthChecks.warningCount == 1 ? "" : "s")", color: .toolboxWarning)
                    }
                    if healthChecks.failCount > 0 {
                        StatusBadge(text: "\(healthChecks.failCount) Failed", color: .red)
                    }
                    Spacer()
                    Button("Re-run Checks") {
                        healthChecks.runAllChecks()
                        HUDToast.shared.show(
                            title: healthChecks.failCount == 0 ? "All critical checks passed" : "\(healthChecks.failCount) check(s) failed",
                            symbol: healthChecks.failCount == 0 ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
                            tone: healthChecks.failCount == 0 ? .success : .warning
                        )
                    }
                    .buttonStyle(.toolboxProminent)
                    .controlSize(.small)
                    .pointerCursor()
                }

                Divider()

                ForEach(Array(healthChecks.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Divider()
                    }
                    healthCheckRow(item)
                }
            }
        }
    }

    func healthCheckRow(_ item: HealthCheckItem) -> some View {
        let color = severityColor(item.severity)
        let symbol: String = {
            switch item.severity {
            case .pass: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .fail: return "xmark.octagon.fill"
            }
        }()

        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .toolboxFont(.callout)
                .foregroundStyle(color)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .toolboxFont(.callout.weight(.medium))
                    Text(item.category.uppercased())
                        .toolboxFont(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }

                Text(item.summary)
                    .toolboxFont(.caption)
                    .foregroundStyle(item.severity == .pass ? Color.secondary : color)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = item.detail, !detail.isEmpty {
                    Text(detail)
                        .toolboxFont(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)
        }
    }

    var signingAndPackagingSection: some View {
        let diag = diagnostics
        let signing = diag.signing
        let chainText = signing.authorityChain.isEmpty
            ? "Self-signed / None"
            : signing.authorityChain.joined(separator: " → ")
        let sparkleText: String = {
            if let fw = diag.sparkleFrameworkVersion {
                let helper = diag.hasUpdaterHelperApp ? "Updater.app OK" : "Updater.app missing"
                let key = diag.sparklePublicKeySummary ?? "No EdDSA key"
                return "v\(fw) · \(helper) · \(key)"
            }
            return diag.isBundledApp ? "Sparkle.framework missing" : "Unbundled (Sparkle inactive)"
        }()
        let quarantineText: String = {
            if diag.isAppTranslocated { return "App Translocated (Warning)" }
            if diag.hasQuarantineAttribute { return "Quarantined (com.apple.quarantine)" }
            return "Clean (no quarantine / translocation)"
        }()

        return FeatureSection(
            "Signing and packaging",
            subtitle: "Signature, entitlements, TCC and Gatekeeper."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                diagnosticRow(
                    "Code Signature",
                    value: signing.summary,
                    valueColor: signing.isValid ? .secondary : .red
                )
                Divider()
                diagnosticRow("Authority Chain", value: chainText, allowWrap: true)
                Divider()
                HStack(alignment: .center, spacing: 12) {
                    Text("Hardened Runtime & Sandbox")
                        .toolboxFont(.callout.weight(.medium))
                    Spacer(minLength: 12)
                    StatusBadge(
                        text: signing.isHardenedRuntime ? "Hardened Runtime On" : "Hardened Runtime Off",
                        color: signing.isHardenedRuntime ? .green : .toolboxWarning
                    )
                    StatusBadge(
                        text: signing.isSandboxed ? "Sandboxed" : "Unsandboxed",
                        color: .secondary
                    )
                }
                Divider()
                diagnosticRow(
                    "CDHash",
                    value: signing.cdHashHex ?? "(unavailable)",
                    monospaced: true
                )
                if let signedAt = signing.signedTimestamp {
                    Divider()
                    diagnosticRow(
                        "Signed Timestamp",
                        value: signedAt.formatted(date: .abbreviated, time: .shortened)
                    )
                }
                Divider()
                diagnosticRow(
                    "Quarantine & Translocation",
                    value: quarantineText,
                    valueColor: (diag.isAppTranslocated || diag.hasQuarantineAttribute) ? .toolboxWarning : .secondary
                )
                Divider()
                diagnosticRow(
                    "Entitlements",
                    value: signing.entitlements.isEmpty
                        ? "None (unsandboxed direct distribution)"
                        : signing.entitlements.keys.sorted().map { "\($0)=\(signing.entitlements[$0] ?? "")" }.joined(separator: ", "),
                    monospaced: !signing.entitlements.isEmpty
                )
                Divider()
                diagnosticRow("Sparkle Binary & Key", value: sparkleText)
                if let dr = signing.designatedRequirement {
                    Divider()
                    DisclosureGroup(isExpanded: $uiState.isDesignatedRequirementExpanded) {
                        HStack(alignment: .top, spacing: 8) {
                            Text(dr)
                                .toolboxFont(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button("Copy") {
                                copyToClipboard(dr, toast: "Designated requirement copied")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .pointerCursor()
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
                        .padding(.top, 4)
                    } label: {
                        HStack {
                            Text("Designated Requirement (TCC Binding)")
                                .toolboxFont(.callout.weight(.medium))
                            Spacer()
                            Text(uiState.isDesignatedRequirementExpanded ? "Hide" : "Inspect")
                                .toolboxFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .pointerCursor()
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    SettingRow(
                        "Gatekeeper & Notarization Check",
                        subtitle: "Runs spctl --assess asynchronously against the running bundle."
                    ) {
                        Button(healthChecks.isProbingGatekeeper ? "Checking…" : "Verify Gatekeeper") {
                            Task { await healthChecks.probeGatekeeperAssessment() }
                        }
                        .buttonStyle(.toolboxProminent)
                        .controlSize(.small)
                        .disabled(healthChecks.isProbingGatekeeper)
                        .pointerCursor()
                    }

                    if let probe = healthChecks.gatekeeperProbe {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                StatusBadge(
                                    text: probe.accepted ? "Accepted" : "Rejected",
                                    color: probe.accepted ? .green : .toolboxWarning
                                )
                                Text(probe.sourceLabel)
                                    .toolboxFont(.caption.weight(.medium))
                                Spacer()
                                Text(probe.checkedAt.formatted(date: .omitted, time: .standard))
                                    .toolboxFont(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(probe.rawOutput)
                                .toolboxFont(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                Divider()

                HStack(spacing: 8) {
                    Button("Copy Signing Info") {
                        copyToClipboard(diag.formattedSigningReport(), toast: "Signing report copied to clipboard")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()

                    Button("Reveal App Bundle") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()

                    Spacer()
                }
            }
        }
    }

    var diagnosticsSection: some View {
        let diag = diagnostics
        let configSizeText = diag.configFileSizeBytes.map {
            ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)
        } ?? "Unsaved"
        return FeatureSection(
            "Runtime and storage",
            subtitle: "Process, login item, hooks and config file."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                diagnosticRow(
                    "Version & Process",
                    value: "v\(diag.version) (build \(diag.buildNumber)) · PID \(diag.pid) · Up \(diag.formattedUptime)"
                )
                Divider()
                diagnosticRow(
                    "Architecture & OS",
                    value: "\(diag.architectureSummary) · \(diag.macOSVersion) · \(diag.physicalMemoryFormatted) RAM"
                )
                Divider()
                diagnosticRow(
                    "Bundle & Policy",
                    value: "\(diag.isBundledApp ? ".app Bundle" : "Raw Binary") · \(diag.activationPolicyLabel) · LSUIElement=\(diag.isLSUIElement ? "true" : "false") · Instances=\(diag.runningInstancesCount)",
                    allowWrap: true
                )
                Divider()
                diagnosticRow("Launch at Login (SMAppService)", value: diag.loginItemStatusLabel)
                Divider()
                diagnosticRow(
                    "Live Accessibility",
                    value: diag.actualAccessibilityGranted ? "Granted (AXIsProcessTrusted)" : "Not Granted",
                    valueColor: diag.actualAccessibilityGranted ? .secondary : .toolboxPermission
                )
                Divider()
                diagnosticRow(
                    "Live Hooks & Buffers",
                    value: "Clipboard: \(diag.clipboardEntryCount) (\(diag.pinnedClipboardCount) pinned) · Scroll Tap: \(diag.scrollObservedCount) seen / \(diag.scrollInvertedCount) inverted · Commands: \(diag.customCommandsCount)",
                    allowWrap: true
                )
                Divider()
                diagnosticRow(
                    "HotKey Errors",
                    value: diag.hotkeyErrorCount == 0 ? "None" : "\(diag.hotkeyErrorCount) conflict(s)",
                    valueColor: diag.hotkeyErrorCount == 0 ? .secondary : .toolboxWarning
                )
                Divider()
                diagnosticRow(
                    "Config Store",
                    value: "\(diag.configPath) (\(configSizeText)\(diag.isConfigIsolated ? " · Isolated" : ""))",
                    monospaced: true
                )
                Divider()
                diagnosticRow("Executable Path", value: diag.executablePath, monospaced: true)

                Divider()

                HStack(spacing: 8) {
                    Button("Copy Full Report") {
                        let checks = healthChecks.items.isEmpty ? healthChecks.runAllChecks() : healthChecks.items
                        copyToClipboard(
                            diag.formattedReport(healthChecks: checks),
                            toast: "Diagnostics report copied to clipboard"
                        )
                    }
                    .buttonStyle(.toolboxProminent)
                    .controlSize(.small)
                    .pointerCursor()

                    Button("Reveal Config Folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([configManager.configURL])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()

                    Spacer()
                }
            }
        }
    }

    func copyToClipboard(_ text: String, toast: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        HUDToast.shared.show(title: toast, symbol: "doc.on.doc.fill", tone: .info)
    }

    var securitySessionSection: some View {
        FeatureSection(
            "Security and session",
            subtitle: "How Developer Tools unlocks and resets."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                SettingRow(
                    "Keep unlocked across app launches",
                    subtitle: "When off, Developer Tools locks automatically on quit and requires the PIN again."
                ) {
                    Toggle("", isOn: $developerMode.stayUnlockedAcrossLaunches)
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: Color.accentColor))
                        .pointerCursor()
                }
            }
        }
    }

    func diagnosticRow(
        _ label: String,
        value: String,
        monospaced: Bool = false,
        valueColor: Color = .secondary,
        allowWrap: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .toolboxFont(.callout.weight(.medium))
            Spacer(minLength: 12)
            Text(value)
                .toolboxFont(monospaced ? .caption.monospaced() : .caption)
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(allowWrap ? nil : 1)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: allowWrap)
                .textSelection(.enabled)
        }
    }

    func severityColor(_ severity: HealthCheckSeverity) -> Color {
        switch severity {
        case .pass: return .green
        case .warning: return .toolboxWarning
        case .fail: return .red
        }
    }

    func presetColor(_ preset: UpdateSimulationPreset) -> Color {
        switch preset {
        case .upToDate: return .green
        case .checking: return .blue
        case .updateAvailable: return .blue
        case .checkFailed: return .toolboxWarning
        case .neverChecked: return .secondary
        }
    }
}
