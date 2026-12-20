import SwiftUI

extension CallControlsSettingsView {
    // MARK: - Audio

    @ViewBuilder
    var audioTab: some View {
        let cfg = self.cfg

        VStack(alignment: .leading, spacing: 18) {
            if !cfg.preventBluetoothMicSwitch {
                ToolboxOffNotice(
                    title: Copy.headphonesOffTitle,
                    detail: Copy.headphonesOffDetail,
                    accentColor: module.accentColor
                ) {
                    configManager.config.callControls.preventBluetoothMicSwitch = true
                }
            }

            headphonesSection(cfg: cfg)

            ToolboxDisclosureCard(
                title: Copy.whyTitle,
                summary: Copy.whySummary,
                symbol: "questionmark.circle",
                accentColor: module.accentColor,
                isExpanded: $uiState.showWhy
            ) {
                Text(Copy.whyBody)
                    .toolboxFont(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Copy.whyApps)
                    .toolboxFont(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            outputsSection(favorites: Set(cfg.favoriteOutputUIDs))
            inputsSection
        }
    }

    // MARK: Headphones in stereo

    private func headphonesSection(cfg: CallControlsConfig) -> some View {
        let fallbacks = module.bluetoothMicFallbackOptions
        let disconnectedUID = BluetoothMicLockPolicy.disconnectedFallbackUID(
            cfg.bluetoothMicLockFallbackUID,
            available: fallbacks
        )

        return FeatureSection(Copy.headphonesTitle) {
            SettingRow(Copy.useInsteadTitle, subtitle: Copy.useInsteadSubtitle) {
                ToolboxDropdownMenu(
                    title: Summary.fallbackTitle(
                        uid: cfg.bluetoothMicLockFallbackUID,
                        available: fallbacks,
                        disconnectedUID: disconnectedUID
                    ),
                    symbolName: "mic",
                    accentColor: module.accentColor,
                    width: 230
                ) {
                    var items: [ToolboxMenuItem] = [
                        .action(
                            title: BluetoothMicLockPolicy.autoFallbackLabel,
                            isSelected: cfg.bluetoothMicLockFallbackUID == nil
                        ) {
                            configManager.config.callControls.bluetoothMicLockFallbackUID = nil
                        }
                    ]
                    if disconnectedUID != nil {
                        items.append(.action(title: Summary.disconnectedFallbackTitle, isSelected: true, isDisabled: true) {})
                    }
                    if !fallbacks.isEmpty {
                        items.append(.divider)
                    }
                    items += fallbacks.map { device -> ToolboxMenuItem in
                        .action(
                            title: "\(device.name) · \(device.transport.label)",
                            symbolName: device.transport.symbolName(isInput: true),
                            isSelected: cfg.bluetoothMicLockFallbackUID == device.uid
                        ) {
                            configManager.config.callControls.bluetoothMicLockFallbackUID = device.uid
                        }
                    }
                    return items
                }
            }

            if disconnectedUID != nil {
                warningLine(Summary.disconnectedWarning)
            }

            Divider()

            headphonesStatusRow(cfg: cfg)

            if cfg.preventBluetoothMicSwitch && !module.pinnedBluetoothMicAppNames.isEmpty {
                pinnedMicWarning
            }

            Divider()

            switchRow(
                Copy.headsetToastTitle,
                subtitle: Copy.headsetToastSubtitle,
                isOn: $configManager.config.callControls.showBluetoothMicLockToast
            )
        }
    }

    private func headphonesStatusRow(cfg: CallControlsConfig) -> some View {
        let bluetoothInputs = module.connectedBluetoothInputs
        let statusColor: Color = {
            guard cfg.preventBluetoothMicSwitch else { return .secondary }
            if module.isBluetoothMicBypassed { return .secondary }
            if !module.pinnedBluetoothMicAppNames.isEmpty || module.bluetoothMicLockState.isThrottled { return .yellow }
            if bluetoothInputs.isEmpty { return .secondary }
            return module.bluetoothMicLockState.resolvedFallbackName == nil ? .yellow : .green
        }()
        let title = bluetoothInputs.isEmpty ? "Status" : bluetoothInputs.map(\.name).joined(separator: ", ")

        return SettingRow(title, subtitle: module.bluetoothMicLockStatusText(in: cfg)) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)

                if module.isBluetoothMicBypassed {
                    Button {
                        module.restoreBluetoothMicLock()
                    } label: {
                        Label("Back to Stereo", systemImage: "waveform")
                    }
                    .buttonStyle(.toolboxSecondary)
                    .focusEffectDisabled()
                    .help("Close the headset mic and go back to stereo")
                    .pointerCursor()
                } else {
                    let hasHeadset = !bluetoothInputs.isEmpty
                    Button {
                        module.allowBluetoothMicUntilDisconnect()
                    } label: {
                        Label("Allow Headset Mic", systemImage: "mic.fill")
                    }
                    .buttonStyle(.toolboxSecondary)
                    .focusEffectDisabled()
                    .disabled(!hasHeadset)
                    .help(hasHeadset ? "Use the headset mic until it disconnects" : "No Bluetooth headset connected")
                    .pointerCursor(hasHeadset)
                }
            }
        }
    }

    /// Names the app that took the headset mic itself, the one case the guard can't win.
    private var pinnedMicWarning: some View {
        let apps = module.pinnedBluetoothMicAppNames
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .toolboxFont(.caption.weight(.semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .red))
            VStack(alignment: .leading, spacing: 2) {
                Text(Summary.pinnedWarningTitle(apps))
                    .toolboxFont(.caption.weight(.semibold))
                Text(Summary.pinnedWarningDetail(apps))
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    // MARK: Devices

    private func outputsSection(favorites: Set<String>) -> some View {
        let outputs = module.outputDevices
        return sectionWithAccessory("\(Copy.outputsTitle) (\(outputs.count))", subtitle: Copy.outputsSubtitle) {
            Button {
                module.refreshAudioDevices()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.toolboxSecondary)
            .focusEffectDisabled()
            .help("Read the audio devices again")
            .pointerCursor()
        } content: {
            deviceList(outputs, emptyText: "No output devices found.") { device in
                deviceRow(
                    device: device,
                    isInput: false,
                    isDefault: device.isDefaultOutput,
                    isFavorite: favorites.contains(device.uid),
                    onSelect: {
                        if !device.isDefaultOutput {
                            _ = module.selectOutputDevice(device)
                        }
                    },
                    onToggleFavorite: { module.toggleFavoriteOutput(device.uid) }
                )
            }
        }
    }

    private var inputsSection: some View {
        let inputs = module.inputDevices
        return FeatureSection("\(Copy.inputsTitle) (\(inputs.count))", subtitle: Copy.inputsSubtitle) {
            deviceList(inputs, emptyText: "No input devices found.") { device in
                deviceRow(
                    device: device,
                    isInput: true,
                    isDefault: device.isDefaultInput,
                    isFavorite: false,
                    onSelect: {
                        if !device.isDefaultInput {
                            _ = module.selectInputDevice(device)
                        }
                    },
                    onToggleFavorite: nil
                )
            }
        }
    }

    @ViewBuilder
    private func deviceList<Row: View>(
        _ devices: [AudioDeviceInfo],
        emptyText: String,
        @ViewBuilder row: @escaping (AudioDeviceInfo) -> Row
    ) -> some View {
        if devices.isEmpty {
            Text(emptyText)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 {
                        Divider()
                    }
                    row(device)
                }
            }
            .padding(.horizontal, -8)
        }
    }

    private func deviceRow(
        device: AudioDeviceInfo,
        isInput: Bool,
        isDefault: Bool,
        isFavorite: Bool,
        onSelect: @escaping () -> Void,
        onToggleFavorite: (() -> Void)?
    ) -> some View {
        let volumePct: Int? = (isInput ? device.inputVolumeScalar : device.outputVolumeScalar)
            .map { Int(($0 * 100).rounded()) }
        let isMuted = isInput ? device.isInputMuted : device.isOutputMuted
        let tint = module.accentColor
        let channels = isInput ? device.inputChannelCount : device.outputChannelCount
        let detail = [
            device.transport.label,
            "\(channels) ch",
            isMuted ? "Muted" : volumePct.map { "\($0)%" }
        ].compactMap { $0 }.joined(separator: " · ")

        return HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: device.transport.symbolName(isInput: isInput))
                        .toolboxFont(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isDefault ? ToolboxTheme.readableAccentText(for: tint) : .secondary)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(device.name)
                                .toolboxFont(.callout.weight(isDefault ? .semibold : .regular))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if isDefault {
                                StatusBadge(text: "In use", color: tint)
                            }
                        }
                        Text(detail)
                            .toolboxFont(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help(isDefault ? "In use now" : "Click to make this the default")
            .pointerCursor(!isDefault)

            if let onToggleFavorite {
                Button(action: onToggleFavorite) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .toolboxFont(.caption)
                        .foregroundStyle(isFavorite ? Color.yellow : Color.secondary.opacity(0.55))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 6)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(isFavorite ? "Remove from favorite outputs" : "Star to include when cycling outputs")
                .accessibilityLabel(isFavorite ? "Unstar \(device.name)" : "Star \(device.name)")
                .pointerCursor()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(isDefault ? tint.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .menuRowHover(cornerRadius: 6)
    }
}
