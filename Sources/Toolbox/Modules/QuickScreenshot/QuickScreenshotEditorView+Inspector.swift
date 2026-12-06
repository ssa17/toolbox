import AppKit
import SwiftUI

extension QuickScreenshotEditorView {
    // MARK: - Contextual Inspector Bar

    var contextualInspectorBar: some View {
        let selectedAnnotation = session.selectedAnnotationID.flatMap { id in
            session.annotations.first(where: { $0.id == id })
        }

        return HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if uiState.isInspectingBeautify {
                        beautifyInspectorContent
                    } else if let selected = selectedAnnotation {
                        inspectorContent(forKind: selected.kind, selectedItem: selected)
                    } else {
                        inspectorContent(forTool: session.activeTool)
                    }
                }
            }

            Spacer(minLength: 4)

            if !uiState.isInspectingBeautify, selectedAnnotation != nil {
                selectionActionsCluster
            }

            if !configManager.config.quickScreenshot.rememberLastToolSettings,
               selectedAnnotation == nil,
               session.activeTool != .select {
                Button {
                    saveCurrentToolAsDefault()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: uiState.savedDefaultBadge ? "checkmark" : "pin")
                            .toolboxFont(.caption2.weight(.semibold))
                        Text(uiState.savedDefaultBadge ? "Saved" : "Set Default")
                            .toolboxFont(.caption2.weight(.medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Save this tool's current style as your default")
                .pointerCursor()
            }
        }
    }

    @ViewBuilder
    func inspectorContent(forTool tool: ScreenshotTool) -> some View {
        switch tool {
        case .select:
            HStack(spacing: 10) {
                Text("Click an item to edit · Drag canvas to pan · ⌘D duplicate · Arrows nudge")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !session.annotations.isEmpty {
                    Button("Clear All") {
                        session.clearAllAnnotations()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .pointerCursor()
                }
            }
        case .arrow:
            arrowInspector(
                color: session.toolPresets.arrow.color,
                strokeWidth: session.toolPresets.arrow.strokeWidth,
                arrowStyle: session.toolPresets.arrow.style,
                dashStyle: session.toolPresets.arrow.dashStyle
            )
        case .rectangle:
            shapeInspector(
                isRectangle: true,
                color: session.toolPresets.rectangle.color,
                strokeWidth: session.toolPresets.rectangle.strokeWidth,
                fillStyle: session.toolPresets.rectangle.fillStyle,
                cornerRadius: session.toolPresets.rectangle.cornerRadius,
                dashStyle: session.toolPresets.rectangle.dashStyle
            )
        case .ellipse:
            shapeInspector(
                isRectangle: false,
                color: session.toolPresets.ellipse.color,
                strokeWidth: session.toolPresets.ellipse.strokeWidth,
                fillStyle: session.toolPresets.ellipse.fillStyle,
                cornerRadius: .rounded,
                dashStyle: session.toolPresets.ellipse.dashStyle
            )
        case .highlighter:
            highlighterInspector(
                color: session.toolPresets.highlighter.color,
                strokeWidth: session.toolPresets.highlighter.strokeWidth,
                mode: session.toolPresets.highlighter.mode,
                opacity: session.toolPresets.highlighter.opacity,
                showModePicker: true
            )
            case .text:
            textInspector(
                color: session.toolPresets.text.color,
                fontSize: session.toolPresets.text.fontSize,
                backgroundStyle: session.toolPresets.text.backgroundStyle,
                weightStyle: session.toolPresets.text.weightStyle,
                cornerRadius: session.toolPresets.text.cornerRadius
            )
        case .step:
            stepInspector(
                color: session.toolPresets.step.color,
                size: session.toolPresets.step.size,
                style: session.toolPresets.step.style,
                showNextCounter: true
            )
        case .redact:
            redactInspector(
                style: session.toolPresets.redact.style,
                strength: session.toolPresets.redact.strength,
                solidColor: session.toolPresets.redact.solidColor
            )
        case .crop:
            cropInspector
        }
    }

    @ViewBuilder
    func inspectorContent(forKind kind: AnnotationKind, selectedItem: AnnotationItem) -> some View {
        switch kind {
        case .arrow:
            arrowInspector(
                color: selectedItem.color,
                strokeWidth: selectedItem.strokeWidth,
                arrowStyle: selectedItem.arrowStyle,
                dashStyle: selectedItem.dashStyle
            )
        case .rectangle:
            shapeInspector(
                isRectangle: true,
                color: selectedItem.color,
                strokeWidth: selectedItem.strokeWidth,
                fillStyle: selectedItem.fillStyle,
                cornerRadius: selectedItem.cornerRadius,
                dashStyle: selectedItem.dashStyle
            )
        case .ellipse:
            shapeInspector(
                isRectangle: false,
                color: selectedItem.color,
                strokeWidth: selectedItem.strokeWidth,
                fillStyle: selectedItem.fillStyle,
                cornerRadius: .rounded,
                dashStyle: selectedItem.dashStyle
            )
        case .highlighter:
            highlighterInspector(
                color: selectedItem.color,
                strokeWidth: selectedItem.strokeWidth,
                mode: selectedItem.highlighterMode,
                opacity: selectedItem.highlighterOpacity,
                showModePicker: false
            )
        case .text:
            textInspector(
                color: selectedItem.color,
                fontSize: selectedItem.effectiveTextFontSize,
                backgroundStyle: selectedItem.textBackgroundStyle,
                weightStyle: selectedItem.textWeightStyle,
                cornerRadius: selectedItem.textCornerRadius
            )
        case .step:
            stepInspector(
                color: selectedItem.color,
                size: selectedItem.effectiveStepRadius,
                style: selectedItem.stepStyle,
                showNextCounter: false
            )
        case .redact:
            redactInspector(
                style: selectedItem.redactStyle,
                strength: selectedItem.redactStrength,
                solidColor: selectedItem.redactSolidColor
            )
        }
    }

    func arrowInspector(
        color: AnnotationColor,
        strokeWidth: CGFloat,
        arrowStyle: ArrowStyle,
        dashStyle: StrokeDashStyle
    ) -> some View {
        HStack(spacing: 10) {
            colorSwatchStrip(activeColor: color)
            Divider().frame(height: 16).opacity(0.45)
            strokeWeightStrip(activeWidth: strokeWidth)
            Divider().frame(height: 16).opacity(0.45)
            HStack(spacing: 3) {
                ForEach(ArrowStyle.allCases) { style in
                    let active = arrowStyle == style
                    Button {
                        session.updateArrowStyle(style)
                    } label: {
                        Image(systemName: style.symbolName)
                            .toolboxFont(.system(size: 12, weight: .semibold))
                            .frame(width: 30, height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .editorTooltip("Arrow Style: \(style.label)")
                    .pointerCursor()
                }
            }
            if arrowStyle != .tapered {
                Divider().frame(height: 18).opacity(0.45)
                dashToggleStrip(activeDash: dashStyle)
            }
        }
    }

    func shapeInspector(
        isRectangle: Bool,
        color: AnnotationColor,
        strokeWidth: CGFloat,
        fillStyle: ShapeFillStyle,
        cornerRadius: CornerRadiusPreset,
        dashStyle: StrokeDashStyle
    ) -> some View {
        HStack(spacing: 10) {
            colorSwatchStrip(activeColor: color)
            Divider().frame(height: 18).opacity(0.45)
            HStack(spacing: 3) {
                ForEach(ShapeFillStyle.allCases) { fill in
                    let active = fillStyle == fill
                    Button {
                        session.updateFillStyle(fill)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: fill.symbolName)
                                .toolboxFont(.system(size: 11, weight: .semibold))
                            Text(fill.label)
                                .toolboxFont(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip(fill == .spotlight ? "Spotlight: Dim everything outside this shape" : "Fill: \(fill.label)")
                    .pointerCursor()
                }
            }
            if fillStyle != .solid {
                Divider().frame(height: 18).opacity(0.45)
                strokeWeightStrip(activeWidth: strokeWidth)
            }
            if isRectangle {
                Divider().frame(height: 18).opacity(0.45)
                HStack(spacing: 3) {
                    ForEach(CornerRadiusPreset.allCases) { preset in
                        let active = cornerRadius == preset
                        Button {
                            session.updateCornerRadius(preset)
                        } label: {
                            Text(preset.label)
                                .toolboxFont(.caption2.weight(.medium))
                                .padding(.horizontal, 9)
                                .frame(height: 28)
                                .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .focusEffectDisabled()
                        .editorTooltip("Corner Radius: \(preset.label)")
                        .pointerCursor()
                    }
                }
            }
            if fillStyle != .solid {
                Divider().frame(height: 18).opacity(0.45)
                dashToggleStrip(activeDash: dashStyle)
            }
        }
    }

    func highlighterInspector(
        color: AnnotationColor,
        strokeWidth: CGFloat,
        mode: HighlighterMode,
        opacity: HighlighterOpacity,
        showModePicker: Bool
    ) -> some View {
        HStack(spacing: 10) {
            colorSwatchStrip(activeColor: color)
            if showModePicker {
                Divider().frame(height: 18).opacity(0.45)
                HStack(spacing: 3) {
                    ForEach(HighlighterMode.allCases) { m in
                        let active = mode == m
                        Button {
                            session.updateHighlighterMode(m)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: m.symbolName)
                                    .toolboxFont(.system(size: 11, weight: .semibold))
                                Text(m.label)
                                    .toolboxFont(.caption2.weight(.medium))
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .focusEffectDisabled()
                        .editorTooltip(m == .box ? "Box Highlight: Drag a straight rectangular band" : "Freehand Marker")
                        .pointerCursor()
                    }
                }
            }
            if mode == .freehand {
                Divider().frame(height: 18).opacity(0.45)
                strokeWeightStrip(activeWidth: strokeWidth, widths: [3.0, 5.0, 8.0, 12.0])
            }
            Divider().frame(height: 18).opacity(0.45)
            HStack(spacing: 3) {
                ForEach(HighlighterOpacity.allCases) { op in
                    let active = opacity == op
                    Button {
                        session.updateHighlighterOpacity(op)
                    } label: {
                        Text(op.label)
                            .toolboxFont(.caption2.weight(.medium))
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip("Highlight Opacity: \(op.label)")
                    .pointerCursor()
                }
            }
        }
    }

    func textInspector(
        color: AnnotationColor,
        fontSize: CGFloat,
        backgroundStyle: TextBackgroundStyle,
        weightStyle: TextWeightStyle,
        cornerRadius: CornerRadiusPreset
    ) -> some View {
        HStack(spacing: 10) {
            colorSwatchStrip(activeColor: color)
            Divider().frame(height: 18).opacity(0.45)
            HStack(spacing: 3) {
                ForEach(TextBackgroundStyle.allCases) { bg in
                    let active = backgroundStyle == bg
                    Button {
                        session.updateTextBackgroundStyle(bg)
                    } label: {
                        Text(bg.label)
                            .toolboxFont(.caption2.weight(.medium))
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip(
                        bg == .filled ? "Filled Color Pill"
                        : (bg == .pill ? "Dark Backdrop Pill" : "Plain Shadowed Text")
                    )
                    .pointerCursor()
                }
            }
            if backgroundStyle != .plain {
                Divider().frame(height: 18).opacity(0.45)
                HStack(spacing: 3) {
                    ForEach(CornerRadiusPreset.allCases) { preset in
                        let active = cornerRadius == preset
                        Button {
                            session.updateTextCornerRadius(preset)
                        } label: {
                            Text(preset.label)
                                .toolboxFont(.caption2.weight(.medium))
                                .padding(.horizontal, 9)
                                .frame(height: 28)
                                .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .focusEffectDisabled()
                        .editorTooltip("Pill Rounding: \(preset.label)")
                        .pointerCursor()
                    }
                }
            }
            Divider().frame(height: 18).opacity(0.45)
            HStack(spacing: 3) {
                ForEach(TextWeightStyle.allCases) { w in
                    let active = weightStyle == w
                    Button {
                        session.updateTextWeightStyle(w)
                    } label: {
                        Text(w.shortLabel)
                            .toolboxFont(.caption2.weight(.medium))
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip("Font Style: \(w.label)")
                    .pointerCursor()
                }
            }
            Divider().frame(height: 18).opacity(0.45)
            Text("\(Int(fontSize.rounded())) pt · Drag corners / edges")
                .toolboxFont(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .editorTooltip("Drag corners to resize text · Drag edges for pill size")
        }
    }

    func stepInspector(
        color: AnnotationColor,
        size: CGFloat,
        style: StepBadgeStyle,
        showNextCounter: Bool
    ) -> some View {
        HStack(spacing: 10) {
            colorSwatchStrip(activeColor: color)
            Divider().frame(height: 18).opacity(0.45)
            HStack(spacing: 3) {
                ForEach([("S", 18.0), ("M", 22.0), ("L", 28.0)], id: \.0) { label, val in
                    let active = abs(size - CGFloat(val)) < 2.5
                    Button {
                        session.updateStepSize(CGFloat(val))
                    } label: {
                        Text(label)
                            .toolboxFont(.caption2.weight(.semibold))
                            .frame(width: 28, height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .editorTooltip("Badge Size: \(label)")
                    .pointerCursor()
                }
            }
            Divider().frame(height: 18).opacity(0.45)
            HStack(spacing: 3) {
                ForEach(StepBadgeStyle.allCases) { badgeStyle in
                    let active = style == badgeStyle
                    Button {
                        session.updateStepStyle(badgeStyle)
                    } label: {
                        Text(badgeStyle.label)
                            .toolboxFont(.caption2.weight(.medium))
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip("Badge Style: \(badgeStyle.label)")
                    .pointerCursor()
                }
            }
            if showNextCounter {
                Divider().frame(height: 18).opacity(0.45)
                HStack(spacing: 4) {
                    Text("Next:")
                        .toolboxFont(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button {
                        session.setNextStepNumber(session.nextStepNumber - 1)
                    } label: {
                        Image(systemName: "minus")
                            .toolboxFont(.system(size: 10.5, weight: .bold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(session.nextStepNumber <= 1)
                    .editorTooltip("Decrease Next Number")
                    .pointerCursor(session.nextStepNumber > 1)

                    Text("#\(session.nextStepNumber)")
                        .toolboxFont(.caption2.monospacedDigit().weight(.bold))
                        .frame(minWidth: 26)

                    Button {
                        session.setNextStepNumber(session.nextStepNumber + 1)
                    } label: {
                        Image(systemName: "plus")
                            .toolboxFont(.system(size: 10.5, weight: .bold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .editorTooltip("Increase Next Number")
                    .pointerCursor()

                    if session.nextStepNumber > 1 {
                        Button("Reset") {
                            session.resetStepNumber()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .editorTooltip("Reset Next Number to #1")
                        .pointerCursor()
                    }
                }
            }
        }
    }

    func redactInspector(
        style: RedactStyle,
        strength: RedactStrength,
        solidColor: RedactSolidColor
    ) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(RedactStyle.allCases) { candidate in
                    let active = style == candidate
                    Button {
                        session.updateRedactStyleForExistingSelectionOrTool(candidate)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: candidate.symbolName)
                                .toolboxFont(.system(size: 11, weight: .semibold))
                            Text(candidate.shortLabel)
                                .toolboxFont(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip(candidate == .smartErase ? "Smart Erase: Matches surrounding background" : candidate.label)
                    .pointerCursor()
                }
            }

            Divider().frame(height: 18).opacity(0.45)

            if style == .pixelate || style == .blur {
                HStack(spacing: 3) {
                    Text("Strength")
                        .toolboxFont(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 3)
                    ForEach(RedactStrength.allCases) { level in
                        let active = strength == level
                        Button {
                            session.updateRedactStrength(level)
                        } label: {
                            Text(level.label)
                                .toolboxFont(.caption2.weight(.medium))
                                .padding(.horizontal, 9)
                                .frame(height: 28)
                                .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .focusEffectDisabled()
                        .editorTooltip("Redaction Strength: \(level.fullLabel)")
                        .pointerCursor()
                    }
                }
            } else if style == .solidBlack {
                HStack(spacing: 4) {
                    Text("Fill")
                        .toolboxFont(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    ForEach(RedactSolidColor.allCases) { fill in
                        let active = solidColor == fill
                        Button {
                            session.updateRedactSolidColor(fill)
                        } label: {
                            Circle()
                                .fill(fill.swiftUIColor)
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle()
                                        .strokeBorder(active ? Color.white : Color.white.opacity(0.32), lineWidth: active ? 2.2 : 1)
                                )
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .editorTooltip("Solid Fill Color: \(fill.label)")
                        .pointerCursor()
                    }
                }
            } else {
                Text("Samples surrounding background to erase cleanly")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    var cropInspector: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(CropAspectRatio.allCases) { aspect in
                    let active = session.toolPresets.crop.aspectRatio == aspect
                    Button {
                        session.updateCropAspectRatio(aspect)
                    } label: {
                        Text(aspect.label)
                            .toolboxFont(.caption2.weight(.medium))
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip("Crop Aspect Ratio: \(aspect.label)")
                    .pointerCursor()
                }
            }

            if let crop = uiState.draftCropRect ?? session.cropRect {
                Divider().frame(height: 18).opacity(0.45)
                Text("\(Int(crop.width)) × \(Int(crop.height)) px")
                    .toolboxFont(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)

                Button("Apply") {
                    session.selectTool(.select)
                }
                .buttonStyle(.toolboxProminent(.red))
                .controlSize(.small)
                .editorTooltip("Apply Crop (Return)")
                .pointerCursor()

                Button("Reset") {
                    session.clearCrop()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .editorTooltip("Clear Crop")
                .pointerCursor()
            } else {
                Text("Drag on canvas to set crop · Hold ⇧ for square")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    var beautifyInspectorContent: some View {
        let b = session.beautify
        return HStack(spacing: 10) {
            Toggle(isOn: Binding(
                get: { b.enabled },
                set: { enabled in session.updateBeautify { $0.enabled = enabled } }
            )) {
                Text("Enable")
                    .toolboxFont(.caption2.weight(.medium))
            }
            .toggleStyle(.checkbox)
            .editorTooltip("Toggle Beautify Gradient Frame (B)")
            .pointerCursor()

            Divider().frame(height: 18).opacity(0.45)

            HStack(spacing: 3) {
                ForEach(BeautifyBackdrop.allCases.filter { $0 != .none }) { backdrop in
                    let active = b.backdrop == backdrop
                    Button {
                        session.updateBeautify {
                            $0.enabled = true
                            $0.backdrop = backdrop
                        }
                    } label: {
                        Circle()
                            .fill(backdrop.swiftUIGradient)
                            .frame(width: 17, height: 17)
                            .overlay(
                                Circle()
                                    .strokeBorder(active ? Color.white : Color.white.opacity(0.32), lineWidth: active ? 2.2 : 1)
                            )
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .editorTooltip("Backdrop: \(backdrop.label)")
                    .pointerCursor()
                }
            }

            Divider().frame(height: 18).opacity(0.45)

            HStack(spacing: 3) {
                Text("Pad")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 2)
                ForEach([("S", 24.0), ("M", 48.0), ("L", 80.0)], id: \.0) { label, val in
                    let active = abs(b.padding - CGFloat(val)) < 4
                    Button {
                        session.updateBeautify {
                            $0.enabled = true
                            $0.padding = CGFloat(val)
                        }
                    } label: {
                        Text(label)
                            .toolboxFont(.caption2.weight(.medium))
                            .frame(width: 28, height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .editorTooltip("Frame Padding: \(Int(val)) px")
                    .pointerCursor()
                }
            }

            Divider().frame(height: 18).opacity(0.45)

            HStack(spacing: 3) {
                Text("Radius")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 2)
                ForEach([("0", 0.0), ("12", 14.0), ("22", 22.0)], id: \.0) { label, val in
                    let active = abs(b.cornerRadius - CGFloat(val)) < 3
                    Button {
                        session.updateBeautify {
                            $0.enabled = true
                            $0.cornerRadius = CGFloat(val)
                        }
                    } label: {
                        Text(label)
                            .toolboxFont(.caption2.monospacedDigit().weight(.medium))
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusEffectDisabled()
                    .editorTooltip("Screenshot Corner Radius: \(label) px")
                    .pointerCursor()
                }
            }

            Divider().frame(height: 18).opacity(0.45)

            Button {
                session.updateBeautify { $0.shadowEnabled.toggle() }
            } label: {
                Text("Shadow")
                    .toolboxFont(.caption2.weight(.medium))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(b.shadowEnabled ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .focusEffectDisabled()
            .editorTooltip("Toggle Drop Shadow")
            .pointerCursor()
        }
    }

    var selectionActionsCluster: some View {
        HStack(spacing: 4) {
            Divider().frame(height: 18).opacity(0.45)
            Button {
                session.duplicateSelected()
            } label: {
                Image(systemName: "plus.square.on.square")
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .editorTooltip("Duplicate Selected (⌘ D)")
            .pointerCursor()

            Button {
                session.sendSelectedToBack()
            } label: {
                Image(systemName: "square.2.layers.3d.bottom.filled")
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .editorTooltip("Send Backward (⌘ [)")
            .pointerCursor()

            Button {
                session.bringSelectedToFront()
            } label: {
                Image(systemName: "square.2.layers.3d.top.filled")
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .editorTooltip("Bring Forward (⌘ ])")
            .pointerCursor()

            Button {
                session.deleteSelected()
            } label: {
                Image(systemName: "trash")
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .editorTooltip("Delete Selected (⌫)")
            .pointerCursor()
        }
    }

    func colorSwatchStrip(activeColor: AnnotationColor) -> some View {
        HStack(spacing: 2) {
            ForEach(AnnotationColor.allCases) { color in
                let isSelected = activeColor == color
                Button {
                    session.updateColorForExistingSelectionOrTool(color)
                } label: {
                    Circle()
                        .fill(color.swiftUIColor)
                        .frame(width: 16, height: 16)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    isSelected ? Color.white : Color.white.opacity(0.28),
                                    lineWidth: isSelected ? 2.2 : 1
                                )
                        )
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .editorTooltip("Color: \(color.label)")
                .pointerCursor()
            }
        }
    }

    func strokeWeightStrip(
        activeWidth: CGFloat,
        widths: [Double] = [2.0, 4.0, 7.0, 11.0]
    ) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(widths.enumerated()), id: \.offset) { idx, width in
                let isSelected = abs(activeWidth - CGFloat(width)) < 1.1
                let barHeight = CGFloat(1.5 + Double(idx) * 1.5)
                Button {
                    session.updateStrokeWidthForExistingSelectionOrTool(CGFloat(width))
                } label: {
                    Capsule()
                        .fill(isSelected ? Color.white : Color.white.opacity(0.55))
                        .frame(width: 16, height: barHeight)
                        .frame(width: 28, height: 28)
                        .background(
                            isSelected ? Color.white.opacity(0.20) : Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .editorTooltip("Stroke Thickness: \(Int(width)) px")
                .pointerCursor()
            }
        }
    }

    func dashToggleStrip(activeDash: StrokeDashStyle) -> some View {
        HStack(spacing: 3) {
            ForEach(StrokeDashStyle.allCases) { dash in
                let active = activeDash == dash
                Button {
                    session.updateDashStyle(dash)
                } label: {
                    Image(systemName: dash.symbolName)
                        .toolboxFont(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 28)
                        .background(active ? Color.white.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .editorTooltip("\(dash.label) Stroke")
                .pointerCursor()
            }
        }
    }

    func saveCurrentToolAsDefault() {
        var cfg = configManager.config.quickScreenshot
        switch session.activeTool {
        case .arrow: cfg.toolPresets.arrow = session.toolPresets.arrow
        case .rectangle: cfg.toolPresets.rectangle = session.toolPresets.rectangle
        case .ellipse: cfg.toolPresets.ellipse = session.toolPresets.ellipse
        case .highlighter: cfg.toolPresets.highlighter = session.toolPresets.highlighter
        case .text: cfg.toolPresets.text = session.toolPresets.text
        case .step: cfg.toolPresets.step = session.toolPresets.step
        case .redact:
            cfg.toolPresets.redact = session.toolPresets.redact
            cfg.defaultRedactMode = session.toolPresets.redact.style
        case .crop: cfg.toolPresets.crop = session.toolPresets.crop
        case .select: break
        }
        cfg.toolPresets.beautify = session.beautify
        configManager.config.quickScreenshot = cfg
        uiState.savedDefaultBadge = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            uiState.savedDefaultBadge = false
        }
    }
}
