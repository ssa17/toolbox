import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Tab 2: Top Edge Panel

    @ViewBuilder
    var topEdgePanelTab: some View {
        let cfg = configManager.config.windowSnapper
        let panelCfg = cfg.topEdgePanel
        let normalizedSlots = TopEdgePanelConfig.normalizedSlots(panelCfg.slots)
        let activeTemplateCount = normalizedSlots.compactMap { $0 }.count

        FeatureSection(
            "Top Edge Panel",
            subtitle: "Drag a window near the top center and hover any mini-cell right inside a template on the panel to preview and snap on release. Dragging against the top edge outside the strip always maximizes."
        ) {
            SettingRow(
                "Enable Top Edge Panel",
                subtitle: "Slide down the centered template picker strip when dragging a window toward the top center of the screen."
            ) {
                Toggle("", isOn: $configManager.config.windowSnapper.topEdgePanel.enabled)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Top-edge trigger distance",
                subtitle: "How close the pointer must get below the menu bar to reveal the Top Edge Panel."
            ) {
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
                        .help(pts == 0 ? "0 pt (Requires touching menu bar)" : "\(pts) pt drop-down distance")
                    }
                }
            }

            Divider()

            SettingRow(
                "Top-edge trigger width",
                subtitle: "Horizontal span along the top edge that reveals the panel; outside this span drags straight to Maximize."
            ) {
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

        let selectedSlotIndex = min(max(0, uiState.selectedTopEdgeSlotIndex), TopEdgePanelConfig.slotCount - 1)
        let selectedSlotPreset = normalizedSlots[selectedSlotIndex]
        let selectedSlotName = topEdgeSlotDisplayName(selectedSlotIndex)
        let readableAccent = ToolboxTheme.readableAccentText(for: module.accentColor)

        FeatureSection(
            "Template Slots",
            subtitle: "Select a slot in the strip below, then click any layout card to assign or swap it. Maximize stays centered."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                topEdgeInteractiveStrip(
                    normalizedSlots: normalizedSlots,
                    selectedSlotIndex: selectedSlotIndex,
                    style: cfg.overlayStyle
                )

                let slotStatusGroup = HStack(spacing: 8) {
                    StatusBadge(
                        text: selectedSlotPreset.map { "\(selectedSlotName) · \($0.label)" } ?? "\(selectedSlotName) · Hidden",
                        color: module.accentColor
                    )
                    StatusBadge(
                        text: "\(activeTemplateCount) / 6 + Maximize",
                        color: .secondary
                    )
                }

                let canMoveLeft = selectedSlotIndex > 0
                let canMoveRight = selectedSlotIndex < TopEdgePanelConfig.slotCount - 1
                let slotActionButtons = HStack(spacing: 6) {
                    Button {
                        let target = selectedSlotIndex - 1
                        if configManager.config.windowSnapper.topEdgePanel.swapSlots(selectedSlotIndex, target) {
                            uiState.selectedTopEdgeSlotIndex = target
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .toolboxFont(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!canMoveLeft)
                    .help("Swap \(selectedSlotName) left")
                    .pointerCursor(canMoveLeft)

                    Button {
                        let target = selectedSlotIndex + 1
                        if configManager.config.windowSnapper.topEdgePanel.swapSlots(selectedSlotIndex, target) {
                            uiState.selectedTopEdgeSlotIndex = target
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .toolboxFont(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!canMoveRight)
                    .help("Swap \(selectedSlotName) right")
                    .pointerCursor(canMoveRight)

                    if selectedSlotPreset != nil {
                        Button("Hide Slot") {
                            _ = configManager.config.windowSnapper.topEdgePanel.assignOrSwapSlot(nil, at: selectedSlotIndex)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointerCursor()
                    }

                    Button("Reset Defaults") {
                        configManager.config.windowSnapper.topEdgePanel.resetSlotsToDefault()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(normalizedSlots == TopEdgePanelConfig.defaultSlots)
                    .pointerCursor(normalizedSlots != TopEdgePanelConfig.defaultSlots)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        slotStatusGroup
                        Spacer(minLength: 4)
                        slotActionButtons
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        slotStatusGroup
                        slotActionButtons
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Choose a layout for \(selectedSlotName) — clicking a template already in another slot swaps them")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)

                ToolboxAdaptiveCardGrid(wideColumns: 4, narrowColumns: 2, wideMinWidth: 500, spacing: 8) {
                    ForEach(DisplayPresetKind.topEdgeSlotTemplates) { preset in
                        let assignedIdx = panelCfg.slotIndex(for: preset)
                        let isAssignedToSelected = assignedIdx == selectedSlotIndex
                        let otherSlotLabel: String? = assignedIdx.flatMap { idx in
                            idx == selectedSlotIndex ? nil : topEdgeSlotDisplayName(idx)
                        }

                        TopEdgeSlotTemplateCard(
                            preset: preset,
                            accentColor: module.accentColor,
                            readableAccent: readableAccent,
                            isAssignedToSelectedSlot: isAssignedToSelected,
                            otherSlotLabel: otherSlotLabel
                        ) {
                            _ = configManager.config.windowSnapper.topEdgePanel.assignOrSwapSlot(
                                preset,
                                at: selectedSlotIndex
                            )
                        }
                    }
                }
            }
        }

        FeatureSection(
            "App Cards & Glass Panes",
            subtitle: "After snapping into a template cell, empty remaining cells open as frosted glass panes on that display (cells already filled stay undisturbed). Cards always appear inside one active pane at a time."
        ) {
            SettingRow(
                "Enable app cards",
                subtitle: "Open frosted glass panes with open window cards (including extra windows of the same app) to fill remaining empty cells."
            ) {
                Toggle("", isOn: $configManager.config.windowSnapper.topEdgePanel.showAppCards)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Window thumbnail previews",
                subtitle: "Show live previews of each app's current open window on cards. Best-effort with Screen Recording access; falls back to app icon and name."
            ) {
                Toggle("", isOn: $configManager.config.windowSnapper.topEdgePanel.showWindowThumbnails)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .disabled(!panelCfg.showAppCards)
                    .pointerCursor(panelCfg.showAppCards)
            }

            if panelCfg.showAppCards && panelCfg.showWindowThumbnails {
                Divider()

                SettingRow(
                    "Screen Recording access",
                    subtitle: screenOCR.screenRecordingGranted
                        ? "Live window thumbnail previews are enabled for app cards."
                        : "Optional — without Screen Recording permission, cards seamlessly show app icon and name."
                ) {
                    HStack(spacing: 8) {
                        StatusBadge(
                            text: screenOCR.screenRecordingGranted ? "Granted" : "Icon & Name Fallback",
                            color: screenOCR.screenRecordingGranted ? .green : .secondary
                        )
                        if !screenOCR.screenRecordingGranted {
                            Button("Screen Recording Settings…") {
                                ScreenCapturePermission.openSystemSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointerCursor()
                        }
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
        let readableAccent = ToolboxTheme.readableAccentText(for: module.accentColor)

        let pill = HStack(alignment: .top, spacing: 7) {
            ForEach(0..<3, id: \.self) { idx in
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
                .help("Maximize (Fixed Center)")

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

    func topEdgeTriggerWidthHelp(_ widthChoice: TopEdgeTriggerWidth) -> String {
        switch widthChoice {
        case .compact: return "Focused center strip around Maximize"
        case .matchPanel: return "Matches the visible template strip width"
        case .wide: return "Covers most of the top edge between corners"
        }
    }

    func topEdgeSlotDisplayName(_ index: Int) -> String {
        if index < 3 {
            return "Left \(index + 1)"
        }
        return "Right \(index - 2)"
    }

    // MARK: - Tab 3: Display Zones (Drag-to-Snap Grid per Display)

    var selectedDisplay: ConnectedDisplay? {
        displayRegistry.connectedDisplays.first { $0.displayID == uiState.selectedDisplayID }
            ?? displayRegistry.mainDisplay()
            ?? displayRegistry.connectedDisplays.first
    }

    @ViewBuilder
    var zonesAndDisplaysTab: some View {
        let cfg = configManager.config.windowSnapper

        if displayRegistry.connectedDisplays.count > 1 {
            FeatureSection(
                "Connected Displays",
                subtitle: "Choose a physical monitor to configure its drag-to-snap zone grid."
            ) {
                ToolboxAdaptiveCardGrid(
                    wideColumns: 2,
                    narrowColumns: 1,
                    wideMinWidth: 500,
                    spacing: 10
                ) {
                    ForEach(displayRegistry.connectedDisplays) { display in
                        connectedDisplayCard(display)
                    }
                }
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
            let gridSectionSubtitle: String = {
                if cfg.drag.gridModifier == .none {
                    return "Full-grid overlay is currently Off. Choose a reveal key below to show these zones while dragging a window."
                }
                return "Hold \(cfg.drag.gridModifier.label) while dragging any window to show this grid on \(display.signature.localizedName). Hover near a divider seam to span adjacent zones."
            }()
            let activeLayoutBadgeText = currentLayout.hasCustomDividerProportions
                ? "\(currentLayout.presetKind.label) · Adjusted"
                : currentLayout.presetKind.label

            FeatureSection(
                "Drag-to-Snap Grid",
                subtitle: gridSectionSubtitle
            ) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(display.signature.localizedName)
                                    .toolboxFont(.callout.weight(.semibold))
                                StatusBadge(text: activeLayoutBadgeText, color: module.accentColor)
                                StatusBadge(text: "\(resolvedZones.count) zones", color: .secondary)
                            }
                            Text("Usable \(Int(display.usableAX.width)) × \(Int(display.usableAX.height)) pt")
                                .toolboxFont(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        if currentLayout.hasCustomDividerProportions {
                            Button("Reset") {
                                var updated = currentLayout
                                updated.division = currentLayout.presetKind.defaultDivision
                                module.saveDisplayLayout(updated)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .help("Reset dividers to \(currentLayout.presetKind.label) defaults")
                            .pointerCursor()
                        }

                        Button("Preview (3s)") {
                            module.previewDisplayZones(duration: 3.0)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .pointerCursor()

                        Button("Adjust Dividers on Screen") {
                            module.beginOnScreenLayoutEditor(for: display)
                        }
                        .buttonStyle(.toolboxProminent)
                        .controlSize(.regular)
                        .pointerCursor()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(display.signature.localizedName)
                                .toolboxFont(.callout.weight(.semibold))
                            HStack(spacing: 6) {
                                StatusBadge(text: activeLayoutBadgeText, color: module.accentColor)
                                StatusBadge(text: "\(resolvedZones.count) zones", color: .secondary)
                            }
                            Text("Usable \(Int(display.usableAX.width)) × \(Int(display.usableAX.height)) pt")
                                .toolboxFont(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            if currentLayout.hasCustomDividerProportions {
                                Button("Reset") {
                                    var updated = currentLayout
                                    updated.division = currentLayout.presetKind.defaultDivision
                                    module.saveDisplayLayout(updated)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .help("Reset dividers to \(currentLayout.presetKind.label) defaults")
                                .pointerCursor()
                            }

                            Button("Preview (3s)") {
                                module.previewDisplayZones(duration: 3.0)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .pointerCursor()

                            Button("Adjust Dividers on Screen") {
                                module.beginOnScreenLayoutEditor(for: display)
                            }
                            .buttonStyle(.toolboxProminent)
                            .controlSize(.regular)
                            .pointerCursor()
                        }
                    }
                }

                Divider()

                displayLayoutPreviewCanvas(display: display, resolvedZones: resolvedZones)
            }

            FeatureSection(
                "Drag Controls",
                subtitle: "Choose which modifier key reveals your Display Zones grid while dragging."
            ) {
                displayZonesTriggerRow(cfg: cfg)
            }

            FeatureSection(
                "Tile Spacing",
                subtitle: "Set outer desktop margins and gaps between snapped windows across all snapping modes and profiles."
            ) {
                spacingAndOutlinePreviewBanner(cfg: cfg)
            }

            FeatureSection(
                "Grid Templates",
                subtitle: "Choose the snap grid for \(display.signature.localizedName). Single-row column layouts also shape Left and Right edge pulls."
            ) {
                templateGroupBlock(
                    title: "1 & 2 Zones",
                    presets: [.maximized, .halves, .asymmetric, .asymmetricRight, .verticalStack2],
                    selectedPresetID: currentLayout.presetID
                ) { preset in
                    var updated = currentLayout
                    updated.presetID = preset.rawValue
                    updated.division = preset.defaultDivision
                    module.saveDisplayLayout(updated)
                }

                Divider()

                templateGroupBlock(
                    title: "3 Zones",
                    presets: [.leftMainRightStack, .leftStackRightMain, .thirds, .ultrawideFocus, .verticalStack3],
                    selectedPresetID: currentLayout.presetID
                ) { preset in
                    var updated = currentLayout
                    updated.presetID = preset.rawValue
                    updated.division = preset.defaultDivision
                    module.saveDisplayLayout(updated)
                }

                Divider()

                templateGroupBlock(
                    title: "4 & 6 Zones",
                    presets: [.quarters, .fourColumns, .sixths],
                    selectedPresetID: currentLayout.presetID
                ) { preset in
                    var updated = currentLayout
                    updated.presetID = preset.rawValue
                    updated.division = preset.defaultDivision
                    module.saveDisplayLayout(updated)
                }
            }

            if !currentLayout.customZones.isEmpty {
                FeatureSection(
                    "Drawn Custom Zones",
                    subtitle: "Extra zones drawn in the 1:1 on-screen editor for \(display.signature.localizedName). Available in the drag grid and via optional direct shortcuts."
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

    func templateGroupBlock(
        title: String,
        presets: [DisplayPresetKind],
        selectedPresetID: String,
        onSelect: @escaping (DisplayPresetKind) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .toolboxFont(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ToolboxAdaptiveCardGrid(wideColumns: 4, narrowColumns: 2, wideMinWidth: 520, spacing: 10) {
                ForEach(presets) { preset in
                    TemplateDiagramCard(
                        preset: preset,
                        accentColor: module.accentColor,
                        isSelected: selectedPresetID == preset.rawValue
                    ) {
                        onSelect(preset)
                    }
                }
            }
        }
    }

    func connectedDisplayCard(_ display: ConnectedDisplay) -> some View {
        let isSelected = display.displayID == selectedDisplay?.displayID
        let layout = DisplayRegistry.layout(
            for: display.signature,
            in: configManager.config.windowSnapper.displayLayouts
        )
        let presetName = layout?.presetKind.label ?? DisplayPresetKind.halves.label
        let readableAccent = ToolboxTheme.readableAccentText(for: module.accentColor)

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                uiState.selectedDisplayID = display.displayID
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill((isSelected ? module.accentColor : Color.primary).opacity(isSelected ? 0.22 : 0.08))
                            .frame(width: 34, height: 34)
                        Image(systemName: display.isMain ? "laptopcomputer" : "display")
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(isSelected ? readableAccent : .secondary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(display.signature.localizedName)
                                .toolboxFont(.callout.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if display.isMain {
                                StatusBadge(text: "Main", color: .indigo)
                            }
                        }
                        Text("\(presetName) · \(Int(display.frameAX.width)) × \(Int(display.frameAX.height))")
                            .toolboxFont(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .toolboxFont(.system(size: 15, weight: .semibold))
                            .foregroundStyle(readableAccent)
                    } else {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.22), lineWidth: 1.25)
                            .frame(width: 15, height: 15)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .pointerCursor()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? module.accentColor.opacity(0.09) : Color.primary.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isSelected ? readableAccent.opacity(0.58) : Color.primary.opacity(0.09),
                    lineWidth: isSelected ? 1.25 : 1
                )
        )
    }

    func displayLayoutPreviewCanvas(display: ConnectedDisplay, resolvedZones: [ResolvedZone]) -> some View {
        let aspect = max(0.8, display.usableAX.width / max(1, display.usableAX.height))
        let canvasHeight = min(210.0, max(135.0, 340.0 / aspect))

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

    func displayZonesTriggerRow(cfg: WindowSnapperConfig) -> some View {
        let gridMod = cfg.drag.gridModifier
        let subtitle: String = {
            if gridMod == .none {
                return "Currently turned off. Pick a key to reveal this grid while dragging a window."
            }
            return "Hold \(gridMod.label) while dragging a window to reveal these zones. Left & Right edge pulls also snap to outer columns on single-row grids."
        }()
        return SettingRow("Reveal grid while dragging", subtitle: subtitle) {
            HStack(spacing: 8) {
                if gridMod == .none {
                    StatusBadge(text: "Off", color: .orange)
                }
                Picker("", selection: $configManager.config.windowSnapper.drag.gridModifier) {
                    ForEach(DragModifierChoice.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
                .labelsHidden()
                .frame(width: 152)
                .pointerCursor()
            }
        }
    }

    func customZoneCardRow(currentLayout: DisplayLayoutConfig, index idx: Int) -> some View {
        let zone = currentLayout.customZones[idx]
        return HStack(spacing: 10) {
            Text("C\(idx + 1)")
                .toolboxFont(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.teal.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                TextField("Zone Name", text: Binding(
                    get: { currentLayout.customZones[idx].name },
                    set: { newName in
                        var updated = currentLayout
                        updated.customZones[idx].name = newName
                        module.saveDisplayLayout(updated)
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)

                Text("\(Int(round(zone.normalizedRect.x * 100)))%, \(Int(round(zone.normalizedRect.y * 100)))% · \(Int(round(zone.normalizedRect.width * 100)))% × \(Int(round(zone.normalizedRect.height * 100)))%")
                    .toolboxFont(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            ShortcutRecorderView(
                shortcut: zone.shortcut,
                sourceID: "window_snapper.zone.\(currentLayout.id).\(zone.id)",
                registrationKey: "window_snapper.zone.\(currentLayout.id).\(zone.id)",
                accentColor: module.accentColor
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
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .red))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .pointerCursor()
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

}
