import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Top Panel

    @ViewBuilder
    var topEdgePanelTab: some View {
        let cfg = configManager.config.windowSnapper
        let panelCfg = cfg.topEdgePanel
        let normalizedSlots = TopEdgePanelConfig.normalizedSlots(panelCfg.slots)
        let selectedSlotIndex = min(max(0, uiState.selectedTopEdgeSlotIndex), TopEdgePanelConfig.slotCount - 1)
        let selectedSlotPreset = normalizedSlots[selectedSlotIndex]
        let selectedSlotName = topEdgeSlotDisplayName(selectedSlotIndex)

        if !panelCfg.enabled {
            WindowSnapperOffNotice(
                title: "Top Edge Panel is off",
                detail: "Turn it on to pick a layout by dragging a window to the top center.",
                accentColor: module.accentColor
            ) {
                configManager.config.windowSnapper.topEdgePanel.enabled = true
            }
        }

        FeatureSection(
            "Layouts",
            subtitle: "Click a slot, then choose its layout. Maximize stays in the middle."
        ) {
            topEdgeInteractiveStrip(
                normalizedSlots: normalizedSlots,
                selectedSlotIndex: selectedSlotIndex,
                style: cfg.overlayStyle
            )

            let slotStatus = HStack(spacing: 6) {
                Text(selectedSlotName)
                    .toolboxFont(.callout.weight(.semibold))
                Text(selectedSlotPreset?.label ?? "Hidden")
                    .toolboxFont(.callout)
                    .foregroundStyle(.secondary)
            }

            let canMoveLeft = selectedSlotIndex > 0
            let canMoveRight = selectedSlotIndex < TopEdgePanelConfig.slotCount - 1
            let isDefault = normalizedSlots == TopEdgePanelConfig.defaultSlots
            let slotActions = HStack(spacing: 6) {
                Button {
                    let target = selectedSlotIndex - 1
                    if configManager.config.windowSnapper.topEdgePanel.swapSlots(selectedSlotIndex, target) {
                        uiState.selectedTopEdgeSlotIndex = target
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .toolboxFont(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.toolboxSecondaryIcon)
                .controlSize(.small)
                .disabled(!canMoveLeft)
                .help("Move \(selectedSlotName) left")
                .pointerCursor(canMoveLeft)

                Button {
                    let target = selectedSlotIndex + 1
                    if configManager.config.windowSnapper.topEdgePanel.swapSlots(selectedSlotIndex, target) {
                        uiState.selectedTopEdgeSlotIndex = target
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .toolboxFont(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.toolboxSecondaryIcon)
                .controlSize(.small)
                .disabled(!canMoveRight)
                .help("Move \(selectedSlotName) right")
                .pointerCursor(canMoveRight)

                Button("Hide") {
                    _ = configManager.config.windowSnapper.topEdgePanel.assignOrSwapSlot(nil, at: selectedSlotIndex)
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(.small)
                .disabled(selectedSlotPreset == nil)
                .help(selectedSlotPreset == nil ? "\(selectedSlotName) is already hidden" : "Hide \(selectedSlotName) from the panel")
                .pointerCursor(selectedSlotPreset != nil)

                Button("Reset") {
                    configManager.config.windowSnapper.topEdgePanel.resetSlotsToDefault()
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(.small)
                .disabled(isDefault)
                .help(isDefault ? "Already using the default layouts" : "Restore the default layouts")
                .pointerCursor(!isDefault)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    slotStatus
                    Spacer(minLength: 4)
                    slotActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    slotStatus
                    slotActions
                }
            }

            Divider()

            ToolboxAdaptiveCardGrid(wideColumns: 6, narrowColumns: 3, wideMinWidth: 520, spacing: 8) {
                ForEach(DisplayPresetKind.topEdgeSlotTemplates) { preset in
                    let assignedIdx = panelCfg.slotIndex(for: preset)
                    let otherSlotLabel: String? = assignedIdx.flatMap { idx in
                        idx == selectedSlotIndex ? nil : topEdgeSlotDisplayName(idx)
                    }

                    LayoutPresetTile(
                        preset: preset,
                        isSelected: assignedIdx == selectedSlotIndex,
                        accentColor: module.accentColor,
                        caption: otherSlotLabel.map { "In \($0)" },
                        reservesCaptionLine: true,
                        helpText: otherSlotLabel.map { "\(preset.label): swap with \($0)" }
                            ?? "\(preset.label): put in \(selectedSlotName)"
                    ) {
                        _ = configManager.config.windowSnapper.topEdgePanel.assignOrSwapSlot(
                            preset,
                            at: selectedSlotIndex
                        )
                    }
                }
            }
        }

        FeatureSection(
            "App Cards",
            subtitle: "After a snap, fill the empty cells with your open windows."
        ) {
            SettingRow("Show app cards", subtitle: "Pick a window for each empty cell.") {
                settingsSwitch($configManager.config.windowSnapper.topEdgePanel.showAppCards)
            }

            Divider()

            let wantsThumbnails = panelCfg.showAppCards && panelCfg.showWindowThumbnails
            SettingRow(
                "Window previews",
                subtitle: screenOCR.screenRecordingGranted
                    ? "Show a live thumbnail on each card."
                    : "Needs Screen Recording. Without it, cards show app icons."
            ) {
                if wantsThumbnails && !screenOCR.screenRecordingGranted {
                    Button("Allow…") {
                        ScreenCapturePermission.openSystemSettings()
                    }
                    .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                    .controlSize(.small)
                    .help("Open Screen Recording settings")
                    .pointerCursor()
                }
                Toggle("", isOn: $configManager.config.windowSnapper.topEdgePanel.showWindowThumbnails)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .disabled(!panelCfg.showAppCards)
                    .pointerCursor(panelCfg.showAppCards)
            }
        }

        FeatureSection(
            "Trigger Area",
            subtitle: "Where the panel opens. Outside it, dragging to the top maximizes."
        ) {
            SettingRow("Distance", subtitle: "How far below the menu bar it opens.") {
                HStack(spacing: 6) {
                    ForEach([0, 12, 24, 44], id: \.self) { pts in
                        ToolboxPresetChip(
                            label: TopEdgePanelConfig.triggerDistanceLabel(for: Double(pts)),
                            isSelected: Int(round(panelCfg.triggerDistancePoints)) == pts,
                            accentColor: module.accentColor
                        ) {
                            configManager.config.windowSnapper.topEdgePanel.triggerDistancePoints = Double(pts)
                            module.flashTopEdgeTriggerZone(distancePoints: Double(pts))
                        }
                        .help(pts == 0 ? "Pointer must touch the menu bar" : "\(pts) pt below the menu bar")
                    }
                }
            }

            Divider()

            SettingRow("Width", subtitle: "How much of the top edge opens it.") {
                HStack(spacing: 6) {
                    ForEach(TopEdgeTriggerWidth.allCases) { widthChoice in
                        ToolboxPresetChip(
                            label: widthChoice.label,
                            isSelected: panelCfg.triggerWidth == widthChoice,
                            accentColor: module.accentColor
                        ) {
                            configManager.config.windowSnapper.topEdgePanel.triggerWidth = widthChoice
                            module.flashTopEdgeTriggerZone(
                                distancePoints: panelCfg.triggerDistancePoints,
                                triggerWidth: widthChoice
                            )
                        }
                        .help(topEdgeTriggerWidthHelp(widthChoice))
                    }
                }
            }
        }
    }

    func topEdgeInteractiveStrip(
        normalizedSlots: [DisplayPresetKind?],
        selectedSlotIndex: Int,
        style: OverlayStyleConfig
    ) -> some View {
        let tint = style.tintColor.swatchColor
        let stroke = style.tintColor.readableStrokeColor

        let pill = HStack(alignment: .top, spacing: 7) {
            ForEach(0..<3, id: \.self) { idx in
                topEdgeStripTile(idx: idx, normalizedSlots: normalizedSlots, selectedSlotIndex: selectedSlotIndex)
            }

            Capsule()
                .fill(Color.white.opacity(0.20))
                .frame(width: 1, height: 34)
                .padding(.top, 4)
                .padding(.horizontal, 2)

            VStack(spacing: 4) {
                TopEdgePickerSlotTile(
                    kind: .maximize,
                    isActive: true,
                    tint: tint,
                    strokeColor: stroke
                )
                .frame(width: 50, height: 42)
                .help("Maximize (always in the middle)")

                Text("Max")
                    .toolboxFont(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.70))
            }

            Capsule()
                .fill(Color.white.opacity(0.20))
                .frame(width: 1, height: 34)
                .padding(.top, 4)
                .padding(.horizontal, 2)

            ForEach(3..<6, id: \.self) { idx in
                topEdgeStripTile(idx: idx, normalizedSlots: normalizedSlots, selectedSlotIndex: selectedSlotIndex)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Color.black.opacity(0.36), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )

        return ViewThatFits(in: .horizontal) {
            HStack {
                Spacer(minLength: 0)
                pill
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                pill
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    func topEdgeStripTile(
        idx: Int,
        normalizedSlots: [DisplayPresetKind?],
        selectedSlotIndex: Int
    ) -> some View {
        TopEdgeStripEditableTile(
            slotTitle: topEdgeSlotDisplayName(idx),
            preset: normalizedSlots[idx],
            isSelected: selectedSlotIndex == idx,
            accentColor: module.accentColor,
            readableAccent: readableAccent,
            onSelect: {
                uiState.selectedTopEdgeSlotIndex = idx
            },
            onClear: {
                uiState.selectedTopEdgeSlotIndex = idx
                _ = configManager.config.windowSnapper.topEdgePanel.assignOrSwapSlot(nil, at: idx)
            }
        )
    }

    func topEdgeTriggerWidthHelp(_ widthChoice: TopEdgeTriggerWidth) -> String {
        switch widthChoice {
        case .compact: return "A small area around the middle"
        case .matchPanel: return "As wide as the panel"
        case .wide: return "Most of the top edge"
        }
    }

    func topEdgeSlotDisplayName(_ index: Int) -> String {
        if index < 3 {
            return "Left \(index + 1)"
        }
        return "Right \(index - 2)"
    }

    // MARK: - Zones

    var selectedDisplay: ConnectedDisplay? {
        displayRegistry.connectedDisplays.first { $0.displayID == uiState.selectedDisplayID }
            ?? displayRegistry.mainDisplay()
            ?? displayRegistry.connectedDisplays.first
    }

    @ViewBuilder
    var zonesTab: some View {
        let cfg = configManager.config.windowSnapper
        let gridModifier = cfg.drag.gridModifier

        if gridModifier == .none {
            WindowSnapperOffNotice(
                title: "Zone grid is off",
                detail: "Turn it on to drop windows into these zones while holding \(uiState.lastGridModifier.label).",
                accentColor: module.accentColor
            ) {
                configManager.config.windowSnapper.drag.gridModifier = uiState.lastGridModifier
            }
        }

        if let display = selectedDisplay {
            let currentLayout = DisplayRegistry.layout(
                for: display.signature,
                in: cfg.displayLayouts
            ) ?? DisplayLayoutConfig(display: display.signature)
            let resolvedZones = SnapGeometry.resolveZones(
                layout: currentLayout,
                usableAXRect: display.usableAX,
                primaryScreenHeight: display.primaryScreenHeight,
                gaps: cfg.gaps
            )

            FeatureSection("Layout", subtitle: "Choose how each display is divided into zones.") {
                SettingRow(
                    "Hold while dragging",
                    subtitle: gridModifier == .none
                        ? "The zone grid is off."
                        : "Hold \(gridModifier.label) as you drag a window to show your zones."
                ) {
                    gridModifierPicker
                }

                Divider()

                if displayRegistry.connectedDisplays.count > 1 {
                    displayPicker(selected: display)
                }

                zonesHeaderRow(display: display, currentLayout: currentLayout)

                displayLayoutPreviewCanvas(display: display, resolvedZones: resolvedZones)

                Divider()

                ToolboxAdaptiveCardGrid(wideColumns: 7, narrowColumns: 4, wideMinWidth: 540, spacing: 8) {
                    ForEach(DisplayPresetKind.builtInTemplates) { preset in
                        LayoutPresetTile(
                            preset: preset,
                            isSelected: currentLayout.presetID == preset.rawValue,
                            accentColor: module.accentColor,
                            helpText: "\(preset.label) · \(preset.zoneCount) zone\(preset.zoneCount == 1 ? "" : "s")"
                        ) {
                            var updated = currentLayout
                            updated.presetID = preset.rawValue
                            updated.division = preset.defaultDivision
                            module.saveDisplayLayout(updated)
                        }
                    }
                }
            }

            if !currentLayout.customZones.isEmpty {
                FeatureSection(
                    "Custom Zones",
                    subtitle: "Zones you drew on screen. Give each one a shortcut if you like."
                ) {
                    ForEach(currentLayout.customZones.indices, id: \.self) { idx in
                        if idx > 0 {
                            Divider()
                        }
                        customZoneCardRow(currentLayout: currentLayout, index: idx)
                    }
                }
            }
        }
    }

    func displayPicker(selected display: ConnectedDisplay) -> some View {
        let displays = displayRegistry.connectedDisplays
        let selection = Binding<CGDirectDisplayID>(
            get: { display.displayID },
            set: { uiState.selectedDisplayID = $0 }
        )
        let nameFor: (CGDirectDisplayID) -> String = { id in
            displays.first { $0.displayID == id }?.signature.localizedName ?? "Display"
        }
        let symbolFor: (CGDirectDisplayID) -> String? = { id in
            (displays.first { $0.displayID == id }?.isMain ?? false) ? "laptopcomputer" : "display"
        }

        return ViewThatFits(in: .horizontal) {
            ToolboxSegmentedControl(
                options: displays.map(\.displayID),
                selection: selection,
                accentColor: module.accentColor,
                isFullWidth: true,
                label: nameFor,
                symbol: symbolFor
            )

            ToolboxDropdownMenu(
                title: display.signature.localizedName,
                symbolName: display.isMain ? "laptopcomputer" : "display",
                accentColor: module.accentColor,
                width: 240
            ) {
                displays.map { candidate in
                    ToolboxMenuItem.action(
                        title: candidate.signature.localizedName,
                        symbolName: candidate.isMain ? "laptopcomputer" : "display",
                        isSelected: candidate.displayID == display.displayID
                    ) {
                        uiState.selectedDisplayID = candidate.displayID
                    }
                }
            }
        }
    }

    func zonesHeaderRow(display: ConnectedDisplay, currentLayout: DisplayLayoutConfig) -> some View {
        let title = HStack(spacing: 6) {
            Text(currentLayout.presetKind.label)
                .toolboxFont(.callout.weight(.semibold))
            if currentLayout.hasCustomDividerProportions {
                StatusBadge(text: "Adjusted", color: module.accentColor)
            }
        }

        let actions = HStack(spacing: 8) {
            if currentLayout.hasCustomDividerProportions {
                Button {
                    var updated = currentLayout
                    updated.division = currentLayout.presetKind.defaultDivision
                    module.saveDisplayLayout(updated)
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(.regular)
                .help("Put the dividers back to \(currentLayout.presetKind.label) defaults")
                .pointerCursor()
            }

            Button {
                module.previewDisplayZones(duration: 3.0)
            } label: {
                Label("Preview", systemImage: "eye")
            }
            .buttonStyle(.toolboxSecondary)
            .controlSize(.regular)
            .help("Show these zones on screen for 3 seconds")
            .pointerCursor()

            Button {
                module.beginOnScreenLayoutEditor(for: display)
            } label: {
                Label("Adjust on Screen", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.toolboxProminent)
            .controlSize(.regular)
            .help("Drag the dividers or draw your own zones on \(display.signature.localizedName)")
            .pointerCursor()
        }

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                title
                Spacer(minLength: 8)
                actions
            }
            VStack(alignment: .leading, spacing: 10) {
                title
                actions
            }
        }
    }

    func displayLayoutPreviewCanvas(display: ConnectedDisplay, resolvedZones: [ResolvedZone]) -> some View {
        let aspect = max(0.8, display.usableAX.width / max(1, display.usableAX.height))
        let canvasHeight = min(190.0, max(130.0, 320.0 / aspect))

        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Color.white.opacity(0.28)).frame(width: 5, height: 5)
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.22)).frame(width: 24, height: 4)
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.14)).frame(width: 18, height: 4)
                Spacer()
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.22)).frame(width: 32, height: 4)
            }
            .padding(.horizontal, 10)
            .frame(height: 16)
            .background(Color.black.opacity(0.32))

            GeometryReader { geo in
                let canvasW = geo.size.width
                let canvasH = geo.size.height
                ZStack(alignment: .topLeading) {
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0))

                    ForEach(resolvedZones) { zone in
                        let nx = (zone.frameInAX.minX - display.usableAX.minX) / max(1, display.usableAX.width)
                        let ny = (zone.frameInAX.minY - display.usableAX.minY) / max(1, display.usableAX.height)
                        let nw = zone.frameInAX.width / max(1, display.usableAX.width)
                        let nh = zone.frameInAX.height / max(1, display.usableAX.height)
                        let isCustom = zone.gridCoord == nil
                        let style = configManager.config.windowSnapper.overlayStyle
                        let tint: Color = isCustom ? .teal : style.tintColor.swatchColor
                        let strokeColor: Color = isCustom
                            ? ToolboxTheme.readableAccentText(for: .teal)
                            : style.tintColor.readableStrokeColor
                        let fillOpacity = isCustom ? 0.20 : max(0.10, style.fillOpacity)
                        let badgeForeground: Color = (!isCustom && style.tintColor == .neutral) ? .black : .white

                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(tint.opacity(fillOpacity))
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(strokeColor.opacity(0.84), lineWidth: 1.25)

                            VStack(spacing: 3) {
                                HStack(spacing: 5) {
                                    Text("\(zone.badgeNumber)")
                                        .toolboxFont(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundStyle(badgeForeground)
                                        .frame(width: 17, height: 17)
                                        .background(tint.opacity(0.85), in: Circle())
                                    Text(zone.name)
                                        .toolboxFont(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                Text("\(Int(round(zone.frameInAX.width))) × \(Int(round(zone.frameInAX.height)))")
                                    .toolboxFont(.caption2.monospacedDigit())
                                    .foregroundStyle(Color.white.opacity(0.75))
                                if !zone.shortcut.isEmpty {
                                    ShortcutPill(shortcut: zone.shortcut)
                                }
                            }
                            .padding(5)
                        }
                        .frame(width: max(22, nw * canvasW), height: max(22, nh * canvasH))
                        .offset(x: nx * canvasW, y: ny * canvasH)
                    }
                }
            }
            .frame(height: canvasHeight)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
        )
    }

    func customZoneCardRow(currentLayout: DisplayLayoutConfig, index idx: Int) -> some View {
        let zone = currentLayout.customZones[idx]
        return HStack(spacing: 10) {
            Text("C\(idx + 1)")
                .toolboxFont(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.teal.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))

            ToolboxTextField(
                placeholder: "Zone Name",
                text: Binding(
                    get: { currentLayout.customZones[idx].name },
                    set: { newName in
                        var updated = currentLayout
                        updated.customZones[idx].name = newName
                        module.saveDisplayLayout(updated)
                    }
                ),
                accentColor: module.accentColor
            )
            .frame(width: 165)
            .help("\(Int(round(zone.normalizedRect.width * 100)))% × \(Int(round(zone.normalizedRect.height * 100)))% of the screen")

            Spacer(minLength: 8)

            ShortcutRecorderView(
                shortcut: zone.shortcut,
                sourceID: "window_snapper.zone.\(currentLayout.id).\(zone.id)",
                registrationKey: "window_snapper.zone.\(currentLayout.id).\(zone.id)",
                accentColor: module.accentColor,
                prefersCompactLayout: true
            ) { newShortcut in
                var updated = currentLayout
                updated.customZones[idx].shortcut = newShortcut
                module.saveDisplayLayout(updated)
            }

            Button {
                var updated = currentLayout
                updated.customZones.remove(at: idx)
                module.saveDisplayLayout(updated)
            } label: {
                Image(systemName: "trash")
                    .toolboxFont(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.toolboxDestructiveIcon)
            .controlSize(.regular)
            .help("Delete this zone")
            .pointerCursor()
        }
    }
}
