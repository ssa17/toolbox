import SwiftUI

/// Editor tab: the starting tool, redaction, drawing defaults and the Beautify frame.
/// Per-tool dash, fill, corner, step, crop and Beautify padding, radius and shadow stay in
/// the editor itself.
extension QuickScreenshotSettingsView {
    @ViewBuilder
    var editorTab: some View {
        let cfg = configManager.config.quickScreenshot

        VStack(alignment: .leading, spacing: 18) {
            startSection(cfg: cfg)
            redactSection(cfg: cfg)
            drawingSection(cfg: cfg)
            beautifySection(cfg: cfg)

            HStack {
                Spacer()
                resetEditorButton(cfg: cfg)
            }
        }
    }

    // MARK: Start

    private func startSection(cfg: QuickScreenshotConfig) -> some View {
        FeatureSection("Start") {
            SettingRow("First tool", subtitle: "Picked when the editor opens.") {
                ToolboxDropdownMenu(
                    title: cfg.defaultTool.settingsTitle,
                    accentColor: module.accentColor,
                    width: 170
                ) {
                    ScreenshotStartingTool.allCases.map { tool in
                        .action(
                            title: tool.settingsTitle,
                            isSelected: tool == cfg.defaultTool,
                            handler: { configManager.config.quickScreenshot.defaultTool = tool }
                        )
                    }
                }
                .accessibilityLabel("First tool")
            }

            Divider()

            SettingRow(
                "Remember tool settings",
                subtitle: cfg.rememberLastToolSettings
                    ? "Color and size changes carry over to the next capture."
                    : "Each capture starts with the defaults below."
            ) {
                ToolboxSwitch(
                    "Remember tool settings",
                    isOn: $configManager.config.quickScreenshot.rememberLastToolSettings,
                    accentColor: module.accentColor
                )
            }
        }
    }

    // MARK: Redact

    private func redactSection(cfg: QuickScreenshotConfig) -> some View {
        let style = cfg.toolPresets.redact.style
        let strengthEnabled = QuickScreenshotSettingsSummary.isStrengthEnabled(cfg)
        let boxColorEnabled = QuickScreenshotSettingsSummary.isBoxColorEnabled(cfg)

        return FeatureSection("Redact", subtitle: "Flattened for good when you copy or save.") {
            SettingRow("Style", subtitle: style.settingsCaption) {
                ToolboxSegmentedControl(
                    options: RedactStyle.allCases,
                    selection: $configManager.config.quickScreenshot.defaultRedactMode,
                    accentColor: module.accentColor,
                    label: { $0.settingsTitle },
                    helpText: { $0.settingsCaption }
                )
                .fixedSize()
            }

            Divider()

            SettingRow("Strength", subtitle: strengthEnabled ? "Mosaic size or blur amount." : "For Pixelate and Blur.") {
                ToolboxSegmentedControl(
                    options: RedactStrength.allCases,
                    selection: $configManager.config.quickScreenshot.toolPresets.redact.strength,
                    accentColor: module.accentColor,
                    isDisabled: !strengthEnabled,
                    label: { $0.fullLabel }
                )
                .fixedSize()
                .help(strengthEnabled ? "Redaction strength" : "Pick Pixelate or Blur to set the strength")
            }

            Divider()

            SettingRow("Box color", subtitle: boxColorEnabled ? "Fill for solid boxes." : "For Solid box.") {
                ToolboxSegmentedControl(
                    options: RedactSolidColor.allCases,
                    selection: $configManager.config.quickScreenshot.toolPresets.redact.solidColor,
                    accentColor: module.accentColor,
                    isDisabled: !boxColorEnabled,
                    label: { $0.label }
                )
                .fixedSize()
                .help(boxColorEnabled ? "Solid box color" : "Pick Solid box to set the color")
            }
        }
    }

    // MARK: Drawing

    private func drawingSection(cfg: QuickScreenshotConfig) -> some View {
        let presets = cfg.toolPresets

        return FeatureSection("Drawing") {
            SettingRow("Shapes", subtitle: "Arrows, rectangles and ellipses.") {
                VStack(alignment: .trailing, spacing: 8) {
                    colorSwatches(
                        AnnotationColor.allCases,
                        selected: presets.arrow.color,
                        label: "Shape color"
                    ) { color in
                        var next = configManager.config.quickScreenshot.toolPresets
                        next.arrow.color = color
                        next.rectangle.color = color
                        next.ellipse.color = color
                        configManager.config.quickScreenshot.toolPresets = next
                    }

                    ToolboxChipPicker(
                        "Line width",
                        selection: shapeStrokeBinding,
                        options: QuickScreenshotStrokeWidth.presets.map {
                            ToolboxChipOption(QuickScreenshotStrokeWidth.label($0), value: $0, help: "Line width \(QuickScreenshotStrokeWidth.label($0))")
                        },
                        accentColor: module.accentColor
                    )
                }
            }

            Divider()

            SettingRow("Highlighter", subtitle: "Color, and freehand or box.") {
                VStack(alignment: .trailing, spacing: 8) {
                    colorSwatches(
                        QuickScreenshotHighlighterColors.all,
                        selected: presets.highlighter.color,
                        label: "Highlighter color"
                    ) { color in
                        configManager.config.quickScreenshot.toolPresets.highlighter.color = color
                    }

                    ToolboxSegmentedControl(
                        options: HighlighterMode.allCases,
                        selection: $configManager.config.quickScreenshot.toolPresets.highlighter.mode,
                        accentColor: module.accentColor,
                        label: { $0.label },
                        symbol: { $0.symbolName }
                    )
                    .fixedSize()
                }
            }

            Divider()

            SettingRow("Text", subtitle: "Background for new text.") {
                ToolboxSegmentedControl(
                    options: TextBackgroundStyle.allCases,
                    selection: $configManager.config.quickScreenshot.toolPresets.text.backgroundStyle,
                    accentColor: module.accentColor,
                    label: { $0.label },
                    symbol: { $0.symbolName }
                )
                .fixedSize()
            }
        }
    }

    /// Sets the line width of arrows, rectangles and ellipses together.
    private var shapeStrokeBinding: Binding<CGFloat> {
        Binding(
            get: { QuickScreenshotStrokeWidth.displayed(configManager.config.quickScreenshot.toolPresets.arrow.strokeWidth) },
            set: { width in
                var next = configManager.config.quickScreenshot.toolPresets
                next.arrow.strokeWidth = width
                next.rectangle.strokeWidth = width
                next.ellipse.strokeWidth = width
                configManager.config.quickScreenshot.toolPresets = next
            }
        )
    }

    // MARK: Beautify

    private func beautifySection(cfg: QuickScreenshotConfig) -> some View {
        let backdropEnabled = QuickScreenshotSettingsSummary.isBackdropEnabled(cfg)

        return FeatureSection("Beautify") {
            SettingRow("Frame screenshots", subtitle: "Adds a backdrop, rounded corners and a shadow.") {
                ToolboxSwitch(
                    "Frame screenshots",
                    isOn: $configManager.config.quickScreenshot.toolPresets.beautify.enabled,
                    accentColor: module.accentColor
                )
            }

            Divider()

            SettingRow("Backdrop", subtitle: backdropEnabled ? cfg.toolPresets.beautify.backdrop.label : "Turn on the frame first.") {
                backdropSwatches(selected: cfg.toolPresets.beautify.backdrop)
                    .disabled(!backdropEnabled)
            }
            .opacity(backdropEnabled ? 1 : 0.55)
        }
    }

    // MARK: Reset

    private func resetEditorButton(cfg: QuickScreenshotConfig) -> some View {
        let canReset = QuickScreenshotSettingsSummary.canResetEditorDefaults(cfg)

        return Button("Reset Editor Defaults") {
            QuickScreenshotSettingsSummary.resetEditorDefaults(&configManager.config.quickScreenshot)
        }
        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
        .controlSize(.regular)
        .disabled(!canReset)
        .focusEffectDisabled()
        .help(canReset ? "Restore the first tool and every tool style" : "Already using the defaults")
        .pointerCursor(canReset)
    }

    // MARK: Swatches (page-local)

    private func colorSwatches(
        _ colors: [AnnotationColor],
        selected: AnnotationColor,
        label: String,
        onPick: @escaping (AnnotationColor) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(colors) { color in
                QuickScreenshotSwatch(
                    fill: AnyShapeStyle(color.swiftUIColor),
                    isSelected: color == selected,
                    help: color.label
                ) {
                    onPick(color)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }

    private func backdropSwatches(selected: BeautifyBackdrop) -> some View {
        HStack(spacing: 4) {
            // "None" isn't offered: the frame switch turns the backdrop off (as in the editor).
            ForEach(BeautifyBackdrop.allCases.filter { $0 != .none }) { backdrop in
                QuickScreenshotSwatch(
                    fill: AnyShapeStyle(backdrop.swiftUIGradient),
                    isSelected: backdrop == selected,
                    help: backdrop.label
                ) {
                    configManager.config.quickScreenshot.toolPresets.beautify.backdrop = backdrop
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Backdrop"))
    }
}

/// Round color or gradient swatch button with a selection ring.
private struct QuickScreenshotSwatch: View {
    let fill: AnyShapeStyle
    let isSelected: Bool
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(fill)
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
        .help(help)
        .accessibilityLabel(Text(help))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .pointerCursor(isEnabled)
    }
}
